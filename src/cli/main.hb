// hanabi CLI (v0.2.0) — Written 100% in Hibana v0.4.1.
// Commands:
//   hanabi check [dir]
//   hanabi test [dir]
//   hanabi dev [dir] [--port 3000]
//   hanabi build [dir] [--target <node|cloudflare>]
//   hanabi new <app-name>
//   hanabi --version | --help

use std -> *
use std::env -> { Env }
use std::fs -> { Fs }
use hanabi::json -> { escape_json_str }

extern 'node:child_process' {
    fn spawnSync(cmd: String, args: Vec<String>, opts: SpawnOpts) -> SpawnResult with {}
}

extern 'node:fs' {
    fn readdirSync(dir: String) -> Vec<String> with {}
    fn mkdirSync(dir: String, opts: MkdirOpts) with {}
    fn symlinkSync(target: String, link_path: String) with {}
    fn copyFileSync(src: String, dst: String) with {}
}

extern '' {
    fn __hanabi_cli_is_dir(p: String) -> bool with {}
    fn __hanabi_cli_lstat_exists(p: String) -> bool with {}
}

extern 'node:path' {
    fn resolve(p: String) -> String with {}
    fn join(a: String, b: String) -> String with {}
    fn basename(p: String) -> String with {}
    fn dirname(p: String) -> String with {}
    fn relative(from: String, to: String) -> String with {}
}

struct SpawnOpts {
    stdio: String,
}

struct SpawnResult {
    status: int,
}

struct MkdirOpts {
    recursive: bool,
}

fn print_usage() {
    println('hanabi 0.2.0 — Zero-dependency fullstack web + MCP framework in 100% Hibana')
    println('')
    println('Usage:')
    println('  hanabi check [dir]                          Static type + JSX + refinement proof check')
    println('  hanabi test [dir]                           Run 0ms zero-port fullstack & unit tests')
    println('  hanabi dev [dir] [--port <3000>]            Start stateful fullstack HMR dev server')
    println('  hanabi build [dir] [--target <node|cloudflare>]')
    println('                                              Build standalone Node.js or Cloudflare Workers bundle')
    println('  hanabi new <app-name>                       Scaffold a new fullstack hanabi project')
    println('  hanabi --version | --help')
}

fn hibana_bin() -> String {
    match Env::var('HIBANA_BIN') {
        Some(b) -> if b.len() > 0 { b } else { 'hibana' },
        None -> {
            match Env::var('HOME') {
                Some(home) -> {
                    let candidate = join(home, '.local/bin/hibana')
                    if Fs::exists(candidate) {
                        candidate
                    } else {
                        'hibana'
                    }
                },
                None -> 'hibana',
            }
        },
    }
}

fn hanabi_home() -> String {
    match Env::var('HANABI_HOME') {
        Some(h) -> if h.len() > 0 { resolve(h) } else { resolve('.') },
        None -> {
            if Fs::exists('src/hanabi/jsx.hb') && Fs::exists('runtime/browser_dom.mjs') {
                resolve('.')
            } else {
                match Env::var('HOME') {
                    Some(home) -> {
                        let share_dir = join(home, '.local/share/hanabi')
                        if Fs::exists(join(share_dir, 'src/hanabi/jsx.hb')) {
                            share_dir
                        } else {
                            let ghq_dir = join(home, 'ghq/github.com/mikan-919/hanabi')
                            if Fs::exists(join(ghq_dir, 'src/hanabi/jsx.hb')) {
                                ghq_dir
                            } else {
                                resolve('.')
                            }
                        }
                    },
                    None -> resolve('.'),
                }
            }
        },
    }
}

fn exec_inherit(cmd: String, args: Vec<String>) -> int {
    let res = spawnSync(cmd, args, SpawnOpts { stdio: 'inherit' })
    res.status
}

fn is_dir(p: String) -> bool {
    __hanabi_cli_is_dir(p)
}

fn path_or_symlink_exists(p: String) -> bool {
    __hanabi_cli_lstat_exists(p)
}

fn ensure_dir(dir: String) {
    mkdirSync(dir, MkdirOpts { recursive: true })
}

