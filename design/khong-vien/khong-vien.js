(function () {
  var root = document.documentElement;
  var set = function (v) {
    if (v && v !== "now") root.setAttribute("data-nv", v); else root.removeAttribute("data-nv");
    if (v === "b2") root.setAttribute("data-style", "modun"); else root.removeAttribute("data-style");
  };
  set(new URLSearchParams(location.search).get("nv") || "b2");
  window.addEventListener("message", function (e) { if (e.data && e.data.nv) set(e.data.nv); });
})();
/* Vòng 2f: phiến trượt "kéo giãn" theo Slate (cạnh đi trước 230 ms, cạnh theo sau 430 ms) */
(function () {
  var GROUPS = ".seg, .tabs";
  var still = matchMedia("(prefers-reduced-motion: reduce)");
  var state = new WeakMap();
  function pos(el, g) { var x = 0, y = 0, e = el; while (e && e !== g) { x += e.offsetLeft; y += e.offsetTop; e = e.offsetParent; } return { x: x, y: y, w: el.offsetWidth, h: el.offsetHeight }; }
  function ind(g) {
    var p = g.querySelector(":scope > .nv-pill");
    if (!p) {
      /* Nhóm vừa được dựng lại: phiến mới bắt đầu đúng chỗ phiến cũ để trượt tiếp, không bung ra cả nhóm */
      p = document.createElement("span"); p.className = "nv-pill"; p.setAttribute("aria-hidden", "true");
      var last = state.get(g);
      if (last) { p.setAttribute("data-nt", ""); ["--l", "--t", "--r", "--b"].forEach(function (k) { p.style.setProperty(k, last[k]); }); p.style.setProperty("--o", "1"); }
      g.prepend(p);
      if (last) { p.offsetWidth; p.removeAttribute("data-nt"); }
    } else if (p !== g.firstElementChild) g.prepend(p);
    return p;
  }
  function measure(g) {
    var p = ind(g), set = function (k, v) { p.style.setProperty(k, v); };
    var on = g.querySelector(":scope > .is-selected, :scope > [aria-selected='true']");
    if (!on) { set("--o", "0"); state.delete(g); return; }
    var q = pos(on, g), cw = g.clientWidth, ch = g.clientHeight, last = state.get(g);
    /* Cùng nút, cùng chỗ (ui.js dựng lại nhóm): không làm gì để phiến không bị khởi động lại giữa đường */
    if (last && last.x === q.x && last.y === q.y && last.w === q.w && last.h === q.h && last.cw === cw && last.ch === ch && p.style.getPropertyValue("--o") === "1") return;
    if (!last || last.cw !== cw || last.ch !== ch || still.matches) {
      p.setAttribute("data-nt", ""); requestAnimationFrame(function () { requestAnimationFrame(function () { p.removeAttribute("data-nt"); }); });
    } else {
      var fx = q.x > last.x, fy = q.y > last.y;
      set("--dl", fx ? "var(--ind-slow)" : "var(--ind-fast)"); set("--dr", fx ? "var(--ind-fast)" : "var(--ind-slow)");
      set("--dt", fy ? "var(--ind-slow)" : "var(--ind-fast)"); set("--db", fy ? "var(--ind-fast)" : "var(--ind-slow)");
    }
    set("--l", q.x + "px"); set("--t", q.y + "px"); set("--r", (cw - q.x - q.w) + "px"); set("--b", (ch - q.y - q.h) + "px"); set("--o", "1");
    state.set(g, { x: q.x, y: q.y, w: q.w, h: q.h, cw: cw, ch: ch, "--l": q.x + "px", "--t": q.y + "px", "--r": (cw - q.x - q.w) + "px", "--b": (ch - q.y - q.h) + "px" });
  }
  var pending = new Set(), raf = 0;
  function schedule(g) { pending.add(g); if (!raf) raf = requestAnimationFrame(function () { raf = 0; pending.forEach(measure); pending.clear(); }); }
  function all() { document.querySelectorAll(GROUPS).forEach(schedule); }
  function init() {
    all();
    new MutationObserver(function (ms) {
      ms.forEach(function (m) {
        var t = m.target.nodeType === 1 ? m.target : m.target.parentElement;
        var g = t && t.closest ? t.closest(GROUPS) : null; if (g) schedule(g);
        m.addedNodes && m.addedNodes.forEach(function (n) { if (n.nodeType === 1 && n.querySelectorAll) n.querySelectorAll(GROUPS).forEach(schedule); });
      });
    }).observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ["class", "aria-selected"] });
    var ro = new ResizeObserver(function (es) { es.forEach(function (e) { schedule(e.target); }); });
    document.querySelectorAll(GROUPS).forEach(function (g) { ro.observe(g); });
    document.fonts && document.fonts.ready.then(all);
    document.addEventListener("click", function (e) {
      var b = e.target.closest(".seg > button, .seg > a, .tabs > button");
      if (!b || !document.documentElement.matches('[data-nv="b2"]')) return;
      if (b.matches("a[href]")) e.preventDefault();
      b.parentElement.querySelectorAll(":scope > .is-selected").forEach(function (x) { if (x !== b) x.classList.remove("is-selected"); });
      b.classList.add("is-selected");
    }, true);
    window.addEventListener("message", function () { setTimeout(all, 30); });
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", function () { setTimeout(init, 300); }); else setTimeout(init, 300);
})();
