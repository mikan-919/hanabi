// hanabi::schema — Refinement-connected JSON decoder & structured 400 Bad Request boundary.

use std -> *
use json -> *

pub struct FieldIssue {
    field: String,
    reason: String,
}

impl Eq for FieldIssue {
    fn eq(self, other: FieldIssue) -> bool {
        self.field == other.field && self.reason == other.reason
    }
}

impl Display for FieldIssue {
    fn to_string(self) -> String {
        self.field + ': ' + self.reason
    }
}

pub struct ValidationError {
    message: String,
    issues: Vec<FieldIssue>,
}

impl Eq for ValidationError {
    fn eq(self, other: ValidationError) -> bool {
        self.message == other.message && self.issues.eq(other.issues)
    }
}

impl Display for ValidationError {
    fn to_string(self) -> String {
        let detail = self.issues.map({ x -> x.to_string() }).join_str('; ')
        self.message + ' (' + detail + ')'
    }
}

pub fn field_err(field: String, reason: String) -> ValidationError with {} {
    ValidationError {
        message: `Validation failed for '{field}'`,
        issues: [FieldIssue { field: field, reason: reason }],
    }
}

pub fn merge_errors(errs: Vec<ValidationError>) -> ValidationError with {} {
    let mut all_issues: Vec<FieldIssue> = []
    for i in 0..errs.len() {
        let e = errs[i]
        for j in 0..e.issues.len() {
            all_issues = all_issues.push(e.issues[j])
        }
    }
    let msg = if all_issues.len() == 1 {
        `Validation failed for '{all_issues[0].field}'`
    } else {
        `Validation failed with {all_issues.len()} field issue(s)`
    }
    ValidationError {
        message: msg,
        issues: all_issues,
    }
}

pub fn validation_error_to_json(err: ValidationError) -> Json with {} {
    let issue_objs = err.issues.map({ iss ->
            json_obj([
                kv('field', json_str(iss.field)),
                kv('reason', json_str(iss.reason)),
        ])
    })
    json_obj([
        kv('ok', json_bool(false)),
        kv('error', json_str('validation_failed')),
        kv('message', json_str(err.message)),
        kv('issues', json_arr(issue_objs)),
    ])
}

pub fn decode_json_body(raw: String) -> Result<Json, ValidationError> with {} {
    match parse_json(raw) {
        Ok(v) -> match v {
            Json::Obj(_) -> Ok(v),
            _ -> Err(field_err('$body', 'request body must be a JSON object')),
        },
        Err(msg) -> Err(field_err('$body', msg)),
    }
}

pub fn req_str(obj: Json, field: String) -> Result<String, ValidationError> with {} {
    match get_field(obj, field) {
        None -> Err(field_err(field, 'required string field is missing')),
        Some(v) -> match as_str(v) {
            Some(s) -> Ok(s),
            None -> Err(field_err(field, 'expected string value')),
        },
    }
}

pub fn opt_str(obj: Json, field: String, default_val: String) -> Result<String, ValidationError> with {} {
    match get_field(obj, field) {
        None -> Ok(default_val),
        Some(v) -> match v {
            Json::Null -> Ok(default_val),
            Json::Str(s) -> Ok(s),
            _ -> Err(field_err(field, 'expected string or null')),
        },
    }
}

pub fn req_int(obj: Json, field: String) -> Result<int, ValidationError> with {} {
    match get_field(obj, field) {
        None -> Err(field_err(field, 'required integer field is missing')),
        Some(v) -> match as_int(v) {
            Some(n) -> Ok(n),
            None -> Err(field_err(field, 'expected integer value')),
        },
    }
}

pub fn opt_int(obj: Json, field: String, default_val: int) -> Result<int, ValidationError> with {} {
    match get_field(obj, field) {
        None -> Ok(default_val),
        Some(v) -> match v {
            Json::Null -> Ok(default_val),
            Json::Int(n) -> Ok(n),
            _ -> Err(field_err(field, 'expected integer or null')),
        },
    }
}

pub fn req_bool(obj: Json, field: String) -> Result<bool, ValidationError> with {} {
    match get_field(obj, field) {
        None -> Err(field_err(field, 'required boolean field is missing')),
        Some(v) -> match as_bool(v) {
            Some(b) -> Ok(b),
            None -> Err(field_err(field, 'expected boolean value')),
        },
    }
}

pub fn check_refined<T>(field: String, refined_res: Result<T, String>, constraint_desc: String) -> Result<T, ValidationError> with {} {
    match refined_res {
        Ok(val) -> Ok(val),
        Err(detail) -> Err(field_err(field, `refinement constraint violated ({constraint_desc}): {detail}`)),
    }
}
