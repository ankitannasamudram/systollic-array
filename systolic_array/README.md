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

This is the compute interface; the Ethernet transport and FPGA build
are still to be integrated.

## Simulation

From this directory:

```sh
python sim/run_sv_tests.py --sim verilator
python sim/run_cocotb.py --sim verilator
```

The cocotb regression uses NumPy as an independent signed integer
reference, checks 100 random matrix pairs with input gaps and output
stalls, and checks reset during loading, compute and stalled output.
The verified environment used cocotb 2.0.1, NumPy 2.3.5 and Verilator
5.054 (PyPI 5.54.0). Icarus is an alternate runner option but has not
been validated here. Hardware timing and resources are not yet measured.
