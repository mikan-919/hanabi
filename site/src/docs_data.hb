// Structured documentation chapters, Markdown exporters, and search index for `/docs/:slug` & `POST /mcp` — 100% Hibana.

use std -> *
use hanabi::http -> { ascii_lower }

pub struct DocSection {
    heading: String,
    prose: String,
    prose_ja: String,
    code: String,
}

pub struct DocChapter {
    slug: String,
    order: int,
    title: String,
    subtitle: String,
    subtitle_ja: String,
    sections: Vec<DocSection>,
}

pub fn all_doc_chapters() -> Vec<DocChapter> with {} {
    [
        DocChapter {
            slug: 'getting-started',
            order: 1,
            title: 'Getting Started',
            subtitle: 'Install Hibana v0.4.1 & hanabi v0.2.0, scaffold a zero-node_modules fullstack web + MCP project, and run stateful HMR in seconds.',
            subtitle_ja: 'Hibana v0.4.1 と hanabi v0.2.0 CLI を導入し、外部 npm 依存ゼロのフルスタック Web + MCP 開発と状態保持 HMR を即座に開始します。',
            sections: [
                DocSection {
                    heading: '1. Install Hibana v0.4.1 & hanabi v0.2.0 CLI',
                    prose: 'hanabi compiles 100% Hibana (.hb) sources directly into standalone Node.js 24 ESM or Cloudflare Module Workers without Vite, Webpack, esbuild, or npm packages.',
                    prose_ja: 'hanabi は 100% Hibana (.hb) で記述されており、バンドラや node_modules を一切介さずに Node.js 24 ESM や Cloudflare Workers バンドルを直接出力します。',
                    code: [
                        '# Install Hibana v0.4.1 compiler (zero-dependency pure Rust)',
                        'curl -fsSL https://raw.githubusercontent.com/mikan-919/hibana/main/install.sh | sh',
                        '',
                        '# Build & install hanabi v0.2.0 CLI to ~/.local/bin/hanabi',
                        'git clone https://github.com/mikan-919/hanabi.git',
                        'cd hanabi && hibana build.hb && cp dist/hanabi ~/.local/bin/hanabi',
                        'hanabi --version   # -> hanabi 0.2.0',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Fullstack Entrypoint (`serve_fullstack`)',
                    prose: 'Wire SqlDb (D1 / node:sqlite), OutboundHttp, CryptoClock (WebCrypto), and WorkerEnv automatically in production while keeping handle_app 0ms-testable in hibana test.',
                    prose_ja: 'serve_fullstack により本番/開発時は D1・node:sqlite・WebCrypto・OutboundHttp が自動結線され、テスト時は with ハンドラで 0ms インメモリ検証が可能です。',
                    code: [
                        'use hanabi::fullstack -> { serve_fullstack }',
                        '',
                        'pub fn handle_app(req: Request) -> Response',
                        '    with SqlDb, OutboundHttp, CryptoClock, WorkerEnv, Async',
                        '{',
                        '    // Same handler runs on Cloudflare Workers D1, Node 24 SQLite, and 0ms tests',
                        '    Response::text(200, \'hanabi v0.2.0 ready\')',
                        '}',
                        '',
                        'fn main() {',
                        '    serve_fullstack(handle_app)',
                        '}',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'jsx-and-signals',
            order: 2,
            title: 'Hygienic JSX, SSR & Signals',
            subtitle: 'Compile-time tag-checked JSX macros powered by Hibana v0.4.1 Atom rules, automatic XSS-escaped SSR, and pure-.hb VNode reconciliation.',
            subtitle_ja: 'Hibana v0.4.1 の Atom 構文カテゴリによる衛生 JSX マクロ、自動 XSS 防御 SSR、そして純 Hibana 仮想 DOM 差分パッチ。',
            sections: [
                DocSection {
                    heading: '1. Zero-Runtime Hygienic JSX & Fragments',
                    prose: 'JSX tags and <>...</> fragments are userland hygienic macros over recursive VNode enums. Mismatched closing tags fail immediately at macro expansion time.',
                    prose_ja: '閉じタグ不一致はマクロ展開時にコンパイルエラーになり、Text と属性値はすべて自動 HTML エスケープされます。',
                    code: [
                        'use hanabi::jsx -> *',
                        'use hanabi::ssr -> *',
                        '',
                        'pub fn SpecCard(tag: String, items: Vec<String>) -> VNode with {} {',
                        '    let view = <section class=\'card\' data_tag={tag}>',
                        '        <h2>{txt(\'XSS-Proof <script> Escaping\')}</h2>',
                        '        <>',
                        '            <ul>{items.map({ x -> <li>{txt(x)}</li> }).frag()}</ul>',
                        '            <input name=\'q\' placeholder=\'HTML5 void tag...\' />',
                        '        </>',
                        '    </section>',
                        '    view',
                        '}',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. HMR-Persistent Signal<T> & Pure Hibana VNode Diffing',
                    prose: 'Client Islands store Signal<T> state in window.__HANABI_HMR_STATE__ by key. Saving client.hb hot-imports the new module and reconciles DOM patches without losing input focus.',
                    prose_ja: 'use_signal はキー単位でブラウザ上の状態を保持し、HMR 再コンパイル時もフォーカスやキャレット位置を失わずに最小の DomPatch 列のみを適用します。',
                    code: [
                        'mount_island(\'#island-counter\', { ctx ->',
                        '    let count = ctx.signal(\'count\', 0)',
                        '    ctx.on(\'inc\', { _ -> count.update({ n -> n + 1 }) })',
                        '    { -> render_counter_view(count.get()) }',
                        '})',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'refinement-rpc',
            order: 3,
            title: 'Refinement-Proved RPC',
            subtitle: 'Eliminate invalid HTTP status codes at compile time and turn runtime JSON boundary violations into structured 400 Bad Request diagnostics.',
            subtitle_ja: '範囲外ステータスコードをコンパイル時に拒否し、外部 JSON ペイロードの細分化型違反を自動的に構造化 400 Bad Request へ変換します。',
            sections: [
                DocSection {
                    heading: '1. Compile-Time Proved HTTP StatusCode (100..=599)',
                    prose: 'Hibana proves linear integer arithmetic predicates statically with zero runtime overhead. Passing 999 to Response::json(999, ...) is rejected before your server ever boots.',
                    prose_ja: 'StatusCode は 100..=599 の細分化型として定義されており、Response::text(999, ...) はコンパイル時に純 Rust LIA ソルバが遮断します。',
                    code: [
                        'pub type StatusCode = int[c -> 100 <= c && c <= 599]',
                        '',
                        '// Compile-time error: cannot prove 100 <= 999 && 999 <= 599!',
                        '// let broken = Response::text(999, \'impossible\')',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Shared refine<T> Schema Across Browser & Edge',
                    prose: 'hanabi::json implements a full RFC 8259 parser (including UTF-16 surrogate pairs and exact line/col errors) wired directly to refine<T> and schema::check_refined.',
                    prose_ja: 'サーバーとブラウザ Island で同一の shared.hb を共有できるため、クライアント事前検証とエッジ 400 Bad Request 応答の仕様ズレが発生しません。',
                    code: [
                        'pub type TaskTitle = String[s -> s.len() >= 1 && s.len() <= 80]',
                        'pub type Priority = int[p -> 1 <= p && p <= 5]',
                        '',
                        'let title = check_refined<TaskTitle>(',
                        '    \'title\', refine<TaskTitle>(raw_title), \'1 <= len <= 80\'',
                        ')?',
                        'let prio = check_refined<Priority>(',
                        '    \'priority\', refine<Priority>(raw_prio), \'1 <= priority <= 5\'',
                        ')?',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'sql-database',
            order: 4,
            title: 'Unified SQL (D1 & node:sqlite)',
            subtitle: 'Zero-dependency SqlDb capability backed by Cloudflare D1 (`env.DB`) at the edge and Node.js 24 built-in `node:sqlite` (`DatabaseSync`) with WAL & HMR persistence.',
            subtitle_ja: '外部ドライバ依存ゼロの SqlDb ケイパビリティ。エッジでは Cloudflare D1、ローカルでは Node.js 24 標準 `node:sqlite`（WAL + HMR 状態保持）で統一動作します。',
            sections: [
                DocSection {
                    heading: '1. Parameterized Queries & Typed SqlRow Accessors',
                    prose: 'SqlDb::query and SqlDb::execute bind typed SqlValue parameters (`sql_int`, `sql_text`, `sql_opt_text`, `sql_null`) and decode columns via `get_str`, `get_int`, `get_float`, and `get_bool`.',
                    prose_ja: 'プレースホルダ `?` による安全なパラメータ束縛と、`SqlRow::get_str` / `get_int` / `get_bool` による型付きカラム取得を提供します。',
                    code: [
                        'use hanabi::db -> *',
                        '',
                        'let meta = SqlDb::execute(',
                        '    \'INSERT INTO records (slug, votes, published) VALUES (?, ?, ?)\',',
                        '    [sql_text(\'zero-deps\'), sql_int(1), sql_bool(true)],',
                        ')?',
                        'let row_opt = sql_query_one(',
                        '    \'SELECT id, slug, votes, published FROM records WHERE slug = ?\',',
                        '    [sql_text(\'zero-deps\')],',
                        ')?',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Atomic Batch Transactions & HMR Persistence',
                    prose: 'SqlDb::batch maps to atomic `env.DB.batch(...)` on Cloudflare D1 and an explicit `BEGIN IMMEDIATE` / `COMMIT` / `ROLLBACK` transaction on Node 24 `DatabaseSync` (`.hanabi/local.sqlite`).',
                    prose_ja: 'SqlDb::batch は D1 では `db.batch`、Node 24 では `BEGIN IMMEDIATE` トランザクションとして原子実行され、`hanabi dev` のサーバー HMR 再読込後も接続とデータを維持します。',
                    code: [
                        'let metas = SqlDb::batch([',
                        '    sql_stmt(\'UPDATE accounts SET karma = karma + 1 WHERE id = ?\', [sql_int(uid)]),',
                        '    sql_stmt(\'INSERT INTO audit_log (actor_id, action) VALUES (?, ?)\', [',
                        '        sql_int(uid), sql_text(\'upvote\'),',
                        '    ]),',
                        '])?',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'auth-crypto-cookies',
            order: 5,
            title: 'OAuth, WebCrypto & Signed Cookies',
            subtitle: 'RFC 6265 multi-cookie sessions, WebCrypto HMAC-SHA256 stateless tokens, constant-time byte XOR verification, WorkerEnv secrets, and GitHub OAuth OutboundHttp.',
            subtitle_ja: 'RFC 6265 複数 Set-Cookie 保持、WebCrypto HMAC-SHA256 署名トークン、定数時間比較、WorkerEnv シークレット、OAuth2 外部 HTTP 通信を標準提供します。',
            sections: [
                DocSection {
                    heading: '1. WebCrypto `CryptoClock` & Constant-Time Signed Tokens',
                    prose: 'hanabi::crypto wraps Web Standard `crypto.getRandomValues` and `crypto.subtle` (SHA-256 & HMAC-SHA256) with pure-Hibana `timing_safe_eq`, `sign_token`, and `verify_token`.',
                    prose_ja: '外部暗号ライブラリ無しで SHA-256・HMAC-SHA256・暗号論的乱数・UTF-8 バイト列の定数時間 XOR 比較・有効期限付き署名トークンを扱えます。',
                    code: [
                        'use hanabi::env -> { require_env }',
                        'use hanabi::crypto -> *',
                        '',
                        'let secret = require_env(\'SESSION_SECRET\')?',
                        'let csrf_nonce = CryptoClock::random_hex(16) // RandomByteLen = 1..=64',
                        'let exp = CryptoClock::now_unix_ms() + 86400000',
                        'let token = sign_token(secret, \'uid_919\', exp)',
                        'let verified = verify_token(secret, token) // -> Some(\'uid_919\')',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Multi-Header `Set-Cookie` & GitHub OAuth `OutboundHttp`',
                    prose: 'Response::set_cookie uses Response::append_header so setting a session cookie while expiring an OAuth state cookie in one 302 callback preserves every Set-Cookie header on Workers and Node.',
                    prose_ja: 'OAuth コールバック時の state Cookie 削除とセッション Cookie 発行を同一レスポンスで行っても、複数 Set-Cookie ヘッダが欠落せず送信されます。',
                    code: [
                        'use hanabi::cookie -> *',
                        'use hanabi::fetch_out -> *',
                        '',
                        'let tok = outbound_post_form(\'https://github.com/login/oauth/access_token\', [',
                        '    Pair { first: \'client_id\', second: cid },',
                        '    Pair { first: \'client_secret\', second: csec },',
                        '    Pair { first: \'code\', second: code },',
                        '], [])?',
                        'let res = Response::redirect(302, \'/dashboard\')',
                        '    .clear_cookie(\'oauth_state\')',
                        '    .set_cookie(\'hb_session\', session_tok, CookieOptions::lax_session())',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'markdown-and-mcp',
            order: 6,
            title: 'Agent Markdown & Streamable MCP',
            subtitle: 'First-class AI agent surfaces: content-negotiated Markdown (`Accept: text/markdown` + `x-markdown-tokens`) and stateless Streamable HTTP MCP (`2025-06-18`).',
            subtitle_ja: 'AI エージェント向け標準インターフェースとして `Accept: text/markdown` ネゴシエーションと Streamable HTTP MCP（`2025-06-18` / JSON-RPC 2.0）を内蔵しています。',
            sections: [
                DocSection {
                    heading: '1. Content Negotiation & Token Estimation (`Response::markdown`)',
                    prose: 'Request::wants_markdown checks Accept q-weights and `.md` suffixes. Response::markdown emits UTF-8 Markdown with `vary: Accept`, `x-markdown-tokens`, and `content-signal`.',
                    prose_ja: 'この公式サイト自身も `curl -H "Accept: text/markdown"` や `/docs/sql-database.md` で純粋な Markdown 仕様書と推定トークン数を返却します。',
                    code: [
                        'if req.wants_markdown() {',
                        '    return Response::markdown(200, \'# Specification\\n\\nZero node_modules.\')',
                        '    // Emits: content-type: text/markdown; charset=utf-8',
                        '    //        vary: Accept',
                        '    //        x-markdown-tokens: 10',
                        '    //        content-signal: ai-train=yes, search=yes, ai-input=yes',
                        '}',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Stateless Streamable HTTP MCP (`hanabi::mcp`)',
                    prose: 'Expose typed JSON-RPC 2.0 tools on POST /mcp supporting `initialize`, `notifications/initialized` (202 Accepted), `ping`, `tools/list`, and `tools/call` with zero external SDKs.',
                    prose_ja: 'MCP SDK を一切追加せず、`handle_mcp_http` だけで `POST /mcp` エンドポイントを公開できます。本サイトの `/mcp` でも実稼働中です。',
                    code: [
                        'use hanabi::mcp -> *',
                        '',
                        'handle_mcp_http(req, McpServerInfo {',
                        '    name: \'hanabi-docs-mcp\',',
                        '    version: \'0.2.0\',',
                        '    instructions: Some(\'Query hanabi v0.2.0 docs.\'),',
                        '}, tools, { name, args, _raw_req ->',
                        '    Ok(McpToolResult::ok(\'matched documentation...\'))',
                        '})',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'capabilities-and-testing',
            order: 7,
            title: 'Capability Firewall & 0ms Testing',
            subtitle: 'Algebraic effect handlers give you 0ms zero-port fullstack E2E tests and a compile-time firewall blocking SqlDb, CryptoClock, OutboundHttp, and WorkerEnv from client Islands.',
            subtitle_ja: '代数的効果 capability により TCP ポート起動ゼロのインメモリ E2E テストと、サーバー権限（SqlDb / CryptoClock 等）のクライアント漏洩防止を両立します。',
            sections: [
                DocSection {
                    heading: '1. Zero-Port Fullstack E2E Testing in `hibana test`',
                    prose: 'Mock SqlDb, OutboundHttp, CryptoClock, and WorkerEnv directly in memory with `with ... in` handlers to verify OAuth callbacks, signed cookies, SQL logic, and MCP tools in 0ms.',
                    prose_ja: 'ポートバインドや外部通信を一切行わず、`hibana test` 内で SQL・OAuth・署名トークン・MCP ツールまで一気通貫で検証できます。',
                    code: [
                        'with',
                        '    SqlDb { query(sql, _) -> Ok(mock_rows), execute(_, _) -> Ok(meta), batch(_) -> Ok([]) },',
                        '    CryptoClock { now_unix_ms() -> 1700000000000, random_hex(_) -> \'aa\', sha256_hex(_) -> \'bb\', hmac_sha256_hex(_, _) -> \'cc\' },',
                        '    OutboundHttp { send(_) -> Ok(mock_github_oauth) },',
                        '    WorkerEnv { get(k) -> mock_secrets.get(k) }',
                        'in {',
                        '    let res = handle_app(Request::get(\'/\'))',
                        '    assert_eq(res.status, 200)',
                        '}',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Compile-Time Client/Server Capability Firewall',
                    prose: 'mount_island only supplies Fetch and Async. Calling SqlDb::query, CryptoClock::hmac_sha256_hex, OutboundHttp::send, or WorkerEnv::get inside client.hb is a compile-time type error.',
                    prose_ja: 'mount_island は Fetch と Async のみを提供するため、クライアント Island から SqlDb や CryptoClock を呼ぶコードはコンパイル時に確実に拒否されます。',
                    code: [
                        'mount_island(\'#app\', { ctx ->',
                        '    ctx.on(\'save\', { _ ->',
                        '        let res = fetch_post_json(\'/api/validate-task\', payload)',
                        '        // SqlDb::query(\'SELECT * FROM users\', [])  <-- COMPILE ERROR!',
                        '        // CryptoClock::hmac_sha256_hex(k, m)       <-- COMPILE ERROR!',
                        '    })',
                        '    { -> render_view() }',
                        '})',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'cloudflare-deploy',
            order: 8,
            title: 'Cloudflare Workers + D1 Deploy',
            subtitle: 'Compile your Hibana fullstack app into a self-contained Cloudflare Module Worker with D1, Static Assets, concurrency-safe AsyncLocalStorage context, and Node 24 parity.',
            subtitle_ja: 'hanabi build --target cloudflare で D1・Static Assets・リクエスト分離コンテキストを備えた単一 Worker バンドルを出力します。',
            sections: [
                DocSection {
                    heading: '1. Concurrency-Safe Per-Request Bindings (`AsyncLocalStorage`)',
                    prose: 'runtime/server_caps.mjs isolates per-request Worker `env` (`env.DB`, secrets) inside AsyncLocalStorage (with isolate fallback) so concurrent awaited requests never clobber bindings.',
                    prose_ja: '並行リクエストの await 中も AsyncLocalStorage によってリクエスト単位の env.DB とシークレットが厳密に分離されます。',
                    code: [
                        '# Standalone Node.js 24 server (uses built-in node:sqlite at .hanabi/local.sqlite)',
                        'hanabi build . --target node',
                        'node dist/server.mjs',
                        '',
                        '# Cloudflare Module Worker + D1 + Static Assets -> dist/worker.mjs',
                        'hanabi build site --target cloudflare',
                        'npx wrangler deploy --config site/wrangler.toml',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Configuring D1 in `wrangler.toml`',
                    prose: 'Bind your Cloudflare D1 database as `binding = "DB"` (or set `HANABI_D1_BINDING`). Local development via `hanabi dev` automatically uses Node 24 `node:sqlite` with zero setup.',
                    prose_ja: 'wrangler.toml に `binding = "DB"` を追記するだけでエッジでは D1 に接続され、ローカルの `hanabi dev` では設定不要で `.hanabi/local.sqlite` が使われます。',
                    code: [
                        '[[d1_databases]]',
                        'binding = "DB"',
                        'database_name = "my-hanabi-db"',
                        'database_id = "00000000-0000-0000-0000-000000000000"',
                    ].join_str('\n'),
                },
            ],
        },
    ]
}

pub fn normalize_doc_slug(raw_slug: String) -> String with {} {
    let trimmed = raw_slug.trim()
    if ascii_lower(trimmed).ends_with('.md') {
        let clen = trimmed.chars().len()
        if clen > 3 {
            let end_idx: int[k -> k >= 0] = clen - 3
            if end_idx <= clen {
                return trimmed.slice(0, end_idx)
            }
        }
    }
    trimmed
}

pub fn find_doc_chapter(slug: String) -> Option<DocChapter> with {} {
    let clean = normalize_doc_slug(slug)
    all_doc_chapters().find({ ch -> ch.slug == clean })
}

pub fn render_chapter_markdown(ch: DocChapter) -> String with {} {
    let mut lines: Vec<String> = [
        `# {ch.title} (hanabi v0.2.0 — Chapter 0{ch.order})`,
        '',
        `> Slug: \`/docs/{ch.slug}\` | Markdown: \`/docs/{ch.slug}.md\` | MCP: \`POST /mcp\``,
        '',
        ch.subtitle,
        '',
        ch.subtitle_ja,
    ]
    for i in 0..ch.sections.len() {
        let sec = ch.sections[i]
        lines = lines.push('')
        lines = lines.push(`## {sec.heading}`)
        lines = lines.push('')
        lines = lines.push(sec.prose)
        lines = lines.push('')
        lines = lines.push(sec.prose_ja)
        lines = lines.push('')
        lines = lines.push('```hb')
        lines = lines.push(sec.code)
        lines = lines.push('```')
    }
    lines = lines.push('')
    lines.join_str('\n')
}

pub fn render_docs_overview_markdown() -> String with {} {
    let chapters = all_doc_chapters()
    let mut lines: Vec<String> = [
        '# hanabi v0.2.0 — Technical Specification & Documentation Index',
        '',
        'Zero-dependency fullstack web + MCP framework written 100% in Hibana v0.4.1 (0 `node_modules`).',
        'Runs on Cloudflare Workers (with D1 & WebCrypto) and Node.js 24 (`node:sqlite`).',
        '',
        '## Agent Surfaces',
        '- Content Negotiation: send `Accept: text/markdown` to `/` or `/docs/:slug`, or fetch `/docs/:slug.md`.',
        '- Streamable HTTP MCP (`2025-06-18`): `POST /mcp` with tools `list_hanabi_docs` and `search_hanabi_docs`.',
        '',
        '## Manual Chapters',
    ]
    for i in 0..chapters.len() {
        let ch = chapters[i]
        lines = lines.push(`- 0{ch.order}. [{ch.title}](/docs/{ch.slug}.md) — {ch.subtitle}`)
    }
    lines = lines.push('')
    lines.join_str('\n')
}

fn chapter_matches_query(ch: DocChapter, q_low: String) -> bool {
    if ascii_lower(ch.slug).contains(q_low) ||
        ascii_lower(ch.title).contains(q_low) ||
        ascii_lower(ch.subtitle).contains(q_low) ||
        ch.subtitle_ja.contains(q_low)
    {
        return true
    }
    for i in 0..ch.sections.len() {
        let s = ch.sections[i]
        if ascii_lower(s.heading).contains(q_low) ||
            ascii_lower(s.prose).contains(q_low) ||
            s.prose_ja.contains(q_low) ||
            ascii_lower(s.code).contains(q_low)
        {
            return true
        }
    }
    false
}

pub fn search_doc_chapters(query: String) -> Vec<DocChapter> with {} {
    let q_low = ascii_lower(query.trim())
    if q_low.len() == 0 {
        return all_doc_chapters()
    }
    all_doc_chapters().filter({ ch -> chapter_matches_query(ch, q_low) })
}
