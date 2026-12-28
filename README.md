# hanabi (`v0.2.1`)

[![CI](https://github.com/mikan-919/hanabi/actions/workflows/ci.yml/badge.svg)](https://github.com/mikan-919/hanabi/actions/workflows/ci.yml)
[![Deploy Official Site](https://github.com/mikan-919/hanabi/actions/workflows/deploy-site.yml/badge.svg)](https://github.com/mikan-919/hanabi/actions/workflows/deploy-site.yml)

**Zero-dependency fullstack web + Streamable HTTP MCP framework with hygienic JSX, refinement-proved RPC, unified Cloudflare D1 / `node:sqlite`, WebCrypto signed cookies, Agent Markdown negotiation, and full UI HMR (SSR shell/head/style morphing, live CSS swap, and stateful Island `Signal<T>` + focus preservation) — written 100% in [Hibana](https://github.com/mikan-919/hibana) (`v0.6.3`).**

火花（`hibana`）から打ち上がる外部 `node_modules` 完全ゼロの型安全フルスタック Web + MCP フレームワーク。仮想 DOM & 衛生 JSX マクロ、自動 XSS 防御 SSR、RFC 8259 JSON パーサ、`refine<T>` スキーマ境界、`StatusCode`（`100..=599`）証明付き HTTP ルータ、Cloudflare D1 / Node.js 24 `node:sqlite` 統一 SQL（`SqlDb`）、WebCrypto 署名トークン & RFC 6265 複数 `Set-Cookie`（`CryptoClock` / `cookie`）、OAuth2 外部 HTTP（`OutboundHttp`）、`Accept: text/markdown` ネゴシエーション、Streamable HTTP MCP（`2025-06-18`）、そして同梱の **公式サイト（`site/`）自体** まで 100% Hibana（`.hb`）で記述されています。

---

## Highlights

1. **100% Zero `node_modules` / Zero Bundlers**:
   - No Vite, Webpack, esbuild, React, Hono, `@modelcontextprotocol/sdk`, or SQLite npm drivers. Runs directly on Node.js 24 built-ins (`node:sqlite`, `node:async_hooks`, `node:http`), Cloudflare Workers Web Standard `fetch(request, env, ctx)` + D1 (`env.DB`), and standard browser DOM APIs.
2. **Unified Zero-Dependency SQL (`src/hanabi/db.hb`, `runtime/server_caps.mjs`)**:
   - Write parameterized `SqlDb::query`, `SqlDb::execute`, and atomic `SqlDb::batch` once.
   - Binds to Cloudflare D1 (`env.DB`) at the edge and Node.js 24 built-in `DatabaseSync` (`node:sqlite` in WAL mode at `.hanabi/local.sqlite`) locally — keeping the SQLite connection and state alive across `hanabi dev` server `.hb` HMR hot-swaps.
   - Concurrency-safe per-request `env` isolation via `AsyncLocalStorage` (with isolate fallback).
3. **WebCrypto Signed Sessions, Multi-`Set-Cookie` & OAuth2 (`src/hanabi/crypto.hb`, `src/hanabi/cookie.hb`, `src/hanabi/fetch_out.hb`, `src/hanabi/env.hb`)**:
   - `CryptoClock` wraps `crypto.getRandomValues` and `crypto.subtle` (`SHA-256`, `HMAC-SHA256`) alongside pure-Hibana constant-time UTF-8 byte XOR `timing_safe_eq` and `sign_token` / `verify_token`.
   - `Response::append_header` and `hanabi::cookie` preserve multiple `Set-Cookie` headers in a single response (e.g. clearing `oauth_state` while setting `hb_session`) without header clobbering on Workers or Node.
   - `OutboundHttp` (`AbortSignal.timeout(100..=60000)`) provides `outbound_post_form`, `outbound_get_json`, and `outbound_post_json` ready for GitHub OAuth flows.
4. **First-Class Agent Surfaces: Markdown Negotiation & Streamable HTTP MCP (`src/hanabi/http.hb`, `src/hanabi/mcp.hb`)**:
   - `Request::wants_markdown` + `Response::markdown` emit clean UTF-8 Markdown with `vary: Accept`, deterministic `x-markdown-tokens`, and `content-signal`.
   - `handle_mcp_http` exposes stateless Streamable HTTP MCP (`2025-06-18` / JSON-RPC 2.0) tools on `POST /mcp` (`initialize`, `notifications/initialized` `202`, `ping`, `tools/list`, `tools/call`) with zero external SDKs.
5. **Hygienic JSX, Refinement-Proved RPC & Compile-Time Capability Firewall**:
   - `StatusCode = int[c -> 100 <= c && c <= 599]` rejects invalid status codes at compile time; mismatched JSX tags fail macro expansion.
   - `mount_island` only supplies `Fetch` and `Async` — calling `SqlDb`, `CryptoClock`, `OutboundHttp`, or `WorkerEnv` inside client Island code fails static typechecking, while `serve_fullstack` keeps server handlers 0ms-mockable inside `hibana test`.

6. **Full UI HMR (`runtime/dev_server.mjs`, `runtime/browser_dom.mjs`)**:
   - Recursive `src/**/*.{hb,sql}` (plus optional `db/`, `migrations/`, `sql/`) and `public/` watching with `<50ms` incremental compilation.
   - Live `server-update` SSR HTML, `<head>` (`<title>`, `<meta>`, inline `<style>`) DOM morphing that preserves mounted Client Island subtrees, `Signal<T>` state, and `<input>` focus/caret range without full-page reloads.
   - Live `css-update` zero-flash `<link rel="stylesheet">` hot-swap on `public/**/*.css` edits and composable `createHanabiHmrController` middleware for custom Node HTTP hosts.

---

## Quickstart

```sh
# 1. Install Hibana v0.6.3 compiler
curl -fsSL https://raw.githubusercontent.com/mikan-919/hibana/main/install.sh | sh

# 2. Build & install the hanabi v0.2.1 CLI
git clone https://github.com/mikan-919/hanabi.git
cd hanabi
hibana build.hb
cp dist/hanabi ~/.local/bin/hanabi
hanabi --version   # -> hanabi 0.2.1

# 3. Scaffold, test in 0ms, and run stateful HMR!
hanabi new my-app
cd my-app
hanabi check
hanabi test
hanabi dev --port 3000
```

---

## 100% Hibana Fullstack + SQL + Markdown + MCP Example

```hb
use std -> *
use hanabi::jsx -> *
use hanabi::json -> *
use hanabi::http -> *
use hanabi::router -> *
use hanabi::db -> *
use hanabi::crypto -> *
use hanabi::cookie -> *
use hanabi::env -> *
use hanabi::fetch_out -> *
use hanabi::mcp -> *
use hanabi::fullstack -> { serve_fullstack }

pub enum AppRoute { Home, Mcp }

pub fn handle_app(req: Request) -> Response
    with SqlDb, OutboundHttp, CryptoClock, WorkerEnv, Async
{
    let router = Router::new<AppRoute>()
        .get('/', AppRoute::Home)
        .post('/mcp', AppRoute::Mcp)

    router.dispatch(req, { route, r ->
        match route {
            AppRoute::Home -> {
                if r.wants_markdown() {
                    return Response::markdown(200, '# My App\n\nAgent-ready Markdown surface.\n')
                }
                let rows = SqlDb::query('SELECT slug FROM posts ORDER BY id DESC LIMIT 10', []).unwrap_or([])
                Response::render(
                    200, // Compile-time proved: 100 <= 200 <= 599
                    <main class='sheet'>
                        <h1>{txt('hanabi v0.2.1 Fullstack')}</h1>
                        <ul>{rows.map({ row -> <li>{txt(row.get_str('slug').unwrap_or(''))}</li> }).frag()}</ul>
                    </main>,
                )
            },
            AppRoute::Mcp -> handle_mcp_http(
                r,
                McpServerInfo { name: 'my-app-mcp', version: '0.2.1', instructions: None },
                [],
                { _name, _args, _req -> Ok(McpToolResult::ok('ok')) },
            ),
        }
    })
}

fn main() {
    serve_fullstack(handle_app)
}
```

---

## CLI Commands

| Command | Description |
|---|---|
| `hanabi check [dir]` | Static type, hygienic JSX tag, capability firewall, and LIA refinement proof check |
| `hanabi test [dir]` | Run 0ms zero-port in-memory fullstack & unit tests (`*_test.hb`, `tests/*.hb`) |
| `hanabi dev [dir] [--port 3000]` | Launch stateful fullstack HMR dev server (persisting `Signal<T>` & `node:sqlite`) |
| `hanabi build [dir] --target node` | Emit standalone zero-dependency Node.js 24 bundle (`dist/server.mjs` + `dist/public/`) |
| `hanabi build [dir] --target cloudflare` | Emit Cloudflare Module Worker (`dist/worker.mjs` + `dist/public/` + `wrangler.toml`) |
| `hanabi new <app-name>` | Scaffold a new fullstack project ready for Node.js 24 & Cloudflare Workers |

---

## Official Specification Site, Markdown & Live MCP Server (`site/`)

`site/` is built 100% with `hanabi v0.2.1` in a warm editorial paper & sumi-ink specification aesthetic (`#f6f4ef` / `#151514` / `#c43c29`):
- `/` & `/index.md` — System specification sheet, architectural ledger, and content-negotiated Markdown index (`Accept: text/markdown`)
- `/docs/:slug` & `/docs/:slug.md` — 8-chapter bilingual specification manual (`getting-started`, `jsx-and-signals`, `refinement-rpc`, `sql-database`, `auth-crypto-cookies`, `markdown-and-mcp`, `capabilities-and-testing`, `cloudflare-deploy`) returning `x-markdown-tokens` for AI agents
- `POST /mcp` — Live Streamable HTTP MCP (`2025-06-18`) server exposing `list_hanabi_docs` and `search_hanabi_docs`
- `/playground` — Interactive `refine<T>` RPC validator (`200` / `400`) & `Signal<T>` VNode reconciler lab
- `/api/health`, `POST /api/validate-task`, & `/api/d1-notes` — Live JSON, refinement, and D1/`node:sqlite` endpoints

---

## Repository Layout

```text
src/hanabi/
  jsx.hb          # Atom hygienic JSX & <>...</> fragment macros + recursive VNode ADT
  ssr.hb          # Auto-escaped XSS-proof HTML5 SSR & void-element renderer
  json.hb         # 100% Hibana RFC 8259 JSON parser (UTF-16 surrogates, line/col errors) & serializer
  schema.hb       # refine<T>-connected JSON decoder & structured 400 Bad Request generator
  http.hb         # StatusCode = int[100..=599], multi-header append, Agent Markdown negotiation
  cookie.hb       # RFC 6265 Cookie parser, injection-proof Set-Cookie & multi-cookie helpers
  env.hb          # WorkerEnv capability (Cloudflare Worker env[key] -> Node process.env[key])
  crypto.hb       # CryptoClock (WebCrypto SHA-256 / HMAC / RNG), timing_safe_eq, sign/verify_token
  fetch_out.hb    # OutboundHttp capability (fetch + AbortSignal.timeout) & OAuth2 form/JSON helpers
  db.hb           # Unified SqlDb capability (Cloudflare D1 env.DB & Node 24 node:sqlite)
  mcp.hb          # Stateless Streamable HTTP MCP (2025-06-18 / JSON-RPC 2.0) server dispatcher
  fullstack.hb    # serve_fullstack wiring all 4 server capabilities for prod/dev while 0ms-mockable
  router.hb       # :param & *wildcard router with <R: Capability> dispatch, HEAD & 405 support
  vdom.hb         # Pure Hibana VNode diff & minimal DomPatch reconciler
  client.hb       # HMR-persistent Signal<T>, colorless async Fetch, and capability firewall
src/cli/main.hb   # 100% Hibana CLI v0.2.1 (check, test, dev, build --target node|cloudflare, new)
runtime/          # Zero-dependency server capability bridge (AsyncLocalStorage), Worker, Node & DOM adapters
site/             # Official hanabi v0.2.1 editorial docs, Markdown, MCP & Playground website (100% .hb)
examples/launchpad/ # Standalone fullstack example app with mockable TaskRepo capability
tests/            # Pure Hibana unit/integration suite, negative compile fixtures & real-process E2E runner
```

## License

MIT © [mikan-919](https://github.com/mikan-919)
