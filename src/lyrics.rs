//! Zero-auth synced lyrics fetcher (LRCLIB) + persistent disk cache + offline Japanese Kana -> Romaji.

use std::collections::HashMap;
use std::fs;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};

use crate::json;
use crate::oauth;
use crate::platform;

#[derive(Clone)]
pub struct CachedLyrics {
    pub json_payload: String,
}

pub type LyricsCache = Arc<Mutex<HashMap<String, CachedLyrics>>>;

fn fnv1a_64(s: &str) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in s.as_bytes() {
        hash ^= *b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{:016x}", hash)
}

fn contains_kana(s: &str) -> bool {
    s.chars().any(|c| ('\u{3040}'..='\u{30ff}').contains(&c))
}

fn katakana_to_hiragana(c: char) -> char {
    let u = c as u32;
    if (0x30A1..=0x30F6).contains(&u) {
        char::from_u32(u - 0x60).unwrap_or(c)
    } else {
        c
    }
}

fn kana_pair(a: char, b: char) -> Option<&'static str> {
    match (a, b) {
        ('き', 'ゃ') => Some("kya"), ('き', 'ゅ') => Some("kyu"), ('き', 'ょ') => Some("kyo"),
        ('し', 'ゃ') => Some("sha"), ('し', 'ゅ') => Some("shu"), ('し', 'ょ') => Some("sho"),
        ('ち', 'ゃ') => Some("cha"), ('ち', 'ゅ') => Some("chu"), ('ち', 'ょ') => Some("cho"),
        ('に', 'ゃ') => Some("nya"), ('に', 'ゅ') => Some("nyu"), ('に', 'ょ') => Some("nyo"),
        ('ひ', 'ゃ') => Some("hya"), ('ひ', 'ゅ') => Some("hyu"), ('ひ', 'ょ') => Some("hyo"),
        ('み', 'ゃ') => Some("mya"), ('み', 'ゅ') => Some("myu"), ('み', 'ょ') => Some("myo"),
        ('り', 'ゃ') => Some("rya"), ('り', 'ゅ') => Some("ryu"), ('り', 'ょ') => Some("ryo"),
        ('ぎ', 'ゃ') => Some("gya"), ('ぎ', 'ゅ') => Some("gyu"), ('ぎ', 'ょ') => Some("gyo"),
        ('じ', 'ゃ') => Some("ja"),  ('じ', 'ゅ') => Some("ju"),  ('じ', 'ょ') => Some("jo"),
        ('び', 'ゃ') => Some("bya"), ('び', 'ゅ') => Some("byu"), ('び', 'ょ') => Some("byo"),
        ('ぴ', 'ゃ') => Some("pya"), ('ぴ', 'ゅ') => Some("pyu"), ('ぴ', 'ょ') => Some("pyo"),
        ('ふ', 'ぁ') => Some("fa"),  ('ふ', 'ぃ') => Some("fi"),  ('ふ', 'ぇ') => Some("fe"), ('ふ', 'ぉ') => Some("fo"),
        ('て', 'ぃ') => Some("ti"),  ('で', 'ぃ') => Some("di"),
        _ => None,
    }
}

