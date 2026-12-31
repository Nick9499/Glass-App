//! Spotify Web API client (uses curl --config - so bearer tokens never appear in /proc/<pid>/cmdline).

use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::json;
use crate::oauth;
use crate::platform;

#[derive(Clone, Default)]
pub struct AuthConfig {
    pub client_id: String,
    pub access_token: String,
    pub refresh_token: String,
    pub expires_at: u64,
}

#[derive(Clone, Default)]
pub struct PlaybackState {
    pub active: bool,
    pub playing: bool,
    pub track_id: String,
    pub uri: String,
    pub title: String,
    pub artist: String,
    pub artist_id: String,
    pub album: String,
    pub art_url: String,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub volume: i32,
    pub shuffle: bool,
    pub repeat: String,
    pub device_name: String,
    pub device_type: String,
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn config_path() -> PathBuf {
    platform::config_dir().join("auth.json")
}

impl AuthConfig {
    pub fn load() -> Self {
        let Ok(raw) = fs::read_to_string(config_path()) else {
            return Self::default();
        };
        Self {
            client_id: json::get_str(&raw, "client_id").unwrap_or_default(),
            access_token: json::get_str(&raw, "access_token").unwrap_or_default(),
            refresh_token: json::get_str(&raw, "refresh_token").unwrap_or_default(),
            expires_at: json::get_u64(&raw, "expires_at").unwrap_or(0),
        }
    }

    pub fn save(&self) {
        let content = format!(
            "{{\"client_id\":{},\"access_token\":{},\"refresh_token\":{},\"expires_at\":{}}}\n",
            json::quoted(&self.client_id),
            json::quoted(&self.access_token),
            json::quoted(&self.refresh_token),
            self.expires_at
        );
        let p = config_path();
        if fs::write(&p, content).is_ok() {
            platform::restrict_file_perms(&p);
        }
    }

    pub fn is_connected(&self) -> bool {
        !self.client_id.is_empty() && !self.refresh_token.is_empty()
    }
}

fn curl_request(method: &str, url: &str, bearer: Option<&str>, body: Option<&str>, form: Option<&str>) -> Result<(u16, String), String> {
    let mut args = vec![
        "-sS".to_string(),
        "--max-time".to_string(),
        "8".to_string(),
        "-X".to_string(),
        method.to_string(),
        "-w".to_string(),
        "\n%{http_code}".to_string(),
        "--config".to_string(),
        "-".to_string(),
    ];
    let mut cfg = format!("url = \"{}\"\n", url.replace('"', "\\\""));
    if let Some(tok) = bearer {
        cfg.push_str(&format!("header = \"Authorization: Bearer {}\"\n", tok));
    }
    if let Some(b) = body {
        cfg.push_str("header = \"Content-Type: application/json\"\n");
        args.push("--data-raw".to_string());
        args.push(b.to_string());
    } else if let Some(f) = form {
        cfg.push_str("header = \"Content-Type: application/x-www-form-urlencoded\"\n");
        args.push("--data-raw".to_string());
        args.push(f.to_string());
    }

    let mut curl_cmd = Command::new(platform::curl_bin());
    platform::hide_console(&mut curl_cmd);
    let mut child = curl_cmd
        .args(&args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("Failed to run curl: {}", e))?;

    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(cfg.as_bytes());
    }
    let out = child.wait_with_output().map_err(|e| e.to_string())?;
    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
    }
    let full = String::from_utf8_lossy(&out.stdout).to_string();
    let (resp_body, code_str) = full.rsplit_once('\n').unwrap_or((&full, "0"));
    let code = code_str.trim().parse::<u16>().unwrap_or(0);
    Ok((code, resp_body.to_string()))
}

