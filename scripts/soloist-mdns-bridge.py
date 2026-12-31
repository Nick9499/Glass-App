"""Zero-dependency mDNS bridge for Spotify Soloist on Windows when WSL/Hyper-V is present.

Spotify Soloist 2.1.1 on Windows joins the mDNS multicast group (224.0.0.251:5353) on the
first enumerated IPv4 adapter (often vEthernet (WSL) 172.x.x.x instead of the real LAN),
preventing phones on the LAN from discovering it.

This bridge dynamically reads Soloist's live _spotify-connect._tcp.local. announcement
from any local interface, strips virtual 172.x WSL A-records, and broadcasts/answers
on the real LAN IPv4 interface.
"""

import socket
import struct
import sys
import time

MCAST_GRP = "224.0.0.251"
MCAST_PORT = 5353
SVC_NAME = b"\x10_spotify-connect\x04_tcp\x05local\x00"
QUERY_PKT = b"\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00" + SVC_NAME + b"\x00\x0c\x80\x01"
ANY_QUERY = b"\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00" + SVC_NAME + b"\x00\xff\x00\x01"


def get_lan_ip() -> str:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    finally:
        s.close()


def get_local_ipv4s() -> list[str]:
    ips = set()
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127.") and not ip.startswith("169.254."):
                ips.add(ip)
    except OSError:
        pass
    try:
        ips.add(get_lan_ip())
    except OSError:
        pass
    return sorted(ips)


def strip_non_lan_a_records(pkt: bytes, lan_ip: str) -> bytes:
    """Keep header/PTR/SRV/TXT untouched and filter A records to only lan_ip (or pass through)."""
    lan_bytes = socket.inet_aton(lan_ip)
    if len(pkt) < 12:
        return pkt
    qd, an, ns, ar = struct.unpack("!HHHH", pkt[4:12])
    if qd != 0 or an + ns + ar == 0:
        return pkt

    def skip_name(buf: bytes, off: int) -> int:
        while off < len(buf):
            ln = buf[off]
            if ln == 0:
                return off + 1
            if (ln & 0xC0) == 0xC0:
                return off + 2
            off += 1 + ln
        return off

    off = 12
    kept = []
    new_an = 0
    new_ar = 0
    total = an + ns + ar
    for i in range(total):
        start = off
        off = skip_name(pkt, off)
        if off + 10 > len(pkt):
            return pkt
        rtype, rclass, ttl, rdlen = struct.unpack("!HHIH", pkt[off:off + 10])
        end = off + 10 + rdlen
        if end > len(pkt):
            return pkt
        rec = pkt[start:end]
        rdata = pkt[off + 10:end]
        off = end
        # Filter A records (type 1) to only keep the real LAN IP
        if rtype == 1 and rdlen == 4:
            if rdata != lan_bytes:
                continue
        if i < an:
            new_an += 1
        elif i >= an + ns:
            new_ar += 1
        kept.append(rec)

    hdr = pkt[:4] + struct.pack("!HHHH", 0, new_an, ns, new_ar)
    return hdr + b"".join(kept)


def fetch_soloist_announce(lan_ip: str) -> bytes | None:
    for ip in get_local_ipv4s():
        if ip == lan_ip:
            continue
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        try:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_LOOP, 1)
            mreq = struct.pack("4s4s", socket.inet_aton(MCAST_GRP), socket.inet_aton(ip))
            s.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
            s.settimeout(1.0)
            s.bind((ip, MCAST_PORT))
            s.sendto(QUERY_PKT, (MCAST_GRP, MCAST_PORT))
            deadline = time.monotonic() + 1.2
            while time.monotonic() < deadline:
                data, _ = s.recvfrom(4096)
                if len(data) > 20 and (data[2] & 0x80) and SVC_NAME in data:
                    return strip_non_lan_a_records(data, lan_ip)
        except OSError:
            pass
        finally:
            s.close()
    return None


def main() -> None:
    lan_ip = get_lan_ip()
    print(f"[mdns-bridge] LAN IP: {lan_ip}", flush=True)

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(lan_ip))
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_LOOP, 0)
    mreq = struct.pack("4s4s", socket.inet_aton(MCAST_GRP), socket.inet_aton(lan_ip))
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
    sock.bind((lan_ip, MCAST_PORT))
    sock.settimeout(2.0)

    cached_pkt: bytes | None = None
    last_refresh = 0.0
    last_announce = 0.0

    while True:
        now = time.monotonic()
        if cached_pkt is None or now - last_refresh >= 15.0:
            pkt = fetch_soloist_announce(lan_ip)
            if pkt:
                if pkt != cached_pkt:
                    print(f"[mdns-bridge] Captured Soloist announcement ({len(pkt)} bytes), broadcasting on {lan_ip}", flush=True)
                    cached_pkt = pkt
                    last_announce = 0.0
                last_refresh = now
            elif cached_pkt is None:
                last_refresh = now - 12.0  # retry in ~3s

        if cached_pkt and now - last_announce >= 10.0:
            try:
                sock.sendto(cached_pkt, (MCAST_GRP, MCAST_PORT))
            except OSError:
                pass
            last_announce = now

        try:
            data, addr = sock.recvfrom(4096)
        except socket.timeout:
            continue
        except OSError:
            time.sleep(0.5)
            continue

        if not cached_pkt or len(data) < 12:
            continue
        # Only respond to mDNS queries (QR bit == 0) asking for _spotify-connect._tcp.local.
        if (data[2] & 0x80) == 0 and b"_spotify-connect" in data:
            try:
                sock.sendto(cached_pkt, (MCAST_GRP, MCAST_PORT))
                if addr[1] != MCAST_PORT:
                    sock.sendto(cached_pkt, addr)
            except OSError:
                pass


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
