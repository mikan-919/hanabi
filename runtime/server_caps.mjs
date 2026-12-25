// hanabi server_caps.mjs — Zero-dependency Server Capability Runtime Bridge (v0.2.0)
// Powers WorkerEnv, CryptoClock (WebCrypto), OutboundHttp (fetch + AbortSignal.timeout),
// and SqlDb (Cloudflare D1 `env.DB` + Node.js 24 `node:sqlite` DatabaseSync with HMR persistence).
// Uses AsyncLocalStorage (dynamically loaded from `node:async_hooks` when available, with an
// isolate-level `fallbackEnv` stack fallback for minimal Worker environments) so concurrent
// awaited requests never clobber per-request bindings.

const utf8Encoder = new TextEncoder();
const HEX_TABLE = Array.from({ length: 256 }, (_, i) => i.toString(16).padStart(2, "0"));

function bytesToHex(u8) {
  let out = "";
  for (let i = 0; i < u8.length; i++) {
    out += HEX_TABLE[u8[i]];
  }
  return out;
}

let alsInstance = null;
let alsInitPromise = null;
let fallbackContext = null;
let fallbackEnv = null;
let defaultNodeAppDir = null;

async function ensureAsyncLocalStorage() {
  if (alsInstance) return alsInstance;
  if (!alsInitPromise) {
    alsInitPromise = (async () => {
      try {
        if (
          typeof process !== "undefined" &&
          typeof process.getBuiltinModule === "function"
        ) {
          const syncMod = process.getBuiltinModule("node:async_hooks");
          if (syncMod && typeof syncMod.AsyncLocalStorage === "function") {
            alsInstance = new syncMod.AsyncLocalStorage();
            return alsInstance;
          }
        }
      } catch (_) {}
      try {
        const asyncMod = await import("node:async_hooks");
        if (asyncMod && typeof asyncMod.AsyncLocalStorage === "function") {
          alsInstance = new asyncMod.AsyncLocalStorage();
          return alsInstance;
        }
      } catch (_) {}
      return null;
    })();
  }
  return await alsInitPromise;
}

export function setHanabiDefaultAppDir(dir) {
  defaultNodeAppDir = dir ? String(dir) : null;
}

export async function runWithHanabiRequestContext(context, fn) {
  const ctx = context || {};
  const als = await ensureAsyncLocalStorage();
  if (als) {
    return await als.run(ctx, fn);
  }
  const prevCtx = fallbackContext;
  const prevEnv = fallbackEnv;
  fallbackContext = ctx;
  fallbackEnv = ctx.env ?? null;
  try {
    return await fn();
  } finally {
    fallbackContext = prevCtx;
    fallbackEnv = prevEnv;
  }
}

export function getHanabiRequestContext() {
  if (alsInstance) {
    const store = alsInstance.getStore();
    if (store) return store;
  }
  if (fallbackContext) return fallbackContext;
  if (fallbackEnv) return { env: fallbackEnv };
  return null;
}

function getSqlitePool() {
  const KEY = "__HANABI_SQLITE_POOL__";
  if (!(globalThis[KEY] instanceof Map)) {
    globalThis[KEY] = new Map();
  }
  return globalThis[KEY];
}

export function closeAllHanabiSqliteConnections() {
  const pool = getSqlitePool();
  for (const [, db] of pool.entries()) {
    try {
      if (db && typeof db.close === "function") db.close();
    } catch (_) {}
  }
  pool.clear();
}

let nodeSqliteDepsPromise = null;
async function loadNodeSqliteDeps() {
  if (!nodeSqliteDepsPromise) {
    nodeSqliteDepsPromise = Promise.all([
      import("node:sqlite"),
      import("node:fs"),
      import("node:path"),
    ]).then(([sqliteMod, fsMod, pathMod]) => ({
      DatabaseSync: sqliteMod.DatabaseSync,
      fs: fsMod.default || fsMod,
      path: pathMod.default || pathMod,
    }));
  }
  return await nodeSqliteDepsPromise;
}

