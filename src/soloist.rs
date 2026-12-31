//! Local Spotify Soloist controller with persistent WebSocket push (`soloist ctl trace`)
//! for sub-50ms state updates, near-zero CPU, live audio_quality, and 90-day expiry detection.

use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::json;
use crate::platform;

const SOLOIST_WS: &str = "127.0.0.1:8912";

#[derive(Clone, Default)]
pub struct SoloistState {
    pub active: bool,
    pub playing: bool,
    pub uri: String,
    pub track_id: String,
    pub title: String,
    pub artist: String,
    pub artist_id: String,
    pub album: String,
    pub art_url: String,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub position_ts_ms: u64,
    pub volume: i32,
    pub shuffle: bool,
    pub repeat: String,
    pub quality_label: String,
    pub expiry_days: i32,
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn ws_reachable() -> bool {
    let Ok(addr) = SOLOIST_WS.parse::<std::net::SocketAddr>() else { return false };
    std::net::TcpStream::connect_timeout(&addr, Duration::from_millis(150)).is_ok()
}

fn ctl(args: &[&str]) -> Option<String> {
    if !ws_reachable() {
        return None;
    }
    let bin = platform::find_soloist_bin()?;
    let mut cmd = Command::new(bin);
    platform::hide_console(&mut cmd);
    cmd.arg("ctl");
    for a in args {
        cmd.arg(a);
    }
    cmd.args(["-w", SOLOIST_WS]);
    let out = cmd
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    Some(String::from_utf8_lossy(&out.stdout).to_string())
}

fn format_quality(tier: &str, bit_depth: Option<i64>) -> String {
    match tier {
        "lossless" => match bit_depth {
            Some(b) if b > 0 => format!("Lossless · {}-bit FLAC", b),
            _ => "Lossless · FLAC".to_string(),
        },
        "very_high" => "Very High · 320k".to_string(),
        "high" => "High · 160k".to_string(),
        "normal" => "Normal · 96k".to_string(),
        "low" => "Low · 24k".to_string(),
        "" => String::new(),
        other => other.to_string(),
    }
}

pub fn parse_playback_state(trimmed: &str, expiry_days: i32) -> Option<SoloistState> {
    let typ = json::get_top_str(trimmed, "type").unwrap_or_default();
    if typ != "playback_state" {
        return None;
    }
    let status = json::get_top_str(trimmed, "status").unwrap_or_default();
    let item = json::get_top_raw(trimmed, "item").unwrap_or_default();
    if item.is_empty() || item == "null" {
        return Some(SoloistState { expiry_days, ..SoloistState::default() });
    }
    let uri = json::get_top_str(&item, "uri").unwrap_or_default();
    let track_id = uri.rsplit(':').next().unwrap_or("").to_string();

    let dec = json::get_top_raw(&item, "decorations").unwrap_or_default();
    let identity = json::get_top_raw(&dec, "identity").unwrap_or_default();
    let title = json::get_top_str(&identity, "name").unwrap_or_default();

    let mut artists = Vec::new();
    let mut artist_id = String::new();
    if let Some(creators) = json::get_top_raw(&dec, "creators") {
        for c in json::split_array(&creators) {
            let ent = json::get_top_raw(c, "entity").unwrap_or_default();
            if artist_id.is_empty()
                && let Some(curi) = json::get_top_str(&ent, "uri")
                && let Some(aid) = curi.rsplit(':').next()
            {
                artist_id = aid.to_string();
            }
            let cdec = json::get_top_raw(&ent, "decorations").unwrap_or_default();
            let cid = json::get_top_raw(&cdec, "identity").unwrap_or_default();
            if let Some(name) = json::get_top_str(&cid, "name") {
                artists.push(name);
            }
        }
    }

    let parent = json::get_top_raw(&dec, "parent").unwrap_or_default();
    let pent = json::get_top_raw(&parent, "entity").unwrap_or_default();
    let pdec = json::get_top_raw(&pent, "decorations").unwrap_or_default();
    let pid = json::get_top_raw(&pdec, "identity").unwrap_or_default();
    let album = json::get_top_str(&pid, "name").unwrap_or_default();

    let mut art_url = String::new();
    let vi = json::get_top_raw(&dec, "visual_identity").unwrap_or_default();
    if let Some(covers) = json::get_top_raw(&vi, "cover") {
        for cov in json::split_array(&covers) {
            let sz = json::get_top_str(cov, "size").unwrap_or_default();
            let url = json::get_top_str(cov, "url").unwrap_or_default();
            if sz == "large" || art_url.is_empty() {
                art_url = url;
                if sz == "large" {
                    break;
                }
            }
        }
    }

    let playback = json::get_top_raw(&dec, "playback").unwrap_or_default();
    let duration_ms = json::get_top_i64(&playback, "duration_ms").unwrap_or(0).max(0) as u64;

    let pos_obj = json::get_top_raw(trimmed, "position").unwrap_or_default();
    let position_ms = json::get_top_i64(&pos_obj, "position_ms").unwrap_or(0).max(0) as u64;
    let position_ts_ms = json::get_top_i64(&pos_obj, "timestamp_ms")
        .map(|v| v.max(0) as u64)
        .unwrap_or_else(now_ms);

    let volume = json::get_top_i64(trimmed, "volume").unwrap_or(40).clamp(0, 100) as i32;
    let opts = json::get_top_raw(trimmed, "options").unwrap_or_default();
    let shuffle = json::get_top_bool(&opts, "shuffle").unwrap_or(false);
    let repeat = json::get_top_str(&opts, "repeat").unwrap_or_else(|| "off".to_string());

    let aq = json::get_top_raw(trimmed, "audio_quality").unwrap_or_default();
    let tier = json::get_top_str(&aq, "tier").unwrap_or_default();
    let bit_depth = json::get_top_i64(&aq, "source_bit_depth");
    let quality_label = format_quality(&tier, bit_depth);
    let is_active = json::get_top_bool(trimmed, "is_active").unwrap_or(false);

    Some(SoloistState {
        active: is_active && !title.is_empty(),
        playing: status == "playing",
        uri,
        track_id,
        title,
        artist: artists.join(", "),
        artist_id,
        album,
        art_url,
        duration_ms,
        position_ms,
        position_ts_ms,
        volume,
        shuffle,
        repeat,
        quality_label,
        expiry_days,
    })
}

pub fn read_expiry_days() -> i32 {
    #[cfg(target_os = "linux")]
    {
        if let Ok(out) = Command::new("journalctl")
            .args(["--user", "-u", "soloist.service", "-n", "120", "--no-pager"])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            for line in text.lines().rev() {
                if let Some(pos) = line.find("client expires in ") {
                    let rest = &line[pos + 18..];
                    if let Some(num) = rest.split_whitespace().next()
                        && let Ok(days) = num.parse::<i32>()
                    {
                        return days;
                    }
                }
            }
        }
    }
    -1
}

