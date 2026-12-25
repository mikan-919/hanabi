// Official `hanabi v0.2.0` Specification, Agent Markdown, Streamable HTTP MCP & Edge Playground Server (`site/src/server.hb`).

use std -> *
use hanabi::json -> *
use hanabi::schema -> *
use hanabi::http -> *
use hanabi::router -> *
use hanabi::env -> *
use hanabi::crypto -> *
use hanabi::fetch_out -> *
use hanabi::db -> *
use hanabi::mcp -> *
use hanabi::fullstack -> { serve_fullstack }
use shared -> { validate_task_payload, validated_task_to_json }
use docs_data -> {
    all_doc_chapters,
    find_doc_chapter,
    render_chapter_markdown,
    render_docs_overview_markdown,
    search_doc_chapters,
}
use components -> {
    render_doc_page,
    render_home_page,
    render_not_found_page,
    render_playground_page,
    wrap_site_document,
}

pub enum SiteRoute {
    Home,
    IndexMarkdown,
    DocsIndex,
    DocsIndexMarkdown,
    DocsChapter,
    Playground,
    McpEndpoint,
    ApiHealth,
    ApiValidateTask,
    ApiListNotes,
    ApiCreateNote,
}

pub fn site_router() -> Router<SiteRoute> with {} {
    Router::new<SiteRoute>()
        .get('/', SiteRoute::Home)
        .get('/index.md', SiteRoute::IndexMarkdown)
        .get('/docs', SiteRoute::DocsIndex)
        .get('/docs.md', SiteRoute::DocsIndexMarkdown)
        .get('/docs/:slug', SiteRoute::DocsChapter)
        .get('/playground', SiteRoute::Playground)
        .post('/mcp', SiteRoute::McpEndpoint)
        .get('/api/health', SiteRoute::ApiHealth)
        .post('/api/validate-task', SiteRoute::ApiValidateTask)
        .get('/api/d1-notes', SiteRoute::ApiListNotes)
        .post('/api/d1-notes', SiteRoute::ApiCreateNote)
}

pub fn site_mcp_info() -> McpServerInfo with {} {
    McpServerInfo {
        name: 'hanabi-docs-mcp',
        version: '0.2.0',
        instructions: Some(
            'Query official hanabi v0.2.0 framework documentation (SqlDb D1/node:sqlite, CryptoClock, Cookie, OutboundHttp, Agent Markdown, Streamable HTTP MCP, JSX, and Refinement RPC).',
        ),
    }
}

pub fn site_mcp_tools() -> Vec<McpToolDef> with {} {
    [
        McpToolDef {
            name: 'list_hanabi_docs',
            description: 'List all hanabi v0.2.0 documentation chapters with chapter numbers, slugs, summaries, and Markdown paths.',
            input_schema: json_obj([
                kv('type', json_str('object')),
                kv('properties', json_obj([])),
                kv('additionalProperties', json_bool(false)),
            ]),
            annotations: Some(McpToolAnnotations::read_only()),
        },
        McpToolDef {
            name: 'search_hanabi_docs',
            description: 'Search hanabi v0.2.0 documentation chapters and Hibana (.hb) code examples by keyword or slug (e.g. SqlDb, D1, Cookie, CryptoClock, OutboundHttp, MCP, markdown).',
            input_schema: json_obj([
                kv('type', json_str('object')),
                kv(
                    'properties',
                    json_obj([
                        kv(
                            'query',
                            json_obj([
                                kv('type', json_str('string')),
                                kv('description', json_str('Case-insensitive search keyword or chapter slug')),
                            ]),
                        ),
                    ]),
                ),
                kv('required', json_arr([json_str('query')])),
            ]),
            annotations: Some(McpToolAnnotations::read_only()),
        },
    ]
}

