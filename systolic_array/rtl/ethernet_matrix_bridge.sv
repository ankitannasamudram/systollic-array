module ethernet_matrix_bridge #(
    parameter logic [47:0] LOCAL_MAC = 48'h02_00_00_00_00_01,
    parameter logic [15:0] ETHERTYPE = 16'h88B5
)(
    input logic clk,
    input logic reset,
    input logic rx_valid,
    output logic rx_ready,
    input logic [7:0] rx_data,
    input logic rx_last,
    input logic rx_error,
    output logic tx_valid,
    input logic tx_ready,
    output logic [7:0] tx_data,
    output logic tx_last
);
    typedef enum logic [1:0] {RECEIVE, LOAD, HEADER, RESULTS} state_t;
    state_t state;
    logic [5:0] rx_index;
    logic bad_frame, bad_byte;
    logic [47:0] peer_mac;
    logic [15:0] request_id;
    logic signed [7:0] a [0:15], b [0:15];
    logic [3:0] pair_index, result_index;
    logic [4:0] header_index;
    logic [1:0] byte_index;
    logic core_in_ready, core_out_valid, core_out_ready;
    logic signed [31:0] core_out_data;

    systolic_controller core (
        .clk(clk), .reset(reset), .in_valid(state == LOAD), .in_ready(core_in_ready),
        .in_a(a[pair_index]), .in_b(b[pair_index]),
        .out_valid(core_out_valid), .out_ready(core_out_ready), .out_data(core_out_data)
    );

    assign rx_ready = state == RECEIVE && !reset;
    assign core_out_ready = state == RESULTS && tx_ready && byte_index == 3 && !reset;
    assign tx_valid = !reset && (state == HEADER || (state == RESULTS && core_out_valid));
    assign tx_last = state == RESULTS && result_index == 15 && byte_index == 3 && core_out_valid && !reset;

    always_comb begin
        bad_byte = rx_error;
        if (rx_index < 6)
            bad_byte = bad_byte || rx_data != LOCAL_MAC[47-8*rx_index -: 8];
        case (rx_index)
            6: bad_byte = bad_byte || rx_data[0]; // source must be unicast
            12: bad_byte = bad_byte || rx_data != ETHERTYPE[15:8];
            13: bad_byte = bad_byte || rx_data != ETHERTYPE[7:0];
            14: bad_byte = bad_byte || rx_data != 8'h01;
            15: bad_byte = bad_byte || rx_data != 8'h01;
            default: ;
        endcase
    end

    always_comb begin
        tx_data = 0;
        if (state == HEADER) begin
            if (header_index < 6)
                tx_data = peer_mac[47-8*header_index -: 8];
            else if (header_index < 12)
                tx_data = LOCAL_MAC[47-8*(header_index-6) -: 8];
            else case (header_index)
                12: tx_data = ETHERTYPE[15:8];
                13: tx_data = ETHERTYPE[7:0];
                14: tx_data = 8'h01;
                15: tx_data = 8'h81;
                16: tx_data = request_id[15:8];
                17: tx_data = request_id[7:0];
                default: ;
            endcase
        end
        else if (state == RESULTS)
            tx_data = core_out_data[31-8*byte_index -: 8];
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= RECEIVE;
            rx_index <= 0;
            bad_frame <= 0;
            peer_mac <= 0;
            request_id <= 0;
            pair_index <= 0;
            header_index <= 0;
            result_index <= 0;
            byte_index <= 0;
        end
        else case (state)
            RECEIVE: if (rx_valid && rx_ready) begin
                if (rx_index >= 6 && rx_index < 12)
                    peer_mac <= {peer_mac[39:0], rx_data};
                if (rx_index == 16) request_id[15:8] <= rx_data;
                if (rx_index == 17) request_id[7:0] <= rx_data;
                if (rx_index >= 18 && rx_index < 50) begin
                    if (!rx_index[0]) a[4'((rx_index-6'd18)>>1)] <= rx_data;
                    else b[4'((rx_index-6'd18)>>1)] <= rx_data;
                end
                // Do not start compute until the complete frame passes validation.
                if (rx_last) begin
                    rx_index <= 0;
                    bad_frame <= 0;
                    if (rx_index == 59 && !bad_frame && !bad_byte) begin
                        pair_index <= 0;
                        state <= LOAD;
                    end
                end
                else begin
                    bad_frame <= bad_frame || bad_byte;
                    if (rx_index < 60) rx_index <= rx_index + 1'b1;
                end
            end
            LOAD: if (core_in_ready) begin
                if (pair_index == 15) begin
                    header_index <= 0;
                    state <= HEADER;
                end
                else pair_index <= pair_index + 1'b1;
            end
            HEADER: if (tx_valid && tx_ready) begin
                if (header_index == 17) begin
                    result_index <= 0;
                    byte_index <= 0;
                    state <= RESULTS;
                end
                else header_index <= header_index + 1'b1;
            end
            RESULTS: if (tx_valid && tx_ready) begin
                byte_index <= byte_index + 1'b1;
                if (byte_index == 3) begin
                    if (result_index == 15) state <= RECEIVE;
                    else result_index <= result_index + 1'b1;
                end
            end
            default: state <= RECEIVE;
        endcase
    end
endmodule
