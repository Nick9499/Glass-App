//! Local MPRIS fallback controller on Linux (graceful no-op on Windows / macOS).

#[derive(Clone, Default)]
pub struct MprisState {
    pub active: bool,
    pub player: String,
    pub is_spotify: bool,
    pub playing: bool,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub art_url: String,
    pub track_id: String,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub volume: i32,
    pub shuffle: bool,
    pub repeat: String,
}

#[cfg(target_os = "linux")]
mod inner {
    use super::MprisState;
    use std::process::{Command, Stdio};

    fn find_player() -> Option<String> {
        let out = Command::new("busctl")
            .args(["--user", "list", "--no-legend"])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .ok()?;
        let text = String::from_utf8_lossy(&out.stdout);
        let mut fallback = None;
        for line in text.lines() {
            let name = line.split_whitespace().next().unwrap_or("");
            if name == "org.mpris.MediaPlayer2.spotify" {
                return Some(name.to_string());
            }
            if name.starts_with("org.mpris.MediaPlayer2.") && fallback.is_none() {
                fallback = Some(name.to_string());
            }
        }
        fallback
    }

    fn prop(service: &str, name: &str) -> String {
        Command::new("busctl")
            .args(["--user", "get-property", service, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", name])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
            .unwrap_or_default()
    }

    fn call(service: &str, method: &str, extra: &[&str]) {
        let mut cmd = Command::new("busctl");
        cmd.args(["--user", "call", service, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", method]);
        for a in extra {
            cmd.arg(a);
        }
        let _ = cmd.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).status();
    }

    fn unquote(raw: &str) -> String {
        if let Some(rest) = raw.strip_prefix("s \"") {
            return rest.strip_suffix('"').unwrap_or(rest).replace("\\\"", "\"");
        }
        raw.to_string()
    }

    fn extract_str(meta: &str, key: &str) -> String {
        let needle = format!("\"{}\"", key);
        let Some(pos) = meta.find(&needle) else { return String::new() };
        let rest = &meta[pos + needle.len()..];
        if let Some(p) = rest.find(" s \"") {
            let s = &rest[p + 4..];
            let mut out = String::new();
            let mut esc = false;
            for ch in s.chars() {
                if esc { out.push(ch); esc = false; }
                else if ch == '\\' { esc = true; }
                else if ch == '"' { break; }
                else { out.push(ch); }
            }
            return out;
        }
        if let Some(p) = rest.find(" as ") {
            let s = &rest[p + 4..];
            if let Some(q1) = s.find('"') {
                let inner = &s[q1 + 1..];
                if let Some(q2) = inner.find('"') {
                    return inner[..q2].to_string();
                }
            }
        }
        String::new()
    }

    fn extract_num(meta: &str, key: &str) -> u64 {
        let needle = format!("\"{}\"", key);
        let Some(pos) = meta.find(&needle) else { return 0 };
        let rest = &meta[pos + needle.len()..];
        for tag in [" x ", " t ", " i ", " u "] {
            if let Some(p) = rest.find(tag) {
                let num_s = rest[p + tag.len()..].split_whitespace().next().unwrap_or("0");
                return num_s.parse::<i64>().ok().filter(|v| *v >= 0).unwrap_or(0) as u64;
            }
        }
        0
    }

    pub fn poll() -> MprisState {
        let Some(service) = find_player() else { return MprisState::default() };
        let status = unquote(&prop(&service, "PlaybackStatus"));
        let meta = prop(&service, "Metadata");
        let pos_us = prop(&service, "Position").split_whitespace().nth(1).and_then(|v| v.parse::<i64>().ok()).unwrap_or(0);
        let vol_raw = prop(&service, "Volume").split_whitespace().nth(1).and_then(|v| v.parse::<f64>().ok()).unwrap_or(0.8);
        let shuffle = prop(&service, "Shuffle").ends_with("true");
        let loop_s = unquote(&prop(&service, "LoopStatus"));
        let repeat = match loop_s.as_str() { "Track" => "track", "Playlist" => "context", _ => "off" }.to_string();
        MprisState {
            active: true,
            is_spotify: service.contains("spotify"),
            player: service.trim_start_matches("org.mpris.MediaPlayer2.").to_string(),
            playing: status == "Playing",
            title: extract_str(&meta, "xesam:title"),
            artist: extract_str(&meta, "xesam:artist"),
            album: extract_str(&meta, "xesam:album"),
            art_url: extract_str(&meta, "mpris:artUrl"),
            track_id: extract_str(&meta, "mpris:trackid"),
            duration_ms: extract_num(&meta, "mpris:length") / 1000,
            position_ms: if pos_us > 0 { (pos_us as u64) / 1000 } else { 0 },
            volume: (vol_raw.clamp(0.0, 1.0) * 100.0).round() as i32,
            shuffle,
            repeat,
        }
    }

    pub fn play_pause() { if let Some(s) = find_player() { call(&s, "PlayPause", &[]); } }
    pub fn next() { if let Some(s) = find_player() { call(&s, "Next", &[]); } }
    pub fn prev() { if let Some(s) = find_player() { call(&s, "Previous", &[]); } }
    pub fn seek_ms(target_ms: u64) {
        if let Some(s) = find_player() {
            let st = poll();
            if !st.track_id.is_empty() {
                call(&s, "SetPosition", &["ox", &st.track_id, &((target_ms as i64) * 1000).to_string()]);
            }
        }
    }
    pub fn set_volume(pct: i32) {
        if let Some(s) = find_player() {
            let _ = Command::new("busctl")
                .args(["--user", "set-property", &s, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "Volume", "d", &format!("{:.2}", (pct.clamp(0, 100) as f64) / 100.0)])
                .stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).status();
        }
    }
}

#[cfg(not(target_os = "linux"))]
mod inner {
    use super::MprisState;
    pub fn poll() -> MprisState { MprisState::default() }
    pub fn play_pause() {}
    pub fn next() {}
    pub fn prev() {}
    pub fn seek_ms(_: u64) {}
    pub fn set_volume(_: i32) {}
}

pub use inner::{next, play_pause, poll, prev, seek_ms, set_volume};
