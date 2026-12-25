// Launchpad fullstack server written 100% in Hibana using `hanabi v0.2.0`.

use std -> *
use hanabi::jsx -> *
use hanabi::ssr -> *
use hanabi::json -> *
use hanabi::http -> *
use hanabi::router -> *
use shared -> { Priority, TaskRecord, TaskTitle, decode_task_input, task_to_json }

pub capability TaskRepo {
    fn list_all() -> Vec<TaskRecord> with {}
    fn create(title: TaskTitle, priority: Priority) -> TaskRecord with {}
}

pub enum LaunchpadRoute {
    Home,
    ListTasks,
    CreateTask,
}

pub fn launchpad_router() -> Router<LaunchpadRoute> with {} {
    Router::new<LaunchpadRoute>()
        .get('/', LaunchpadRoute::Home)
        .get('/api/tasks', LaunchpadRoute::ListTasks)
        .post('/api/tasks', LaunchpadRoute::CreateTask)
}

pub fn handle_launchpad(req: Request) -> Response with TaskRepo {
    launchpad_router().dispatch(req, { route, r ->
            match route {
                LaunchpadRoute::Home -> {
                    let tasks = TaskRepo::list_all()
                    let css = 'body{margin:0;font-family:Georgia,serif;background:#f6f4ef;color:#151514;padding:2.5rem;} .card{max-width:680px;margin:0 auto;background:#efeae0;border:1px solid #151514;border-radius:2px;padding:1.75rem;} .badge{color:#c43c29;font-family:monospace;font-size:0.82rem;font-weight:700;} ul{padding-left:1.25rem;} li{margin:0.4rem 0;}'
                    Response::document(
                        200,
                        DocumentMeta {
                            lang: 'en',
                            title: 'Launchpad · hanabi v0.2.0 example',
                            description: 'Zero-dependency fullstack task launchpad in Hibana',
                            head_extra: [],
                            scripts: ['/assets/client.mjs'],
                            inline_css: css,
                        },
                        <main class='card'>
                            <span class='badge'>{txt('hanabi v0.2.0 · Launchpad Example')}</span>
                            <h1>{txt('Refinement-Proved Mission Queue')}</h1>
                            <ul id='ssr-tasks'>
                                {tasks.map({ t ->
                                    <li data_priority={t.priority}>{txt(`${t.title} (P{t.priority})`)}</li>
                                }).frag()}
                            </ul>
                            <div id='island-launchpad'></div>
                        </main>,
                    )
                },
                LaunchpadRoute::ListTasks -> {
                    let tasks = TaskRepo::list_all()
                    Response::json(
                        200,
                        json_obj([
                            kv('ok', json_bool(true)),
                            kv('tasks', json_arr(tasks.map(task_to_json))),
                        ]),
                    )
                },
                LaunchpadRoute::CreateTask -> match decode_task_input(r.body) {
                    Err(verr) -> Response::bad_request_validation(verr),
                    Ok(inp) -> {
                        let created = TaskRepo::create(inp.title, inp.priority)
                        Response::json(
                            201,
                            json_obj([
                                kv('ok', json_bool(true)),
                                kv('task', task_to_json(created)),
                            ]),
                        )
                    },
                },
        }
    })
}

fn main() {
    let mem_tasks = Ref::new([
        TaskRecord { id: 1, title: 'Prove HTTP StatusCode 100..=599', priority: 5 },
        TaskRecord { id: 2, title: 'Ship zero-node_modules Worker bundle', priority: 4 },
    ])
    serve_pure({ req ->
            with TaskRepo {
                list_all() -> mem_tasks.get(),
                create(title, prio) -> {
                    let cur = mem_tasks.get()
                    let rec = TaskRecord {
                        id: cur.len() + 1,
                        title: title,
                        priority: prio,
                    }
                    mem_tasks.set(cur.push(rec))
                    rec
                },
        } in {
            handle_launchpad(req)
        }
    })
}
