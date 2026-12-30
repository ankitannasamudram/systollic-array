import cocotb
from cocotb.triggers import Timer
import numpy as np


async def tick(dut, *, reset=0, valid=0, a=0, b=0, ready=0):
    dut.clk.value = 0
    dut.reset.value = reset
    dut.in_valid.value = valid
    dut.in_a.value = int(a)
    dut.in_b.value = int(b)
    dut.out_ready.value = ready
    await Timer(5, unit="ns")
    signals = (int(dut.in_ready.value), int(dut.out_valid.value),
               dut.out_data.value.to_signed())
    dut.clk.value = 1
    await Timer(5, unit="ns")
    return signals


async def send(dut, a, b, rng, gaps=True):
    for x, y in zip(a.flat, b.flat):
        if gaps:
            for _ in range(int(rng.integers(0, 4))):
                assert (await tick(dut))[0:2] == (1, 0)
        assert (await tick(dut, valid=1, a=x, b=y))[0:2] == (1, 0)


async def receive(dut, expected, rng, stalls=True):
    # The first result becomes valid after 11 edges from the last input.
    for _ in range(11):
        assert (await tick(dut, ready=1))[0:2] == (0, 0)
    for value in expected.flat:
        if stalls:
            for _ in range(int(rng.integers(0, 6))):
                assert (await tick(dut, ready=0)) == (0, 1, int(value))
        assert (await tick(dut, ready=1)) == (0, 1, int(value))


def random_matrix(rng):
    return rng.integers(-128, 128, size=(4, 4), dtype=np.int16)


@cocotb.test()
async def random_matrix_regression(dut):
    rng = np.random.default_rng(42027)
    await tick(dut, reset=1)
    for frame in range(100):
        a, b = random_matrix(rng), random_matrix(rng)
        expected = a.astype(np.int64) @ b.astype(np.int64)
        await send(dut, a, b, rng, gaps=(frame != 0))
        await receive(dut, expected, rng, stalls=(frame != 0))
    assert (await tick(dut))[0:2] == (1, 0)
    dut._log.info("100 signed random frames, 1600 outputs checked (seed 42027)")


@cocotb.test()
async def abort_and_restart(dut):
    rng = np.random.default_rng(42028)
    for stage in ("partial load", "compute", "stalled output"):
        await tick(dut, reset=1)
        a, b = random_matrix(rng), random_matrix(rng)
        if stage == "partial load":
            for x, y in zip(a.flat[:5], b.flat[:5]):
                assert (await tick(dut, valid=1, a=x, b=y))[0:2] == (1, 0)
        else:
            await send(dut, a, b, rng, gaps=False)
            for _ in range(4 if stage == "compute" else 11):
                assert (await tick(dut, ready=0))[0:2] == (0, 0)
            if stage == "stalled output":
                assert (await tick(dut, ready=0))[0:2] == (0, 1)
        assert (await tick(dut, reset=1, valid=1, ready=1))[0:2] == (0, 0)
        a, b = random_matrix(rng), random_matrix(rng)
        await send(dut, a, b, rng)
        await receive(dut, a.astype(np.int64) @ b.astype(np.int64), rng)
        assert (await tick(dut))[0:2] == (1, 0)
        dut._log.info("PASS reset during %s and restart", stage)
