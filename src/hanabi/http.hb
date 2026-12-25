// hanabi::http — Refinement-typed HTTP core (StatusCode = 100..=599), multi-header preservation,
// Agent Markdown content negotiation, URL percent decoding, and Web Standard FFI bridge.

use std -> *
use jsx -> *
use ssr -> *
use json -> *
use schema -> *

pub type StatusCode = int[c -> 100 <= c && c <= 599]

pub enum Method {
    Get,
    Post,
    Put,
    Patch,
    Delete,
    Head,
    Options,
    Custom(name: String),
}

pub fn method_name(m: Method) -> String with {} {
    match m {
        Method::Get -> 'GET',
        Method::Post -> 'POST',
        Method::Put -> 'PUT',
        Method::Patch -> 'PATCH',
        Method::Delete -> 'DELETE',
        Method::Head -> 'HEAD',
        Method::Options -> 'OPTIONS',
        Method::Custom(n) -> n,
    }
}

impl Eq for Method {
    fn eq(self, other: Method) -> bool {
        method_name(self) == method_name(other)
    }
}

impl Display for Method {
    fn to_string(self) -> String {
        method_name(self)
    }
}

fn ascii_upper(s: String) -> String {
    let cs = s.chars()
    let mut out = ''
    for i in 0..cs.len() {
        let ch = cs[i]
        let cp = ch.code()
        if cp >= 97 && cp <= 122 {
            out = out + char_from_code(cp - 32).unwrap_or(ch)
        } else {
            out = out + ch
        }
    }
    out
}

pub fn ascii_lower(s: String) -> String with {} {
    let cs = s.chars()
    let mut out = ''
    for i in 0..cs.len() {
        let ch = cs[i]
        let cp = ch.code()
        if cp >= 65 && cp <= 90 {
            out = out + char_from_code(cp + 32).unwrap_or(ch)
        } else {
            out = out + ch
        }
    }
    out
}

pub fn parse_method(s: String) -> Method with {} {
    let up = ascii_upper(s.trim())
    if up == 'GET' {
        Method::Get
    } else if up == 'POST' {
        Method::Post
    } else if up == 'PUT' {
        Method::Put
    } else if up == 'PATCH' {
        Method::Patch
    } else if up == 'DELETE' {
        Method::Delete
    } else if up == 'HEAD' {
        Method::Head
    } else if up == 'OPTIONS' {
        Method::Options
    } else {
        Method::Custom(up)
    }
}

pub struct Request {
    method: Method,
    path: String,
    raw_query: String,
    query: Map<String, String>,
    params: Map<String, String>,
    headers: Map<String, String>,
    body: String,
}

pub struct Response {
    status: StatusCode,
    headers: Vec<Pair<String, String>>,
    body: String,
}

pub struct HttpError {
    status: StatusCode,
    code: String,
    message: String,
    details: Option<Json>,
}

pub struct RawHeader {
    name: String,
    value: String,
}

pub struct RawHttpRequest {
    method: String,
    url: String,
    headers: Vec<RawHeader>,
    body: String,
}

pub struct RawHttpResponse {
    status: int,
    headers: Vec<RawHeader>,
    body: String,
}

fn hex_nibble(cp: int) -> Option<int> {
    if cp >= 48 && cp <= 57 {
        Some(cp - 48)
    } else if cp >= 65 && cp <= 70 {
        Some(cp - 65 + 10)
    } else if cp >= 97 && cp <= 102 {
        Some(cp - 97 + 10)
    } else {
        None
    }
}

fn percent_decode_impl(s: String, plus_as_space: bool) -> Result<String, String> {
    let raw_bytes = s.to_utf8_bytes()
    let n = raw_bytes.len()
    let mut decoded: Vec<int> = []
    let mut i: int[k -> k >= 0] = 0
    while i < n {
        let b: int = raw_bytes[i]
        if plus_as_space && b == 43 {
            decoded = decoded.push(32)
            i = i + 1
        } else if b == 37 {
            let i1: int[k -> k >= 0] = i + 1
            let i2: int[k -> k >= 0] = i + 2
            if i2 >= n {
                return Err('incomplete percent-encoding sequence in URL')
            }
            if i1 < n && i2 < n {
                let hi = hex_nibble(raw_bytes[i1]) ? { -> 'invalid hex digit in URL percent-encoding' }
                let lo = hex_nibble(raw_bytes[i2]) ? { -> 'invalid hex digit in URL percent-encoding' }
                decoded = decoded.push(hi * 16 + lo)
                i = i + 3
            } else {
                return Err('incomplete percent-encoding sequence in URL')
            }
        } else {
            decoded = decoded.push(b)
            i = i + 1
        }
    }
    from_utf8_bytes(decoded)
}

