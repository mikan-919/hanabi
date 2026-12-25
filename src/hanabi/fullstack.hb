// hanabi::fullstack — Ergonomic production/dev entrypoint wiring default host adapters
// for SqlDb, OutboundHttp, CryptoClock, and WorkerEnv while keeping handlers 0ms-mockable in `hibana test`.

use std -> *
use http -> { Request, Response, serve_async }
use env -> { WorkerEnv, host_worker_env_get }
use crypto -> {
    CryptoClock,
    host_hmac_sha256_hex,
    host_now_unix_ms,
    host_random_hex,
    host_sha256_hex,
}
use fetch_out -> { OutboundHttp, host_outbound_send }
use db -> { SqlDb, host_sql_batch, host_sql_execute, host_sql_query }

pub fn serve_fullstack(
    handler: (Request) -> Response with SqlDb, OutboundHttp, CryptoClock, WorkerEnv, Async,
) with {} {
    serve_async({ req ->
            with
        SqlDb {
            query(sql, params) -> host_sql_query(sql, params),
            execute(sql, params) -> host_sql_execute(sql, params),
            batch(stmts) -> host_sql_batch(stmts),
        },
        OutboundHttp {
            send(out_req) -> host_outbound_send(out_req),
        },
        CryptoClock {
            now_unix_ms() -> host_now_unix_ms(),
            random_hex(bytes) -> host_random_hex(bytes),
            sha256_hex(data) -> host_sha256_hex(data),
            hmac_sha256_hex(secret, message) -> host_hmac_sha256_hex(secret, message),
        },
        WorkerEnv {
            get(key) -> host_worker_env_get(key),
        }
        in {
            handler(req)
        }
    })
}
