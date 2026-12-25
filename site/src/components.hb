// Reusable JSX SSR layout & editorial specification components for `site/` (hanabi v0.2.0).

use std -> *
use hanabi::jsx -> *
use hanabi::ssr -> *
use styles -> { site_css }
use docs_data -> { DocChapter, DocSection, all_doc_chapters }

pub fn render_navbar(active_nav: String) -> VNode with {} {
    let cls_home = if active_nav == 'home' { 'nav-link active' } else { 'nav-link' }
    let cls_docs = if active_nav == 'docs' { 'nav-link active' } else { 'nav-link' }
    let cls_play = if active_nav == 'playground' { 'nav-link active' } else { 'nav-link' }
    let nav = <header class='navbar'>
        <div class='container nav-inner'>
            <a href='/' class='brand'>
                <span class='brand-stamp'>{txt('花')}</span>
                <span>{txt('hanabi')}</span>
                <span class='brand-ver'>{txt('v0.2.0')}</span>
            </a>
            <nav class='nav-links' aria_label='Primary'>
                <a href='/' class={cls_home}>{txt('Specification')}</a>
                <a href='/docs/getting-started' class={cls_docs}>{txt('Manual (08)')}</a>
                <a href='/playground' class={cls_play}>{txt('RPC & Signal Lab')}</a>
                <a href='/docs/getting-started.md' class='nav-link'>{txt('.md Source')}</a>
                <a href='/api/health' class='nav-link'>{txt('/api/health')}</a>
                <a href='https://github.com/mikan-919/hanabi' class='nav-link'>{txt('GitHub')}</a>
            </nav>
        </div>
    </header>
    nav
}

pub fn render_meta_strip(runtime_label: String) -> VNode with {} {
    let strip = <div class='container'>
        <div class='meta-strip'>
            <span class='meta-item'><span class='meta-accent'>{txt('SPEC-HB-0.2.0')}</span></span>
            <span class='meta-item'><strong>{txt('COMPILER:')}</strong>{txt(' Hibana v0.4.1')}</span>
            <span class='meta-item'><strong>{txt('EXTERNAL DEPS:')}</strong>{txt(' 0 node_modules')}</span>
            <span class='meta-item'><strong>{txt('SQL:')}</strong>{txt(' Cloudflare D1 / node:sqlite')}</span>
            <span class='meta-item'><strong>{txt('AGENT:')}</strong>{txt(' Accept: text/markdown · POST /mcp')}</span>
            <span class='meta-item'><strong>{txt('RUNTIME:')}</strong>{txt(' ' + runtime_label)}</span>
        </div>
    </div>
    strip
}

pub fn render_footer(runtime_label: String) -> VNode with {} {
    let foot = <footer class='footer'>
        <div class='container footer-inner'>
            <span>{txt('hanabi v0.2.0 — 100% Hibana v0.4.1 · 0 external npm dependencies')}</span>
            <span>{txt(`Active runtime: {runtime_label} · Markdown & MCP 2025-06-18 enabled`)}</span>
        </div>
    </footer>
    foot
}

pub fn wrap_site_document(
    title: String,
    desc: String,
    active_nav: String,
    runtime_label: String,
    main_content: VNode,
) -> String with {} {
    let shell = <div>
        {render_navbar(active_nav)}
        {render_meta_strip(runtime_label)}
        {main_content}
        {render_footer(runtime_label)}
    </div>
    render_document(
        DocumentMeta {
            lang: 'en',
            title: title,
            description: desc,
            head_extra: [<link rel='icon' type='image/svg+xml' href='/favicon.svg' />],
            scripts: ['/assets/client.mjs'],
            inline_css: site_css(),
        },
        shell,
    )
}

fn spec_row(section_no: String, title: String, desc_en: String, desc_ja: String, code: String) -> VNode {
    let row = <article class='spec-row'>
        <div class='spec-prose'>
            <span class='card-tag'>{txt(section_no)}</span>
            <h3>{txt(title)}</h3>
            <p>{txt(desc_en)}</p>
            <p>{txt(desc_ja)}</p>
        </div>
        <pre class='code-block'><code>{txt(code)}</code></pre>
    </article>
    row
}

