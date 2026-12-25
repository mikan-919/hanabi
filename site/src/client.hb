// Official `hanabi` Site Interactive Browser Islands (`site/src/client.hb`) — 100% Hibana.
// Hydrates:
//   1. `#island-copy-cmd`     (Specification command copy button)
//   2. `#island-home-counter` (Homepage quick Signal<int> counter)
//   3. `#island-rpc-lab`      (Playground live refinement pre-check + Edge `/api/validate-task` 200/400 inspector)
//   4. `#island-signal-lab`   (Playground Signal<T> step counter & v0.2.0 capability matrix filter)

use std -> *
use hanabi::jsx -> *
use hanabi::json -> *
use hanabi::schema -> { validation_error_to_json }
use hanabi::client -> *
use shared -> { validate_task_payload, validated_task_to_json }

fn render_copy_box(copied: bool) -> VNode {
    let label = if copied { 'Copied' } else { 'Copy' }
    let btn_cls = if copied { 'btn btn-sm btn-primary' } else { 'btn btn-sm' }
    let view = <div class='cmd-shell'>
        <div class='cmd-text'>
            <span class='cmd-prompt'>{txt('$')}</span>
            <span>{txt('hanabi new my-app && hanabi dev my-app')}</span>
        </div>
        <button type='button' class={btn_cls} onclick={on_click('copy_install')}>{txt(label)}</button>
    </div>
    view
}

fn render_home_counter(count: int) -> VNode {
    let view = <div class='btn-group'>
        <button type='button' class='btn btn-sm' onclick={on_click('dec')}>{txt('-1')}</button>
        <span class='status-tag tag-ok'>{txt(`Signal<int> = {count}`)}</span>
        <button type='button' class='btn btn-sm' onclick={on_click('inc')}>{txt('+1')}</button>
        <button type='button' class='btn btn-sm' onclick={on_click('burst')}>{txt('+10')}</button>
        <a href='/playground' class='btn btn-sm btn-primary'>{txt('Open Full RPC Lab ->')}</a>
    </div>
    view
}

fn build_candidate_json(title: String, prio_raw: String, tag: String) -> String {
    let prio_val = match prio_raw.trim().parse_int() {
        Ok(n) -> json_int(n),
        Err(_) -> json_str(prio_raw),
    }
    stringify(
        json_obj([
            kv('title', json_str(title)),
            kv('priority', prio_val),
            kv('tag', json_str(tag)),
        ]),
    )
}

fn render_rpc_lab(
    title: String,
    prio_str: String,
    tag: String,
    last_status: int,
    latency_txt: String,
    rpc_output: String,
) -> VNode {
    let raw_candidate = build_candidate_json(title, prio_str, tag)
    let client_precheck = match validate_task_payload(raw_candidate) {
        Ok(vt) -> Pair {
            first: true,
            second: `Client refine<T> pre-check: PASS ({vt.title}, priority={vt.priority})`,
        },
        Err(verr) -> Pair {
            first: false,
            second: 'Client refine<T> pre-check: ' + verr.to_string(),
        },
    }

    let pre_cls = if client_precheck.first { 'status-tag tag-ok' } else { 'status-tag tag-err' }
    let badge_cls = if last_status == 200 {
        'status-tag tag-ok'
    } else if last_status >= 400 {
        'status-tag tag-err'
    } else {
        'status-tag tag-idle'
    }
    let badge_txt = if last_status == 0 {
        'Edge RPC: Ready'
    } else if last_status == 200 {
        `Edge RPC: 200 OK ({latency_txt})`
    } else {
        `Edge RPC: {last_status} Bad Request ({latency_txt})`
    }

    let view = <div>
        <div class='field-row'>
            <label class='field-label'>
                <span>{txt('title: TaskTitle')}</span>
                <span>{txt('String[s -> 1 <= s.len() <= 80]')}</span>
            </label>
            <input class='input' name='title' value={title} oninput={on_input('set_title')} placeholder='Enter task title (1..80 chars)...' />
        </div>

        <div class='field-row'>
            <label class='field-label'>
                <span>{txt('priority: Priority')}</span>
                <span>{txt('int[p -> 1 <= p && p <= 5]')}</span>
            </label>
            <input class='input' name='priority' value={prio_str} oninput={on_input('set_prio')} placeholder='1..5 (try 99!)' />
        </div>

        <div class='field-row'>
            <label class='field-label'>
                <span>{txt('tag: String')}</span>
                <span>{txt('optional label')}</span>
            </label>
            <input class='input' name='tag' value={tag} oninput={on_input('set_tag')} placeholder='edge-rpc' />
        </div>

        <div class='field-row'>
            <span class={pre_cls}>{txt(client_precheck.second)}</span>
        </div>

        <div class='btn-group'>
            <button type='button' class='btn btn-sm btn-primary' onclick={on_click('send_current')}>{txt('POST /api/validate-task')}</button>
            <button type='button' class='btn btn-sm btn-danger' onclick={on_click('inject_invalid_99')}>{txt('Inject Invalid (priority: 99, title: "")')}</button>
            <button type='button' class='btn btn-sm' onclick={on_click('inject_valid_preset')}>{txt('Reset Valid Preset (P5)')}</button>
        </div>

        <div class='field-row'>
            <span class={badge_cls}>{txt(badge_txt)}</span>
        </div>

        <pre class='code-block'><code>{txt(rpc_output)}</code></pre>
    </div>
    view
}

