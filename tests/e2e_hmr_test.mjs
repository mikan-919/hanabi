#!/usr/bin/env node
// Real-process fullstack HTTP, SSE HMR, compile-error overlay, DOM patching,
// Node 24 `node:sqlite` + HMR DB persistence + batch rollback, WebCrypto HMAC + multi-Set-Cookie,
// OutboundHttp OAuth2, AsyncLocalStorage concurrency isolation, Cloudflare Workers + D1 + Markdown + MCP bundle,
// and `hanabi new` E2E verification suite for `hanabi v0.2.1`.

import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import http from "node:http";
import { DatabaseSync } from "node:sqlite";
import { spawn, execFileSync } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..");
const HIBANA_BIN = process.env.HIBANA_BIN || (fs.existsSync(path.join(os.homedir(), ".local/bin/hibana"))
  ? path.join(os.homedir(), ".local/bin/hibana")
  : "hibana");
const HANABI_BIN = path.join(REPO_ROOT, "dist", "hanabi");

function logStep(msg) {
  console.log(`\x1b[36m[e2e]\x1b[0m ${msg}`);
}

function connectSseCollector(url) {
  return new Promise((resolve, reject) => {
    const events = [];
    const waiters = [];

    function pushEvent(evt) {
      events.push(evt);
      for (let i = waiters.length - 1; i >= 0; i--) {
        if (waiters[i].pred(evt)) {
          const w = waiters.splice(i, 1)[0];
          clearTimeout(w.timer);
          w.resolve(evt);
        }
      }
    }

    const req = http.get(url, (res) => {
      assert.equal(res.statusCode, 200, "SSE endpoint must return 200");
      res.setEncoding("utf8");
      let buffer = "";
      res.on("data", (chunk) => {
        buffer += chunk;
        let boundary;
        while ((boundary = buffer.indexOf("\n\n")) !== -1) {
          const frame = buffer.slice(0, boundary);
          buffer = buffer.slice(boundary + 2);
          let eventName = "message";
          let dataLines = [];
          for (const line of frame.split("\n")) {
            if (line.startsWith("event:")) eventName = line.slice(6).trim();
            else if (line.startsWith("data:")) dataLines.push(line.slice(5).trim());
          }
          const rawData = dataLines.join("\n");
          let parsed = rawData;
          try { parsed = JSON.parse(rawData); } catch (_) {}
          pushEvent({ event: eventName, data: parsed });
        }
      });

      resolve({
        events,
        waitFor(eventName, timeoutMs = 8000, extraPred = () => true) {
          const existing = events.find((e) => e.event === eventName && extraPred(e));
          if (existing) return Promise.resolve(existing);
          return new Promise((resWait, rejWait) => {
            const timer = setTimeout(() => {
              rejWait(new Error(`Timed out waiting for SSE '${eventName}' (seen: ${events.map((e) => e.event).join(",")})`));
            }, timeoutMs);
            waiters.push({
              pred: (e) => e.event === eventName && extraPred(e),
              resolve: resWait,
              timer,
            });
          });
        },
        close() {
          req.destroy();
        },
      });
    });
    req.on("error", reject);
  });
}

function createMockCloudflareD1() {
  const sqlite = new DatabaseSync(":memory:");
  sqlite.exec("PRAGMA foreign_keys = ON;");

  function makePrepared(sql, boundParams = []) {
    return {
      bind(...params) {
        return makePrepared(sql, params);
      },
      async all() {
        await new Promise((r) => setTimeout(r, 2));
        const results = sqlite.prepare(sql).all(...boundParams);
        return { success: true, results, meta: { changes: 0, last_row_id: 0 } };
      },
      async run() {
        await new Promise((r) => setTimeout(r, 2));
        const info = sqlite.prepare(sql).run(...boundParams);
        return {
          success: true,
          meta: {
            changes: Number(info.changes ?? 0),
            last_row_id: Number(info.lastInsertRowid ?? 0),
          },
        };
      },
      _execSync() {
        const info = sqlite.prepare(sql).run(...boundParams);
        return {
          success: true,
          meta: {
            changes: Number(info.changes ?? 0),
            last_row_id: Number(info.lastInsertRowid ?? 0),
          },
        };
      },
    };
  }

  return {
    prepare(sql) {
      return makePrepared(sql, []);
    },
    async batch(stmts) {
      await new Promise((r) => setTimeout(r, 2));
      sqlite.exec("BEGIN IMMEDIATE");
      try {
        const out = stmts.map((s) => s._execSync());
        sqlite.exec("COMMIT");
        return out;
      } catch (e) {
        try { sqlite.exec("ROLLBACK"); } catch (_) {}
        throw e;
      }
    },
    close() {
      sqlite.close();
    },
  };
}

function waitForDevServerReady(devProc, timeoutMs = 12000) {
  let stdoutAcc = "";
  let stderrAcc = "";
  devProc.stderr.on("data", (d) => { stderrAcc += d.toString("utf8"); });
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      reject(new Error(`dev_server startup timeout. stdout=${stdoutAcc} stderr=${stderrAcc}`));
    }, timeoutMs);
    devProc.stdout.on("data", (chunk) => {
      stdoutAcc += chunk.toString("utf8");
      const m = stdoutAcc.match(/ready on http:\/\/127\.0\.0\.1:(\d+)/);
      if (m) {
        clearTimeout(timer);
        resolve(Number(m[1]));
      }
    });
    devProc.once("exit", (code) => {
      clearTimeout(timer);
      reject(new Error(`dev_server exited early (${code}): ${stderrAcc}`));
    });
  });
}

