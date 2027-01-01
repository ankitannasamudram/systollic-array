"""Raw Ethernet protocol for the 4x4 matrix accelerator."""
import argparse
import socket
import struct
import sys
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
    if not isinstance(request_id, (int, np.integer)) or not 0 <= request_id <= 0xFFFF:
        raise ValueError("request ID must be an unsigned 16-bit integer")
    operands = np.stack([a.flat, b.flat], axis=1).astype(np.int8).tobytes()
    return HEADER.pack(destination, source, ETHERTYPE, 1, 1, request_id) + operands + bytes(10)


def decode_response(frame, source, request_id, destination=FPGA_MAC):
    if len(frame) != 82:
        raise ValueError("incorrect response length")
    if HEADER.unpack_from(frame) != (source, destination, ETHERTYPE, 1, 0x81, request_id):
        raise ValueError("response header or request ID mismatch")
    return np.array(struct.unpack_from("!16i", frame, HEADER.size), dtype=np.int32).reshape(4, 4)


def _multiply_packet(interface, a, b, request_id, timeout):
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
            try:
                frame = sock.recv(2048)
            except socket.timeout as exc:
                raise TimeoutError("no matching response") from exc
            try:
                return decode_response(frame, source, request_id)
            except ValueError:
                continue


def _scapy_api():
    try:
        from scapy import all as scapy
    except ImportError as exc:
        raise RuntimeError("Scapy transport requires scapy and, on Windows, Npcap") from exc
    return scapy


def _multiply_scapy(interface, a, b, request_id, timeout):
    scapy = _scapy_api()
    source = bytes.fromhex(scapy.get_if_hwaddr(interface).replace(":", ""))
    request = encode_request(a, b, source, request_id)

    def matches(packet):
        try:
            decode_response(bytes(packet), source, request_id)
            return True
        except ValueError:
            return False

    # Open capture before injecting a frame so an immediate reply is not lost.
    packets = scapy.sniff(
        iface=interface, filter=f"ether proto 0x{ETHERTYPE:04x}", count=1,
        timeout=timeout, lfilter=matches, store=True,
        started_callback=lambda: scapy.sendp(scapy.Ether(request), iface=interface, verbose=False),
    )
    if not packets:
        raise TimeoutError("no matching response")
    return decode_response(bytes(packets[0]), source, request_id)


def multiply(interface, a, b, request_id=1, timeout=2.0, transport="auto"):
    """One outstanding request; use AF_PACKET on Linux or Scapy/Npcap on Windows."""
    if not np.isfinite(timeout) or timeout <= 0:
        raise ValueError("timeout must be positive and finite")
    if transport == "auto":
        transport = "packet" if sys.platform.startswith("linux") else "scapy"
    if transport == "packet":
        if not hasattr(socket, "AF_PACKET"):
            raise RuntimeError("AF_PACKET is only available on Linux; use --transport scapy")
        return _multiply_packet(interface, a, b, request_id, timeout)
    if transport == "scapy":
        return _multiply_scapy(interface, a, b, request_id, timeout)
    raise ValueError(f"unknown transport: {transport}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("interface", nargs="?", help="wired Ethernet interface connected to FPGA")
    parser.add_argument("--transport", choices=("auto", "packet", "scapy"), default="auto")
    parser.add_argument("--list-interfaces", action="store_true", help="show Scapy interface names")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--count", type=int, default=1)
    parser.add_argument("--timeout", type=float, default=2.0)
    args = parser.parse_args()
    if args.list_interfaces:
        _scapy_api().conf.ifaces.show()
        return
    if not args.interface:
        parser.error("provide an Ethernet interface or --list-interfaces")
    if args.count <= 0:
        parser.error("--count must be positive")
    rng = np.random.default_rng(args.seed)
    times = []
    for i in range(args.count):
        a, b = (rng.integers(-128, 128, (4, 4), dtype=np.int16) for _ in range(2))
        start = time.perf_counter()
        result = multiply(args.interface, a, b, i & 0xFFFF, args.timeout, args.transport)
        times.append((time.perf_counter() - start) * 1e6)
        expected = a.astype(np.int64) @ b.astype(np.int64)
        np.testing.assert_array_equal(result, expected)
        if args.count == 1:
            print(result)
    print(f"PASS: {args.count} FPGA result(s) match NumPy")
    print(f"Host-observed RTT (includes software and capture overhead): "
          f"min {min(times):.1f}, median {np.median(times):.1f}, max {max(times):.1f} us")


if __name__ == "__main__":
    main()
