// hanabi::mcp — Zero-dependency Stateless Streamable HTTP MCP (`2025-06-18` / JSON-RPC 2.0) dispatcher.

use std -> *
use json -> *
use http -> *

pub struct McpServerInfo {
    name: String,
    version: String,
    instructions: Option<String>,
}

pub struct McpToolAnnotations {
    read_only_hint: bool,
    destructive_hint: bool,
    idempotent_hint: bool,
    open_world_hint: bool,
}

pub fn McpToolAnnotations::read_only() -> McpToolAnnotations with {} {
    McpToolAnnotations {
        read_only_hint: true,
        destructive_hint: false,
        idempotent_hint: true,
        open_world_hint: false,
    }
}

pub struct McpToolDef {
    name: String,
    description: String,
    input_schema: Json,
    annotations: Option<McpToolAnnotations>,
}

pub struct McpToolResult {
    text: String,
    is_error: bool,
}

pub fn McpToolResult::ok(text: String) -> McpToolResult with {} {
    McpToolResult {
        text: text,
        is_error: false,
    }
}

pub fn McpToolResult::err(text: String) -> McpToolResult with {} {
    McpToolResult {
        text: text,
        is_error: true,
    }
}

fn jsonrpc_ok_response(id_val: Json, result_val: Json) -> Response {
    Response::json(
        200,
        json_obj([
            kv('jsonrpc', json_str('2.0')),
            kv('id', id_val),
            kv('result', result_val),
        ]),
    )
}

fn jsonrpc_error_response(id_val: Json, code: int, message: String) -> Response {
    Response::json(
        200,
        json_obj([
            kv('jsonrpc', json_str('2.0')),
            kv('id', id_val),
            kv(
                'error',
                json_obj([
                    kv('code', json_int(code)),
                    kv('message', json_str(message)),
                ]),
            ),
        ]),
    )
}

fn is_valid_jsonrpc_id(v: Json) -> bool {
    match v {
        Json::Null -> true,
        Json::Str(_) -> true,
        Json::Int(_) -> true,
        Json::Float(_) -> true,
        _ -> false,
    }
}

fn tool_def_to_json(t: McpToolDef) -> Json {
    let mut entries: Vec<Pair<String, Json>> = [
        kv('name', json_str(t.name)),
        kv('description', json_str(t.description)),
        kv('inputSchema', t.input_schema),
    ]
    match t.annotations {
        Some(ann) -> {
            entries = entries.push(
                kv(
                    'annotations',
                    json_obj([
                        kv('readOnlyHint', json_bool(ann.read_only_hint)),
                        kv('destructiveHint', json_bool(ann.destructive_hint)),
                        kv('idempotentHint', json_bool(ann.idempotent_hint)),
                        kv('openWorldHint', json_bool(ann.open_world_hint)),
                    ]),
                ),
            )
        },
        None -> (),
    }
    json_obj(entries)
}