async function testNegativeCompileGate() {
  logStep("1/7 Verifying compile-time rejection of JSX mismatch, StatusCode=999, and Island SqlDb/CryptoClock firewall...");
  const fixtures = [
    {
      file: "negative_jsx_mismatch.hb.txt",
      expectSubstr: "JSX closing tag mismatch",
    },
    {
      file: "negative_bad_status.hb.txt",
      expectSubstr: "細分化型",
    },
    {
      file: "negative_server_cap_leak.hb.txt",
      expectSubstr: "型が一致しません",
    },
    {
      file: "negative_sql_crypto_island_leak.hb.txt",
      expectSubstr: "型が一致しません",
    },
  ];
  for (const fx of fixtures) {
    const tmpHb = path.join(REPO_ROOT, "tests", `__neg_${Date.now()}_${Math.random().toString(16).slice(2)}.hb`);
    fs.copyFileSync(path.join(REPO_ROOT, "tests", fx.file), tmpHb);
    let failedAsExpected = false;
    let stderrOut = "";
    try {
      execFileSync(HIBANA_BIN, ["check", tmpHb], { stdio: "pipe" });
    } catch (err) {
      failedAsExpected = true;
      stderrOut = String(err.stderr || err.message || "");
    } finally {
      try { fs.unlinkSync(tmpHb); } catch (_) {}
    }
    assert.ok(failedAsExpected, `${fx.file} MUST fail compilation`);
    assert.ok(
      stderrOut.includes(fx.expectSubstr),
      `${fx.file} diagnostic should contain '${fx.expectSubstr}', got: ${stderrOut}`
    );
  }
}

