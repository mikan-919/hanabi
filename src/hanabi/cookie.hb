// hanabi::cookie — RFC 6265 Cookie parser, injection-proof Set-Cookie serializer, and multi-cookie session helpers.

use std -> *
use http -> *

pub type CookieMaxAge = int[s -> s >= 0]

pub enum SameSite {
    Lax,
    Strict,
    NoneSite,
}

impl Eq for SameSite {
    fn eq(self, other: SameSite) -> bool {
        same_site_str(self) == same_site_str(other)
    }
}

impl Display for SameSite {
    fn to_string(self) -> String {
        same_site_str(self)
    }
}

pub fn same_site_str(ss: SameSite) -> String with {} {
    match ss {
        SameSite::Lax -> 'Lax',
        SameSite::Strict -> 'Strict',
        SameSite::NoneSite -> 'None',
    }
}

pub struct CookieOptions {
    http_only: bool,
    secure: bool,
    same_site: SameSite,
    path: String,
    domain: Option<String>,
    max_age: Option<CookieMaxAge>,
}

pub fn CookieOptions::lax_session() -> CookieOptions with {} {
    CookieOptions {
        http_only: true,
        secure: true,
        same_site: SameSite::Lax,
        path: '/',
        domain: None,
        max_age: None,
    }
}

pub fn CookieOptions::lax_persistent(max_age: CookieMaxAge) -> CookieOptions with {} {
    CookieOptions {
        http_only: true,
        secure: true,
        same_site: SameSite::Lax,
        path: '/',
        domain: None,
        max_age: Some(max_age),
    }
}

pub fn CookieOptions::expire_now() -> CookieOptions with {} {
    CookieOptions {
        http_only: true,
        secure: true,
        same_site: SameSite::Lax,
        path: '/',
        domain: None,
        max_age: Some(0),
    }
}

fn sanitize_cookie_name(raw: String) -> String {
    let cs = raw.chars()
    let mut out = ''
    for i in 0..cs.len() {
        let ch = cs[i]
        let cp = ch.code()
        // Reject CTLs (0..=31, 127), whitespace, ';', '=', ',', '"'
        let forbidden = cp <= 32 || cp == 127 || cp == 59 || cp == 61 || cp == 44 || cp == 34
        if !forbidden {
            out = out + ch
        }
    }
    out
}

fn sanitize_cookie_value(raw: String) -> String {
    let cs = raw.chars()
    let mut out = ''
    for i in 0..cs.len() {
        let ch = cs[i]
        let cp = ch.code()
        // Strip CR, LF, all CTLs, and ';' to block RFC 6265 attribute / header injection
        let forbidden = cp < 32 || cp == 127 || cp == 59
        if !forbidden {
            out = out + ch
        }
    }
    out
}

fn strip_wrapping_dquote(raw: String) -> String {
    let cs = raw.chars()
    let n = cs.len()
    if n >= 2 && raw.starts_with('"') && raw.ends_with('"') {
        let end_idx: int[k -> k >= 0] = n - 1
        if 1 <= end_idx && end_idx <= n {
            return raw.slice(1, end_idx)
        }
    }
    raw
}

pub fn parse_cookies(req: Request) -> Map<String, String> with {} {
    let mut jar = Map::empty<String, String>()
    let raw_hdr = match Request::header(req, 'cookie') {
        Some(v) -> v,
        None -> return jar,
    }
    if raw_hdr.trim().len() == 0 {
        return jar
    }
    let parts = raw_hdr.split(';')
    for i in 0..parts.len() {
        let seg = parts[i].trim()
        if seg.len() > 0 {
            match seg.index_of('=') {
                Some(eq_idx) -> {
                    let slen = seg.chars().len()
                    if eq_idx <= slen {
                        let k = seg.slice(0, eq_idx).trim()
                        let v_start: int[idx -> idx >= 0] = eq_idx + 1
                        let raw_v = if v_start <= slen {
                            seg.slice(v_start, slen).trim()
                        } else {
                            ''
                        }
                        if k.len() > 0 && !jar.contains_key(k) {
                            jar = jar.insert(k, strip_wrapping_dquote(raw_v))
                        }
                    }
                },
                None -> (),
            }
        }
    }
    jar
}

pub fn Request::cookie(req: Request, name: String) -> Option<String> with {} {
    parse_cookies(req).get(name)
}

pub fn format_set_cookie(name: String, value: String, opts: CookieOptions) -> String with {} {
    let clean_name = sanitize_cookie_name(name)
    let safe_name = if clean_name.len() > 0 { clean_name } else { 'cookie' }
    let clean_val = sanitize_cookie_value(value)

    let mut header = safe_name + '=' + clean_val

    let clean_path = sanitize_cookie_value(opts.path.trim())
    let safe_path = if clean_path.len() > 0 { clean_path } else { '/' }
    header = header + '; Path=' + safe_path

    match opts.domain {
        Some(dom) -> {
            let clean_dom = sanitize_cookie_value(dom.trim())
            if clean_dom.len() > 0 {
                header = header + '; Domain=' + clean_dom
            }
        },
        None -> (),
    }

    match opts.max_age {
        Some(age) -> {
            let secs: int = age
            header = header + '; Max-Age=' + secs.to_string()
        },
        None -> (),
    }

    header = header + '; SameSite=' + same_site_str(opts.same_site)

    if opts.secure {
        header = header + '; Secure'
    }
    if opts.http_only {
        header = header + '; HttpOnly'
    }

    header
}

pub fn Response::set_cookie(
    res: Response,
    name: String,
    value: String,
    opts: CookieOptions,
) -> Response with {} {
    Response::append_header(res, 'set-cookie', format_set_cookie(name, value, opts))
}

pub fn Response::clear_cookie(res: Response, name: String) -> Response with {} {
    Response::set_cookie(res, name, '', CookieOptions::expire_now())
}