pub fn render_home_page() -> VNode with {} {
    let code_sql = [
        'use hanabi::db -> *',
        'use hanabi::fullstack -> { serve_fullstack }',
        '',
        'let _ = SqlDb::batch([',
        '    sql_stmt(\'INSERT INTO notes (slug, body) VALUES (?, ?)\', [',
        '        sql_text(\'d1-parity\'), sql_text(\'0 npm drivers\'),',
        '    ]),',
        '])?',
        'let row = sql_query_one(\'SELECT id, slug FROM notes WHERE slug = ?\', [sql_text(\'d1-parity\')])?',
    ].join_str('\n')

    let code_auth = [
        'use hanabi::crypto -> *',
        'use hanabi::cookie -> *',
        '',
        'let sig_tok = sign_token(secret, \'uid_919\', CryptoClock::now_unix_ms() + 86400000)',
        'let res = Response::redirect(302, \'/app\')',
        '    .clear_cookie(\'oauth_state\')',
        '    .set_cookie(\'hb_sid\', sig_tok, CookieOptions::lax_session())',
    ].join_str('\n')

    let code_agent = [
        'use hanabi::mcp -> *',
        '',
        'if req.wants_markdown() {',
        '    return Response::markdown(200, render_chapter_markdown(ch))',
        '}',
        '// POST /mcp -> Streamable HTTP MCP (2025-06-18 / JSON-RPC 2.0)',
        'handle_mcp_http(req, info, tools, dispatch_doc_tool)',
    ].join_str('\n')

    let code_compile = [
        'pub type StatusCode = int[c -> 100 <= c && c <= 599]',
        '// Response::json(999, ...) -> compile-time LIA proof error!',
        '// <div><span></div>        -> compile-time JSX macro error!',
        '// SqlDb::query in Island   -> compile-time capability firewall error!',
    ].join_str('\n')

    let page = <main class='container'>
        <section class='hero-sheet'>
            <div>
                <div class='spec-kicker'>{txt('TECHNICAL SPECIFICATION · HANABI v0.2.0')}</div>
                <h1 class='hero-title'>
                    {txt('Fullstack Web & MCP Systems, ')}
                    <span class='hero-accent'>{txt('Proved at Compile Time.')}</span>
                </h1>
                <p class='hero-sub'>
                    {txt('hanabi v0.2.0 is a zero-dependency fullstack web and Streamable HTTP MCP framework written 100% in Hibana — uniting hygienic JSX, LIA refinement-proved HTTP (100..=599), unified Cloudflare D1 / node:sqlite persistence, WebCrypto signed cookies, and content-negotiated Agent Markdown.')}
                </p>
                <p class='hero-sub-ja'>
                    {txt('火花（Hibana v0.4.1）で記述された外部 node_modules 完全ゼロのフルスタック Web + MCP フレームワーク。Cloudflare Workers (D1) と Node.js 24 (node:sqlite) の双方で単一コードベースのまま稼働します。')}
                </p>
                <div class='cta-row'>
                    <a href='/docs/getting-started' class='btn btn-primary'>{txt('Read v0.2.0 Manual')}</a>
                    <a href='/playground' class='btn'>{txt('Open RPC & Signal Lab')}</a>
                    <a href='/docs/markdown-and-mcp.md' class='btn'>{txt('Inspect Raw .md')}</a>
                </div>
                <div id='island-copy-cmd'>
                    <div class='cmd-shell'>
                        <div class='cmd-text'>
                            <span class='cmd-prompt'>{txt('$')}</span>
                            <span>{txt('hanabi new my-app && hanabi dev my-app')}</span>
                        </div>
                        <button type='button' class='btn btn-sm' data_hb_on_click='copy_install'>{txt('Copy')}</button>
                    </div>
                </div>
            </div>

            <aside class='ledger-box' aria_label='hanabi v0.2.0 System Specification Sheet'>
                <div class='ledger-head'>
                    <span>{txt('ARCHITECTURAL LEDGER')}</span>
                    <span>{txt('REV 0.2.0')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('Dependencies')}</span>
                    <span class='ledger-val'>{txt('0 npm / 0 node_modules')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('HTTP & Schema')}</span>
                    <span class='ledger-val'>{txt('StatusCode 100..=599 + refine<T>')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('SQL Persistence')}</span>
                    <span class='ledger-val'>{txt('Cloudflare D1 & node:sqlite WAL')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('Auth & Crypto')}</span>
                    <span class='ledger-val'>{txt('WebCrypto HMAC + Multi-Set-Cookie')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('Outbound HTTP')}</span>
                    <span class='ledger-val'>{txt('fetch + AbortSignal.timeout OAuth2')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('Agent Protocol')}</span>
                    <span class='ledger-val'>{txt('Accept: text/markdown + POST /mcp')}</span>
                </div>
                <div class='ledger-row'>
                    <span class='ledger-key'>{txt('Isolation')}</span>
                    <span class='ledger-val'>{txt('AsyncLocalStorage + Effect Firewall')}</span>
                </div>
            </aside>
        </section>

        <section class='metrics-grid' aria_label='Key architectural figures'>
            <div class='metric-card'>
                <div class='metric-val'>{txt('0')}</div>
                <div class='metric-label'>{txt('External npm Packages')}</div>
                <div class='metric-sub'>{txt('Pure Hibana + Web/Node 24 standards')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('100..=599')}</div>
                <div class='metric-label'>{txt('LIA-Proved HTTP Status')}</div>
                <div class='metric-sub'>{txt('Invalid status codes fail compile')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('D1 / SQLite')}</div>
                <div class='metric-label'>{txt('Unified SqlDb Capability')}</div>
                <div class='metric-sub'>{txt('Survives live server .hb HMR swaps')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('0 ms')}</div>
                <div class='metric-label'>{txt('Zero-Port Fullstack Tests')}</div>
                <div class='metric-sub'>{txt('Mock SQL, OAuth, Crypto & MCP in RAM')}</div>
            </div>
        </section>

        <div class='section-head'>
            <div>
                <h2>{txt('v0.2.0 Specification & Capability Architecture')}</h2>
                <p>{txt('Two-column architectural digest — every module below is live on this server and testable in 0ms.')}</p>
            </div>
            <span class='card-tag'>{txt('15 PURE .HB MODULES')}</span>
        </div>

        <section class='spec-list'>
            {spec_row(
                '§ 01 · UNIFIED SQL (hanabi::db)',
                'Cloudflare D1 at the Edge, Built-In node:sqlite Locally',
                'Write parameterized SQL and atomic batches once against SqlDb. Production Workers bind to env.DB; local hanabi dev persists WAL state in .hanabi/local.sqlite across live server hot-swaps.',
                '単一の SqlDb インターフェースで Cloudflare D1 と Node.js 24 標準 node:sqlite を透過切り替え。HMR 再読込時もローカル DB 状態はそのまま維持されます。',
                code_sql,
            )}
            {spec_row(
                '§ 02 · AUTH & SESSIONS (hanabi::crypto · hanabi::cookie)',
                'WebCrypto HMAC-SHA256, Constant-Time XOR & Multi-Set-Cookie',
                'Sign stateless expiring tokens via crypto.subtle, compare digests with branchless UTF-8 byte XOR, and emit multiple Set-Cookie headers in a single OAuth redirect without header clobbering.',
                'WebCrypto による HMAC-SHA256 署名と定数時間バイト比較、そして複数 Set-Cookie を上書きせず完全保持する RFC 6265 Cookie モジュールを備えています。',
                code_auth,
            )}
            {spec_row(
                '§ 03 · AGENT SURFACES (hanabi::http · hanabi::mcp)',
                'Content-Negotiated Markdown & Streamable HTTP MCP (2025-06-18)',
                'Serve clean Markdown with x-markdown-tokens whenever an agent sends Accept: text/markdown, and expose structured JSON-RPC 2.0 tools on POST /mcp with zero external MCP SDKs.',
                'Accept: text/markdown による自動 Markdown 応答（x-markdown-tokens ヘッダ付き）と、POST /mcp の Streamable HTTP MCP サーバーをこのサイト自体で稼働させています。',
                code_agent,
            )}
            {spec_row(
                '§ 04 · COMPILE-TIME FIREWALL (hanabi::jsx · hanabi::client)',
                'Hygienic JSX, LIA Refinement Proofs & Client Capability Isolation',
                'Mismatched JSX tags, out-of-range HTTP status codes, and accidental SqlDb or CryptoClock calls inside browser Islands are all rejected statically before codegen.',
                'JSX タグ不一致・範囲外 HTTP ステータス・クライアント Island へのサーバー権限（SqlDb / CryptoClock 等）混入はすべてコンパイル時に遮断されます。',
                code_compile,
            )}
        </section>

        <section class='card'>
            <span class='card-tag'>{txt('LIVE ISLAND HYDRATION · SIGNAL<INT>')}</span>
            <h3>{txt('Client Island Reconciler & Live Agent Endpoints on This Host')}</h3>
            <p>{txt('Hydrated from site/src/client.hb via pure-.hb VNode diffing. Query this live deployment with Accept: text/markdown or POST /mcp.')}</p>
            <div id='island-home-counter'>
                <div class='btn-group'>
                    <span class='status-tag tag-ok'>{txt('SSR Ready · Hydrating Signal<int>...')}</span>
                    <a href='/playground' class='btn btn-sm btn-primary'>{txt('Open Full RPC Lab ->')}</a>
                </div>
            </div>
        </section>
    </main>
    page
}