async function getOrOpenNodeSqlite(ctx) {
  const { DatabaseSync, fs, path } = await loadNodeSqliteDeps();
  const envCfg =
    (ctx && ctx.env && typeof ctx.env.HANABI_SQLITE_PATH === "string" && ctx.env.HANABI_SQLITE_PATH) ||
    (typeof process !== "undefined" && process.env && process.env.HANABI_SQLITE_PATH) ||
    "";

  const baseAppDir =
    (ctx && ctx.appDir) ||
    defaultNodeAppDir ||
    (typeof process !== "undefined" && typeof process.cwd === "function" ? process.cwd() : ".");

  let dbPath;
  let poolKey;
  if (envCfg === ":memory:") {
    dbPath = ":memory:";
    poolKey = `:memory::${path.resolve(String(baseAppDir))}`;
  } else if (envCfg.length > 0) {
    dbPath = path.resolve(envCfg);
    poolKey = dbPath;
    fs.mkdirSync(path.dirname(dbPath), { recursive: true });
  } else {
    dbPath = path.join(path.resolve(String(baseAppDir)), ".hanabi", "local.sqlite");
    poolKey = dbPath;
    fs.mkdirSync(path.dirname(dbPath), { recursive: true });
  }

  const pool = getSqlitePool();
  if (pool.has(poolKey)) {
    return pool.get(poolKey);
  }

  const db = new DatabaseSync(dbPath);
  db.exec("PRAGMA journal_mode = WAL;");
  db.exec("PRAGMA foreign_keys = ON;");
  pool.set(poolKey, db);
  return db;
}

function decodeSqlParams(rawParams) {
  if (!Array.isArray(rawParams)) return [];
  return rawParams.map((p) => {
    const tag = Number(p.tag);
    if (tag === 0) return null;
    if (tag === 1) {
      const iv = p.int_val;
      if (typeof iv === "bigint") {
        return iv >= -9007199254740991n && iv <= 9007199254740991n ? Number(iv) : iv;
      }
      return Number(iv);
    }
    if (tag === 2) return Number(p.float_val);
    return String(p.text_val ?? "");
  });
}

function encodeRawSqlVal(val) {
  if (val === null || val === undefined) {
    return { tag: 0, int_val: 0, float_val: 0.0, text_val: "" };
  }
  if (typeof val === "bigint") {
    return { tag: 1, int_val: val, float_val: 0.0, text_val: "" };
  }
  if (typeof val === "boolean") {
    return { tag: 1, int_val: val ? 1 : 0, float_val: 0.0, text_val: "" };
  }
  if (typeof val === "number") {
    if (Number.isInteger(val) && Number.isSafeInteger(val)) {
      return { tag: 1, int_val: val, float_val: 0.0, text_val: "" };
    }
    return { tag: 2, int_val: 0, float_val: val, text_val: "" };
  }
  if (typeof val === "string") {
    return { tag: 3, int_val: 0, float_val: 0.0, text_val: val };
  }
  return { tag: 3, int_val: 0, float_val: 0.0, text_val: String(val) };
}

function encodeRawSqlRows(jsRows) {
  if (!Array.isArray(jsRows)) return [];
  return jsRows.map((rowObj) => {
    const cells = [];
    if (rowObj && typeof rowObj === "object") {
      for (const [colName, colVal] of Object.entries(rowObj)) {
        cells.push({
          name: String(colName),
          val: encodeRawSqlVal(colVal),
        });
      }
    }
    return { cells };
  });
}

function extractExecMeta(res) {
  const meta = res && typeof res === "object" && res.meta && typeof res.meta === "object" ? res.meta : res;
  const rawChanges = meta?.changes ?? 0;
  const rawLastId = meta?.last_row_id ?? meta?.lastInsertRowid ?? 0;
  return {
    changes: typeof rawChanges === "bigint" ? rawChanges : Number(rawChanges || 0),
    last_row_id: typeof rawLastId === "bigint" ? rawLastId : Number(rawLastId || 0),
  };
}

function resolveD1Binding(ctx) {
  const env = ctx && ctx.env && typeof ctx.env === "object" ? ctx.env : null;
  if (!env) return null;
  const bindingName =
    (typeof env.HANABI_D1_BINDING === "string" && env.HANABI_D1_BINDING) ||
    (typeof process !== "undefined" && process.env && process.env.HANABI_D1_BINDING) ||
    "DB";
  const candidate = env[bindingName];
  if (candidate && typeof candidate.prepare === "function") {
    return candidate;
  }
  return null;
}

