// hanabi::fetch_out — Server-side OutboundHttp capability (Web Standard `fetch` + `AbortSignal.timeout`)
// with RFC 3986 form encoding and ergonomic JSON / OAuth2 token-exchange helpers.

use std -> *
use json -> *
use http -> { Method, RawHeader, ascii_lower, method_name }

pub type OutboundTimeoutMs = int[t -> 100 <= t && t <= 60000]

pub struct OutboundRequest {
    method: Method,
    url: String,
    headers: Vec<Pair<String, String>>,
    body: String,
    timeout_ms: int[t -> 100 <= t && t <= 60000],
}

pub struct OutboundResponse {
    status: int,
    headers: Map<String, String>,
    body: String,
}

pub capability OutboundHttp {
    fn send(req: OutboundRequest) -> Result<OutboundResponse, String> with Async
}

struct RawOutboundReq {
    method: String,
    url: String,
    headers: Vec<RawHeader>,
    body: String,
    timeout_ms: int,
}

struct RawOutboundRes {
    ok: bool,
    status: int,
    headers: Vec<RawHeader>,
    body: String,
    error: String,
}

extern '' {
    fn __hanabi_cap_outbound_send(req: RawOutboundReq) -> RawOutboundRes with Async
}

pub fn host_outbound_send(req: OutboundRequest) -> Result<OutboundResponse, String> with Async {
    let raw_hdrs = req.headers.map({ p ->
            RawHeader { name: p.first, value: p.second }
    })
    let t_ms: int = req.timeout_ms
    let raw_res = __hanabi_cap_outbound_send(RawOutboundReq {
        method: method_name(req.method),
        url: req.url,
        headers: raw_hdrs,
        body: req.body,
        timeout_ms: t_ms,
    })
    if !raw_res.ok {
        return Err(raw_res.error)
    }
    let mut hdr_map = Map::empty<String, String>()
    for i in 0..raw_res.headers.len() {
        let h = raw_res.headers[i]
        hdr_map = hdr_map.insert(ascii_lower(h.name), h.value)
    }
    Ok(OutboundResponse {
        status: raw_res.status,
        headers: hdr_map,
        body: raw_res.body,
    })
}

fn upper_hex_nibble(n: int) -> String {
    let d = n % 16
    if d == 0 {
        '0'
    } else if d == 1 {
        '1'
    } else if d == 2 {
        '2'
    } else if d == 3 {
        '3'
    } else if d == 4 {
        '4'
    } else if d == 5 {
        '5'
    } else if d == 6 {
        '6'
    } else if d == 7 {
        '7'
    } else if d == 8 {
        '8'
    } else if d == 9 {
        '9'
    } else if d == 10 {
        'A'
    } else if d == 11 {
        'B'
    } else if d == 12 {
        'C'
    } else if d == 13 {
        'D'
    } else if d == 14 {
        'E'
    } else {
        'F'
    }
}

pub fn percent_encode_component(s: String) -> String with {} {
    let bs = s.to_utf8_bytes()
    let mut out = ''
    for i in 0..bs.len() {
        let b: int = bs[i]
        let is_unreserved = (b >= 65 && b <= 90) ||
            (b >= 97 && b <= 122) ||
            (b >= 48 && b <= 57) ||
            b == 45 ||
            b == 46 ||
            b == 95 ||
            b == 126
        if is_unreserved {
            out = out + char_from_code(b).unwrap_or('')
        } else {
            out = out + '%' + upper_hex_nibble(b / 16) + upper_hex_nibble(b % 16)
        }
    }
    out
}

pub fn encode_form_urlencoded(fields: Vec<Pair<String, String>>) -> String with {} {
    fields
        .map({ p -> percent_encode_component(p.first) + '=' + percent_encode_component(p.second) })
        .join_str('&')
}

pub fn OutboundResponse::header(res: OutboundResponse, name: String) -> Option<String> with {} {
    res.headers.get(ascii_lower(name))
}

pub fn OutboundResponse::json(res: OutboundResponse) -> Result<Json, String> with {} {
    parse_json(res.body)
}

fn merge_default_headers(
    defaults: Vec<Pair<String, String>>,
    extra: Vec<Pair<String, String>>,
) -> Vec<Pair<String, String>> {
    let mut out: Vec<Pair<String, String>> = []
    for i in 0..defaults.len() {
        let d = defaults[i]
        let d_low = ascii_lower(d.first)
        let overridden = extra.some({ e -> ascii_lower(e.first) == d_low })
        if !overridden {
            out = out.push(d)
        }
    }
    for j in 0..extra.len() {
        out = out.push(extra[j])
    }
    out
}

fn parse_outbound_json_response(res: OutboundResponse) -> Result<Json, String> {
    if res.status < 200 || res.status >= 300 {
        return Err(`Outbound HTTP {res.status}: {res.body}`)
    }
    parse_json(res.body)
}

pub fn outbound_get_json(
    url: String,
    headers: Vec<Pair<String, String>>,
) -> Result<Json, String> with OutboundHttp, Async {
    let hdrs = merge_default_headers(
        [Pair { first: 'accept', second: 'application/json' }],
        headers,
    )
    let res = OutboundHttp::send(OutboundRequest {
        method: Method::Get,
        url: url,
        headers: hdrs,
        body: '',
        timeout_ms: 15000,
    })?
    parse_outbound_json_response(res)
}

pub fn outbound_post_json(
    url: String,
    payload: Json,
    headers: Vec<Pair<String, String>>,
) -> Result<Json, String> with OutboundHttp, Async {
    let hdrs = merge_default_headers(
        [
            Pair { first: 'content-type', second: 'application/json; charset=utf-8' },
            Pair { first: 'accept', second: 'application/json' },
        ],
        headers,
    )
    let res = OutboundHttp::send(OutboundRequest {
        method: Method::Post,
        url: url,
        headers: hdrs,
        body: stringify(payload),
        timeout_ms: 15000,
    })?
    parse_outbound_json_response(res)
}

pub fn outbound_post_form(
    url: String,
    form_fields: Vec<Pair<String, String>>,
    headers: Vec<Pair<String, String>>,
) -> Result<Json, String> with OutboundHttp, Async {
    let hdrs = merge_default_headers(
        [
            Pair { first: 'content-type', second: 'application/x-www-form-urlencoded; charset=utf-8' },
            Pair { first: 'accept', second: 'application/json' },
        ],
        headers,
    )
    let res = OutboundHttp::send(OutboundRequest {
        method: Method::Post,
        url: url,
        headers: hdrs,
        body: encode_form_urlencoded(form_fields),
        timeout_ms: 15000,
    })?
    parse_outbound_json_response(res)
}
