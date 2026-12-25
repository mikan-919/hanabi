// Comprehensive 100% Hibana unit + 0ms fullstack integration test suite for hanabi v0.2.0 core.

use std -> *
use hanabi::jsx -> *
use hanabi::ssr -> *
use hanabi::json -> *
use hanabi::schema -> *
use hanabi::http -> *
use hanabi::cookie -> *
use hanabi::env -> *
use hanabi::crypto -> *
use hanabi::fetch_out -> *
use hanabi::db -> *
use hanabi::mcp -> *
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

    let view = <section class_name='hero' data_theme='paper' aria_label={evil} disabled={hidden}>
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
    assert(html.contains('data-theme="paper"'))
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
            title: 'Hanabi <v0.2>',
            description: 'Zero "deps"',
            head_extra: [<link rel='icon' href='/favicon.svg' />],
            scripts: ['/assets/client.mjs'],
            inline_css: 'body { background: #f6f4ef; }',
        },
        <div id='app'>{txt('Ready')}</div>,
    )
    assert(doc_html.starts_with('<!DOCTYPE html><html lang="ja">'))
    assert(doc_html.contains('<title>Hanabi &lt;v0.2&gt;</title>'))
    assert(doc_html.contains('<style>body { background: #f6f4ef; }</style>'))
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
        let r_home = dispatch_mock_app(Request::get('/'))
        assert_eq(r_home.status, 200)
        assert(r_home.body.contains('data-count="1"'))
        assert(r_home.body.contains('<li>Write JSX macro</li>'))

        let r_create = dispatch_mock_app(Request::post_json(
            '/api/tasks',
            '{"title":"Deploy Cloudflare Edge","priority":5}',
        ))
        assert_eq(r_create.status, 201)
        let created_json = Json::parse(r_create.body).unwrap()
        assert_eq(get_field(created_json, 'id').unwrap(), json_int(2))

        let r_bad = dispatch_mock_app(Request::post_json(
            '/api/tasks',
            '{"title":"","priority":99}',
        ))
        assert_eq(r_bad.status, 400)
        let bad_json = Json::parse(r_bad.body).unwrap()
        assert_eq(get_field(bad_json, 'error').unwrap(), json_str('validation_failed'))
        let issues = as_arr(get_field(bad_json, 'issues').unwrap()).unwrap()
        assert_eq(issues.len(), 2)

        let r_doc = dispatch_mock_app(Request::get('https://hanabi.dev/docs/%E8%8A%B1%E7%81%AB?lang=ja'))
        assert_eq(r_doc.status, 200)
        assert(r_doc.body.contains('data-lang="ja"'))
        assert(r_doc.body.contains('<h1>花火</h1>'))

        let r_asset = dispatch_mock_app(Request::get('/static/js/chunks/app.mjs'))
        assert_eq(r_asset.status, 200)
        assert_eq(r_asset.body, 'asset:js/chunks/app.mjs')

        let r_head = dispatch_mock_app(Request::with_method('HEAD', '/', ''))
        assert_eq(r_head.status, 200)
        assert_eq(r_head.body, '')

        let r_405 = dispatch_mock_app(Request::with_method('DELETE', '/api/tasks', ''))
        assert_eq(r_405.status, 405)
        assert_eq(r_405.header_value('allow').unwrap_or(''), 'POST')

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