fn render_doc_section(sec: DocSection) -> VNode {
    let s = <section class='doc-sec-grid'>
        <div>
            <h2>{txt(sec.heading)}</h2>
            <p>{txt(sec.prose)}</p>
            <p>{txt(sec.prose_ja)}</p>
        </div>
        <pre class='code-block'><code>{txt(sec.code)}</code></pre>
    </section>
    s
}

pub fn render_doc_page(chapter: DocChapter) -> VNode with {} {
    let chapters = all_doc_chapters()
    let nav_items = chapters.map({ ch ->
            let cls = if ch.slug == chapter.slug { 'sidebar-link active' } else { 'sidebar-link' }
        let link = <a href={'/docs/' + ch.slug} class={cls}>
            {txt(`0{ch.order}. {ch.title}`)}
        </a>
        link
    }).frag()

    let prev_node = match chapters.find({ c -> c.order == chapter.order - 1 }) {
        Some(prev) -> <a href={'/docs/' + prev.slug} class='btn btn-sm'>{txt('<- ' + prev.title)}</a>,
        None -> <span />,
    }
    let next_node = match chapters.find({ c -> c.order == chapter.order + 1 }) {
        Some(nxt) -> <a href={'/docs/' + nxt.slug} class='btn btn-sm btn-primary'>{txt(nxt.title + ' ->')}</a>,
        None -> <a href='/playground' class='btn btn-sm btn-primary'>{txt('RPC & Signal Lab ->')}</a>,
    }

    let layout = <main class='container docs-layout'>
        <aside class='docs-sidebar'>
            <div class='sidebar-title'>{txt('hanabi v0.2.0 Manual')}</div>
            {nav_items}
        </aside>
        <article class='docs-article'>
            <div class='docs-article-head'>
                <span class='card-tag'>{txt(`CHAPTER 0{chapter.order} · /docs/{chapter.slug}`)}</span>
                <a href={`/docs/{chapter.slug}.md`} class='btn btn-sm'>{txt(`Raw Markdown (/docs/{chapter.slug}.md)`)}</a>
            </div>
            <h1>{txt(chapter.title)}</h1>
            <p>{txt(chapter.subtitle)}</p>
            <p>{txt(chapter.subtitle_ja)}</p>
            {chapter.sections.map(render_doc_section).frag()}
            <div class='docs-pager'>
                {prev_node}
                {next_node}
            </div>
        </article>
    </main>
    layout
}

