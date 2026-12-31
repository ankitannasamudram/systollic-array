// Fixed-length, store-and-forward 100 Mb/s RMII transport for the matrix protocol.
// All signals are synchronous to the same 50 MHz reference clock.
module rmii_matrix_mac (
    input logic clk,
    input logic reset,
    input logic [1:0] rmii_rxd,
    input logic rmii_crs_dv,
    input logic rmii_rxerr,
    output logic [1:0] rmii_txd,
    output logic rmii_txen,

    output logic rx_valid,
    input logic rx_ready,
    output logic [7:0] rx_data,
    output logic rx_last,
    output logic rx_error,
    input logic tx_valid,
    output logic tx_ready,
    input logic [7:0] tx_data,
    input logic tx_last
);
    function automatic logic [31:0] crc_byte(input logic [31:0] crc, input logic [7:0] data);
        logic [31:0] c;
        c = crc;
        for (int i=0; i<8; i++)
            c = (c >> 1) ^ ((c[0] ^ data[i]) ? 32'hEDB88320 : 32'h0);
        return c;
    endfunction

    typedef enum logic [1:0] {RX_IDLE, RX_PREAMBLE, RX_FRAME, RX_DELIVER} rx_state_t;
    rx_state_t rx_state;
    logic [7:0] rx_buffer [0:59];
    logic [5:0] preamble_count;
    logic [6:0] rx_count;
    logic [5:0] deliver_index;
    logic [1:0] rx_phase;
    logic [7:0] rx_shift;
    logic [7:0] assembled_rx;
    logic [31:0] rx_crc;
    logic rx_bad, previous_low, idle_armed, first_dv;

    assign assembled_rx = {rmii_rxd, rx_shift[7:2]};
    assign rx_valid = rx_state == RX_DELIVER && !reset;
    assign rx_data = rx_buffer[deliver_index];
    assign rx_last = rx_valid && deliver_index == 59;
    assign rx_error = 0; // only validated frames are forwarded

    always_ff @(posedge clk) begin
        if (reset) begin
            rx_state <= RX_IDLE;
            preamble_count <= 0;
            rx_count <= 0;
            deliver_index <= 0;
            rx_phase <= 0;
            rx_shift <= 0;
            rx_crc <= '1;
            rx_bad <= 0;
            previous_low <= 0;
            idle_armed <= 0;
            first_dv <= 0;
        end
        else begin
            previous_low <= !rmii_crs_dv;
            if (rmii_crs_dv) idle_armed <= 0;
            else if (previous_low) idle_armed <= 1;
            case (rx_state)
                RX_IDLE: begin
                    // If delivery ended during another frame, wait for its idle gap.
                    if (idle_armed && rmii_crs_dv) begin
                        preamble_count <= rmii_rxd == 2'b01 ? 6'd1 : 6'd0;
                        rx_bad <= rmii_rxerr;
                        rx_state <= RX_PREAMBLE;
                    end
                end
                RX_PREAMBLE: begin
                    rx_bad <= rx_bad || rmii_rxerr;
                    if (!rmii_crs_dv) rx_state <= RX_IDLE;
                    else if (rmii_rxd == 2'b01) begin
                        if (preamble_count != 63) preamble_count <= preamble_count + 1'b1;
                    end
                    else if (rmii_rxd == 2'b11 && preamble_count >= 3) begin
                        rx_count <= 0;
                        rx_phase <= 0;
                        rx_crc <= '1;
                        rx_state <= RX_FRAME;
                    end
                    else preamble_count <= 0;
                end
                RX_FRAME: begin
                    // At a nibble boundary the PHY can toggle CRS_DV 0,1
                    // while draining. The second dibit determines nibble validity.
                    if (!rx_phase[0]) begin
                        first_dv <= rmii_crs_dv;
                        rx_shift <= assembled_rx;
                        rx_phase <= rx_phase + 1'b1;
                        rx_bad <= rx_bad || rmii_rxerr;
                    end
                    else if (rmii_crs_dv) begin
                        rx_shift <= assembled_rx;
                        rx_phase <= rx_phase + 1'b1;
                        rx_bad <= rx_bad || rmii_rxerr;
                        if (rx_phase == 3) begin
                            if (rx_count < 60) rx_buffer[rx_count[5:0]] <= assembled_rx;
                            if (rx_count < 65) rx_count <= rx_count + 1'b1;
                            rx_crc <= crc_byte(rx_crc, assembled_rx);
                        end
                    end
                    else begin
                        if (!first_dv && rx_phase == 1 && rx_count == 64 &&
                            rx_crc == 32'hDEBB20E3 && !rx_bad && !rmii_rxerr) begin
                            deliver_index <= 0;
                            rx_state <= RX_DELIVER;
                        end
                        else rx_state <= RX_IDLE;
                    end
                end
                RX_DELIVER: if (rx_ready) begin
                    if (deliver_index == 59) rx_state <= RX_IDLE;
                    else deliver_index <= deliver_index + 1'b1;
                end
                default: rx_state <= RX_IDLE;
            endcase
        end
    end

    typedef enum logic [2:0] {TX_LOAD, TX_PREAMBLE, TX_FRAME, TX_FCS, TX_GAP} tx_state_t;
    tx_state_t tx_state;
    logic [7:0] tx_buffer [0:81];
    logic [6:0] tx_count;
    logic [1:0] tx_phase;
    logic [5:0] gap_count;
    logic [31:0] tx_crc;
    logic [7:0] transmit_byte;

    assign tx_ready = tx_state == TX_LOAD && !reset;
    assign rmii_txen = !reset && (tx_state == TX_PREAMBLE || tx_state == TX_FRAME || tx_state == TX_FCS);
    assign rmii_txd = rmii_txen ? transmit_byte[2*tx_phase +: 2] : 2'b00;

    always_comb begin
        transmit_byte = 0;
        case (tx_state)
            TX_PREAMBLE: transmit_byte = tx_count == 7 ? 8'hD5 : 8'h55;
            TX_FRAME: transmit_byte = tx_buffer[tx_count];
            TX_FCS: transmit_byte = ~tx_crc[8*tx_count +: 8];
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            tx_state <= TX_LOAD;
            tx_count <= 0;
            tx_phase <= 0;
            gap_count <= 0;
            tx_crc <= '1;
        end
        else case (tx_state)
            TX_LOAD: if (tx_valid && tx_ready) begin
                if (tx_count < 82) tx_buffer[tx_count] <= tx_data;
                if (tx_last) begin
                    tx_count <= 0;
                    if (tx_count == 81) begin
                        tx_phase <= 0;
                        tx_crc <= '1;
                        tx_state <= TX_PREAMBLE;
                    end
                end
                else if (tx_count < 82) tx_count <= tx_count + 1'b1;
            end
            TX_PREAMBLE, TX_FRAME, TX_FCS: begin
                tx_phase <= tx_phase + 1'b1;
                if (tx_phase == 3) begin
                    tx_count <= tx_count + 1'b1;
                    case (tx_state)
                        TX_PREAMBLE: if (tx_count == 7) begin
                            tx_count <= 0;
                            tx_state <= TX_FRAME;
                        end
                        TX_FRAME: begin
                            tx_crc <= crc_byte(tx_crc, transmit_byte);
                            if (tx_count == 81) begin
                                tx_count <= 0;
                                tx_state <= TX_FCS;
                            end
                        end
                        TX_FCS: if (tx_count == 3) begin
                            tx_count <= 0;
                            gap_count <= 0;
                            tx_state <= TX_GAP;
                        end
                        default: ;
                    endcase
                end
            end
            TX_GAP: begin
                if (gap_count == 47) tx_state <= TX_LOAD;
                else gap_count <= gap_count + 1'b1;
            end
            default: tx_state <= TX_LOAD;
        endcase
    end
endmodule