pub fn exchange_code(cfg: &mut AuthConfig, code: &str, verifier: &str) -> Result<(), String> {
    let form = format!(
        "grant_type=authorization_code&code={}&redirect_uri={}&client_id={}&code_verifier={}",
        oauth::url_encode(code),
        oauth::url_encode(oauth::REDIRECT_URI),
        oauth::url_encode(&cfg.client_id),
        oauth::url_encode(verifier),
    );
    let (status, body) = curl_request("POST", "https://accounts.spotify.com/api/token", None, None, Some(&form))?;
    if status >= 300 {
        return Err(json::get_str(&body, "error_description").unwrap_or(body));
    }
    cfg.access_token = json::get_str(&body, "access_token").ok_or("Missing access_token")?;
    if let Some(rt) = json::get_str(&body, "refresh_token") {
        cfg.refresh_token = rt;
    }
    let ttl = json::get_u64(&body, "expires_in").unwrap_or(3600);
    cfg.expires_at = now_secs() + ttl.saturating_sub(60);
    cfg.save();
    Ok(())
}

pub fn ensure_token(cfg: &mut AuthConfig) -> Result<String, String> {
    if !cfg.is_connected() {
        return Err("Spotify not connected".to_string());
    }
    if !cfg.access_token.is_empty() && now_secs() < cfg.expires_at {
        return Ok(cfg.access_token.clone());
    }
    let form = format!(
        "grant_type=refresh_token&refresh_token={}&client_id={}",
        oauth::url_encode(&cfg.refresh_token),
        oauth::url_encode(&cfg.client_id),
    );
    let (status, body) = curl_request("POST", "https://accounts.spotify.com/api/token", None, None, Some(&form))?;
    if status >= 300 {
        return Err(json::get_str(&body, "error_description").unwrap_or(body));
    }
    cfg.access_token = json::get_str(&body, "access_token").ok_or("Missing refreshed token")?;
    if let Some(rt) = json::get_str(&body, "refresh_token") {
        cfg.refresh_token = rt;
    }
    let ttl = json::get_u64(&body, "expires_in").unwrap_or(3600);
    cfg.expires_at = now_secs() + ttl.saturating_sub(60);
    cfg.save();
    Ok(cfg.access_token.clone())
}

pub fn api(cfg: &mut AuthConfig, method: &str, path: &str, body: Option<&str>) -> Result<(u16, String), String> {
    let tok = ensure_token(cfg)?;
    let url = format!("https://api.spotify.com/v1{}", path);
    curl_request(method, &url, Some(&tok), body, None)
}

fn first_artist(obj: &str) -> String {
    let Some(arr) = json::get_top_raw(obj, "artists") else { return String::new() };
    let mut names = Vec::new();
    for a in json::split_array(&arr) {
        if let Some(n) = json::get_top_str(a, "name") {
            names.push(n);
        }
    }
    names.join(", ")
}

fn best_image(obj: &str) -> String {
    let Some(arr) = json::get_raw(obj, "images") else { return String::new() };
    json::split_array(&arr)
        .first()
        .and_then(|im| json::get_top_str(im, "url"))
        .unwrap_or_default()
}

fn first_artist_id(obj: &str) -> String {
    let Some(arr) = json::get_top_raw(obj, "artists") else { return String::new() };
    json::split_array(&arr)
        .first()
        .and_then(|a| json::get_top_str(a, "id"))
        .unwrap_or_default()
}

fn artist_json(a: &str) -> String {
    let id = json::get_top_str(a, "id").unwrap_or_default();
    let name = json::get_top_str(a, "name").unwrap_or_default();
    let uri = json::get_top_str(a, "uri").unwrap_or_default();
    let art = best_image(a);
    let followers = json::get_top_raw(a, "followers")
        .and_then(|f| json::get_top_i64(&f, "total"))
        .unwrap_or(0)
        .max(0);
    let genres_raw = json::get_top_raw(a, "genres").unwrap_or_default();
    let mut genres = Vec::new();
    for g in json::split_array(&genres_raw) {
        let trimmed = g.trim();
        if trimmed.starts_with('"') && trimmed.ends_with('"') && trimmed.len() >= 2 {
            genres.push(trimmed[1..trimmed.len() - 1].to_string());
        }
    }
    let genres_str = genres.into_iter().take(3).collect::<Vec<_>>().join(" · ");
    format!(
        "{{\"id\":{},\"name\":{},\"uri\":{},\"art_url\":{},\"followers\":{},\"genres\":{}}}",
        json::quoted(&id),
        json::quoted(&name),
        json::quoted(&uri),
        json::quoted(&art),
        followers,
        json::quoted(&genres_str),
    )
}