pub fn percent_decode(s: String) -> Result<String, String> with {} {
    percent_decode_impl(s, false)
}

pub fn percent_decode_query(s: String) -> Result<String, String> with {} {
    percent_decode_impl(s, true)
}

pub fn parse_query(raw_query: String) -> Map<String, String> with {} {
    let mut m = Map::empty<String, String>()
    let clean = if raw_query.starts_with('?') {
        raw_query.slice(1, raw_query.chars().len())
    } else {
        raw_query
    }
    if clean.len() == 0 {
        return m
    }
    let pairs = clean.split('&')
    for i in 0..pairs.len() {
        let part = pairs[i]
        if part.len() > 0 {
            match part.index_of('=') {
                Some(eq_idx) -> {
                    let plen = part.chars().len()
                    if eq_idx <= plen {
                        let raw_k = part.slice(0, eq_idx)
                        let val_start: int[k -> k >= 0] = eq_idx + 1
                        let raw_v = if val_start <= plen {
                            part.slice(val_start, plen)
                        } else {
                            ''
                        }
                        let k = percent_decode_query(raw_k).unwrap_or(raw_k)
                        let v = percent_decode_query(raw_v).unwrap_or(raw_v)
                        m = m.insert(k, v)
                    }
                },
                None -> {
                    let k = percent_decode_query(part).unwrap_or(part)
                    m = m.insert(k, '')
                },
            }
        }
    }
    m
}

pub fn split_url_path_and_query(raw_url: String) -> Pair<String, String> with {} {
    let without_hash = match raw_url.index_of('#') {
        Some(hidx) -> {
            let n = raw_url.chars().len()
            if hidx <= n { raw_url.slice(0, hidx) } else { raw_url }
        },
        None -> raw_url,
    }
    let after_origin = match without_hash.index_of('://') {
        Some(sidx) -> {
            let total = without_hash.chars().len()
            let rest_start: int[k -> k >= 0] = sidx + 3
            if rest_start <= total {
                let rest = without_hash.slice(rest_start, total)
                match rest.index_of('/') {
                    Some(pidx) -> {
                        let rlen = rest.chars().len()
                        if pidx <= rlen { rest.slice(pidx, rlen) } else { '/' }
                    },
                    None -> match rest.index_of('?') {
                        Some(qidx) -> {
                            let rlen = rest.chars().len()
                            if qidx <= rlen { '/' + rest.slice(qidx, rlen) } else { '/' }
                        },
                        None -> '/',
                    },
                }
            } else {
                '/'
            }
        },
        None -> if without_hash.len() == 0 {
            '/'
        } else if without_hash.starts_with('/') {
            without_hash
        } else {
            '/' + without_hash
        },
    }

    match after_origin.index_of('?') {
        Some(qidx) -> {
            let alen = after_origin.chars().len()
            let path_part = if qidx <= alen { after_origin.slice(0, qidx) } else { '/' }
            let q_start: int[k -> k >= 0] = qidx + 1
            let query_part = if q_start <= alen { after_origin.slice(q_start, alen) } else { '' }
            let norm_path = if path_part.len() == 0 { '/' } else { path_part }
            Pair { first: norm_path, second: query_part }
        },
        None -> Pair { first: after_origin, second: '' },
    }
}

pub fn request_from_raw(raw: RawHttpRequest) -> Request with {} {
    let pq = split_url_path_and_query(raw.url)
    let mut hdrs = Map::empty<String, String>()
    for i in 0..raw.headers.len() {
        let h = raw.headers[i]
        let low = ascii_lower(h.name)
        match hdrs.get(low) {
            Some(prev) -> {
                let sep = if low == 'cookie' { '; ' } else { ', ' }
                hdrs = hdrs.insert(low, prev + sep + h.value)
            },
            None -> {
                hdrs = hdrs.insert(low, h.value)
            },
        }
    }
    Request {
        method: parse_method(raw.method),
        path: pq.first,
        raw_query: pq.second,
        query: parse_query(pq.second),
        params: Map::empty<String, String>(),
        headers: hdrs,
        body: raw.body,
    }
}

