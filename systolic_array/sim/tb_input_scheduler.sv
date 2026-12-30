`timescale 1ns/1ps

module tb_input_scheduler;
    localparam N = 4;
    logic clk = 0;
    logic reset, clear, start;
    logic busy, done;
    logic signed [7:0] a [0:N-1][0:N-1];
    logic signed [7:0] b [0:N-1][0:N-1];
    wire signed [7:0] a_in [0:N-1], b_in [0:N-1];
    wire a_valid_in [0:N-1], b_valid_in [0:N-1];
    wire signed [31:0] acc [0:N-1][0:N-1];

    input_scheduler #(.N(N)) scheduler (
        .clk(clk), .reset(reset), .start(start), .a(a), .b(b),
        .busy(busy), .done(done), .a_in(a_in), .b_in(b_in),
        .a_valid_in(a_valid_in), .b_valid_in(b_valid_in)
    );

    systolic_array_4x4 #(.N(N)) grid (
        .clk(clk), .reset(reset), .clear(clear),
        .a_in(a_in), .b_in(b_in), .a_valid_in(a_valid_in),
        .b_valid_in(b_valid_in), .acc(acc)
    );

    always #5 clk = ~clk;

    task automatic check_idle;
        for (int i = 0; i < N; i++) begin
            assert (!a_valid_in[i] && !b_valid_in[i])
                else $fatal(1, "lane %0d valid while idle", i);
            assert (a_in[i] == 0 && b_in[i] == 0)
                else $fatal(1, "nonzero idle lane %0d", i);
        end
    endtask

    task automatic check_cycle(input int t);
        int k;
        for (int i = 0; i < N; i++) begin
            k = t-i;
            if (k >= 0 && k < N) begin
                assert (a_valid_in[i] && b_valid_in[i])
                    else $fatal(1, "missing valid at t=%0d lane=%0d", t, i);
                assert (a_in[i] === a[i][k] && b_in[i] === b[k][i])
                    else $fatal(1, "incorrect operand at t=%0d lane=%0d", t, i);
            end
            else begin
                assert (!a_valid_in[i] && !b_valid_in[i] && a_in[i] == 0 && b_in[i] == 0)
                    else $fatal(1, "unexpected operand at t=%0d lane=%0d", t, i);
            end
        end
    endtask

    task automatic check_matrix;
        int signed expected;
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                expected = 0;
                for (int k = 0; k < N; k++)
                    expected += int'(a[i][k]) * int'(b[k][j]);
                assert (acc[i][j] === expected)
                    else $fatal(1, "C[%0d][%0d] expected %0d got %0d", i, j, expected, acc[i][j]);
            end
    endtask

    task automatic run_matrix(input string name);
        @(negedge clk);
        clear = 1;
        start = 1;
        @(posedge clk);
        #1;
        assert (busy && !done) else $fatal(1, "start not accepted");

        for (int t = 0; t <= 2*N-2; t++) begin
            @(negedge clk);
            clear = 0;
            start = (t == 2); // A start while busy must not restart the frame.
            assert (busy && !done) else $fatal(1, "early done at t=%0d", t);
            check_cycle(t);
            @(posedge clk);
            #1;
        end

        assert (!busy && done) else $fatal(1, "missing final done");
        check_idle();
        @(negedge clk);
        start = 0;
        // Remaining operands travel across the array after injection ends.
        repeat (N-1) begin
            @(posedge clk);
            #1;
            assert (!busy && !done) else $fatal(1, "done must be a pulse");
            check_idle();
        end
        check_matrix();
        repeat (2) @(posedge clk);
        #1;
        check_matrix();
        $display("PASS: %s", name);
    endtask

    initial begin
        reset = 1;
        clear = 0;
        start = 0;
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                a[i][j] = 8'(i*13-j*7-4);
                b[i][j] = 8'(i*9+j*5-12);
            end

        @(posedge clk);
        #1;
        assert (!busy && !done) else $fatal(1, "reset state");
        check_idle();
        @(negedge clk);
        reset = 0;
        start = 1;
        @(posedge clk);
        #1;
        check_cycle(0);
        @(negedge clk);
        start = 0;
        @(posedge clk);
        #1;
        check_cycle(1);
        @(negedge clk);
        reset = 1;
        @(posedge clk);
        #1;
        assert (!busy && !done) else $fatal(1, "reset failed during frame");
        check_idle();
        @(negedge clk);
        reset = 0;
        $display("PASS: reset during injection");

        run_matrix("signed matrix and start while busy");

        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                a[i][j] = (j % 2 == 0) ? -8'sd128 : 8'sd127;
                b[i][j] = (i % 2 == 0) ? -8'sd128 : 8'sd127;
            end
        run_matrix("signed extremes and consecutive frames");
        $display("ALL SCHEDULER TESTS PASSED");
        $finish;
    end
endmodule
