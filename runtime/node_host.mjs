// hanabi node_host.mjs — Zero-dependency standalone Node.js HTTP server adapter.

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
// @hanabi-bundle-strip-start
import {
  installHanabiServerCaps,
  runWithHanabiRequestContext,
  setHanabiDefaultAppDir,
} from "./server_caps.mjs";
// @hanabi-bundle-strip-end

installHanabiServerCaps();

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".md": "text/markdown; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".webp": "image/webp",
  ".ico": "image/x-icon",
  ".wasm": "application/wasm",
  ".txt": "text/plain; charset=utf-8",
};

export function guessMimeType(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  return MIME_TYPES[ext] || "application/octet-stream";
}

export function buildNodeOutHeaders(rawHeaders) {
  const outHeaders = {};
  const keyByLower = new Map();
  let contentType = "";

  if (Array.isArray(rawHeaders)) {
    for (const h of rawHeaders) {
      if (!h || !h.name) continue;
      const rawName = String(h.name);
      const lower = rawName.toLowerCase();
      const value = String(h.value ?? "");
      if (lower === "content-type") contentType = value;

      const canonical = lower === "set-cookie" ? "set-cookie" : keyByLower.get(lower) || rawName;
      keyByLower.set(lower, canonical);

      if (Object.prototype.hasOwnProperty.call(outHeaders, canonical)) {
        const prev = outHeaders[canonical];
        if (Array.isArray(prev)) {
          prev.push(value);
        } else {
          outHeaders[canonical] = [prev, value];
        }
      } else if (lower === "set-cookie") {
        outHeaders[canonical] = [value];
      } else {
        outHeaders[canonical] = value;
      }
    }
  }

  return {
    outHeaders,
    contentType,
    hasContentLength: keyByLower.has("content-length"),
  };
}

export function tryServeStaticFile(publicDir, urlPathname, res, opts = undefined) {
  if (!publicDir || !urlPathname || urlPathname === "/") return false;
  let decodedPath = urlPathname;
  try {
    decodedPath = decodeURIComponent(urlPathname);
  } catch (_) {
    return false;
  }
  const rootResolved = path.resolve(publicDir);
  const candidate = path.resolve(rootResolved, "." + decodedPath);
  if (candidate !== rootResolved && !candidate.startsWith(rootResolved + path.sep)) {
    return false;
  }
  try {
    const stat = fs.statSync(candidate);
    if (!stat.isFile()) return false;
    const data = fs.readFileSync(candidate);
    const cacheControl =
      opts && typeof opts.cacheControl === "string"
        ? opts.cacheControl
        : decodedPath.startsWith("/assets/")
          ? "public, max-age=3600"
          : "public, max-age=300";
    res.writeHead(200, {
      "content-type": guessMimeType(candidate),
      "content-length": data.byteLength,
      "cache-control": cacheControl,
    });
    if (opts && opts.headOnly) {
      res.end();
    } else {
      res.end(data);
    }
    return true;
  } catch (_) {
    return false;
  }
}

export function readRequestBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (chunk) => chunks.push(chunk));
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

export function createNodeRequestListener(getHandler, publicDir, appDir = null) {
  return async (req, res) => {
    try {
      const host = req.headers.host || "127.0.0.1";
      const rawUrl = req.url || "/";
      const parsed = new URL(rawUrl, `http://${host}`);

      if ((req.method === "GET" || req.method === "HEAD") && tryServeStaticFile(publicDir, parsed.pathname, res)) {
        return;
      }

      const handler = typeof getHandler === "function" ? getHandler() : null;
      if (typeof handler !== "function") {
        res.writeHead(503, { "content-type": "text/plain; charset=utf-8" });
        res.end("hanabi server handler is not registered");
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
          handler({
            method,
            url: parsed.href,
            headers,
            body,
          })
      );

      const { outHeaders, hasContentLength } = buildNodeOutHeaders(rawRes.headers);
      const outBody = Buffer.from(String(rawRes.body ?? ""), "utf8");
      if (!hasContentLength) {
        outHeaders["content-length"] = outBody.byteLength;
      }
      res.writeHead(Number(rawRes.status) || 200, outHeaders);
      if (method === "HEAD") {
        res.end();
      } else {
        res.end(outBody);
      }
    } catch (err) {
      res.writeHead(500, { "content-type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          ok: false,
          error: "internal_server_error",
          message: err && err.message ? err.message : String(err),
        })
      );
    }
  };
}

export function startNodeServer({ handler, port = 3000, host = "0.0.0.0", publicDir = null, appDir = null } = {}) {
  const bundleDir = path.dirname(fileURLToPath(import.meta.url));
  const resolvedPublic = publicDir || path.join(bundleDir, "public");
  const resolvedAppDir = appDir || path.resolve(bundleDir, "..");
  setHanabiDefaultAppDir(resolvedAppDir);
  const server = http.createServer(createNodeRequestListener(() => handler, resolvedPublic, resolvedAppDir));
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, () => {
      const addr = server.address();
      const actualPort = typeof addr === "object" && addr ? addr.port : port;
      console.log(`[hanabi] listening on http://${host === "0.0.0.0" ? "127.0.0.1" : host}:${actualPort}`);
      resolve({ server, port: actualPort });
    });
  });
}
