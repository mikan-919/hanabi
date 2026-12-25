// Self-hosted Hibana v0.4.1 build script for the `hanabi` CLI (`hibana build.hb`).
// Compiles `src/cli/main.hb` into a self-contained zero-dependency executable `dist/hanabi`.

use std -> *
use std::build -> { Build }

fn bytes_to_str(bs: Vec<int[b -> 0 <= b && b <= 255]>) -> String {
    let mut ints: Vec<int> = []
    for i in 0..bs.len() {
        ints = ints.push(bs[i])
    }
    from_utf8_bytes(ints).unwrap()
}

fn main() {
    let js_bytes = Build::compile('src/cli/main.hb', 'js')
    let js_text = bytes_to_str(js_bytes)
    let prelude = [
        '#!/usr/bin/env node',
        'import __hanabiCliFs from "node:fs";',
        'globalThis.__hanabi_cli_is_dir = (p) => { try { return __hanabiCliFs.statSync(p).isDirectory(); } catch (_) { return false; } };',
        'globalThis.__hanabi_cli_lstat_exists = (p) => { try { __hanabiCliFs.lstatSync(p); return true; } catch (_) { return false; } };',
    ].join_str('\n') + '\n'
    let cli_exec = prelude + js_text
    let exec_bytes = cli_exec.to_utf8_bytes()
    let mut out_ints: Vec<int> = []
    for i in 0..exec_bytes.len() {
        out_ints = out_ints.push(exec_bytes[i])
    }
    Build::write_executable('dist/hanabi', out_ints)
    println(`Built dist/hanabi ({out_ints.len()} bytes, 100% Hibana v0.4.1, 0 external deps)`)
}