fn track_json(t: &str) -> String {
    let id = json::get_top_str(t, "id").unwrap_or_default();
    let uri = json::get_top_str(t, "uri").unwrap_or_default();
    let title = json::get_top_str(t, "name").unwrap_or_default();
    let artist = first_artist(t);
    let artist_id = first_artist_id(t);
    let dur = json::get_top_i64(t, "duration_ms").unwrap_or(0).max(0) as u64;
    let album_raw = json::get_top_raw(t, "album").unwrap_or_default();
    let album = json::get_top_str(&album_raw, "name").unwrap_or_default();
    let art = best_image(&album_raw);
    format!(
        "{{\"id\":{},\"uri\":{},\"title\":{},\"artist\":{},\"artist_id\":{},\"album\":{},\"art_url\":{},\"duration_ms\":{}}}",
        json::quoted(&id),
        json::quoted(&uri),
        json::quoted(&title),
        json::quoted(&artist),
        json::quoted(&artist_id),
        json::quoted(&album),
        json::quoted(&art),
        dur
    )
}

pub fn get_playback(cfg: &mut AuthConfig) -> Result<PlaybackState, String> {
    let (code, body) = api(cfg, "GET", "/me/player", None)?;
    if code == 204 || body.trim().is_empty() {
        return Ok(PlaybackState::default());
    }
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let item = json::get_top_raw(&body, "item").unwrap_or_default();
    let device = json::get_top_raw(&body, "device").unwrap_or_default();
    let album_raw = json::get_top_raw(&item, "album").unwrap_or_default();
    Ok(PlaybackState {
        active: !item.is_empty() && item != "null",
        playing: json::get_top_bool(&body, "is_playing").unwrap_or(false),
        track_id: json::get_top_str(&item, "id").unwrap_or_default(),
        uri: json::get_top_str(&item, "uri").unwrap_or_default(),
        title: json::get_top_str(&item, "name").unwrap_or_default(),
        artist: first_artist(&item),
        artist_id: first_artist_id(&item),
        album: json::get_top_str(&album_raw, "name").unwrap_or_default(),
        art_url: best_image(&album_raw),
        duration_ms: json::get_top_i64(&item, "duration_ms").unwrap_or(0).max(0) as u64,
        position_ms: json::get_top_i64(&body, "progress_ms").unwrap_or(0).max(0) as u64,
        volume: json::get_top_i64(&device, "volume_percent").unwrap_or(80) as i32,
        shuffle: json::get_top_bool(&body, "shuffle_state").unwrap_or(false),
        repeat: json::get_top_str(&body, "repeat_state").unwrap_or_else(|| "off".to_string()),
        device_name: json::get_top_str(&device, "name").unwrap_or_default(),
        device_type: json::get_top_str(&device, "type").unwrap_or_default(),
    })
}

