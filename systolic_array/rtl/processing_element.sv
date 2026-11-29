module processing_element (
    input  logic               clk,
    input  logic               reset,
    input  logic               clear,

    input  logic signed [7:0]  a_in,
    input  logic signed [7:0]  b_in,
    input  logic               a_valid_in,
    input  logic               b_valid_in,

    output logic signed [7:0]  a_out,
    output logic signed [7:0]  b_out,
    output logic               a_valid_out,
    output logic               b_valid_out,

    output logic signed [31:0] acc
);

    logic signed [15:0] product;
    logic signed [31:0] sext_product;


    always_comb begin 
        product = a_in * b_in;
        sext_product = product;
       
    end


    always_ff @(posedge clk ) begin 
        if (reset || clear)begin
            acc<= 32'd0;
            a_out<=8'd0;
            a_valid_out<=1'b0;
            b_out<=8'd0;
            b_valid_out<=1'b0;
        end

        else begin
            a_out <= a_in;
            b_out <= b_in;
            a_valid_out <= a_valid_in;
            b_valid_out <= b_valid_in;
            if (a_valid_in && b_valid_in)
                acc <= sext_product +acc;
            else
                acc<=acc;
        end


            

        
    end

endmodule