fn ensure_hanabi_link(app_dir: String, fw_home: String) {
    let src_dir = join(app_dir, 'src')
    if !is_dir(src_dir) {
        return
    }
    let link_path = join(src_dir, 'hanabi')
    let fw_hanabi = join(fw_home, 'src/hanabi')
    if !path_or_symlink_exists(link_path) && is_dir(fw_hanabi) {
        let rel = relative(src_dir, fw_hanabi)
        symlinkSync(rel, link_path)
    }
}

fn collect_hb_files(root_dir: String, only_tests: bool) -> Vec<String> {
    let mut out: Vec<String> = []
    if !is_dir(root_dir) {
        if Fs::exists(root_dir) && root_dir.ends_with('.hb') {
            return [root_dir]
        }
        return out
    }
    let entries = readdirSync(root_dir)
    for i in 0..entries.len() {
        let name = entries[i]
        if name == '.git' || name == 'dist' || name == '.hanabi' || name == 'node_modules' || name == '.wrangler' {
            continue
        }
        let full = join(root_dir, name)
        // Skip symlinked framework directory inside app/src/hanabi or tests/hanabi
        if name == 'hanabi' && dirname(full) != join(hanabi_home(), 'src') {
            continue
        }
        if is_dir(full) {
            let sub = collect_hb_files(full, only_tests)
            for j in 0..sub.len() {
                out = out.push(sub[j])
            }
        } else if name.ends_with('.hb') {
            if only_tests {
                if name.ends_with('_test.hb') || basename(dirname(full)) == 'tests' {
                    out = out.push(full)
                }
            } else {
                out = out.push(full)
            }
        }
    }
    out
}

fn collect_public_files(base_dir: String, cur_dir: String) -> Vec<Pair<String, String>> {
    let mut out: Vec<Pair<String, String>> = []
    if !is_dir(cur_dir) {
        return out
    }
    let entries = readdirSync(cur_dir)
    for i in 0..entries.len() {
        let name = entries[i]
        if name.starts_with('.') {
            continue
        }
        let full = join(cur_dir, name)
        if is_dir(full) {
            let sub = collect_public_files(base_dir, full)
            for j in 0..sub.len() {
                out = out.push(sub[j])
            }
        } else {
            let rel = relative(base_dir, full).replace('\\', '/')
            let url_path = '/' + rel
            out = out.push(Pair { first: url_path, second: full })
        }
    }
    out
}

fn copy_dir_recursive(src_dir: String, dst_dir: String) {
    if !is_dir(src_dir) {
        return
    }
    ensure_dir(dst_dir)
    let entries = readdirSync(src_dir)
    for i in 0..entries.len() {
        let name = entries[i]
        if name.starts_with('.') {
            continue
        }
        let s_full = join(src_dir, name)
        let d_full = join(dst_dir, name)
        if is_dir(s_full) {
            copy_dir_recursive(s_full, d_full)
        } else {
            copyFileSync(s_full, d_full)
        }
    }
}

fn mime_for_path(p: String) -> String {
    if p.ends_with('.mjs') || p.ends_with('.js') {
        'text/javascript; charset=utf-8'
    } else if p.ends_with('.css') {
        'text/css; charset=utf-8'
    } else if p.ends_with('.html') {
        'text/html; charset=utf-8'
    } else if p.ends_with('.svg') {
        'image/svg+xml'
    } else if p.ends_with('.json') {
        'application/json; charset=utf-8'
    } else if p.ends_with('.md') {
        'text/markdown; charset=utf-8'
    } else if p.ends_with('.txt') {
        'text/plain; charset=utf-8'
    } else {
        'application/octet-stream'
    }
}

fn strip_bundle_imports(js_src: String) -> String {
    let lines = js_src.split('\n')
    let mut out: Vec<String> = []
    let mut skipping = false
    for i in 0..lines.len() {
        let line = lines[i]
        let trimmed = line.trim()
        if trimmed == '// @hanabi-bundle-strip-start' {
            skipping = true
        } else if trimmed == '// @hanabi-bundle-strip-end' {
            skipping = false
        } else if !skipping {
            out = out.push(line)
        }
    }
    out.join_str('\n')
}