pub fn response_to_raw(res: Response) -> RawHttpResponse with {} {
    let raw_hdrs = res.headers.map({ p ->
            RawHeader { name: p.first, value: p.second }
    })
    let code: int = res.status
    RawHttpResponse {
        status: code,
        headers: raw_hdrs,
        body: res.body,
    }
}

pub fn Request::get(url: String) -> Request with {} {
    request_from_raw(RawHttpRequest {
        method: 'GET',
        url: url,
        headers: [],
        body: '',
    })
}

pub fn Request::post_json(url: String, json_body: String) -> Request with {} {
    request_from_raw(RawHttpRequest {
        method: 'POST',
        url: url,
        headers: [RawHeader { name: 'content-type', value: 'application/json' }],
        body: json_body,
    })
}

pub fn Request::with_method(method: String, url: String, body: String) -> Request with {} {
    request_from_raw(RawHttpRequest {
        method: method,
        url: url,
        headers: [],
        body: body,
    })
}

pub fn Request::with_header(req: Request, name: String, value: String) -> Request with {} {
    Request {
        method: req.method,
        path: req.path,
        raw_query: req.raw_query,
        query: req.query,
        params: req.params,
        headers: req.headers.insert(ascii_lower(name), value),
        body: req.body,
    }
}

pub fn Request::param(req: Request, key: String) -> Option<String> with {} {
    req.params.get(key)
}

pub fn Request::query_param(req: Request, key: String) -> Option<String> with {} {
    req.query.get(key)
}

pub fn Request::header(req: Request, key: String) -> Option<String> with {} {
    req.headers.get(ascii_lower(key))
}

fn parse_accept_q(params: Vec<String>) -> float {
    let mut q = 1.0
    let mut i: int[k -> k >= 0] = 1
    while i < params.len() {
        let p = ascii_lower(params[i].trim())
        if p.starts_with('q=') {
            let plen = p.chars().len()
            if plen >= 2 {
                let q_raw = p.slice(2, plen).trim()
                match q_raw.parse_float() {
                    Ok(qv) -> {
                        q = qv
                    },
                    Err(_) -> (),
                }
            }
        }
        i = i + 1
    }
    q
}

pub fn Request::wants_markdown(req: Request) -> bool with {} {
    if ascii_lower(req.path).ends_with('.md') {
        return true
    }
    let accept_raw = match Request::header(req, 'accept') {
        Some(v) -> v,
        None -> return false,
    }
    let entries = accept_raw.split(',')
    let mut md_q = -1.0
    let mut md_idx = -1
    let mut html_q = -1.0
    let mut html_idx = -1

    for i in 0..entries.len() {
        let segs = entries[i].split(';')
        if segs.len() > 0 {
            let media = ascii_lower(segs[0].trim())
            let q = parse_accept_q(segs)
            if media == 'text/markdown' || media == 'text/x-markdown' {
                if q > md_q {
                    md_q = q
                    md_idx = i
                }
            } else if media == 'text/html' || media == 'application/xhtml+xml' {
                if q > html_q {
                    html_q = q
                    html_idx = i
                }
            }
        }
    }

    if md_q <= 0.0 {
        return false
    }
    if html_q < 0.0 {
        return true
    }
    if md_q > html_q {
        return true
    }
    if md_q == html_q && md_idx >= 0 && html_idx >= 0 && md_idx < html_idx {
        return true
    }
    false
}

pub fn estimate_markdown_tokens(md: String) -> int[t -> t >= 0] with {} {
    let byte_len = md.to_utf8_bytes().len()
    if byte_len == 0 {
        return 0
    }
    let est = (byte_len + 3) / 4
    if est >= 0 {
        est
    } else {
        0
    }
}

pub fn Response::html(status: StatusCode, html_body: String) -> Response with {} {
    Response {
        status: status,
        headers: [Pair { first: 'content-type', second: 'text/html; charset=utf-8' }],
        body: html_body,
    }
}

