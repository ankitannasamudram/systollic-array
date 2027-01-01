import struct
import sys
import zlib
from pathlib import Path

import cocotb
from cocotb.triggers import Timer
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "host"))
from ethernet_host import encode_request, decode_response

HOST = bytes.fromhex("020000000009")
PREAMBLE = bytes.fromhex("55555555555555d5")


def wire_frame(frame):
    return PREAMBLE + frame + struct.pack("<I", zlib.crc32(frame))


async def tick(dut, data=0, dv=0, error=0, reset=0):
    dut.clk.value = 0
    dut.reset.value = reset
    dut.rmii_rxd.value = data
    dut.rmii_crs_dv.value = dv
    dut.rmii_rxerr.value = error
    await Timer(10, unit="ns")
    sampled = int(dut.rmii_txen.value), int(dut.rmii_txd.value)
    dut.clk.value = 1
    await Timer(10, unit="ns")
    return sampled


async def send(dut, frame, toggle=0):
    for i, byte in enumerate(frame):
        for phase in range(4):
            dv = not (toggle and i >= len(frame)-toggle and phase % 2 == 0)
            assert not (await tick(dut, data=(byte>>(2*phase))&3, dv=dv))[0]
    for _ in range(2):
        assert not (await tick(dut))[0]


async def receive(dut):
    dibits = []
    for _ in range(1000):
        enable, data = await tick(dut)
        if enable:
            dibits.append(data)
        elif dibits:
            assert len(dibits) == 94*4
            frame = bytes(sum(dibits[i+j]<<(2*j) for j in range(4))
                          for i in range(0, len(dibits), 4))
            assert frame[:8] == PREAMBLE
            payload = frame[8:-4]
            assert frame[-4:] == struct.pack("<I", zlib.crc32(payload))
            # First idle cycle was sampled above.
            for _ in range(47):
                assert not (await tick(dut))[0]
            return payload
    raise AssertionError("no complete Ethernet wire response")


@cocotb.test()
async def wire_random_matrices(dut):
    rng = np.random.default_rng(52633)
    await tick(dut, reset=1)
    for _ in range(4):
        await tick(dut)
    for rid in range(40):
        a, b = (rng.integers(-128, 128, (4, 4), dtype=np.int16) for _ in range(2))
        frame = wire_frame(encode_request(a,b,HOST,rid))
        await send(dut, frame, toggle=rid%5)
        response = decode_response(await receive(dut), HOST, rid)
        np.testing.assert_array_equal(response, a.astype(np.int64) @ b.astype(np.int64))
    dut._log.info("40 wire frames, 640 signed results; CRC checked with zlib (seed 52633)")


@cocotb.test()
async def wire_truncated_and_corrupt(dut):
    await tick(dut, reset=1)
    for _ in range(4):
        await tick(dut)
    a = np.eye(4, dtype=np.int16)
    b = np.full((4,4), -128, dtype=np.int16)
    good = wire_frame(encode_request(a,b,HOST,88))
    for bad in (good[:-1], good[:-1]+bytes([good[-1]^0x80]),
                wire_frame(good[8:-4]+b"\0")):
        await send(dut, bad)
        for _ in range(600):
            assert not (await tick(dut))[0]
    await send(dut, good)
    np.testing.assert_array_equal(decode_response(await receive(dut),HOST,88), b)


@cocotb.test()
async def wire_latency_benchmark(dut):
    """Measure request/response cycle boundaries without host or PHY overhead."""
    rng = np.random.default_rng(52701)
    await tick(dut, reset=1)
    for _ in range(4):
        await tick(dut)
    measured = []
    for rid in range(16):
        a, b = (rng.integers(-128, 128, (4, 4), dtype=np.int16) for _ in range(2))
        request = wire_frame(encode_request(a, b, HOST, rid))
        cycle = 0
        for byte in request:
            for phase in range(4):
                assert not (await tick(dut, data=(byte>>(2*phase))&3, dv=1))[0]
                cycle += 1
        request_end = cycle
        first_tx = None
        response_dibits = []
        for _ in range(1000):
            enable, data = await tick(dut)
            if enable:
                if first_tx is None:
                    first_tx = cycle
                response_dibits.append(data)
            elif first_tx is not None:
                break
            cycle += 1
        assert first_tx is not None
        assert len(response_dibits) == 94 * 4
        response_end = cycle  # exclusive end of the final enabled dibit
        response = bytes(sum(response_dibits[i+j] << (2*j) for j in range(4))
                         for i in range(0, len(response_dibits), 4))
        assert response[:8] == PREAMBLE
        assert response[-4:] == struct.pack("<I", zlib.crc32(response[8:-4]))
        np.testing.assert_array_equal(decode_response(response[8:-4], HOST, rid),
                                      a.astype(np.int64) @ b.astype(np.int64))
        measured.append((request_end, first_tx-request_end,
                         response_end-first_tx, response_end))
        # No artificial idle beyond the single observed end-of-frame cycle.
        # The next request starts immediately on the independent RX lane.
    assert len(set(measured)) == 1, measured
    rx_cycles, turn_cycles, tx_cycles, total_cycles = measured[0]
    assert (rx_cycles, turn_cycles, tx_cycles, total_cycles) == (288, 160, 376, 824)
    dut._log.info("RMII BENCHMARK (16 sequential requests): RX=%d, turnaround=%d, TX=%d, total=%d cycles; %.3f us at 50 MHz",
                  rx_cycles, turn_cycles, tx_cycles, total_cycles, total_cycles*0.02)