fn cmd_check(args: Vec<String>) -> int {
    let target_dir = if args.len() >= 2 { resolve(args[1]) } else { resolve('.') }
    let fw = hanabi_home()
    ensure_hanabi_link(target_dir, fw)
    if is_dir(join(target_dir, 'site')) {
        ensure_hanabi_link(join(target_dir, 'site'), fw)
    }
    if is_dir(join(target_dir, 'examples/launchpad')) {
        ensure_hanabi_link(join(target_dir, 'examples/launchpad'), fw)
    }
    let files = collect_hb_files(target_dir, false)
    if files.len() == 0 {
        eprintln(`hanabi check: no .hb files found in {target_dir}`)
        return 1
    }
    let mut cmd_args: Vec<String> = ['check']
    for i in 0..files.len() {
        cmd_args = cmd_args.push(files[i])
    }
    let rc = exec_inherit(hibana_bin(), cmd_args)
    if rc == 0 {
        println(`[hanabi check] verified {files.len()} Hibana module(s) with 0 errors`)
    }
    rc
}

fn cmd_test(args: Vec<String>) -> int {
    let target_dir = if args.len() >= 2 { resolve(args[1]) } else { resolve('.') }
    let fw = hanabi_home()
    ensure_hanabi_link(target_dir, fw)
    if is_dir(join(target_dir, 'site')) {
        ensure_hanabi_link(join(target_dir, 'site'), fw)
    }
    if is_dir(join(target_dir, 'examples/launchpad')) {
        ensure_hanabi_link(join(target_dir, 'examples/launchpad'), fw)
    }
    let test_files = collect_hb_files(target_dir, true)
    if test_files.len() == 0 {
        eprintln(`hanabi test: no *_test.hb files found in {target_dir}`)
        return 1
    }
    let hb = hibana_bin()
    for i in 0..test_files.len() {
        let tf = test_files[i]
        println(`[hanabi test] running {relative(target_dir, tf)}`)
        let rc = exec_inherit(hb, ['test', tf])
        if rc != 0 {
            return rc
        }
    }
    0
}

fn cmd_dev(args: Vec<String>) -> int {
    let mut app_dir = '.'
    let mut port = '3000'
    let mut i: int[k -> k >= 0] = 1
    while i < args.len() {
        let a = args[i]
        if (a == '--port' || a == '-p') && i + 1 < args.len() {
            let nxt: int[k -> k >= 0] = i + 1
            if nxt < args.len() {
                port = args[nxt]
            }
            i = i + 2
        } else if !a.starts_with('-') {
            app_dir = a
            i = i + 1
        } else {
            i = i + 1
        }
    }
    let fw = hanabi_home()
    let dev_script = join(fw, 'runtime/dev_server.mjs')
    exec_inherit('node', [
        dev_script,
        '--app-dir',
        resolve(app_dir),
        '--port',
        port,
        '--hibana',
        hibana_bin(),
        '--framework-dir',
        fw,
    ])
}

fn strip_use_strict(js: String) -> String {
    if js.starts_with('"use strict";\n') {
        js.slice(14, js.chars().len())
    } else {
        js
    }
}

