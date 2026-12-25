// Official `hanabi` Documentation & Live Edge Playground Server (`site/src/server.hb`) — 100% Hibana.

use std -> *
use hanabi::json -> *
use hanabi::http -> *
use hanabi::router -> *
use shared -> { validate_task_payload, validated_task_to_json }
use docs_data -> { all_doc_chapters, find_doc_chapter }
use components -> {
    render_doc_page,
    render_home_page,
    render_not_found_page,
    render_playground_page,
    wrap_site_document,
}

pub capability EdgeRuntime {
    fn label() -> String with {}
}

pub enum SiteRoute {
    Home,
    DocsIndex,
    DocsChapter,
    Playground,
    ApiHealth,
    ApiValidateTask,
}

pub fn site_router() -> Router<SiteRoute> with {} {
    Router::new<SiteRoute>()
        .get('/', SiteRoute::Home)
        .get('/docs', SiteRoute::DocsIndex)
        .get('/docs/:slug', SiteRoute::DocsChapter)
        .get('/playground', SiteRoute::Playground)
        .get('/api/health', SiteRoute::ApiHealth)
        .post('/api/validate-task', SiteRoute::ApiValidateTask)
}

pub fn handle_site(req: Request) -> Response with EdgeRuntime {
    let rt = EdgeRuntime::label()
    site_router().dispatch_with(
        req,
        { route, r ->
                match route {
                    SiteRoute::Home -> Response::html(
                        200,
                        wrap_site_document(
                            'hanabi — Zero-Dependency Fullstack Web Framework in 100% Hibana',
                            'Hygienic JSX, refinement-proved RPC (100..=599), algebraic capability isolation, colorless async, and stateful HMR in 100% Hibana.',
                            'home',
                            rt,
                            render_home_page(),
                        ),
                    ),
                    SiteRoute::DocsIndex -> Response::redirect(302, '/docs/getting-started'),
                    SiteRoute::DocsChapter -> {
                        let slug = r.param('slug').unwrap_or('')
                        match find_doc_chapter(slug) {
                            Some(ch) -> Response::html(
                                200,
                                wrap_site_document(
                                    `${ch.title} · hanabi Docs`,
                                    ch.subtitle,
                                    'docs',
                                    rt,
                                    render_doc_page(ch),
                                ),
                            ),
                            None -> Response::html(
                                404,
                                wrap_site_document(
                                    '404 Not Found · hanabi Docs',
                                    'Requested documentation chapter was not found.',
                                    'docs',
                                    rt,
                                    render_not_found_page(r.path),
                                ),
                            ),
                        }
                    },
                    SiteRoute::Playground -> Response::html(
                        200,
                        wrap_site_document(
                            'Live Edge RPC & Signal<T> Playground · hanabi',
                            'Interactive refinement-typed RPC validator and pure-Hibana Signal<T> VNode reconciler demo.',
                            'playground',
                            rt,
                            render_playground_page(),
                        ),
                    ),
                    SiteRoute::ApiHealth -> Response::json(
                        200,
                        json_obj([
                            kv('ok', json_bool(true)),
                            kv('framework', json_str('hanabi')),
                            kv('version', json_str('0.1.0')),
                            kv('language', json_str('hibana-0.4.1')),
                            kv('zero_node_modules', json_bool(true)),
                            kv('runtime', json_str(rt)),
                            kv('docs_chapters', json_int(all_doc_chapters().len())),
                        ]),
                    ),
                    SiteRoute::ApiValidateTask -> match validate_task_payload(r.body) {
                        Err(verr) -> Response::bad_request_validation(verr),
                        Ok(valid_task) -> Response::json(
                            200,
                            json_obj([
                                kv('ok', json_bool(true)),
                                kv('status', json_int(200)),
                                kv('prover', json_str('hibana-lia-refinement-v0.4.1')),
                                kv('runtime', json_str(rt)),
                                kv('validated', validated_task_to_json(valid_task)),
                            ]),
                        ),
                    },
            }
        },
        { r ->
                if r.path.starts_with('/api/') {
                    Response::json(
                        404,
                        json_obj([
                            kv('ok', json_bool(false)),
                            kv('error', json_str('api_route_not_found')),
                            kv('path', json_str(r.path)),
                        ]),
                    )
            } else {
                Response::html(
                    404,
                    wrap_site_document(
                        '404 Not Found · hanabi',
                        'Page not found.',
                        '',
                        rt,
                        render_not_found_page(r.path),
                    ),
                )
            }
        },
    )
}

fn main() {
    serve_pure({ req ->
            with EdgeRuntime {
                label() -> 'cloudflare-workers-or-node-esm',
        } in {
            handle_site(req)
        }
    })
}