pub fn search_all(cfg: &mut AuthConfig, query: &str) -> Result<(String, String), String> {
    // 2026 Personal Tier caps /v1/search at 10 results per type per request
    let path = format!("/search?q={}&type=track,artist&limit=10", oauth::url_encode(query));
    let (code, body) = api(cfg, "GET", &path, None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let tracks_obj = json::get_top_raw(&body, "tracks").unwrap_or_default();
    let items_raw = json::get_top_raw(&tracks_obj, "items").unwrap_or_else(|| "[]".to_string());
    let mut tracks = String::from("[");
    for (i, item) in json::split_array(&items_raw).iter().enumerate() {
        if i > 0 {
            tracks.push(',');
        }
        tracks.push_str(&track_json(item));
    }
    tracks.push(']');

    let artists_obj = json::get_top_raw(&body, "artists").unwrap_or_default();
    let aitems_raw = json::get_top_raw(&artists_obj, "items").unwrap_or_else(|| "[]".to_string());
    let mut artists = String::from("[");
    for (i, item) in json::split_array(&aitems_raw).iter().enumerate() {
        if i > 0 {
            artists.push(',');
        }
        artists.push_str(&artist_json(item));
    }
    artists.push(']');

    Ok((tracks, artists))
}

pub fn get_artist_page(cfg: &mut AuthConfig, artist_id: &str, artist_name: &str) -> Result<String, String> {
    let mut aid = artist_id.trim().to_string();
    let mut aname = artist_name.trim().to_string();
    let mut info_json = String::new();

    if aid.is_empty() && !aname.is_empty() {
        let q = format!("/search?q={}&type=artist&limit=1", oauth::url_encode(&aname));
        if let Ok((code, body)) = api(cfg, "GET", &q, None)
            && code < 300
            && let Some(aobj) = json::get_top_raw(&body, "artists")
            && let Some(items) = json::get_top_raw(&aobj, "items")
            && let Some(first) = json::split_array(&items).first()
        {
            aid = json::get_top_str(first, "id").unwrap_or_default();
            if let Some(n) = json::get_top_str(first, "name") {
                aname = n;
            }
            info_json = artist_json(first);
        }
    }

    if !aid.is_empty() && info_json.is_empty() {
        let path = format!("/artists/{}", oauth::url_encode(&aid));
        if let Ok((code, body)) = api(cfg, "GET", &path, None)
            && code < 300
        {
            if aname.is_empty() {
                aname = json::get_top_str(&body, "name").unwrap_or_default();
            }
            info_json = artist_json(&body);
        }
    }

    if info_json.is_empty() {
        if aname.is_empty() {
            return Err("Artist not found".to_string());
        }
        info_json = format!(
            "{{\"id\":{},\"name\":{},\"uri\":{},\"art_url\":\"\",\"followers\":0,\"genres\":\"\"}}",
            json::quoted(&aid),
            json::quoted(&aname),
            json::quoted(&if aid.is_empty() { String::new() } else { format!("spotify:artist:{}", aid) }),
        );
    }

    // Albums & singles (Personal Tier compatible)
    let mut albums = String::from("[");
    if !aid.is_empty() {
        let path = format!("/artists/{}/albums?include_groups=album,single&limit=10", oauth::url_encode(&aid));
        if let Ok((code, body)) = api(cfg, "GET", &path, None)
            && code < 300
        {
            let items_raw = json::get_top_raw(&body, "items").unwrap_or_else(|| "[]".to_string());
            for (i, al) in json::split_array(&items_raw).iter().enumerate() {
                if i > 0 {
                    albums.push(',');
                }
                let id = json::get_top_str(al, "id").unwrap_or_default();
                let name = json::get_top_str(al, "name").unwrap_or_default();
                let uri = json::get_top_str(al, "uri").unwrap_or_default();
                let art = best_image(al);
                let rdate = json::get_top_str(al, "release_date").unwrap_or_default();
                let year = rdate.split('-').next().unwrap_or("").to_string();
                let atype = json::get_top_str(al, "album_type").unwrap_or_default();
                albums.push_str(&format!(
                    "{{\"id\":{},\"name\":{},\"uri\":{},\"art_url\":{},\"year\":{},\"type\":{}}}",
                    json::quoted(&id),
                    json::quoted(&name),
                    json::quoted(&uri),
                    json::quoted(&art),
                    json::quoted(&year),
                    json::quoted(&atype),
                ));
            }
        }
    }
    albums.push(']');

    // Tracks via search (Personal Tier restricts /artists/{id}/top-tracks)
    let mut tracks = String::from("[");
    if !aname.is_empty() {
        let q = format!("artist:\"{}\"", aname);
        let path = format!("/search?q={}&type=track&limit=10", oauth::url_encode(&q));
        if let Ok((code, body)) = api(cfg, "GET", &path, None)
            && code < 300
        {
            let tracks_obj = json::get_top_raw(&body, "tracks").unwrap_or_default();
            let items_raw = json::get_top_raw(&tracks_obj, "items").unwrap_or_else(|| "[]".to_string());
            for (i, item) in json::split_array(&items_raw).iter().enumerate() {
                if i > 0 {
                    tracks.push(',');
                }
                tracks.push_str(&track_json(item));
            }
        }
    }
    tracks.push(']');

    Ok(format!("{{\"ok\":true,\"artist\":{},\"tracks\":{},\"albums\":{}}}", info_json, tracks, albums))
}

pub fn get_playlists(cfg: &mut AuthConfig) -> Result<String, String> {
    let (code, body) = api(cfg, "GET", "/me/playlists?limit=30", None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "items").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    for (i, pl) in json::split_array(&items_raw).iter().enumerate() {
        if i > 0 {
            arr.push(',');
        }
        let id = json::get_top_str(pl, "id").unwrap_or_default();
        let name = json::get_top_str(pl, "name").unwrap_or_default();
        let uri = json::get_top_str(pl, "uri").unwrap_or_default();
        let art = best_image(pl);
        let tracks_obj = json::get_top_raw(pl, "items")
            .or_else(|| json::get_top_raw(pl, "tracks"))
            .unwrap_or_default();
        let total = json::get_top_i64(&tracks_obj, "total").unwrap_or(0).max(0);
        arr.push_str(&format!(
            "{{\"id\":{},\"name\":{},\"uri\":{},\"art_url\":{},\"total\":{}}}",
            json::quoted(&id),
            json::quoted(&name),
            json::quoted(&uri),
            json::quoted(&art),
            total
        ));
    }
    arr.push(']');
    Ok(arr)
}

pub fn get_playlist_tracks(cfg: &mut AuthConfig, playlist_id: &str) -> Result<String, String> {
    // 2026 Personal Tier uses /playlists/{id}/items (fallback to /tracks if needed)
    let path_items = format!("/playlists/{}/items?limit=50", oauth::url_encode(playlist_id));
    let (code, body) = api(cfg, "GET", &path_items, None)?;
    let (code, body) = if code == 404 {
        let path_legacy = format!("/playlists/{}/tracks?limit=50", oauth::url_encode(playlist_id));
        api(cfg, "GET", &path_legacy, None)?
    } else {
        (code, body)
    };
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "items").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    let mut first = true;
    for entry in json::split_array(&items_raw) {
        if let Some(track) = json::get_top_raw(entry, "track")
            .or_else(|| json::get_top_raw(entry, "item"))
            && track.starts_with('{')
        {
            if !first {
                arr.push(',');
            }
            first = false;
            arr.push_str(&track_json(&track));
        }
    }
    arr.push(']');
    Ok(arr)
}