fn kana_single(c: char) -> Option<&'static str> {
    match c {
        'あ' => Some("a"),  'い' => Some("i"),  'う' => Some("u"),  'え' => Some("e"),  'お' => Some("o"),
        'か' => Some("ka"), 'き' => Some("ki"), 'く' => Some("ku"), 'け' => Some("ke"), 'こ' => Some("ko"),
        'さ' => Some("sa"), 'し' => Some("shi"),'す' => Some("su"), 'せ' => Some("se"), 'そ' => Some("so"),
        'た' => Some("ta"), 'ち' => Some("chi"),'つ' => Some("tsu"),'て' => Some("te"), 'と' => Some("to"),
        'な' => Some("na"), 'に' => Some("ni"), 'ぬ' => Some("nu"), 'ね' => Some("ne"), 'の' => Some("no"),
        'は' => Some("ha"), 'ひ' => Some("hi"), 'ふ' => Some("fu"), 'へ' => Some("he"), 'ほ' => Some("ho"),
        'ま' => Some("ma"), 'み' => Some("mi"), 'む' => Some("mu"), 'め' => Some("me"), 'も' => Some("mo"),
        'や' => Some("ya"), 'ゆ' => Some("yu"), 'よ' => Some("yo"),
        'ら' => Some("ra"), 'り' => Some("ri"), 'る' => Some("ru"), 'れ' => Some("re"), 'ろ' => Some("ro"),
        'わ' => Some("wa"), 'を' => Some("o"),  'ん' => Some("n"),
        'が' => Some("ga"), 'ぎ' => Some("gi"), 'ぐ' => Some("gu"), 'げ' => Some("ge"), 'ご' => Some("go"),
        'ざ' => Some("za"), 'じ' => Some("ji"), 'ず' => Some("zu"), 'ぜ' => Some("ze"), 'ぞ' => Some("zo"),
        'だ' => Some("da"), 'ぢ' => Some("ji"), 'づ' => Some("zu"), 'で' => Some("de"), 'ど' => Some("do"),
        'ば' => Some("ba"), 'び' => Some("bi"), 'ぶ' => Some("bu"), 'べ' => Some("be"), 'ぼ' => Some("bo"),
        'ぱ' => Some("pa"), 'ぴ' => Some("pi"), 'ぷ' => Some("pu"), 'ぺ' => Some("pe"), 'ぽ' => Some("po"),
        'ぁ' => Some("a"),  'ぃ' => Some("i"),  'ぅ' => Some("u"),  'ぇ' => Some("e"),  'ぉ' => Some("o"),
        _ => None,
    }
}

/// Best-effort offline Kana -> Romaji (preserves Kanji & Latin cleanly).
pub fn romanize_line(input: &str) -> String {
    if !contains_kana(input) {
        return String::new();
    }
    let chars: Vec<char> = input.chars().map(katakana_to_hiragana).collect();
    let mut out = String::with_capacity(input.len() + 8);
    let mut i = 0;
    let mut sokuon = false;
    while i < chars.len() {
        let c = chars[i];
        if c == 'っ' {
            sokuon = true;
            i += 1;
            continue;
        }
        if c == 'ー' {
            if let Some(last) = out.chars().last()
                && matches!(last, 'a' | 'i' | 'u' | 'e' | 'o')
            {
                out.push(last);
            }
            i += 1;
            continue;
        }
        if i + 1 < chars.len()
            && let Some(p) = kana_pair(c, chars[i + 1])
        {
            if sokuon {
                if let Some(first) = p.chars().next() {
                    out.push(first);
                }
                sokuon = false;
            }
            out.push_str(p);
            i += 2;
            continue;
        }
        if let Some(s) = kana_single(c) {
            if sokuon {
                if let Some(first) = s.chars().next() {
                    out.push(first);
                }
                sokuon = false;
            }
            out.push_str(s);
        } else {
            sokuon = false;
            out.push(c);
        }
        i += 1;
    }
    out.trim().to_string()
}

fn parse_lrc(lrc: &str) -> String {
    let mut lines: Vec<(u64, String)> = Vec::new();
    for raw in lrc.lines() {
        let s = raw.trim();
        if !s.starts_with('[') {
            continue;
        }
        let Some(close) = s.find(']') else { continue };
        let stamp = &s[1..close];
        let text = s[close + 1..].trim();
        let Some((min_s, sec_part)) = stamp.split_once(':') else { continue };
        let Ok(mins) = min_s.parse::<u64>() else { continue };
        let Ok(secs) = sec_part.parse::<f64>() else { continue };
        let ms = mins * 60_000 + (secs * 1000.0).round() as u64;
        if !text.is_empty() {
            lines.push((ms, text.to_string()));
        }
    }
    lines.sort_by_key(|(ms, _)| *ms);
    let mut arr = String::from("[");
    for (i, (ms, txt)) in lines.iter().enumerate() {
        if i > 0 {
            arr.push(',');
        }
        let romaji = romanize_line(txt);
        arr.push_str(&format!(
            "{{\"time_ms\":{},\"text\":{},\"romaji\":{}}}",
            ms,
            json::quoted(txt),
            json::quoted(&romaji)
        ));
    }
    arr.push(']');
    arr
}

fn plain_to_json(plain: &str) -> String {
    let mut arr = String::from("[");
    let mut first = true;
    for line in plain.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        if !first {
            arr.push(',');
        }
        first = false;
        let romaji = romanize_line(t);
        arr.push_str(&format!(
            "{{\"time_ms\":0,\"text\":{},\"romaji\":{}}}",
            json::quoted(t),
            json::quoted(&romaji)
        ));
    }
    arr.push(']');
    arr
}

