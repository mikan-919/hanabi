// Shared refinement-typed domain schema between Launchpad server & browser Island.

use std -> *
use hanabi::json -> *
use hanabi::schema -> *

pub type TaskTitle = String[s -> s.len() >= 1 && s.len() <= 80]
pub type Priority = int[p -> 1 <= p && p <= 5]

pub struct TaskInput {
    title: TaskTitle,
    priority: Priority,
}

pub struct TaskRecord {
    id: int,
    title: String,
    priority: int,
}

pub fn decode_task_input(raw_body: String) -> Result<TaskInput, ValidationError> with {} {
    let obj = decode_json_body(raw_body)?
    let mut errs: Vec<ValidationError> = []
    let title_res: Result<TaskTitle, ValidationError> = match req_str(obj, 'title') {
        Err(e) -> {
            errs = errs.push(e)
            Err(e)
        },
        Ok(raw_t) -> match check_refined<TaskTitle>('title', refine<TaskTitle>(raw_t.trim()), '1 <= title.len() <= 80') {
            Ok(t) -> Ok(t),
            Err(e) -> {
                errs = errs.push(e)
                Err(e)
            },
        },
    }

    let prio_res: Result<Priority, ValidationError> = match req_int(obj, 'priority') {
        Err(e) -> {
            errs = errs.push(e)
            Err(e)
        },
        Ok(raw_p) -> match check_refined<Priority>('priority', refine<Priority>(raw_p), '1 <= priority <= 5') {
            Ok(p) -> Ok(p),
            Err(e) -> {
                errs = errs.push(e)
                Err(e)
            },
        },
    }

    if errs.len() > 0 {
        return Err(merge_errors(errs))
    }

    Ok(TaskInput {
        title: title_res?,
        priority: prio_res?,
    })
}

pub fn task_to_json(t: TaskRecord) -> Json with {} {
    json_obj([
        kv('id', json_int(t.id)),
        kv('title', json_str(t.title)),
        kv('priority', json_int(t.priority)),
    ])
}
