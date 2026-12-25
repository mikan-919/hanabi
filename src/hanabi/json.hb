// hanabi::json — 100% Hibana RFC 8259 JSON parser (with UTF-16 surrogate pairs & line/col errors) and serializer.

use std -> *

pub enum Json {
    Null,
    Bool(b: bool),
    Int(n: int),
    Float(x: float),
    Str(s: String),
    Arr(items: Vec<Json>),
    Obj(fields: Map<String, Json>),
}

impl Eq for Json {
    fn eq(self, other: Json) -> bool {
        match self {
            Json::Null -> match other {
                Json::Null -> true,
                _ -> false,
            },
            Json::Bool(a) -> match other {
                Json::Bool(b) -> a == b,
                _ -> false,
            },
            Json::Int(a) -> match other {
                Json::Int(b) -> a == b,
                Json::Float(b) -> a.to_float() == b,
                _ -> false,
            },
            Json::Float(a) -> match other {
                Json::Float(b) -> a == b,
                Json::Int(b) -> a == b.to_float(),
                _ -> false,
            },
            Json::Str(a) -> match other {
                Json::Str(b) -> a == b,
                _ -> false,
            },
            Json::Arr(a) -> match other {
                Json::Arr(b) -> a.eq(b),
                _ -> false,
            },
            Json::Obj(a) -> match other {
                Json::Obj(b) -> a.eq(b),
                _ -> false,
            },
        }
    }
}

fn hex_digit_char(n: int) -> String {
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
        'a'
    } else if d == 11 {
        'b'
    } else if d == 12 {
        'c'
    } else if d == 13 {
        'd'
    } else if d == 14 {
        'e'
    } else {
        'f'
    }
}

pub fn escape_json_str(s: String) -> String with {} {
    let cs = s.chars()
    let mut out = '"'
    for i in 0..cs.len() {
        let ch = cs[i]
        let cp = ch.code()
        if ch == '"' {
            out = out + '\\"'
        } else if ch == '\\' {
            out = out + '\\\\'
        } else if cp == 8 {
            out = out + '\\b'
        } else if cp == 12 {
            out = out + '\\f'
        } else if cp == 10 {
            out = out + '\\n'
        } else if cp == 13 {
            out = out + '\\r'
        } else if cp == 9 {
            out = out + '\\t'
        } else if cp >= 0 && cp < 32 {
            let hi = cp / 16
            let lo = cp % 16
            out = out + '\\u00' + hex_digit_char(hi) + hex_digit_char(lo)
        } else {
            out = out + ch
        }
    }
    out + '"'
}

pub fn stringify(v: Json) -> String with {} {
    match v {
        Json::Null -> 'null',
        Json::Bool(b) -> if b { 'true' } else { 'false' },
        Json::Int(n) -> n.to_string(),
        Json::Float(x) -> {
            let s = x.to_string()
            if s.contains('.') || s.contains('e') || s.contains('E') {
                s
            } else {
                s + '.0'
            }
        },
        Json::Str(s) -> escape_json_str(s),
        Json::Arr(xs) -> '[' + xs.map(stringify).join_str(',') + ']',
        Json::Obj(m) -> {
            let parts = m.entries().map({ p ->
                    escape_json_str(p.first) + ':' + stringify(p.second)
            })
            '{' + parts.join_str(',') + '}'
        },
    }
}

pub fn Json::stringify(v: Json) -> String with {} {
    stringify(v)
}

fn indent_pad(depth: int) -> String {
    let mut out = ''
    let mut i = 0
    while i < depth {
        out = out + '  '
        i = i + 1
    }
    out
}