fn execute_site_mcp_tool(tool_name: String, args: Json, _req: Request) -> Result<McpToolResult, String> {
    if tool_name == 'list_hanabi_docs' {
        return Ok(McpToolResult::ok(render_docs_overview_markdown()))
    }
    if tool_name == 'search_hanabi_docs' {
        let q = match get_field(args, 'query') {
            Some(Json::Str(s)) -> s.trim(),
            _ -> return Err('Invalid params: "query" string is required for search_hanabi_docs'),
        }
        if q.len() == 0 {
            return Err('Invalid params: "query" must be a non-empty string')
        }
        let matches = search_doc_chapters(q)
        if matches.len() == 0 {
            return Ok(McpToolResult::ok(`No hanabi v0.2.0 chapters matched query '{q}'.`))
        }
        let rendered = matches.map(render_chapter_markdown).join_str('\n\n')
        return Ok(McpToolResult::ok(rendered))
    }
    Err(`Unknown tool: {tool_name}`)
}

fn ensure_notes_schema() -> Result<SqlExecMeta, String> with SqlDb, Async {
    SqlDb::execute(
        'CREATE TABLE IF NOT EXISTS doc_notes (id INTEGER PRIMARY KEY AUTOINCREMENT, slug TEXT NOT NULL, note TEXT NOT NULL, sha256 TEXT NOT NULL)',
        [],
    )
}

fn handle_list_d1_notes(req: Request) -> Response with SqlDb, Async {
    match ensure_notes_schema() {
        Err(e) -> return Response::json(
            503,
            json_obj([kv('ok', json_bool(false)), kv('error', json_str(e))]),
        ),
        Ok(_) -> (),
    }
    let rows_res = match req.query_param('slug') {
        Some(s) -> SqlDb::query(
            'SELECT id, slug, note, sha256 FROM doc_notes WHERE slug = ? ORDER BY id ASC',
            [sql_text(s)],
        ),
        None -> SqlDb::query(
            'SELECT id, slug, note, sha256 FROM doc_notes ORDER BY id ASC',
            [],
        ),
    }
    match rows_res {
        Err(e) -> Response::json(
            503,
            json_obj([kv('ok', json_bool(false)), kv('error', json_str(e))]),
        ),
        Ok(rows) -> {
            let items = rows.map({ r ->
                    json_obj([
                        kv('id', json_int(r.get_int('id').unwrap_or(0))),
                        kv('slug', json_str(r.get_str('slug').unwrap_or(''))),
                        kv('note', json_str(r.get_str('note').unwrap_or(''))),
                        kv('sha256', json_str(r.get_str('sha256').unwrap_or(''))),
                ])
            })
            Response::json(
                200,
                json_obj([
                    kv('ok', json_bool(true)),
                    kv('count', json_int(items.len())),
                    kv('notes', json_arr(items)),
                ]),
            )
        },
    }
}

fn decode_note_payload(raw_body: String) -> Result<Pair<String, String>, ValidationError> {
    let obj = decode_json_body(raw_body)?
    let slug = req_str(obj, 'slug')?
    let note = req_str(obj, 'note')?
    if slug.trim().len() == 0 {
        return Err(field_err('slug', 'slug must not be empty'))
    }
    if note.trim().len() == 0 {
        return Err(field_err('note', 'note must not be empty'))
    }
    Ok(Pair { first: slug.trim(), second: note.trim() })
}

fn handle_create_d1_note(req: Request) -> Response with SqlDb, CryptoClock, Async {
    let pair = match decode_note_payload(req.body) {
        Err(verr) -> return Response::bad_request_validation(verr),
        Ok(p) -> p,
    }
    match ensure_notes_schema() {
        Err(e) -> return Response::json(
            503,
            json_obj([kv('ok', json_bool(false)), kv('error', json_str(e))]),
        ),
        Ok(_) -> (),
    }
    let digest = CryptoClock::sha256_hex(pair.first + ':' + pair.second)
    match SqlDb::execute(
        'INSERT INTO doc_notes (slug, note, sha256) VALUES (?, ?, ?)',
        [sql_text(pair.first), sql_text(pair.second), sql_text(digest)],
    ) {
        Err(e) -> Response::json(
            503,
            json_obj([kv('ok', json_bool(false)), kv('error', json_str(e))]),
        ),
        Ok(meta) -> Response::json(
            201,
            json_obj([
                kv('ok', json_bool(true)),
                kv('id', json_int(meta.last_row_id)),
                kv('changes', json_int(meta.changes)),
                kv('slug', json_str(pair.first)),
                kv('note', json_str(pair.second)),
                kv('sha256', json_str(digest)),
            ]),
        ),
    }
}