test 'Track 1: Multi-Header Set-Cookie preservation, RFC 6265 Cookie injection stripping, and Agent Markdown negotiation' {
    let oauth_cb_res = Response::redirect(302, '/dashboard')
        .clear_cookie('oauth_state')
        .set_cookie(
            'hb_session',
            'tok_abc123',
            CookieOptions {
                http_only: true,
                secure: true,
                same_site: SameSite::Lax,
                path: '/',
                domain: Some('steerk.dev'),
                max_age: Some(86400),
            },
    )
        .with_header('cache-control', 'no-store')
        .with_header('Cache-Control', 'private, no-store')

    let set_cookies = oauth_cb_res.header_values('Set-Cookie')
    assert_eq(set_cookies.len(), 2)
    assert(set_cookies.get(0).unwrap().starts_with('oauth_state=; Path=/; Max-Age=0; SameSite=Lax; Secure; HttpOnly'))
    assert(set_cookies.get(1).unwrap().contains('hb_session=tok_abc123'))
    assert(set_cookies.get(1).unwrap().contains('Domain=steerk.dev'))
    assert(set_cookies.get(1).unwrap().contains('Max-Age=86400'))
    assert_eq(oauth_cb_res.header_values('cache-control').len(), 1)
    assert_eq(oauth_cb_res.header_value('cache-control').unwrap_or(''), 'private, no-store')

    let injected = format_set_cookie(
        'sid;evil\r\n',
        'val1; Max-Age=999999\r\nX-Injected: pwn',
        CookieOptions::lax_session(),
    )
    assert(!injected.contains('\r'))
    assert(!injected.contains('\n'))
    assert(injected.starts_with('sidevil=val1 Max-Age=999999X-Injected: pwn; Path=/'))

    let req_with_cookies = Request::get('/me')
        .with_header('Cookie', 'oauth_state=nonce_42; hb_session="signed.payload.sig"; theme=paper')
    let jar = parse_cookies(req_with_cookies)
    assert_eq(jar.get('oauth_state').unwrap_or(''), 'nonce_42')
    assert_eq(req_with_cookies.cookie('hb_session').unwrap_or(''), 'signed.payload.sig')
    assert_eq(req_with_cookies.cookie('theme').unwrap_or(''), 'paper')
    assert(req_with_cookies.cookie('missing').is_none())

    let browser_req = Request::get('/docs/sql')
        .with_header('Accept', 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8')
    assert(!browser_req.wants_markdown())

    let agent_req = Request::get('/docs/sql')
        .with_header('Accept', 'text/markdown, text/html;q=0.8')
    assert(agent_req.wants_markdown())

    let low_q_md = Request::get('/docs/sql')
        .with_header('Accept', 'text/html;q=1.0, text/markdown;q=0.4')
    assert(!low_q_md.wants_markdown())

    let suffix_req = Request::get('/docs/sql.md')
    assert(suffix_req.wants_markdown())

    assert_eq(estimate_markdown_tokens(''), 0)
    assert_eq(estimate_markdown_tokens('abcd'), 1)
    assert_eq(estimate_markdown_tokens('abcde'), 2)

    let md_res = Response::markdown(200, '# Title\n\nHello Agent!')
    assert_eq(md_res.status, 200)
    assert_eq(md_res.header_value('content-type').unwrap_or(''), 'text/markdown; charset=utf-8')
    assert_eq(md_res.header_value('vary').unwrap_or(''), 'Accept')
    assert_eq(md_res.header_value('x-markdown-tokens').unwrap_or(''), '6')
    assert_eq(
        md_res.header_value('content-signal').unwrap_or(''),
        'ai-train=yes, search=yes, ai-input=yes',
    )
}

test 'Track 2: Constant-time timing_safe_eq, sign_token / verify_token, WorkerEnv, and OutboundHttp OAuth helpers' {
    assert(timing_safe_eq('', ''))
    assert(timing_safe_eq('8f434346648f6b96df89dda901c5176b', '8f434346648f6b96df89dda901c5176b'))
    assert(timing_safe_eq('火花-UTF8-検証', '火花-UTF8-検証'))
    assert(!timing_safe_eq('8f434346648f6b96df89dda901c5176b', '8f434346648f6b96df89dda901c5176a'))
    assert(!timing_safe_eq('short', 'shorter'))
    assert(!timing_safe_eq('alpha', 'beta!'))

    let clock_now = Ref::new(1700000000000)

    with
    CryptoClock {
        now_unix_ms() -> clock_now.get(),
        random_hex(n) -> `rand_{n}`,
        sha256_hex(d) -> `sha256({d})`,
        hmac_sha256_hex(sec, msg) -> `hmac_{sec}_{msg.replace('.', '_')}`,
    },
    WorkerEnv {
        get(k) -> if k == 'SESSION_SECRET' {
            Some('top_secret_pepper')
        } else {
            None
        },
    },
    OutboundHttp {
        send(req) -> {
            if req.url == 'https://github.com/login/oauth/access_token' {
                assert_eq(req.method, Method::Post)
                assert(req.body.contains('client_id=cid_123'))
                assert(req.body.contains('redirect_uri=https%3A%2F%2Fsteerk.dev%2Fcb'))
                Ok(OutboundResponse {
                    status: 200,
                    headers: Map::empty<String, String>().insert('content-type', 'application/json'),
                    body: '{"access_token":"gho_live_tok","token_type":"bearer"}',
                })
            } else if req.url == 'https://api.github.com/user' {
                Ok(OutboundResponse {
                    status: 200,
                    headers: Map::empty<String, String>(),
                    body: '{"id":919,"login":"mikan-919"}',
                })
            } else {
                Err('unexpected url')
            }
        },
    }
    in {
        let secret = require_env('SESSION_SECRET').unwrap()
        assert_eq(env_or('MISSING_VAR', 'fallback_v'), 'fallback_v')

        let tok = sign_token(secret, 'gh_user_919', 1700000060000)
        assert_eq(verify_token(secret, tok), Some('gh_user_919'))

        assert(verify_token('wrong_secret', tok).is_none())
        assert(verify_token(secret, tok + '0').is_none())
        assert(verify_token(secret, 'gh_admin_1.1700000060000.hmac_top_secret_pepper_gh_user_919_1700000060000').is_none())

        clock_now.set(1700000060001)
        assert(verify_token(secret, tok).is_none())

        let oauth_json = outbound_post_form(
            'https://github.com/login/oauth/access_token',
            [
                Pair { first: 'client_id', second: 'cid_123' },
                Pair { first: 'code', second: 'oauth_code_xyz' },
                Pair { first: 'redirect_uri', second: 'https://steerk.dev/cb' },
            ],
            [],
        ).unwrap()
        let access_tok = as_str(get_field(oauth_json, 'access_token').unwrap()).unwrap()
        assert_eq(access_tok, 'gho_live_tok')

        let profile_json = outbound_get_json(
            'https://api.github.com/user',
            [Pair { first: 'Authorization', second: 'Bearer ' + access_tok }],
        ).unwrap()
        assert_eq(as_str(get_field(profile_json, 'login').unwrap()).unwrap(), 'mikan-919')
    }
}

test 'Track 3 & 4: SqlDb typed row accessors / batch mocking & Streamable HTTP MCP (2025-06-18) protocol compliance' {
    let sample_row = SqlRow {
        columns: Map::empty<String, SqlValue>()
            .insert('id', sql_int(7))
            .insert('handle', sql_text('mikan-919'))
            .insert('score', sql_float(4.75))
            .insert('verified', sql_bool(true))
            .insert('disabled', sql_bool(false))
            .insert('bio', sql_opt_text(None)),
    }
    assert_eq(sample_row.get_int('id'), Some(7))
    assert_eq(sample_row.get_str('handle'), Some('mikan-919'))
    assert_eq(sample_row.get_float('score'), Some(4.75))
    assert_eq(sample_row.get_float('id'), Some(7.0))
    assert_eq(sample_row.get_bool('verified'), Some(true))
    assert_eq(sample_row.get_bool('disabled'), Some(false))
    assert_eq(sample_row.get_bool('id'), None)
    assert_eq(sample_row.get('bio'), Some(SqlValue::Null))

    let db_rows = Ref::new([sample_row])
    with SqlDb {
        query(_, _) -> Ok(db_rows.get()),
        execute(_, _) -> Ok(SqlExecMeta { changes: 1, last_row_id: 8 }),
        batch(stmts) -> Ok(stmts.map({ _ -> SqlExecMeta { changes: 1, last_row_id: 9 } })),
    } in {
        let one = sql_query_one('SELECT * FROM users WHERE id = ?', [sql_int(7)]).unwrap().unwrap()
        assert_eq(one.get_str('handle'), Some('mikan-919'))
        let b_metas = SqlDb::batch([
            sql_stmt('UPDATE users SET score = ? WHERE id = ?', [sql_float(5.0), sql_int(7)]),
            sql_stmt('INSERT INTO events (kind) VALUES (?)', [sql_text('promote')]),
        ]).unwrap()
        assert_eq(b_metas.len(), 2)
    }

    let info = McpServerInfo {
        name: 'steerk-test-mcp',
        version: '0.2.0',
        instructions: Some('Test MCP instructions'),
    }
    let tools = [
        McpToolDef {
            name: 'echo_judgment',
            description: 'Echoes architectural steering text',
            input_schema: json_obj([
                kv('type', json_str('object')),
                kv('properties', json_obj([kv('topic', json_obj([kv('type', json_str('string'))]))])),
                kv('required', json_arr([json_str('topic')])),
            ]),
            annotations: Some(McpToolAnnotations::read_only()),
        },
    ]
    let dispatch = { req: Request ->
            handle_mcp_http(req, info, tools, { name, args, r ->
                    if name == 'echo_judgment' {
                        let topic = match get_field(args, 'topic') {
                            Some(Json::Str(s)) -> s,
                            _ -> return Err('missing required string param: topic'),
                        }
                        let auth = r.header('authorization').unwrap_or('anon')
                        Ok(McpToolResult::ok(`{topic} (caller={auth})`))
                } else {
                    Err('unreachable unknown tool')
                }
        })
    }

    let r_get = dispatch(Request::get('/mcp'))
    assert_eq(r_get.status, 405)
    assert_eq(r_get.header_value('allow').unwrap_or(''), 'POST')

    let r_parse_err = dispatch(Request::post_json('/mcp', '{bad json'))
    let j_parse_err = Json::parse(r_parse_err.body).unwrap()
    assert_eq(
        get_field(get_field(j_parse_err, 'error').unwrap(), 'code').unwrap(),
        json_int(-32700),
    )

    let r_inv = dispatch(Request::post_json('/mcp', '{"jsonrpc":"1.0","id":1,"method":"ping"}'))
    assert_eq(
        get_field(get_field(Json::parse(r_inv.body).unwrap(), 'error').unwrap(), 'code').unwrap(),
        json_int(-32600),
    )

    let r_init = dispatch(Request::post_json('/mcp', '{"jsonrpc":"2.0","id":"req-1","method":"initialize"}'))
    let j_init = Json::parse(r_init.body).unwrap()
    assert_eq(get_field(j_init, 'id').unwrap(), json_str('req-1'))
    let init_res = get_field(j_init, 'result').unwrap()
    assert_eq(get_field(init_res, 'protocolVersion').unwrap(), json_str('2025-06-18'))

    let r_notif = dispatch(Request::post_json('/mcp', '{"jsonrpc":"2.0","method":"notifications/initialized"}'))
    assert_eq(r_notif.status, 202)
    assert_eq(r_notif.body, '')

    let r_list = dispatch(Request::post_json('/mcp', '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'))
    assert(r_list.body.contains('"readOnlyHint":true'))

    let r_call = dispatch(
        Request::post_json(
            '/mcp',
            '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo_judgment","arguments":{"topic":"D1 WAL"}}}',
        ).with_header('Authorization', 'Bearer sk_test_919'),
    )
    assert(r_call.body.contains('D1 WAL (caller=Bearer sk_test_919)'))

    let r_unknown_tool = dispatch(Request::post_json(
        '/mcp',
        '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"drop_database","arguments":{}}}',
    ))
    assert_eq(
        get_field(get_field(Json::parse(r_unknown_tool.body).unwrap(), 'error').unwrap(), 'code').unwrap(),
        json_int(-32602),
    )

    let r_unknown_method = dispatch(Request::post_json(
        '/mcp',
        '{"jsonrpc":"2.0","id":5,"method":"resources/subscribe"}',
    ))
    assert_eq(
        get_field(get_field(Json::parse(r_unknown_method.body).unwrap(), 'error').unwrap(), 'code').unwrap(),
        json_int(-32601),
    )
}
