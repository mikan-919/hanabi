// hanabi browser_dom.mjs — Zero-dependency browser DOM adapter, VNode patch executor,
// input-focus-preserving DOM morpher, and stateful SSE HMR client with compile-error overlay.

const HMR_STATE_KEY = "__HANABI_HMR_STATE__";

function getHmrMap() {
  if (!(globalThis[HMR_STATE_KEY] instanceof Map)) {
    globalThis[HMR_STATE_KEY] = new Map();
  }
  return globalThis[HMR_STATE_KEY];
}

globalThis.__hanabi_hmr_has = function __hanabi_hmr_has(key) {
  return getHmrMap().has(String(key));
};

globalThis.__hanabi_hmr_get = function __hanabi_hmr_get(key) {
  const val = getHmrMap().get(String(key));
  return val === undefined ? "" : String(val);
};

globalThis.__hanabi_hmr_set = function __hanabi_hmr_set(key, val) {
  getHmrMap().set(String(key), String(val));
};

const BOOLEAN_PROPS = new Set(["disabled", "readonly", "required", "checked", "selected"]);

function syncElementAttributes(liveEl, nextEl) {
  const nextNames = new Set();
  for (const attr of Array.from(nextEl.attributes)) {
    nextNames.add(attr.name);
    if (attr.name === "value" && "value" in liveEl) {
      if (liveEl.value !== attr.value) {
        const isFocused = typeof document !== "undefined" && document.activeElement === liveEl;
        const selStart = isFocused && typeof liveEl.selectionStart === "number" ? liveEl.selectionStart : null;
        const selEnd = isFocused && typeof liveEl.selectionEnd === "number" ? liveEl.selectionEnd : null;
        liveEl.value = attr.value;
        if (isFocused && selStart !== null && selEnd !== null) {
          try {
            liveEl.setSelectionRange(selStart, selEnd);
          } catch (_) {}
        }
      }
      liveEl.setAttribute("value", attr.value);
    } else if (attr.name === "checked" && "checked" in liveEl) {
      liveEl.checked = true;
      liveEl.setAttribute("checked", "");
    } else {
      if (liveEl.getAttribute(attr.name) !== attr.value) {
        liveEl.setAttribute(attr.name, attr.value);
      }
      if (BOOLEAN_PROPS.has(attr.name) && attr.name in liveEl) {
        liveEl[attr.name] = true;
      }
    }
  }
  for (const attr of Array.from(liveEl.attributes)) {
    if (!nextNames.has(attr.name)) {
      liveEl.removeAttribute(attr.name);
      if (BOOLEAN_PROPS.has(attr.name) && attr.name in liveEl) {
        liveEl[attr.name] = false;
      }
    }
  }
}

function morphDomNode(liveNode, nextNode) {
  if (liveNode.nodeType !== nextNode.nodeType) {
    liveNode.replaceWith(nextNode.cloneNode(true));
    return;
  }
  if (liveNode.nodeType === 3) {
    if (liveNode.textContent !== nextNode.textContent) {
      liveNode.textContent = nextNode.textContent;
    }
    return;
  }
  if (liveNode.nodeType !== 1) {
    return;
  }
  if (liveNode.tagName !== nextNode.tagName) {
    liveNode.replaceWith(nextNode.cloneNode(true));
    return;
  }
  syncElementAttributes(liveNode, nextNode);
  morphChildNodes(liveNode, nextNode);
}

function morphChildNodes(liveParent, nextParent) {
  const liveKids = Array.from(liveParent.childNodes);
  const nextKids = Array.from(nextParent.childNodes);
  const common = Math.min(liveKids.length, nextKids.length);
  for (let i = 0; i < common; i++) {
    morphDomNode(liveKids[i], nextKids[i]);
  }
  for (let i = common; i < nextKids.length; i++) {
    liveParent.appendChild(nextKids[i].cloneNode(true));
  }
  for (let i = liveKids.length - 1; i >= nextKids.length; i--) {
    liveParent.removeChild(liveKids[i]);
  }
}

function resolveTargetNode(root, pathArr) {
  let cur = root;
  for (let i = 0; i < pathArr.length; i++) {
    if (!cur || !cur.childNodes) return null;
    const idx = Number(pathArr[i]);
    cur = cur.childNodes[idx] || null;
  }
  return cur;
}

globalThis.__hanabi_dom_mount_html = function __hanabi_dom_mount_html(selector, html) {
  if (typeof document === "undefined") return;
  const root = document.querySelector(selector);
  if (!root) return;

  if (root.dataset.hanabiMounted === "1" && root.childNodes.length > 0) {
    const tpl = document.createElement("template");
    tpl.innerHTML = html;
    morphChildNodes(root, tpl.content);
  } else {
    root.innerHTML = html;
    root.dataset.hanabiMounted = "1";
  }
};