pub fn Response::render(status: StatusCode, node: VNode) -> Response with {} {
    Response::html(status, render_to_html(node))
}

pub fn Response::document(status: StatusCode, meta: DocumentMeta, body: VNode) -> Response with {} {
    Response::html(status, render_document(meta, body))
}

pub fn Response::json(status: StatusCode, payload: Json) -> Response with {} {
    Response {
        status: status,
        headers: [Pair { first: 'content-type', second: 'application/json; charset=utf-8' }],
        body: stringify(payload),
    }
}

pub fn Response::text(status: StatusCode, text_body: String) -> Response with {} {
    Response {
        status: status,
        headers: [Pair { first: 'content-type', second: 'text/plain; charset=utf-8' }],
        body: text_body,
    }
}

pub fn Response::markdown(status: StatusCode, md: String) -> Response with {} {
    let tokens = estimate_markdown_tokens(md)
    Response {
        status: status,
        headers: [
            Pair { first: 'content-type', second: 'text/markdown; charset=utf-8' },
            Pair { first: 'vary', second: 'Accept' },
            Pair { first: 'x-markdown-tokens', second: tokens.to_string() },
            Pair { first: 'content-signal', second: 'ai-train=yes, search=yes, ai-input=yes' },
        ],
        body: md,
    }
}

pub fn Response::redirect(status: StatusCode, location: String) -> Response with {} {
    Response {
        status: status,
        headers: [Pair { first: 'location', second: location }],
        body: '',
    }
}

pub fn Response::with_header(res: Response, name: String, value: String) -> Response with {} {
    let target = ascii_lower(name)
    let mut updated: Vec<Pair<String, String>> = []
    let mut replaced = false
    for i in 0..res.headers.len() {
        let p = res.headers[i]
        if ascii_lower(p.first) == target {
            if !replaced {
                updated = updated.push(Pair { first: name, second: value })
                replaced = true
            }
        } else {
            updated = updated.push(p)
        }
    }
    if !replaced {
        updated = updated.push(Pair { first: name, second: value })
    }
    Response {
        status: res.status,
        headers: updated,
        body: res.body,
    }
}

pub fn Response::append_header(res: Response, name: String, value: String) -> Response with {} {
    Response {
        status: res.status,
        headers: res.headers.push(Pair { first: name, second: value }),
        body: res.body,
    }
}

pub fn Response::header_value(res: Response, name: String) -> Option<String> with {} {
    let target = ascii_lower(name)
    for i in 0..res.headers.len() {
        let p = res.headers[i]
        if ascii_lower(p.first) == target {
            return Some(p.second)
        }
    }
    None
}

pub fn Response::header_values(res: Response, name: String) -> Vec<String> with {} {
    let target = ascii_lower(name)
    let mut vals: Vec<String> = []
    for i in 0..res.headers.len() {
        let p = res.headers[i]
        if ascii_lower(p.first) == target {
            vals = vals.push(p.second)
        }
    }
    vals
}

pub fn Response::bad_request_validation(err: ValidationError) -> Response with {} {
    Response::json(400, validation_error_to_json(err))
}

pub fn Response::from_http_error(err: HttpError) -> Response with {} {
    let mut fields: Vec<Pair<String, Json>> = [
        kv('ok', json_bool(false)),
        kv('error', json_str(err.code)),
        kv('message', json_str(err.message)),
    ]
    match err.details {
        Some(d) -> {
            fields = fields.push(kv('details', d))
        },
        None -> (),
    }
    Response::json(err.status, json_obj(fields))
}

extern '' {
    fn __hanabi_register_server(handler: (RawHttpRequest) -> RawHttpResponse with Async) with {}
}

pub fn serve_async(handler: (Request) -> Response with Async) with {} {
    let wrapped: (RawHttpRequest) -> RawHttpResponse with Async = { raw ->
            let req = request_from_raw(raw)
        let res = handler(req)
        response_to_raw(res)
    }
    __hanabi_register_server(wrapped)
}

pub fn serve_pure(handler: (Request) -> Response with {}) with {} {
    let wrapped: (RawHttpRequest) -> RawHttpResponse with Async = { raw ->
            let req = request_from_raw(raw)
        let res = handler(req)
        response_to_raw(res)
    }
    __hanabi_register_server(wrapped)
}
