#!/usr/bin/env node
// hanabi dev_server.mjs — Fullstack zero-dependency HMR dev server & composable HMR controller:
// 1. <50ms incremental client rebuild + SSE `client-update` (stateful Signal & focus-preserving VNode HMR)
// 2. Zero-downtime atomic server ESM hot-swap (`?v=<seq>`) + SSE `server-update` live SSR DOM/head/<style> morphing
// 3. Recursive `src/**/*.{hb,sql}` (+ optional `db/` & `migrations/` `.sql`) watching & hashing
// 4. Live `public/` CSS & static asset watching with `css-update` zero-flash `<link rel="stylesheet">` hot-swap
// 5. Non-crashing browser diagnostic overlay via SSE `compile-error` on refinement proof / syntax errors
// 6. Composable `createHanabiHmrController` middleware for custom Node HTTP hosts

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { execFile } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";
import { buildNodeOutHeaders, readRequestBody, tryServeStaticFile } from "./node_host.mjs";
import {
  closeAllHanabiSqliteConnections,
  installHanabiServerCaps,
  runWithHanabiRequestContext,
  setHanabiDefaultAppDir,
} from "./server_caps.mjs";

installHanabiServerCaps();

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_FRAMEWORK_DIR = path.resolve(__dirname, "..");

function parseCliArgs(argv) {
  let appDir = ".";
  let port = Number(process.env.PORT || 3000);
  let host = process.env.HOST || "127.0.0.1";
  let hibanaBin = process.env.HIBANA_BIN || "hibana";
  let frameworkDir = process.env.HANABI_HOME || DEFAULT_FRAMEWORK_DIR;

  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if ((a === "--app-dir" || a === "-d") && argv[i + 1]) {
      appDir = argv[++i];
    } else if ((a === "--port" || a === "-p") && argv[i + 1]) {
      port = Number(argv[++i]);
    } else if (a === "--host" && argv[i + 1]) {
      host = argv[++i];
    } else if (a === "--hibana" && argv[i + 1]) {
      hibanaBin = argv[++i];
    } else if (a === "--framework-dir" && argv[i + 1]) {
      frameworkDir = argv[++i];
    } else if (!a.startsWith("-") && appDir === ".") {
      appDir = a;
    }
  }
  return {
    appDir: path.resolve(appDir),
    port,
    host,
    hibanaBin,
    frameworkDir: path.resolve(frameworkDir),
  };
}

function runHibanaBuildJs(hibanaBin, entryFile, outFile) {
  return new Promise((resolve) => {
    const t0 = performance.now();
    execFile(
      hibanaBin,
      ["build", "-t", "js", entryFile, "-o", outFile],
      { timeout: 15000 },
      (err, stdout, stderr) => {
        const elapsedMs = Math.round((performance.now() - t0) * 10) / 10;
        if (err) {
          resolve({
            ok: false,
            elapsedMs,
            message: (stderr || stdout || err.message || "Compilation failed").trim(),
          });
        } else {
          resolve({ ok: true, elapsedMs, message: "" });
        }
      }
    );
  });
}

function ensureFrameworkLink(appDir, frameworkDir) {
  const srcDir = path.join(appDir, "src");
  const targetHanabi = path.join(frameworkDir, "src", "hanabi");
  const linkPath = path.join(srcDir, "hanabi");
  if (!fs.existsSync(srcDir) || !fs.existsSync(targetHanabi)) return;
  try {
    fs.lstatSync(linkPath);
  } catch (_) {
    const rel = path.relative(srcDir, targetHanabi);
    fs.symlinkSync(rel, linkPath, "dir");
  }
}

const IGNORED_DIR_NAMES = new Set([".git", "dist", ".hanabi", "node_modules", ".wrangler"]);

function isTrackedSourceFile(name) {
  if (!name || name.startsWith(".")) return false;
  if (name.endsWith("_test.hb")) return false;
  return name.endsWith(".hb") || name.endsWith(".sql");
}

