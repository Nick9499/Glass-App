//! Zero-dependency mDNS bridge for Spotify Soloist on Windows when WSL/Hyper-V is present.
//!
//! Spotify Soloist 2.1.1 on Windows joins the mDNS multicast group (224.0.0.251:5353) on the
//! first enumerated IPv4 adapter (often vEthernet (WSL) 172.x.x.x instead of the real LAN),
//! preventing phones on the LAN from discovering it.
//!
//! This background thread queries any non-LAN local IPv4 interface for Soloist's live
//! `_spotify-connect._tcp.local.` announcement, strips non-LAN A records, and broadcasts/answers
//! on the real LAN IPv4 interface using pure stdlib sockets (no Python required).

#[cfg(windows)]
mod imp {
    use std::collections::BTreeSet;
    use std::net::{Ipv4Addr, SocketAddrV4, UdpSocket};
    use std::os::windows::io::AsRawSocket;
    use std::process::{Command, Stdio};
    use std::thread;
    use std::time::{Duration, Instant};

    const MCAST_ADDR: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 251);
    const MCAST_PORT: u16 = 5353;
    const SVC_NAME: &[u8] = b"\x10_spotify-connect\x04_tcp\x05local\x00";
    const SVC_MARKER: &[u8] = b"_spotify-connect";

    const SOL_SOCKET: i32 = 0xffff;
    const SO_REUSEADDR: i32 = 0x0004;
    const IPPROTO_IP: i32 = 0;
    const IP_MULTICAST_IF: i32 = 9;
    const IP_MULTICAST_TTL: i32 = 10;
    const IP_MULTICAST_LOOP: i32 = 11;
    const IP_ADD_MEMBERSHIP: i32 = 12;

    const AF_INET: i32 = 2;
    const SOCK_DGRAM: i32 = 2;
    const IPPROTO_UDP: i32 = 17;
    const INVALID_SOCKET: usize = !0;

    #[repr(C)]
    struct IpMreq {
        imr_multiaddr: [u8; 4],
        imr_interface: [u8; 4],
    }

    #[repr(C)]
    struct SockAddrIn {
        sin_family: i16,
        sin_port: u16,
        sin_addr: [u8; 4],
        sin_zero: [u8; 8],
    }

    #[link(name = "ws2_32")]
    unsafe extern "system" {
        fn socket(af: i32, kind: i32, protocol: i32) -> usize;
        fn bind(s: usize, addr: *const SockAddrIn, namelen: i32) -> i32;
        fn setsockopt(s: usize, level: i32, optname: i32, optval: *const u8, optlen: i32) -> i32;
        fn closesocket(s: usize) -> i32;
    }

    fn query_pkt() -> Vec<u8> {
        let mut q = Vec::with_capacity(12 + SVC_NAME.len() + 4);
        q.extend_from_slice(&[0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
        q.extend_from_slice(SVC_NAME);
        q.extend_from_slice(&[0x00, 0x0c, 0x80, 0x01]); // PTR, QU
        q
    }

    fn get_lan_ip() -> Option<Ipv4Addr> {
        let s = UdpSocket::bind("0.0.0.0:0").ok()?;
        s.connect("8.8.8.8:80").ok()?;
        match s.local_addr().ok()? {
            std::net::SocketAddr::V4(v4) => Some(*v4.ip()),
            _ => None,
        }
    }

    fn get_local_ipv4s(lan_ip: Ipv4Addr) -> Vec<Ipv4Addr> {
        let mut ips = BTreeSet::new();
        ips.insert(lan_ip);
        let mut ipcfg = Command::new("ipconfig");
        crate::platform::hide_console(&mut ipcfg);
        if let Ok(out) = ipcfg
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            for line in text.lines() {
                if !line.contains("IPv4") {
                    continue;
                }
                if let Some((_, val)) = line.split_once(':') {
                    let cand = val.trim().split('(').next().unwrap_or("").trim();
                    if let Ok(ip) = cand.parse::<Ipv4Addr>()
                        && !ip.is_loopback()
                        && !ip.is_link_local()
                    {
                        ips.insert(ip);
                    }
                }
            }
        }
        ips.into_iter().collect()
    }

    fn open_mcast_socket(iface: Ipv4Addr, mcast_loop: bool, timeout_ms: u64) -> Option<UdpSocket> {
        use std::os::windows::io::FromRawSocket;

        let raw = unsafe { socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP) };
        if raw == INVALID_SOCKET {
            return None;
        }
        let reuse: i32 = 1;
        let ttl: i32 = 255;
        let loop_val: i32 = if mcast_loop { 1 } else { 0 };
        let mreq = IpMreq {
            imr_multiaddr: MCAST_ADDR.octets(),
            imr_interface: iface.octets(),
        };
        let addr = SockAddrIn {
            sin_family: AF_INET as i16,
            sin_port: MCAST_PORT.to_be(),
            sin_addr: iface.octets(),
            sin_zero: [0; 8],
        };
        let ok = unsafe {
            let _ = setsockopt(raw, SOL_SOCKET, SO_REUSEADDR, &reuse as *const i32 as *const u8, 4);
            let _ = setsockopt(raw, IPPROTO_IP, IP_MULTICAST_IF, iface.octets().as_ptr(), 4);
            let _ = setsockopt(raw, IPPROTO_IP, IP_MULTICAST_TTL, &ttl as *const i32 as *const u8, 4);
            let _ = setsockopt(raw, IPPROTO_IP, IP_MULTICAST_LOOP, &loop_val as *const i32 as *const u8, 4);
            let joined = setsockopt(
                raw,
                IPPROTO_IP,
                IP_ADD_MEMBERSHIP,
                &mreq as *const IpMreq as *const u8,
                std::mem::size_of::<IpMreq>() as i32,
            );
            let bound = bind(raw, &addr, std::mem::size_of::<SockAddrIn>() as i32);
            joined == 0 && bound == 0
        };
        if !ok {
            unsafe { closesocket(raw) };
            return None;
        }
        let sock = unsafe { UdpSocket::from_raw_socket(raw as _) };
        let _ = sock.set_read_timeout(Some(Duration::from_millis(timeout_ms)));
        let _ = sock.as_raw_socket();
        Some(sock)
    }

    fn contains_subslice(haystack: &[u8], needle: &[u8]) -> bool {
        haystack.windows(needle.len()).any(|w| w == needle)
    }

    fn skip_dns_name(buf: &[u8], mut off: usize) -> usize {
        while off < buf.len() {
            let ln = buf[off] as usize;
            if ln == 0 {
                return off + 1;
            }
            if (ln & 0xC0) == 0xC0 {
                return off + 2;
            }
            off += 1 + ln;
        }
        off
    }

    fn strip_non_lan_a_records(pkt: &[u8], lan_ip: Ipv4Addr) -> Vec<u8> {
        if pkt.len() < 12 {
            return pkt.to_vec();
        }
        let qd = u16::from_be_bytes([pkt[4], pkt[5]]);
        let an = u16::from_be_bytes([pkt[6], pkt[7]]);
        let ns = u16::from_be_bytes([pkt[8], pkt[9]]);
        let ar = u16::from_be_bytes([pkt[10], pkt[11]]);
        let total = (an as usize) + (ns as usize) + (ar as usize);
        if qd != 0 || total == 0 {
            return pkt.to_vec();
        }
        let lan_bytes = lan_ip.octets();
        let mut off = 12usize;
        let mut kept: Vec<&[u8]> = Vec::with_capacity(total);
        let mut new_an: u16 = 0;
        let mut new_ar: u16 = 0;

        for i in 0..total {
            let start = off;
            off = skip_dns_name(pkt, off);
            if off + 10 > pkt.len() {
                return pkt.to_vec();
            }
            let rtype = u16::from_be_bytes([pkt[off], pkt[off + 1]]);
            let rdlen = u16::from_be_bytes([pkt[off + 8], pkt[off + 9]]) as usize;
            let end = off + 10 + rdlen;
            if end > pkt.len() {
                return pkt.to_vec();
            }
            let rdata = &pkt[off + 10..end];
            let rec = &pkt[start..end];
            off = end;

            if rtype == 1 && rdlen == 4 && rdata != lan_bytes {
                continue;
            }
            if i < an as usize {
                new_an += 1;
            } else if i >= (an + ns) as usize {
                new_ar += 1;
            }
            kept.push(rec);
        }

        let mut out = Vec::with_capacity(pkt.len());
        out.extend_from_slice(&pkt[..4]);
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&new_an.to_be_bytes());
        out.extend_from_slice(&ns.to_be_bytes());
        out.extend_from_slice(&new_ar.to_be_bytes());
        for rec in kept {
            out.extend_from_slice(rec);
        }
        out
    }

    fn fetch_soloist_announce(lan_ip: Ipv4Addr) -> Option<Vec<u8>> {
        let q = query_pkt();
        let mcast = SocketAddrV4::new(MCAST_ADDR, MCAST_PORT);
        let mut buf = [0u8; 4096];

        for ip in get_local_ipv4s(lan_ip) {
            if ip == lan_ip {
                continue;
            }
            let Some(sock) = open_mcast_socket(ip, true, 900) else {
                continue;
            };
            let _ = sock.send_to(&q, mcast);
            let deadline = Instant::now() + Duration::from_millis(1200);
            while Instant::now() < deadline {
                match sock.recv_from(&mut buf) {
                    Ok((n, _)) if n > 20 && (buf[2] & 0x80) != 0 && contains_subslice(&buf[..n], SVC_NAME) => {
                        return Some(strip_non_lan_a_records(&buf[..n], lan_ip));
                    }
                    Ok(_) => continue,
                    Err(_) => break,
                }
            }
        }
        None
    }

    pub fn spawn() {
        thread::spawn(|| {
            let mut lan_ip = match get_lan_ip() {
                Some(ip) => ip,
                None => {
                    loop {
                        thread::sleep(Duration::from_secs(5));
                        if let Some(ip) = get_lan_ip() {
                            break ip;
                        }
                    }
                }
            };
            let mut sock = match open_mcast_socket(lan_ip, false, 2000) {
                Some(s) => s,
                None => return,
            };
            eprintln!("[glassmusicd] mDNS bridge listening on {}", lan_ip);

            let mcast = SocketAddrV4::new(MCAST_ADDR, MCAST_PORT);
            let mut cached: Option<Vec<u8>> = None;
            let mut last_refresh = Instant::now() - Duration::from_secs(60);
            let mut last_announce = Instant::now() - Duration::from_secs(60);
            let mut buf = [0u8; 4096];

            loop {
                if let Some(cur_ip) = get_lan_ip()
                    && cur_ip != lan_ip
                    && let Some(new_sock) = open_mcast_socket(cur_ip, false, 2000)
                {
                    lan_ip = cur_ip;
                    sock = new_sock;
                    cached = None;
                    last_refresh = Instant::now() - Duration::from_secs(60);
                    eprintln!("[glassmusicd] mDNS bridge switched to {}", lan_ip);
                }

                let refresh_interval = if cached.is_some() {
                    Duration::from_secs(15)
                } else {
                    Duration::from_secs(3)
                };
                if last_refresh.elapsed() >= refresh_interval {
                    if let Some(pkt) = fetch_soloist_announce(lan_ip) {
                        if cached.as_deref() != Some(pkt.as_slice()) {
                            eprintln!(
                                "[glassmusicd] mDNS bridge relaying Soloist announcement ({} bytes) on {}",
                                pkt.len(),
                                lan_ip
                            );
                            cached = Some(pkt);
                            last_announce = Instant::now() - Duration::from_secs(60);
                        }
                    }
                    last_refresh = Instant::now();
                }

                if let Some(ref pkt) = cached
                    && last_announce.elapsed() >= Duration::from_secs(10)
                {
                    let _ = sock.send_to(pkt, mcast);
                    last_announce = Instant::now();
                }

                match sock.recv_from(&mut buf) {
                    Ok((n, addr)) if n >= 12 && (buf[2] & 0x80) == 0 && contains_subslice(&buf[..n], SVC_MARKER) => {
                        if let Some(ref pkt) = cached {
                            let _ = sock.send_to(pkt, mcast);
                            if addr.port() != MCAST_PORT {
                                let _ = sock.send_to(pkt, addr);
                            }
                        }
                    }
                    Ok(_) => {}
                    Err(_) => {}
                }
            }
        });
    }
}

#[cfg(windows)]
pub fn spawn() {
    imp::spawn();
}

#[cfg(not(windows))]
pub fn spawn() {}