/// Start persistent background thread streaming `soloist ctl trace` events in real time.
pub fn spawn_watcher(shared: Arc<Mutex<SoloistState>>) {
    thread::spawn(move || {
        loop {
            let expiry = read_expiry_days();
            if let Ok(mut s) = shared.lock() {
                s.expiry_days = expiry;
            }
            let Some(bin) = platform::find_soloist_bin() else {
                thread::sleep(Duration::from_secs(5));
                continue;
            };
            if !ws_reachable() {
                thread::sleep(Duration::from_secs(3));
                continue;
            }
            // Seed initial snapshot immediately before streaming events
            if let Some(snap) = ctl(&["now", "--json"])
                && let Some(st) = parse_playback_state(snap.trim(), expiry)
                && let Ok(mut cur) = shared.lock()
            {
                *cur = st;
            }

            let mut trace_cmd = Command::new(&bin);
            platform::hide_console(&mut trace_cmd);
            let Ok(mut child) = trace_cmd
                .args(["ctl", "trace", "-w", SOLOIST_WS])
                .stdin(Stdio::null())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
            else {
                thread::sleep(Duration::from_secs(3));
                continue;
            };

            if let Some(stdout) = child.stdout.take() {
                let reader = BufReader::new(stdout);
                for line in reader.lines() {
                    let Ok(line) = line else { break };
                    let json_part = if let Some(idx) = line.find('{') { &line[idx..] } else { continue };
                    if let Some(st) = parse_playback_state(json_part, expiry) {
                        if let Ok(mut cur) = shared.lock() {
                            *cur = st;
                        }
                    } else if json_part.contains("\"type\":\"auth_state\"")
                        && json::get_top_bool(json_part, "is_active") == Some(false)
                        && let Ok(mut cur) = shared.lock()
                    {
                        cur.active = false;
                        cur.playing = false;
                    }
                }
            }
            let _ = child.wait();
            if let Ok(mut cur) = shared.lock() {
                cur.active = false;
                cur.playing = false;
            }
            thread::sleep(Duration::from_secs(3));
        }
    });
}

