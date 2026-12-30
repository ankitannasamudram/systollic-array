module systolic_controller (
    input logic clk,
    input logic reset,

    input logic in_valid,
    output logic in_ready,
    input logic signed [7:0] in_a,
    input logic signed [7:0] in_b,

    output logic out_valid,
    input logic out_ready,
    output logic signed [31:0] out_data
);

    localparam N = 4;
    typedef enum logic [2:0] {LOAD, START, INJECT, DRAIN, RESULT} state_t;
    state_t state;
    logic [3:0] index;
    logic [1:0] drain_remaining;
    logic signed [7:0] a [0:N-1][0:N-1], b [0:N-1][0:N-1];
    wire signed [7:0] a_in [0:N-1], b_in [0:N-1];
    wire a_valid_in [0:N-1], b_valid_in [0:N-1];
    wire signed [31:0] acc [0:N-1][0:N-1];
    logic scheduler_done;

    // Accept one A/B pair per handshake, both matrices in row-major order.
    assign in_ready = (state == LOAD) && !reset;
    assign out_valid = (state == RESULT) && !reset;
    assign out_data = out_valid ? acc[index[3:2]][index[1:0]] : 32'sd0;

    input_scheduler #(.N(N)) scheduler (
        .clk(clk), .reset(reset), .start(state == START), .a(a), .b(b),
        .busy(), .done(scheduler_done), .a_in(a_in), .b_in(b_in),
        .a_valid_in(a_valid_in), .b_valid_in(b_valid_in)
    );

    systolic_array_4x4 #(.N(N)) grid (
        .clk(clk), .reset(reset), .clear(state == START),
        .a_in(a_in), .b_in(b_in), .a_valid_in(a_valid_in),
        .b_valid_in(b_valid_in), .acc(acc)
    );

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= LOAD;
            index <= 0;
            drain_remaining <= 0;
        end
        else begin
            case (state)
                LOAD: if (in_valid && in_ready) begin
                    a[index[3:2]][index[1:0]] <= in_a;
                    b[index[3:2]][index[1:0]] <= in_b;
                    if (index == 15) begin
                        index <= 0;
                        state <= START;
                    end
                    else index <= index + 1'b1;
                end

                START: state <= INJECT;

                INJECT: if (scheduler_done) begin
                    // This edge is the first of three drain clocks after injection.
                    drain_remaining <= 2;
                    state <= DRAIN;
                end

                DRAIN: begin
                    if (drain_remaining == 1) state <= RESULT;
                    else drain_remaining <= drain_remaining - 1'b1;
                end

                RESULT: if (out_valid && out_ready) begin
                    if (index == 15) begin
                        index <= 0;
                        state <= LOAD;
                    end
                    else index <= index + 1'b1;
                end

                default: begin
                    state <= LOAD;
                    index <= 0;
                    drain_remaining <= 0;
                end
            endcase
        end
    end

endmodule
