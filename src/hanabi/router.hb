// hanabi::router — Declarative route table + effect-polymorphic `<R: Capability>` dispatcher with :param, *wildcard, UTF-8 %XX decoding, HEAD & 405 support.

use std -> *
use json -> *
use http -> *

fn split_segments(path: String) -> Vec<String> {
    let parts = path.split('/')
    let mut segs: Vec<String> = []
    for i in 0..parts.len() {
        let p = parts[i]
        if p.len() > 0 {
            segs = segs.push(p)
        }
    }
    segs
}

pub fn match_path(pattern: String, actual_path: String) -> Result<Option<Map<String, String>>, String> with {} {
    let pat_segs = split_segments(pattern)
    let act_segs = split_segments(actual_path)
    let mut params = Map::empty<String, String>()
    let mut pi: int[k -> k >= 0] = 0

    while pi < pat_segs.len() {
        let pseg = pat_segs[pi]
        if pseg.starts_with('*') {
            let key_len = pseg.chars().len()
            let key = if key_len > 1 { pseg.slice(1, key_len) } else { 'wildcard' }
            let mut rest_parts: Vec<String> = []
            let mut ai: int[k -> k >= 0] = pi
            while ai < act_segs.len() {
                let dec = percent_decode(act_segs[ai])?
                rest_parts = rest_parts.push(dec)
                ai = ai + 1
            }
            params = params.insert(key, rest_parts.join_str('/'))
            return Ok(Some(params))
        }
        if pi >= act_segs.len() {
            return Ok(None)
        }
        let aseg = act_segs[pi]
        if pseg.starts_with(':') {
            let key_len = pseg.chars().len()
            let key = if key_len > 1 { pseg.slice(1, key_len) } else { 'param' }
            let decoded = percent_decode(aseg)?
            params = params.insert(key, decoded)
        } else {
            let decoded_act = percent_decode(aseg)?
            if pseg != aseg && pseg != decoded_act {
                return Ok(None)
            }
        }
        pi = pi + 1
    }

    if pat_segs.len() == act_segs.len() {
        Ok(Some(params))
    } else {
        Ok(None)
    }
}

pub struct RouteSpec<Id> {
    method: Method,
    pattern: String,
    id: Id,
}

pub struct Router<Id> {
    routes: Vec<RouteSpec<Id>>,
}

pub fn Router::new<Id>() -> Router<Id> with {} {
    let empty_routes: Vec<RouteSpec<Id>> = []
    Router {
        routes: empty_routes,
    }
}

pub fn Router::route<Id>(
    router: Router<Id>,
    method: Method,
    pattern: String,
    id: Id,
) -> Router<Id> with {} {
    Router {
        routes: router.routes.push(RouteSpec {
            method: method,
            pattern: pattern,
            id: id,
        }),
    }
}

pub fn Router::get<Id>(router: Router<Id>, pattern: String, id: Id) -> Router<Id> with {} {
    Router::route(router, Method::Get, pattern, id)
}

pub fn Router::post<Id>(router: Router<Id>, pattern: String, id: Id) -> Router<Id> with {} {
    Router::route(router, Method::Post, pattern, id)
}

pub fn Router::put<Id>(router: Router<Id>, pattern: String, id: Id) -> Router<Id> with {} {
    Router::route(router, Method::Put, pattern, id)
}

pub fn Router::delete<Id>(router: Router<Id>, pattern: String, id: Id) -> Router<Id> with {} {
    Router::route(router, Method::Delete, pattern, id)
}

fn with_params(req: Request, params: Map<String, String>) -> Request {
    Request {
        method: req.method,
        path: req.path,
        raw_query: req.raw_query,
        query: req.query,
        params: params,
        headers: req.headers,
        body: req.body,
    }
}

pub fn Router::dispatch_with<Id, R: Capability>(
    router: Router<Id>,
    req: Request,
    handle: (Id, Request) -> Response with R,
    not_found: (Request) -> Response with R,
) -> Response with R {
    let mut allowed: Vec<String> = []
    let mut head_fallback: Option<Pair<Id, Map<String, String>>> = None

    for i in 0..router.routes.len() {
        let rt = router.routes[i]
        match match_path(rt.pattern, req.path) {
            Err(bad_url_msg) -> {
                return Response::json(
                    400,
                    json_obj([
                        kv('ok', json_bool(false)),
                        kv('error', json_str('malformed_url')),
                        kv('message', json_str(bad_url_msg)),
                    ]),
                )
            },
            Ok(None) -> (),
            Ok(Some(params)) -> {
                if rt.method.eq(req.method) {
                    return handle(rt.id, with_params(req, params))
                }
                if req.method.eq(Method::Head) && rt.method.eq(Method::Get) && head_fallback.is_none() {
                    head_fallback = Some(Pair { first: rt.id, second: params })
                }
                let mname = method_name(rt.method)
                if !allowed.contains(mname) {
                    allowed = allowed.push(mname)
                }
                if rt.method.eq(Method::Get) && !allowed.contains('HEAD') {
                    allowed = allowed.push('HEAD')
                }
            },
        }
    }

    match head_fallback {
        Some(pair) -> {
            let res = handle(pair.first, with_params(req, pair.second))
            return Response {
                status: res.status,
                headers: res.headers,
                body: '',
            }
        },
        None -> (),
    }

    if allowed.len() > 0 {
        let allow_csv = allowed.join_str(', ')
        let base_res = Response::json(
            405,
            json_obj([
                kv('ok', json_bool(false)),
                kv('error', json_str('method_not_allowed')),
                kv('allow', json_str(allow_csv)),
            ]),
        )
        return Response::with_header(base_res, 'allow', allow_csv)
    }

    not_found(req)
}

pub fn Router::dispatch<Id, R: Capability>(
    router: Router<Id>,
    req: Request,
    handle: (Id, Request) -> Response with R,
) -> Response with R {
    Router::dispatch_with(
        router,
        req,
        handle,
        { r ->
                Response::json(
                    404,
                    json_obj([
                        kv('ok', json_bool(false)),
                        kv('error', json_str('not_found')),
                        kv('path', json_str(r.path)),
                    ]),
            )
        },
    )
}