export function installHanabiServerCaps() {
  if (globalThis.__HANABI_SERVER_CAPS_INSTALLED__ === true) return;
  globalThis.__HANABI_SERVER_CAPS_INSTALLED__ = true;

  // 1. WorkerEnv
  globalThis.__hanabi_cap_env_get = function __hanabi_cap_env_get(key) {
    const k = String(key);
    const ctx = getHanabiRequestContext();
    if (ctx && ctx.env && typeof ctx.env === "object" && typeof ctx.env[k] === "string") {
      return { found: true, value: ctx.env[k] };
    }
    if (
      typeof process !== "undefined" &&
      process.env &&
      Object.prototype.hasOwnProperty.call(process.env, k) &&
      typeof process.env[k] === "string"
    ) {
      return { found: true, value: process.env[k] };
    }
    return { found: false, value: "" };
  };

  // 2. CryptoClock (Web Standard `crypto.getRandomValues` + `crypto.subtle`)
  globalThis.__hanabi_cap_now_unix_ms = function __hanabi_cap_now_unix_ms() {
    return Date.now();
  };

  globalThis.__hanabi_cap_random_hex = function __hanabi_cap_random_hex(byteLen) {
    const n = Number(byteLen);
    const buf = new Uint8Array(n);
    globalThis.crypto.getRandomValues(buf);
    return bytesToHex(buf);
  };

  globalThis.__hanabi_cap_sha256_hex = async function __hanabi_cap_sha256_hex(data) {
    const digest = await globalThis.crypto.subtle.digest("SHA-256", utf8Encoder.encode(String(data)));
    return bytesToHex(new Uint8Array(digest));
  };

  globalThis.__hanabi_cap_hmac_sha256_hex = async function __hanabi_cap_hmac_sha256_hex(secret, message) {
    const rawSecret = utf8Encoder.encode(String(secret));
    // RFC 2104: keys shorter than block size (64B for SHA-256) are right-padded with 0x00;
    // WebCrypto rejects 0-length raw HMAC keys, so a 64-zero-byte buffer preserves exact RFC 2104 output.
    const keyBytes = rawSecret.length > 0 ? rawSecret : new Uint8Array(64);
    const key = await globalThis.crypto.subtle.importKey(
      "raw",
      keyBytes,
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"]
    );
    const sig = await globalThis.crypto.subtle.sign("HMAC", key, utf8Encoder.encode(String(message)));
    return bytesToHex(new Uint8Array(sig));
  };

  // 3. OutboundHttp (Web Standard `fetch` + `AbortSignal.timeout`)
  globalThis.__hanabi_cap_outbound_send = async function __hanabi_cap_outbound_send(rawReq) {
    try {
      const method = String(rawReq.method || "GET").toUpperCase();
      const headers = new Headers();
      if (Array.isArray(rawReq.headers)) {
        for (const h of rawReq.headers) {
          if (h && h.name) headers.append(String(h.name), String(h.value ?? ""));
        }
      }
      const timeoutMs = Math.max(100, Math.min(60000, Number(rawReq.timeout_ms) || 15000));
      const init = {
        method,
        headers,
        redirect: "follow",
        signal: AbortSignal.timeout(timeoutMs),
      };
      if (method !== "GET" && method !== "HEAD" && rawReq.body !== undefined && rawReq.body !== "") {
        init.body = String(rawReq.body);
      }
      const res = await fetch(String(rawReq.url), init);
      const outHeaders = [];
      res.headers.forEach((value, name) => {
        outHeaders.push({ name: String(name).toLowerCase(), value: String(value) });
      });
      const textBody = await res.text();
      return {
        ok: true,
        status: Number(res.status) || 0,
        headers: outHeaders,
        body: textBody,
        error: "",
      };
    } catch (err) {
      return {
        ok: false,
        status: 0,
        headers: [],
        body: "",
        error: err && err.message ? err.message : String(err),
      };
    }
  };

  // 4. SqlDb (Cloudflare D1 `env.DB` + Node.js 24 `node:sqlite` DatabaseSync)
  globalThis.__hanabi_cap_sql_query = async function __hanabi_cap_sql_query(sql, rawParams) {
    try {
      const ctx = getHanabiRequestContext();
      const jsParams = decodeSqlParams(rawParams);
      const d1 = resolveD1Binding(ctx);
      if (d1) {
        const stmt = d1.prepare(String(sql));
        const bound = jsParams.length > 0 ? stmt.bind(...jsParams) : stmt;
        const res = await bound.all();
        const rows = Array.isArray(res) ? res : Array.isArray(res?.results) ? res.results : [];
        return { ok: true, rows: encodeRawSqlRows(rows), error: "" };
      }
      if (ctx && ctx.target === "cloudflare") {
        return {
          ok: false,
          rows: [],
          error: "Missing Cloudflare D1 binding 'DB' on Worker env",
        };
      }
      const db = await getOrOpenNodeSqlite(ctx);
      const rows = db.prepare(String(sql)).all(...jsParams);
      return { ok: true, rows: encodeRawSqlRows(rows), error: "" };
    } catch (err) {
      return {
        ok: false,
        rows: [],
        error: err && err.message ? err.message : String(err),
      };
    }
  };

  globalThis.__hanabi_cap_sql_execute = async function __hanabi_cap_sql_execute(sql, rawParams) {
    try {
      const ctx = getHanabiRequestContext();
      const jsParams = decodeSqlParams(rawParams);
      const d1 = resolveD1Binding(ctx);
      if (d1) {
        const stmt = d1.prepare(String(sql));
        const bound = jsParams.length > 0 ? stmt.bind(...jsParams) : stmt;
        const res = await bound.run();
        const meta = extractExecMeta(res);
        return { ok: true, changes: meta.changes, last_row_id: meta.last_row_id, error: "" };
      }
      if (ctx && ctx.target === "cloudflare") {
        return {
          ok: false,
          changes: 0,
          last_row_id: 0,
          error: "Missing Cloudflare D1 binding 'DB' on Worker env",
        };
      }
      const db = await getOrOpenNodeSqlite(ctx);
      const info = db.prepare(String(sql)).run(...jsParams);
      const meta = extractExecMeta(info);
      return { ok: true, changes: meta.changes, last_row_id: meta.last_row_id, error: "" };
    } catch (err) {
      return {
        ok: false,
        changes: 0,
        last_row_id: 0,
        error: err && err.message ? err.message : String(err),
      };
    }
  };

  globalThis.__hanabi_cap_sql_batch = async function __hanabi_cap_sql_batch(rawStmts) {
    try {
      if (!Array.isArray(rawStmts) || rawStmts.length === 0) {
        return { ok: true, metas: [], error: "" };
      }
      const ctx = getHanabiRequestContext();
      const d1 = resolveD1Binding(ctx);
      if (d1) {
        const prepared = rawStmts.map((s) => {
          const p = decodeSqlParams(s.params);
          const stmt = d1.prepare(String(s.sql));
          return p.length > 0 ? stmt.bind(...p) : stmt;
        });
        const results = await d1.batch(prepared);
        const metas = Array.isArray(results) ? results.map(extractExecMeta) : [];
        return { ok: true, metas, error: "" };
      }
      if (ctx && ctx.target === "cloudflare") {
        return {
          ok: false,
          metas: [],
          error: "Missing Cloudflare D1 binding 'DB' on Worker env",
        };
      }
      const db = await getOrOpenNodeSqlite(ctx);
      db.exec("BEGIN IMMEDIATE");
      try {
        const metas = [];
        for (const s of rawStmts) {
          const p = decodeSqlParams(s.params);
          const info = db.prepare(String(s.sql)).run(...p);
          metas.push(extractExecMeta(info));
        }
        db.exec("COMMIT");
        return { ok: true, metas, error: "" };
      } catch (txErr) {
        try {
          db.exec("ROLLBACK");
        } catch (_) {}
        throw txErr;
      }
    } catch (err) {
      return {
        ok: false,
        metas: [],
        error: err && err.message ? err.message : String(err),
      };
    }
  };
}

installHanabiServerCaps();