struct FeatureRow {
    name: String,
    layer: String,
    guarantee: String,
}

fn catalog_rows() -> Vec<FeatureRow> {
    [
        FeatureRow { name: 'Atom Hygienic JSX & <>...</>', layer: 'Compile-Time', guarantee: 'Tag mismatch -> macro error' },
        FeatureRow { name: 'StatusCode = int[100..=599]', layer: 'Compile-Time', guarantee: 'Pure-Rust LIA proof' },
        FeatureRow { name: 'Client/Server Capability Firewall', layer: 'Compile-Time', guarantee: 'Blocks SqlDb/CryptoClock in Islands' },
        FeatureRow { name: 'SqlDb (Cloudflare D1 & node:sqlite)', layer: 'Server', guarantee: 'Unified query/execute/batch + HMR WAL' },
        FeatureRow { name: 'CryptoClock + Multi-Set-Cookie', layer: 'Server', guarantee: 'WebCrypto HMAC-SHA256 & constant-time XOR' },
        FeatureRow { name: 'OutboundHttp (OAuth2 + Timeout)', layer: 'Server', guarantee: 'Web fetch + AbortSignal.timeout(100..60000)' },
        FeatureRow { name: 'Agent Markdown Negotiation', layer: 'Agent', guarantee: 'Accept: text/markdown + x-markdown-tokens' },
        FeatureRow { name: 'Streamable HTTP MCP (2025-06-18)', layer: 'Agent', guarantee: 'Zero-SDK JSON-RPC 2.0 on POST /mcp' },
    ]
}

fn render_signal_lab(count: int, filter_layer: String, query: String) -> VNode {
    let q_low = query.trim()
    let rows = catalog_rows().filter({ r ->
            let layer_ok = filter_layer == 'All' || r.layer == filter_layer
        let q_ok = q_low.len() == 0 || r.name.contains(q_low) || r.guarantee.contains(q_low)
        layer_ok && q_ok
    })

    let cls_all = if filter_layer == 'All' { 'btn btn-sm btn-primary' } else { 'btn btn-sm' }
    let cls_ct = if filter_layer == 'Compile-Time' { 'btn btn-sm btn-primary' } else { 'btn btn-sm' }
    let cls_sv = if filter_layer == 'Server' { 'btn btn-sm btn-primary' } else { 'btn btn-sm' }
    let cls_ag = if filter_layer == 'Agent' { 'btn btn-sm btn-primary' } else { 'btn btn-sm' }

    let view = <div>
        <div class='btn-group'>
            <button type='button' class='btn btn-sm' onclick={on_click('c_dec')}>{txt('-1')}</button>
            <span class='status-tag tag-ok'>{txt(`HMR Signal<int> = {count}`)}</span>
            <button type='button' class='btn btn-sm' onclick={on_click('c_inc')}>{txt('+1')}</button>
            <button type='button' class='btn btn-sm' onclick={on_click('c_plus10')}>{txt('+10')}</button>
            <button type='button' class='btn btn-sm' onclick={on_click('c_reset')}>{txt('Reset')}</button>
        </div>

        <div class='field-row'>
            <input class='input' value={query} oninput={on_input('set_query')} placeholder='Filter v0.2.0 modules (e.g. SqlDb, D1, HMAC, MCP, markdown)...' />
        </div>

        <div class='btn-group'>
            <button type='button' class={cls_all} onclick={on_click('f_all')}>{txt('All')}</button>
            <button type='button' class={cls_ct} onclick={on_click('f_ct')}>{txt('Compile-Time')}</button>
            <button type='button' class={cls_sv} onclick={on_click('f_sv')}>{txt('Server')}</button>
            <button type='button' class={cls_ag} onclick={on_click('f_ag')}>{txt('Agent')}</button>
        </div>

        <ul class='feature-list'>
            {rows.map({ r ->
                let item = <li class='feature-item'>
                    <div>
                        <strong>{txt(r.name)}</strong>
                        <div><small>{txt(r.guarantee)}</small></div>
                    </div>
                    <span class='card-tag'>{txt(r.layer)}</span>
                </li>
                item
            }).frag()}
        </ul>
    </div>
    view
}

