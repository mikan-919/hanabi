#!/usr/bin/env node
// hanabi dev_server.mjs — Fullstack zero-dependency HMR dev server:
// 1. <50ms incremental client rebuild + SSE `client-update` (stateful Signal & focus-preserving VNode HMR)
// 2. Zero-downtime atomic server ESM hot-swap (`?v=<seq>`) without dropping TCP listener or node:sqlite state
// 3. Non-crashing browser diagnostic overlay via SSE `compile-error` on refinement proof / syntax errors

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

function hashDirectoryHb(srcDir) {
  const h = crypto.createHash("sha256");
  if (!fs.existsSync(srcDir)) return "";
  const entries = fs.readdirSync(srcDir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
  for (const ent of entries) {
    if (ent.name === "hanabi" || ent.name.startsWith(".")) continue;
    const full = path.join(srcDir, ent.name);
    if (ent.isFile() && ent.name.endsWith(".hb")) {
      h.update(ent.name);
      h.update(fs.readFileSync(full));
    }
  }
  return h.digest("hex");
}

export async function startDevServer(opts) {
  const { appDir, port, host, hibanaBin, frameworkDir } = opts;
  const srcDir = path.join(appDir, "src");
  const publicDir = path.join(appDir, "public");
  const cacheDir = path.join(appDir, ".hanabi");
  fs.mkdirSync(cacheDir, { recursive: true });

  setHanabiDefaultAppDir(appDir);
  ensureFrameworkLink(appDir, frameworkDir);

  const serverEntry = path.join(srcDir, "server.hb");
  const clientEntry = path.join(srcDir, "client.hb");
  const browserRuntimeSrc = fs.readFileSync(path.join(frameworkDir, "runtime", "browser_dom.mjs"), "utf8");

  if (!fs.existsSync(serverEntry)) {
    throw new Error(`Missing server entry: ${serverEntry}`);
  }

  let seq = 0;
  let activeServerHandler = null;
  let activeClientBundleJs = `${browserRuntimeSrc}\nwindow.__HANABI_DEV_HMR__ = true;\nconnectHanabiHmr();\n`;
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

  async function compileAndHotSwap({ changedFile = "initial" } = {}) {
    const nextSeq = ++seq;
    const t0 = performance.now();

    const isClientOnly =
      changedFile !== "initial" &&
      path.basename(changedFile) === "client.hb";
    const isServerOnly =
      changedFile !== "initial" &&
      path.basename(changedFile) === "server.hb";

    // 1. Compile client.hb if present and relevant
    let nextClientJs = activeClientBundleJs;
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
    }

    // 2. Compile & hot-import server.hb if relevant (preserving live node:sqlite pool!)
    if (!isClientOnly || activeServerHandler === null) {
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
    }

    activeClientBundleJs = nextClientJs;
    const hadError = lastCompileError !== null;
    lastCompileError = null;
    const totalMs = Math.round((performance.now() - t0) * 10) / 10;

    if (hadError) {
      broadcastSse("clear-error", { version: nextSeq });
    }
    if (changedFile !== "initial") {
      if (!isServerOnly && fs.existsSync(clientEntry)) {
        broadcastSse("client-update", {
          version: nextSeq,
          elapsedMs: totalMs,
          clientUrl: `/assets/client.mjs?v=${nextSeq}`,
        });
      }
      if (!isClientOnly) {
        broadcastSse("server-update", {
          version: nextSeq,
          elapsedMs: totalMs,
        });
      }
      console.log(`[hanabi dev] HMR v${nextSeq} (${path.basename(changedFile)}) rebuilt in ${totalMs}ms`);
    }
    return { ok: true, version: nextSeq, elapsedMs: totalMs };
  }

  const initialBuild = await compileAndHotSwap({ changedFile: "initial" });
  if (!initialBuild.ok) {
    throw new Error(`Initial compilation failed:\n${initialBuild.error.message}`);
  }

  let lastSrcDigest = hashDirectoryHb(srcDir);
  let debounceTimer = null;
  let pendingFile = "src";
  let buildInFlight = false;
  let queuedRebuild = false;

  async function triggerRebuild(filename) {
    const nextDigest = hashDirectoryHb(srcDir);
    if (nextDigest === lastSrcDigest) return;
    lastSrcDigest = nextDigest;

    if (buildInFlight) {
      queuedRebuild = true;
      return;
    }
    buildInFlight = true;
    try {
      await compileAndHotSwap({ changedFile: filename || "src" });
    } finally {
      buildInFlight = false;
      if (queuedRebuild) {
        queuedRebuild = false;
        await compileAndHotSwap({ changedFile: filename || "src" });
      }
    }
  }

  const watcher = fs.watch(srcDir, (_eventType, filename) => {
    if (!filename || !String(filename).endsWith(".hb") || String(filename).endsWith("_test.hb")) {
      return;
    }
    pendingFile = String(filename);
    if (debounceTimer) clearTimeout(debounceTimer);
    debounceTimer = setTimeout(() => {
      triggerRebuild(pendingFile);
    }, 20);
  });

  const server = http.createServer(async (req, res) => {
    try {
      const reqHost = req.headers.host || `${host}:${port}`;
      const parsed = new URL(req.url || "/", `http://${reqHost}`);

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
        return;
      }

      if (parsed.pathname === "/assets/client.mjs") {
        const buf = Buffer.from(activeClientBundleJs, "utf8");
        res.writeHead(200, {
          "content-type": "text/javascript; charset=utf-8",
          "cache-control": "no-store",
          "content-length": buf.byteLength,
        });
        res.end(req.method === "HEAD" ? undefined : buf);
        return;
      }

      if ((req.method === "GET" || req.method === "HEAD") && tryServeStaticFile(publicDir, parsed.pathname, res)) {
        return;
      }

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

      let bodyStr = String(rawRes.body ?? "");
      if (contentType.includes("text/html") && !bodyStr.includes("/assets/client.mjs")) {
        const scriptTag = '<script type="module" src="/assets/client.mjs"></script>';
        if (bodyStr.includes("</body>")) {
          bodyStr = bodyStr.replace("</body>", `${scriptTag}</body>`);
        } else {
          bodyStr += scriptTag;
        }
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
    if (debounceTimer) clearTimeout(debounceTimer);
    try { watcher.close(); } catch (_) {}
    for (const c of sseClients) {
      try { c.end(); } catch (_) {}
    }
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
        `[hanabi dev] ready on http://${host}:${actualPort} (compiled in ${initialBuild.elapsedMs}ms)`
      );
      resolve({
        server,
        port: actualPort,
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
