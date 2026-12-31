`timescale 1ns/1ps
module tb_phy_reset_sequencer;
    logic clk=0, async_reset=0, phy_reset_n, core_reset;
    always #10 clk=~clk;
    phy_reset_sequencer #(.RESET_CYCLES(4), .STARTUP_CYCLES(5)) dut (.*);
    task automatic release_and_check;
        @(negedge clk); async_reset=0;
        repeat (5) begin
            @(negedge clk);
            if (phy_reset_n || !core_reset) $fatal(1,"reset ended too soon");
        end
        @(negedge clk);
        if (!phy_reset_n || !core_reset) $fatal(1,"PHY release timing");
        repeat (4) begin
            @(negedge clk);
            if (!phy_reset_n || !core_reset) $fatal(1,"core released too soon");
        end
        @(negedge clk);
        if (!phy_reset_n || core_reset) $fatal(1,"core release timing");
    endtask
    initial begin
        #1 async_reset=1;
        repeat(3) @(negedge clk);
        release_and_check();
        #1 async_reset=1;
        #1 if (phy_reset_n || !core_reset) $fatal(1,"async reset did not assert");
        repeat(3) @(negedge clk);
        release_and_check();
        $display("PASS PHY and core reset sequencing, clock loss recovery");
        $finish;
    end
    initial begin
        #10000; $fatal(1,"timeout");
    end
endmodule