fn cmd_build(args: Vec<String>) -> Result<int, String> {
    let mut app_dir_raw = '.'
    let mut target = 'node'
    let mut i: int[k -> k >= 0] = 1
    while i < args.len() {
        let a = args[i]
        if (a == '--target' || a == '-t') && i + 1 < args.len() {
            let nxt: int[k -> k >= 0] = i + 1
            if nxt < args.len() {
                target = args[nxt]
            }
            i = i + 2
        } else if !a.starts_with('-') {
            app_dir_raw = a
            i = i + 1
        } else {
            return Err(`Unknown option for hanabi build: {a}`)
        }
    }

    if target != 'node' && target != 'cloudflare' {
        return Err(`Unsupported build target '{target}' (expected 'node' or 'cloudflare')`)
    }

    let app_dir = resolve(app_dir_raw)
    let fw = hanabi_home()
    ensure_hanabi_link(app_dir, fw)

    let server_hb = join(app_dir, 'src/server.hb')
    let client_hb = join(app_dir, 'src/client.hb')
    if !Fs::exists(server_hb) {
        return Err(`Missing server entrypoint: {server_hb}`)
    }

    let dist_dir = join(app_dir, 'dist')
    let dist_public = join(dist_dir, 'public')
    let dist_assets = join(dist_public, 'assets')
    let cache_dir = join(app_dir, '.hanabi')
    ensure_dir(dist_assets)
    ensure_dir(cache_dir)

    // Copy static public/ directory if present
    let src_public = join(app_dir, 'public')
    if is_dir(src_public) {
        copy_dir_recursive(src_public, dist_public)
    }

    let hb = hibana_bin()
    let browser_dom_js = Fs::read_text(join(fw, 'runtime/browser_dom.mjs'))?
    let server_caps_js = Fs::read_text(join(fw, 'runtime/server_caps.mjs'))?

    // 1. Build client Island bundle (`dist/public/assets/client.mjs`)
    let client_out_path = join(dist_assets, 'client.mjs')
    if Fs::exists(client_hb) {
        let tmp_client = join(cache_dir, 'build.client.raw.mjs')
        let rc_c = exec_inherit(hb, ['build', '-t', 'js', client_hb, '-o', tmp_client])
        if rc_c != 0 {
            return Err('Failed to compile src/client.hb')
        }
        let raw_client_js = Fs::read_text(tmp_client)?
        let bundled_client = '// hanabi client bundle (zero external dependencies)\n' +
        browser_dom_js +
        '\n// --- compiled client.hb ---\n' +
        strip_use_strict(raw_client_js)
        Fs::write_text(client_out_path, bundled_client)?
    } else {
        Fs::write_text(client_out_path, browser_dom_js)?
    }

    // 2. Compile server.hb to ESM core
    let tmp_server = join(cache_dir, 'build.server.raw.mjs')
    let rc_s = exec_inherit(hb, ['build', '-t', 'js', server_hb, '-o', tmp_server])
    if rc_s != 0 {
        return Err('Failed to compile src/server.hb')
    }
    let raw_server_js = strip_use_strict(Fs::read_text(tmp_server)?)

    if target == 'node' {
        let node_host_js = strip_bundle_imports(Fs::read_text(join(fw, 'runtime/node_host.mjs'))?)
        let server_bundle = [
            '#!/usr/bin/env node',
            '// Generated by hanabi build --target node (0 node_modules)',
            server_caps_js,
            '',
            node_host_js,
            '',
            'let __hanabiServerHandler = null;',
            'globalThis.__hanabi_register_server = (fn) => { __hanabiServerHandler = fn; };',
            '',
            '// --- compiled server.hb (IIFE-isolated) ---',
            '(() => {',
            raw_server_js,
            '})();',
            '',
            'export async function handleRequest(rawReq, env = null) {',
            '  if (typeof __hanabiServerHandler !== "function") throw new Error("hanabi handler not registered");',
            '  const bundleAppDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");',
            '  return await runWithHanabiRequestContext(',
            '    { target: "node", env: env || process.env, appDir: bundleAppDir },',
            '    () => __hanabiServerHandler(rawReq)',
            '  );',
            '}',
            '',
            'const __isMain = process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1]);',
            'if (__isMain) {',
            '  const port = Number(process.env.PORT || 3000);',
            '  const host = process.env.HOST || "0.0.0.0";',
            '  startNodeServer({ handler: __hanabiServerHandler, port, host });',
            '}',
            '',
        ].join_str('\n')
        let out_server = join(dist_dir, 'server.mjs')
        Fs::write_text(out_server, server_bundle)?
        println(`[hanabi build] target=node -> {relative(app_dir, out_server)} & {relative(app_dir, client_out_path)}`)
    } else {
        // Target: cloudflare (Workers Static Assets + D1/secrets + self-contained INLINE_ASSETS fallback)
        let cf_adapter_js = strip_bundle_imports(Fs::read_text(join(fw, 'runtime/cloudflare_worker.mjs'))?)
        let pub_files = collect_public_files(dist_public, dist_public)
        let mut asset_entries: Vec<String> = []
        for k in 0..pub_files.len() {
            let pf = pub_files[k]
            let url_p = pf.first
            let disk_p = pf.second
            if url_p.ends_with('.mjs') || url_p.ends_with('.js') || url_p.ends_with('.css') || url_p.ends_with('.svg') || url_p.ends_with('.html') || url_p.ends_with('.json') || url_p.ends_with('.md') || url_p.ends_with('.txt') {
                let text_body = Fs::read_text(disk_p)?
                let mime = mime_for_path(url_p)
                let entry_js = '  ' + escape_json_str(url_p) + ': { contentType: ' + escape_json_str(mime) + ', body: ' + escape_json_str(text_body) + ' }'
                asset_entries = asset_entries.push(entry_js)
            }
        }

        let inline_map_js = 'const __HANABI_INLINE_ASSETS = {\n' + asset_entries.join_str(',\n') + '\n};'
        let worker_bundle = [
            '// Generated by hanabi build --target cloudflare (0 node_modules, Workers Static Assets + D1 + Inline Fallback)',
            server_caps_js,
            '',
            cf_adapter_js,
            '',
            inline_map_js,
            '',
            'let __hanabiEdgeHandler = null;',
            'globalThis.__hanabi_register_server = (fn) => { __hanabiEdgeHandler = fn; };',
            '',
            '// --- compiled server.hb (IIFE-isolated) ---',
            '(() => {',
            raw_server_js,
            '})();',
            '',
            'const __worker = createCloudflareWorker(() => __hanabiEdgeHandler, __HANABI_INLINE_ASSETS);',
            'export default __worker;',
            '',
        ].join_str('\n')

        let out_worker = join(dist_dir, 'worker.mjs')
        Fs::write_text(out_worker, worker_bundle)?

        let wrangler_path = join(app_dir, 'wrangler.toml')
        if !Fs::exists(wrangler_path) {
            let app_name = basename(app_dir)
            let wrangler_toml = [
                `name = "{app_name}"`,
                'main = "dist/worker.mjs"',
                'compatibility_date = "2026-12-01"',
                '',
                '[observability]',
                'enabled = true',
                '',
                '[assets]',
                'directory = "dist/public"',
                'binding = "ASSETS"',
                'not_found_handling = "none"',
                'run_worker_first = true',
                '',
            ].join_str('\n')
            Fs::write_text(wrangler_path, wrangler_toml)?
        }
        println(`[hanabi build] target=cloudflare -> {relative(app_dir, out_worker)} + {relative(app_dir, dist_public)}/`)
    }

    Ok(0)
}

