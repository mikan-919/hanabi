// hanabi::db — Unified zero-dependency SQL capability (`SqlDb`) backed seamlessly by
// Cloudflare D1 (`env.DB`) at the edge and Node.js 24 built-in `node:sqlite` (`DatabaseSync`) locally.

use std -> *

pub enum SqlValue {
    Null,
    Int(v: int),
    Float(v: float),
    Text(v: String),
}

impl Eq for SqlValue {
    fn eq(self, other: SqlValue) -> bool {
        match self {
            SqlValue::Null -> match other {
                SqlValue::Null -> true,
                _ -> false,
            },
            SqlValue::Int(a) -> match other {
                SqlValue::Int(b) -> a == b,
                _ -> false,
            },
            SqlValue::Float(a) -> match other {
                SqlValue::Float(b) -> a == b,
                _ -> false,
            },
            SqlValue::Text(a) -> match other {
                SqlValue::Text(b) -> a == b,
                _ -> false,
            },
        }
    }
}

impl Display for SqlValue {
    fn to_string(self) -> String {
        match self {
            SqlValue::Null -> 'NULL',
            SqlValue::Int(v) -> v.to_string(),
            SqlValue::Float(v) -> v.to_string(),
            SqlValue::Text(v) -> v,
        }
    }
}

pub struct SqlRow {
    columns: Map<String, SqlValue>,
}

pub fn SqlRow::get(row: SqlRow, col: String) -> Option<SqlValue> with {} {
    row.columns.get(col)
}

pub fn SqlRow::get_str(row: SqlRow, col: String) -> Option<String> with {} {
    match row.columns.get(col) {
        Some(SqlValue::Text(s)) -> Some(s),
        _ -> None,
    }
}

pub fn SqlRow::get_int(row: SqlRow, col: String) -> Option<int> with {} {
    match row.columns.get(col) {
        Some(SqlValue::Int(n)) -> Some(n),
        _ -> None,
    }
}

pub fn SqlRow::get_float(row: SqlRow, col: String) -> Option<float> with {} {
    match row.columns.get(col) {
        Some(SqlValue::Float(x)) -> Some(x),
        Some(SqlValue::Int(n)) -> Some(n.to_float()),
        _ -> None,
    }
}

pub fn SqlRow::get_bool(row: SqlRow, col: String) -> Option<bool> with {} {
    match row.columns.get(col) {
        Some(SqlValue::Int(n)) -> if n == 0 {
            Some(false)
        } else if n == 1 {
            Some(true)
        } else {
            None
        },
        _ -> None,
    }
}

pub struct SqlExecMeta {
    changes: int,
    last_row_id: int,
}

impl Eq for SqlExecMeta {
    fn eq(self, other: SqlExecMeta) -> bool {
        self.changes == other.changes && self.last_row_id == other.last_row_id
    }
}

pub struct SqlStmt {
    sql: String,
    params: Vec<SqlValue>,
}

pub fn sql_stmt(sql: String, params: Vec<SqlValue>) -> SqlStmt with {} {
    SqlStmt {
        sql: sql,
        params: params,
    }
}

pub capability SqlDb {
    fn query(sql: String, params: Vec<SqlValue>) -> Result<Vec<SqlRow>, String> with Async
    fn execute(sql: String, params: Vec<SqlValue>) -> Result<SqlExecMeta, String> with Async
    fn batch(stmts: Vec<SqlStmt>) -> Result<Vec<SqlExecMeta>, String> with Async
}

pub fn sql_null() -> SqlValue with {} {
    SqlValue::Null
}

pub fn sql_int(n: int) -> SqlValue with {} {
    SqlValue::Int(n)
}

pub fn sql_float(x: float) -> SqlValue with {} {
    SqlValue::Float(x)
}

pub fn sql_bool(b: bool) -> SqlValue with {} {
    SqlValue::Int(if b { 1 } else { 0 })
}

pub fn sql_text(s: String) -> SqlValue with {} {
    SqlValue::Text(s)
}

pub fn sql_opt_text(opt: Option<String>) -> SqlValue with {} {
    match opt {
        Some(s) -> SqlValue::Text(s),
        None -> SqlValue::Null,
    }
}

