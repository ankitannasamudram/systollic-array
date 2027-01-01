# 4x4 systolic array

The compute core multiplies two 4x4 signed INT8 matrices and returns a
4x4 signed INT32 matrix. The 16 PEs keep their own accumulators, forwarding
A to the right and B down. The input scheduler staggers each lane by its
row or column index.

## Controller interface

The controller accepts 16 pairs of A and B operands in row-major order
(one pair per cycle when `in_valid && in_ready`). The source must hold
a pair stable until accepted. It clears the grid and starts the scheduler
one cycle after the final pair is accepted.

Seven injection cycles are followed by three drain cycles. The first
result becomes valid 11 rising edges after the final input handshake,
including the clear/start edge. Results are emitted in row-major order
and remain stable while `out_valid && !out_ready`. The controller accepts
a new frame after the final output handshake. Synchronous reset discards
any partial frame.

## Ethernet frame interface

`ethernet_matrix_bridge.sv` wraps the same controller with a single
outstanding request. It accepts complete Ethernet II frames, without
preamble or FCS, over a byte stream (`rx_valid/rx_ready/rx_last`).
`rx_error` marks a bad frame, including bad FCS reported by the MAC.
Nothing is computed until the full request passes validation. A frame
source must respect ready and preserve frame boundaries. The response
uses `tx_valid/tx_ready/tx_last`; it can pause between any two bytes.
A physical MAC must buffer a complete response before serialization so
wire transmission never stalls.

All multibyte fields use network byte order:

| Offset | Request (60 bytes) | Response (82 bytes) |
|---|---|---|
| 0–5 | FPGA MAC (default 02:00:00:00:00:01) | Host MAC |
| 6–11 | Host unicast MAC | FPGA MAC |
| 12–13 | Experimental EtherType 0x88B5 | Same |
| 14 | Version 1 | Version 1 |
| 15 | Opcode 0x01 | Opcode 0x81 |
| 16–17 | Request ID | Echoed request ID |
| 18 onward | 16 interleaved signed INT8 A/B pairs, row-major; 10 padding bytes | 16 signed INT32 results, row-major |

A request with a bad destination, multicast source, type, version,
opcode, length or receive error is discarded silently. No VLAN, IP,
UDP or retransmission layer is implemented. The host must wait for
the response before sending the next request. The byte-level bridge is wrapped by the RMII transport below; board timing
and physical link validation remain separate milestones.

`host/ethernet_host.py` encodes and decodes this protocol. After board
bring-up, run it on Linux with raw socket permissions and the correct
Ethernet interface, for example `python host/ethernet_host.py eth0`.
For Windows, install [Npcap](https://npcap.com/) and Scapy
(`python -m pip install scapy numpy`). List interface names and choose
the physical wired adapter:

```powershell
python host/ethernet_host.py --list-interfaces
python host/ethernet_host.py "Ethernet" --transport scapy --count 10
```

The Scapy backend starts packet capture before sending and rejects
unrelated frames or IDs. The Linux AF_PACKET backend remains the default
on Linux. The repeated-request mode compares every result with NumPy
and prints host-observed round-trip time (including software overhead).
Host codec and transport control flow are unit tested with mocked
network calls; physical raw Ethernet exchange (including Windows/Npcap)
has not yet been verified.

## 100 Mb/s RMII transport

`systolic_rmii_top.sv` connects the frame bridge to `rmii_matrix_mac.sv`.
The MAC accepts only the fixed 60-byte request (plus FCS), validates the
reflected Ethernet CRC-32 before delivery, and stores a complete 82-byte
response before sending preamble/SFD, payload, FCS and a 96-bit interframe
gap. Doubled CRS_DV tail signaling is handled at nibble boundaries.
This is a single-request application transport, not a general-purpose MAC.

The MAC, controller and array use one 50 MHz RMII domain in this version,
so there is no asynchronous data FIFO between them. A faster independent
compute domain would require CDC FIFOs and reset synchronization.
The PHY must negotiate 100 Mb/s full duplex; 10 Mb/s, half duplex, MDIO
configuration, and board clock/IO timing closure are not yet supported
or verified. No hardware link, FPGA utilization or achieved clock rate
has been measured. See the [Nexys A7 reference manual](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf)
and [LAN8720A datasheet](https://www.mouser.com/datasheet/3/282/1/LAN8720A-LAN8720Ai-Data-Sheet-DS00002165.pdf).

## Simulation

From this directory:

```sh
python -m pytest -q host/tests
python sim/run_sv_tests.py --sim verilator
python sim/run_cocotb.py --sim verilator
python sim/run_cocotb.py --sim verilator --test ethernet
python sim/run_cocotb.py --sim verilator --test rmii
```

The byte-level Ethernet and wire-level RMII cocotb tests use the host codec
and independently compare signed matrix results with NumPy; the RMII test
also checks preamble/FCS with Python zlib. The compute cocotb regression uses NumPy as an independent signed integer
reference, checks 100 random matrix pairs with input gaps and output
stalls, and checks reset during loading, compute and stalled output.
The verified environment used cocotb 2.0.1, NumPy 2.3.5 and Verilator
5.054 (PyPI 5.54.0). Icarus is an alternate runner option but has not
been validated here. Hardware timing and resources are not yet measured.
