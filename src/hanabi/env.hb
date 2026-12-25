// hanabi::env — Server environment & secrets capability (Cloudflare Worker `env[key]` -> Node `process.env[key]`).

use std -> *

pub capability WorkerEnv {
    fn get(key: String) -> Option<String> with {}
}

struct RawEnvLookup {
    found: bool,
    value: String,
}

extern '' {
    fn __hanabi_cap_env_get(key: String) -> RawEnvLookup with {}
}

pub fn host_worker_env_get(key: String) -> Option<String> with {} {
    let raw = __hanabi_cap_env_get(key)
    if raw.found {
        Some(raw.value)
    } else {
        None
    }
}

pub fn env_or(key: String, fallback: String) -> String with WorkerEnv {
    WorkerEnv::get(key).unwrap_or(fallback)
}

pub fn require_env(key: String) -> Result<String, String> with WorkerEnv {
    match WorkerEnv::get(key) {
        Some(v) -> if v.len() > 0 {
            Ok(v)
        } else {
            Err(`Required environment secret '{key}' is empty`)
        },
        None -> Err(`Missing required environment secret '{key}'`),
    }
}