pub fn get_liked_tracks(cfg: &mut AuthConfig) -> Result<String, String> {
    let (code, body) = api(cfg, "GET", "/me/tracks?limit=40", None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "items").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    let mut first = true;
    for entry in json::split_array(&items_raw) {
        if let Some(track) = json::get_top_raw(entry, "track")
            && track.starts_with('{')
        {
            if !first {
                arr.push(',');
            }
            first = false;
            arr.push_str(&track_json(&track));
        }
    }
    arr.push(']');
    Ok(arr)
}

pub fn get_queue(cfg: &mut AuthConfig) -> Result<String, String> {
    let (code, body) = api(cfg, "GET", "/me/player/queue", None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "queue").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    for (i, t) in json::split_array(&items_raw).iter().enumerate() {
        if i > 0 {
            arr.push(',');
        }
        arr.push_str(&track_json(t));
    }
    arr.push(']');
    Ok(arr)
}

pub fn get_devices(cfg: &mut AuthConfig) -> Result<String, String> {
    let (code, body) = api(cfg, "GET", "/me/player/devices", None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "devices").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    for (i, d) in json::split_array(&items_raw).iter().enumerate() {
        if i > 0 {
            arr.push(',');
        }
        let id = json::get_top_str(d, "id").unwrap_or_default();
        let name = json::get_top_str(d, "name").unwrap_or_default();
        let dtype = json::get_top_str(d, "type").unwrap_or_default();
        let active = json::get_top_bool(d, "is_active").unwrap_or(false);
        let vol = json::get_top_i64(d, "volume_percent").unwrap_or(0);
        arr.push_str(&format!(
            "{{\"id\":{},\"name\":{},\"type\":{},\"active\":{},\"volume\":{}}}",
            json::quoted(&id),
            json::quoted(&name),
            json::quoted(&dtype),
            active,
            vol
        ));
    }
    arr.push(']');
    Ok(arr)
}

