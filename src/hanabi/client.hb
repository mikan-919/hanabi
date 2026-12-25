// hanabi::client — Stateful HMR Signal<T>, pure Hibana Island reconciler, Colorless Async Fetch, and compile-time capability isolation.

use std -> *
use jsx -> *
use ssr -> *
use json -> *
use http -> { RawHeader }
use vdom -> *

pub trait StateCodec {
    fn encode_state(self) -> String with {}
    fn decode_state(self, raw: String) -> Self with {}
}

impl StateCodec for int {
    fn encode_state(self) -> String {
        self.to_string()
    }
    fn decode_state(self, raw: String) -> int {
        raw.parse_int().unwrap_or(self)
    }
}

impl StateCodec for float {
    fn encode_state(self) -> String {
        self.to_string()
    }
    fn decode_state(self, raw: String) -> float {
        raw.parse_float().unwrap_or(self)
    }
}

impl StateCodec for bool {
    fn encode_state(self) -> String {
        if self { 'true' } else { 'false' }
    }
    fn decode_state(self, raw: String) -> bool {
        if raw == 'true' {
            true
        } else if raw == 'false' {
            false
        } else {
            self
        }
    }
}

impl StateCodec for String {
    fn encode_state(self) -> String {
        self
    }
    fn decode_state(self, raw: String) -> String {
        raw
    }
}

impl StateCodec for Json {
    fn encode_state(self) -> String {
        stringify(self)
    }
    fn decode_state(self, raw: String) -> Json {
        parse_json(raw).unwrap_or(self)
    }
}

pub struct Signal<T> {
    key: String,
    cell: Ref<T>,
    persist_and_rerender: (T) -> unit with {},
}

pub fn Signal::get<T>(sig: Signal<T>) -> T with {} {
    sig.cell.get()
}

pub fn Signal::set<T>(sig: Signal<T>, next: T) with {} {
    sig.cell.set(next)
    let notify = sig.persist_and_rerender
    notify(next)
}

pub fn Signal::update<T>(sig: Signal<T>, f: (T) -> T with {}) with {} {
    let next = f(sig.cell.get())
    Signal::set(sig, next)
}

pub struct DomEventPayload {
    handler_id: String,
    value: String,
    checked: bool,
    key: String,
}

pub struct FetchResponse {
    status: int,
    ok: bool,
    body: String,
}

pub capability Fetch {
    fn request(method: String, url: String, headers: Vec<RawHeader>, body: String) -> Result<FetchResponse, String> with {}
    fn copy_clipboard(text: String) -> bool with {}
}

pub fn fetch_get(url: String) -> Result<FetchResponse, String> with Fetch {
    Fetch::request('GET', url, [], '')
}

pub fn fetch_post_json(url: String, payload: Json) -> Result<FetchResponse, String> with Fetch {
    Fetch::request(
        'POST',
        url,
        [RawHeader { name: 'content-type', value: 'application/json' }],
        stringify(payload),
    )
}

pub fn fetch_post_raw_json(url: String, raw_json: String) -> Result<FetchResponse, String> with Fetch {
    Fetch::request(
        'POST',
        url,
        [RawHeader { name: 'content-type', value: 'application/json' }],
        raw_json,
    )
}

pub fn copy_to_clipboard(text: String) -> bool with Fetch {
    Fetch::copy_clipboard(text)
}

extern '' {
    fn __hanabi_hmr_has(key: String) -> bool with {}
    fn __hanabi_hmr_get(key: String) -> String with {}
    fn __hanabi_hmr_set(key: String, val: String) with {}
    fn __hanabi_dom_mount_html(selector: String, html: String) with {}
    fn __hanabi_dom_apply_patches(selector: String, patches: Vec<RawDomPatch>) with {}
    fn __hanabi_dom_bind_dispatcher(selector: String, dispatch: (DomEventPayload) -> unit with Async) with {}
    fn __hanabi_browser_fetch(method: String, url: String, headers: Vec<RawHeader>, body: String) -> FetchResponse with Async
    fn __hanabi_clipboard_write(text: String) -> bool with Async
}

pub struct IslandContext {
    scope: String,
    load_state: (String) -> Option<String> with {},
    save_state: (String, String) -> unit with {},
    rerender_hook: Ref<() -> unit with {}>,
    handlers: Ref<Map<String, (DomEventPayload) -> unit with Fetch, Async>>,
}

pub fn use_signal<T: StateCodec>(ctx: IslandContext, key: String, init: T) -> Signal<T> with {} {
    let full_key = ctx.scope + '::' + key
    let loader = ctx.load_state
    let saver = ctx.save_state
    let initial = match loader(full_key) {
        Some(raw) -> init.decode_state(raw),
        None -> {
            saver(full_key, init.encode_state())
            init
        },
    }
    let cell = Ref::new(initial)
    let rerender_ref = ctx.rerender_hook
    Signal {
        key: full_key,
        cell: cell,
        persist_and_rerender: { val ->
                saver(full_key, val.encode_state())
            let trigger = rerender_ref.get()
            trigger()
        },
    }
}

