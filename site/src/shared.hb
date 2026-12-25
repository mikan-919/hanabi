// Shared refinement-typed RPC schema used identically by both the Cloudflare Edge Worker (`server.hb`)
// and the browser client Island (`client.hb`).

use std -> *
use hanabi::json -> *
use hanabi::schema -> *

pub type TaskTitle = String[s -> s.len() >= 1 && s.len() <= 80]
pub type Priority = int[p -> 1 <= p && p <= 5]

pub struct ValidatedTask {
    title: TaskTitle,
    priority: Priority,
    tag: String,
}

pub fn validate_task_payload(raw_body: String) -> Result<ValidatedTask, ValidationError> with {} {
    let obj = decode_json_body(raw_body)?
    let mut errs: Vec<ValidationError> = []

    let title_res: Result<TaskTitle, ValidationError> = match req_str(obj, 'title') {
        Err(e) -> {
            errs = errs.push(e)
            Err(e)
        },
        Ok(raw_title) -> {
            let trimmed = raw_title.trim()
            match check_refined<TaskTitle>(
                'title',
                refine<TaskTitle>(trimmed),
                '1 <= title.len() <= 80',
            ) {
                Ok(t) -> Ok(t),
                Err(e) -> {
                    errs = errs.push(e)
                    Err(e)
                },
            }
        },
    }

    let prio_res: Result<Priority, ValidationError> = match req_int(obj, 'priority') {
        Err(e) -> {
            errs = errs.push(e)
            Err(e)
        },
        Ok(raw_p) -> match check_refined<Priority>(
            'priority',
            refine<Priority>(raw_p),
            '1 <= priority <= 5',
        ) {
            Ok(p) -> Ok(p),
            Err(e) -> {
                errs = errs.push(e)
                Err(e)
            },
        },
    }

    let tag_res: Result<String, ValidationError> = match opt_str(obj, 'tag', 'edge-rpc') {
        Ok(tg) -> Ok(if tg.trim().len() == 0 { 'edge-rpc' } else { tg.trim() }),
        Err(e) -> {
            errs = errs.push(e)
            Err(e)
        },
    }

    if errs.len() > 0 {
        return Err(merge_errors(errs))
    }

    Ok(ValidatedTask {
        title: title_res?,
        priority: prio_res?,
        tag: tag_res?,
    })
}

pub fn validated_task_to_json(task: ValidatedTask) -> Json with {} {
    let prio_int: int = task.priority
    let title_str: String = task.title
    json_obj([
        kv('title', json_str(title_str)),
        kv('priority', json_int(prio_int)),
        kv('tag', json_str(task.tag)),
    ])
}
