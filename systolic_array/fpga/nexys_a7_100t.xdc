# Pin mapping: Digilent Nexys-A7-100T Master XDC, Ethernet and board clock.
foreach {port pin} {
    clk100mhz E3 cpu_reset_n C12
    eth_refclk D5 eth_rstn B3
    eth_crsdv D9 eth_rxerr C10
    eth_rxd[0] C11 eth_rxd[1] D10
    eth_txen B9 eth_txd[0] A10 eth_txd[1] A8
} {
    set_property PACKAGE_PIN $pin [get_ports $port]
    set_property IOSTANDARD LVCMOS33 [get_ports $port]
}
create_clock -name board_clk -period 10.000 [get_ports clk100mhz]
create_generated_clock -name phy_ref -source [get_pins refclk_forward/C] -divide_by 1 [get_ports eth_refclk]

# Initial timing budget from LAN8720A CLKIN timing: tOVAL=14 ns,
# tOHOLD=3 ns, tSU=4 ns, tIHOLD=1.5 ns. Allow 1 ns trace/skew margin.
# These external-delay estimates require validation on the actual board.
set rx_ports [get_ports {eth_rxd[*] eth_crsdv eth_rxerr}]
set tx_ports [get_ports {eth_txd[*] eth_txen}]
set_input_delay -clock phy_ref -max 15.0 $rx_ports
set_input_delay -clock phy_ref -min 2.0 $rx_ports
set_output_delay -clock phy_ref -max 5.0 $tx_ports
set_output_delay -clock phy_ref -min -2.5 $tx_ports

# The external reset button is asynchronous; release is synchronized by RTL.
set_false_path -from [get_ports cpu_reset_n]
# PHY reset is a slow asynchronous control, not an RMII data path.
set_false_path -to [get_ports eth_rstn]
set_property IOB TRUE $tx_ports
