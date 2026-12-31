mod json;
mod lyrics;
mod mdns_bridge;
mod mpris;
mod oauth;
mod platform;
mod soloist;
mod spotify;

use std::collections::HashMap;
use std::io::{BufRead, BufReader, Read, Write};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;

use lyrics::LyricsCache;
use soloist::SoloistState;
use spotify::AuthConfig;

struct AppState {
    auth: AuthConfig,
    auth_busy: bool,
    auth_message: String,
    cached_liked_id: String,
    cached_liked: bool,
    lyrics_cache: LyricsCache,
    soloist_shared: Arc<Mutex<SoloistState>>,
}

#[cfg(unix)]
fn socket_path() -> std::path::PathBuf {
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    std::path::PathBuf::from(runtime).join("glassmusic.sock")
}

#[cfg(not(windows))]
fn spawn_open(bin: &str, args: &[&str]) -> bool {
    Command::new(bin)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .is_ok()
}

fn open_spotify_client() -> Result<&'static str, &'static str> {
    #[cfg(windows)]
    {
        if platform::open_url("spotify:") {
            return Ok("Launched Spotify client");
        }
        return Err("Spotify desktop app not found");
    }
    #[cfg(not(windows))]
    {
        for (bin, args) in [
            ("spotify", &[][..]),
            ("spotify-launcher", &[][..]),
            ("flatpak", &["run", "com.spotify.Client"][..]),
        ] {
            let found = Command::new("which")
                .arg(bin)
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false);
            if found && spawn_open(bin, args) {
                return Ok("Launched Spotify client");
            }
        }
        Err("Official Spotify client not installed (or use Soloist for Lossless FLAC playback)")
    }
}

fn state_json(st: &Arc<Mutex<AppState>>) -> String {
    let (connected, client_id, auth_busy, auth_msg, sol_shared) = {
        let mut s = st.lock().unwrap();
        let conn = s.auth.is_connected();
        let cid = s.auth.client_id.clone();
        let busy = s.auth_busy;
        let msg = s.auth_message.clone();
        let shared = Arc::clone(&s.soloist_shared);
        if conn {
            let _ = spotify::ensure_token(&mut s.auth);
        }
        (conn, cid, busy, msg, shared)
    };

    // Instant in-memory snapshot from persistent `soloist ctl trace` WebSocket watcher
    let sol = soloist::snapshot(&sol_shared);
    let expiry_days = sol.expiry_days;
    let norm_mode = soloist::normalization_mode();
    let mp = if !sol.active { mpris::poll() } else { mpris::MprisState::default() };
    let api_pb = if !sol.active && connected {
        let mut s = st.lock().unwrap();
        spotify::get_playback(&mut s.auth).ok()
    } else {
        None
    };

    let (source, active, playing, track_id, uri, title, artist, artist_id, album, art_url, dur, pos, vol, shuffle, repeat, device_name, device_type, quality_label) =
        if sol.active {
            (
                "soloist",
                true,
                sol.playing,
                sol.track_id,
                sol.uri,
                sol.title,
                sol.artist,
                sol.artist_id,
                sol.album,
                sol.art_url,
                sol.duration_ms,
                sol.position_ms,
                sol.volume,
                sol.shuffle,
                sol.repeat,
                "Soloist · Local".to_string(),
                "Computer".to_string(),
                sol.quality_label,
            )
        } else if let Some(pb) = api_pb.filter(|p| p.active) {
            (
                "api",
                true,
                pb.playing,
                pb.track_id,
                pb.uri,
                pb.title,
                pb.artist,
                pb.artist_id,
                pb.album,
                pb.art_url,
                pb.duration_ms,
                pb.position_ms,
                pb.volume,
                pb.shuffle,
                pb.repeat,
                pb.device_name,
                pb.device_type,
                String::new(),
            )
        } else if mp.active {
            (
                if mp.is_spotify { "mpris-spotify" } else { "mpris" },
                true,
                mp.playing,
                mp.track_id,
                String::new(),
                mp.title,
                mp.artist,
                String::new(),
                mp.album,
                mp.art_url,
                mp.duration_ms,
                mp.position_ms,
                mp.volume,
                mp.shuffle,
                mp.repeat,
                mp.player,
                "Computer".to_string(),
                String::new(),
            )
        } else {
            (
                "offline",
                false,
                false,
                String::new(),
                String::new(),
                String::new(),
                String::new(),
                String::new(),
                String::new(),
                String::new(),
                0,
                0,
                80,
                false,
                "off".to_string(),
                String::new(),
                String::new(),
                String::new(),
            )
        };

    let liked = if connected && !track_id.is_empty() && !track_id.starts_with('/') {
        let need_fetch = {
            let s = st.lock().unwrap();
            s.cached_liked_id != track_id
        };
        if need_fetch {
            let val = {
                let mut s = st.lock().unwrap();
                spotify::check_saved(&mut s.auth, &track_id)
            };
            let mut s = st.lock().unwrap();
            s.cached_liked_id = track_id.clone();
            s.cached_liked = val;
            val
        } else {
            st.lock().unwrap().cached_liked
        }
    } else {
        false
    };

    format!(
        "{{\"ok\":true,\"connected\":{},\"client_id\":{},\"redirect_uri\":{},\"auth_busy\":{},\"auth_message\":{},\"source\":{},\"active\":{},\"playing\":{},\"track_id\":{},\"uri\":{},\"title\":{},\"artist\":{},\"artist_id\":{},\"album\":{},\"art_url\":{},\"duration_ms\":{},\"position_ms\":{},\"volume\":{},\"shuffle\":{},\"repeat\":{},\"liked\":{},\"device_name\":{},\"device_type\":{},\"quality_label\":{},\"expiry_days\":{},\"normalization\":{}}}",
        connected,
        json::quoted(&client_id),
        json::quoted(oauth::REDIRECT_URI),
        auth_busy,
        json::quoted(&auth_msg),
        json::quoted(source),
        active,
        playing,
        json::quoted(&track_id),
        json::quoted(&uri),
        json::quoted(&title),
        json::quoted(&artist),
        json::quoted(&artist_id),
        json::quoted(&album),
        json::quoted(&art_url),
        dur,
        pos,
        vol,
        shuffle,
        json::quoted(&repeat),
        liked,
        json::quoted(&device_name),
        json::quoted(&device_type),
        json::quoted(&quality_label),
        expiry_days,
        json::quoted(&norm_mode),
    )
}

