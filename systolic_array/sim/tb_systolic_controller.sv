`timescale 1ns/1ps

module tb_systolic_controller;
    logic clk = 0;
    logic reset, in_valid, in_ready, out_valid, out_ready;
    logic signed [7:0] in_a, in_b;
    logic signed [31:0] out_data;
    logic signed [7:0] a [0:3][0:3], b [0:3][0:3];

    systolic_controller dut (.*);
    always #5 clk = ~clk;

    task automatic send_frame(input bit gaps);
        for (int i = 0; i < 16; i++) begin
            @(negedge clk);
            if (gaps && i % 3 == 0) begin
                in_valid = 0;
                @(posedge clk);
                @(negedge clk);
            end
            assert (in_ready && !out_valid) else $fatal(1, "not accepting operand %0d", i);
            in_valid = 1;
            in_a = a[i/4][i%4];
            in_b = b[i/4][i%4];
            @(posedge clk);
            #1;
        end
        @(negedge clk);
        in_valid = 0;
        assert (!in_ready) else $fatal(1, "input accepted during compute");
    endtask

    task automatic receive_frame(input bit stalls);
        int expected;
        // START clear + seven injection + three drain edges.
        for (int i = 0; i < 11; i++) begin
            assert (!out_valid && !in_ready) else $fatal(1, "early result at %0d", i);
            @(posedge clk);
            #1;
            @(negedge clk);
        end
        assert (out_valid) else $fatal(1, "late result");
        for (int i = 0; i < 16; i++) begin
            expected = 0;
            for (int k = 0; k < 4; k++)
                expected += int'(a[i/4][k]) * int'(b[k][i%4]);
            if (stalls && i % 3 == 0) begin
                out_ready = 0;
                repeat (3) begin
                    assert (out_valid && out_data === expected && !in_ready)
                        else $fatal(1, "unstable stalled result %0d", i);
                    @(posedge clk);
                    #1;
                    @(negedge clk);
                end
            end
            out_ready = 1;
            assert (out_valid && out_data === expected)
                else $fatal(1, "result %0d expected %0d got %0d", i, expected, out_data);
            @(posedge clk);
            #1;
            @(negedge clk);
        end
        out_ready = 0;
        assert (in_ready && !out_valid) else $fatal(1, "did not return to LOAD");
    endtask

    task automatic reset_dut;
        @(negedge clk);
        reset = 1;
        in_valid = 0;
        out_ready = 0;
        @(posedge clk);
        #1;
        assert (!in_ready && !out_valid) else $fatal(1, "handshake during reset");
        @(negedge clk);
        reset = 0;
    endtask

    initial begin
        reset = 1;
        in_valid = 0;
        out_ready = 0;
        in_a = 0;
        in_b = 0;
        reset_dut();
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 4; j++) begin
                a[i][j] = 8'(i*7-j*5-3);
                b[i][j] = (i == j) ? 8'sd1 : 8'sd0;
            end
        send_frame(0);
        receive_frame(0);
        $display("PASS: identity and exact compute latency");

        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 4; j++) begin
                a[i][j] = (j%2 == 0) ? -8'sd128 : 8'sd127;
                b[i][j] = 8'(i*13+j*9-20);
            end
        send_frame(1);
        receive_frame(1);
        $display("PASS: signed extremes, input gaps and output stalls");

        send_frame(0);
        repeat (3) @(posedge clk);
        reset_dut();
        send_frame(0);
        receive_frame(1);
        $display("PASS: compute reset and fresh frame");
        $display("ALL CONTROLLER TESTS PASSED");
        $finish;
    end
endmodule
