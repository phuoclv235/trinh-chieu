// Trang hội chúng (TI.1), theo mẫu M3 design/audience-web.html. Giao thức: docs/giao-thuc-trang-hoi-chung.md.
// Không tải gì từ ngoài, không mã nội tuyến (CSP default-src 'self'), chữ từ máy chủ và chữ người dự gõ luôn qua
// textContent, không bao giờ gán chuỗi HTML.
(function () {
  "use strict";
  var SIZES = [20, 26, 32, 40, 48];
  var POLL_EVERY = 4000;
  var RETRY_EVENTS = 30000;
  var OFFLINE_AFTER = 30000;
  var MAX_TEXT = 500;

  var $ = function (id) { return document.getElementById(id); };
  var store = {
    get: function (key) { try { return window.localStorage.getItem(key); } catch (e) { return null; } },
    set: function (key, value) { try { window.localStorage.setItem(key, value); } catch (e) { /* bỏ qua */ } }
  };
  var session = {
    get: function (key) { try { return window.sessionStorage.getItem(key); } catch (e) { return null; } },
    set: function (key, value) { try { window.sessionStorage.setItem(key, value); } catch (e) { /* bỏ qua */ } }
  };

  // Mã buổi nằm trong mã QR (`/live/?c=ABC123`). Giữ trong phiên của thẻ trình duyệt, xoá khỏi thanh địa chỉ để
  // chụp màn hình gửi người khác không lộ mã.
  var code = null;
  (function readCode() {
    var match = /[?&]c=([A-Za-z0-9]{6})(?:&|$)/.exec(window.location.search);
    if (match) {
      code = match[1].toUpperCase();
      session.set("au-code", code);
      try { window.history.replaceState(null, "", window.location.pathname); } catch (e) { /* bỏ qua */ }
    } else {
      var saved = session.get("au-code");
      if (saved && /^[A-Z0-9]{6}$/.test(saved)) code = saved;
    }
  })();

  var size = parseInt(store.get("au-size"), 10);
  if (!(size >= 0 && size < SIZES.length)) size = 1;
  var revision = -1;
  var source = null;
  var pollTimer = null;
  var retryTimer = null;
  var lastHeard = Date.now();
  var tab = "now";
  var messagesOpen = false;
  var hasProgram = false;
  var sending = false;
  var waitUntil = 0;
  var waitTimer = null;

  function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); }

  function fill(node, lines) {
    clear(node);
    for (var i = 0; i < lines.length; i++) {
      var p = document.createElement("p");
      p.textContent = String(lines[i]);
      node.appendChild(p);
    }
  }

  function applySize() {
    document.documentElement.style.setProperty("--lyric", SIZES[size] + "px");
    store.set("au-size", String(size));
  }

  // MARK: - Thẻ (chỉ ở điện thoại dọc; từ 760 px ba phần cùng hiện)

  function setTab(next) {
    if (next === "msg" && !messagesOpen && $("au-message").hidden) next = "now";
    if (next === "prog" && !hasProgram) next = "now";
    tab = next;
    document.body.classList.toggle("tab-msg", tab === "msg");
    document.body.classList.toggle("tab-prog", tab === "prog");
    var buttons = $("au-tabs").querySelectorAll("button");
    for (var i = 0; i < buttons.length; i++) {
      buttons[i].setAttribute("aria-selected", String(buttons[i].getAttribute("data-tab") === tab));
    }
  }

  // MARK: - Trạng thái

  function render(state) {
    if (!state || typeof state.revision !== "number") return;
    if (state.revision === revision) return;
    revision = state.revision;
    var blank = state.kind === "blank" || !state.lines || state.lines.length === 0;
    $("au-church").textContent = state.church || "Buổi nhóm";
    $("au-item").textContent = state.itemTitle || "";
    $("au-title").textContent = blank ? "" : (state.title || "");
    fill($("au-lines"), blank ? [] : state.lines);
    fill($("au-secondary"), blank ? [] : (state.secondary || []));
    $("au-wait").hidden = !blank;
    document.body.setAttribute("data-kind", blank ? "blank" : String(state.kind));

    var list = $("au-program-list");
    clear(list);
    hasProgram = !!(state.program && state.program.length);
    if (hasProgram) {
      for (var i = 0; i < state.program.length; i++) {
        var li = document.createElement("li");
        li.textContent = String(state.program[i]);
        if (i === state.programIndex) { li.className = "is-now"; li.setAttribute("aria-current", "step"); }
        list.appendChild(li);
      }
    }
    $("au-program").hidden = !hasProgram;
    $("tab-prog").disabled = !hasProgram;

    var link = $("au-captions");
    if (typeof state.captionsPath === "string" && state.captionsPath.charAt(0) === "/" &&
        state.captionsPath.charAt(1) !== "/") {
      link.setAttribute("href", state.captionsPath);
      link.hidden = false;
    } else {
      link.removeAttribute("href");
      link.hidden = true;
    }

    renderMessages(state.messagesOpen === true);
    setTab(tab);
  }

  // Khối lời nhắn: chỉ hiện khi máy chiếu đang nhận và trang có mã buổi; đang ở khối mà bị đóng thì báo đã đóng.
  function renderMessages(open) {
    messagesOpen = open && code !== null;
    // Đã hiện một lần thì giữ khối, chỉ đổi sang báo đã đóng (người đang gõ không thấy khối biến mất).
    var shown = messagesOpen || (code !== null && !$("au-message").hidden);
    $("au-message").hidden = !shown;
    $("tab-msg").disabled = !shown;
    $("m-closed").hidden = messagesOpen;
    if (!messagesOpen) {
      $("m-form").hidden = true;
      $("m-sent").hidden = true;
    } else if ($("m-sent").hidden) {
      $("m-form").hidden = false;
    }
    updateSend();
  }

  // MARK: - Gửi lời nhắn

  function selectedKind() {
    var checked = document.querySelector('.kinds button[aria-checked="true"]');
    return checked ? checked.getAttribute("data-kind") : "prayer";
  }

  function updateSend() {
    var text = $("m-text").value;
    $("m-count").textContent = text.length + " / " + MAX_TEXT;
    var waiting = Date.now() < waitUntil;
    $("m-send").disabled = sending || waiting || !messagesOpen || text.trim().length === 0;
  }

  function showError(text) {
    $("m-error-text").textContent = text;
    $("m-error").hidden = !text;
  }

  function startWait(seconds) {
    waitUntil = Date.now() + seconds * 1000;
    if (waitTimer) window.clearInterval(waitTimer);
    var tick = function () {
      var left = Math.ceil((waitUntil - Date.now()) / 1000);
      if (left <= 0) {
        window.clearInterval(waitTimer);
        waitTimer = null;
        showError("");
      } else {
        showError("Bạn vừa gửi. Thử lại sau " + left + " giây nhé.");
      }
      updateSend();
    };
    tick();
    waitTimer = window.setInterval(tick, 1000);
  }

  function send(event) {
    event.preventDefault();
    if (sending || !messagesOpen || code === null) return;
    var text = $("m-text").value.trim();
    if (!text) return;
    sending = true;
    updateSend();
    showError("");
    var body = JSON.stringify({ kind: selectedKind(), text: text, name: $("m-name").value.trim() || null, code: code });
    var request = new XMLHttpRequest();
    request.open("POST", "/live/messages", true);
    request.setRequestHeader("Content-Type", "application/json");
    request.timeout = 8000;
    var done = function () { sending = false; updateSend(); };
    request.onload = function () {
      done();
      var reply = parse(request.responseText) || {};
      if (request.status === 202) {
        $("m-text").value = "";
        $("m-form").hidden = true;
        $("m-sent").hidden = false;
        startWait(10);
        updateSend();
      } else if (request.status === 429) {
        var after = parseInt(request.getResponseHeader("Retry-After"), 10);
        if (after > 0) startWait(Math.min(after, 600));
        else showError(typeof reply.error === "string" ? reply.error : "Bạn đã gửi đủ số lời nhắn của buổi này.");
      } else if (request.status === 403) {
        renderMessages(false);
      } else if (typeof reply.error === "string") {
        showError(reply.error);
      } else {
        showError("Chưa gửi được. Bạn thử lại nhé.");
      }
    };
    request.onerror = request.ontimeout = function () {
      done();
      showError("Chưa gửi được: mất kết nối với máy chiếu. Lời nhắn vẫn còn, bạn bấm Gửi lại.");
    };
    request.send(body);
  }

  // MARK: - Nối máy chủ

  function setLive(ok, text) {
    $("au-live").className = "au-live " + (ok ? "is-ok" : "is-late");
    $("au-status").textContent = text;
  }

  function heard() {
    lastHeard = Date.now();
    setLive(true, "Trực tiếp");
    $("au-offline").hidden = true;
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
    setLive(false, "Trang đã tắt");
  }

  function connect() {
    if (!window.EventSource) { startPolling(); return; }
    if (source) source.close();
    source = new EventSource("/live/events");
    source.addEventListener("state", function (event) { heard(); render(parse(event.data)); });
    source.addEventListener("resync", function (event) { heard(); render(parse(event.data)); });
    source.addEventListener("closed", function () { closed(); });
    // Máy chủ gửi "ping" mỗi 15 giây khi rảnh (D2): luồng còn sống thì không báo mất kết nối.
    source.addEventListener("ping", function () { heard(); });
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
    if (Date.now() - lastHeard > OFFLINE_AFTER) {
      setLive(false, "Đang nối lại…");
      $("au-offline").hidden = false;
    }
  }, 5000);

  $("au-smaller").addEventListener("click", function () { if (size > 0) { size--; applySize(); } });
  $("au-bigger").addEventListener("click", function () { if (size < SIZES.length - 1) { size++; applySize(); } });
  $("au-tabs").addEventListener("click", function (event) {
    var button = event.target.closest ? event.target.closest("button[data-tab]") : null;
    if (button && !button.disabled) setTab(button.getAttribute("data-tab"));
  });
  var kinds = document.querySelectorAll(".kinds button");
  for (var k = 0; k < kinds.length; k++) {
    kinds[k].addEventListener("click", function (event) {
      for (var j = 0; j < kinds.length; j++) kinds[j].setAttribute("aria-checked", String(kinds[j] === event.currentTarget));
    });
  }
  $("m-text").addEventListener("input", updateSend);
  $("m-form").addEventListener("submit", send);
  $("m-again").addEventListener("click", function () {
    $("m-sent").hidden = true;
    $("m-form").hidden = !messagesOpen;
    $("m-text").focus();
  });

  applySize();
  setLive(false, "Đang nối…");
  fetchState();
  connect();
})();
