// hanabi::crypto — WebCrypto CryptoClock capability, pure-Hibana constant-time byte XOR comparison,
// and stateless HMAC-SHA256 signed session/CSRF token helpers.

use std -> *

pub type RandomByteLen = int[n -> 1 <= n && n <= 64]

pub capability CryptoClock {
    fn now_unix_ms() -> int with {}
    fn random_hex(bytes: RandomByteLen) -> String with {}
    fn sha256_hex(data: String) -> String with Async
    fn hmac_sha256_hex(secret: String, message: String) -> String with Async
}

extern '' {
    fn __hanabi_cap_now_unix_ms() -> int with {}
    fn __hanabi_cap_random_hex(bytes: int) -> String with {}
    fn __hanabi_cap_sha256_hex(data: String) -> String with Async
    fn __hanabi_cap_hmac_sha256_hex(secret: String, message: String) -> String with Async
}

pub fn host_now_unix_ms() -> int with {} {
    __hanabi_cap_now_unix_ms()
}

pub fn host_random_hex(bytes: RandomByteLen) -> String with {} {
    let n: int = bytes
    __hanabi_cap_random_hex(n)
}

pub fn host_sha256_hex(data: String) -> String with Async {
    __hanabi_cap_sha256_hex(data)
}

pub fn host_hmac_sha256_hex(secret: String, message: String) -> String with Async {
    __hanabi_cap_hmac_sha256_hex(secret, message)
}

// Branchless 8-bit bitwise XOR over UTF-8 bytes (0..=255).
fn byte_xor(x: int, y: int) -> int {
    let b0 = ((x % 2) + (y % 2)) % 2
    let b1 = (((x / 2) % 2) + ((y / 2) % 2)) % 2
    let b2 = (((x / 4) % 2) + ((y / 4) % 2)) % 2
    let b3 = (((x / 8) % 2) + ((y / 8) % 2)) % 2
    let b4 = (((x / 16) % 2) + ((y / 16) % 2)) % 2
    let b5 = (((x / 32) % 2) + ((y / 32) % 2)) % 2
    let b6 = (((x / 64) % 2) + ((y / 64) % 2)) % 2
    let b7 = (((x / 128) % 2) + ((y / 128) % 2)) % 2
    b0 + b1 * 2 + b2 * 4 + b3 * 8 + b4 * 16 + b5 * 32 + b6 * 64 + b7 * 128
}

// Branchless 8-bit bitwise OR accumulator: for bits p, q in {0, 1}, (p + q + 1) / 2 == p | q.
fn byte_or(x: int, y: int) -> int {
    let b0 = ((x % 2) + (y % 2) + 1) / 2
    let b1 = (((x / 2) % 2) + ((y / 2) % 2) + 1) / 2
    let b2 = (((x / 4) % 2) + ((y / 4) % 2) + 1) / 2
    let b3 = (((x / 8) % 2) + ((y / 8) % 2) + 1) / 2
    let b4 = (((x / 16) % 2) + ((y / 16) % 2) + 1) / 2
    let b5 = (((x / 32) % 2) + ((y / 32) % 2) + 1) / 2
    let b6 = (((x / 64) % 2) + ((y / 64) % 2) + 1) / 2
    let b7 = (((x / 128) % 2) + ((y / 128) % 2) + 1) / 2
    b0 + b1 * 2 + b2 * 4 + b3 * 8 + b4 * 16 + b5 * 32 + b6 * 64 + b7 * 128
}

// Constant-time UTF-8 byte comparison using bitwise XOR + OR accumulation without early exit on mismatch.
pub fn timing_safe_eq(a: String, b: String) -> bool with {} {
    let ab = a.to_utf8_bytes()
    let bb = b.to_utf8_bytes()
    let alen = ab.len()
    let blen = bb.len()
    let span = if alen >= blen { alen } else { blen }
    let mut diff = 0
    let mut i: int[k -> k >= 0] = 0
    while i < span {
        let xb: int = if i < alen { ab[i] } else { 0 }
        let yb: int = if i < blen { bb[i] } else { 0 }
        diff = byte_or(diff, byte_xor(xb, yb))
        i = i + 1
    }
    alen == blen && diff == 0
}

pub fn sign_token(
    secret: String,
    payload_b64url_or_hex: String,
    expires_at_ms: int,
) -> String with CryptoClock, Async {
    let exp_str = expires_at_ms.to_string()
    let signing_input = payload_b64url_or_hex + '.' + exp_str
    let sig = CryptoClock::hmac_sha256_hex(secret, signing_input)
    signing_input + '.' + sig
}

pub fn verify_token(secret: String, token: String) -> Option<String> with CryptoClock, Async {
    let parts = token.split('.')
    let n = parts.len()
    if n < 3 {
        return None
    }
    let exp_idx: int[k -> k >= 0] = n - 2
    let sig_idx: int[k -> k >= 0] = n - 1
    if exp_idx >= n || sig_idx >= n {
        return None
    }
    let exp_str = parts[exp_idx]
    let sig = parts[sig_idx]
    if exp_str.len() == 0 || sig.len() == 0 {
        return None
    }
    let mut payload_parts: Vec<String> = []
    let mut i: int[k -> k >= 0] = 0
    while i < exp_idx {
        if i < n {
            payload_parts = payload_parts.push(parts[i])
        }
        i = i + 1
    }
    let payload = payload_parts.join_str('.')
    if payload.len() == 0 {
        return None
    }
    let exp_ms = match exp_str.parse_int() {
        Ok(v) -> v,
        Err(_) -> return None,
    }
    let expected_sig = CryptoClock::hmac_sha256_hex(secret, payload + '.' + exp_str)
    let sig_ok = timing_safe_eq(expected_sig, sig)
    let now_ms = CryptoClock::now_unix_ms()
    if sig_ok && now_ms <= exp_ms {
        Some(payload)
    } else {
        None
    }
}
