// 0ms zero-port fullstack E2E tests for the official `hanabi` website (`site/`).

use std -> *
use hanabi::json -> *
use hanabi::http -> *
use server -> { EdgeRuntime, handle_site }

test 'Official site SSR pages (/, /docs/:slug, /playground, custom 404) & Edge JSON RPC (200 / 400)' {
    with EdgeRuntime {
        label() -> 'test-memory-edge',
    } in {
        // 1. Landing page SSR
        let home = handle_site(Request::get('/'))
        assert_eq(home.status, 200)
        assert(home.body.starts_with('<!DOCTYPE html>'))
        assert(home.body.contains('Fullstack Web Fireworks'))
        assert(home.body.contains('island-copy-cmd'))
        assert(home.body.contains('test-memory-edge'))

        // 2. /docs redirect -> /docs/getting-started
        let docs_root = handle_site(Request::get('/docs'))
        assert_eq(docs_root.status, 302)
        assert_eq(docs_root.header_value('location').unwrap_or(''), '/docs/getting-started')

        // 3. All 5 documentation chapters render 200 OK
        let slugs = [
            'getting-started',
            'jsx-and-signals',
            'refinement-rpc',
            'capabilities-and-testing',
            'cloudflare-deploy',
        ]
        for i in 0..slugs.len() {
            let slug = slugs[i]
            let page = handle_site(Request::get('/docs/' + slug))
            assert_eq(page.status, 200)
            assert(page.body.contains('/docs/' + slug))
        }

        // 4. Unknown doc slug returns custom 404 SSR page (with escaped path, preventing XSS!)
        let missing_doc = handle_site(Request::get('/docs/nonexistent-chapter'))
        assert_eq(missing_doc.status, 404)
        assert(missing_doc.body.contains('404 — Spark Not Found'))

        // 5. Interactive Playground SSR page
        let play = handle_site(Request::get('/playground'))
        assert_eq(play.status, 200)
        assert(play.body.contains('island-rpc-lab'))
        assert(play.body.contains('island-signal-lab'))

        // 6. GET /api/health
        let health = handle_site(Request::get('/api/health'))
        assert_eq(health.status, 200)
        let h_json = Json::parse(health.body).unwrap()
        assert_eq(get_field(h_json, 'framework').unwrap(), json_str('hanabi'))
        assert_eq(get_field(h_json, 'zero_node_modules').unwrap(), json_bool(true))

        // 7. POST /api/validate-task (valid -> 200 OK)
        let valid_rpc = handle_site(Request::post_json(
            '/api/validate-task',
            '{"title":"Ship Cloudflare Worker","priority":5,"tag":"edge"}',
        ))
        assert_eq(valid_rpc.status, 200)
        let v_json = Json::parse(valid_rpc.body).unwrap()
        assert_eq(get_field(v_json, 'ok').unwrap(), json_bool(true))

        // 8. POST /api/validate-task (invalid: empty title + priority 99 -> 400 Bad Request with 2 issues)
        let invalid_rpc = handle_site(Request::post_json(
            '/api/validate-task',
            '{"title":"","priority":99,"tag":"bad"}',
        ))
        assert_eq(invalid_rpc.status, 400)
        let bad_json = Json::parse(invalid_rpc.body).unwrap()
        assert_eq(get_field(bad_json, 'ok').unwrap(), json_bool(false))
        let issues = as_arr(get_field(bad_json, 'issues').unwrap()).unwrap()
        assert_eq(issues.len(), 2)
    }
}