fn cmd_new(args: Vec<String>) -> Result<int, String> {
    if args.len() < 2 {
        return Err('Usage: hanabi new <app-name>')
    }
    let raw_name = args[1]
    let target_dir = resolve(raw_name)
    let app_name = basename(target_dir)
    if Fs::exists(target_dir) {
        return Err(`Directory already exists: {target_dir}`)
    }

    ensure_dir(join(target_dir, 'src'))
    ensure_dir(join(target_dir, 'public'))
    ensure_hanabi_link(target_dir, hanabi_home())

    let gitignore = 'dist/\n.hanabi/\n.wrangler/\nnode_modules/\n'
    Fs::write_text(join(target_dir, '.gitignore'), gitignore)?

    let wrangler = [
        `name = "{app_name}"`,
        'main = "dist/worker.mjs"',
        'compatibility_date = "2026-12-01"',
        '',
        '[assets]',
        'directory = "dist/public"',
        'binding = "ASSETS"',
        'not_found_handling = "none"',
        'run_worker_first = true',
        '',
    ].join_str('\n')
    Fs::write_text(join(target_dir, 'wrangler.toml'), wrangler)?

    let shared_hb = [
        'use std -> *',
        'use hanabi::json -> *',
        'use hanabi::schema -> *',
        '',
        'pub type MessageText = String[s -> s.len() >= 1 && s.len() <= 80]',
        '',
        'pub fn validate_message(raw: String) -> Result<MessageText, ValidationError> with {} {',
        '    let obj = decode_json_body(raw)?',
        '    let text = req_str(obj, \'message\')?',
        '    check_refined<MessageText>(\'message\', refine<MessageText>(text), \'1 <= len <= 80\')',
        '}',
        '',
    ].join_str('\n')
    Fs::write_text(join(target_dir, 'src/shared.hb'), shared_hb)?

    let server_hb = [
        'use std -> *',
        'use hanabi::jsx -> *',
        'use hanabi::ssr -> *',
        'use hanabi::json -> *',
        'use hanabi::http -> *',
        'use hanabi::router -> *',
        'use shared -> { validate_message }',
        '',
        'pub enum RouteId {',
        '    Home,',
        '    EchoApi,',
        '}',
        '',
        'pub fn app_router() -> Router<RouteId> with {} {',
        '    Router::new<RouteId>()',
        '        .get(\'/\', RouteId::Home)',
        '        .post(\'/api/echo\', RouteId::EchoApi)',
        '}',
        '',
        'pub fn handle_app(req: Request) -> Response with {} {',
        '    app_router().dispatch(req, { route, r ->',
        '        match route {',
        '            RouteId::Home -> Response::document(',
        '                200,',
        '                DocumentMeta {',
        '                    lang: \'en\',',
        `                    title: '{app_name} · hanabi',`,
        '                    description: \'Zero-dependency Hibana fullstack app\',',
        '                    head_extra: [],',
        '                    scripts: [\'/assets/client.mjs\'],',
        '                    inline_css: \'body{font-family:Georgia,serif;background:#f6f4ef;color:#151514;padding:3rem;}\',',
        '                },',
        '                <main>',
        '                    <h1>{txt(\'Welcome to ' + app_name + '\')}</h1>',
        '                    <div id=\'island-counter\'></div>',
        '                </main>,',
        '            ),',
        '            RouteId::EchoApi -> match validate_message(r.body) {',
        '                Err(err) -> Response::bad_request_validation(err),',
        '                Ok(msg) -> Response::json(200, json_obj([kv(\'ok\', json_bool(true)), kv(\'echo\', json_str(msg))])),',
        '            },',
        '        }',
        '    })',
        '}',
        '',
        'fn main() {',
        '    serve_pure(handle_app)',
        '}',
        '',
    ].join_str('\n')
    Fs::write_text(join(target_dir, 'src/server.hb'), server_hb)?

    let client_hb = [
        'use std -> *',
        'use hanabi::jsx -> *',
        'use hanabi::client -> *',
        '',
        'fn render_counter(n: int) -> VNode {',
        '    let view = <div class=\'counter\'>',
        '        <button onclick={on_click(\'inc\')}>{txt(\'Clicks: \' + n.to_string())}</button>',
        '    </div>',
        '    view',
        '}',
        '',
        'fn main() {',
        '    mount_island(\'#island-counter\', { ctx ->',
        '        let count = ctx.signal(\'count\', 0)',
        '        ctx.on(\'inc\', { _ -> count.update({ n -> n + 1 }) })',
        '        { -> render_counter(count.get()) }',
        '    })',
        '}',
        '',
    ].join_str('\n')
    Fs::write_text(join(target_dir, 'src/client.hb'), client_hb)?

    let test_hb = [
        'use std -> *',
        'use hanabi::http -> *',
        'use server -> { handle_app }',
        '',
        'test \'home SSR & refinement RPC\' {',
        '    let home = handle_app(Request::get(\'/\'))',
        '    assert_eq(home.status, 200)',
        '    let ok_res = handle_app(Request::post_json(\'/api/echo\', \'{"message":"hello"}\'))',
        '    assert_eq(ok_res.status, 200)',
        '    let bad_res = handle_app(Request::post_json(\'/api/echo\', \'{"message":""}\'))',
        '    assert_eq(bad_res.status, 400)',
        '}',
        '',
    ].join_str('\n')
    Fs::write_text(join(target_dir, 'src/app_test.hb'), test_hb)?

    println(`[hanabi new] created {app_name} at {target_dir}`)
    println(`  cd {raw_name} && hanabi test && hanabi dev`)
    Ok(0)
}

