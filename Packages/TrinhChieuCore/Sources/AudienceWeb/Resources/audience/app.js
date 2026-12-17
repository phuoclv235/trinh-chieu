// Trang hội chúng (TI.1). Giao thức: docs/giao-thuc-trang-hoi-chung.md.
// Không tải gì từ ngoài, không mã nội tuyến (CSP default-src 'self'), chữ từ máy chủ luôn qua textContent.
(function () {
  "use strict";
  var SIZES = [20, 26, 32, 40, 48];
  var POLL_EVERY = 4000;
  var RETRY_EVENTS = 30000;
  var OFFLINE_AFTER = 30000;

  var $ = function (id) { return document.getElementById(id); };
  var store = {
    get: function (key) { try { return window.localStorage.getItem(key); } catch (e) { return null; } },
    set: function (key, value) { try { window.localStorage.setItem(key, value); } catch (e) { /* bỏ qua */ } }
  };

  var size = parseInt(store.get("au-size"), 10);
  if (!(size >= 0 && size < SIZES.length)) size = 1;
  var revision = -1;
  var source = null;
  var pollTimer = null;
  var retryTimer = null;
  var lastHeard = Date.now();

  function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); }

  function fill(node, lines, cls) {
    clear(node);
    for (var i = 0; i < lines.length; i++) {
      var p = document.createElement("p");
      p.className = cls;
      p.textContent = String(lines[i]);
      node.appendChild(p);
    }
  }

  function applySize() {
    document.documentElement.style.setProperty("--au-size", SIZES[size] + "px");
    store.set("au-size", String(size));
  }

  function render(state) {
    if (!state || typeof state.revision !== "number") return;
    if (state.revision === revision) return;
    revision = state.revision;
    var blank = state.kind === "blank" || !state.lines || state.lines.length === 0;
    $("au-item").textContent = state.itemTitle || "";
    $("au-title").textContent = blank ? "" : (state.title || "");
    fill($("au-lines"), blank ? [] : state.lines, "au-line");
    fill($("au-secondary"), blank ? [] : (state.secondary || []), "au-line au-line--secondary");
    $("au-wait").hidden = !blank;
    document.body.setAttribute("data-kind", blank ? "blank" : state.kind);

    var program = $("au-program");
    var list = $("au-program-list");
    clear(list);
    if (state.program && state.program.length) {
      for (var i = 0; i < state.program.length; i++) {
        var li = document.createElement("li");
        li.textContent = String(state.program[i]);
        if (i === state.programIndex) li.className = "is-current";
        list.appendChild(li);
      }
      program.hidden = false;
    } else {
      program.hidden = true;
    }

    var link = $("au-captions");
    if (typeof state.captionsPath === "string" && state.captionsPath.charAt(0) === "/" &&
        state.captionsPath.charAt(1) !== "/") {
      link.setAttribute("href", state.captionsPath);
      link.hidden = false;
    } else {
      link.removeAttribute("href");
      link.hidden = true;
    }
  }

  function status(text) { $("au-status").textContent = text; }

  function heard() {
    lastHeard = Date.now();
    status("");
  }

  function parse(text) {
    try { return JSON.parse(text); } catch (e) { return null; }
  }

  function fetchState() {
    var request = new XMLHttpRequest();
    request.open("GET", "/live/state", true);
    request.timeout = 5000;
    request.onload = function () {
      if (request.status === 200) {
        heard();
        render(parse(request.responseText));
      } else if (request.status === 304) {
        heard();
      } else if (request.status === 404) {
        closed();
      }
    };
    request.send();
  }

  function startPolling() {
    if (pollTimer) return;
    pollTimer = window.setInterval(fetchState, POLL_EVERY);
  }

  function stopPolling() {
    if (!pollTimer) return;
    window.clearInterval(pollTimer);
    pollTimer = null;
  }

  function closed() {
    stopPolling();
    if (source) { source.close(); source = null; }
    revision = -1;
    render({ revision: -2, kind: "blank", lines: [] });
    status("Trang đã tắt.");
  }

  function connect() {
    if (!window.EventSource) { startPolling(); return; }
    if (source) source.close();
    source = new EventSource("/live/events");
    source.addEventListener("state", function (event) { heard(); render(parse(event.data)); });
    source.addEventListener("resync", function (event) { heard(); render(parse(event.data)); });
    source.addEventListener("closed", function () { closed(); });
    source.onopen = function () { heard(); stopPolling(); };
    source.onerror = function () {
      // Đông người (503) hoặc mất mạng: chuyển sang hỏi định kỳ, thử lại luồng sau.
      if (source && source.readyState === 2) {
        source = null;
        startPolling();
        if (!retryTimer) {
          retryTimer = window.setTimeout(function () { retryTimer = null; connect(); }, RETRY_EVENTS);
        }
      }
    };
  }

  window.setInterval(function () {
    if (Date.now() - lastHeard > OFFLINE_AFTER) status("Đang nối lại…");
  }, 5000);

  $("au-smaller").addEventListener("click", function () { if (size > 0) { size--; applySize(); } });
  $("au-bigger").addEventListener("click", function () { if (size < SIZES.length - 1) { size++; applySize(); } });

  applySize();
  fetchState();
  connect();
})();
