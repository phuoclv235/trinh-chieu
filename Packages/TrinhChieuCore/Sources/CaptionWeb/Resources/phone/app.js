// Trang phụ đề trên điện thoại (TP.7). Giao thức: docs/giao-thuc-phu-de-web.md.
// Không tải gì từ ngoài, không mã nội tuyến (CSP default-src 'self'), chữ phụ đề luôn qua textContent.
(function () {
  "use strict";
  var SIZES = [16, 20, 26, 32];
  var MAX_LINES = 200;
  var OFFLINE_AFTER = 5000;
  var POLL_EVERY = 2000;
  var RETRY_EVENTS = 30000;

  var $ = function (id) { return document.getElementById(id); };
  var store = {
    get: function (key) { try { return window.localStorage.getItem(key); } catch (e) { return null; } },
    set: function (key, value) { try { window.localStorage.setItem(key, value); } catch (e) { /* bỏ qua */ } }
  };

  var lang = ["vi", "en", "src"].indexOf(store.get("tc-lang")) >= 0 ? store.get("tc-lang") : "vi";
  var size = parseInt(store.get("tc-size"), 10);
  if (!(size >= 0 && size < SIZES.length)) size = 1;
  var lines = [];
  var state = "waiting";
  var offline = false;
  var follow = true;
  var source = null;
  var lostTimer = null;
  var pollTimer = null;
  var retryTimer = null;

  // ---------- Vẽ ----------

  function el(tag, cls, text) {
    var node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text != null) node.textContent = text;
    return node;
  }

  function lamp(cls) { return el("i", "lamp" + (cls ? " " + cls : "")); }

  function clock(seconds) {
    var date = new Date(seconds * 1000);
    if (isNaN(date.getTime())) return "";
    var pad = function (n) { return n < 10 ? "0" + n : "" + n; };
    return date.getHours() + ":" + pad(date.getMinutes()) + ":" + pad(date.getSeconds());
  }

  function refChip(text) {
    var chip = el("span", "cap-ref");
    var svgNS = "http://www.w3.org/2000/svg";
    var svg = document.createElementNS(svgNS, "svg");
    svg.setAttribute("class", "i");
    svg.setAttribute("aria-hidden", "true");
    var use = document.createElementNS(svgNS, "use");
    use.setAttribute("href", "#i-book");
    svg.appendChild(use);
    chip.appendChild(svg);
    chip.appendChild(document.createTextNode(text));
    return chip;
  }

  function renderHeader() {
    var live = $("ph-live");
    var label = "Trực tiếp", lampClass = "is-ok";
    if (offline) { label = "Mất kết nối"; lampClass = "is-late"; }
    else if (state === "waiting") { label = "Chưa bắt đầu"; lampClass = "is-idle"; }
    else if (state === "ended") { label = "Đã kết thúc"; lampClass = "is-idle"; }
    else if (state === "paused") { label = "Tạm dừng"; lampClass = ""; }
    live.className = "ph-live" + (offline ? " is-late" : "");
    live.replaceChildren(lamp(lampClass), el("span", null, label));
  }

  var lineNodes = {};
  var timeNode = null;

  // Đặt các con của `parent` đúng thứ tự `nodes`, chỉ chèn, gỡ chỗ khác nhau.
  function reconcile(parent, nodes) {
    var wanted = new Set(nodes);
    Array.prototype.slice.call(parent.childNodes).forEach(function (child) {
      if (!wanted.has(child)) parent.removeChild(child);
    });
    nodes.forEach(function (node, i) {
      if (parent.childNodes[i] !== node) parent.insertBefore(node, parent.childNodes[i] || null);
    });
  }

  function render() {
    renderHeader();
    var stream = $("ph-stream");
    if (state === "waiting" && lines.length === 0 && !offline) {
      var note = el("div", "ph-note");
      note.appendChild(el("b", null, "Buổi nhóm chưa bắt đầu"));
      note.appendChild(el("span", null, "Phụ đề sẽ hiện ở đây khi ban truyền thông bật phiên dịch. Bạn cứ để trang này mở."));
      stream.replaceChildren(note);
      $("ph-jump").hidden = true;
      return;
    }
    var nodes = [];
    if (lines.length > 0) {
      var stamp = clock(lines[0].at);
      if (!timeNode || timeNode.textContent !== stamp) timeNode = el("div", "ph-time", stamp);
      nodes.push(timeNode);
    }
    var n = lines.length;
    var keep = {};
    lines.forEach(function (line, i) {
      var cls = i === n - 1 ? "ph-line is-latest" : i >= n - 3 ? "ph-line is-recent" : "ph-line";
      var ref = line.origin === "scripture" && line.ref ? String(line.ref) : "";
      var key = String(line.id);
      var cached = lineNodes[key];
      // K24: giữ nguyên nút của dòng không đổi, để trình đọc màn hình không đọc lại lịch sử và vùng chọn không mất.
      if (!cached || cached.text !== line.text || cached.ref !== ref) {
        var p = el("p", cls, line.text);
        if (ref) p.appendChild(refChip(ref));
        cached = { node: p, text: line.text, ref: ref };
        lineNodes[key] = cached;
      } else if (cached.node.className !== cls) {
        cached.node.className = cls;
      }
      keep[key] = true;
      nodes.push(cached.node);
    });
    Object.keys(lineNodes).forEach(function (key) { if (!keep[key]) delete lineNodes[key]; });
    if (offline) {
      var lost = el("div", "ph-status is-late");
      lost.appendChild(lamp("is-late"));
      lost.appendChild(document.createTextNode("Mất kết nối với Hệ thống, đang nối lại. Kiểm tra bạn vẫn dùng Wi-Fi của Hội Thánh."));
      nodes.push(lost);
    } else if (state === "ended") {
      var ended = el("div", "ph-note");
      ended.appendChild(el("b", null, "Buổi nhóm đã kết thúc"));
      ended.appendChild(el("span", null, "Cảm ơn bạn đã tham dự. Phụ đề sẽ có lại ở buổi nhóm sau."));
      nodes.push(ended);
    } else if (state === "paused") {
      var paused = el("div", "ph-status");
      paused.appendChild(lamp(""));
      paused.appendChild(document.createTextNode("Phiên dịch đang tạm dừng. Phụ đề sẽ tiếp tục ngay khi được bật lại."));
      nodes.push(paused);
    }
    reconcile(stream, nodes);
    $("ph-jump").hidden = follow;
    if (follow) window.scrollTo(0, document.body.scrollHeight);
  }

  // ---------- Dữ liệu ----------

  function parse(text) { try { return JSON.parse(text); } catch (e) { return null; } }

  function applySnapshot(snapshot) {
    if (!snapshot || !Array.isArray(snapshot.lines)) return;
    state = snapshot.state || state;
    lines = snapshot.lines.filter(function (l) { return l && typeof l.text === "string"; }).slice(-MAX_LINES);
    $("ph-church").textContent = snapshot.church || "";
    $("ph-service").textContent = snapshot.service || "";
    render();
  }

  function addLine(line) {
    if (!line || typeof line.text !== "string") return;
    for (var i = lines.length - 1; i >= 0; i--) if (lines[i].id === line.id) { lines[i] = line; render(); return; }
    lines.push(line);
    if (lines.length > MAX_LINES) lines.splice(0, lines.length - MAX_LINES);
    render();
  }

  function revise(change) {
    if (!change) return;
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].id === change.id) { lines[i].text = String(change.text); render(); return; }
    }
  }

  // ---------- Kết nối ----------

  function setOffline(value) {
    if (offline === value) return;
    offline = value;
    render();
  }

  function startPolling() {
    if (pollTimer) return;
    var poll = function () {
      fetch("/state?lang=" + lang, { cache: "no-store" })
        .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
        .then(function (snapshot) { setOffline(false); applySnapshot(snapshot); })
        .catch(function () { setOffline(true); });
    };
    poll();
    pollTimer = setInterval(poll, POLL_EVERY);
  }

  function stopPolling() {
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  }

  function connect() {
    if (source) source.close();
    clearTimeout(retryTimer);
    if (!window.EventSource) { startPolling(); return; }
    source = new EventSource("/events?lang=" + lang);
    source.onopen = function () {
      clearTimeout(lostTimer); lostTimer = null;
      stopPolling();
      setOffline(false);
    };
    source.onerror = function () {
      if (!lostTimer) lostTimer = setTimeout(function () { lostTimer = null; startPolling(); }, OFFLINE_AFTER);
      // Máy chủ từ chối (đầy người xem, 503): trình duyệt không tự nối lại; thử lại sau, trong lúc đó hỏi /state.
      if (source.readyState === 2) retryTimer = setTimeout(connect, RETRY_EVENTS);
    };
    source.addEventListener("resync", function (e) { applySnapshot(parse(e.data)); });
    source.addEventListener("line", function (e) { addLine(parse(e.data)); });
    source.addEventListener("revise", function (e) { revise(parse(e.data)); });
    source.addEventListener("status", function (e) {
      var s = parse(e.data);
      if (s && s.state) { state = s.state; render(); }
    });
  }

  // ---------- Điều khiển ----------

  function setSize(delta) {
    size = Math.max(0, Math.min(SIZES.length - 1, size + delta));
    document.body.style.setProperty("--cap-size", SIZES[size] + "px");
    $("ph-smaller").disabled = size === 0;
    $("ph-bigger").disabled = size === SIZES.length - 1;
    store.set("tc-size", String(size));
  }

  function selectLang(value) {
    lang = value;
    store.set("tc-lang", value);
    var buttons = document.querySelectorAll("#ph-lang button");
    for (var i = 0; i < buttons.length; i++) {
      var on = buttons[i].getAttribute("data-lang") === value;
      buttons[i].classList.toggle("is-selected", on);
      buttons[i].setAttribute("aria-checked", on ? "true" : "false");
    }
  }

  $("ph-lang").addEventListener("click", function (e) {
    var b = e.target.closest("button");
    if (!b || b.getAttribute("data-lang") === lang) return;
    selectLang(b.getAttribute("data-lang"));
    lines = [];
    follow = true;
    stopPolling();
    connect();
    render();
  });
  $("ph-smaller").addEventListener("click", function () { setSize(-1); });
  $("ph-bigger").addEventListener("click", function () { setSize(1); });
  // Chạm vào dòng chảy để dừng cuộn; cuộn tới cuối thì tự theo lại.
  $("ph-stream").addEventListener("click", function () { follow = false; $("ph-jump").hidden = false; });
  window.addEventListener("scroll", function () {
    var atEnd = window.innerHeight + window.scrollY >= document.body.scrollHeight - 4;
    if (atEnd && !follow) { follow = true; $("ph-jump").hidden = true; }
  }, { passive: true });
  $("ph-jump").addEventListener("click", function () { follow = true; render(); });

  // Giữ màn hình sáng khi trình duyệt cho phép.
  var wakeLock = null;
  function keepAwake() {
    if (!navigator.wakeLock || document.visibilityState !== "visible" || wakeLock) return;
    navigator.wakeLock.request("screen").then(function (lock) {
      wakeLock = lock;
      lock.addEventListener("release", function () { wakeLock = null; });
    }).catch(function () { /* bỏ qua */ });
  }
  document.addEventListener("visibilitychange", keepAwake);

  selectLang(lang);
  setSize(0);
  render();
  connect();
  keepAwake();
})();
