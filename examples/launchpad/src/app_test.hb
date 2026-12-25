// Zero-port 0ms fullstack E2E tests for examples/launchpad.

use std -> *
use hanabi::json -> *
use hanabi::http -> *
use shared -> { TaskRecord }
use server -> { TaskRepo, handle_launchpad }

test 'Launchpad SSR and refinement-proved task creation RPC (201 & 400)' {
    let store: Ref<Vec<TaskRecord>> = Ref::new([
        TaskRecord { id: 1, title: 'Bootstrap Hibana', priority: 5 },
    ])

    with TaskRepo {
        list_all() -> store.get(),
        create(t, p) -> {
            let rec = TaskRecord { id: store.get().len() + 1, title: t, priority: p }
            store.set(store.get().push(rec))
            rec
        },
    } in {
        let home = handle_launchpad(Request::get('/'))
        assert_eq(home.status, 200)
        assert(home.body.contains('Bootstrap Hibana (P5)'))

        let created = handle_launchpad(Request::post_json(
            '/api/tasks',
            '{"title":"Deploy Worker","priority":4}',
        ))
        assert_eq(created.status, 201)

        let bad = handle_launchpad(Request::post_json(
            '/api/tasks',
            '{"title":"","priority":99}',
        ))
        assert_eq(bad.status, 400)
        let bad_obj = Json::parse(bad.body).unwrap()
        let issues = as_arr(get_field(bad_obj, 'issues').unwrap()).unwrap()
        assert_eq(issues.len(), 2)
    }
}
