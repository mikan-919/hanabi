// Launchpad client Island with Signal<T> state & colorless async Fetch RPC.

use std -> *
use hanabi::jsx -> *
use hanabi::json -> *
use hanabi::client -> *

fn render_launchpad_island(title: String, prio: int, status: String) -> VNode {
    let view = <section class='launchpad_island'>
        <div>
            <input value={title} oninput={on_input('set_title')} placeholder='Mission title...' />
            <button type='button' onclick={on_click('dec_p')}>{txt('Dec')}</button>
            <span>{txt(`Priority: {prio}`)}</span>
            <button type='button' onclick={on_click('inc_p')}>{txt('Inc')}</button>
            <button type='button' onclick={on_click('submit_task')}>{txt('Launch Task')}</button>
        </div>
        <pre>{txt(status)}</pre>
    </section>
    view
}

fn main() {
    mount_island('#island-launchpad', { ctx ->
            let title = ctx.signal('title', 'Test Edge RPC')
        let priority = ctx.signal('priority', 3)
        let status_msg = ctx.signal('status_msg', 'Ready')

        ctx.on('set_title', { ev -> title.set(ev.value) })
        ctx.on('inc_p', { _ -> priority.update({ p -> p + 1 }) })
        ctx.on('dec_p', { _ -> priority.update({ p -> p - 1 }) })
        ctx.on('submit_task', { _ ->
                let payload = json_obj([
                    kv('title', json_str(title.get())),
                    kv('priority', json_int(priority.get())),
            ])
            match fetch_post_json('/api/tasks', payload) {
                Ok(res) -> status_msg.set(`HTTP {res.status}: {res.body}`),
                Err(e) -> status_msg.set('Network error: ' + e),
            }
        })

        { -> render_launchpad_island(title.get(), priority.get(), status_msg.get()) }
    })
}