function hashDirectoryRecursive(baseDir, curDir, hash, { isSrcRoot = false, onlySql = false } = {}) {
  if (!fs.existsSync(curDir)) return;
  let entries;
  try {
    entries = fs.readdirSync(curDir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
  } catch (_) {
    return;
  }
  for (const ent of entries) {
    if (ent.name.startsWith(".") || IGNORED_DIR_NAMES.has(ent.name)) continue;
    if (isSrcRoot && ent.name === "hanabi") continue;
    const full = path.join(curDir, ent.name);
    let stat;
    try {
      const lstat = fs.lstatSync(full);
      if (lstat.isSymbolicLink() && ent.name === "hanabi") continue;
      stat = fs.statSync(full);
    } catch (_) {
      continue;
    }
    if (stat.isDirectory()) {
      hashDirectoryRecursive(baseDir, full, hash, { isSrcRoot: false, onlySql });
    } else if (stat.isFile()) {
      const matches = onlySql ? ent.name.endsWith(".sql") : isTrackedSourceFile(ent.name);
      if (!matches) continue;
      const rel = path.relative(baseDir, full).replace(/\\/g, "/");
      hash.update(rel);
      hash.update("\0");
      try {
        hash.update(fs.readFileSync(full));
      } catch (_) {}
      hash.update("\0");
    }
  }
}

export function hashSourceTree(appDir) {
  const h = crypto.createHash("sha256");
  const srcDir = path.join(appDir, "src");
  hashDirectoryRecursive(appDir, srcDir, h, { isSrcRoot: true, onlySql: false });
  for (const extraSqlDir of ["db", "migrations", "sql"]) {
    const dir = path.join(appDir, extraSqlDir);
    if (fs.existsSync(dir)) {
      hashDirectoryRecursive(appDir, dir, h, { isSrcRoot: false, onlySql: true });
    }
  }
  return h.digest("hex");
}

export function snapshotPublicFiles(publicDir) {
  const map = new Map();
  function walk(curDir) {
    if (!fs.existsSync(curDir)) return;
    let entries;
    try {
      entries = fs.readdirSync(curDir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
    } catch (_) {
      return;
    }
    for (const ent of entries) {
      if (ent.name.startsWith(".")) continue;
      const full = path.join(curDir, ent.name);
      let stat;
      try {
        stat = fs.statSync(full);
      } catch (_) {
        continue;
      }
      if (stat.isDirectory()) {
        walk(full);
      } else if (stat.isFile()) {
        const rel = "/" + path.relative(publicDir, full).replace(/\\/g, "/");
        try {
          const digest = crypto.createHash("sha256").update(fs.readFileSync(full)).digest("hex");
          map.set(rel, digest);
        } catch (_) {}
      }
    }
  }
  walk(publicDir);
  return map;
}

function createRecursiveTreeWatcher(rootDir, { skipHanabiRoot = false } = {}, onEvent) {
  const watchers = new Map();
  let closed = false;

  function shouldIgnoreRel(rel) {
    if (!rel) return false;
    const parts = rel.replace(/\\/g, "/").split("/");
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i];
      if (!p) continue;
      if (p.startsWith(".") || IGNORED_DIR_NAMES.has(p)) return true;
      if (skipHanabiRoot && i === 0 && p === "hanabi") return true;
    }
    return false;
  }

  function attachFallbackPerDir(dir) {
    if (closed || watchers.has(dir) || !fs.existsSync(dir)) return;
    let entries = [];
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true });
    } catch (_) {
      return;
    }
    try {
      const w = fs.watch(dir, (evt, filename) => {
        if (closed) return;
        const name = filename ? String(filename) : "";
        const full = name ? path.join(dir, name) : dir;
        const rel = path.relative(rootDir, full).replace(/\\/g, "/");
        if (shouldIgnoreRel(rel)) return;
        try {
          if (name && fs.existsSync(full) && fs.statSync(full).isDirectory()) {
            attachFallbackPerDir(full);
          }
        } catch (_) {}
        onEvent(evt, rel || name);
      });
      watchers.set(dir, w);
    } catch (_) {
      return;
    }
    for (const ent of entries) {
      if (ent.name.startsWith(".") || IGNORED_DIR_NAMES.has(ent.name)) continue;
      if (skipHanabiRoot && dir === rootDir && ent.name === "hanabi") continue;
      const full = path.join(dir, ent.name);
      try {
        const lstat = fs.lstatSync(full);
        if (lstat.isSymbolicLink() && ent.name === "hanabi") continue;
        if (fs.statSync(full).isDirectory()) {
          attachFallbackPerDir(full);
        }
      } catch (_) {}
    }
  }

  if (fs.existsSync(rootDir)) {
    try {
      const w = fs.watch(rootDir, { recursive: true }, (evt, filename) => {
        if (closed) return;
        const rel = filename ? String(filename).replace(/\\/g, "/") : "";
        if (shouldIgnoreRel(rel)) return;
        onEvent(evt, rel);
      });
      watchers.set(rootDir, w);
    } catch (_) {
      attachFallbackPerDir(rootDir);
    }
  }

  return {
    close() {
      closed = true;
      for (const w of watchers.values()) {
        try {
          w.close();
        } catch (_) {}
      }
      watchers.clear();
    },
  };
}