pub fn render_playground_page() -> VNode with {} {
    let page = <main class='container'>
        <div class='section-head'>
            <div>
                <div class='spec-kicker'>{txt('INTERACTIVE VERIFICATION LAB · 100% HIBANA ISLANDS')}</div>
                <h2>{txt('Refinement RPC Inspector & Signal<T> Capability Matrix')}</h2>
                <p>{txt('Exercise shared refine<T> validation in the browser and against POST /api/validate-task — including out-of-range payloads (priority: 99).')}</p>
            </div>
            <span class='card-tag'>{txt('ZERO EXTERNAL JS')}</span>
        </div>

        <div class='lab-grid'>
            <section class='card'>
                <span class='card-tag'>{txt('ISLAND 01 · REFINEMENT-PROVED EDGE RPC')}</span>
                <h3>{txt('Live /api/validate-task Inspector (200 OK vs 400 Bad Request)')}</h3>
                <p>{txt('TaskTitle requires 1..=80 chars and Priority requires 1..=5. Send an invalid payload (priority: 99) to inspect structured 400 field issues.')}</p>
                <div id='island-rpc-lab'>
                    <p>{txt('Hydrating Refinement RPC Inspector Island...')}</p>
                </div>
            </section>

            <section class='card'>
                <span class='card-tag'>{txt('ISLAND 02 · SIGNAL<T> & V0.2.0 CAPABILITY MATRIX')}</span>
                <h3>{txt('Stateful Signal Counter & Module Inventory Filter')}</h3>
                <p>{txt('Powered by use_signal + pure-.hb diff_vnodes. Filter across Compile-Time, Server-Cap, Agent, and Edge guarantees.')}</p>
                <div id='island-signal-lab'>
                    <p>{txt('Hydrating Signal<T> & VNode Reconciler Island...')}</p>
                </div>
            </section>
        </div>
    </main>
    page
}

pub fn render_not_found_page(missing_path: String) -> VNode with {} {
    let page = <main class='container'>
        <div class='section-head'>
            <div>
                <div class='spec-kicker'>{txt('HTTP 404 · ROUTE NOT MATCHED')}</div>
                <h2>{txt('404 — Specification Route Not Found')}</h2>
                <p>{txt(`No route or manual chapter matched '{missing_path}'.`)}</p>
            </div>
        </div>
        <div class='cta-row'>
            <a href='/' class='btn btn-primary'>{txt('Return to Specification')}</a>
            <a href='/docs/getting-started' class='btn'>{txt('Browse v0.2.0 Manual')}</a>
            <a href='/playground' class='btn'>{txt('Open RPC Lab')}</a>
        </div>
    </main>
    page
}