fn stringify_pretty_at(v: Json, depth: int) -> String {
    match v {
        Json::Null -> 'null',
        Json::Bool(b) -> if b { 'true' } else { 'false' },
        Json::Int(n) -> n.to_string(),
        Json::Float(x) -> {
            let s = x.to_string()
            if s.contains('.') || s.contains('e') || s.contains('E') {
                s
            } else {
                s + '.0'
            }
        },
        Json::Str(s) -> escape_json_str(s),
        Json::Arr(xs) -> {
            if xs.len() == 0 {
                '[]'
            } else {
                let inner_pad = indent_pad(depth + 1)
                let outer_pad = indent_pad(depth)
                let items = xs.map({ item -> inner_pad + stringify_pretty_at(item, depth + 1) })
                '[\n' + items.join_str(',\n') + '\n' + outer_pad + ']'
            }
        },
        Json::Obj(m) -> {
            let es = m.entries()
            if es.len() == 0 {
                '{}'
            } else {
                let inner_pad = indent_pad(depth + 1)
                let outer_pad = indent_pad(depth)
                let parts = es.map({ p ->
                        inner_pad + escape_json_str(p.first) + ': ' + stringify_pretty_at(p.second, depth + 1)
                })
                '{\n' + parts.join_str(',\n') + '\n' + outer_pad + '}'
            }
        },
    }
}

pub fn stringify_pretty(v: Json) -> String with {} {
    stringify_pretty_at(v, 0)
}

impl Display for Json {
    fn to_string(self) -> String {
        stringify(self)
    }
}

struct Cursor {
    cs: Vec<String>,
    pos: Ref<int>,
    line: Ref<int>,
    col: Ref<int>,
}

fn cur_err(c: Cursor, msg: String) -> String {
    `JSON parse error at line {c.line.get()}, col {c.col.get()}: {msg}`
}

fn cur_eof(c: Cursor) -> bool {
    c.pos.get() >= c.cs.len()
}

fn cur_peek(c: Cursor) -> Option<String> {
    c.cs.get(c.pos.get())
}

fn cur_bump(c: Cursor) -> Option<String> {
    let idx = c.pos.get()
    match c.cs.get(idx) {
        None -> None,
        Some(ch) -> {
            c.pos.set(idx + 1)
            if ch == '\n' {
                c.line.set(c.line.get() + 1)
                c.col.set(1)
            } else {
                c.col.set(c.col.get() + 1)
            }
            Some(ch)
        },
    }
}

fn is_json_ws(ch: String) -> bool {
    let cp = ch.code()
    cp == 32 || cp == 9 || cp == 10 || cp == 13
}

fn is_ascii_digit(ch: String) -> bool {
    let cp = ch.code()
    cp >= 48 && cp <= 57
}