async function testLiveHmrDevServer() {
  logStep("2/7 Verifying live `hanabi dev` SSR, 201/400 RPC, SSE client-update, non-crashing compile-error, and auto-recovery...");
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "hanabi_e2e_hmr_"));
  const appDir = path.join(tmpRoot, "launchpad");
  fs.cpSync(path.join(REPO_ROOT, "examples", "launchpad"), appDir, { recursive: true });
  try { fs.unlinkSync(path.join(appDir, "src", "hanabi")); } catch (_) {}
  fs.symlinkSync(path.join(REPO_ROOT, "src", "hanabi"), path.join(appDir, "src", "hanabi"), "dir");

  const devProc = spawn(
    process.execPath,
    [
      path.join(REPO_ROOT, "runtime", "dev_server.mjs"),
      "--app-dir",
      appDir,
      "--port",
      "0",
      "--hibana",
      HIBANA_BIN,
      "--framework-dir",
      REPO_ROOT,
    ],
    { stdio: ["ignore", "pipe", "pipe"] }
  );

  const port = await waitForDevServerReady(devProc);
  const baseUrl = `http://127.0.0.1:${port}`;
  const sse = await connectSseCollector(`${baseUrl}/__hanabi_hmr`);
  try {
    await sse.waitFor("connected");

    const homeRes = await fetch(`${baseUrl}/`);
    assert.equal(homeRes.status, 200);
    const homeHtml = await homeRes.text();
    assert.ok(homeHtml.includes("Refinement-Proved Mission Queue"));
    assert.ok(homeHtml.includes("/assets/client.mjs"));

    const clientJsRes = await fetch(`${baseUrl}/assets/client.mjs`);
    assert.equal(clientJsRes.status, 200);
    const clientJs = await clientJsRes.text();
    assert.ok(clientJs.includes("__HANABI_HMR_STATE__"));
    assert.ok(clientJs.includes("Launch Task"));

    const badRpc = await fetch(`${baseUrl}/api/tasks`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ title: "", priority: 99 }),
    });
    assert.equal(badRpc.status, 400);
    const badJson = await badRpc.json();
    assert.equal(badJson.ok, false);
    assert.equal(badJson.issues.length, 2);

    const okRpc = await fetch(`${baseUrl}/api/tasks`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ title: "Persist Across HMR", priority: 5 }),
    });
    assert.equal(okRpc.status, 201);

    const clientHbPath = path.join(appDir, "src", "client.hb");
    const origClientHb = fs.readFileSync(clientHbPath, "utf8");
    fs.writeFileSync(clientHbPath, origClientHb.replace("Launch Task", "Fire Rocket HMR v2"), "utf8");

    const clientUpdateEvt = await sse.waitFor("client-update");
    assert.ok(clientUpdateEvt.data.clientUrl.startsWith("/assets/client.mjs?v="));
    const updatedClientJs = await (await fetch(`${baseUrl}${clientUpdateEvt.data.clientUrl}`)).text();
    assert.ok(updatedClientJs.includes("Fire Rocket HMR v2"));

    const serverHbPath = path.join(appDir, "src", "server.hb");
    const origServerHb = fs.readFileSync(serverHbPath, "utf8");
    const brokenServerHb = origServerHb.replace(
      "handle_launchpad(req)",
      "Response::text(999, 'impossible status')"
    );
    fs.writeFileSync(serverHbPath, brokenServerHb, "utf8");

    const errEvt = await sse.waitFor("compile-error");
    assert.equal(errEvt.data.phase, "server-compile");
    assert.ok(String(errEvt.data.message).includes("細分化型"));

    const stillAliveRes = await fetch(`${baseUrl}/`);
    assert.equal(stillAliveRes.status, 200);

    const fixedServerHb = origServerHb.replace(
      "Refinement-Proved Mission Queue",
      "Hot-Swapped Mission Queue v3"
    );
    fs.writeFileSync(serverHbPath, fixedServerHb, "utf8");

    await sse.waitFor("clear-error");
    const serverEvt3 = await sse.waitFor("server-update");

    const swappedHtml = await (await fetch(`${baseUrl}/`)).text();
    assert.ok(swappedHtml.includes("Hot-Swapped Mission Queue v3"));

    // 2b. Verify recursive nested `src/ui/badge.hb` watching + shared server & client hot-swap
    fs.mkdirSync(path.join(appDir, "src", "ui"), { recursive: true });
    fs.writeFileSync(
      path.join(appDir, "src", "ui", "badge.hb"),
      "use std -> *\npub fn ui_badge_label() -> String with {} { 'Nested UI v1' }\n",
      "utf8"
    );
    const serverWithNestedUi = fixedServerHb
      .replace("use std -> *", "use std -> *\nuse ui::badge -> { ui_badge_label }")
      .replace("txt('Hot-Swapped Mission Queue v3')", "txt(ui_badge_label())");
    fs.writeFileSync(serverHbPath, serverWithNestedUi, "utf8");
    const nestedBuild1 = await sse.waitFor(
      "server-update",
      8000,
      (e) => e.data && e.data.version > serverEvt3.data.version
    );
    const nestedHtml1 = await (await fetch(`${baseUrl}/`)).text();
    assert.ok(nestedHtml1.includes("Nested UI v1"), `SSR must render nested src/ui/badge.hb v1, got: ${nestedHtml1}`);

    // Edit ONLY nested `src/ui/badge.hb` -> must trigger recursive HMR rebuild for BOTH server-update and client-update!
    const prevVer = nestedBuild1.data.version;
    fs.writeFileSync(
      path.join(appDir, "src", "ui", "badge.hb"),
      "use std -> *\npub fn ui_badge_label() -> String with {} { 'Nested Subdir HMR v2!' }\n",
      "utf8"
    );
    const nestedSrvEvt = await sse.waitFor("server-update", 8000, (e) => e.data && e.data.version > prevVer);
    await sse.waitFor("client-update", 8000, (e) => e.data && e.data.version === nestedSrvEvt.data.version);
    const nestedHtml2 = await (await fetch(`${baseUrl}/`)).text();
    assert.ok(nestedHtml2.includes("Nested Subdir HMR v2!"), "Editing nested src/ui/badge.hb must hot-swap SSR output");

    // 2c. Verify `public/theme.css` live creation & modification broadcasts `css-update` + serves with Cache-Control: no-cache
    fs.mkdirSync(path.join(appDir, "public"), { recursive: true });
    const cssPath = path.join(appDir, "public", "theme.css");
    fs.writeFileSync(cssPath, "body { --accent: #c43c29; }\n", "utf8");
    const cssEvt1 = await sse.waitFor("css-update", 8000, (e) => e.data && e.data.path === "/theme.css");
    const cssRes1 = await fetch(`${baseUrl}/theme.css?__hb_hmr=${cssEvt1.data.version}`);
    assert.equal(cssRes1.status, 200);
    assert.equal(cssRes1.headers.get("cache-control"), "no-cache");
    assert.ok((await cssRes1.text()).includes("#c43c29"));

    fs.writeFileSync(cssPath, "body { --accent: #1d4ed8; }\n", "utf8");
    const cssEvt2 = await sse.waitFor(
      "css-update",
      8000,
      (e) => e.data && e.data.path === "/theme.css" && e.data.version > cssEvt1.data.version
    );
    const cssRes2 = await fetch(`${baseUrl}/theme.css?__hb_hmr=${cssEvt2.data.version}`);
    assert.ok((await cssRes2.text()).includes("#1d4ed8"));
  } finally {
    sse.close();
    devProc.kill("SIGTERM");
    await new Promise((r) => devProc.once("exit", r));
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

async function testFullstackSqliteWebCryptoCookiesAndHmr() {
  logStep("3/7 Verifying real Node 24 `node:sqlite` (execute/query/batch rollback + HMR state persistence), WebCrypto HMAC/SHA-256, OutboundHttp OAuth, and multi-Set-Cookie HTTP roundtrip...");

  const oauthMockServer = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const body = Buffer.concat(chunks).toString("utf8");
    if (req.method === "POST" && req.url === "/oauth/token") {
      assert.equal(req.headers.accept, "application/json");
      assert.ok(String(req.headers["content-type"]).includes("application/x-www-form-urlencoded"));
      assert.ok(body.includes("code=code_919"));
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ access_token: "gho_real_http_tok" }));
    } else if (req.method === "GET" && req.url === "/oauth/user") {
      assert.equal(req.headers.authorization, "Bearer gho_real_http_tok");
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ login: "mikan-919", id: 919 }));
    } else {
      res.writeHead(404);
      res.end("not found");
    }
  });
  const oauthPort = await new Promise((resolve) => {
    oauthMockServer.listen(0, "127.0.0.1", () => resolve(oauthMockServer.address().port));
  });

  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "hanabi_e2e_sql_"));
  const appDir = path.join(tmpRoot, "sql-auth-app");
  fs.mkdirSync(path.join(appDir, "src"), { recursive: true });
  fs.symlinkSync(path.join(REPO_ROOT, "src", "hanabi"), path.join(appDir, "src", "hanabi"), "dir");

  const serverHbCode = [
    "use std -> *",
    "use hanabi::json -> *",
    "use hanabi::http -> *",
    "use hanabi::cookie -> *",
    "use hanabi::env -> *",
    "use hanabi::crypto -> *",
    "use hanabi::fetch_out -> *",
    "use hanabi::db -> *",
    "use hanabi::router -> *",
    "use hanabi::fullstack -> { serve_fullstack }",
    "",
    "enum R { Init, Items, SeedBatch, RollbackBatch, CryptoCheck, OAuthCallback, Me }",
    "",
    "fn router() -> Router<R> {",
    "    Router::new<R>()",
    "        .post('/db/init', R::Init)",
    "        .get('/db/items', R::Items)",
    "        .post('/db/batch-ok', R::SeedBatch)",
    "        .post('/db/batch-rollback', R::RollbackBatch)",
    "        .get('/crypto/check', R::CryptoCheck)",
    "        .get('/auth/callback', R::OAuthCallback)",
    "        .get('/auth/me', R::Me)",
    "}",
    "",
    "fn handle(req: Request) -> Response with SqlDb, OutboundHttp, CryptoClock, WorkerEnv, Async {",
    "    let secret = env_or('APP_SESSION_SECRET', 'default_dev_secret')",
    "    let oauth_base = env_or('MOCK_OAUTH_BASE', 'http://127.0.0.1:9')",
    "    router().dispatch(req, { route, r ->",
    "        match route {",
    "            R::Init -> {",
    "                let _ = SqlDb::execute('CREATE TABLE IF NOT EXISTS ledger (id INTEGER PRIMARY KEY AUTOINCREMENT, slug TEXT NOT NULL UNIQUE, votes INTEGER NOT NULL)', []).unwrap()",
    "                let ins = SqlDb::execute('INSERT INTO ledger (slug, votes) VALUES (?, ?)', [sql_text('initial-row'), sql_int(10)]).unwrap()",
    "                Response::json(201, json_obj([kv('ok', json_bool(true)), kv('last_id', json_int(ins.last_row_id)), kv('changes', json_int(ins.changes))]))",
    "            },",
    "            R::Items -> {",
    "                let rows = SqlDb::query('SELECT id, slug, votes FROM ledger ORDER BY id ASC', []).unwrap()",
    "                let arr = rows.map({ row -> json_obj([",
    "                    kv('id', json_int(row.get_int('id').unwrap_or(0))),",
    "                    kv('slug', json_str(row.get_str('slug').unwrap_or(''))),",
    "                    kv('votes', json_int(row.get_int('votes').unwrap_or(0))),",
    "                ]) })",
    "                Response::json(200, json_obj([kv('rev', json_str('REV_V1')), kv('items', json_arr(arr))]))",
    "            },",
    "            R::SeedBatch -> {",
    "                let metas = SqlDb::batch([",
    "                    sql_stmt('INSERT INTO ledger (slug, votes) VALUES (?, ?)', [sql_text('batch-a'), sql_int(3)]),",
    "                    sql_stmt('INSERT INTO ledger (slug, votes) VALUES (?, ?)', [sql_text('batch-b'), sql_int(7)]),",
    "                ]).unwrap()",
    "                Response::json(200, json_obj([kv('ok', json_bool(true)), kv('count', json_int(metas.len()))]))",
    "            },",
    "            R::RollbackBatch -> {",
    "                let res = SqlDb::batch([",
    "                    sql_stmt('INSERT INTO ledger (slug, votes) VALUES (?, ?)', [sql_text('must-rollback'), sql_int(99)]),",
    "                    sql_stmt('INSERT INTO ledger (slug, votes) VALUES (?, ?)', [sql_text('initial-row'), sql_int(1)]),",
    "                ])",
    "                match res {",
    "                    Ok(_) -> Response::json(500, json_obj([kv('ok', json_bool(true))])),",
    "                    Err(e) -> Response::json(409, json_obj([kv('rolled_back', json_bool(true)), kv('error', json_str(e))])),",
    "                }",
    "            },",
    "            R::CryptoCheck -> {",
    "                let sha = CryptoClock::sha256_hex('hanabi-v0.2.1')",
    "                let hmac = CryptoClock::hmac_sha256_hex('key-919', 'message-body')",
    "                let rand16 = CryptoClock::random_hex(16)",
    "                Response::json(200, json_obj([",
    "                    kv('sha256', json_str(sha)),",
    "                    kv('hmac', json_str(hmac)),",
    "                    kv('rand_len', json_int(rand16.len())),",
    "                ]))",
    "            },",
    "            R::OAuthCallback -> {",
    "                let tok_res = outbound_post_form(oauth_base + '/oauth/token', [",
    "                    Pair { first: 'code', second: r.query_param('code').unwrap_or('') },",
    "                ], []).unwrap()",
    "                let atok = as_str(get_field(tok_res, 'access_token').unwrap()).unwrap()",
    "                let u_res = outbound_get_json(oauth_base + '/oauth/user', [",
    "                    Pair { first: 'authorization', second: 'Bearer ' + atok },",
    "                ]).unwrap()",
    "                let login = as_str(get_field(u_res, 'login').unwrap()).unwrap()",
    "                let exp = CryptoClock::now_unix_ms() + 300000",
    "                let session_tok = sign_token(secret, login, exp)",
    "                Response::redirect(302, '/dashboard')",
    "                    .clear_cookie('oauth_state')",
    "                    .set_cookie('hb_session', session_tok, CookieOptions::lax_session())",
    "            },",
    "            R::Me -> {",
    "                match r.cookie('hb_session') {",
    "                    None -> Response::json(401, json_obj([kv('ok', json_bool(false))])),",
    "                    Some(tok) -> match verify_token(secret, tok) {",
    "                        None -> Response::json(401, json_obj([kv('ok', json_bool(false)), kv('reason', json_str('invalid_token'))])),",
    "                        Some(login) -> Response::json(200, json_obj([kv('ok', json_bool(true)), kv('login', json_str(login))])),",
    "                    },",
    "                }",
    "            },",
    "        }",
    "    })",
    "}",
    "",
    "fn main() {",
    "    serve_fullstack(handle)",
    "}",
    "",
  ].join("\n");

  const serverHbPath = path.join(appDir, "src", "server.hb");
  fs.writeFileSync(serverHbPath, serverHbCode, "utf8");

  const devProc = spawn(
    process.execPath,
    [
      path.join(REPO_ROOT, "runtime", "dev_server.mjs"),
      "--app-dir",
      appDir,
      "--port",
      "0",
      "--hibana",
      HIBANA_BIN,
      "--framework-dir",
      REPO_ROOT,
    ],
    {
      stdio: ["ignore", "pipe", "pipe"],
      env: {
        ...process.env,
        APP_SESSION_SECRET: "e2e_super_secret_pepper",
        MOCK_OAUTH_BASE: `http://127.0.0.1:${oauthPort}`,
      },
    }
  );

  const port = await waitForDevServerReady(devProc);
  const baseUrl = `http://127.0.0.1:${port}`;
  const sse = await connectSseCollector(`${baseUrl}/__hanabi_hmr`);

  try {
    await sse.waitFor("connected");

    const rInit = await fetch(`${baseUrl}/db/init`, { method: "POST" });
    assert.equal(rInit.status, 201);
    const initJson = await rInit.json();
    assert.equal(initJson.last_id, 1);
    assert.equal(initJson.changes, 1);
    assert.ok(fs.existsSync(path.join(appDir, ".hanabi", "local.sqlite")), "default .hanabi/local.sqlite WAL file must be created");

    const rBatchOk = await fetch(`${baseUrl}/db/batch-ok`, { method: "POST" });
    assert.equal(rBatchOk.status, 200);

    const rBatchFail = await fetch(`${baseUrl}/db/batch-rollback`, { method: "POST" });
    assert.equal(rBatchFail.status, 409);
    const failJson = await rBatchFail.json();
    assert.equal(failJson.rolled_back, true);

    const itemsBeforeHmr = await (await fetch(`${baseUrl}/db/items`)).json();
    assert.equal(itemsBeforeHmr.rev, "REV_V1");
    assert.deepEqual(
      itemsBeforeHmr.items.map((x) => x.slug),
      ["initial-row", "batch-a", "batch-b"],
      "rolled-back statement must not persist"
    );

    const cryptoRes = await (await fetch(`${baseUrl}/crypto/check`)).json();
    const expectedSha = crypto.createHash("sha256").update("hanabi-v0.2.1").digest("hex");
    const expectedHmac = crypto.createHmac("sha256", "key-919").update("message-body").digest("hex");
    assert.equal(cryptoRes.sha256, expectedSha);
    assert.equal(cryptoRes.hmac, expectedHmac);
    assert.equal(cryptoRes.rand_len, 32);

    const cbRes = await fetch(`${baseUrl}/auth/callback?code=code_919`, { redirect: "manual" });
    assert.equal(cbRes.status, 302);
    const setCookies = cbRes.headers.getSetCookie();
    assert.equal(setCookies.length, 2, "Both clear_cookie and set_cookie headers must be emitted intact");
    assert.ok(setCookies[0].startsWith("oauth_state=; Path=/; Max-Age=0"));
    assert.ok(setCookies[1].startsWith("hb_session="));

    const sessionPair = setCookies[1].split(";")[0];
    const meOk = await fetch(`${baseUrl}/auth/me`, {
      headers: { cookie: `theme=paper; ${sessionPair}` },
    });
    assert.equal(meOk.status, 200);
    assert.deepEqual(await meOk.json(), { ok: true, login: "mikan-919" });

    const meTampered = await fetch(`${baseUrl}/auth/me`, {
      headers: { cookie: `${sessionPair}tampered` },
    });
    assert.equal(meTampered.status, 401);

    fs.writeFileSync(serverHbPath, serverHbCode.replace("REV_V1", "REV_V2_AFTER_HMR"), "utf8");
    await sse.waitFor("server-update");

    const itemsAfterHmr = await (await fetch(`${baseUrl}/db/items`)).json();
    assert.equal(itemsAfterHmr.rev, "REV_V2_AFTER_HMR");
    assert.deepEqual(
      itemsAfterHmr.items.map((x) => ({ slug: x.slug, votes: x.votes })),
      [
        { slug: "initial-row", votes: 10 },
        { slug: "batch-a", votes: 3 },
        { slug: "batch-b", votes: 7 },
      ],
      "SQLite database rows must persist across server .hb HMR hot-swap"
    );
  } finally {
    sse.close();
    devProc.kill("SIGTERM");
    await new Promise((r) => devProc.once("exit", r));
    await new Promise((r) => oauthMockServer.close(r));
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

async function testCloudflareWorkerBundle() {
  logStep("4/7 Verifying `hanabi build site --target cloudflare` Worker `default.fetch()` (D1 mock, Accept: text/markdown, POST /mcp, AsyncLocalStorage concurrency)...");
  execFileSync(HANABI_BIN, ["build", path.join(REPO_ROOT, "site"), "--target", "cloudflare"], {
    stdio: "inherit",
  });

  const workerPath = path.join(REPO_ROOT, "site", "dist", "worker.mjs");
  assert.ok(fs.existsSync(workerPath), "site/dist/worker.mjs must exist");
  assert.ok(
    fs.existsSync(path.join(REPO_ROOT, "site", "dist", "public", "assets", "client.mjs")),
    "site/dist/public/assets/client.mjs must exist"
  );

  const workerMod = await import(pathToFileURL(workerPath).href + `?t=${Date.now()}`);
  const worker = workerMod.default;
  assert.equal(typeof worker.fetch, "function", "Cloudflare Worker must export default { fetch }");

  const mockD1 = createMockCloudflareD1();
  const mockD1Env = {
    DB: mockD1,
    HANABI_RUNTIME_LABEL: "cloudflare-d1-edge-v0.2",
  };

  try {
    const rHome = await worker.fetch(new Request("https://hanabi.web.dev/"), mockD1Env);
    assert.equal(rHome.status, 200);
    const homeBody = await rHome.text();
    assert.ok(homeBody.startsWith("<!DOCTYPE html>"));
    assert.ok(homeBody.includes("Fullstack Web &amp; MCP Systems"));
    assert.ok(homeBody.includes("cloudflare-d1-edge-v0.2"));
    assert.ok(homeBody.includes("#f6f4ef") && !homeBody.includes("#07080d"));

    const rMdHeader = await worker.fetch(
      new Request("https://hanabi.web.dev/docs/sql-database", {
        headers: { Accept: "text/markdown, text/html;q=0.8" },
      }),
      mockD1Env
    );
    assert.equal(rMdHeader.status, 200);
    assert.equal(rMdHeader.headers.get("content-type"), "text/markdown; charset=utf-8");
    assert.equal(rMdHeader.headers.get("vary"), "Accept");
    assert.ok(Number(rMdHeader.headers.get("x-markdown-tokens")) > 30);
    const mdText = await rMdHeader.text();
    assert.ok(mdText.includes("# Unified SQL (D1 & node:sqlite)"));

    const rMdSuffix = await worker.fetch(
      new Request("https://hanabi.web.dev/docs/auth-crypto-cookies.md"),
      mockD1Env
    );
    assert.equal(rMdSuffix.status, 200);
    assert.equal(rMdSuffix.headers.get("content-type"), "text/markdown; charset=utf-8");
    assert.ok((await rMdSuffix.text()).includes("CryptoClock"));

    const rCreateNote = await worker.fetch(
      new Request("https://hanabi.web.dev/api/d1-notes", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ slug: "sql-database", note: "Verified on mock env.DB D1" }),
      }),
      mockD1Env
    );
    assert.equal(rCreateNote.status, 201);
    const createdNote = await rCreateNote.json();
    assert.equal(createdNote.ok, true);
    assert.equal(createdNote.id, 1);
    assert.equal(
      createdNote.sha256,
      crypto.createHash("sha256").update("sql-database:Verified on mock env.DB D1").digest("hex")
    );

    const rListNotes = await worker.fetch(
      new Request("https://hanabi.web.dev/api/d1-notes?slug=sql-database"),
      mockD1Env
    );
    assert.equal(rListNotes.status, 200);
    const listedNotes = await rListNotes.json();
    assert.equal(listedNotes.count, 1);
    assert.equal(listedNotes.notes[0].note, "Verified on mock env.DB D1");

    const rMcpInit = await worker.fetch(
      new Request("https://hanabi.web.dev/mcp", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "initialize", params: {} }),
      }),
      mockD1Env
    );
    assert.equal(rMcpInit.status, 200);
    const mcpInitJson = await rMcpInit.json();
    assert.equal(mcpInitJson.result.protocolVersion, "2025-06-18");
    assert.equal(mcpInitJson.result.serverInfo.version, "0.2.1");

    const rMcpNotif = await worker.fetch(
      new Request("https://hanabi.web.dev/mcp", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }),
      }),
      mockD1Env
    );
    assert.equal(rMcpNotif.status, 202);
    assert.equal(await rMcpNotif.text(), "");

    const rMcpCall = await worker.fetch(
      new Request("https://hanabi.web.dev/mcp", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          jsonrpc: "2.0",
          id: 2,
          method: "tools/call",
          params: { name: "search_hanabi_docs", arguments: { query: "OutboundHttp" } },
        }),
      }),
      mockD1Env
    );
    assert.equal(rMcpCall.status, 200);
    const mcpCallJson = await rMcpCall.json();
    assert.equal(mcpCallJson.result.isError, false);
    assert.ok(mcpCallJson.result.content[0].text.includes("outbound_post_form"));

    const concurrentChecks = await Promise.all(
      Array.from({ length: 12 }, async (_, idx) => {
        const label = `isolated-worker-env-${idx}`;
        const res = await worker.fetch(new Request("https://hanabi.web.dev/api/health"), {
          DB: mockD1,
          HANABI_RUNTIME_LABEL: label,
        });
        const j = await res.json();
        return j.runtime === label;
      })
    );
    assert.ok(concurrentChecks.every(Boolean), "Concurrent Worker requests must never clobber per-request env");

    const rClient = await worker.fetch(new Request("https://hanabi.web.dev/assets/client.mjs"), {});
    assert.equal(rClient.status, 200);
    assert.ok((await rClient.text()).includes("#island-rpc-lab"));

    const rValid = await worker.fetch(
      new Request("https://hanabi.web.dev/api/validate-task", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ title: "Edge Refinement Proof", priority: 4, tag: "cf" }),
      }),
      {}
    );
    assert.equal(rValid.status, 200);

    const rInvalid = await worker.fetch(
      new Request("https://hanabi.web.dev/api/validate-task", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ title: "", priority: 99, tag: "cf" }),
      }),
      {}
    );
    assert.equal(rInvalid.status, 400);
  } finally {
    mockD1.close();
  }
}

