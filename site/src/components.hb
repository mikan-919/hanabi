// Reusable JSX SSR layout & page components for the official `hanabi` site (`site/`).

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
                <span class='brand-spark'>{txt('*')}</span>
                <span>{txt('hanabi')}</span>
                <span class='brand-ver'>{txt('v0.1.0')}</span>
            </a>
            <nav class='nav-links' aria_label='Primary'>
                <a href='/' class={cls_home}>{txt('Overview')}</a>
                <a href='/docs/getting-started' class={cls_docs}>{txt('Docs')}</a>
                <a href='/playground' class={cls_play}>{txt('Live Playground')}</a>
                <a href='/api/health' class='nav-link'>{txt('Edge JSON API')}</a>
                <a href='https://github.com/mikan-919/hanabi' class='nav-link'>{txt('GitHub')}</a>
            </nav>
        </div>
    </header>
    nav
}

pub fn render_footer(runtime_label: String) -> VNode with {} {
    let foot = <footer class='footer'>
        <div class='container'>
            <p>{txt(`hanabi v0.1.0 — Built 100% in Hibana v0.4.1 with 0 node_modules · Active runtime: {runtime_label}`)}</p>
        </div>
    </footer>
    foot
}

pub fn wrap_site_document(title: String, desc: String, active_nav: String, runtime_label: String, main_content: VNode) -> String with {} {
    let shell = <div>
        {render_navbar(active_nav)}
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

fn pillar_card(tag: String, title: String, desc: String, code: String) -> VNode {
    let c = <article class='card'>
        <span class='card-tag'>{txt(tag)}</span>
        <h3>{txt(title)}</h3>
        <p>{txt(desc)}</p>
        <pre class='code-block'><code>{txt(code)}</code></pre>
    </article>
    c
}

pub fn render_home_page() -> VNode with {} {
    let code_jsx = [
        'let card = <section class=\'card\' data_theme={theme}>',
        '    <h1>{txt(user_supplied_title)}</h1>',
        '    <>',
        '        <input name=\'task\' placeholder=\'Void tag safe\' />',
        '    </>',
        '</section>',
        '// </div > mismatch -> compile-time macro error!',
    ].join_str('\n')

    let code_rpc = [
        'pub type StatusCode = int[c -> 100 <= c && c <= 599]',
        'pub type Priority   = int[p -> 1 <= p && p <= 5]',
        '',
        '// Response::json(999, ...) -> compile-time LIA proof error!',
        '// priority: 99 at runtime  -> automatic 400 Bad Request JSON',
    ].join_str('\n')

    let code_cap = [
        'with TaskRepo { list_all() -> mock_tasks } in {',
        '    let res = handle_app(Request::get(\'/\'))',
        '    assert_eq(res.status, 200) // 0ms, zero TCP ports!',
        '}',
        '// Using TaskRepo inside client Island -> compile error!',
    ].join_str('\n')

    let code_hmr = [
        'mount_island(\'#counter\', { ctx ->',
        '    let n = ctx.signal(\'count\', 0) // persisted across HMR!',
        '    ctx.on(\'inc\', { _ -> n.update({ x -> x + 1 }) })',
        '    { -> render_badge(n.get()) }',
        '})',
    ].join_str('\n')

    let page = <main class='container'>
        <section class='hero'>
            <div class='eyebrow'>{txt('Hibana v0.4.1 · 100% .hb · 0 node_modules · Node.js & Cloudflare Workers')}</div>
            <h1>
                {txt('Fullstack Web Fireworks, ')}
                <span class='grad-text'>{txt('Proved at Compile Time.')}</span>
            </h1>
            <p class='hero-sub'>
                {txt('hanabi is a zero-dependency fullstack web framework written 100% in Hibana — uniting hygienic JSX, refinement-proved RPC (100..=599), algebraic capability isolation, colorless async, and <50ms stateful HMR.')}
            </p>
            <p class='hero-sub-ja'>
                {txt('火花（Hibana）から打ち上がる外部依存ゼロのフルスタック Web フレームワーク。フレームワーク本体もこの公式サイト自体も 100% Hibana（.hb）で構築されています。')}
            </p>
            <div class='cta-row'>
                <a href='/docs/getting-started' class='btn btn-primary'>{txt('Read the Docs')}</a>
                <a href='/playground' class='btn'>{txt('Open Edge RPC Playground')}</a>
                <a href='https://github.com/mikan-919/hanabi' class='btn'>{txt('View on GitHub')}</a>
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
        </section>

        <section class='metrics-grid' aria_label='Architecture highlights'>
            <div class='metric-card'>
                <div class='metric-val'>{txt('0')}</div>
                <div class='metric-label'>{txt('External npm Dependencies')}</div>
                <div class='metric-sub'>{txt('No Vite, React, Hono, or node_modules')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('100..=599')}</div>
                <div class='metric-label'>{txt('LIA Refinement-Proved HTTP')}</div>
                <div class='metric-sub'>{txt('Out-of-range status codes fail compile')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('0 ms')}</div>
                <div class='metric-label'>{txt('Zero-Port Capability E2E')}</div>
                <div class='metric-sub'>{txt('Mock DB/Effects in-memory via hibana test')}</div>
            </div>
            <div class='metric-card'>
                <div class='metric-val'>{txt('< 50 ms')}</div>
                <div class='metric-label'>{txt('Stateful VNode-Diff HMR')}</div>
                <div class='metric-sub'>{txt('Preserves Signal<T> & input focus')}</div>
            </div>
        </section>

        <div class='section-head'>
            <h2>{txt('Four Compile-Time Guarantees, One Cohesive Language')}</h2>
            <p>{txt('Every layer — from RFC 8259 JSON parsing to VNode diffing and edge routing — is authored in pure Hibana.')}</p>
        </div>

        <section class='pillars-grid'>
            {pillar_card('01 · HYGIENIC JSX & SSR', 'Zero-Runtime JSX & Auto-Escaped SSR', 'Powered by Hibana v0.4.1 Atom macros and recursive ADTs. Closing-tag mismatches fail compilation; all text & attributes escape XSS by default.', code_jsx)}
            {pillar_card('02 · REFINEMENT RPC', 'Refinement-Proved Status & Shared Schemas', 'HTTP StatusCode (100..=599) is proved statically, while refine<T> converts malformed JSON payloads into structured 400 Bad Request diagnostics.', code_rpc)}
            {pillar_card('03 · CAPABILITY FIREWALL', 'Algebraic Effects & 0ms Zero-Port Tests', 'Swap server capabilities with `with ... in` handlers for instant socket-free fullstack tests, while blocking server secrets from client Islands.', code_cap)}
            {pillar_card('04 · STATEFUL HMR', 'Colorless Async & Pure-.hb VNode Diffing', 'Call Fetch RPCs without async/await function coloring. Edit .hb files live while preserving Signal<T> state and active input caret position.', code_hmr)}
        </section>

        <section class='card'>
            <span class='card-tag'>{txt('LIVE ISLAND PREVIEW')}</span>
            <h3>{txt('Try Fine-Grained Signal<T> Hydration Right Here — or Test Edge RPCs in the Playground')}</h3>
            <p>{txt('This widget is compiled from site/src/client.hb to zero-dependency ESM and reconciled via src/hanabi/vdom.hb.')}</p>
            <div id='island-home-counter'>
                <div class='btn-group'>
                    <span class='status-pill pill-ok'>{txt('SSR Ready · Hydrating Signal<int>...')}</span>
                    <a href='/playground' class='btn btn-sm btn-primary'>{txt('Launch Full Edge RPC Playground ->')}</a>
                </div>
            </div>
        </section>
    </main>
    page
}

fn render_doc_section(sec: DocSection) -> VNode {
    let s = <section>
        <h2>{txt(sec.heading)}</h2>
        <p>{txt(sec.prose)}</p>
        <p>{txt(sec.prose_ja)}</p>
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
        None -> <a href='/playground' class='btn btn-sm btn-primary'>{txt('Interactive Playground ->')}</a>,
    }

    let layout = <main class='container docs-layout'>
        <aside class='docs-sidebar'>
            <div class='sidebar-title'>{txt('hanabi v0.1.0 Manual')}</div>
            {nav_items}
        </aside>
        <article class='docs-article'>
            <span class='card-tag'>{txt(`CHAPTER 0{chapter.order} · /docs/{chapter.slug}`)}</span>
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
            <span class='eyebrow'>{txt('100% Hibana Client Islands + Edge Worker JSON RPC')}</span>
            <h2>{txt('Interactive Refinement RPC & Signal<T> Playground')}</h2>
            <p>{txt('Test shared refine<T> validation in your browser AND against the live /api/validate-task endpoint — including intentional out-of-range payloads (priority: 99).')}</p>
        </div>

        <div class='lab-grid'>
            <section class='card'>
                <span class='card-tag'>{txt('ISLAND 01 · REFINEMENT-PROVED EDGE RPC')}</span>
                <h3>{txt('Live /api/validate-task Inspector (200 OK vs 400 Bad Request)')}</h3>
                <p>{txt('Title requires 1..=80 chars (TaskTitle) and Priority requires 1..=5 (Priority). Try clicking "Send Invalid Payload (priority: 99)" to see structured 400 diagnostics from Hibana.')}</p>
                <div id='island-rpc-lab'>
                    <p>{txt('Hydrating Refinement RPC Inspector Island...')}</p>
                </div>
            </section>

            <section class='card'>
                <span class='card-tag'>{txt('ISLAND 02 · SIGNAL<T> & VNODE RECONCILER')}</span>
                <h3>{txt('Stateful Signal Counter & Capability Matrix Filter')}</h3>
                <p>{txt('Powered by use_signal + pure-.hb diff_vnodes. During hanabi dev, state survives live .hb edits without reloading the page.')}</p>
                <div id='island-signal-lab'>
                    <p>{txt('Hydrating Signal<T> & VNode Reconciler Island...')}</p>
                </div>
            </section>
        </div>
    </main>
    page
}

pub fn render_not_found_page(missing_path: String) -> VNode with {} {
    let page = <main class='container hero'>
        <div class='eyebrow'>{txt('HTTP 404 · Route Not Matched')}</div>
        <h1>{txt('404 — Spark Not Found')}</h1>
        <p class='hero-sub'>{txt(`No route or documentation chapter matched '{missing_path}'.`)}</p>
        <div class='cta-row'>
            <a href='/' class='btn btn-primary'>{txt('Back to Overview')}</a>
            <a href='/docs/getting-started' class='btn'>{txt('Browse Documentation')}</a>
            <a href='/playground' class='btn'>{txt('Open Playground')}</a>
        </div>
    </main>
    page
}