pub fn handle_mcp_http<Caps: Capability>(
    req: Request,
    info: McpServerInfo,
    tools: Vec<McpToolDef>,
    call_tool: (String, Json, Request) -> Result<McpToolResult, String> with Caps,
) -> Response with Caps {
    if !req.method.eq(Method::Post) {
        let res405 = Response::json(
            405,
            json_obj([
                kv('ok', json_bool(false)),
                kv('error', json_str('method_not_allowed')),
                kv('allow', json_str('POST')),
            ]),
        )
        return Response::with_header(res405, 'allow', 'POST')
    }

    let root = match parse_json(req.body) {
        Ok(j) -> j,
        Err(msg) -> return jsonrpc_error_response(json_null(), -32700, 'Parse error: ' + msg),
    }

    let fields = match root {
        Json::Obj(m) -> m,
        _ -> return jsonrpc_error_response(
            json_null(),
            -32600,
            'Invalid Request: expected JSON-RPC 2.0 object',
        ),
    }

    let id_opt = fields.get('id')
    let safe_err_id = match id_opt {
        Some(v) -> if is_valid_jsonrpc_id(v) { v } else { json_null() },
        None -> json_null(),
    }

    match id_opt {
        Some(raw_id) -> {
            if !is_valid_jsonrpc_id(raw_id) {
                return jsonrpc_error_response(
                    json_null(),
                    -32600,
                    'Invalid Request: id must be string, number, or null',
                )
            }
        },
        None -> (),
    }

    let ver_ok = match fields.get('jsonrpc') {
        Some(Json::Str(v)) -> v == '2.0',
        _ -> false,
    }
    if !ver_ok {
        return jsonrpc_error_response(
            safe_err_id,
            -32600,
            'Invalid Request: jsonrpc version must be "2.0"',
        )
    }

    let method = match fields.get('method') {
        Some(Json::Str(m)) -> if m.len() > 0 {
            m
        } else {
            return jsonrpc_error_response(
                safe_err_id,
                -32600,
                'Invalid Request: method must not be empty',
            )
        },
        _ -> return jsonrpc_error_response(
            safe_err_id,
            -32600,
            'Invalid Request: missing string "method"',
        ),
    }

    // JSON-RPC notifications (no `id` member) such as `notifications/initialized` return 202 Accepted with empty body.
    let req_id = match id_opt {
        None -> return Response {
            status: 202,
            headers: [],
            body: '',
        },
        Some(id_v) -> id_v,
    }

    if method == 'initialize' {
        let mut init_fields: Vec<Pair<String, Json>> = [
            kv('protocolVersion', json_str('2025-06-18')),
            kv('capabilities', json_obj([kv('tools', json_obj([]))])),
            kv(
                'serverInfo',
                json_obj([
                    kv('name', json_str(info.name)),
                    kv('version', json_str(info.version)),
                ]),
            ),
        ]
        match info.instructions {
            Some(inst) -> {
                init_fields = init_fields.push(kv('instructions', json_str(inst)))
            },
            None -> (),
        }
        return jsonrpc_ok_response(req_id, json_obj(init_fields))
    }

    if method == 'notifications/initialized' || method == 'ping' {
        return jsonrpc_ok_response(req_id, json_obj([]))
    }

    if method == 'tools/list' {
        let tool_list_json = tools.map(tool_def_to_json)
        return jsonrpc_ok_response(req_id, json_obj([kv('tools', json_arr(tool_list_json))]))
    }

    if method == 'tools/call' {
        let params_map = match fields.get('params') {
            Some(Json::Obj(pm)) -> pm,
            _ -> return jsonrpc_error_response(
                req_id,
                -32602,
                'Invalid params: expected object for tools/call',
            ),
        }

        let tool_name = match params_map.get('name') {
            Some(Json::Str(tn)) -> if tn.len() > 0 {
                tn
            } else {
                return jsonrpc_error_response(
                    req_id,
                    -32602,
                    'Invalid params: tool name must be non-empty',
                )
            },
            _ -> return jsonrpc_error_response(
                req_id,
                -32602,
                'Invalid params: missing string "name"',
            ),
        }

        let known_tool = tools.some({ t -> t.name == tool_name })
        if !known_tool {
            return jsonrpc_error_response(
                req_id,
                -32602,
                `Invalid params: unknown tool '{tool_name}'`,
            )
        }

        let args_json = match params_map.get('arguments') {
            None -> json_obj([]),
            Some(Json::Null) -> json_obj([]),
            Some(Json::Obj(am)) -> Json::Obj(am),
            Some(_) -> return jsonrpc_error_response(
                req_id,
                -32602,
                'Invalid params: "arguments" must be a JSON object',
            ),
        }

        match call_tool(tool_name, args_json, req) {
            Err(param_err) -> jsonrpc_error_response(req_id, -32602, param_err),
            Ok(tool_res) -> jsonrpc_ok_response(
                req_id,
                json_obj([
                    kv(
                        'content',
                        json_arr([
                            json_obj([
                                kv('type', json_str('text')),
                                kv('text', json_str(tool_res.text)),
                            ]),
                        ]),
                    ),
                    kv('isError', json_bool(tool_res.is_error)),
                ]),
            ),
        }
    } else {
        jsonrpc_error_response(req_id, -32601, `Method not found: '{method}'`)
    }
}
