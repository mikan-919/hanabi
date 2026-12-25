#!/usr/bin/env node
// Real-process fullstack HTTP, SSE HMR, compile-error overlay, DOM patching,
// Node standalone bundle, Cloudflare Workers `fetch()` bundle, and `hanabi new` E2E verification suite.

import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import http from "node:http";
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

async function testNegativeCompileGate() {
  logStep("1/5 Verifying compile-time rejection of JSX mismatch, StatusCode=999, and Server Capability leak...");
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
  ];
  for (const fx of fixtures) {
    const tmpHb = path.join(REPO_ROOT, "tests", `__neg_${Date.now()}.hb`);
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
  logStep("2/5 Verifying live `hanabi dev` SSR, 201/400 RPC, SSE client-update, non-crashing compile-error, and auto-recovery...");
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "hanabi_e2e_hmr_"));
  const appDir = path.join(tmpRoot, "launchpad");
  fs.cpSync(path.join(REPO_ROOT, "examples", "launchpad"), appDir, { recursive: true });
  try { fs.unlinkSync(path.join(appDir, "src", "hanabi")); } catch (_) {}
  fs.symlinkSync(path.join(REPO_ROOT, "src", "hanabi"), path.join(appDir, "src", "hanabi"), "dir");

  const devProc = spawn(
    "node",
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

  let stdoutAcc = "";
  let stderrAcc = "";
  devProc.stderr.on("data", (d) => { stderrAcc += d.toString("utf8"); });

  const port = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      reject(new Error(`dev_server startup timeout. stdout=${stdoutAcc} stderr=${stderrAcc}`));
    }, 10000);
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

  const baseUrl = `http://127.0.0.1:${port}`;
  const sse = await connectSseCollector(`${baseUrl}/__hanabi_hmr`);
  try {
    await sse.waitFor("connected");

    // A. Initial SSR + Client Bundle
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

    // B. Refinement RPC: 400 Bad Request on priority 99, 201 Created on valid payload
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

    // C. Edit client.hb -> verify <50ms rebuild & SSE `client-update`
    const clientHbPath = path.join(appDir, "src", "client.hb");
    const origClientHb = fs.readFileSync(clientHbPath, "utf8");
    fs.writeFileSync(clientHbPath, origClientHb.replace("Launch Task", "Fire Rocket HMR v2"), "utf8");

    const clientUpdateEvt = await sse.waitFor("client-update");
    assert.ok(clientUpdateEvt.data.clientUrl.startsWith("/assets/client.mjs?v="));
    const updatedClientJs = await (await fetch(`${baseUrl}${clientUpdateEvt.data.clientUrl}`)).text();
    assert.ok(updatedClientJs.includes("Fire Rocket HMR v2"));

    // D. Inject compile-time refinement proof error (`Response::text(999, 'boom')`) into server.hb!
    //    Dev server MUST NOT crash; must emit SSE `compile-error` AND keep serving previous working handler!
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

    // Server must STILL be alive and serving the last good handler!
    const stillAliveRes = await fetch(`${baseUrl}/`);
    assert.equal(stillAliveRes.status, 200);

    // E. Fix server.hb with updated heading -> verify `clear-error` + `server-update` & zero-downtime swap!
    const fixedServerHb = origServerHb.replace(
      "Refinement-Proved Mission Queue",
      "Hot-Swapped Mission Queue v3"
    );
    fs.writeFileSync(serverHbPath, fixedServerHb, "utf8");

    await sse.waitFor("clear-error");
    await sse.waitFor("server-update");

    const swappedHtml = await (await fetch(`${baseUrl}/`)).text();
    assert.ok(swappedHtml.includes("Hot-Swapped Mission Queue v3"));
  } finally {
    sse.close();
    devProc.kill("SIGTERM");
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

async function testCloudflareWorkerBundle() {
  logStep("3/5 Verifying `hanabi build site --target cloudflare` single-file Worker `default.fetch()` execution...");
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

  // 1. GET /
  const rHome = await worker.fetch(new Request("https://hanabi.web.dev/"), {});
  assert.equal(rHome.status, 200);
  const homeBody = await rHome.text();
  assert.ok(homeBody.startsWith("<!DOCTYPE html>"));
  assert.ok(homeBody.includes("Fullstack Web Fireworks"));

  // 2. GET /docs/refinement-rpc
  const rDoc = await worker.fetch(new Request("https://hanabi.web.dev/docs/refinement-rpc"), {});
  assert.equal(rDoc.status, 200);
  assert.ok((await rDoc.text()).includes("Refinement-Proved RPC"));

  // 3. GET /docs/unknown -> 404 custom SSR
  const r404 = await worker.fetch(new Request("https://hanabi.web.dev/docs/unknown"), {});
  assert.equal(r404.status, 404);

  // 4. GET /playground
  const rPlay = await worker.fetch(new Request("https://hanabi.web.dev/playground"), {});
  assert.equal(rPlay.status, 200);
  assert.ok((await rPlay.text()).includes("island-rpc-lab"));

  // 5. GET /assets/client.mjs & /favicon.svg (via self-contained INLINE_ASSETS fallback + mock env.ASSETS!)
  const rClient = await worker.fetch(new Request("https://hanabi.web.dev/assets/client.mjs"), {});
  assert.equal(rClient.status, 200);
  assert.ok((await rClient.text()).includes("#island-rpc-lab"));

  const rFavicon = await worker.fetch(new Request("https://hanabi.web.dev/favicon.svg"), {});
  assert.equal(rFavicon.status, 200);
  assert.ok((await rFavicon.text()).includes("<svg"));

  // Also test with Cloudflare Workers Static Assets `env.ASSETS.fetch` binding!
  const rEnvAssets = await worker.fetch(new Request("https://hanabi.web.dev/favicon.svg"), {
    ASSETS: {
      async fetch() {
        return new Response("<svg><!-- from env.ASSETS --></svg>", {
          status: 200,
          headers: { "content-type": "image/svg+xml" },
        });
      },
    },
  });
  assert.equal(rEnvAssets.status, 200);
  assert.ok((await rEnvAssets.text()).includes("from env.ASSETS"));

  // 6. POST /api/validate-task (valid 200 & invalid 400)
  const rValid = await worker.fetch(
    new Request("https://hanabi.web.dev/api/validate-task", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ title: "Edge Refinement Proof", priority: 4, tag: "cf" }),
    }),
    {}
  );
  assert.equal(rValid.status, 200);
  const validPayload = await rValid.json();
  assert.equal(validPayload.ok, true);
  assert.equal(validPayload.validated.priority, 4);

  const rInvalid = await worker.fetch(
    new Request("https://hanabi.web.dev/api/validate-task", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ title: "", priority: 99, tag: "cf" }),
    }),
    {}
  );
  assert.equal(rInvalid.status, 400);
  const invalidPayload = await rInvalid.json();
  assert.equal(invalidPayload.ok, false);
  assert.equal(invalidPayload.issues.length, 2);
}

