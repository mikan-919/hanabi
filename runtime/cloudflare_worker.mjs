// hanabi cloudflare_worker.mjs — Zero-dependency Cloudflare Module Worker adapter
// supporting Workers Static Assets (`env.ASSETS`), inline asset fallback, multi-header
// preservation (`Set-Cookie`), and concurrency-safe per-request capability context (`env.DB`, secrets).

// @hanabi-bundle-strip-start
import { installHanabiServerCaps, runWithHanabiRequestContext } from "./server_caps.mjs";
// @hanabi-bundle-strip-end

installHanabiServerCaps();

export function createCloudflareWorker(getHandler, inlineAssets = {}) {
  return {
    async fetch(request, env, ctx) {
      const url = new URL(request.url);
      const method = (request.method || "GET").toUpperCase();

      // 1. Static assets: prefer Cloudflare Workers Static Assets binding `env.ASSETS` when present
      //    for known static asset paths, with zero-config inline fallback so single-file Worker bundles
      //    and Node `worker.fetch(new Request(...))` smoke tests work identically.
      if (method === "GET" || method === "HEAD") {
        const inlineEntry = Object.prototype.hasOwnProperty.call(inlineAssets, url.pathname)
          ? inlineAssets[url.pathname]
          : null;

        if (env && env.ASSETS && typeof env.ASSETS.fetch === "function") {
          if (inlineEntry || url.pathname.startsWith("/assets/") || url.pathname === "/favicon.svg") {
            const assetRes = await env.ASSETS.fetch(request);
            if (assetRes && assetRes.status !== 404) {
              return assetRes;
            }
          }
        }

        if (inlineEntry) {
          return new Response(method === "HEAD" ? null : inlineEntry.body, {
            status: 200,
            headers: {
              "content-type": inlineEntry.contentType || "application/octet-stream",
              "cache-control": url.pathname.startsWith("/assets/")
                ? "public, max-age=31536000, immutable"
                : "public, max-age=3600",
            },
          });
        }
      }

      // 2. Hibana SSR, Fullstack Capabilities & Refinement RPC Router execution at the edge
      const handler = typeof getHandler === "function" ? getHandler() : null;
      if (typeof handler !== "function") {
        return new Response("hanabi worker handler is not registered", { status: 503 });
      }

      const headers = [];
      request.headers.forEach((value, name) => {
        headers.push({ name, value });
      });

      const body = method === "GET" || method === "HEAD" ? "" : await request.text();
      const rawRes = await runWithHanabiRequestContext(
        { target: "cloudflare", env: env || {}, executionCtx: ctx || null },
        () =>
          handler({
            method,
            url: request.url,
            headers,
            body,
          })
      );

      const resHeaders = new Headers();
      if (Array.isArray(rawRes.headers)) {
        for (const h of rawRes.headers) {
          if (h && h.name) resHeaders.append(h.name, h.value ?? "");
        }
      }

      return new Response(method === "HEAD" ? null : String(rawRes.body ?? ""), {
        status: Number(rawRes.status) || 200,
        headers: resHeaders,
      });
    },
  };
}
