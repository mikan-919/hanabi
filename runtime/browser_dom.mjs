// hanabi browser_dom.mjs — Zero-dependency browser DOM adapter, VNode patch executor,
// input-focus-preserving DOM morpher, live SSR shell/head/style HMR morpher, CSS hot-swapper,
// and stateful SSE HMR client with compile-error overlay.

const HMR_STATE_KEY = "__HANABI_HMR_STATE__";
const OVERLAY_ID = "__hanabi_error_overlay";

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

function isMountedIslandNode(node) {
  if (!node || node.nodeType !== 1) return false;
  if (node.dataset && node.dataset.hanabiMounted === "1") return true;
  if (typeof node.getAttribute === "function" && node.getAttribute("data-hanabi-mounted") === "1") {
    return true;
  }
  return false;
}

function isHmrProtectedBodyChild(node) {
  if (!node || node.nodeType !== 1) return false;
  if (node.id === OVERLAY_ID || (typeof node.getAttribute === "function" && node.getAttribute("id") === OVERLAY_ID)) {
    return true;
  }
  if (String(node.tagName || "").toUpperCase() === "SCRIPT") {
    return true;
  }
  return false;
}

function syncElementAttributes(liveEl, nextEl, { preserveMountedAttr = false } = {}) {
  const nextNames = new Set();
  for (const attr of Array.from(nextEl.attributes || [])) {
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
  for (const attr of Array.from(liveEl.attributes || [])) {
    if (preserveMountedAttr && attr.name === "data-hanabi-mounted") {
      continue;
    }
    if (!nextNames.has(attr.name)) {
      liveEl.removeAttribute(attr.name);
      if (BOOLEAN_PROPS.has(attr.name) && attr.name in liveEl) {
        liveEl[attr.name] = false;
      }
    }
  }
  if (preserveMountedAttr) {
    if (liveEl.dataset) liveEl.dataset.hanabiMounted = "1";
    if (typeof liveEl.setAttribute === "function") {
      liveEl.setAttribute("data-hanabi-mounted", "1");
    }
  }
}

function getElementKey(node) {
  if (!node || node.nodeType !== 1) return null;
  if (typeof node.getAttribute === "function") {
    const id = node.getAttribute("id");
    if (id) return `id:${id}`;
    const key = node.getAttribute("data-hb-key");
    if (key) return `key:${key}`;
  }
  if (node.id) return `id:${node.id}`;
  return null;
}

function morphDomNode(liveNode, nextNode, opts = undefined) {
  const preserveIslands = Boolean(opts && opts.preserveIslands);
  if (liveNode.nodeType !== nextNode.nodeType) {
    if (preserveIslands && isMountedIslandNode(liveNode)) {
      return;
    }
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
    if (preserveIslands && isMountedIslandNode(liveNode)) {
      return;
    }
    liveNode.replaceWith(nextNode.cloneNode(true));
    return;
  }
  if (preserveIslands && isMountedIslandNode(liveNode)) {
    syncElementAttributes(liveNode, nextNode, { preserveMountedAttr: true });
    return;
  }
  syncElementAttributes(liveNode, nextNode);
  morphChildNodes(liveNode, nextNode, opts);
}

function collectMountedIslandsById(root) {
  const out = new Map();
  function visit(node) {
    if (!node || !node.childNodes) return;
    for (const child of Array.from(node.childNodes)) {
      if (child && child.nodeType === 1) {
        if (isMountedIslandNode(child)) {
          const id = (typeof child.getAttribute === "function" && child.getAttribute("id")) || child.id;
          if (id) out.set(id, child);
        }
        visit(child);
      }
    }
  }
  visit(root);
  return out;
}

function morphChildNodes(liveParent, nextParent, opts = undefined) {
  const skipProtectedBody = Boolean(opts && opts.skipProtectedBody);
  const preserveIslands = Boolean(opts && opts.preserveIslands);

  const rawLiveKids = Array.from(liveParent.childNodes || []);
  const liveKids = skipProtectedBody
    ? rawLiveKids.filter((n) => !isHmrProtectedBodyChild(n))
    : rawLiveKids;
  const rawNextKids = Array.from(nextParent.childNodes || []);
  const nextKids = skipProtectedBody
    ? rawNextKids.filter((n) => !(n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "SCRIPT"))
    : rawNextKids;

  if (preserveIslands) {
    // Key-aware reconciliation so mounted Island containers (e.g. `#island-launchpad`) keep exact
    // DOM identity, event delegation, and live `<input>` focus even if SSR siblings are inserted/removed above them.
    const keyedLive = new Map();
    for (const child of liveKids) {
      const k = getElementKey(child);
      if (k) keyedLive.set(k, child);
    }

    const usedLive = new Set();
    let unkeyedCursor = 0;
    const desiredOrder = [];

    for (const nextChild of nextKids) {
      const nextKey = getElementKey(nextChild);
      let matched = null;
      if (nextKey && keyedLive.has(nextKey)) {
        const candidate = keyedLive.get(nextKey);
        if (!usedLive.has(candidate)) {
          matched = candidate;
        }
      } else {
        while (unkeyedCursor < liveKids.length) {
          const candidate = liveKids[unkeyedCursor++];
          if (usedLive.has(candidate)) continue;
          const candKey = getElementKey(candidate);
          if (candKey && nextKids.some((nk) => getElementKey(nk) === candKey)) {
            continue;
          }
          matched = candidate;
          break;
        }
      }

      if (matched) {
        usedLive.add(matched);
        if (matched.nodeType !== nextChild.nodeType || (matched.nodeType === 1 && matched.tagName !== nextChild.tagName)) {
          if (isMountedIslandNode(matched)) {
            desiredOrder.push(matched);
          } else {
            const replacement = nextChild.cloneNode(true);
            desiredOrder.push(replacement);
          }
        } else {
          morphDomNode(matched, nextChild, { preserveIslands: true });
          desiredOrder.push(matched);
        }
      } else {
        desiredOrder.push(nextChild.cloneNode(true));
      }
    }

    for (const oldChild of liveKids) {
      if (!desiredOrder.includes(oldChild) && oldChild.parentNode === liveParent) {
        liveParent.removeChild(oldChild);
      }
    }

    const anchorProtected = skipProtectedBody
      ? rawLiveKids.find((n) => isHmrProtectedBodyChild(n) && n.parentNode === liveParent) || null
      : null;

    if (typeof liveParent.insertBefore === "function") {
      let currentNonProtected = Array.from(liveParent.childNodes || []).filter(
        (n) => !(skipProtectedBody && isHmrProtectedBodyChild(n))
      );

      for (let i = 0; i < desiredOrder.length; i++) {
        const want = desiredOrder[i];
        const curAtIdx = currentNonProtected[i] || null;
        if (curAtIdx === want) continue;
        liveParent.insertBefore(want, curAtIdx || anchorProtected);
        currentNonProtected = Array.from(liveParent.childNodes || []).filter(
          (n) => !(skipProtectedBody && isHmrProtectedBodyChild(n))
        );
      }
    } else {
      const protectedTail = skipProtectedBody
        ? Array.from(liveParent.childNodes || []).filter((n) => isHmrProtectedBodyChild(n))
        : [];
      for (const n of Array.from(liveParent.childNodes || [])) {
        liveParent.removeChild(n);
      }
      for (const want of desiredOrder) {
        liveParent.appendChild(want);
      }
      for (const prot of protectedTail) {
        liveParent.appendChild(prot);
      }
    }
    return;
  }

  const common = Math.min(liveKids.length, nextKids.length);
  for (let i = 0; i < common; i++) {
    morphDomNode(liveKids[i], nextKids[i], opts);
  }
  for (let i = common; i < nextKids.length; i++) {
    liveParent.appendChild(nextKids[i].cloneNode(true));
  }
  for (let i = liveKids.length - 1; i >= nextKids.length; i--) {
    liveParent.removeChild(liveKids[i]);
  }
}

function stripCacheBustQuery(rawHref) {
  if (!rawHref) return "";
  try {
    const base = typeof window !== "undefined" && window.location && window.location.href
      ? window.location.href
      : "http://127.0.0.1/";
    const u = new URL(rawHref, base);
    u.searchParams.delete("__hb_hmr");
    return u.pathname + (u.search ? u.search : "");
  } catch (_) {
    return String(rawHref).replace(/([?&])__hb_hmr=[^&]*(&|$)/, (_m, p1, p2) => (p2 === "&" ? p1 : ""));
  }
}

function buildCacheBustedHref(rawHref, version) {
  const verToken = String(version ?? Date.now());
  try {
    const base = typeof window !== "undefined" && window.location && window.location.href
      ? window.location.href
      : "http://127.0.0.1/";
    const u = new URL(rawHref, base);
    if (typeof window !== "undefined" && window.location && u.origin !== window.location.origin) {
      return rawHref;
    }
    u.searchParams.set("__hb_hmr", verToken);
    if (rawHref.startsWith("http://") || rawHref.startsWith("https://")) {
      return u.href;
    }
    return u.pathname + u.search + u.hash;
  } catch (_) {
    const clean = stripCacheBustQuery(rawHref);
    const sep = clean.includes("?") ? "&" : "?";
    return `${clean}${sep}__hb_hmr=${encodeURIComponent(verToken)}`;
  }
}

function parseFullHtmlForHmr(html) {
  if (typeof DOMParser !== "undefined") {
    const doc = new DOMParser().parseFromString(html, "text/html");
    return {
      htmlEl: doc.documentElement || null,
      headEl: doc.head || null,
      bodyEl: doc.body || null,
    };
  }
  if (typeof document === "undefined" || typeof document.createElement !== "function") {
    return { htmlEl: null, headEl: null, bodyEl: null };
  }
  const headMatch = html.match(/<head([^>]*)>([\s\S]*?)<\/head>/i);
  const bodyMatch = html.match(/<body([^>]*)>([\s\S]*?)<\/body>/i);
  const htmlOpenMatch = html.match(/<html([^>]*)>/i);

  let htmlEl = null;
  if (htmlOpenMatch) {
    const tpl = document.createElement("template");
    tpl.innerHTML = `<div${htmlOpenMatch[1]}></div>`;
    htmlEl = tpl.content.childNodes[0] || null;
  }
  let headEl = null;
  if (headMatch) {
    headEl = document.createElement("head");
    headEl.innerHTML = headMatch[2];
  }
  let bodyEl = null;
  if (bodyMatch) {
    const tplAttr = document.createElement("template");
    tplAttr.innerHTML = `<body${bodyMatch[1]}></body>`;
    bodyEl = tplAttr.content.childNodes[0] || document.createElement("body");
    bodyEl.innerHTML = bodyMatch[2];
  }
  return { htmlEl, headEl, bodyEl };
}

function syncDocumentHead(liveHead, nextHead) {
  if (!liveHead || !nextHead) return;

  // 1. Update <title>
  const nextTitleEl = Array.from(nextHead.childNodes || []).find(
    (n) => n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "TITLE"
  );
  if (nextTitleEl) {
    let liveTitleEl = Array.from(liveHead.childNodes || []).find(
      (n) => n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "TITLE"
    );
    if (liveTitleEl) {
      if (liveTitleEl.textContent !== nextTitleEl.textContent) {
        liveTitleEl.textContent = nextTitleEl.textContent;
      }
    } else {
      liveHead.appendChild(nextTitleEl.cloneNode(true));
    }
    if (typeof document !== "undefined" && "title" in document) {
      document.title = nextTitleEl.textContent;
    }
  }

  // 2. Sync <style> elements in-place (preserving CSS transition continuity & zero flash)
  const liveStyles = Array.from(liveHead.childNodes || []).filter(
    (n) => n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "STYLE"
  );
  const nextStyles = Array.from(nextHead.childNodes || []).filter(
    (n) => n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "STYLE"
  );
  const commonStyles = Math.min(liveStyles.length, nextStyles.length);
  for (let i = 0; i < commonStyles; i++) {
    syncElementAttributes(liveStyles[i], nextStyles[i]);
    if (liveStyles[i].textContent !== nextStyles[i].textContent) {
      liveStyles[i].textContent = nextStyles[i].textContent;
    }
  }
  for (let i = commonStyles; i < nextStyles.length; i++) {
    liveHead.appendChild(nextStyles[i].cloneNode(true));
  }
  for (let i = liveStyles.length - 1; i >= nextStyles.length; i--) {
    liveHead.removeChild(liveStyles[i]);
  }

  // 3. Sync <meta> tags (by name / property / charset)
  const metaKey = (el) => {
    const charset = el.getAttribute("charset");
    if (charset !== null) return "charset";
    const name = el.getAttribute("name");
    if (name) return `name:${name}`;
    const prop = el.getAttribute("property");
    if (prop) return `property:${prop}`;
    const httpEquiv = el.getAttribute("http-equiv");
    if (httpEquiv) return `http-equiv:${httpEquiv}`;
    return null;
  };
  const liveMetas = new Map();
  for (const n of Array.from(liveHead.childNodes || [])) {
    if (n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "META") {
      const k = metaKey(n);
      if (k) liveMetas.set(k, n);
    }
  }
  const seenMetaKeys = new Set();
  for (const n of Array.from(nextHead.childNodes || [])) {
    if (n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "META") {
      const k = metaKey(n);
      if (!k) continue;
      seenMetaKeys.add(k);
      if (liveMetas.has(k)) {
        syncElementAttributes(liveMetas.get(k), n);
      } else {
        liveHead.appendChild(n.cloneNode(true));
      }
    }
  }
  for (const [k, el] of liveMetas.entries()) {
    if (!seenMetaKeys.has(k)) {
      liveHead.removeChild(el);
    }
  }

  // 4. Sync <link> tags (by rel + normalized href without HMR query)
  const linkKey = (el) => {
    const rel = el.getAttribute("rel") || "";
    const href = stripCacheBustQuery(el.getAttribute("href") || "");
    return `${rel}::${href}`;
  };
  const liveLinks = new Map();
  for (const n of Array.from(liveHead.childNodes || [])) {
    if (n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "LINK") {
      liveLinks.set(linkKey(n), n);
    }
  }
  const seenLinkKeys = new Set();
  for (const n of Array.from(nextHead.childNodes || [])) {
    if (n && n.nodeType === 1 && String(n.tagName || "").toUpperCase() === "LINK") {
      const k = linkKey(n);
      seenLinkKeys.add(k);
      if (!liveLinks.has(k)) {
        liveHead.appendChild(n.cloneNode(true));
      }
    }
  }
  for (const [k, el] of liveLinks.entries()) {
    if (!seenLinkKeys.has(k)) {
      liveHead.removeChild(el);
    }
  }
}

export function applyHanabiServerHtmlString(html) {
  if (typeof document === "undefined" || !html) return false;
  const { htmlEl, headEl, bodyEl } = parseFullHtmlForHmr(String(html));
  if (!bodyEl || !document.body) return false;

  if (htmlEl && document.documentElement) {
    syncElementAttributes(document.documentElement, htmlEl);
  }
  if (headEl && document.head) {
    syncDocumentHead(document.head, headEl);
  }

  // Preserve mounted Client Islands even if they moved deeper/shallower in the SSR layout tree!
  const islandsBefore = collectMountedIslandsById(document.body);

  syncElementAttributes(document.body, bodyEl);
  morphChildNodes(document.body, bodyEl, {
    preserveIslands: true,
    skipProtectedBody: true,
  });

  // If an Island moved across different container depths during an SSR layout refactor,
  // re-attach the original mounted Island node (preserving Signal listeners & focused <input>!)
  // into any unmounted placeholder sharing the same `#id`.
  for (const [id, liveIsland] of islandsBefore.entries()) {
    if (document.body.contains && document.body.contains(liveIsland)) continue;
    const placeholder = typeof document.getElementById === "function"
      ? document.getElementById(id)
      : document.querySelector
        ? document.querySelector(`#${id}`)
        : null;
    if (placeholder && placeholder !== liveIsland) {
      syncElementAttributes(liveIsland, placeholder, { preserveMountedAttr: true });
      placeholder.replaceWith(liveIsland);
    }
  }
  return true;
}

export async function applyHanabiServerUpdate(payload = {}) {
  if (typeof document === "undefined" || typeof fetch !== "function") return false;
  const targetUrl =
    payload.url ||
    (typeof window !== "undefined" && window.location && window.location.href ? window.location.href : "/");
  const res = await fetch(targetUrl, {
    method: "GET",
    cache: "no-store",
    headers: {
      Accept: "text/html",
      "X-Hanabi-Hmr": "1",
    },
  });
  const contentType = (res.headers && typeof res.headers.get === "function" && res.headers.get("content-type")) || "";
  if (!res.ok && res.status >= 500) {
    return false;
  }
  if (contentType && !contentType.includes("text/html")) {
    return false;
  }
  const html = await res.text();
  return applyHanabiServerHtmlString(html);
}

export function applyHanabiCssUpdate(payload = {}) {
  if (typeof document === "undefined") return 0;
  const changedPath = payload && payload.path ? stripCacheBustQuery(String(payload.path)) : "";
  const version = payload && payload.version !== undefined ? payload.version : Date.now();

  let links = [];
  if (typeof document.querySelectorAll === "function") {
    links = Array.from(document.querySelectorAll('link[rel="stylesheet"]'));
  } else if (document.head && document.head.childNodes) {
    links = Array.from(document.head.childNodes).filter(
      (n) =>
        n &&
        n.nodeType === 1 &&
        String(n.tagName || "").toUpperCase() === "LINK" &&
        n.getAttribute("rel") === "stylesheet"
    );
  }

  let updated = 0;
  for (const link of links) {
    const rawHref = link.getAttribute("href") || "";
    if (!rawHref) continue;
    const cleanPath = stripCacheBustQuery(rawHref);
    if (!changedPath || cleanPath === changedPath || cleanPath.endsWith(changedPath)) {
      const nextHref = buildCacheBustedHref(rawHref, version);
      link.setAttribute("href", nextHref);
      if ("href" in link) {
        try {
          link.href = nextHref;
        } catch (_) {}
      }
      updated++;
    }
  }
  return updated;
}

globalThis.__hanabi_hmr_apply_server_html = applyHanabiServerHtmlString;
globalThis.__hanabi_hmr_apply_css = applyHanabiCssUpdate;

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

  const alreadyMounted = isMountedIslandNode(root) && root.childNodes.length > 0;
  if (alreadyMounted) {
    const tpl = document.createElement("template");
    tpl.innerHTML = html;
    morphChildNodes(root, tpl.content);
  } else {
    root.innerHTML = html;
    if (root.dataset) root.dataset.hanabiMounted = "1";
    if (typeof root.setAttribute === "function") {
      root.setAttribute("data-hanabi-mounted", "1");
    }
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

function clearCompileErrorOverlay() {
  if (typeof document === "undefined") return;
  const el = typeof document.getElementById === "function" ? document.getElementById(OVERLAY_ID) : null;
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

  // Serialize HMR steps so server SSR shell/style morphing and client Island dynamic import()
  // never race concurrently when shared UI/style modules recompile both bundles together.
  let hmrChain = Promise.resolve();
  function enqueueHmrTask(fn) {
    hmrChain = hmrChain.then(fn).catch((err) => {
      console.error("[hanabi hmr] update failed:", err);
    });
  }

  es.addEventListener("server-update", (ev) => {
    clearCompileErrorOverlay();
    let data = {};
    try {
      data = JSON.parse(ev.data || "{}");
    } catch (_) {}
    enqueueHmrTask(async () => {
      await applyHanabiServerUpdate(data);
    });
  });

  es.addEventListener("client-update", (ev) => {
    clearCompileErrorOverlay();
    let data = {};
    try {
      data = JSON.parse(ev.data || "{}");
    } catch (_) {}
    enqueueHmrTask(async () => {
      const url = data.clientUrl || `/assets/client.mjs?v=${Date.now()}`;
      await import(url);
    });
  });

  es.addEventListener("css-update", (ev) => {
    let data = {};
    try {
      data = JSON.parse(ev.data || "{}");
    } catch (_) {}
    enqueueHmrTask(async () => {
      applyHanabiCssUpdate(data);
    });
  });

  es.addEventListener("public-update", (ev) => {
    let data = {};
    try {
      data = JSON.parse(ev.data || "{}");
    } catch (_) {}
    enqueueHmrTask(async () => {
      await applyHanabiServerUpdate(data);
    });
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
