// Comprehensive 100% Hibana unit + fullstack integration test suite for hanabi v0.1.0 core.

use std -> *
use hanabi::jsx -> *
use hanabi::ssr -> *
use hanabi::json -> *
use hanabi::schema -> *
use hanabi::http -> *
use hanabi::router -> *
use hanabi::vdom -> *
use hanabi::client -> *

pub type TaskTitle = String[s -> s.len() >= 1 && s.len() <= 80]
pub type Priority = int[p -> 1 <= p && p <= 5]

pub capability MockDb {
    fn list_items() -> Vec<String> with {}
    fn insert_item(title: TaskTitle, priority: Priority) -> int with {}
}

fn decode_task_input(body: String) -> Result<Pair<TaskTitle, Priority>, ValidationError> {
    let obj = decode_json_body(body)?
    let mut errs: Vec<ValidationError> = []
    let mut ok_title: Option<TaskTitle> = None
    let mut ok_prio: Option<Priority> = None

    match req_str(obj, 'title') {
        Err(e) -> {
            errs = errs.push(e)
        },
        Ok(raw_t) -> match check_refined<TaskTitle>('title', refine<TaskTitle>(raw_t), '1 <= title.len() <= 80') {
            Ok(t) -> {
                ok_title = Some(t)
            },
            Err(e) -> {
                errs = errs.push(e)
            },
        },
    }

    match req_int(obj, 'priority') {
        Err(e) -> {
            errs = errs.push(e)
        },
        Ok(raw_p) -> match check_refined<Priority>('priority', refine<Priority>(raw_p), '1 <= priority <= 5') {
            Ok(p) -> {
                ok_prio = Some(p)
            },
            Err(e) -> {
                errs = errs.push(e)
            },
        },
    }

    if errs.len() > 0 {
        return Err(merge_errors(errs))
    }

    Ok(Pair {
        first: ok_title.unwrap(),
        second: ok_prio.unwrap(),
    })
}

enum AppRoute {
    Home,
    DocPage,
    StaticAsset,
    CreateTask,
}

fn mock_routes() -> Router<AppRoute> {
    Router::new<AppRoute>()
        .get('/', AppRoute::Home)
        .get('/docs/:slug', AppRoute::DocPage)
        .get('/static/*rest', AppRoute::StaticAsset)
        .post('/api/tasks', AppRoute::CreateTask)
}

fn dispatch_mock_app(req: Request) -> Response with MockDb {
    mock_routes().dispatch_with(
        req,
        { route, r ->
                match route {
                    AppRoute::Home -> {
                        let items = MockDb::list_items()
                        Response::render(
                            200,
                            <section class_name='board' data_count={items.len()}>
                            <h1>{txt('Hanabi Tasks')}</h1>
                            <ul>{items.map({ x -> <li>{txt(x)}</li> }).frag()}</ul>
                        </section>,
                        )
                    },
                    AppRoute::DocPage -> {
                        let slug = r.param('slug').unwrap_or('index')
                        let lang = r.query_param('lang').unwrap_or('en')
                        Response::render(
                            200,
                            <article data_lang={lang}><h1>{txt(slug)}</h1></article>,
                        )
                    },
                    AppRoute::StaticAsset -> {
                        Response::text(200, 'asset:' + r.param('rest').unwrap_or(''))
                    },
                    AppRoute::CreateTask -> {
                        match decode_task_input(r.body) {
                            Err(verr) -> Response::bad_request_validation(verr),
                            Ok(pair) -> {
                                let id = MockDb::insert_item(pair.first, pair.second)
                                Response::json(
                                    201,
                                    json_obj([
                                        kv('ok', json_bool(true)),
                                        kv('id', json_int(id)),
                                        kv('title', json_str(pair.first)),
                                        kv('priority', json_int(pair.second)),
                                    ]),
                                )
                            },
                        }
                    },
            }
        },
        { r ->
                Response::render(
                    404,
                    <main class='nf'><h1>{txt('404 Not Found: ' + r.path)}</h1></main>,
            )
        },
    )
}

