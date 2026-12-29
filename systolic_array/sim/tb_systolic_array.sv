`timescale 1ns/1ps

module tb_systolic_array;

    localparam N = 4;
    logic clk = 0;
    logic reset, clear;

    logic signed [7:0] a_in [0:N-1];
    logic signed [7:0] b_in [0:N-1];
    logic a_valid_in [0:N-1];
    logic b_valid_in [0:N-1];
    wire signed [31:0] acc [0:N-1][0:N-1];

    logic signed [7:0] a [0:N-1][0:N-1];
    logic signed [7:0] b [0:N-1][0:N-1];

    systolic_array_4x4 #(.N(N)) dut (
        .clk(clk), .reset(reset), .clear(clear),
        .a_in(a_in), .a_valid_in(a_valid_in),
        .b_in(b_in), .b_valid_in(b_valid_in),
        .acc(acc)
    );

    always #5 clk = ~clk;

    task automatic idle_inputs;
        for (int i = 0; i < N; i++) begin
            a_in[i] = 0;
            b_in[i] = 0;
            a_valid_in[i] = 0;
            b_valid_in[i] = 0;
        end
    endtask

    task automatic check_zero;
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++)
                assert (acc[i][j] === 32'sd0)
                    else $fatal(1, "PE %0d,%0d was not cleared", i, j);
    endtask

    task automatic check_matrix(input string test_name);
        int k;
        int signed expected;

        @(negedge clk);
        clear = 1;
        idle_inputs();
        @(posedge clk);
        #1;
        check_zero();

        // Stagger row i and column j by i and j cycles.
        // The final product reaches PE (N-1,N-1) at cycle 3*N-3.
        for (int t = 0; t <= 3*N-3; t++) begin
            @(negedge clk);
            clear = 0;
            idle_inputs();

            for (int i = 0; i < N; i++) begin
                k = t - i;
                if (k >= 0 && k < N) begin
                    a_in[i] = a[i][k];
                    a_valid_in[i] = 1;
                    b_in[i] = b[k][i];
                    b_valid_in[i] = 1;
                end
            end

            @(posedge clk);
            #1;
        end

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                expected = 0;
                for (int c = 0; c < N; c++)
                    expected += int'(a[i][c]) * int'(b[c][j]);

                assert (acc[i][j] === expected)
                    else $fatal(1, "%s: C[%0d][%0d] expected %0d got %0d",
                                test_name, i, j, expected, acc[i][j]);
            end
        end

        @(negedge clk);
        idle_inputs();
        $display("PASS: %s", test_name);
    endtask

    initial begin
        reset = 1;
        clear = 0;
        idle_inputs();

        @(posedge clk);
        #1;
        check_zero();
        @(negedge clk);
        reset = 0;

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                a[i][j] = 8'(i*N+j-8);
                b[i][j] = (i == j) ? 8'sd1 : 8'sd0;
            end
        end
        check_matrix("identity matrix");

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                a[i][j] = 8'(i*7-j*5-3);
                b[i][j] = 8'(j*11-i*4+2);
            end
        end
        check_matrix("signed matrix multiply");

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                a[i][j] = (j % 2 == 0) ? -8'sd128 : 8'sd127;
                b[i][j] = (j % 2 == 0) ? 8'sd127 : -8'sd128;
            end
        end
        check_matrix("signed boundary operands");

        $display("ALL ARRAY TESTS PASSED");
        $finish;
    end

endmodule