pub fn fetch(cache: &LyricsCache, artist: &str, title: &str, album: &str, duration_ms: u64) -> String {
    let primary_artist = artist.split(',').next().unwrap_or(artist).trim();
    let cache_key = format!("{}|{}|{}", primary_artist.to_lowercase(), title.to_lowercase(), duration_ms / 1000);
    if let Ok(map) = cache.lock()
        && let Some(hit) = map.get(&cache_key)
    {
        return hit.json_payload.clone();
    }

    // Check persistent disk cache (0ms offline repeat loads!)
    let disk_file = platform::lyrics_cache_dir().join(format!("{}.json", fnv1a_64(&cache_key)));
    if let Ok(disk_json) = fs::read_to_string(&disk_file)
        && disk_json.contains("\"found\":true")
        && disk_json.contains("\"romaji\"")
    {
        if let Ok(mut map) = cache.lock() {
            map.insert(cache_key, CachedLyrics { json_payload: disk_json.clone() });
        }
        return disk_json;
    }

    let dur_secs = duration_ms / 1000;
    let url = if dur_secs > 0 {
        format!(
            "https://lrclib.net/api/get?artist_name={}&track_name={}&album_name={}&duration={}",
            oauth::url_encode(primary_artist),
            oauth::url_encode(title),
            oauth::url_encode(album),
            dur_secs
        )
    } else {
        format!(
            "https://lrclib.net/api/get?artist_name={}&track_name={}",
            oauth::url_encode(primary_artist),
            oauth::url_encode(title),
        )
    };

    let mut curl_cmd = Command::new(platform::curl_bin());
    crate::platform::hide_console(&mut curl_cmd);
    let out = curl_cmd
        .args(["-sS", "--max-time", "6", "-A", "GlassMusic/0.2", &url])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();

    let payload = match out {
        Ok(o) if o.status.success() => {
            let body = String::from_utf8_lossy(&o.stdout);
            if let Some(synced) = json::get_top_str(&body, "syncedLyrics")
                && !synced.trim().is_empty()
            {
                format!("{{\"ok\":true,\"found\":true,\"synced\":true,\"lines\":{}}}", parse_lrc(&synced))
            } else if let Some(plain) = json::get_top_str(&body, "plainLyrics")
                && !plain.trim().is_empty()
            {
                format!("{{\"ok\":true,\"found\":true,\"synced\":false,\"lines\":{}}}", plain_to_json(&plain))
            } else {
                fetch_search_fallback(primary_artist, title)
            }
        }
        _ => "{\"ok\":true,\"found\":false,\"synced\":false,\"lines\":[]}".to_string(),
    };

    if payload.contains("\"found\":true") {
        let _ = fs::write(&disk_file, &payload);
    }
    if let Ok(mut map) = cache.lock() {
        map.insert(cache_key, CachedLyrics { json_payload: payload.clone() });
    }
    payload
}

fn fetch_search_fallback(artist: &str, title: &str) -> String {
    let q = format!("{} {}", artist, title);
    let url = format!("https://lrclib.net/api/search?q={}", oauth::url_encode(&q));
    let mut curl_cmd = Command::new(platform::curl_bin());
    crate::platform::hide_console(&mut curl_cmd);
    let Ok(out) = curl_cmd
        .args(["-sS", "--max-time", "6", "-A", "GlassMusic/0.2", &url])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
    else {
        return "{\"ok\":true,\"found\":false,\"synced\":false,\"lines\":[]}".to_string();
    };
    if !out.status.success() {
        return "{\"ok\":true,\"found\":false,\"synced\":false,\"lines\":[]}".to_string();
    }
    let body = String::from_utf8_lossy(&out.stdout);
    let items = json::split_array(&body);
    for it in &items {
        if let Some(synced) = json::get_top_str(it, "syncedLyrics")
            && !synced.trim().is_empty()
        {
            return format!("{{\"ok\":true,\"found\":true,\"synced\":true,\"lines\":{}}}", parse_lrc(&synced));
        }
    }
    for it in &items {
        if let Some(plain) = json::get_top_str(it, "plainLyrics")
            && !plain.trim().is_empty()
        {
            return format!("{{\"ok\":true,\"found\":true,\"synced\":false,\"lines\":{}}}", plain_to_json(&plain));
        }
    }
    "{\"ok\":true,\"found\":false,\"synced\":false,\"lines\":[]}".to_string()
}
