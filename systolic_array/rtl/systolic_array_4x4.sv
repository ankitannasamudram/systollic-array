module systolic_array_4x4 #(parameter N =4 )(
    input  logic clk,
    input  logic reset,
    input  logic clear,

    // One A input per row, entering from the left.
    input  logic signed [7:0] a_in [0:N-1],
    input  logic              a_valid_in [0:N-1],

    // One B input per column, entering from the top.
    input  logic signed [7:0] b_in [0:N-1],
    input  logic              b_valid_in [0:N-1],

    // One accumulator per PE acc[row][column].
    output wire signed [31:0] acc [0:N-1][0:N-1]
);

    logic signed [7:0] a_out [0:N-1][0:N-1];
    logic signed [7:0] b_out [0:N-1][0:N-1];
    logic a_valid_out [0:N-1][0:N-1];
    logic b_valid_out [0:N-1][0:N-1];
    

    genvar i;
    genvar j;

    generate
        for (i=0; i< N; i=i+1) begin
            for (j=0; j<N; j=j+1) begin
               processing_element p0 (
                .clk   (clk),
                .reset (reset),
                .clear (clear),

                .a_in       ((j == 0) ? a_in[i]       : a_out[i][j-1]),
                .a_valid_in ((j == 0) ? a_valid_in[i] : a_valid_out[i][j-1]),

                .b_in       ((i == 0) ? b_in[j]       : b_out[i-1][j]),
                .b_valid_in ((i == 0) ? b_valid_in[j] : b_valid_out[i-1][j]),

                .a_out       (a_out[i][j]),
                .b_out       (b_out[i][j]),
                .a_valid_out (a_valid_out[i][j]),
                .b_valid_out (b_valid_out[i][j]),

                .acc (acc[i][j])
            );

                
            end
        end
    endgenerate


endmodule