fn format_pretty_or_raw(raw: String) -> String {
    match parse_json(raw) {
        Ok(j) -> stringify_pretty(j),
        Err(_) -> raw,
    }
}

fn execute_rpc_validation(
    raw_json: String,
    last_status: Signal<int>,
    latency: Signal<String>,
    rpc_output: Signal<String>,
) with Fetch {
    match fetch_post_raw_json('/api/validate-task', raw_json) {
        Ok(res) -> {
            last_status.set(res.status)
            latency.set('live')
            rpc_output.set(format_pretty_or_raw(res.body))
        },
        Err(e) -> {
            last_status.set(500)
            latency.set('err')
            rpc_output.set('Network error: ' + e)
        },
    }
}

fn main() {
    mount_island('#island-copy-cmd', { ctx ->
            let copied = ctx.signal('copied', false)
        ctx.on('copy_install', { _ ->
                let _ = copy_to_clipboard('hanabi new my-app && hanabi dev my-app')
            copied.set(true)
        })
        { -> render_copy_box(copied.get()) }
    })

    mount_island('#island-home-counter', { ctx ->
            let count = ctx.signal('count', 1)
        ctx.on('dec', { _ -> count.update({ n -> n - 1 }) })
        ctx.on('inc', { _ -> count.update({ n -> n + 1 }) })
        ctx.on('burst', { _ -> count.update({ n -> n + 10 }) })
        { -> render_home_counter(count.get()) }
    })

    mount_island('#island-rpc-lab', { ctx ->
            let title = ctx.signal('title', 'Deploy hanabi v0.2.0 Worker + D1')
        let prio_str = ctx.signal('prio_str', '5')
        let tag = ctx.signal('tag', 'cloudflare-d1')
        let last_status = ctx.signal('last_status', 0)
        let latency = ctx.signal('latency', '0ms')
        let rpc_output = ctx.signal(
            'rpc_output',
            '// Click "POST /api/validate-task" or "Inject Invalid (priority: 99)"\n// to inspect the live Hibana RFC 8259 JSON + refine<T> response.',
        )

        ctx.on('set_title', { ev -> title.set(ev.value) })
        ctx.on('set_prio', { ev -> prio_str.set(ev.value) })
        ctx.on('set_tag', { ev -> tag.set(ev.value) })
        ctx.on('send_current', { _ ->
                let raw = build_candidate_json(title.get(), prio_str.get(), tag.get())
            execute_rpc_validation(raw, last_status, latency, rpc_output)
        })
        ctx.on('inject_invalid_99', { _ ->
                title.set('')
            prio_str.set('99')
            tag.set('adversarial-test')
            let raw = build_candidate_json('', '99', 'adversarial-test')
            execute_rpc_validation(raw, last_status, latency, rpc_output)
        })
        ctx.on('inject_valid_preset', { _ ->
                title.set('Verify zero-node_modules Worker + D1 + MCP')
            prio_str.set('5')
            tag.set('v0.2.0')
            let raw = build_candidate_json('Verify zero-node_modules Worker + D1 + MCP', '5', 'v0.2.0')
            execute_rpc_validation(raw, last_status, latency, rpc_output)
        })

        { ->
                render_rpc_lab(
                    title.get(),
                    prio_str.get(),
                    tag.get(),
                    last_status.get(),
                    latency.get(),
                    rpc_output.get(),
            )
        }
    })

    mount_island('#island-signal-lab', { ctx ->
            let count = ctx.signal('count', 42)
        let layer = ctx.signal('layer', 'All')
        let query = ctx.signal('query', '')

        ctx.on('c_dec', { _ -> count.update({ n -> n - 1 }) })
        ctx.on('c_inc', { _ -> count.update({ n -> n + 1 }) })
        ctx.on('c_plus10', { _ -> count.update({ n -> n + 10 }) })
        ctx.on('c_reset', { _ -> count.set(0) })
        ctx.on('set_query', { ev -> query.set(ev.value) })
        ctx.on('f_all', { _ -> layer.set('All') })
        ctx.on('f_ct', { _ -> layer.set('Compile-Time') })
        ctx.on('f_sv', { _ -> layer.set('Server') })
        ctx.on('f_ag', { _ -> layer.set('Agent') })

        { -> render_signal_lab(count.get(), layer.get(), query.get()) }
    })

    let _ = validated_task_to_json
    let _ = validation_error_to_json
}
