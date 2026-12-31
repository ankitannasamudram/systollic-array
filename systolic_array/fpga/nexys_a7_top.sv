module nexys_a7_top (
    input logic clk100mhz,
    input logic cpu_reset_n,
    input logic [1:0] eth_rxd,
    input logic eth_crsdv,
    input logic eth_rxerr,
    output wire eth_refclk,
    output wire eth_rstn,
    output logic [1:0] eth_txd,
    output logic eth_txen
);
    wire clk50_unbuffered, clk50, feedback, feedback_buf, locked;
    wire core_reset;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(10.0), .CLKOUT0_DIVIDE_F(20.0)
    ) clocks (
        .CLKIN1(clk100mhz), .CLKFBIN(feedback_buf), .CLKFBOUT(feedback),
        .CLKOUT0(clk50_unbuffered), .LOCKED(locked),
        .RST(!cpu_reset_n), .PWRDWN(1'b0)
    );
    BUFG fb_buf (.I(feedback), .O(feedback_buf));
    BUFG rmii_clk_buf (.I(clk50_unbuffered), .O(clk50));
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) refclk_forward (
        .Q(eth_refclk), .C(clk50), .CE(1'b1),
        .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0)
    );

    phy_reset_sequencer startup (
        .clk(clk50), .async_reset(!cpu_reset_n || !locked),
        .phy_reset_n(eth_rstn), .core_reset(core_reset)
    );

    (* IOB = "TRUE" *) logic [1:0] rxd_reg;
    (* IOB = "TRUE" *) logic crsdv_reg, rxerr_reg;
    wire [1:0] txd_core;
    wire txen_core;
    // Keep every RMII input/output aligned through the same I/O register stage.
    always_ff @(posedge clk50) begin
        rxd_reg <= eth_rxd;
        crsdv_reg <= eth_crsdv;
        rxerr_reg <= eth_rxerr;
        eth_txd <= txd_core;
        eth_txen <= txen_core;
    end

    systolic_rmii_top accelerator (
        .clk(clk50), .reset(core_reset), .rmii_rxd(rxd_reg),
        .rmii_crs_dv(crsdv_reg), .rmii_rxerr(rxerr_reg),
        .rmii_txd(txd_core), .rmii_txen(txen_core)
    );
endmodule