async function testNodeTargetBundle() {
  logStep("5/7 Verifying `hanabi build site --target node` standalone Node 24 server...");
  execFileSync(HANABI_BIN, ["build", path.join(REPO_ROOT, "site"), "--target", "node"], {
    stdio: "inherit",
  });
  const serverMjs = path.join(REPO_ROOT, "site", "dist", "server.mjs");
  const srvMod = await import(pathToFileURL(serverMjs).href + `?t=${Date.now()}`);
  const res = await srvMod.handleRequest({
    method: "GET",
    url: "http://127.0.0.1:3000/api/health",
    headers: [],
    body: "",
  });
  assert.equal(res.status, 200);
  const parsed = JSON.parse(res.body);
  assert.equal(parsed.framework, "hanabi");
  assert.equal(parsed.version, "0.2.1");
}

async function testHanabiNewScaffolder() {
  logStep("6/7 Verifying `hanabi new <app>` scaffolding, `hanabi check`, `hanabi test`, and Cloudflare build...");
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "hanabi_new_"));
  const projDir = path.join(tmpDir, "demo-spark");
  try {
    execFileSync(HANABI_BIN, ["new", projDir], {
      stdio: "inherit",
      env: { ...process.env, HANABI_HOME: REPO_ROOT, HIBANA_BIN },
    });
    execFileSync(HANABI_BIN, ["check", projDir], {
      stdio: "inherit",
      env: { ...process.env, HANABI_HOME: REPO_ROOT, HIBANA_BIN },
    });
    execFileSync(HANABI_BIN, ["test", projDir], {
      stdio: "inherit",
      env: { ...process.env, HANABI_HOME: REPO_ROOT, HIBANA_BIN },
    });
    execFileSync(HANABI_BIN, ["build", projDir, "--target", "cloudflare"], {
      stdio: "inherit",
      env: { ...process.env, HANABI_HOME: REPO_ROOT, HIBANA_BIN },
    });
    assert.ok(fs.existsSync(path.join(projDir, "dist", "worker.mjs")));
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

async function testBrowserDomStatefulHmrAndFocus() {
  logStep("7/7 Verifying browser_dom.mjs VNode patcher, Signal HMR state retention, and <input> focus/caret preservation...");
  class FakeElement {
    constructor(tag) {
      this.nodeType = 1;
      this.tagName = tag.toUpperCase();
      this.attributesMap = new Map();
      this.childNodes = [];
      this.parentNode = null;
      this.dataset = {};
      this.listeners = new Map();
      this.value = "";
      this.checked = false;
      this.disabled = false;
      this.selectionStart = 0;
      this.selectionEnd = 0;
    }
    get attributes() {
      return Array.from(this.attributesMap.entries()).map(([name, value]) => ({ name, value }));
    }
    get firstElementChild() {
      return this.childNodes.find((n) => n.nodeType === 1) || null;
    }
    get textContent() {
      return this.childNodes.map((c) => c.textContent).join("");
    }
    set textContent(v) {
      this.childNodes = v === "" ? [] : [new FakeText(String(v))];
      for (const c of this.childNodes) c.parentNode = this;
    }
    setAttribute(k, v) {
      this.attributesMap.set(k, String(v));
      if (k === "value" && this.value === "") this.value = String(v);
    }
    getAttribute(k) {
      return this.attributesMap.has(k) ? this.attributesMap.get(k) : null;
    }
    removeAttribute(k) {
      this.attributesMap.delete(k);
    }
    setSelectionRange(s, e) {
      this.selectionStart = s;
      this.selectionEnd = e;
    }
    appendChild(child) {
      if (child.nodeType === 11) {
        for (const k of Array.from(child.childNodes)) this.appendChild(k);
        return child;
      }
      child.parentNode = this;
      this.childNodes.push(child);
      return child;
    }
    removeChild(child) {
      const idx = this.childNodes.indexOf(child);
      if (idx >= 0) {
        this.childNodes.splice(idx, 1);
        child.parentNode = null;
      }
      return child;
    }
    replaceWith(...nodes) {
      if (!this.parentNode) return;
      const p = this.parentNode;
      const idx = p.childNodes.indexOf(this);
      if (idx < 0) return;
      const expanded = [];
      for (const n of nodes) {
        if (n.nodeType === 11) expanded.push(...n.childNodes);
        else expanded.push(n);
      }
      for (const n of expanded) n.parentNode = p;
      p.childNodes.splice(idx, 1, ...expanded);
      this.parentNode = null;
    }
    cloneNode(deep) {
      const copy = new FakeElement(this.tagName);
      for (const [k, v] of this.attributesMap) copy.attributesMap.set(k, v);
      copy.value = this.value;
      copy.checked = this.checked;
      if (deep) {
        for (const c of this.childNodes) copy.appendChild(c.cloneNode(true));
      }
      return copy;
    }
    contains(other) {
      let cur = other;
      while (cur) {
        if (cur === this) return true;
        cur = cur.parentNode;
      }
      return false;
    }
    closest(sel) {
      const m = sel.match(/^\[([a-z0-9_-]+)\]$/i);
      if (!m) return null;
      const attr = m[1];
      let cur = this;
      while (cur && cur.nodeType === 1) {
        if (cur.attributesMap.has(attr)) return cur;
        cur = cur.parentNode;
      }
      return null;
    }
    addEventListener(kind, fn) {
      if (!this.listeners.has(kind)) this.listeners.set(kind, []);
      this.listeners.get(kind).push(fn);
    }
    dispatchBubbling(kind, target) {
      const fns = this.listeners.get(kind) || [];
      for (const fn of fns) fn({ type: kind, target, preventDefault() {} });
    }
    set innerHTML(html) {
      this.childNodes = parseSimpleHtml(html);
      for (const c of this.childNodes) c.parentNode = this;
    }
  }
  class FakeText {
    constructor(t) {
      this.nodeType = 3;
      this.textContent = t;
      this.parentNode = null;
    }
    cloneNode() {
      return new FakeText(this.textContent);
    }
  }
  function parseSimpleHtml(html) {
    const root = { childNodes: [] };
    const stack = [root];
    const tokenRe = /<\/([a-z0-9]+)>|<([a-z0-9]+)([^>]*)>|([^<]+)/gi;
    const voids = new Set(["input", "br", "hr", "img", "meta", "link"]);
    let m;
    while ((m = tokenRe.exec(html)) !== null) {
      if (m[1]) {
        if (stack.length > 1) stack.pop();
      } else if (m[2]) {
        const tag = m[2].toLowerCase();
        const el = new FakeElement(tag);
        const attrRe = /([a-z0-9_:-]+)(?:="([^"]*)")?/gi;
        let am;
        while ((am = attrRe.exec(m[3] || "")) !== null) {
          el.setAttribute(am[1], (am[2] ?? "").replace(/&quot;/g, '"').replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&"));
        }
        el.parentNode = stack[stack.length - 1];
        stack[stack.length - 1].childNodes.push(el);
        if (!voids.has(tag) && !m[3].trim().endsWith("/")) stack.push(el);
      } else if (m[4]) {
        const txt = new FakeText(m[4].replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, "&"));
        txt.parentNode = stack[stack.length - 1];
        stack[stack.length - 1].childNodes.push(txt);
      }
    }
    return root.childNodes;
  }

  const islandRoot = new FakeElement("div");
  const fakeDoc = {
    activeElement: null,
    querySelector(sel) {
      return sel === "#island-launchpad" ? islandRoot : null;
    },
    createElement(tag) {
      if (tag === "template") {
        return {
          _frag: { nodeType: 11, childNodes: [] },
          set innerHTML(h) {
            this._frag = { nodeType: 11, childNodes: parseSimpleHtml(h) };
          },
          get content() {
            return this._frag;
          },
        };
      }
      return new FakeElement(tag);
    },
  };

  globalThis.document = fakeDoc;
  delete globalThis.__HANABI_HMR_STATE__;

  await import(pathToFileURL(path.join(REPO_ROOT, "runtime", "browser_dom.mjs")).href);

  const tmpClient1 = path.join(os.tmpdir(), `hanabi_dom_v1_${Date.now()}.mjs`);
  const tmpClient2 = path.join(os.tmpdir(), `hanabi_dom_v2_${Date.now()}.mjs`);
  try {
    execFileSync(HIBANA_BIN, ["build", "-t", "js", path.join(REPO_ROOT, "examples/launchpad/src/client.hb"), "-o", tmpClient1]);
    await import(pathToFileURL(tmpClient1).href);

    const sectionEl = islandRoot.firstElementChild;
    const controlsDiv = sectionEl.childNodes[0];
    const inputEl = controlsDiv.childNodes[0];
    const incBtn = controlsDiv.childNodes[3];
    const prioSpan = controlsDiv.childNodes[2];
    assert.equal(inputEl.tagName, "INPUT");
    fakeDoc.activeElement = inputEl;
    inputEl.value = "Stateful Rocket";
    inputEl.setSelectionRange(4, 8);

    islandRoot.dispatchBubbling("input", inputEl);
    islandRoot.dispatchBubbling("click", incBtn);
    assert.equal(prioSpan.textContent, "Priority: 4");
    assert.equal(globalThis.__hanabi_hmr_get("#island-launchpad::priority"), "4");
    assert.equal(globalThis.__hanabi_hmr_get("#island-launchpad::title"), "Stateful Rocket");

    const v2Code = fs.readFileSync(tmpClient1, "utf8").replace("Launch Task", "Launch Task HMR v2");
    fs.writeFileSync(tmpClient2, v2Code, "utf8");
    await import(pathToFileURL(tmpClient2).href);

    const inputAfterHmr = islandRoot.firstElementChild.childNodes[0].childNodes[0];
    const prioAfterHmr = islandRoot.firstElementChild.childNodes[0].childNodes[2];
    const btnAfterHmr = islandRoot.firstElementChild.childNodes[0].childNodes[4];
    assert.equal(inputAfterHmr, inputEl, "<input> DOM node identity must be preserved across HMR morph");
    assert.equal(fakeDoc.activeElement, inputEl, "focused <input> must stay activeElement across HMR");
    assert.equal(inputAfterHmr.selectionStart, 4, "caret selectionStart must be preserved");
    assert.equal(inputAfterHmr.selectionEnd, 8, "caret selectionEnd must be preserved");
    assert.equal(prioAfterHmr.textContent, "Priority: 4", "Signal<int> state must survive HMR");
    assert.equal(btnAfterHmr.textContent, "Launch Task HMR v2", "Updated JSX template text must hot-patch");

    // 7b. Verify Full UI HMR (`server-update` SSR HTML + <head>/<title>/<style> morphing + `css-update`)
    // while preserving the mounted `#island-launchpad` subtree, Signal state, event dispatcher, AND <input> focus/caret!
    const htmlDocEl = new FakeElement("html");
    htmlDocEl.setAttribute("lang", "en");
    const headEl = new FakeElement("head");
    const titleEl = new FakeElement("title");
    titleEl.textContent = "Launchpad v1";
    const styleEl = new FakeElement("style");
    styleEl.textContent = "body { background: #f6f4ef; }";
    const linkEl = new FakeElement("link");
    linkEl.setAttribute("rel", "stylesheet");
    linkEl.setAttribute("href", "/theme.css");
    headEl.appendChild(titleEl);
    headEl.appendChild(styleEl);
    headEl.appendChild(linkEl);

    const bodyEl = new FakeElement("body");
    const headerH1 = new FakeElement("h1");
    headerH1.textContent = "SSR Heading v1";
    islandRoot.setAttribute("id", "island-launchpad");
    islandRoot.setAttribute("class", "island-card v1");
    const scriptEl = new FakeElement("script");
    scriptEl.setAttribute("type", "module");
    scriptEl.setAttribute("src", "/assets/client.mjs");
    bodyEl.appendChild(headerH1);
    bodyEl.appendChild(islandRoot);
    bodyEl.appendChild(scriptEl);

    fakeDoc.documentElement = htmlDocEl;
    fakeDoc.head = headEl;
    fakeDoc.body = bodyEl;
    fakeDoc.title = "Launchpad v1";

    const nextSsrHtml = [
      '<!DOCTYPE html><html lang="ja"><head>',
      "<title>Launchpad SSR HMR v2</title>",
      "<style>body { background: #151514; color: #f6f4ef; }</style>",
      '<link rel="stylesheet" href="/theme.css">',
      "</head><body>",
      '<div class="new-banner">Live SSR Banner Added Above Island!</div>',
      "<h1>SSR Heading Hot-Morphed v2</h1>",
      '<div id="island-launchpad" class="island-card v2-updated"><p>SSR unhydrated placeholder MUST NOT clobber mounted Island!</p></div>',
      "<footer>New SSR Footer</footer>",
      '<script type="module" src="/assets/client.mjs"></script>',
      "</body></html>",
    ].join("");

    const morphedOk = globalThis.__hanabi_hmr_apply_server_html(nextSsrHtml);
    assert.equal(morphedOk, true, "applyHanabiServerHtmlString must succeed");

    // Head & inline <style> hot-morphed in-place (preserving the <style> element identity for CSS transition continuity!)
    assert.equal(htmlDocEl.getAttribute("lang"), "ja", "<html lang> must hot-sync");
    assert.equal(fakeDoc.title, "Launchpad SSR HMR v2", "document.title must hot-sync");
    assert.equal(styleEl.parentNode, headEl, "inline <style> element identity must be preserved");
    assert.ok(styleEl.textContent.includes("#151514"), "inline <style> CSS rules must hot-update");

    // Outer SSR body siblings inserted/updated around the mounted Island without touching <script> or clobbering the Island!
    assert.equal(bodyEl.childNodes[0].textContent, "Live SSR Banner Added Above Island!");
    assert.equal(bodyEl.childNodes[1].textContent, "SSR Heading Hot-Morphed v2");
    assert.equal(bodyEl.childNodes[2], islandRoot, "mounted Island container identity must survive sibling insertion above it");
    assert.equal(islandRoot.getAttribute("class"), "island-card v2-updated", "outer SSR class on Island container must sync");
    assert.equal(islandRoot.getAttribute("data-hanabi-mounted"), "1", "data-hanabi-mounted must stay 1");
    assert.equal(bodyEl.childNodes[3].textContent, "New SSR Footer");
    assert.equal(bodyEl.childNodes[4], scriptEl, "existing <script> tag must not be duplicated or re-executed");

    // Mounted Island children, <input> DOM node identity, focus, caret selection, and live Signal dispatcher MUST remain intact!
    const inputAfterSsrMorph = islandRoot.firstElementChild.childNodes[0].childNodes[0];
    assert.equal(inputAfterSsrMorph, inputEl, "<input> inside Island must NOT be overwritten by SSR placeholder");
    assert.equal(fakeDoc.activeElement, inputEl, "focused <input> must stay activeElement across server-update SSR morph");
    assert.equal(inputAfterSsrMorph.selectionStart, 4, "caret selectionStart must survive server-update SSR morph");
    assert.equal(inputAfterSsrMorph.selectionEnd, 8, "caret selectionEnd must survive server-update SSR morph");

    // Clicking + inside the Island after SSR morph must still increment Signal<int> 4 -> 5!
    islandRoot.dispatchBubbling("click", incBtn);
    const prioAfterClick = islandRoot.firstElementChild.childNodes[0].childNodes[2];
    assert.equal(prioAfterClick.textContent, "Priority: 5", "Island Signal event delegation must remain live after SSR morph");

    // CSS HMR (`css-update`) must cache-bust matching <link rel="stylesheet"> in-place!
    const cssUpdatedCount = globalThis.__hanabi_hmr_apply_css({ path: "/theme.css", version: 42 });
    assert.equal(cssUpdatedCount, 1);
    assert.equal(linkEl.getAttribute("href"), "/theme.css?__hb_hmr=42");
  } finally {
    delete globalThis.document;
    try { fs.unlinkSync(tmpClient1); } catch (_) {}
    try { fs.unlinkSync(tmpClient2); } catch (_) {}
  }
}

await testNegativeCompileGate();
await testLiveHmrDevServer();
await testFullstackSqliteWebCryptoCookiesAndHmr();
await testCloudflareWorkerBundle();
await testNodeTargetBundle();
await testHanabiNewScaffolder();
await testBrowserDomStatefulHmrAndFocus();
logStep("ALL 7 FULLSTACK v0.2.1 E2E SUITES PASSED!");