fn dispatch(line: &str, st: &Arc<Mutex<AppState>>) -> String {
    let cmd = json::get_str(line, "cmd").unwrap_or_default();
    match cmd.as_str() {
        "ping" => "{\"ok\":true}".to_string(),
        "state" => state_json(st),
        "set_client_id" => {
            let cid = json::get_str(line, "client_id").unwrap_or_default().trim().to_string();
            let mut s = st.lock().unwrap();
            s.auth.client_id = cid;
            s.auth.save();
            "{\"ok\":true}".to_string()
        }
        "auth_start" => {
            let (cid, already_busy) = {
                let mut s = st.lock().unwrap();
                if s.auth_busy {
                    (String::new(), true)
                } else {
                    let c = s.auth.client_id.clone();
                    if !c.is_empty() {
                        s.auth_busy = true;
                        s.auth_message = "Waiting for browser login…".to_string();
                    }
                    (c, false)
                }
            };
            if already_busy {
                return "{\"ok\":false,\"error\":\"Login already in progress\"}".to_string();
            }
            if cid.is_empty() {
                return "{\"ok\":false,\"error\":\"Enter your Spotify Client ID first\"}".to_string();
            }
            let verifier = oauth::random_verifier();
            let challenge = oauth::base64url_encode(&oauth::sha256(verifier.as_bytes()));
            let state_tok = oauth::random_verifier();
            let url = oauth::build_auth_url(&cid, &challenge, &state_tok);
            let _ = platform::open_url(&url);

            let st_bg = Arc::clone(st);
            thread::spawn(move || {
                let res = oauth::wait_for_callback(&state_tok, 180).and_then(|code| {
                    let mut s = st_bg.lock().unwrap();
                    spotify::exchange_code(&mut s.auth, &code, &verifier)
                });
                let mut s = st_bg.lock().unwrap();
                s.auth_busy = false;
                s.auth_message = match res {
                    Ok(()) => "Connected to Spotify".to_string(),
                    Err(e) => e,
                };
            });
            format!("{{\"ok\":true,\"auth_url\":{}}}", json::quoted(&url))
        }
        "auth_logout" => {
            let mut s = st.lock().unwrap();
            s.auth.access_token.clear();
            s.auth.refresh_token.clear();
            s.auth.expires_at = 0;
            s.auth_message = "Disconnected".to_string();
            s.auth.save();
            "{\"ok\":true}".to_string()
        }
        "toggle" => {
            let shared = Arc::clone(&st.lock().unwrap().soloist_shared);
            if soloist::toggle_play(&shared) {
                return "{\"ok\":true}".to_string();
            }
            let connected = st.lock().unwrap().auth.is_connected();
            if connected {
                let mut s = st.lock().unwrap();
                if let Ok(pb) = spotify::get_playback(&mut s.auth)
                    && pb.active
                {
                    let ep = if pb.playing { "/me/player/pause" } else { "/me/player/play" };
                    let _ = spotify::api(&mut s.auth, "PUT", ep, None);
                    return "{\"ok\":true}".to_string();
                }
            }
            mpris::play_pause();
            "{\"ok\":true}".to_string()
        }
        "pause" => {
            if soloist::pause() {
                return "{\"ok\":true}".to_string();
            }
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() {
                let _ = spotify::api(&mut s.auth, "PUT", "/me/player/pause", None);
            }
            "{\"ok\":true}".to_string()
        }
        "next" => {
            if soloist::next() {
                return "{\"ok\":true}".to_string();
            }
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() && spotify::api(&mut s.auth, "POST", "/me/player/next", None).is_ok() {
                return "{\"ok\":true}".to_string();
            }
            drop(s);
            mpris::next();
            "{\"ok\":true}".to_string()
        }
        "prev" => {
            if soloist::prev() {
                return "{\"ok\":true}".to_string();
            }
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() && spotify::api(&mut s.auth, "POST", "/me/player/previous", None).is_ok() {
                return "{\"ok\":true}".to_string();
            }
            drop(s);
            mpris::prev();
            "{\"ok\":true}".to_string()
        }
        "seek" => {
            let pos = json::get_u64(line, "position_ms").unwrap_or(0);
            if soloist::seek_ms(pos) {
                return "{\"ok\":true}".to_string();
            }
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() {
                let path = format!("/me/player/seek?position_ms={}", pos);
                if spotify::api(&mut s.auth, "PUT", &path, None).is_ok() {
                    return "{\"ok\":true}".to_string();
                }
            }
            drop(s);
            mpris::seek_ms(pos);
            "{\"ok\":true}".to_string()
        }
        "volume" => {
            let pct = json::get_i64(line, "value").unwrap_or(80).clamp(0, 100) as i32;
            let _ = soloist::set_volume(pct);
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() {
                let path = format!("/me/player/volume?volume_percent={}", pct);
                let _ = spotify::api(&mut s.auth, "PUT", &path, None);
            }
            drop(s);
            mpris::set_volume(pct);
            "{\"ok\":true}".to_string()
        }
        "shuffle" => {
            let val = json::get_bool(line, "value").unwrap_or(false);
            let _ = soloist::set_shuffle(val);
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() {
                let path = format!("/me/player/shuffle?state={}", val);
                let _ = spotify::api(&mut s.auth, "PUT", &path, None);
            }
            "{\"ok\":true}".to_string()
        }
        "repeat" => {
            let val = json::get_str(line, "value").unwrap_or_else(|| "off".to_string());
            let _ = soloist::set_repeat(&val);
            let mut s = st.lock().unwrap();
            if s.auth.is_connected() {
                let path = format!("/me/player/repeat?state={}", oauth::url_encode(&val));
                let _ = spotify::api(&mut s.auth, "PUT", &path, None);
            }
            "{\"ok\":true}".to_string()
        }
        "toggle_like" => {
            let tid = json::get_str(line, "track_id").unwrap_or_default();
            let liked = json::get_bool(line, "liked").unwrap_or(false);
            if tid.is_empty() {
                return "{\"ok\":false,\"error\":\"No track ID\"}".to_string();
            }
            let mut s = st.lock().unwrap();
            let method = if liked { "DELETE" } else { "PUT" };
            let uri = format!("spotify:track:{}", tid);
            let path = format!("/me/library?uris={}", oauth::url_encode(&uri));
            let res = match spotify::api(&mut s.auth, method, &path, None) {
                Ok((404, _)) => {
                    let legacy = format!("/me/tracks?ids={}", oauth::url_encode(&tid));
                    spotify::api(&mut s.auth, method, &legacy, None)
                }
                other => other,
            };
            match res {
                Ok((code, _)) if code < 300 => {
                    s.cached_liked_id = tid;
                    s.cached_liked = !liked;
                    format!("{{\"ok\":true,\"liked\":{}}}", !liked)
                }
                Ok((code, b)) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&format!("HTTP {}: {}", code, b))),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "search" => {
            let q = json::get_str(line, "query").unwrap_or_default();
            if q.trim().is_empty() {
                return "{\"ok\":true,\"tracks\":[],\"artists\":[]}".to_string();
            }
            let mut s = st.lock().unwrap();
            match spotify::search_all(&mut s.auth, &q) {
                Ok((tracks, artists)) => format!("{{\"ok\":true,\"tracks\":{},\"artists\":{}}}", tracks, artists),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "artist_page" => {
            let id = json::get_str(line, "id").unwrap_or_default();
            let name = json::get_str(line, "name").unwrap_or_default();
            let mut s = st.lock().unwrap();
            match spotify::get_artist_page(&mut s.auth, &id, &name) {
                Ok(payload) => payload,
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "playlists" => {
            let mut s = st.lock().unwrap();
            match spotify::get_playlists(&mut s.auth) {
                Ok(arr) => format!("{{\"ok\":true,\"playlists\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "playlist_tracks" => {
            let id = json::get_str(line, "id").unwrap_or_default();
            let mut s = st.lock().unwrap();
            match spotify::get_playlist_tracks(&mut s.auth, &id) {
                Ok(arr) => format!("{{\"ok\":true,\"tracks\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "create_playlist" => {
            let name = json::get_str(line, "name").unwrap_or_default();
            let desc = json::get_str(line, "description").unwrap_or_default();
            let mut s = st.lock().unwrap();
            match spotify::create_playlist(&mut s.auth, &name, &desc) {
                Ok(obj) => format!("{{\"ok\":true,\"playlist\":{}}}", obj),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "recently_played" => {
            let mut s = st.lock().unwrap();
            match spotify::get_recently_played(&mut s.auth) {
                Ok(arr) => format!("{{\"ok\":true,\"tracks\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "liked_tracks" => {
            let mut s = st.lock().unwrap();
            match spotify::get_liked_tracks(&mut s.auth) {
                Ok(arr) => format!("{{\"ok\":true,\"tracks\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "queue" => {
            let mut s = st.lock().unwrap();
            match spotify::get_queue(&mut s.auth) {
                Ok(arr) => format!("{{\"ok\":true,\"tracks\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "add_to_queue" => {
            let uri = json::get_str(line, "uri").unwrap_or_default();
            if !uri.is_empty() && soloist::add_to_queue(&uri) {
                return "{\"ok\":true}".to_string();
            }
            let mut s = st.lock().unwrap();
            match spotify::add_to_queue(&mut s.auth, &uri) {
                Ok(()) => "{\"ok\":true}".to_string(),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "devices" => {
            let mut s = st.lock().unwrap();
            match spotify::get_devices(&mut s.auth) {
                Ok(arr) => format!("{{\"ok\":true,\"devices\":{}}}", arr),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "transfer" => {
            let did = json::get_str(line, "device_id").unwrap_or_default();
            let body = format!("{{\"device_ids\":[{}],\"play\":true}}", json::quoted(&did));
            let mut s = st.lock().unwrap();
            match spotify::api(&mut s.auth, "PUT", "/me/player", Some(&body)) {
                Ok((code, _)) if code < 300 => "{\"ok\":true}".to_string(),
                Ok((code, b)) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&format!("HTTP {}: {}", code, b))),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "play_uri" => {
            let uri = json::get_str(line, "uri").unwrap_or_default();
            let ctx = json::get_str(line, "context_uri").unwrap_or_default();
            if ctx.is_empty() && !uri.is_empty() && soloist::play_uri(&uri) {
                return "{\"ok\":true}".to_string();
            }
            let body = if !ctx.is_empty() && !uri.is_empty() {
                format!("{{\"context_uri\":{},\"offset\":{{\"uri\":{}}}}}", json::quoted(&ctx), json::quoted(&uri))
            } else if !ctx.is_empty() {
                format!("{{\"context_uri\":{}}}", json::quoted(&ctx))
            } else {
                format!("{{\"uris\":[{}]}}", json::quoted(&uri))
            };
            let mut s = st.lock().unwrap();
            match spotify::api(&mut s.auth, "PUT", "/me/player/play", Some(&body)) {
                Ok((code, _)) if code < 300 => "{\"ok\":true}".to_string(),
                Ok((code, b)) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&format!("HTTP {}: {}", code, b))),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "set_normalization" => {
            let mode = json::get_str(line, "mode").unwrap_or_else(|| "auto".to_string());
            match soloist::set_normalization(&mode) {
                Ok(msg) => format!("{{\"ok\":true,\"mode\":{},\"message\":{}}}", json::quoted(&mode), json::quoted(&msg)),
                Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(&e)),
            }
        }
        "soloist_expiry" => {
            let days = st.lock().unwrap().soloist_shared.lock().map(|g| g.expiry_days).unwrap_or(-1);
            format!("{{\"ok\":true,\"expiry_days\":{}}}", days)
        }
        "open_spotify" => match open_spotify_client() {
            Ok(msg) => format!("{{\"ok\":true,\"message\":{}}}", json::quoted(msg)),
            Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json::quoted(e)),
        },
        "lyrics" => {
            let artist = json::get_str(line, "artist").unwrap_or_default();
            let title = json::get_str(line, "title").unwrap_or_default();
            let album = json::get_str(line, "album").unwrap_or_default();
            let dur = json::get_u64(line, "duration_ms").unwrap_or(0);
            if title.trim().is_empty() {
                return "{\"ok\":true,\"found\":false,\"synced\":false,\"lines\":[]}".to_string();
            }
            let cache = {
                let s = st.lock().unwrap();
                Arc::clone(&s.lyrics_cache)
            };
            lyrics::fetch(&cache, &artist, &title, &album, dur)
        }
        _ => "{\"ok\":false,\"error\":\"unknown command\"}".to_string(),
    }
}

fn handle_client<S: Read + Write>(reader_stream: S, mut writer: S, st: Arc<Mutex<AppState>>) {
    let reader = BufReader::new(reader_stream);
    for line in reader.lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let resp = dispatch(&line, &st);
        if writeln!(writer, "{}", resp).is_err() {
            break;
        }
        let _ = writer.flush();
    }
}

fn main() {
    let soloist_shared = Arc::new(Mutex::new(SoloistState::default()));
    soloist::spawn_watcher(Arc::clone(&soloist_shared));
    mdns_bridge::spawn();

    let state = Arc::new(Mutex::new(AppState {
        auth: AuthConfig::load(),
        auth_busy: false,
        auth_message: String::new(),
        cached_liked_id: String::new(),
        cached_liked: false,
        lyrics_cache: Arc::new(Mutex::new(HashMap::new())),
        soloist_shared,
    }));

    #[cfg(unix)]
    {
        use std::os::unix::net::UnixListener;
        let sock = socket_path();
        let _ = std::fs::remove_file(&sock);
        let listener = match UnixListener::bind(&sock) {
            Ok(l) => l,
            Err(e) => {
                eprintln!("[glassmusicd] failed to bind {}: {}", sock.display(), e);
                std::process::exit(1);
            }
        };
        eprintln!("[glassmusicd] listening on {}", sock.display());
        for stream in listener.incoming() {
            let Ok(stream) = stream else { continue };
            let Ok(writer) = stream.try_clone() else { continue };
            let st = Arc::clone(&state);
            thread::spawn(move || handle_client(stream, writer, st));
        }
    }

    #[cfg(windows)]
    {
        use std::net::TcpListener;
        let listener = match TcpListener::bind(platform::IPC_TCP_ADDR) {
            Ok(l) => l,
            Err(e) => {
                eprintln!("[glassmusicd] failed to bind {}: {}", platform::IPC_TCP_ADDR, e);
                std::process::exit(1);
            }
        };
        eprintln!("[glassmusicd] listening on tcp://{}", platform::IPC_TCP_ADDR);
        for stream in listener.incoming() {
            let Ok(stream) = stream else { continue };
            let Ok(writer) = stream.try_clone() else { continue };
            let st = Arc::clone(&state);
            thread::spawn(move || handle_client(stream, writer, st));
        }
    }
}
