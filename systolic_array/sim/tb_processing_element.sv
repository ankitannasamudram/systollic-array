`timescale 1ns/1ps

module tb_processing_element;

    logic clk;
    logic reset;
    logic clear;

    logic signed [7:0] a_in;
    logic signed [7:0] b_in;
    logic a_valid_in;
    logic b_valid_in;

    logic signed [7:0] a_out;
    logic signed [7:0] b_out;
    logic a_valid_out;
    logic b_valid_out;
    logic signed [31:0] acc;

    processing_element dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .a_in(a_in),
        .b_in(b_in),
        .a_valid_in(a_valid_in),
        .b_valid_in(b_valid_in),
        .a_out(a_out),
        .b_out(b_out),
        .a_valid_out(a_valid_out),
        .b_valid_out(b_valid_out),
        .acc(acc)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        $dumpfile("pe_test.vcd");
        $dumpvars(0, tb_processing_element);
    end

    initial begin
        // Initialize every input.
        reset      = 1'b1;
        clear      = 1'b0;
        a_in       = 8'sd0;
        b_in       = 8'sd0;
        a_valid_in = 1'b0;
        b_valid_in = 1'b0;

        // Test 1: synchronous reset.
        @(posedge clk);
        #1;

        assert (acc === 32'sd0)
            else $fatal(1, "Reset: acc should be zero");

        assert (a_out === 8'sd0 && b_out === 8'sd0 &&
                a_valid_out === 1'b0 && b_valid_out === 1'b0)
            else $fatal(1, "Reset: forwarded outputs should be zero");

        $display("PASS: reset");

        // Test 2: 5 * 2 = 10.
        @(negedge clk);
        reset      = 1'b0;
        a_in       = 8'sd5;
        b_in       = 8'sd2;
        a_valid_in = 1'b1;
        b_valid_in = 1'b1;

        @(posedge clk);
        #1;

        assert (acc === 32'sd10)
            else $fatal(1, "Positive product: expected 10, got %0d", acc);

        assert (a_out === 8'sd5 && b_out === 8'sd2 &&
                a_valid_out === 1'b1 && b_valid_out === 1'b1)
            else $fatal(1, "Positive product: forwarding failed");

        $display("PASS: positive product and forwarding");

        // Test 3: add -3 * 4. Total = 10 - 12 = -2.
        @(negedge clk);
        a_in = -8'sd3;
        b_in = 8'sd4;

        @(posedge clk);
        #1;

        assert (acc === -32'sd2)
            else $fatal(1, "Negative product: expected -2, got %0d", acc);

        assert (a_out === -8'sd3 && b_out === 8'sd4)
            else $fatal(1, "Negative operand forwarding failed");

        $display("PASS: negative product");

        // Test 4: invalid A holds acc, but forwarding continues.
        @(negedge clk);
        a_in       = 8'sd7;
        b_in       = 8'sd9;
        a_valid_in = 1'b0;
        b_valid_in = 1'b1;

        @(posedge clk);
        #1;

        assert (acc === -32'sd2)
            else $fatal(1, "Invalid A: acc should hold at -2");

        assert (a_out === 8'sd7 && b_out === 8'sd9 &&
                a_valid_out === 1'b0 && b_valid_out === 1'b1)
            else $fatal(1, "Invalid A: forwarding failed");

        $display("PASS: invalid A");

        // Test 5: invalid B also holds acc.
        @(negedge clk);
        a_valid_in = 1'b1;
        b_valid_in = 1'b0;

        @(posedge clk);
        #1;

        assert (acc === -32'sd2)
            else $fatal(1, "Invalid B: acc should hold at -2");

        assert (a_valid_out === 1'b1 && b_valid_out === 1'b0)
            else $fatal(1, "Invalid B: valid forwarding failed");

        $display("PASS: invalid B");

        // Test 6: clear overrides otherwise-valid multiplication.
        @(negedge clk);
        clear      = 1'b1;
        a_in       = 8'sd5;
        b_in       = 8'sd2;
        a_valid_in = 1'b1;
        b_valid_in = 1'b1;

        @(posedge clk);
        #1;

        assert (acc === 32'sd0)
            else $fatal(1, "Clear: acc should be zero");

        assert (a_out === 8'sd0 && b_out === 8'sd0 &&
                a_valid_out === 1'b0 && b_valid_out === 1'b0)
            else $fatal(1, "Clear: forwarded outputs should be zero");

        $display("PASS: clear priority");

        // Test 7: operation resumes after clear.
        @(negedge clk);
        clear = 1'b0;
        a_in  = -8'sd2;
        b_in  = -8'sd5;

        @(posedge clk);
        #1;

        assert (acc === 32'sd10)
            else $fatal(1, "After clear: expected 10, got %0d", acc);

        $display("PASS: operation after clear");
        $display("ALL TESTS PASSED");
        $finish;
    end

endmodule