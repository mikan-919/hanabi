// 0ms zero-port fullstack E2E tests for the official `hanabi v0.2.0` website (`site/`).

use std -> *
use hanabi::json -> *
use hanabi::http -> *
use hanabi::env -> *
use hanabi::crypto -> *
use hanabi::fetch_out -> *
use hanabi::db -> *
use server -> { handle_site }

test 'Official site v0.2.0 SSR (anti-slop editorial design), Agent Markdown negotiation, MCP, and mocked D1 in 0ms' {
    let notes_store: Ref<Vec<SqlRow>> = Ref::new([])

    with
    WorkerEnv {
        get(key) -> if key == 'HANABI_RUNTIME_LABEL' {
            Some('test-memory-edge-v0.2')
        } else {
            None
        },
    },
    CryptoClock {
        now_unix_ms() -> 1766000000000,
        random_hex(_) -> 'deadbeefcafebabe',
        sha256_hex(data) -> 'sha256_' + data.len().to_string(),
        hmac_sha256_hex(_, msg) -> 'hmac_' + msg.len().to_string(),
    },
    OutboundHttp {
        send(_) -> Err('unexpected outbound request in site SSR test'),
    },
    SqlDb {
        query(sql, params) -> {
            if sql.contains('WHERE slug = ?') && params.len() == 1 {
                let target = match params[0] {
                    SqlValue::Text(s) -> s,
                    _ -> '',
                }
                Ok(notes_store.get().filter({ r -> r.get_str('slug').unwrap_or('') == target }))
            } else {
                Ok(notes_store.get())
            }
        },
        execute(sql, params) -> {
            if sql.starts_with('INSERT INTO doc_notes') && params.len() == 3 {
                let cur = notes_store.get()
                let next_id = cur.len() + 1
                let slug = match params[0] {
                    SqlValue::Text(s) -> s,
                    _ -> '',
                }
                let note = match params[1] {
                    SqlValue::Text(s) -> s,
                    _ -> '',
                }
                let sha = match params[2] {
                    SqlValue::Text(s) -> s,
                    _ -> '',
                }
                let cols = Map::empty<String, SqlValue>()
                    .insert('id', sql_int(next_id))
                    .insert('slug', sql_text(slug))
                    .insert('note', sql_text(note))
                    .insert('sha256', sql_text(sha))
                notes_store.set(cur.push(SqlRow { columns: cols }))
                Ok(SqlExecMeta { changes: 1, last_row_id: next_id })
            } else {
                Ok(SqlExecMeta { changes: 0, last_row_id: 0 })
            }
        },
        batch(_) -> Ok([]),
    }
    in {
        // 1. Landing page SSR & anti-slop CSS audit
        let home = handle_site(Request::get('/'))
        assert_eq(home.status, 200)
        assert(home.body.starts_with('<!DOCTYPE html>'))
        assert(home.body.contains('Fullstack Web &amp; MCP Systems'))
        assert(home.body.contains('island-copy-cmd'))
        assert(home.body.contains('test-memory-edge-v0.2'))
        assert(home.body.contains('#f6f4ef'))
        assert(home.body.contains('#151514'))
        assert(home.body.contains('#c43c29'))
        assert(!home.body.contains('#07080d'))
        assert(!home.body.contains('backdrop-filter'))
        assert(!home.body.contains('999px'))
        assert(!home.body.contains('background-clip: text'))

        // 2. /docs redirect -> /docs/getting-started (HTML) vs Accept: text/markdown
        let docs_root = handle_site(Request::get('/docs'))
        assert_eq(docs_root.status, 302)
        assert_eq(docs_root.header_value('location').unwrap_or(''), '/docs/getting-started')

        let home_md = handle_site(Request::get('/').with_header('Accept', 'text/markdown'))
        assert_eq(home_md.status, 200)
        assert_eq(home_md.header_value('content-type').unwrap_or(''), 'text/markdown; charset=utf-8')
        assert_eq(home_md.header_value('vary').unwrap_or(''), 'Accept')
        assert(home_md.header_value('x-markdown-tokens').is_some())
        assert(home_md.body.contains('# hanabi v0.2.0'))

        // 3. All 8 documentation chapters render 200 OK in HTML and in Markdown (.md & Accept)
        let slugs = [
            'getting-started',
            'jsx-and-signals',
            'refinement-rpc',
            'sql-database',
            'auth-crypto-cookies',
            'markdown-and-mcp',
            'capabilities-and-testing',
            'cloudflare-deploy',
        ]
        for i in 0..slugs.len() {
            let slug = slugs[i]
            let page = handle_site(Request::get('/docs/' + slug))
            assert_eq(page.status, 200)
            assert(page.body.contains('/docs/' + slug))

            let md_page = handle_site(Request::get('/docs/' + slug + '.md'))
            assert_eq(md_page.status, 200)
            assert_eq(md_page.header_value('content-type').unwrap_or(''), 'text/markdown; charset=utf-8')
            let tok_count = md_page.header_value('x-markdown-tokens').unwrap_or('0').parse_int().unwrap_or(0)
            assert(tok_count > 20)
        }

        // 4. Unknown doc slug returns custom 404 in HTML and Markdown
        let missing_doc = handle_site(Request::get('/docs/nonexistent-chapter'))
        assert_eq(missing_doc.status, 404)
        assert(missing_doc.body.contains('404 — Specification Route Not Found'))

        let missing_md = handle_site(
            Request::get('/docs/nonexistent-chapter').with_header('Accept', 'text/markdown'),
        )
        assert_eq(missing_md.status, 404)
        assert_eq(missing_md.header_value('content-type').unwrap_or(''), 'text/markdown; charset=utf-8')

        // 5. Interactive Playground SSR page & /api/health v0.2.0 metadata
        let play = handle_site(Request::get('/playground'))
        assert_eq(play.status, 200)
        assert(play.body.contains('island-rpc-lab'))
        assert(play.body.contains('island-signal-lab'))

        let health = handle_site(Request::get('/api/health'))
        assert_eq(health.status, 200)
        let h_json = Json::parse(health.body).unwrap()
        assert_eq(get_field(h_json, 'framework').unwrap(), json_str('hanabi'))
        assert_eq(get_field(h_json, 'version').unwrap(), json_str('0.2.0'))
        assert_eq(get_field(h_json, 'zero_node_modules').unwrap(), json_bool(true))
        assert_eq(get_field(h_json, 'docs_chapters').unwrap(), json_int(8))

        // 6. POST /api/validate-task (200 & 400)
        let valid_rpc = handle_site(Request::post_json(
            '/api/validate-task',
            '{"title":"Ship Cloudflare Worker + D1","priority":5,"tag":"edge"}',
        ))
        assert_eq(valid_rpc.status, 200)

        let invalid_rpc = handle_site(Request::post_json(
            '/api/validate-task',
            '{"title":"","priority":99,"tag":"bad"}',
        ))
        assert_eq(invalid_rpc.status, 400)

        // 7. POST /mcp Streamable HTTP MCP (initialize, notifications/initialized, tools/list, tools/call)
        let mcp_init = handle_site(Request::post_json(
            '/mcp',
            '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}',
        ))
        assert_eq(mcp_init.status, 200)
        let init_json = Json::parse(mcp_init.body).unwrap()
        let init_res = get_field(init_json, 'result').unwrap()
        assert_eq(get_field(init_res, 'protocolVersion').unwrap(), json_str('2025-06-18'))

        let mcp_notif = handle_site(Request::post_json(
            '/mcp',
            '{"jsonrpc":"2.0","method":"notifications/initialized"}',
        ))
        assert_eq(mcp_notif.status, 202)
        assert_eq(mcp_notif.body, '')

        let mcp_list = handle_site(Request::post_json(
            '/mcp',
            '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
        ))
        assert_eq(mcp_list.status, 200)
        assert(mcp_list.body.contains('list_hanabi_docs'))
        assert(mcp_list.body.contains('search_hanabi_docs'))

        let mcp_search = handle_site(Request::post_json(
            '/mcp',
            '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"search_hanabi_docs","arguments":{"query":"SqlDb"}}}',
        ))
        assert_eq(mcp_search.status, 200)
        assert(mcp_search.body.contains('Unified SQL (D1 & node:sqlite)'))

        // 8. POST /api/d1-notes & GET /api/d1-notes (0ms mocked SqlDb + CryptoClock)
        let create_note = handle_site(Request::post_json(
            '/api/d1-notes',
            '{"slug":"sql-database","note":"WAL mode enabled"}',
        ))
        assert_eq(create_note.status, 201)
        let list_notes = handle_site(Request::get('/api/d1-notes?slug=sql-database'))
        assert_eq(list_notes.status, 200)
        assert(list_notes.body.contains('WAL mode enabled'))
    }
}