pub fn sql_opt_int(opt: Option<int>) -> SqlValue with {} {
    match opt {
        Some(n) -> SqlValue::Int(n),
        None -> SqlValue::Null,
    }
}

pub fn sql_query_one(
    sql: String,
    params: Vec<SqlValue>,
) -> Result<Option<SqlRow>, String> with SqlDb, Async {
    let rows = SqlDb::query(sql, params)?
    Ok(rows.first())
}

// Host FFI structs (pure struct/Vec layout for clean JS marshaling)
struct RawSqlVal {
    tag: int,
    int_val: int,
    float_val: float,
    text_val: String,
}

struct RawSqlCell {
    name: String,
    val: RawSqlVal,
}

struct RawSqlRow {
    cells: Vec<RawSqlCell>,
}

struct RawSqlStmt {
    sql: String,
    params: Vec<RawSqlVal>,
}

struct RawSqlQueryRes {
    ok: bool,
    rows: Vec<RawSqlRow>,
    error: String,
}

struct RawSqlExecRes {
    ok: bool,
    changes: int,
    last_row_id: int,
    error: String,
}

struct RawSqlBatchRes {
    ok: bool,
    metas: Vec<SqlExecMeta>,
    error: String,
}

extern '' {
    fn __hanabi_cap_sql_query(sql: String, params: Vec<RawSqlVal>) -> RawSqlQueryRes with Async
    fn __hanabi_cap_sql_execute(sql: String, params: Vec<RawSqlVal>) -> RawSqlExecRes with Async
    fn __hanabi_cap_sql_batch(stmts: Vec<RawSqlStmt>) -> RawSqlBatchRes with Async
}

fn to_raw_sql_val(v: SqlValue) -> RawSqlVal {
    match v {
        SqlValue::Null -> RawSqlVal { tag: 0, int_val: 0, float_val: 0.0, text_val: '' },
        SqlValue::Int(n) -> RawSqlVal { tag: 1, int_val: n, float_val: 0.0, text_val: '' },
        SqlValue::Float(x) -> RawSqlVal { tag: 2, int_val: 0, float_val: x, text_val: '' },
        SqlValue::Text(s) -> RawSqlVal { tag: 3, int_val: 0, float_val: 0.0, text_val: s },
    }
}

fn from_raw_sql_val(r: RawSqlVal) -> SqlValue {
    if r.tag == 0 {
        SqlValue::Null
    } else if r.tag == 1 {
        SqlValue::Int(r.int_val)
    } else if r.tag == 2 {
        SqlValue::Float(r.float_val)
    } else {
        SqlValue::Text(r.text_val)
    }
}

fn from_raw_sql_row(r: RawSqlRow) -> SqlRow {
    let mut cols = Map::empty<String, SqlValue>()
    for i in 0..r.cells.len() {
        let cell = r.cells[i]
        cols = cols.insert(cell.name, from_raw_sql_val(cell.val))
    }
    SqlRow { columns: cols }
}

pub fn host_sql_query(sql: String, params: Vec<SqlValue>) -> Result<Vec<SqlRow>, String> with Async {
    let raw_params = params.map(to_raw_sql_val)
    let res = __hanabi_cap_sql_query(sql, raw_params)
    if !res.ok {
        return Err(res.error)
    }
    Ok(res.rows.map(from_raw_sql_row))
}

pub fn host_sql_execute(sql: String, params: Vec<SqlValue>) -> Result<SqlExecMeta, String> with Async {
    let raw_params = params.map(to_raw_sql_val)
    let res = __hanabi_cap_sql_execute(sql, raw_params)
    if !res.ok {
        return Err(res.error)
    }
    Ok(SqlExecMeta {
        changes: res.changes,
        last_row_id: res.last_row_id,
    })
}

pub fn host_sql_batch(stmts: Vec<SqlStmt>) -> Result<Vec<SqlExecMeta>, String> with Async {
    let raw_stmts = stmts.map({ s ->
            RawSqlStmt {
                sql: s.sql,
                params: s.params.map(to_raw_sql_val),
        }
    })
    let res = __hanabi_cap_sql_batch(raw_stmts)
    if !res.ok {
        return Err(res.error)
    }
    Ok(res.metas)
}
