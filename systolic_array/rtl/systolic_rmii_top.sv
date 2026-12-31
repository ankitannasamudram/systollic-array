module systolic_rmii_top (
    input logic clk,
    input logic reset,
    input logic [1:0] rmii_rxd,
    input logic rmii_crs_dv,
    input logic rmii_rxerr,
    output logic [1:0] rmii_txd,
    output logic rmii_txen
);
    logic rx_valid, rx_ready, rx_last, rx_error;
    logic [7:0] rx_data;
    logic tx_valid, tx_ready, tx_last;
    logic [7:0] tx_data;

    rmii_matrix_mac mac (.*);
    ethernet_matrix_bridge bridge (.*);
endmodule
