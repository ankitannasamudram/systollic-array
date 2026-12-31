# Nexys A7-100T bring-up (draft, not hardware verified)

The board wrapper supplies the LAN8720A with a forwarded 50 MHz clock
from the 100 MHz board oscillator. It keeps the PHY in reset for 10 ms
after clock lock, then waits another 10 ms before releasing the compute
core. The 50 MHz clock is shared by the MAC and accelerator, avoiding an
asynchronous data crossing. The reset sequencer has a directed SV test.

Run from `systolic_array` in a Vivado shell:

```sh
vivado -mode batch -source fpga/build.tcl
```

This creates timing, utilization, DRC and check_timing reports under
`fpga/build`. The wrapper, MMCM/ODDR clock forwarding, XDC and build Tcl
have not been synthesized or placed/routed in Vivado. Review the initial
external timing estimates and report all setup/hold, unconstrained
paths and DRC issues before using the bitstream.

The PHY autonegotiates; the current MAC requires **100 Mb/s full duplex**.
Configure the connected link partner to advertise only 100BASE-TX full
duplex and verify the negotiated mode. There is no MDIO speed/duplex
management in this version. After a successful build and programming,
connect the host Ethernet port and run:

```sh
python host/ethernet_host.py eth0
```

Use the actual Linux interface name and authorized raw socket permissions.
A successful NumPy comparison is the first physical-link acceptance test.
Try repeated random seeds before measuring latency. No board result,
resource count or timing closure is claimed yet.

Pin mapping: [Digilent master XDC](https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-100T-Master.xdc).
Clocking: [Nexys A7 reference manual](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf).
RMII timing: LAN8720A data sheet DS00002165C, table 5-11 (CLKIN mode).
The board manual's phase recommendation is specifically for its MII-to-RMII
IP example; actual phase and I/O timing for this custom forwarding design
must be checked independently.