export async function createHanabiHmrController(opts) {
  const appDir = path.resolve(opts.appDir || ".");
  const hibanaBin = opts.hibanaBin || process.env.HIBANA_BIN || "hibana";
  const frameworkDir = path.resolve(opts.frameworkDir || process.env.HANABI_HOME || DEFAULT_FRAMEWORK_DIR);
  const compileServer = opts.compileServer !== false;

  const srcDir = path.join(appDir, "src");
  const publicDir = opts.publicDir ? path.resolve(opts.publicDir) : path.join(appDir, "public");
  const cacheDir = path.join(appDir, ".hanabi");
  fs.mkdirSync(cacheDir, { recursive: true });

  setHanabiDefaultAppDir(appDir);
  ensureFrameworkLink(appDir, frameworkDir);

  const serverEntry = opts.serverEntry ? path.resolve(opts.serverEntry) : path.join(srcDir, "server.hb");
  const clientEntry = opts.clientEntry ? path.resolve(opts.clientEntry) : path.join(srcDir, "client.hb");
  const browserRuntimeSrc = fs.readFileSync(path.join(frameworkDir, "runtime", "browser_dom.mjs"), "utf8");

  if (compileServer && !fs.existsSync(serverEntry)) {
    throw new Error(`Missing server entry: ${serverEntry}`);
  }

  let seq = 0;
  let activeServerHandler = null;
  let activeClientBundleJs = `${browserRuntimeSrc}\nglobalThis.__HANABI_DEV_HMR__ = true;\nconnectHanabiHmr();\n`;
  let lastCompileError = null;
  const sseClients = new Set();

  function broadcastSse(event, payload) {
    const frame = `event: ${event}\ndata: ${JSON.stringify(payload)}\n\n`;
    for (const clientRes of Array.from(sseClients)) {
      try {
        clientRes.write(frame);
      } catch (_) {
        sseClients.delete(clientRes);
      }
    }
  }

  function classifyChangedSource(changedFile) {
    if (!changedFile || changedFile === "initial") {
      return { isClientOnly: false, isServerOnly: false };
    }
    const norm = String(changedFile).replace(/\\/g, "/");
    const relFromSrc = path.isAbsolute(norm)
      ? path.relative(srcDir, norm).replace(/\\/g, "/")
      : norm;

    // Top-level src/client.hb affects only the browser Island bundle.
    if (relFromSrc === "client.hb") {
      return { isClientOnly: true, isServerOnly: false };
    }
    // Top-level src/server.hb or any .sql schema/query module affects only the server bundle
    // (Client Islands never access SqlDb at compile time).
    if (relFromSrc === "server.hb" || norm.endsWith(".sql")) {
      return { isClientOnly: false, isServerOnly: true };
    }
    // Shared/UI modules (src/shared.hb, src/components.hb, src/styles.hb, src/ui/*.hb)
    // recompile BOTH server SSR and client Island bundles in lockstep!
    return { isClientOnly: false, isServerOnly: false };
  }

  async function compileAndHotSwap({ changedFile = "initial" } = {}) {
    const nextSeq = ++seq;
    const t0 = performance.now();
    const { isClientOnly, isServerOnly } = classifyChangedSource(changedFile);

    // 1. Compile client.hb if present and relevant
    let nextClientJs = activeClientBundleJs;
    let clientRebuilt = false;
    if (fs.existsSync(clientEntry) && !isServerOnly) {
      const clientRawOut = path.join(cacheDir, `client.v${nextSeq}.raw.mjs`);
      const cRes = await runHibanaBuildJs(hibanaBin, clientEntry, clientRawOut);
      if (!cRes.ok) {
        try { fs.unlinkSync(clientRawOut); } catch (_) {}
        lastCompileError = {
          phase: "client-compile",
          file: path.relative(appDir, clientEntry),
          message: cRes.message,
          timestamp: Date.now(),
        };
        console.error(`[hanabi dev] client compile error (${cRes.elapsedMs}ms):\n${cRes.message}`);
        broadcastSse("compile-error", lastCompileError);
        return { ok: false, error: lastCompileError };
      }
      const compiledClientCode = fs.readFileSync(clientRawOut, "utf8");
      try { fs.unlinkSync(clientRawOut); } catch (_) {}
      nextClientJs = [
        "// hanabi dev client bundle (browser_dom + compiled client.hb)",
        "globalThis.__HANABI_DEV_HMR__ = true;",
        browserRuntimeSrc,
        compiledClientCode,
        "connectHanabiHmr();",
      ].join("\n");
      clientRebuilt = true;
    }

    // 2. Compile & hot-import server.hb if relevant (preserving live node:sqlite pool!)
    let serverRebuilt = false;
    if (compileServer && (!isClientOnly || activeServerHandler === null)) {
      const serverOut = path.join(cacheDir, `server.v${nextSeq}.mjs`);
      const sRes = await runHibanaBuildJs(hibanaBin, serverEntry, serverOut);
      if (!sRes.ok) {
        try { fs.unlinkSync(serverOut); } catch (_) {}
        lastCompileError = {
          phase: "server-compile",
          file: path.relative(appDir, serverEntry),
          message: sRes.message,
          timestamp: Date.now(),
        };
        console.error(`[hanabi dev] server compile error (${sRes.elapsedMs}ms):\n${sRes.message}`);
        broadcastSse("compile-error", lastCompileError);
        return { ok: false, error: lastCompileError };
      }

      let capturedHandler = null;
      globalThis.__hanabi_register_server = (fn) => {
        capturedHandler = fn;
      };
      try {
        await import(pathToFileURL(serverOut).href + `?v=${nextSeq}`);
      } finally {
        try { fs.unlinkSync(serverOut); } catch (_) {}
      }
      if (typeof capturedHandler === "function") {
        activeServerHandler = capturedHandler;
      }
      serverRebuilt = true;
    }

    activeClientBundleJs = nextClientJs;
    const hadError = lastCompileError !== null;
    lastCompileError = null;
    const totalMs = Math.round((performance.now() - t0) * 10) / 10;

    if (hadError) {
      broadcastSse("clear-error", { version: nextSeq });
    }
    if (changedFile !== "initial") {
      // Emit `server-update` BEFORE `client-update` so the browser's serialized HMR queue
      // first morphs the outer SSR shell + `<head>` `<style>` tags (leaving mounted Island roots intact)
      // and immediately follows up by hot-importing `/assets/client.mjs?v=<seq>` into those Islands!
      if (serverRebuilt) {
        broadcastSse("server-update", {
          version: nextSeq,
          elapsedMs: totalMs,
          file: String(changedFile),
        });
      }
      if (clientRebuilt) {
        broadcastSse("client-update", {
          version: nextSeq,
          elapsedMs: totalMs,
          clientUrl: `/assets/client.mjs?v=${nextSeq}`,
          file: String(changedFile),
        });
      }
      console.log(`[hanabi dev] HMR v${nextSeq} (${changedFile}) rebuilt in ${totalMs}ms`);
    }
    return { ok: true, version: nextSeq, elapsedMs: totalMs };
  }

  const initialBuild = await compileAndHotSwap({ changedFile: "initial" });
  if (!initialBuild.ok) {
    throw new Error(`Initial compilation failed:\n${initialBuild.error.message}`);
  }

  let lastSrcDigest = hashSourceTree(appDir);
  let lastPublicMap = snapshotPublicFiles(publicDir);
  let debounceTimer = null;
  let pendingFile = "src";
  let buildInFlight = false;
  let queuedFile = null;

  async function triggerRebuild(filename) {
    const nextDigest = hashSourceTree(appDir);
    if (nextDigest === lastSrcDigest) return;
    lastSrcDigest = nextDigest;

    if (buildInFlight) {
      queuedFile = filename || "src";
      return;
    }
    buildInFlight = true;
    try {
      await compileAndHotSwap({ changedFile: filename || "src" });
    } finally {
      buildInFlight = false;
      if (queuedFile !== null) {
        const nextQueued = queuedFile;
        queuedFile = null;
        await compileAndHotSwap({ changedFile: nextQueued });
      }
    }
  }

  let publicDebounceTimer = null;
  function checkPublicChanges() {
    const nextMap = snapshotPublicFiles(publicDir);
    const changedPaths = [];
    for (const [urlPath, digest] of nextMap.entries()) {
      if (lastPublicMap.get(urlPath) !== digest) {
        changedPaths.push(urlPath);
      }
    }
    for (const oldPath of lastPublicMap.keys()) {
      if (!nextMap.has(oldPath)) {
        changedPaths.push(oldPath);
      }
    }
    lastPublicMap = nextMap;
    if (changedPaths.length === 0) return;

    const cssChanges = changedPaths.filter((p) => p.toLowerCase().endsWith(".css"));
    const otherChanges = changedPaths.filter((p) => !p.toLowerCase().endsWith(".css"));

    for (const cssPath of cssChanges) {
      const nextSeq = ++seq;
      broadcastSse("css-update", {
        version: nextSeq,
        path: cssPath,
      });
      console.log(`[hanabi dev] CSS HMR v${nextSeq} (${cssPath})`);
    }
    if (otherChanges.length > 0) {
      const nextSeq = ++seq;
      broadcastSse("public-update", {
        version: nextSeq,
        paths: otherChanges,
      });
      console.log(`[hanabi dev] Asset HMR v${nextSeq} (${otherChanges.join(", ")})`);
    }
  }

  const activeWatchers = [];

  function scheduleSrcRebuild(relFile) {
    if (!relFile) return;
    const base = path.basename(relFile);
    if (!isTrackedSourceFile(base)) return;
    // If multiple files change inside one debounce window, promote to shared rebuild if different files touched
    if (debounceTimer && pendingFile && pendingFile !== relFile) {
      pendingFile = "src";
    } else {
      pendingFile = relFile;
    }
    if (debounceTimer) clearTimeout(debounceTimer);
    debounceTimer = setTimeout(() => {
      const target = pendingFile;
      pendingFile = "src";
      debounceTimer = null;
      triggerRebuild(target);
    }, 20);
  }

  activeWatchers.push(
    createRecursiveTreeWatcher(srcDir, { skipHanabiRoot: true }, (_evt, rel) => {
      scheduleSrcRebuild(rel);
    })
  );

  for (const extraSqlDir of ["db", "migrations", "sql"]) {
    const dir = path.join(appDir, extraSqlDir);
    if (fs.existsSync(dir)) {
      activeWatchers.push(
        createRecursiveTreeWatcher(dir, { skipHanabiRoot: false }, (_evt, rel) => {
          if (rel && rel.endsWith(".sql")) {
            scheduleSrcRebuild(`${extraSqlDir}/${rel}`);
          }
        })
      );
    }
  }

  let publicWatcherAttached = false;
  function ensurePublicWatcher() {
    if (publicWatcherAttached || !fs.existsSync(publicDir)) return;
    publicWatcherAttached = true;
    activeWatchers.push(
      createRecursiveTreeWatcher(publicDir, { skipHanabiRoot: false }, () => {
        if (publicDebounceTimer) clearTimeout(publicDebounceTimer);
        publicDebounceTimer = setTimeout(() => {
          publicDebounceTimer = null;
          checkPublicChanges();
        }, 20);
      })
    );
  }
  ensurePublicWatcher();

  // Watch top-level appDir lightly in case `public/`, `db/`, or `migrations/` is created after `hanabi dev` starts
  try {
    const rootWatcher = fs.watch(appDir, (_evt, filename) => {
      const name = filename ? String(filename) : "";
      if (name === "public" && !publicWatcherAttached && fs.existsSync(publicDir)) {
        ensurePublicWatcher();
        checkPublicChanges();
      }
    });
    activeWatchers.push({ close: () => rootWatcher.close() });
  } catch (_) {}

  function handleHmrAndAssets(req, res, parsedUrl = null) {
    const reqHost = req.headers.host || "127.0.0.1";
    const parsed = parsedUrl || new URL(req.url || "/", `http://${reqHost}`);

    if (parsed.pathname === "/__hanabi_hmr") {
      res.writeHead(200, {
        "content-type": "text/event-stream; charset=utf-8",
        "cache-control": "no-cache, no-transform",
        connection: "keep-alive",
      });
      res.write(`event: connected\ndata: ${JSON.stringify({ version: seq })}\n\n`);
      if (lastCompileError) {
        res.write(`event: compile-error\ndata: ${JSON.stringify(lastCompileError)}\n\n`);
      }
      sseClients.add(res);
      req.on("close", () => sseClients.delete(res));
      return true;
    }

    if (parsed.pathname === "/assets/client.mjs") {
      const buf = Buffer.from(activeClientBundleJs, "utf8");
      res.writeHead(200, {
        "content-type": "text/javascript; charset=utf-8",
        "cache-control": "no-store",
        "content-length": buf.byteLength,
      });
      res.end(req.method === "HEAD" ? undefined : buf);
      return true;
    }

    if (
      (req.method === "GET" || req.method === "HEAD") &&
      tryServeStaticFile(publicDir, parsed.pathname, res, {
        cacheControl: "no-cache",
        headOnly: req.method === "HEAD",
      })
    ) {
      return true;
    }

    return false;
  }

  function injectDevClientScript(bodyStr, contentType) {
    if (contentType && contentType.includes("text/html") && !bodyStr.includes("/assets/client.mjs")) {
      const scriptTag = '<script type="module" src="/assets/client.mjs"></script>';
      if (bodyStr.includes("</body>")) {
        return bodyStr.replace("</body>", `${scriptTag}</body>`);
      }
      return bodyStr + scriptTag;
    }
    return bodyStr;
  }

  function close() {
    if (debounceTimer) clearTimeout(debounceTimer);
    if (publicDebounceTimer) clearTimeout(publicDebounceTimer);
    for (const w of activeWatchers) {
      try {
        w.close();
      } catch (_) {}
    }
    activeWatchers.length = 0;
    for (const c of sseClients) {
      try {
        c.end();
      } catch (_) {}
    }
    sseClients.clear();
  }

  return {
    initialBuild,
    getVersion: () => seq,
    getServerHandler: () => activeServerHandler,
    getClientBundleJs: () => activeClientBundleJs,
    broadcastSse,
    compileAndHotSwap,
    handleHmrAndAssets,
    injectDevClientScript,
    close,
  };
}

