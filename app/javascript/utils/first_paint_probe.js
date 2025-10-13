// First Paint Probe - Diagnostic tool for tracking dashboard initialization
// Purpose: Log key events during page load to diagnose first-paint issues
// Safe to keep in production; outputs only to console and window variable
(function () {
  if (window.__paintProbeInstalled) return;
  window.__paintProbeInstalled = true;

  function now() {
    const t = performance.now();
    return `${t.toFixed(1)}ms`;
  }

  function $(sel) {
    return document.querySelector(sel);
  }

  function headerEl() {
    return document.querySelector(".app-header, header[role='banner'], header.app-header, #main-navbar");
  }

  function headerBg() {
    const h = headerEl();
    if (!h) return { bg: null, cssVar: null };
    const cs = getComputedStyle(h);
    const bg = cs.backgroundColor;
    const cssVar = getComputedStyle(document.documentElement).getPropertyValue("--header-bg").trim() || null;
    return { bg, cssVar };
  }

  function themeState() {
    return document.documentElement.getAttribute("data-theme");
  }

  function chatState() {
    const host = document.querySelector("[data-controller~='chat-system']");
    return {
      present: !!host,
      readyAttr: host?.getAttribute("data-chat-ready") || null,
      visible: host ? !!host.offsetParent : null,
    };
  }

  function log(key, extra = {}) {
    const payload = {
      at: now(),
      event: key,
      theme: themeState(),
      header: headerBg(),
      chat: chatState(),
      url: location.pathname + location.search,
      ...extra
    };
    (window.__paintProbeLog = window.__paintProbeLog || []).push(payload);
    // eslint-disable-next-line no-console
    console.log("[PaintProbe]", payload);
  }

  // Log lifecycle events
  document.addEventListener("DOMContentLoaded", () => log("DOMContentLoaded"));
  window.addEventListener("load", () => log("window.load"));
  document.addEventListener("turbo:load", () => log("turbo:load"));

  // Observe data-theme flips & body/html class changes
  const mo = new MutationObserver((muts) => {
    muts.forEach((m) => {
      if (m.type === "attributes" && (m.target === document.documentElement || m.target === document.body)) {
        log("attr-change", {
          target: m.target === document.documentElement ? "html" : "body",
          name: m.attributeName,
          value: m.target.getAttribute(m.attributeName)
        });
      }
    });
  });
  mo.observe(document.documentElement, { attributes: true });
  mo.observe(document.body, { attributes: true, attributeFilter: ["class", "style", "data-theme"] });

  // Stylesheet load order (link[rel=stylesheet])
  const seen = new Set();
  function trackStyles() {
    document.querySelectorAll('link[rel="stylesheet"]').forEach((lnk) => {
      if (seen.has(lnk)) return;
      seen.add(lnk);
      if (lnk.sheet) {
        log("stylesheet-ready", { href: lnk.href });
      } else {
        lnk.addEventListener("load", () => log("stylesheet-load", { href: lnk.href }), { once: true });
        lnk.addEventListener("error", () => log("stylesheet-error", { href: lnk.href }), { once: true });
      }
    });
  }
  trackStyles();
  new MutationObserver(trackStyles).observe(document.documentElement, { childList: true, subtree: true });

  // Public helper to dump table
  window.__paintProbeDump = function () {
    console.table(window.__paintProbeLog || []);
    return window.__paintProbeLog;
  };

  // Initial snapshot
  log("probe-installed");
})();

