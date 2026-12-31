//! Minimal zero-dependency JSON reader/writer helpers (matching spotlite/finder conventions).

pub fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

pub fn quoted(s: &str) -> String {
    format!("\"{}\"", escape(s))
}

fn find_key_value_start(src: &str, key: &str) -> Option<usize> {
    let needle = format!("\"{}\"", key);
    let bytes = src.as_bytes();
    let mut i = 0;
    let mut in_str = false;
    let mut esc = false;
    while i < bytes.len() {
        let b = bytes[i];
        if in_str {
            if esc {
                esc = false;
            } else if b == b'\\' {
                esc = true;
            } else if b == b'"' {
                in_str = false;
            }
            i += 1;
            continue;
        }
        if src[i..].starts_with(&needle) {
            let mut j = i + needle.len();
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if j < bytes.len() && bytes[j] == b':' {
                j += 1;
                while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                    j += 1;
                }
                return Some(j);
            }
        }
        if b == b'"' {
            in_str = true;
        }
        i += 1;
    }
    None
}

fn parse_str_at(src: &str, start: usize) -> Option<(String, usize)> {
    let bytes = src.as_bytes();
    if start >= bytes.len() || bytes[start] != b'"' {
        return None;
    }
    let mut i = start + 1;
    let mut out = String::new();
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'\\' && i + 1 < bytes.len() {
            i += 1;
            match bytes[i] {
                b'"' => out.push('"'),
                b'\\' => out.push('\\'),
                b'/' => out.push('/'),
                b'n' => out.push('\n'),
                b'r' => out.push('\r'),
                b't' => out.push('\t'),
                b'u' if i + 4 < bytes.len() => {
                    if let Ok(code) = u32::from_str_radix(&src[i + 1..i + 5], 16)
                        && let Some(c) = char::from_u32(code)
                    {
                        out.push(c);
                    }
                    i += 4;
                }
                other => out.push(other as char),
            }
            i += 1;
            continue;
        }
        if b == b'"' {
            return Some((out, i + 1));
        }
        let ch = src[i..].chars().next()?;
        out.push(ch);
        i += ch.len_utf8();
    }
    None
}

pub fn get_str(src: &str, key: &str) -> Option<String> {
    let start = find_key_value_start(src, key)?;
    parse_str_at(src, start).map(|(s, _)| s)
}

pub fn get_i64(src: &str, key: &str) -> Option<i64> {
    let start = find_key_value_start(src, key)?;
    let rest = &src[start..];
    let end = rest
        .find(|c: char| !(c.is_ascii_digit() || c == '-'))
        .unwrap_or(rest.len());
    rest[..end].parse::<i64>().ok()
}

pub fn get_u64(src: &str, key: &str) -> Option<u64> {
    get_i64(src, key).and_then(|v| if v >= 0 { Some(v as u64) } else { None })
}

pub fn get_bool(src: &str, key: &str) -> Option<bool> {
    let start = find_key_value_start(src, key)?;
    let rest = &src[start..];
    if rest.starts_with("true") {
        Some(true)
    } else if rest.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

/// Extract a nested JSON object `{...}` or array `[...]` slice for a key at top-level or first match.
pub fn get_raw(src: &str, key: &str) -> Option<String> {
    let start = find_key_value_start(src, key)?;
    extract_value(src, start).map(|(s, _)| s.to_string())
}

fn extract_value(src: &str, start: usize) -> Option<(&str, usize)> {
    let bytes = src.as_bytes();
    if start >= bytes.len() {
        return None;
    }
    match bytes[start] {
        b'{' | b'[' => {
            let open = bytes[start];
            let close = if open == b'{' { b'}' } else { b']' };
            let mut depth = 0usize;
            let mut in_str = false;
            let mut esc = false;
            let mut i = start;
            while i < bytes.len() {
                let b = bytes[i];
                if in_str {
                    if esc {
                        esc = false;
                    } else if b == b'\\' {
                        esc = true;
                    } else if b == b'"' {
                        in_str = false;
                    }
                } else if b == b'"' {
                    in_str = true;
                } else if b == open {
                    depth += 1;
                } else if b == close {
                    depth -= 1;
                    if depth == 0 {
                        return Some((&src[start..=i], i + 1));
                    }
                }
                i += 1;
            }
            None
        }
        b'"' => {
            let (_, end) = parse_str_at(src, start)?;
            Some((&src[start..end], end))
        }
        _ => {
            let mut i = start;
            while i < bytes.len() && !matches!(bytes[i], b',' | b'}' | b']') && !bytes[i].is_ascii_whitespace() {
                i += 1;
            }
            Some((&src[start..i], i))
        }
    }
}

/// Split a JSON array string `[elem1, elem2, ...]` into element slices.
pub fn split_array(arr: &str) -> Vec<&str> {
    let s = arr.trim();
    if !s.starts_with('[') {
        return Vec::new();
    }
    let bytes = s.as_bytes();
    let mut i = 1;
    let mut out = Vec::new();
    while i < bytes.len() {
        while i < bytes.len() && (bytes[i].is_ascii_whitespace() || bytes[i] == b',') {
            i += 1;
        }
        if i >= bytes.len() || bytes[i] == b']' {
            break;
        }
        if let Some((elem, end)) = extract_value(s, i) {
            out.push(elem);
            i = end;
        } else {
            break;
        }
    }
    out
}

/// Extract a top-level string/object value ONLY at depth 1 (avoiding nested same-name keys).
pub fn get_top_str(src: &str, key: &str) -> Option<String> {
    get_top_raw(src, key).and_then(|r| parse_str_at(&r, 0).map(|(s, _)| s))
}

pub fn get_top_i64(src: &str, key: &str) -> Option<i64> {
    get_top_raw(src, key).and_then(|r| r.trim().parse::<i64>().ok())
}

pub fn get_top_bool(src: &str, key: &str) -> Option<bool> {
    match get_top_raw(src, key)?.trim() {
        "true" => Some(true),
        "false" => Some(false),
        _ => None,
    }
}

pub fn get_top_raw(src: &str, key: &str) -> Option<String> {
    let s = src.trim();
    if !s.starts_with('{') {
        return None;
    }
    let bytes = s.as_bytes();
    let mut i = 1;
    while i < bytes.len() {
        while i < bytes.len() && (bytes[i].is_ascii_whitespace() || bytes[i] == b',') {
            i += 1;
        }
        if i >= bytes.len() || bytes[i] == b'}' {
            break;
        }
        let (k, after_k) = parse_str_at(s, i)?;
        let mut j = after_k;
        while j < bytes.len() && bytes[j].is_ascii_whitespace() {
            j += 1;
        }
        if j >= bytes.len() || bytes[j] != b':' {
            break;
        }
        j += 1;
        while j < bytes.len() && bytes[j].is_ascii_whitespace() {
            j += 1;
        }
        let (val, after_v) = extract_value(s, j)?;
        if k == key {
            return Some(val.to_string());
        }
        i = after_v;
    }
    None
}