pub fn handle_site(
    req: Request,
) -> Response with SqlDb, OutboundHttp, CryptoClock, WorkerEnv, Async {
    let rt = env_or('HANABI_RUNTIME_LABEL', 'cloudflare-workers-or-node-esm')
    site_router().dispatch_with(
        req,
        { route, r ->
                match route {
                    SiteRoute::Home -> {
                        if r.wants_markdown() {
                            Response::markdown(200, render_docs_overview_markdown())
                        } else {
                            Response::html(
                                200,
                                wrap_site_document(
                                    'hanabi v0.2.0 — Zero-Dependency Fullstack Web & MCP Framework in 100% Hibana',
                                    'Hygienic JSX, refinement-proved RPC (100..=599), unified Cloudflare D1 / node:sqlite, WebCrypto signed cookies, Agent Markdown, and Streamable HTTP MCP.',
                                    'home',
                                    rt,
                                    render_home_page(),
                                ),
                            ).with_header('vary', 'Accept')
                        }
                    },
                    SiteRoute::IndexMarkdown -> Response::markdown(200, render_docs_overview_markdown()),
                    SiteRoute::DocsIndex -> {
                        if r.wants_markdown() {
                            Response::markdown(200, render_docs_overview_markdown())
                        } else {
                            Response::redirect(302, '/docs/getting-started')
                        }
                    },
                    SiteRoute::DocsIndexMarkdown -> Response::markdown(200, render_docs_overview_markdown()),
                    SiteRoute::DocsChapter -> {
                        let raw_slug = r.param('slug').unwrap_or('')
                        let as_md = r.wants_markdown()
                        match find_doc_chapter(raw_slug) {
                            Some(ch) -> if as_md {
                                Response::markdown(200, render_chapter_markdown(ch))
                            } else {
                                Response::html(
                                    200,
                                    wrap_site_document(
                                        `${ch.title} · hanabi v0.2.0 Manual`,
                                        ch.subtitle,
                                        'docs',
                                        rt,
                                        render_doc_page(ch),
                                    ),
                                ).with_header('vary', 'Accept')
                            },
                            None -> if as_md {
                                Response::markdown(
                                    404,
                                    `# 404 Not Found\n\nNo hanabi v0.2.0 manual chapter matched \`{r.path}\`.\n`,
                                )
                            } else {
                                Response::html(
                                    404,
                                    wrap_site_document(
                                        '404 Not Found · hanabi v0.2.0 Manual',
                                        'Requested documentation chapter was not found.',
                                        'docs',
                                        rt,
                                        render_not_found_page(r.path),
                                    ),
                                )
                            },
                        }
                    },
                    SiteRoute::Playground -> Response::html(
                        200,
                        wrap_site_document(
                            'RPC & Signal<T> Verification Lab · hanabi v0.2.0',
                            'Interactive refinement-typed RPC validator and pure-Hibana Signal<T> VNode reconciler lab.',
                            'playground',
                            rt,
                            render_playground_page(),
                        ),
                    ),
                    SiteRoute::McpEndpoint -> handle_mcp_http(
                        r,
                        site_mcp_info(),
                        site_mcp_tools(),
                        execute_site_mcp_tool,
                    ),
                    SiteRoute::ApiHealth -> Response::json(
                        200,
                        json_obj([
                            kv('ok', json_bool(true)),
                            kv('framework', json_str('hanabi')),
                            kv('version', json_str('0.2.0')),
                            kv('language', json_str('hibana-0.4.1')),
                            kv('zero_node_modules', json_bool(true)),
                            kv('runtime', json_str(rt)),
                            kv('docs_chapters', json_int(all_doc_chapters().len())),
                            kv('mcp_endpoint', json_str('/mcp')),
                            kv('markdown_negotiation', json_bool(true)),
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
                    SiteRoute::ApiListNotes -> handle_list_d1_notes(r),
                    SiteRoute::ApiCreateNote -> handle_create_d1_note(r),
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
            } else if r.wants_markdown() {
                Response::markdown(404, `# 404 Not Found\n\nNo route matched \`{r.path}\`.\n`)
            } else {
                Response::html(
                    404,
                    wrap_site_document(
                        '404 Not Found · hanabi v0.2.0',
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
    serve_fullstack(handle_site)
}