/// Return current Soloist state with live elapsed position extrapolation while playing.
pub fn snapshot(shared: &Arc<Mutex<SoloistState>>) -> SoloistState {
    let mut s = shared.lock().map(|g| g.clone()).unwrap_or_default();
    if s.active && s.playing && s.position_ts_ms > 0 {
        let now = now_ms();
        if now > s.position_ts_ms {
            let elapsed = now - s.position_ts_ms;
            s.position_ms = (s.position_ms + elapsed).min(s.duration_ms.max(s.position_ms));
        }
    }
    s
}

pub fn toggle_play(shared: &Arc<Mutex<SoloistState>>) -> bool {
    let st = snapshot(shared);
    if !st.active {
        return false;
    }
    if st.playing {
        ctl(&["pause"]).is_some()
    } else {
        ctl(&["play"]).is_some()
    }
}

pub fn pause() -> bool {
    ctl(&["pause"]).is_some()
}

pub fn next() -> bool {
    ctl(&["next"]).is_some()
}

pub fn prev() -> bool {
    ctl(&["prev"]).is_some()
}

pub fn seek_ms(ms: u64) -> bool {
    ctl(&["seek", &ms.to_string()]).is_some()
}

pub fn set_volume(pct: i32) -> bool {
    ctl(&["volume", &pct.clamp(0, 100).to_string()]).is_some()
}

pub fn set_shuffle(on: bool) -> bool {
    ctl(&["shuffle", if on { "on" } else { "off" }]).is_some()
}

pub fn set_repeat(mode: &str) -> bool {
    ctl(&["repeat", mode]).is_some()
}

pub fn play_uri(uri: &str) -> bool {
    ctl(&["play", uri]).is_some()
}

pub fn add_to_queue(uri: &str) -> bool {
    ctl(&["add-to-queue", uri]).is_some()
}

pub fn normalization_mode() -> String {
    let p = platform::config_dir().join("normalization.txt");
    std::fs::read_to_string(p)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|m| matches!(m.as_str(), "off" | "quiet" | "normal" | "loud" | "auto"))
        .unwrap_or_else(|| "auto".to_string())
}

pub fn set_normalization(mode: &str) -> Result<String, String> {
    let valid = matches!(mode, "off" | "quiet" | "normal" | "loud" | "auto");
    if !valid {
        return Err("Invalid normalization mode".to_string());
    }
    let _ = std::fs::write(platform::config_dir().join("normalization.txt"), mode);
    #[cfg(target_os = "linux")]
    {
        let bin = platform::find_soloist_bin()
            .ok_or_else(|| "Soloist binary not found".to_string())?;
        let home = std::env::var("HOME").unwrap_or_default();
        let dropin_dir = std::path::PathBuf::from(home).join(".config/systemd/user/soloist.service.d");
        let _ = std::fs::create_dir_all(&dropin_dir);
        let conf = format!(
            "[Service]\nExecStart=\nExecStart={} -n \"Glass Music (Lossless)\" --integrator-name glassmusic --ws 127.0.0.1:8912 --cache-size 1024 --volume-normalization {}\n",
            bin, mode
        );
        let _ = std::fs::write(dropin_dir.join("normalization.conf"), conf);
        let _ = Command::new("systemctl")
            .args(["--user", "daemon-reload"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let _ = Command::new("systemctl")
            .args(["--user", "restart", "soloist.service"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        return Ok(format!("Normalization set to {}", mode));
    }
    #[cfg(not(target_os = "linux"))]
    {
        Ok(format!("Saved normalization mode: {} (restart Soloist to apply)", mode))
    }
}