fn main() {
    let args = Env::args()
    if args.len() == 0 {
        print_usage()
        return
    }
    let sub = args[0]
    if sub == '-h' || sub == '--help' || sub == 'help' {
        print_usage()
    } else if sub == '-V' || sub == '--version' || sub == 'version' {
        println('hanabi 0.2.0')
    } else if sub == 'check' {
        let rc = cmd_check(args)
        if rc != 0 {
            Env::exit(rc)
        }
    } else if sub == 'test' {
        let rc = cmd_test(args)
        if rc != 0 {
            Env::exit(rc)
        }
    } else if sub == 'dev' {
        let rc = cmd_dev(args)
        if rc != 0 {
            Env::exit(rc)
        }
    } else if sub == 'build' {
        match cmd_build(args) {
            Ok(rc) -> if rc != 0 { Env::exit(rc) },
            Err(msg) -> {
                eprintln(`[hanabi build] error: {msg}`)
                Env::exit(1)
            },
        }
    } else if sub == 'new' {
        match cmd_new(args) {
            Ok(rc) -> if rc != 0 { Env::exit(rc) },
            Err(msg) -> {
                eprintln(`[hanabi new] error: {msg}`)
                Env::exit(1)
            },
        }
    } else {
        eprintln(`hanabi: unknown command '{sub}'`)
        print_usage()
        Env::exit(2)
    }
}