pub fn check_saved(cfg: &mut AuthConfig, track_id: &str) -> bool {
    if track_id.is_empty() {
        return false;
    }
    let uri = format!("spotify:track:{}", track_id);
    let path = format!("/me/library/contains?uris={}", oauth::url_encode(&uri));
    if let Ok((200, body)) = api(cfg, "GET", &path, None) {
        return body.contains("true");
    }
    let legacy = format!("/me/tracks/contains?ids={}", oauth::url_encode(track_id));
    if let Ok((200, body)) = api(cfg, "GET", &legacy, None) {
        return body.contains("true");
    }
    false
}

pub fn add_to_queue(cfg: &mut AuthConfig, uri: &str) -> Result<(), String> {
    if uri.is_empty() {
        return Err("Missing track URI".to_string());
    }
    let path = format!("/me/player/queue?uri={}", oauth::url_encode(uri));
    let (code, body) = api(cfg, "POST", &path, None)?;
    if code < 300 {
        Ok(())
    } else {
        Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)))
    }
}

pub fn get_recently_played(cfg: &mut AuthConfig) -> Result<String, String> {
    let (code, body) = api(cfg, "GET", "/me/player/recently-played?limit=12", None)?;
    if code >= 300 {
        return Err(json::get_str(&body, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let items_raw = json::get_top_raw(&body, "items").unwrap_or_else(|| "[]".to_string());
    let mut arr = String::from("[");
    let mut first = true;
    for entry in json::split_array(&items_raw) {
        if let Some(track) = json::get_top_raw(entry, "track")
            && track.starts_with('{')
        {
            if !first {
                arr.push(',');
            }
            first = false;
            arr.push_str(&track_json(&track));
        }
    }
    arr.push(']');
    Ok(arr)
}

pub fn create_playlist(cfg: &mut AuthConfig, name: &str, description: &str) -> Result<String, String> {
    let clean = name.trim();
    if clean.is_empty() {
        return Err("Playlist name is required".to_string());
    }
    let body = format!(
        "{{\"name\":{},\"description\":{},\"public\":false}}",
        json::quoted(clean),
        json::quoted(description)
    );
    let (code, resp) = api(cfg, "POST", "/me/playlists", Some(&body))?;
    let (code, resp) = if code == 404 || code == 403 {
        // Fallback to /users/{id}/playlists if /me/playlists isn't enabled
        let (uc, ub) = api(cfg, "GET", "/me", None)?;
        if uc < 300 && let Some(uid) = json::get_top_str(&ub, "id") {
            let path = format!("/users/{}/playlists", oauth::url_encode(&uid));
            api(cfg, "POST", &path, Some(&body))?
        } else {
            (code, resp)
        }
    } else {
        (code, resp)
    };
    if code >= 300 {
        return Err(json::get_str(&resp, "message").unwrap_or_else(|| format!("HTTP {}", code)));
    }
    let id = json::get_top_str(&resp, "id").unwrap_or_default();
    let uri = json::get_top_str(&resp, "uri").unwrap_or_default();
    Ok(format!(
        "{{\"id\":{},\"name\":{},\"uri\":{},\"total\":0}}",
        json::quoted(&id),
        json::quoted(clean),
        json::quoted(&uri)
    ))
}