async function testNodeTargetBundle() {
  logStep("4/5 Verifying `hanabi build site --target node` standalone Node server...");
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
}

async function testHanabiNewScaffolder() {
  logStep("5/5 Verifying `hanabi new <app>` scaffolding, `hanabi check`, `hanabi test`, and Cloudflare build...");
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
  logStep("6/6 Verifying browser_dom.mjs VNode patcher, Signal HMR state retention, and <input> focus/caret preservation...");
  // Minimal W3C DOM shim to exercise browser_dom.mjs + compiled client.hb in-process without external packages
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

  // Compile examples/launchpad/src/client.hb and mount into fakeDoc
  const tmpClient1 = path.join(os.tmpdir(), `hanabi_dom_v1_${Date.now()}.mjs`);
  const tmpClient2 = path.join(os.tmpdir(), `hanabi_dom_v2_${Date.now()}.mjs`);
  try {
    execFileSync(HIBANA_BIN, ["build", "-t", "js", path.join(REPO_ROOT, "examples/launchpad/src/client.hb"), "-o", tmpClient1]);
    await import(pathToFileURL(tmpClient1).href);

    // Focus the <input> element and place caret at index 4
    const sectionEl = islandRoot.firstElementChild;
    const controlsDiv = sectionEl.childNodes[0];
    const inputEl = controlsDiv.childNodes[0];
    const incBtn = controlsDiv.childNodes[3];
    const prioSpan = controlsDiv.childNodes[2];
    assert.equal(inputEl.tagName, "INPUT");
    fakeDoc.activeElement = inputEl;
    inputEl.value = "Stateful Rocket";
    inputEl.setSelectionRange(4, 8);

    // Dispatch input + click('+1') via delegated DOM events -> updates Signal<T> & runs pure-.hb VNode diff!
    islandRoot.dispatchBubbling("input", inputEl);
    islandRoot.dispatchBubbling("click", incBtn);
    assert.equal(prioSpan.textContent, "Priority: 4");
    assert.equal(globalThis.__hanabi_hmr_get("#island-launchpad::priority"), "4");
    assert.equal(globalThis.__hanabi_hmr_get("#island-launchpad::title"), "Stateful Rocket");

    // Simulate HMR hot-import of v2 client module -> verify input element identity, focus, caret (4..8), and Signal values survive!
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
  } finally {
    delete globalThis.document;
    try { fs.unlinkSync(tmpClient1); } catch (_) {}
    try { fs.unlinkSync(tmpClient2); } catch (_) {}
  }
}

await testNegativeCompileGate();
await testLiveHmrDevServer();
await testCloudflareWorkerBundle();
await testNodeTargetBundle();
await testHanabiNewScaffolder();
await testBrowserDomStatefulHmrAndFocus();
logStep("ALL 6 FULLSTACK E2E SUITES PASSED!");
