import sys
from pathlib import Path

import cocotb
from cocotb.triggers import Timer
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "host"))
from ethernet_host import encode_request, decode_response

HOST = bytes.fromhex("020000000009")


async def tick(dut, data=0, valid=0, last=0, error=0, ready=0, reset=0):
    dut.clk.value = 0
    dut.reset.value = reset
    dut.rx_data.value = data
    dut.rx_valid.value = valid
    dut.rx_last.value = last
    dut.rx_error.value = error
    dut.tx_ready.value = ready
    await Timer(5, unit="ns")
    signals = tuple(int(getattr(dut, n).value) for n in ("rx_ready", "tx_valid", "tx_data", "tx_last"))
    dut.clk.value = 1
    await Timer(5, unit="ns")
    return signals


async def send(dut, frame, rng, error=False):
    for i, byte in enumerate(frame):
        for _ in range(int(rng.integers(0, 3))):
            assert (await tick(dut))[0:2] == (1, 0)
        assert (await tick(dut, data=byte, valid=1, last=i==len(frame)-1,
                           error=error and i==len(frame)-1))[0:2] == (1, 0)


async def receive(dut, rng):
    result = bytearray()
    held = None
    for _ in range(1000):
        ready = int(rng.integers(0, 2))
        rx_ready, valid, data, last = await tick(dut, ready=ready)
        assert not rx_ready
        if held is not None:
            assert valid and (data, last) == held
        if valid and ready:
            result.append(data)
            held = None
            if last:
                assert len(result) == 82
                return bytes(result)
        elif valid:
            held = (data, last)
    raise AssertionError("timed out waiting for end of response")


@cocotb.test()
async def host_to_rtl_random(dut):
    rng = np.random.default_rng(52631)
    await tick(dut, reset=1)
    for rid in range(100):
        a, b = (rng.integers(-128, 128, (4, 4), dtype=np.int16) for _ in range(2))
        frame = encode_request(a, b, HOST, rid)
        await send(dut, frame, rng)
        response = await receive(dut, rng)
        np.testing.assert_array_equal(decode_response(response, HOST, rid),
                                      a.astype(np.int64) @ b.astype(np.int64))
    assert (await tick(dut))[0:2] == (1, 0)
    dut._log.info("100 Ethernet requests, 1600 signed results checked (seed 52631)")


@cocotb.test()
async def reject_and_recover(dut):
    rng = np.random.default_rng(52632)
    await tick(dut, reset=1)
    a = np.full((4, 4), -128, dtype=np.int16)
    b = a.copy()
    good = encode_request(a, b, HOST, 0xFFFF)
    for bad, error in ((good[:-1], False), (good+b"\0", False), (good, True),
                       (b"\xff"*6+good[6:], False), (good[:14]+b"\x02"+good[15:], False)):
        await send(dut, bad, rng, error)
        for _ in range(40):
            assert (await tick(dut, ready=1))[0:2] == (1, 0)
    await send(dut, good[:25], rng)
    await tick(dut, reset=1)
    await send(dut, good, rng)
    np.testing.assert_array_equal(decode_response(await receive(dut, rng), HOST, 0xFFFF),
                                  a.astype(np.int64) @ b.astype(np.int64))