globalThis.__hanabi_dom_apply_patches = function __hanabi_dom_apply_patches(selector, patches) {
  if (typeof document === "undefined" || !Array.isArray(patches)) return;
  const root = document.querySelector(selector);
  if (!root) return;

  for (const patch of patches) {
    const pathArr = Array.isArray(patch.path) ? patch.path : [];
    const target = pathArr.length === 0 ? root.firstElementChild || root : resolveTargetNode(root.firstElementChild || root, pathArr);
    if (!target) continue;

    switch (patch.op) {
      case "replace_html": {
        const tpl = document.createElement("template");
        tpl.innerHTML = patch.value;
        if (target === root) {
          root.innerHTML = patch.value;
        } else {
          target.replaceWith(...Array.from(tpl.content.childNodes));
        }
        break;
      }
      case "set_text": {
        target.textContent = patch.value;
        break;
      }
      case "set_attr": {
        if (target.nodeType !== 1) break;
        const name = patch.name;
        const val = patch.value;
        if (name === "value" && "value" in target) {
          if (target.value !== val) {
            const isFocused = document.activeElement === target;
            const s0 = isFocused && typeof target.selectionStart === "number" ? target.selectionStart : null;
            const s1 = isFocused && typeof target.selectionEnd === "number" ? target.selectionEnd : null;
            target.value = val;
            if (isFocused && s0 !== null && s1 !== null) {
              try {
                target.setSelectionRange(s0, s1);
              } catch (_) {}
            }
          }
          target.setAttribute("value", val);
        } else if (name === "checked" && "checked" in target) {
          const on = val === "true" || val === "";
          target.checked = on;
          if (on) target.setAttribute("checked", "");
          else target.removeAttribute("checked");
        } else if (BOOLEAN_PROPS.has(name) && val === "true") {
          target.setAttribute(name, "");
          if (name in target) target[name] = true;
        } else {
          target.setAttribute(name, val);
        }
        break;
      }
      case "remove_attr": {
        if (target.nodeType !== 1) break;
        target.removeAttribute(patch.name);
        if (BOOLEAN_PROPS.has(patch.name) && patch.name in target) {
          target[patch.name] = false;
        }
        break;
      }
      case "set_event": {
        if (target.nodeType === 1) {
          target.setAttribute("data-hb-on-" + patch.name, patch.value);
        }
        break;
      }
      case "remove_event": {
        if (target.nodeType === 1) {
          target.removeAttribute("data-hb-on-" + patch.name);
        }
        break;
      }
      case "append_html": {
        const tpl = document.createElement("template");
        tpl.innerHTML = patch.value;
        target.appendChild(tpl.content);
        break;
      }
      case "remove_child": {
        const idx = Number(patch.index);
        if (target.childNodes && target.childNodes[idx]) {
          target.removeChild(target.childNodes[idx]);
        }
        break;
      }
    }
  }
};

const DELEGATED_EVENTS = ["click", "input", "change", "submit", "keydown"];

globalThis.__hanabi_dom_bind_dispatcher = function __hanabi_dom_bind_dispatcher(selector, dispatch) {
  if (typeof document === "undefined") return;
  const root = document.querySelector(selector);
  if (!root) return;
  root.__hanabiDispatch = dispatch;

  if (root.__hanabiDelegatedBound) return;
  root.__hanabiDelegatedBound = true;

  for (const kind of DELEGATED_EVENTS) {
    root.addEventListener(kind, (event) => {
      const attrName = "data-hb-on-" + kind;
      const el = event.target && typeof event.target.closest === "function"
        ? event.target.closest("[" + attrName + "]")
        : null;
      if (!el || !root.contains(el)) return;
      if (kind === "submit") {
        event.preventDefault();
      }
      const handlerId = el.getAttribute(attrName) || "";
      let value = "";
      if (el.tagName === "FORM" && typeof FormData !== "undefined") {
        const entries = {};
        for (const [k, v] of new FormData(el).entries()) {
          entries[k] = String(v);
        }
        value = JSON.stringify(entries);
      } else if ("value" in el && el.value !== undefined) {
        value = String(el.value);
      } else if (event.target && "value" in event.target && event.target.value !== undefined) {
        value = String(event.target.value);
      }
      const checked = Boolean(
        ("checked" in el ? el.checked : undefined) ??
        (event.target && "checked" in event.target ? event.target.checked : false)
      );
      const key = typeof event.key === "string" ? event.key : "";
      if (typeof root.__hanabiDispatch === "function") {
        root.__hanabiDispatch({
          handler_id: handlerId,
          value,
          checked,
          key,
        });
      }
    });
  }
};

globalThis.__hanabi_browser_fetch = async function __hanabi_browser_fetch(method, url, headers, body) {
  const hdrObj = {};
  if (Array.isArray(headers)) {
    for (const h of headers) {
      if (h && h.name) hdrObj[h.name] = h.value ?? "";
    }
  }
  const upper = String(method || "GET").toUpperCase();
  const init = {
    method: upper,
    headers: hdrObj,
  };
  if (upper !== "GET" && upper !== "HEAD" && body !== undefined && body !== "") {
    init.body = body;
  }
  const res = await fetch(url, init);
  const text = await res.text();
  return {
    status: res.status,
    ok: res.ok,
    body: text,
  };
};