test 'JSX macros, fragments, attribute normalization, void tags, and XSS auto-escaping' {
    let evil = '<script>alert("xss" & \'boom\')</script>'
    let active = true
    let hidden = false
    let items = ['alpha', 'beta']

    let view = <section class_name='hero' data_theme='obsidian' aria_label={evil} disabled={hidden}>
        <h1>{txt(evil)}</h1>
        <>
            <p>{txt('Safe')}<span>{txt('Inline1')}</span><span>{txt('Inline2')}</span></p>
            <ul>{items.map({ item -> <li class='row'>{txt(item)}</li> }).frag()}</ul>
            <input name='q' value={evil} required={active} oninput={on_input('search_q')} />
            <br />
            <hr />
            <img src='/favicon.svg' alt='spark' />
        </>
    </section>

    let html = render_to_html(view)
    assert(html.contains('class="hero"'))
    assert(html.contains('data-theme="obsidian"'))
    assert(html.contains('aria-label="&lt;script&gt;alert(&quot;xss&quot; &amp; &#39;boom&#39;)&lt;/script&gt;"'))
    assert(!html.contains('disabled'))
    assert(html.contains('<h1>&lt;script&gt;alert(&quot;xss&quot; &amp; &#39;boom&#39;)&lt;/script&gt;</h1>'))
    assert(html.contains('<span>Inline1</span><span>Inline2</span>'))
    assert(html.contains(' required'))
    assert(html.contains('data-hb-on-input="search_q"'))
    assert(html.contains('<br><hr><img src="/favicon.svg" alt="spark">'))
    assert(!html.contains('</br>'))
    assert(!html.contains('</input>'))
    assert(!html.contains('<script>alert'))

    let doc_html = render_document(
        DocumentMeta {
            lang: 'ja',
            title: 'Hanabi <v0.1>',
            description: 'Zero "deps"',
            head_extra: [<link rel='icon' href='/favicon.svg' />],
            scripts: ['/assets/client.mjs'],
            inline_css: 'body { background: #07080d; }',
        },
        <div id='app'>{txt('Ready')}</div>,
    )
    assert(doc_html.starts_with('<!DOCTYPE html><html lang="ja">'))
    assert(doc_html.contains('<title>Hanabi &lt;v0.1&gt;</title>'))
    assert(doc_html.contains('<style>body { background: #07080d; }</style>'))
    assert(doc_html.contains('<script type="module" src="/assets/client.mjs"></script>'))
}

test 'RFC 8259 JSON parser & serializer: Unicode surrogate pairs, numbers, escapes, and line/col errors' {
    let raw = '{\n  "name": "花火\\n\\uD83D\\uDE80",\n  "count": 42,\n  "ratio": -3.25e2,\n  "flags": [true, false, null],\n  "nested": {"ok": true}\n}'
    let parsed = Json::parse(raw).unwrap()
    assert_eq(get_field(parsed, 'name').unwrap(), json_str('花火\n🚀'))
    assert_eq(get_field(parsed, 'count').unwrap(), json_int(42))
    assert_eq(get_field(parsed, 'ratio').unwrap(), json_float(-325.0))

    let reencoded = parsed.stringify()
    let reparsed = reencoded.parse_json().unwrap()
    assert_eq(parsed, reparsed)

    // Strict RFC 8259 rejections with exact line/col diagnostics
    let bad_leading_zero = Json::parse('{"n": 01}')
    assert(bad_leading_zero.is_err())

    let bad_trailing_comma = Json::parse('{\n  "a": 1,\n}')
    match bad_trailing_comma {
        Ok(_) -> panic('trailing comma should fail'),
        Err(msg) -> {
            assert(msg.contains('line 3'))
            assert(msg.contains('trailing comma'))
        },
    }

    let bad_lone_surrogate = Json::parse('"\\uD83D"')
    assert(bad_lone_surrogate.is_err())

    let bad_trailing_tokens = Json::parse('{"a":1} extra')
    assert(bad_trailing_tokens.is_err())
}

test 'Router path params, wildcard, UTF-8 percent-decoding, 404/405/HEAD, and 0ms zero-port Capability E2E' {
    let store: Ref<Vec<String>> = Ref::new(['Write JSX macro'])

    with MockDb {
        list_items() -> store.get(),
        insert_item(title, prio) -> {
            let next = store.get().push(`${title} [P{prio}]`)
            store.set(next)
            next.len()
        },
    } in {
        // 1. SSR GET /
        let r_home = dispatch_mock_app(Request::get('/'))
        assert_eq(r_home.status, 200)
        assert(r_home.body.contains('data-count="1"'))
        assert(r_home.body.contains('<li>Write JSX macro</li>'))

        // 2. Valid POST /api/tasks -> 201 Created
        let r_create = dispatch_mock_app(Request::post_json(
            '/api/tasks',
            '{"title":"Deploy Cloudflare Edge","priority":5}',
        ))
        assert_eq(r_create.status, 201)
        let created_json = Json::parse(r_create.body).unwrap()
        assert_eq(get_field(created_json, 'id').unwrap(), json_int(2))

        // 3. Invalid POST /api/tasks (empty title + priority 99) -> 400 Bad Request with both field issues
        let r_bad = dispatch_mock_app(Request::post_json(
            '/api/tasks',
            '{"title":"","priority":99}',
        ))
        assert_eq(r_bad.status, 400)
        let bad_json = Json::parse(r_bad.body).unwrap()
        assert_eq(get_field(bad_json, 'error').unwrap(), json_str('validation_failed'))
        let issues = as_arr(get_field(bad_json, 'issues').unwrap()).unwrap()
        assert_eq(issues.len(), 2)

        // 4. UTF-8 percent-decoded path parameter & query parameter (`/docs/%E8%8A%B1%E7%81%AB?lang=ja`)
        let r_doc = dispatch_mock_app(Request::get('https://hanabi.dev/docs/%E8%8A%B1%E7%81%AB?lang=ja'))
        assert_eq(r_doc.status, 200)
        assert(r_doc.body.contains('data-lang="ja"'))
        assert(r_doc.body.contains('<h1>花火</h1>'))

        // 5. Wildcard route
        let r_asset = dispatch_mock_app(Request::get('/static/js/chunks/app.mjs'))
        assert_eq(r_asset.status, 200)
        assert_eq(r_asset.body, 'asset:js/chunks/app.mjs')

        // 6. HEAD fallback & 405 Method Not Allowed
        let r_head = dispatch_mock_app(Request::with_method('HEAD', '/', ''))
        assert_eq(r_head.status, 200)
        assert_eq(r_head.body, '')

        let r_405 = dispatch_mock_app(Request::with_method('DELETE', '/api/tasks', ''))
        assert_eq(r_405.status, 405)
        assert_eq(r_405.header_value('allow').unwrap_or(''), 'POST')

        // 7. Custom 404
        let r_404 = dispatch_mock_app(Request::get('/missing-route'))
        assert_eq(r_404.status, 404)
        assert(r_404.body.contains('404 Not Found: /missing-route'))
    }
}

