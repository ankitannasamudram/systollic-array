import struct
import sys
from pathlib import Path
from unittest.mock import Mock

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ethernet_host as host

MAC = bytes.fromhex("020000000009")
A = np.arange(-8, 8, dtype=np.int16).reshape(4, 4)
B = np.arange(16, dtype=np.int16).reshape(4, 4)
EXPECTED = A.astype(np.int64) @ B.astype(np.int64)


def response(rid=17):
    return host.HEADER.pack(MAC, host.FPGA_MAC, host.ETHERTYPE, 1, 0x81, rid) + struct.pack(
        "!16i", *EXPECTED.flat
    )


def test_codec_byte_order():
    frame = host.encode_request(A, B, MAC, 0x1234)
    assert len(frame) == 60
    assert frame[:18] == bytes.fromhex("02000000000102000000000988b501011234")
    assert frame[18:22] == bytes.fromhex("f800f901")
    assert frame[50:] == bytes(10)
    np.testing.assert_array_equal(host.decode_response(response(), MAC, 17), EXPECTED)


@pytest.mark.parametrize("bad", [np.zeros((2,2),dtype=int), np.full((4,4),128), np.zeros((4,4))])
def test_invalid_operands(bad):
    with pytest.raises(ValueError):
        host.encode_request(bad, B, MAC, 17)


@pytest.mark.parametrize("rid", [-1, 65536, 1.5])
def test_bad_id(rid):
    with pytest.raises(ValueError):
        host.encode_request(A, B, MAC, rid)


@pytest.mark.parametrize("frame", [response(18), response()[:-1], bytes(82)])
def test_reject_unrelated_response(frame):
    with pytest.raises(ValueError):
        host.decode_response(frame, MAC, 17)


def test_scapy_only_sends_after_capture_and_filters(monkeypatch):
    api = Mock()
    api.get_if_hwaddr.return_value = "02:00:00:00:00:09"
    api.Ether.side_effect = lambda frame: frame
    def sniff(**kwargs):
        assert kwargs["iface"] == "Ethernet"
        assert kwargs["filter"] == "ether proto 0x88b5"
        api.sendp.assert_not_called()
        kwargs["started_callback"]()
        api.sendp.assert_called_once_with(host.encode_request(A, B, MAC, 17),
                                         iface="Ethernet", verbose=False)
        assert not kwargs["lfilter"](response(18))
        assert not kwargs["lfilter"](b"junk")
        assert kwargs["lfilter"](response())
        return [response()]
    api.sniff.side_effect = sniff
    monkeypatch.setattr(host, "_scapy_api", lambda: api)
    np.testing.assert_array_equal(host.multiply("Ethernet", A, B, 17, transport="scapy"), EXPECTED)


def test_scapy_timeout(monkeypatch):
    api = Mock()
    api.get_if_hwaddr.return_value = "02:00:00:00:00:09"
    api.sniff.return_value = []
    monkeypatch.setattr(host, "_scapy_api", lambda: api)
    with pytest.raises(TimeoutError, match="no matching"):
        host.multiply("Ethernet", A, B, 17, transport="scapy")


@pytest.mark.skipif(not hasattr(host.socket, "AF_PACKET"), reason="Linux raw socket API")
def test_linux_filter_and_cleanup(monkeypatch):
    sock = Mock()
    sock.__enter__ = Mock(return_value=sock)
    sock.__exit__ = Mock()
    sock.getsockname.return_value = ("eth0", host.ETHERTYPE, 0, 1, MAC)
    sock.recv.side_effect = [response(18), response()]
    monkeypatch.setattr(host.socket, "socket", Mock(return_value=sock))
    np.testing.assert_array_equal(host.multiply("eth0", A, B, 17, transport="packet"), EXPECTED)
    sock.send.assert_called_once_with(host.encode_request(A, B, MAC, 17))
    sock.__exit__.assert_called_once()


@pytest.mark.parametrize("timeout", [0, -1, float("nan"), float("inf")])
def test_invalid_timeout(timeout):
    with pytest.raises(ValueError):
        host.multiply("eth0", A, B, timeout=timeout)