globalThis.__hanabi_clipboard_write = async function __hanabi_clipboard_write(text) {
  try {
    if (typeof navigator !== "undefined" && navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(String(text));
      return true;
    }
  } catch (_) {}
  try {
    if (typeof document !== "undefined") {
      const ta = document.createElement("textarea");
      ta.value = String(text);
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      const ok = document.execCommand("copy");
      document.body.removeChild(ta);
      return Boolean(ok);
    }
  } catch (_) {}
  return false;
};

const OVERLAY_ID = "__hanabi_error_overlay";

function clearCompileErrorOverlay() {
  if (typeof document === "undefined") return;
  const el = document.getElementById(OVERLAY_ID);
  if (el) el.remove();
}

function showCompileErrorOverlay(errPayload) {
  if (typeof document === "undefined") return;
  clearCompileErrorOverlay();
  const overlay = document.createElement("div");
  overlay.id = OVERLAY_ID;
  overlay.setAttribute(
    "style",
    [
      "position:fixed",
      "inset:0",
      "z-index:2147483647",
      "background:rgba(7,8,13,0.88)",
      "backdrop-filter:blur(10px)",
      "display:flex",
      "align-items:center",
      "justify-content:center",
      "padding:24px",
      "font-family:ui-monospace,'JetBrains Mono',monospace",
      "color:#f8fafc",
    ].join(";")
  );

  const card = document.createElement("div");
  card.setAttribute(
    "style",
    [
      "max-width:860px",
      "width:100%",
      "background:#111422",
      "border:1px solid rgba(255,84,112,0.55)",
      "border-radius:14px",
      "box-shadow:0 24px 64px rgba(0,0,0,0.65)",
      "overflow:hidden",
    ].join(";")
  );

  const header = document.createElement("div");
  header.setAttribute(
    "style",
    "display:flex;align-items:center;justify-content:space-between;padding:14px 20px;background:rgba(255,84,112,0.14);border-bottom:1px solid rgba(255,84,112,0.3);"
  );

  const title = document.createElement("div");
  title.setAttribute("style", "font-weight:700;color:#ff5470;font-size:14px;");
  title.textContent = `hanabi compile error · ${errPayload.phase || "hibana-check"} (${errPayload.file || "src"})`;

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.textContent = "Dismiss (ESC)";
  closeBtn.setAttribute(
    "style",
    "background:rgba(255,255,255,0.08);color:#e2e8f0;border:1px solid rgba(255,255,255,0.16);border-radius:6px;padding:5px 10px;cursor:pointer;font-size:12px;"
  );
  closeBtn.addEventListener("click", clearCompileErrorOverlay);

  header.appendChild(title);
  header.appendChild(closeBtn);

  const pre = document.createElement("pre");
  pre.setAttribute(
    "style",
    "margin:0;padding:20px;white-space:pre-wrap;word-break:break-word;font-size:13px;line-height:1.6;color:#fde68a;max-height:70vh;overflow:auto;"
  );
  pre.textContent = String(errPayload.message || "Unknown compile error");

  const footer = document.createElement("div");
  footer.setAttribute(
    "style",
    "padding:10px 20px;background:rgba(255,255,255,0.03);border-top:1px solid rgba(255,255,255,0.07);font-size:12px;color:#94a3b8;"
  );
  footer.textContent = "Fix and save the .hb file — hanabi will automatically dismiss this overlay and hot-patch your UI state.";

  card.appendChild(header);
  card.appendChild(pre);
  card.appendChild(footer);
  overlay.appendChild(card);
  document.body.appendChild(overlay);
}

export function connectHanabiHmr() {
  if (typeof window === "undefined" || typeof EventSource === "undefined") return;
  if (window.__HANABI_HMR_CONNECTED__) return;
  window.__HANABI_HMR_CONNECTED__ = true;

  const es = new EventSource("/__hanabi_hmr");

  es.addEventListener("client-update", async (ev) => {
    clearCompileErrorOverlay();
    try {
      const data = JSON.parse(ev.data || "{}");
      const url = data.clientUrl || `/assets/client.mjs?v=${Date.now()}`;
      await import(url);
    } catch (err) {
      console.error("[hanabi hmr] failed to hot-import client bundle:", err);
    }
  });

  es.addEventListener("server-update", async () => {
    clearCompileErrorOverlay();
  });

  es.addEventListener("clear-error", () => {
    clearCompileErrorOverlay();
  });

  es.addEventListener("compile-error", (ev) => {
    try {
      const data = JSON.parse(ev.data || "{}");
      showCompileErrorOverlay(data);
    } catch (_) {
      showCompileErrorOverlay({ message: ev.data });
    }
  });

  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape") clearCompileErrorOverlay();
  });
}

if (typeof window !== "undefined" && window.__HANABI_DEV_HMR__ === true) {
  connectHanabiHmr();
}
