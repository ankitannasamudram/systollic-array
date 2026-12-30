module input_scheduler #(parameter N = 4)(
    input logic clk,
    input logic reset,
    input logic start,
    input logic signed [7:0] a [0:N-1][0:N-1],
    input logic signed [7:0] b [0:N-1][0:N-1],

    output logic busy,
    output logic done,
    output logic signed [7:0] a_in [0:N-1],
    output logic signed [7:0] b_in [0:N-1],
    output logic a_valid_in [0:N-1],
    output logic b_valid_in [0:N-1]
);

    localparam LAST = 2*N-2;
    localparam CW = (LAST == 0) ? 1 : $clog2(LAST+1);
    logic [CW-1:0] cycle;

    // Matrices must stay stable while busy. Each edge lane is delayed by its index.
    always_comb begin
        for (int i = 0; i < N; i++) begin
            a_in[i] = 0;
            b_in[i] = 0;
            a_valid_in[i] = 0;
            b_valid_in[i] = 0;
            if (busy && !reset && int'(cycle) >= i && int'(cycle) < i+N) begin
                a_in[i] = a[i][int'(cycle)-i];
                b_in[i] = b[int'(cycle)-i][i];
                a_valid_in[i] = 1;
                b_valid_in[i] = 1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            busy <= 0;
            done <= 0;
            cycle <= 0;
        end
        else begin
            done <= 0;
            if (!busy) begin
                if (start) begin
                    busy <= 1;
                    cycle <= 0;
                end
            end
            else if (cycle == CW'(LAST)) begin
                busy <= 0;
                done <= 1; // Last edge operands accepted; the grid still needs to drain.
            end
            else begin
                cycle <= cycle + 1'b1;
            end
        end
    end

endmodule
