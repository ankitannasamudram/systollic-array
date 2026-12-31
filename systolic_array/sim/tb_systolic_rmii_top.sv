`timescale 1ns/1ps
module tb_systolic_rmii_top;
    logic clk=0, reset=1;
    always #10 clk=~clk;
    logic [1:0] rmii_rxd=0, rmii_txd;
    logic rmii_crs_dv=0, rmii_rxerr=0, rmii_txen;
    systolic_rmii_top dut (.*);
    localparam logic [575:0] REQUEST = 576'h55555555555555d502000000000102000000000988b501010123f800f901fa02fb03fc04fd05fe06ff0700080109020a030b040c050d060e070f0000000000000000000071582b84;
    localparam logic [751:0] EXPECTED = 752'h55555555555555d502000000000902000000000188b501810123ffffff78ffffff5effffff44ffffff2affffffd8ffffffceffffffc4ffffffba000000380000003e000000440000004a00000098000000ae000000c4000000da201d4688;

    task automatic send_frame(input bit corrupt, input bit error, input bit toggle_tail);
        logic [7:0] data_byte;
        for (int i=0;i<72;i++) begin
            data_byte=REQUEST[575-8*i -: 8];
            if(corrupt && i==71) data_byte ^= 8'h01;
            for(int j=0;j<4;j++) begin
                @(negedge clk);
                rmii_crs_dv=!(toggle_tail && i>=70 && j%2==0);
                rmii_rxd=data_byte[2*j+:2];
                rmii_rxerr=error && i==40 && j==2;
            end
        end
        @(negedge clk); rmii_crs_dv=0; rmii_rxd=0; rmii_rxerr=0;
    endtask

    task automatic expect_silence;
        repeat(700) begin
            @(posedge clk);
            if(rmii_txen) $fatal(1,"response to invalid frame");
        end
    endtask

    task automatic expect_response;
        logic [7:0] data_byte;
        do @(posedge clk); while(!rmii_txen);
        for(int i=0;i<94;i++) begin
            data_byte=EXPECTED[751-8*i -: 8];
            for(int j=0;j<4;j++) begin
                if(!rmii_txen || rmii_txd !== data_byte[2*j+:2])
                    $fatal(1,"wire mismatch byte %0d dibit %0d",i,j);
                @(posedge clk);
            end
        end
        repeat(48) begin
            if(rmii_txen) $fatal(1,"missing interframe gap");
            @(posedge clk);
        end
    endtask

    initial begin
        repeat(3) @(negedge clk); reset=0;
        repeat(4) @(negedge clk);
        send_frame(1,0,0); expect_silence();
        send_frame(0,1,0); expect_silence();
        $display("PASS FCS and RX error rejection");
        send_frame(0,0,0); expect_response();
        $display("PASS complete wire response including preamble and FCS");
        send_frame(0,0,1); expect_response();
        $display("PASS CRS_DV tail toggling");
        $finish;
    end
    initial begin
        #200000; $fatal(1,"timeout");
    end
endmodule