export async function startDevServer(opts) {
  const { appDir, port, host, hibanaBin, frameworkDir } = opts;
  const hmr = await createHanabiHmrController({
    appDir,
    hibanaBin,
    frameworkDir,
    compileServer: true,
  });

  const server = http.createServer(async (req, res) => {
    try {
      const reqHost = req.headers.host || `${host}:${port}`;
      const parsed = new URL(req.url || "/", `http://${reqHost}`);

      if (hmr.handleHmrAndAssets(req, res, parsed)) {
        return;
      }

      const activeServerHandler = hmr.getServerHandler();
      if (typeof activeServerHandler !== "function") {
        res.writeHead(503, { "content-type": "text/plain; charset=utf-8" });
        res.end("hanabi dev server has no active handler");
        return;
      }

      const headers = [];
      for (const [k, v] of Object.entries(req.headers)) {
        if (Array.isArray(v)) {
          headers.push({ name: k, value: k.toLowerCase() === "cookie" ? v.join("; ") : v.join(", ") });
        } else if (typeof v === "string") {
          headers.push({ name: k, value: v });
        }
      }
      const method = req.method || "GET";
      const body = method === "GET" || method === "HEAD" ? "" : await readRequestBody(req);
      const rawRes = await runWithHanabiRequestContext(
        { target: "node", env: process.env, appDir },
        () =>
          activeServerHandler({
            method,
            url: parsed.href,
            headers,
            body,
          })
      );

      const { outHeaders, contentType } = buildNodeOutHeaders(rawRes.headers);
      const bodyStr = hmr.injectDevClientScript(String(rawRes.body ?? ""), contentType);

      if (req.headers["x-hanabi-hmr"] === "1" && !outHeaders["cache-control"]) {
        outHeaders["cache-control"] = "no-store";
      }

      const outBuf = Buffer.from(bodyStr, "utf8");
      outHeaders["content-length"] = outBuf.byteLength;
      res.writeHead(Number(rawRes.status) || 200, outHeaders);
      res.end(method === "HEAD" ? undefined : outBuf);
    } catch (err) {
      res.writeHead(500, { "content-type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          ok: false,
          error: "dev_server_runtime_error",
          message: err && err.message ? err.message : String(err),
        })
      );
    }
  });

  function shutdownCleanly() {
    hmr.close();
    closeAllHanabiSqliteConnections();
  }

  process.once("SIGTERM", () => {
    shutdownCleanly();
    server.close(() => process.exit(0));
  });
  process.once("SIGINT", () => {
    shutdownCleanly();
    server.close(() => process.exit(0));
  });

  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, () => {
      const addr = server.address();
      const actualPort = typeof addr === "object" && addr ? addr.port : port;
      console.log(
        `[hanabi dev] ready on http://${host}:${actualPort} (compiled in ${hmr.initialBuild.elapsedMs}ms)`
      );
      resolve({
        server,
        port: actualPort,
        hmr,
        close: () =>
          new Promise((r) => {
            shutdownCleanly();
            server.close(() => r());
          }),
      });
    });
  });
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  startDevServer(parseCliArgs(process.argv.slice(2))).catch((err) => {
    console.error(`[hanabi dev] fatal: ${err && err.message ? err.message : String(err)}`);
    process.exit(1);
  });
}
