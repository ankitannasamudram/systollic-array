`timescale 1ns/1ps
module tb_ethernet_matrix_bridge;
    logic clk=0, reset=1;
    always #5 clk=~clk;
    logic rx_valid=0, rx_ready, rx_last=0, rx_error=0;
    logic [7:0] rx_data=0;
    logic tx_valid, tx_ready=0, tx_last;
    logic [7:0] tx_data;
    logic [7:0] request [0:60], expected [0:81];
    integer i, j, k, v;
    logic [31:0] word_value;
    ethernet_matrix_bridge dut (.*);

    task automatic send_frame(input int length, input bit error);
        for (int p=0; p<length; p++) begin
            @(negedge clk);
            rx_valid=1; rx_data=request[p]; rx_last=(p==length-1);
            rx_error=error && rx_last;
            do @(posedge clk); while(!rx_ready);
        end
        @(negedge clk); rx_valid=0; rx_last=0; rx_error=0;
    endtask

    task automatic reject_frame(input int length, input bit error);
        send_frame(length,error);
        repeat(25) begin
            @(posedge clk);
            if (!rx_ready || tx_valid) $fatal(1,"invalid frame accepted");
        end
    endtask

    task automatic receive_frame;
        for(int p=0;p<82;p++) begin
            @(negedge clk); tx_ready=0;
            do @(posedge clk); while(!tx_valid);
            repeat(2) begin
                if(tx_data !== expected[p] || tx_last !== (p==81) || !tx_valid)
                    $fatal(1,"stalled byte mismatch at %0d: got %h want %h",p,tx_data,expected[p]);
                @(posedge clk);
            end
            @(negedge clk); tx_ready=1;
            @(posedge clk);
            if(!tx_valid || tx_data !== expected[p] || tx_last !== (p==81))
                $fatal(1,"output mismatch %0d",p);
        end
        @(negedge clk); tx_ready=0;
        if(!rx_ready || tx_valid) $fatal(1,"bridge not idle after frame");
    endtask

    initial begin
        for(i=0;i<61;i++) request[i]=0;
        request[0]=2; request[5]=1;
        request[6]=2; request[11]=9;
        request[12]='h88; request[13]='hB5; request[14]=1; request[15]=1;
        request[16]='hAB; request[17]='hCD;
        // A is -128..-113 and B is a signed pattern; compute independently.
        for(i=0;i<16;i++) begin
            request[18+2*i]=8'(-128+i);
            request[19+2*i]=8'(i-8);
        end
        for(i=0;i<6;i++) begin
            expected[i]=request[i+6]; expected[i+6]=request[i];
        end
        for(i=12;i<18;i++) expected[i]=request[i];
        expected[15]='h81;
        for(i=0;i<4;i++) for(j=0;j<4;j++) begin
            v=0;
            for(k=0;k<4;k++) v+=(-128+i*4+k)*(k*4+j-8);
            word_value=32'(v);
            for(k=0;k<4;k++) expected[18+4*(i*4+j)+k]=word_value[31-8*k -: 8];
        end
        repeat(3) @(negedge clk); reset=0;
        reject_frame(59,0);
        reject_frame(61,0);
        reject_frame(60,1);
        request[0]=3; reject_frame(60,0); request[0]=2;
        request[13]=0; reject_frame(60,0); request[13]='hB5;
        request[14]=2; reject_frame(60,0); request[14]=1;
        request[15]=2; reject_frame(60,0); request[15]=1;
        request[6]=3; reject_frame(60,0); request[6]=2;
        $display("PASS eight malformed frame cases");
        send_frame(60,0); receive_frame();
        $display("PASS signed result and stalled serializer");
        request[17]=8'h44; expected[17]=8'h44;
        send_frame(60,0); receive_frame();
        $display("PASS consecutive requests and echoed ID");
        send_frame(60,0);
        repeat(5) @(negedge clk); reset=1;
        repeat(2) @(negedge clk); reset=0;
        send_frame(60,0); receive_frame();
        $display("PASS reset and restart");
        $finish;
    end
    initial begin
        #100000; $fatal(1,"timeout");
    end
endmodule
