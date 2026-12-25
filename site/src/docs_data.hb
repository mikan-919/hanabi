// Structured documentation chapters for `/docs/:slug` — 100% Hibana.

use std -> *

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
            subtitle: 'Install Hibana v0.4.1 & hanabi v0.1.0, scaffold a zero-node_modules fullstack project, and run stateful HMR in seconds.',
            subtitle_ja: 'Hibana v0.4.1 と hanabi CLI を導入し、外部 npm 依存ゼロのフルスタック開発と状態保持 HMR を数秒で開始します。',
            sections: [
                DocSection {
                    heading: '1. Install Hibana & hanabi CLI',
                    prose: 'hanabi compiles 100% Hibana (.hb) sources directly into standalone Node.js ESM or Cloudflare Module Workers without Vite, Webpack, esbuild, or npm packages.',
                    prose_ja: 'hanabi は 100% Hibana (.hb) で記述されており、バンドラや node_modules を一切介さずに Node.js ESM や Cloudflare Workers バンドルを直接出力します。',
                    code: [
                        '# Install Hibana v0.4.1 compiler (zero-dependency pure Rust)',
                        'curl -fsSL https://raw.githubusercontent.com/mikan-919/hibana/main/install.sh | sh',
                        '',
                        '# Build & install hanabi CLI to ~/.local/bin/hanabi',
                        'git clone https://github.com/mikan-919/hanabi.git',
                        'cd hanabi && hibana build.hb && cp dist/hanabi ~/.local/bin/hanabi',
                        'hanabi --version',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Scaffold & Run Fullstack HMR',
                    prose: 'Every hanabi project shares refinement-typed schemas across src/shared.hb, src/server.hb, src/client.hb, and zero-port E2E tests in src/app_test.hb.',
                    prose_ja: 'hanabi new で雛形を生成し、hanabi test でポート起動ゼロの高速テスト、hanabi dev で <50ms の状態保持 HMR サーバーを起動します。',
                    code: [
                        'hanabi new my-firework',
                        'cd my-firework',
                        'hanabi check                 # Static type + JSX + LIA refinement proof check',
                        'hanabi test                  # 0ms zero-port in-memory fullstack E2E test',
                        'hanabi dev --port 3000       # Stateful Signal<T> + Server hot-swap HMR',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'jsx-and-signals',
            order: 2,
            title: 'Hygienic JSX, SSR & Signals',
            subtitle: 'Compile-time tag-checked JSX macros powered by Hibana v0.4.1 Atom rules, automatic XSS-escaped SSR, and pure-.hb VNode reconciliation.',
            subtitle_ja: 'Hibana v0.4.1 の Atom 構文カテゴリによる本物の衛生 JSX マクロ、自動 XSS 防御 SSR、そして純 Hibana 仮想 DOM 差分パッチ。',
            sections: [
                DocSection {
                    heading: '1. Zero-Runtime Hygienic JSX & Fragments',
                    prose: 'JSX tags and <>...</> fragments are ordinary userland hygienic macros over recursive VNode enums. Mismatched closing tags fail immediately at macro expansion time.',
                    prose_ja: '閉じタグ不一致はマクロ展開時に error(...) でコンパイルエラーになり、Text と属性値はすべて自動 HTML エスケープされます。',
                    code: [
                        'use hanabi::jsx -> *',
                        'use hanabi::ssr -> *',
                        '',
                        'pub fn FeatureCard(theme: String, items: Vec<String>) -> VNode with {} {',
                        '    let view = <section class=\'card\' data_theme={theme}>',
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
                    prose: 'Client Islands store Signal<T> state in window.__HANABI_HMR_STATE__ by key. Saving client.hb hot-imports the new module and reconciles DOM patches without losing input focus or caret position.',
                    prose_ja: 'use_signal はキー単位でブラウザ上の状態を保持し、HMR 再コンパイル時もフォーカスや入力中の値を失わずに最小の DomPatch 列のみを適用します。',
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
            subtitle_ja: '範囲外ステータスコードをコンパイル時に拒否し、外部 JSON ペイロードの細分化型違反を自動的に構造化 400 Bad Request へ昇華します。',
            sections: [
                DocSection {
                    heading: '1. Compile-Time Proved HTTP StatusCode (100..=599)',
                    prose: 'Hibana proves linear integer arithmetic predicates statically with zero runtime overhead. Passing 999 to Response::json(999, ...) is rejected before your server ever boots.',
                    prose_ja: 'StatusCode は 100..=599 の細分化型として定義されており、Response::text(999, ...) のようなバグはコンパイル時に純 Rust LIA ソルバが遮断します。',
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
                    prose_ja: 'サーバーとブラウザ Island で同一の shared.hb を共有できるため、クライアント事前検証とエッジ 400 Bad Request 応答の仕様ズレが原理的に発生しません。',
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
            slug: 'capabilities-and-testing',
            order: 4,
            title: 'Capabilities & 0ms Testing',
            subtitle: 'Algebraic effect handlers give you 0ms zero-port fullstack E2E tests and a compile-time firewall against server secret leakage.',
            subtitle_ja: '代数的効果 capability により TCP ポート起動ゼロ・数ミリ秒のフルスタック E2E テストと、サーバー権限のクライアント漏洩防止を両立します。',
            sections: [
                DocSection {
                    heading: '1. Zero-Port Fullstack E2E Testing in hibana test',
                    prose: 'Because hanabi routes dispatch polymorphically over <R: Capability>, tests supply mock repositories with `with Repo { ... } in { ... }` and exercise full SSR + JSON RPC pipelines in memory.',
                    prose_ja: 'ルータが <R: Capability> で効果多相化されているため、DB や外部 API を with ハンドラで差し替えてメモリ上で即座に E2E 検証できます。',
                    code: [
                        'with TaskRepo {',
                        '    list_all() -> mock_store.get(),',
                        '    create(title, prio) -> save_mock(title, prio),',
                        '} in {',
                        '    let res = handle_app(Request::post_json(\'/api/tasks\', \'{"title":"","priority":99}\'))',
                        '    assert_eq(res.status, 400)',
                        '}',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Compile-Time Client/Server Capability Firewall',
                    prose: 'mount_island only handles colorless async Fetch and Async. Referencing any server-only capability (such as Fs, TaskRepo, or ServerVault) inside client UI code fails static typechecking.',
                    prose_ja: 'mount_island は Fetch と Async のみを提供するため、サーバー専用の Capability がクライアント側に混入するとコンパイルエラーで確実に遮断されます。',
                    code: [
                        'mount_island(\'#app\', { ctx ->',
                        '    ctx.on(\'save\', { _ ->',
                        '        // Colorless async RPC — no async/await keywords needed!',
                        '        let res = fetch_post_json(\'/api/validate-task\', payload)',
                        '        // ServerVault::secret() <-- COMPILE ERROR if called here!',
                        '    })',
                        '    { -> render_view() }',
                        '})',
                    ].join_str('\n'),
                },
            ],
        },
        DocChapter {
            slug: 'cloudflare-deploy',
            order: 5,
            title: 'Cloudflare Workers Deploy',
            subtitle: 'Compile your entire Hibana fullstack app into a self-contained Cloudflare Module Worker with Static Assets and GitHub Actions CD.',
            subtitle_ja: 'hanabi build --target cloudflare で Cloudflare Workers Static Assets 対応の単一エッジバンドルを生成し、GitHub Actions で自動デプロイします。',
            sections: [
                DocSection {
                    heading: '1. Dual Build Targets: Node.js & Cloudflare Edge',
                    prose: 'A single hanabi codebase builds cleanly for both standalone Node.js servers and Cloudflare Workers (with env.ASSETS binding + embedded inline fallback).',
                    prose_ja: '同一の server.hb / client.hb から、スタンドアロン Node サーバーと Cloudflare Workers Module Worker の両方をワンコマンドで出力できます。',
                    code: [
                        '# Standalone Node.js server -> dist/server.mjs + dist/public/',
                        'hanabi build . --target node',
                        'node dist/server.mjs',
                        '',
                        '# Cloudflare Workers + Static Assets -> dist/worker.mjs + dist/public/',
                        'hanabi build site --target cloudflare',
                        'npx wrangler deploy --config site/wrangler.toml',
                    ].join_str('\n'),
                },
                DocSection {
                    heading: '2. Zero-Config GitHub Actions CD Pipeline',
                    prose: 'The bundled .github/workflows/deploy-site.yml compiles Hibana, runs all unit & Worker fetch() smoke tests in Node, and deploys automatically once CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID are set.',
                    prose_ja: 'シークレット登録前はエッジ Worker スモーク検証＋設定ガイド出力までをグリーンで完走し、シークレット登録後は main push ごとに Cloudflare エッジへ自動配備されます。',
                    code: [
                        '# Required GitHub Repository Secrets for live CD:',
                        '#   CLOUDFLARE_API_TOKEN   (Workers Scripts:Edit permission)',
                        '#   CLOUDFLARE_ACCOUNT_ID  (Your Cloudflare Account ID)',
                    ].join_str('\n'),
                },
            ],
        },
    ]
}

pub fn find_doc_chapter(slug: String) -> Option<DocChapter> with {} {
    all_doc_chapters().find({ ch -> ch.slug == slug })
}