fn hex_val(ch: String) -> Option<int> {
    let cp = ch.code()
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

fn skip_ws(c: Cursor) {
    while !cur_eof(c) {
        match cur_peek(c) {
            Some(ch) -> {
                if is_json_ws(ch) {
                    let _ = cur_bump(c)
                } else {
                    break
                }
            },
            None -> break,
        }
    }
}

fn parse_hex4(c: Cursor) -> Result<int, String> {
    let mut acc = 0
    let mut i = 0
    while i < 4 {
        let ch = cur_bump(c) ? { -> cur_err(c, 'unexpected EOF inside \\uXXXX escape') }
        let d = hex_val(ch) ? { -> cur_err(c, `invalid hex digit '{ch}' in \\uXXXX escape`) }
        acc = acc * 16 + d
        i = i + 1
    }
    Ok(acc)
}

fn parse_string_lit(c: Cursor) -> Result<String, String> {
    let open = cur_bump(c) ? { -> cur_err(c, 'expected string') }
    if open != '"' {
        return Err(cur_err(c, 'expected opening quote'))
    }
    let mut out = ''
    while true {
        let ch = cur_bump(c) ? { -> cur_err(c, 'unterminated string literal') }
        if ch == '"' {
            return Ok(out)
        }
        let cp = ch.code()
        if cp >= 0 && cp < 32 {
            return Err(cur_err(c, 'unescaped control character in string'))
        }
        if ch == '\\' {
            let esc = cur_bump(c) ? { -> cur_err(c, 'unterminated escape sequence') }
            if esc == '"' {
                out = out + '"'
            } else if esc == '\\' {
                out = out + '\\'
            } else if esc == '/' {
                out = out + '/'
            } else if esc == 'b' {
                let bch = char_from_code(8) ? { e -> cur_err(c, e) }
                out = out + bch
            } else if esc == 'f' {
                let fch = char_from_code(12) ? { e -> cur_err(c, e) }
                out = out + fch
            } else if esc == 'n' {
                out = out + '\n'
            } else if esc == 'r' {
                out = out + '\r'
            } else if esc == 't' {
                out = out + '\t'
            } else if esc == 'u' {
                let code_unit = parse_hex4(c)?
                if code_unit >= 55296 && code_unit <= 56319 {
                    let b1 = cur_bump(c) ? { -> cur_err(c, 'lone high surrogate at EOF') }
                    let b2 = cur_bump(c) ? { -> cur_err(c, 'lone high surrogate without \\u low surrogate') }
                    if b1 != '\\' || b2 != 'u' {
                        return Err(cur_err(c, 'high surrogate must be followed by \\uXXXX low surrogate'))
                    }
                    let lo = parse_hex4(c)?
                    if lo < 56320 || lo > 57343 {
                        return Err(cur_err(c, 'invalid UTF-16 low surrogate range'))
                    }
                    let full_cp = 65536 + (code_unit - 55296) * 1024 + (lo - 56320)
                    let decoded = char_from_code(full_cp) ? { e -> cur_err(c, e) }
                    out = out + decoded
                } else if code_unit >= 56320 && code_unit <= 57343 {
                    return Err(cur_err(c, 'unexpected lone UTF-16 low surrogate'))
                } else {
                    let decoded = char_from_code(code_unit) ? { e -> cur_err(c, e) }
                    out = out + decoded
                }
            } else {
                return Err(cur_err(c, `invalid escape sequence '\\{esc}'`))
            }
        } else {
            out = out + ch
        }
    }
    Ok(out)
}

fn expect_keyword(c: Cursor, kw: String) -> Result<unit, String> {
    let ks = kw.chars()
    for i in 0..ks.len() {
        let got = cur_bump(c) ? { -> cur_err(c, `unexpected EOF while reading '{kw}'`) }
        if got != ks[i] {
            return Err(cur_err(c, `expected '{kw}'`))
        }
    }
    Ok(())
}

fn parse_number_val(c: Cursor) -> Result<Json, String> {
    let start_line = c.line.get()
    let start_col = c.col.get()
    let mut raw = ''
    let mut is_float = false

    match cur_peek(c) {
        Some(ch) -> {
            if ch == '-' {
                let _ = cur_bump(c)
                raw = raw + '-'
            }
        },
        None -> return Err(cur_err(c, 'expected number')),
    }

    let first_d = cur_bump(c) ? { -> cur_err(c, 'expected digit in number') }
    if !is_ascii_digit(first_d) {
        return Err(`JSON parse error at line {start_line}, col {start_col}: invalid number start '{first_d}'`)
    }
    raw = raw + first_d

    if first_d == '0' {
        match cur_peek(c) {
            Some(next_c) -> {
                if is_ascii_digit(next_c) {
                    return Err(cur_err(c, 'leading zeros are not allowed in JSON numbers'))
                }
            },
            None -> (),
        }
    } else {
        while true {
            match cur_peek(c) {
                Some(d) -> {
                    if is_ascii_digit(d) {
                        let _ = cur_bump(c)
                        raw = raw + d
                    } else {
                        break
                    }
                },
                None -> break,
            }
        }
    }

    match cur_peek(c) {
        Some(dot) -> {
            if dot == '.' {
                is_float = true
                let _ = cur_bump(c)
                raw = raw + '.'
                let mut frac_digits = 0
                while true {
                    match cur_peek(c) {
                        Some(d) -> {
                            if is_ascii_digit(d) {
                                let _ = cur_bump(c)
                                raw = raw + d
                                frac_digits = frac_digits + 1
                            } else {
                                break
                            }
                        },
                        None -> break,
                    }
                }
                if frac_digits == 0 {
                    return Err(cur_err(c, 'expected fractional digits after decimal point'))
                }
            }
        },
        None -> (),
    }

    match cur_peek(c) {
        Some(ech) -> {
            if ech == 'e' || ech == 'E' {
                is_float = true
                let _ = cur_bump(c)
                raw = raw + ech
                match cur_peek(c) {
                    Some(sign) -> {
                        if sign == '+' || sign == '-' {
                            let _ = cur_bump(c)
                            raw = raw + sign
                        }
                    },
                    None -> (),
                }
                let mut exp_digits = 0
                while true {
                    match cur_peek(c) {
                        Some(d) -> {
                            if is_ascii_digit(d) {
                                let _ = cur_bump(c)
                                raw = raw + d
                                exp_digits = exp_digits + 1
                            } else {
                                break
                            }
                        },
                        None -> break,
                    }
                }
                if exp_digits == 0 {
                    return Err(cur_err(c, 'expected digits in exponent'))
                }
            }
        },
        None -> (),
    }

    if !is_float && raw != '-0' {
        match raw.parse_int() {
            Ok(n) -> return Ok(Json::Int(n)),
            Err(_) -> (),
        }
    }
    let fv = raw.parse_float() ? { _ -> `JSON parse error at line {start_line}, col {start_col}: number out of range '{raw}'` }
    Ok(Json::Float(fv))
}

fn parse_value(c: Cursor) -> Result<Json, String> {
    skip_ws(c)
    let ch = cur_peek(c) ? { -> cur_err(c, 'unexpected EOF while expecting JSON value') }
    if ch == 'n' {
        expect_keyword(c, 'null')?
        Ok(Json::Null)
    } else if ch == 't' {
        expect_keyword(c, 'true')?
        Ok(Json::Bool(true))
    } else if ch == 'f' {
        expect_keyword(c, 'false')?
        Ok(Json::Bool(false))
    } else if ch == '"' {
        let s = parse_string_lit(c)?
        Ok(Json::Str(s))
    } else if ch == '[' {
        let _ = cur_bump(c)
        skip_ws(c)
        let mut items: Vec<Json> = []
        match cur_peek(c) {
            Some(c0) -> {
                if c0 == ']' {
                    let _ = cur_bump(c)
                    return Ok(Json::Arr(items))
                }
            },
            None -> return Err(cur_err(c, 'unterminated JSON array')),
        }
        while true {
            let elem = parse_value(c)?
            items = items.push(elem)
            skip_ws(c)
            let sep = cur_bump(c) ? { -> cur_err(c, 'unterminated JSON array') }
            if sep == ']' {
                return Ok(Json::Arr(items))
            } else if sep == ',' {
                skip_ws(c)
                match cur_peek(c) {
                    Some(nxt) -> {
                        if nxt == ']' {
                            return Err(cur_err(c, 'trailing comma is not allowed in JSON array'))
                        }
                    },
                    None -> return Err(cur_err(c, 'unexpected EOF after comma in array')),
                }
            } else {
                return Err(cur_err(c, `expected ',' or ']' in array, got '{sep}'`))
            }
        }
        Ok(Json::Arr(items))
    } else if ch == '{' {
        let _ = cur_bump(c)
        skip_ws(c)
        let mut fields = Map::empty<String, Json>()
        match cur_peek(c) {
            Some(c0) -> {
                if c0 == '}' {
                    let _ = cur_bump(c)
                    return Ok(Json::Obj(fields))
                }
            },
            None -> return Err(cur_err(c, 'unterminated JSON object')),
        }
        while true {
            skip_ws(c)
            let key_start = cur_peek(c) ? { -> cur_err(c, 'expected string key in object') }
            if key_start != '"' {
                return Err(cur_err(c, `expected string key in object, got '{key_start}'`))
            }
            let key = parse_string_lit(c)?
            skip_ws(c)
            let colon = cur_bump(c) ? { -> cur_err(c, 'expected colon after object key') }
            if colon != ':' {
                return Err(cur_err(c, `expected ':' after object key, got '{colon}'`))
            }
            let val = parse_value(c)?
            fields = fields.insert(key, val)
            skip_ws(c)
            let sep = cur_bump(c) ? { -> cur_err(c, 'unterminated JSON object') }
            if sep == '}' {
                return Ok(Json::Obj(fields))
            } else if sep == ',' {
                skip_ws(c)
                match cur_peek(c) {
                    Some(nxt) -> {
                        if nxt == '}' {
                            return Err(cur_err(c, 'trailing comma is not allowed in JSON object'))
                        }
                    },
                    None -> return Err(cur_err(c, 'unexpected EOF after comma in object')),
                }
            } else {
                return Err(cur_err(c, `expected ',' or '}}' in object, got '{sep}'`))
            }
        }
        Ok(Json::Obj(fields))
    } else if ch == '-' || is_ascii_digit(ch) {
        parse_number_val(c)
    } else {
        Err(cur_err(c, `unexpected token '{ch}'`))
    }
}

pub fn parse_json(src: String) -> Result<Json, String> with {} {
    let cursor = Cursor {
        cs: src.chars(),
        pos: Ref::new(0),
        line: Ref::new(1),
        col: Ref::new(1),
    }
    let root = parse_value(cursor)?
    skip_ws(cursor)
    if !cur_eof(cursor) {
        let extra = cur_peek(cursor).unwrap_or('?')
        return Err(cur_err(cursor, `unexpected trailing token '{extra}' after root JSON value`))
    }
    Ok(root)
}

pub fn Json::parse(src: String) -> Result<Json, String> with {} {
    parse_json(src)
}

pub fn json_null() -> Json with {} {
    Json::Null
}

pub fn json_bool(b: bool) -> Json with {} {
    Json::Bool(b)
}

pub fn json_int(n: int) -> Json with {} {
    Json::Int(n)
}

pub fn json_float(x: float) -> Json with {} {
    Json::Float(x)
}

pub fn json_str(s: String) -> Json with {} {
    Json::Str(s)
}

pub fn json_arr(items: Vec<Json>) -> Json with {} {
    Json::Arr(items)
}

pub fn json_obj(entries: Vec<Pair<String, Json>>) -> Json with {} {
    Json::Obj(Map::from_entries(entries))
}

pub fn kv(key: String, val: Json) -> Pair<String, Json> with {} {
    Pair { first: key, second: val }
}

pub fn get_field(v: Json, key: String) -> Option<Json> with {} {
    match v {
        Json::Obj(m) -> m.get(key),
        _ -> None,
    }
}

pub fn as_str(v: Json) -> Option<String> with {} {
    match v {
        Json::Str(s) -> Some(s),
        _ -> None,
    }
}

pub fn as_int(v: Json) -> Option<int> with {} {
    match v {
        Json::Int(n) -> Some(n),
        _ -> None,
    }
}

pub fn as_float(v: Json) -> Option<float> with {} {
    match v {
        Json::Float(x) -> Some(x),
        Json::Int(n) -> Some(n.to_float()),
        _ -> None,
    }
}

pub fn as_bool(v: Json) -> Option<bool> with {} {
    match v {
        Json::Bool(b) -> Some(b),
        _ -> None,
    }
}

pub fn as_arr(v: Json) -> Option<Vec<Json>> with {} {
    match v {
        Json::Arr(xs) -> Some(xs),
        _ -> None,
    }
}
