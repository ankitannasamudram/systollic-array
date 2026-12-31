module phy_reset_sequencer #(
    parameter integer RESET_CYCLES = 500000,
    parameter integer STARTUP_CYCLES = 500000
)(
    input logic clk,
    input logic async_reset,
    output logic phy_reset_n,
    output logic core_reset
);
    localparam integer MAX_CYCLES = RESET_CYCLES + STARTUP_CYCLES;
    localparam integer WIDTH = $clog2(MAX_CYCLES+1);
    (* ASYNC_REG = "TRUE" *) logic [1:0] rst_sync;
    logic [WIDTH-1:0] count;

    // Assert immediately when the clock is lost; release synchronously.
    always_ff @(posedge clk or posedge async_reset) begin
        if (async_reset) rst_sync <= 2'b11;
        else rst_sync <= {rst_sync[0], 1'b0};
    end
    always_ff @(posedge clk) begin
        if (rst_sync[1]) count <= 0;
        else if (count != WIDTH'(MAX_CYCLES)) count <= count + 1'b1;
    end
    assign phy_reset_n = !rst_sync[1] && count >= WIDTH'(RESET_CYCLES);
    assign core_reset = rst_sync[1] || count < WIDTH'(MAX_CYCLES);
endmodule
