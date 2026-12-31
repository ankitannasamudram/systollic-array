"""Raw Ethernet protocol for the 4x4 matrix accelerator."""
import argparse
import socket
import struct
import time

import numpy as np

ETHERTYPE = 0x88B5
FPGA_MAC = bytes.fromhex("020000000001")
HEADER = struct.Struct("!6s6sHBBH")


def encode_request(a, b, source, request_id, destination=FPGA_MAC):
    a, b = np.asarray(a), np.asarray(b)
    if a.shape != (4, 4) or b.shape != (4, 4):
        raise ValueError("expected two 4x4 matrices")
    for matrix in (a, b):
        if not np.issubdtype(matrix.dtype, np.integer) or np.any(matrix < -128) or np.any(matrix > 127):
            raise ValueError("operands must be signed INT8 integers")
    if len(source) != 6 or len(destination) != 6 or source[0] & 1:
        raise ValueError("expected six-byte MACs and a unicast source")
    operands = np.stack([a.flat, b.flat], axis=1).astype(np.int8).tobytes()
    return HEADER.pack(destination, source, ETHERTYPE, 1, 1, request_id) + operands + bytes(10)


def decode_response(frame, source, request_id, destination=FPGA_MAC):
    if len(frame) != 82:
        raise ValueError("incorrect response length")
    if HEADER.unpack_from(frame) != (source, destination, ETHERTYPE, 1, 0x81, request_id):
        raise ValueError("response header or request ID mismatch")
    return np.array(struct.unpack_from("!16i", frame, HEADER.size), dtype=np.int32).reshape(4, 4)


def multiply(interface, a, b, request_id=1, timeout=2.0):
    """Linux AF_PACKET; requires CAP_NET_RAW or elevated privileges."""
    with socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(ETHERTYPE)) as sock:
        sock.bind((interface, ETHERTYPE))
        source = sock.getsockname()[4]
        sock.send(encode_request(a, b, source, request_id))
        deadline = time.monotonic() + timeout
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("no matching response")
            sock.settimeout(remaining)
            frame = sock.recv(2048)
            try:
                return decode_response(frame, source, request_id)
            except ValueError:
                continue


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("interface", help="Linux Ethernet interface connected to FPGA")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    rng = np.random.default_rng(args.seed)
    a, b = (rng.integers(-128, 128, (4, 4), dtype=np.int16) for _ in range(2))
    result = multiply(args.interface, a, b)
    expected = a.astype(np.int64) @ b.astype(np.int64)
    np.testing.assert_array_equal(result, expected)
    print(result)
    print("PASS: FPGA result matches NumPy")
