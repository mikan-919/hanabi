# hanabi (`v0.1.0`)

[![CI](https://github.com/mikan-919/hanabi/actions/workflows/ci.yml/badge.svg)](https://github.com/mikan-919/hanabi/actions/workflows/ci.yml)
[![Deploy Official Site](https://github.com/mikan-919/hanabi/actions/workflows/deploy-site.yml/badge.svg)](https://github.com/mikan-919/hanabi/actions/workflows/deploy-site.yml)

**Zero-dependency fullstack web framework with hygienic JSX, refinement-proved RPC, colorless async, and stateful HMR — written 100% in [Hibana](https://github.com/mikan-919/hibana) (`v0.4.1`).**

火花（`hibana`）から打ち上がる外部 `node_modules` 完全ゼロの型安全フルスタック Web フレームワーク。仮想 DOM & 衛生 JSX マクロ、自動 XSS 防御 SSR、RFC 8259 JSON パーサ、`refine<T>` スキーマ境界、`StatusCode`（`100..=599`）証明付き HTTP ルータ、`Signal<T>` & VNode 差分パッチ、CLI、そして同梱の **公式サイト（`site/`）自体** まで 100% Hibana（`.hb`）で記述されています。

---

## Highlights

1. **Zero `node_modules` / Zero Bundlers**:
   - No Vite, Webpack, esbuild, React, or Hono. Runs directly on Node.js built-ins, Cloudflare Workers Web Standard `fetch(request, env, ctx)`, and standard browser DOM APIs.
2. **Hygienic `Atom` JSX & Auto-Escaped SSR (`src/hanabi/jsx.hb`, `src/hanabi/ssr.hb`)**:
   - Natural `<section class='card' data_theme={theme}><h1>{txt(title)}</h1><>...</><input name='q' /></section>` powered by Hibana `v0.4.1` `Atom` syntax macros and recursive ADTs.
   - Closing-tag mismatches fail at macro expansion time; all `Text` nodes and attributes automatically escape `&`, `<`, `>`, `"`, `'` and emit valid void HTML5 elements.
3. **Refinement-Proved HTTP & Shared RPC (`src/hanabi/json.hb`, `src/hanabi/schema.hb`, `src/hanabi/http.hb`)**:
   - `pub type StatusCode = int[c -> 100 <= c && c <= 599]` rejects out-of-range status codes (`Response::text(999, ...)`) at compile time via Hibana's pure-Rust LIA prover.
   - 100% Hibana RFC 8259 JSON engine (with UTF-16 surrogate pairs and exact `line`/`col` diagnostics) connects directly to `refine<T>(val)` to return structured `400 Bad Request` field diagnostics automatically.
4. **Algebraic Capability Firewall & 0ms Zero-Port E2E Testing (`src/hanabi/router.hb`, `src/hanabi/client.hb`)**:
   - Mock databases and clocks via `with Repo { ... } in { ... }` to run fullstack SSR + JSON API tests inside `hibana test` in milliseconds without opening TCP ports.
   - `mount_island` only provides colorless async `Fetch` and `Async` — referencing any server-only capability inside client UI code fails compilation.
5. **Stateful `< 50ms` Fullstack HMR & Multi-Target Edge Deploy (`hanabi dev`, `hanabi build --target node|cloudflare`)**:
   - Client edits hot-import updated ESM and reconcile pure-`.hb` `DomPatch` sequences while preserving `Signal<T>` values (`window.__HANABI_HMR_STATE__`) and `<input>` focus/caret selection.
   - Server edits hot-swap the request handler atomically without dropping the TCP listener, displaying a non-crashing browser diagnostic overlay on compile/refinement errors.
   - Compiles to standalone Node.js (`dist/server.mjs`) or Cloudflare Workers (`dist/worker.mjs` + `dist/public/` + `wrangler.toml` Workers Static Assets with inline fallback).

---

## Quickstart

```sh
# 1. Install Hibana v0.4.1 compiler
curl -fsSL https://raw.githubusercontent.com/mikan-919/hibana/main/install.sh | sh

# 2. Build & install the hanabi CLI
git clone https://github.com/mikan-919/hanabi.git
cd hanabi
hibana build.hb
cp dist/hanabi ~/.local/bin/hanabi

# 3. Scaffold, test, and run stateful HMR!
hanabi new my-app
cd my-app
hanabi check
hanabi test
hanabi dev --port 3000
```

---

## 100% Hibana Fullstack Example

```hb
use std -> *
use hanabi::jsx -> *
use hanabi::json -> *
use hanabi::schema -> *
use hanabi::http -> *
use hanabi::router -> *

pub type TaskTitle = String[s -> s.len() >= 1 && s.len() <= 80]
pub type Priority  = int[p -> 1 <= p && p <= 5]

pub capability TaskRepo {
    fn list_all() -> Vec<String> with {}
}

pub enum AppRoute { Home, Validate }

pub fn handle_app(req: Request) -> Response with TaskRepo {
    let router = Router::new<AppRoute>()
        .get('/', AppRoute::Home)
        .post('/api/validate', AppRoute::Validate)

    router.dispatch(req, { route, r ->
        match route {
            AppRoute::Home -> {
                let tasks = TaskRepo::list_all()
                Response::render(
                    200, // Compile-time proved: 100 <= 200 <= 599
                    <main class='card' data_count={tasks.len()}>
                        <h1>{txt('hanabi SSR')}</h1>
                        <>
                            <ul>{tasks.map({ t -> <li>{txt(t)}</li> }).frag()}</ul>
                            <input name='title' placeholder='New task...' />
                        </>
                    </main>,
                )
            },
            AppRoute::Validate -> {
                let res: Result<Priority, ValidationError> = {
                    let obj = decode_json_body(r.body)?
                    let raw_p = req_int(obj, 'priority')?
                    check_refined<Priority>('priority', refine<Priority>(raw_p), '1 <= p <= 5')
                }
                match res {
                    Err(err) -> Response::bad_request_validation(err), // 400 Bad Request JSON
                    Ok(p) -> Response::json(200, json_obj([kv('ok', json_bool(true)), kv('priority', json_int(p))])),
                }
            },
        }
    })
}
```

---

## CLI Commands

| Command | Description |
|---|---|
| `hanabi check [dir]` | Static type, hygienic JSX tag, capability firewall, and LIA refinement proof check |
| `hanabi test [dir]` | Run 0ms zero-port in-memory fullstack & unit tests (`*_test.hb`, `tests/*.hb`) |
| `hanabi dev [dir] [--port 3000]` | Launch stateful fullstack HMR dev server (`/__hanabi_hmr` SSE + error overlay) |
| `hanabi build [dir] --target node` | Emit standalone zero-dependency Node.js bundle (`dist/server.mjs` + `dist/public/`) |
| `hanabi build [dir] --target cloudflare` | Emit Cloudflare Module Worker (`dist/worker.mjs` + `dist/public/` + `wrangler.toml`) |
| `hanabi new <app-name>` | Scaffold a new fullstack project ready for Node.js & Cloudflare Workers |

---

## Official Website & Live Edge Playground (`site/`)

`site/` is built 100% with `hanabi` itself:
- `/` — Overview, one-liner copy Island, and 4 compile-time guarantee showcases
- `/docs/:slug` — Multi-chapter SSR documentation (`getting-started`, `jsx-and-signals`, `refinement-rpc`, `capabilities-and-testing`, `cloudflare-deploy`) + custom 404 SSR
- `/playground` — Interactive client-side `refine<T>` + Edge `/api/validate-task` (`200` / `400` with intentional `priority: 99` injection) & `Signal<T>` VNode reconciler lab
- `/api/health` & `POST /api/validate-task` — Live RFC 8259 JSON + refinement endpoints

```sh
# Run the official site locally with HMR
hanabi dev site --port 3000

# Build & deploy to Cloudflare Workers
hanabi build site --target cloudflare
npx wrangler deploy --config site/wrangler.toml
```

---

## Repository Layout

```text
src/hanabi/
  jsx.hb          # Atom hygienic JSX & <>...</> fragment macros + recursive VNode ADT
  ssr.hb          # Auto-escaped XSS-proof HTML5 SSR & void-element renderer
  json.hb         # 100% Hibana RFC 8259 JSON parser (UTF-16 surrogates, line/col errors) & serializer
  schema.hb       # refine<T>-connected JSON decoder & structured 400 Bad Request generator
  http.hb         # StatusCode = int[100..=599], Request/Response, %XX UTF-8 percent decoding
  router.hb       # :param & *wildcard router with <R: Capability> dispatch, HEAD & 405 support
  vdom.hb         # Pure Hibana VNode diff & minimal DomPatch reconciler
  client.hb       # HMR-persistent Signal<T>, colorless async Fetch, and capability firewall
src/cli/main.hb   # 100% Hibana CLI source (check, test, dev, build --target node|cloudflare, new)
runtime/          # Thin zero-dependency Web Standard / Node / Cloudflare Worker / DOM adapters
site/             # Official hanabi docs & live Playground website (100% .hb + site/wrangler.toml)
examples/launchpad/ # Standalone fullstack example app with mockable TaskRepo capability
tests/            # Pure Hibana unit/integration suite, negative compile fixtures & HMR E2E runner
```

## License

MIT © [mikan-919](https://github.com/mikan-919)