pub fn IslandContext::signal<T: StateCodec>(ctx: IslandContext, key: String, init: T) -> Signal<T> with {} {
    use_signal(ctx, key, init)
}

pub fn IslandContext::on(
    ctx: IslandContext,
    handler_id: String,
    callback: (DomEventPayload) -> unit with Fetch, Async,
) with {} {
    ctx.handlers.set(ctx.handlers.get().insert(handler_id, callback))
}

// Browser mount entrypoint: ONLY provides `Fetch` and `Async` to Island handlers.
// Any accidental usage of a server-only capability (e.g. `Fs`, `Db`, `ServerSecret`) inside
// `setup` or its event handlers fails static effect checking at compile time!
pub fn mount_island(
    selector: String,
    setup: (IslandContext) -> (() -> VNode with {}) with {},
) with {} {
    let rerender_hook: Ref<() -> unit with {}> = Ref::new({ -> () })
    let handlers_ref: Ref<Map<String, (DomEventPayload) -> unit with Fetch, Async>> =
        Ref::new(Map::empty<String, (DomEventPayload) -> unit with Fetch, Async>())

    let ctx = IslandContext {
        scope: selector,
        load_state: { k ->
                if __hanabi_hmr_has(k) {
                    Some(__hanabi_hmr_get(k))
            } else {
                None
            }
        },
        save_state: { k, v -> __hanabi_hmr_set(k, v) },
        rerender_hook: rerender_hook,
        handlers: handlers_ref,
    }

    let render_fn = setup(ctx)
    let initial_vnode = render_fn()
    let prev_vnode_ref = Ref::new(initial_vnode)

    __hanabi_dom_mount_html(selector, render_to_html(initial_vnode))

    rerender_hook.set({ ->
            let next_vnode = render_fn()
        let patches = diff_vnodes(prev_vnode_ref.get(), next_vnode)
        prev_vnode_ref.set(next_vnode)
        if patches.len() > 0 {
            __hanabi_dom_apply_patches(selector, patches.map(patch_to_raw))
        }
    })

    let dispatcher: (DomEventPayload) -> unit with Async = { ev ->
            match handlers_ref.get().get(ev.handler_id) {
                None -> (),
                Some(cb) -> {
                    with Fetch {
                        request(method, url, headers, body) -> {
                            Ok(__hanabi_browser_fetch(method, url, headers, body))
                        },
                        copy_clipboard(text) -> __hanabi_clipboard_write(text),
                    } in {
                        cb(ev)
                    }
                },
        }
    }
    __hanabi_dom_bind_dispatcher(selector, dispatcher)
}

// Zero-browser, 0ms headless Island simulator for `hibana test` (supports HMR state store carry-over & mock Fetch!).
pub struct HeadlessIsland {
    store: Ref<Map<String, String>>,
    current_vnode: Ref<VNode>,
    patch_log: Ref<Vec<DomPatch>>,
    handlers: Ref<Map<String, (DomEventPayload) -> unit with Fetch, Async>>,
}

pub fn mount_headless_island(
    scope: String,
    shared_hmr_store: Ref<Map<String, String>>,
    setup: (IslandContext) -> (() -> VNode with {}) with {},
) -> HeadlessIsland with {} {
    let rerender_hook: Ref<() -> unit with {}> = Ref::new({ -> () })
    let handlers_ref: Ref<Map<String, (DomEventPayload) -> unit with Fetch, Async>> =
        Ref::new(Map::empty<String, (DomEventPayload) -> unit with Fetch, Async>())
    let patch_log: Ref<Vec<DomPatch>> = Ref::new([])

    let ctx = IslandContext {
        scope: scope,
        load_state: { k -> shared_hmr_store.get().get(k) },
        save_state: { k, v -> shared_hmr_store.set(shared_hmr_store.get().insert(k, v)) },
        rerender_hook: rerender_hook,
        handlers: handlers_ref,
    }

    let render_fn = setup(ctx)
    let first_tree = render_fn()
    let current_ref = Ref::new(first_tree)

    rerender_hook.set({ ->
            let next_tree = render_fn()
        let patches = diff_vnodes(current_ref.get(), next_tree)
        current_ref.set(next_tree)
        let mut log = patch_log.get()
        for i in 0..patches.len() {
            log = log.push(patches[i])
        }
        patch_log.set(log)
    })

    HeadlessIsland {
        store: shared_hmr_store,
        current_vnode: current_ref,
        patch_log: patch_log,
        handlers: handlers_ref,
    }
}

pub fn HeadlessIsland::html(island: HeadlessIsland) -> String with {} {
    render_to_html(island.current_vnode.get())
}

pub fn HeadlessIsland::patches(island: HeadlessIsland) -> Vec<DomPatch> with {} {
    island.patch_log.get()
}

pub fn HeadlessIsland::dispatch(
    island: HeadlessIsland,
    ev: DomEventPayload,
) with Fetch, Async {
    match island.handlers.get().get(ev.handler_id) {
        Some(cb) -> cb(ev),
        None -> (),
    }
}