test 'Pure Hibana VNode Reconciler diff_vnodes & Headless Island HMR state preservation' {
    let v1 = <div class='box' data_old='1'>
        <h2>{txt('Count: 0')}</h2>
        <ul>
            <li>{txt('A')}</li>
            <li>{txt('B')}</li>
            <li>{txt('C')}</li>
        </ul>
    </div>
    let v2 = <div class='box active'>
        <h2>{txt('Count: 1')}</h2>
        <ul>
            <li>{txt('A')}</li>
        </ul>
    </div>
    let patches = diff_vnodes(v1, v2)
    assert(patches.contains(DomPatch::RemoveAttr([], 'data-old')))
    assert(patches.contains(DomPatch::SetAttr([], 'class', 'box active')))
    assert(patches.contains(DomPatch::SetText([0, 0], 'Count: 1')))
    // Descending removal order: index 2 removed before index 1!
    let rem_indices = patches
        .filter({ p ->
                match p {
                    DomPatch::RemoveChild(_, _) -> true,
                    _ -> false,
            }
    })
        .map({ p ->
                match p {
                    DomPatch::RemoveChild(_, idx) -> idx,
                    _ -> -1,
            }
    })
    assert_eq(rem_indices, [2, 1])

    // Headless Island lifecycle + HMR module hot-swap state retention + Colorless Async Fetch RPC
    let hmr_state = Ref::new(Map::empty<String, String>())
    let island_v1 = mount_headless_island('#counter', hmr_state, { ctx ->
            let count = ctx.signal('count', 10)
        let rpc_msg = ctx.signal('rpc', 'idle')
        ctx.on('inc', { _ -> count.update({ n -> n + 5 }) })
        ctx.on('sync', { _ ->
                match fetch_post_json('/api/ping', json_obj([kv('n', json_int(count.get()))])) {
                    Ok(res) -> rpc_msg.set(`{res.status}:{res.body}`),
                    Err(e) -> rpc_msg.set('err:' + e),
            }
        })
        { ->
                <div class='counter-v1'>
                <span>{txt(count.get().to_string())}</span>
                <em>{txt(rpc_msg.get())}</em>
                <button onclick={on_click('inc')}>{txt('+5')}</button>
            </div>
        }
    })

    assert(island_v1.html().contains('<span>10</span>'))

    with Fetch {
        request(_, url, _, body) -> Ok(FetchResponse {
            status: 200,
            ok: true,
            body: url + '=' + body,
        }),
        copy_clipboard(_) -> true,
    } in {
        island_v1.dispatch(DomEventPayload { handler_id: 'inc', value: '', checked: false, key: '' })
        island_v1.dispatch(DomEventPayload { handler_id: 'sync', value: '', checked: false, key: '' })
    }

    assert(island_v1.html().contains('<span>15</span>'))
    assert(island_v1.html().contains('/api/ping={&quot;n&quot;:15}'))
    assert(island_v1.patches().len() >= 2)

    // Simulate HMR hot-swap: mount updated UI template v2 against the SAME `hmr_state` store!
    let island_v2 = mount_headless_island('#counter', hmr_state, { ctx ->
            let count = ctx.signal('count', 0)
        let rpc_msg = ctx.signal('rpc', 'idle')
        { ->
                <section class='counter-v2-redesigned'>
                <strong>{txt('Preserved=' + count.get().to_string())}</strong>
                <small>{txt(rpc_msg.get())}</small>
            </section>
        }
    })

    assert(island_v2.html().contains('<strong>Preserved=15</strong>'))
    assert(island_v2.html().contains('/api/ping={&quot;n&quot;:15}'))
}
