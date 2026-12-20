// Trang điều khiển từ xa (giai đoạn 5, X4). Giao thức: docs/giao-thuc-remote-web.md.
// JavaScript thuần, không tải gì từ ngoài, không mã nội tuyến; chữ luôn đặt bằng textContent.
(function () {
  "use strict";

  var KEY_TOKEN = "tc.remote.token";
  var KEY_SEQ = "tc.remote.seq";
  var KEY_NAME = "tc.remote.name";
  var GROUPS = [["Dạo đầu", "g-intro"], ["Điệp khúc", "g-chorus"], ["Cầu nối", "g-bridge"], ["Kết", "g-ending"], ["Câu", "g-verse"]];
  var LAYERS = [["background", "Nền"], ["slide", "Trang chiếu"], ["zoom", "Zoom"], ["clip", "Clip/Ảnh"], ["overlay", "Lớp phủ"]];

  var $ = function (id) { return document.getElementById(id); };
  var store = {
    get: function (key) { try { return window.localStorage.getItem(key); } catch (e) { return null; } },
    set: function (key, value) { try { window.localStorage.setItem(key, value); } catch (e) { /* chế độ riêng tư */ } },
    remove: function (key) { try { window.localStorage.removeItem(key); } catch (e) { /* bỏ qua */ } }
  };

  var token = store.get(KEY_TOKEN);
  var role = "advance";
  var state = null;
  var content = null;
  var online = false;
  var tab = "slides";
  var source = null;
  var retryTimer = null;
  var toastTimer = null;

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function show(screen) {
    $("rm-pair").hidden = screen !== "pair";
    $("rm-revoked").hidden = screen !== "revoked";
    $("rm-ctl").hidden = screen !== "ctl";
  }

  function setConn(kind) {
    var lamp = $("rm-lamp"), text = $("rm-conn-text"), conn = $("rm-conn");
    conn.className = "rm-conn" + (kind === "late" ? " is-late" : "");
    lamp.className = "lamp " + (kind === "ok" ? "is-ok" : kind === "late" ? "is-late" : "is-idle");
    text.textContent = kind === "ok" ? "Đã nối" : kind === "late" ? "Đang nối lại" : "Chưa ghép";
    var paired = kind !== "idle";
    $("rm-role").hidden = !paired;
    $("rm-role").textContent = role === "operator" ? "Điều khiển đầy đủ" : "Chỉ sang trang";
  }

  function toast(text) {
    var node = $("rm-toast");
    node.textContent = text;
    node.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { node.hidden = true; }, 2600);
  }

  // MARK: Ghép

  function codeValue() {
    return ($("rm-code-input").value || "").replace(/\D/g, "").slice(0, 6);
  }

  function paintCode(wrong) {
    var value = codeValue();
    var boxes = $("rm-code").querySelectorAll("span");
    for (var i = 0; i < boxes.length; i++) {
      boxes[i].textContent = value.charAt(i);
      boxes[i].className = !wrong && i === value.length ? "is-caret" : "";
    }
    $("rm-code").className = "rm-code" + (wrong ? " is-wrong" : "");
    $("rm-pair-go").disabled = value.length !== 6;
  }

  function showPair(code) {
    disconnect();
    show("pair");
    setConn("idle");
    document.body.className = "";
    var input = $("rm-code-input");
    input.value = code || "";
    $("rm-name").value = store.get(KEY_NAME) || "";
    $("rm-pair-err").textContent = "";
    paintCode(false);
    if (codeValue().length === 6) pair(); else input.focus();
  }

  function pair() {
    var code = codeValue();
    if (code.length !== 6) return;
    var name = ($("rm-name").value || "").trim().slice(0, 40);
    if (name) store.set(KEY_NAME, name);
    $("rm-pair-go").disabled = true;
    request("POST", "/remote/pair", { code: code, name: name || undefined }, false).then(function (reply) {
      if (reply.status === 200 && reply.body && reply.body.token) {
        token = reply.body.token;
        role = reply.body.role || "advance";
        store.set(KEY_TOKEN, token);
        store.set(KEY_SEQ, "0");
        connect();
        return;
      }
      var error = reply.body && reply.body.error;
      var message = "Mã không đúng hoặc đã hết hạn.";
      if (reply.status === 429) {
        var minutes = Math.max(1, Math.ceil((parseInt(reply.retryAfter, 10) || 300) / 60));
        message = "Thử sai quá nhiều lần. Chờ " + minutes + " phút rồi thử lại.";
      } else if (reply.status === 409) {
        message = "Máy trình chiếu đã ghép đủ 8 thiết bị. Nhờ người trực gỡ bớt một thiết bị.";
      } else if (error === "no-code") {
        message = "Chưa có mã ghép đang mở, hoặc mã đã hết hạn. Xin người trực mở mã mới.";
      } else if (reply.status === 0) {
        message = "Không nối được máy trình chiếu. Kiểm tra điện thoại đang ở Wi-Fi của ban kỹ thuật.";
      }
      $("rm-pair-err").textContent = message;
      paintCode(true);
    });
  }

  // MARK: Mạng

  function request(method, path, body, auth) {
    var headers = {};
    if (body !== undefined) headers["Content-Type"] = "application/json";
    if (auth && token) headers.Authorization = "Bearer " + token;
    return fetch(path, {
      method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body),
      cache: "no-store", credentials: "omit"
    }).then(function (response) {
      return response.text().then(function (text) {
        var parsed = null;
        try { parsed = text ? JSON.parse(text) : null; } catch (e) { parsed = null; }
        return { status: response.status, body: parsed, retryAfter: response.headers.get("Retry-After") };
      });
    }, function () {
      return { status: 0, body: null, retryAfter: null };
    });
  }

  function disconnect() {
    if (source) { source.close(); source = null; }
    clearTimeout(retryTimer);
  }

  function connect() {
    disconnect();
    if (!token) { showPair(""); return; }
    show("ctl");
    setOnline(false);
    source = new EventSource("/remote/events?t=" + encodeURIComponent(token));
    source.addEventListener("open", function () { setOnline(true); });
    source.addEventListener("resync", function (event) {
      var data = parse(event.data);
      if (!data) return;
      role = data.role || role;
      state = data.state || null;
      content = data.content || null;
      setOnline(true);
      render();
    });
    source.addEventListener("state", function (event) {
      var data = parse(event.data);
      if (data) { state = data; render(); }
    });
    source.addEventListener("content", function (event) {
      var data = parse(event.data);
      if (data) { content = data; render(); }
    });
    source.addEventListener("revoked", function (event) {
      var data = parse(event.data) || {};
      disconnect();
      if (data.reason === "role") { connect(); return; }
      forget();
    });
    source.addEventListener("error", function () {
      setOnline(false);
      // Mã bị gỡ khi trang không mở: luồng trả 401, EventSource thử mãi. Hỏi /remote/state để biết.
      clearTimeout(retryTimer);
      retryTimer = setTimeout(checkToken, 3000);
    });
  }

  function checkToken() {
    if (!token || online) return;
    request("GET", "/remote/state", undefined, true).then(function (reply) {
      if (reply.status === 401) { disconnect(); forget(); }
    });
  }

  function forget() {
    token = null;
    store.remove(KEY_TOKEN);
    store.remove(KEY_SEQ);
    show("revoked");
    setConn("idle");
    document.body.className = "";
  }

  function parse(text) {
    try { return JSON.parse(text); } catch (e) { return null; }
  }

  function setOnline(value) {
    online = value;
    setConn(value ? "ok" : "late");
    $("rm-offline").hidden = value;
    render();
  }

  // MARK: Lệnh

  function send(action) {
    if (!online || !token) return;
    var seq = (parseInt(store.get(KEY_SEQ), 10) || 0) + 1;
    store.set(KEY_SEQ, String(seq));
    post({ seq: seq, action: action }, 1);
  }

  function post(body, retries) {
    request("POST", "/remote/do", body, true).then(function (reply) {
      if (reply.status === 0) {
        // Mất mạng giữa chừng: gửi lại đúng seq một lần, máy chủ không chạy hai lần.
        if (retries > 0 && online) setTimeout(function () { post(body, retries - 1); }, 500);
        return;
      }
      if (reply.status === 401) { disconnect(); forget(); return; }
      if (reply.status === 403) { toast("Thiết bị này không có quyền làm việc này."); return; }
      if (reply.status === 429) { toast("Bấm chậm lại một chút."); return; }
      var result = reply.body || {};
      if (result.result !== "ignored") return;
      if (result.reason === "stale" && typeof result.lastSeq === "number") {
        store.set(KEY_SEQ, String(result.lastSeq));
        toast("Đã đồng bộ lại. Bấm lại nếu cần.");
      } else if (result.reason === "locked") {
        toast("Máy trình chiếu đang Khoá.");
      } else if (result.reason === "unavailable") {
        toast("Không còn nội dung này trên máy trình chiếu.");
      }
    });
  }

  // MARK: Vẽ

  function groupClass(label) {
    for (var i = 0; i < GROUPS.length; i++) {
      if (label.indexOf(GROUPS[i][0]) === 0) return GROUPS[i][1];
    }
    return "";
  }

  function render() {
    if ($("rm-ctl").hidden) return;
    var operator = role === "operator";
    document.body.className = operator ? "" : "is-advance";
    var s = state || {};
    var locked = !!s.locked;
    $("rm-locked").hidden = !locked || !online;
    $("rm-church").textContent = (content && content.planTitle) || "Điều khiển từ xa";
    var index = typeof s.slideIndex === "number" ? s.slideIndex : null;
    var count = s.slideCount || 0;
    $("rm-num").textContent = index === null || !count ? "" : (index + 1) + " / " + count;
    $("rm-title").textContent = s.itemTitle || "";
    var slides = (content && content.slides) || [];
    $("rm-label").textContent = index !== null && slides[index] ? slides[index].label : "";
    var text = $("rm-text");
    text.textContent = s.slideText || "Chưa có trang nào trên màn.";
    text.className = "rm-slide__text" + (s.slideText ? "" : " is-empty");
    $("rm-next").textContent = s.nextText ? s.nextText.split("\n")[0] : "Hết mục";
    $("rm-back").disabled = !online;
    $("rm-go").disabled = !online;
    var tabs = $("rm-tabs").querySelectorAll("button");
    for (var t = 0; t < tabs.length; t++) {
      var selected = tabs[t].getAttribute("data-tab") === tab;
      tabs[t].className = selected ? "is-selected" : "";
      tabs[t].setAttribute("aria-selected", selected ? "true" : "false");
      tabs[t].disabled = !online;
    }
    if (!operator) return;
    var pane = $("rm-pane");
    clear(pane);
    var blocked = !online || locked;
    if (tab === "plan") pane.appendChild(planPane(s, blocked));
    else if (tab === "quick") pane.appendChild(quickPane(s, blocked));
    else if (tab === "layers") pane.appendChild(layersPane(s, blocked));
    else pane.appendChild(slidesPane(index, slides, !online));
  }

  function empty(text) {
    return el("div", "rm-empty", text);
  }

  function slidesPane(index, slides, disabled) {
    var box = el("div");
    if (!slides.length) { box.appendChild(empty("Mục đang lên không có trang.")); return box; }
    var groups = el("div", "rm-groups");
    groups.setAttribute("role", "group");
    groups.setAttribute("aria-label", "Đoạn");
    var liveGroup = -1;
    var starts = [];
    for (var i = 0; i < slides.length; i++) {
      if (slides[i].label && (i === 0 || slides[i].label !== slides[i - 1].label)) starts.push(i);
    }
    for (var g = 0; g < starts.length; g++) {
      if (index !== null && starts[g] <= index) liveGroup = g;
    }
    starts.forEach(function (start, g) {
      var label = slides[start].label;
      var button = el("button", (groupClass(label) + (g === liveGroup ? " is-live" : "")).trim());
      button.appendChild(el("i"));
      button.appendChild(document.createTextNode(label));
      button.disabled = disabled;
      button.addEventListener("click", function () { send({ type: "goToSlide", index: start }); });
      groups.appendChild(button);
    });
    if (starts.length) box.appendChild(groups);
    var list = el("div", "rm-slides");
    slides.forEach(function (slide, i) {
      var button = el("button", i === index ? "is-live" : "");
      button.appendChild(el("span", "num", i + 1));
      button.appendChild(el("span", "", slide.preview || slide.label || "Trang trống"));
      button.disabled = disabled;
      button.addEventListener("click", function () { send({ type: "goToSlide", index: i }); });
      list.appendChild(button);
    });
    box.appendChild(list);
    return box;
  }

  function planPane(s, disabled) {
    var items = (content && content.items) || [];
    if (!items.length) return empty("Chưa có chương trình buổi nhóm.");
    var list = el("div", "rm-plan");
    var number = 0;
    items.forEach(function (item) {
      if (item.kind === "header") { list.appendChild(el("div", "rm-plan__head", item.title)); return; }
      number += 1;
      var live = s.itemID && s.itemID === item.id;
      var button = el("button", live ? "is-live" : "");
      button.appendChild(el("span", "num", number));
      var label = el("span");
      label.appendChild(el("b", "", item.title));
      button.appendChild(label);
      if (live) button.appendChild(el("i", "lamp is-on"));
      button.disabled = disabled;
      button.addEventListener("click", function () { send({ type: "goToPlanItem", id: item.id }); });
      list.appendChild(button);
    });
    return list;
  }

  function quickPane(s, disabled) {
    var slots = (content && content.quickSlots) || [];
    if (!slots.length) return empty("Bảng bấm nhanh đang trống.");
    var active = s.activeQuickSlots || [];
    var grid = el("div", "rm-grid");
    slots.forEach(function (slot) {
      var button = el("button", "rm-tile" + (active.indexOf(slot.index) >= 0 ? " is-live" : ""));
      button.appendChild(el("span", "", slot.title));
      button.appendChild(el("small", "", slot.available ? slot.kind : "Không tìm thấy"));
      button.disabled = disabled || !slot.available;
      button.addEventListener("click", function () { send({ type: "quickSlot", index: slot.index }); });
      grid.appendChild(button);
    });
    return grid;
  }

  function layersPane(s, disabled) {
    var layers = s.layers || {};
    var box = el("div", "rm-layers");
    LAYERS.forEach(function (entry) {
      var name = layers[entry[0]];
      var row = el("div", "rm-layer ly-" + entry[0] + (name ? "" : " is-empty"));
      row.appendChild(el("i"));
      var label = el("span");
      label.appendChild(el("b", "", entry[1]));
      label.appendChild(el("small", "", name || "Trống"));
      row.appendChild(label);
      var button = el("button", "btn", "Xoá");
      button.disabled = disabled || !name;
      button.addEventListener("click", function () { send({ type: "clearLayer", layer: entry[0] }); });
      row.appendChild(button);
      box.appendChild(row);
    });
    // Khối đếm ngược trên LED (TB.5): bật theo khe Đồng hồ đang chọn trên máy, gỡ khi đang hiện.
    var countdown = s.ledCountdown;
    var cdRow = el("div", "rm-layer ly-countdown" + (countdown ? "" : " is-empty"));
    cdRow.appendChild(el("i"));
    var cdLabel = el("span");
    cdLabel.appendChild(el("b", "", "Đếm ngược LED"));
    cdLabel.appendChild(el("small", "", countdown ? "Đồng hồ " + countdown + " đang hiện" : "Không hiện"));
    cdRow.appendChild(cdLabel);
    var cdButton = el("button", "btn", countdown ? "Gỡ" : "Lên LED");
    cdButton.disabled = disabled;
    cdButton.addEventListener("click", function () { send({ type: "toggleLedCountdown" }); });
    cdRow.appendChild(cdButton);
    box.appendChild(cdRow);
    // Dải Zoom dưới LED (TB.6): cần máy đã vào phòng Zoom bằng Cầu nối, không thì máy bỏ qua lệnh.
    var ribbon = !!s.zoomRibbon;
    var zrRow = el("div", "rm-layer ly-zoom" + (ribbon ? "" : " is-empty"));
    zrRow.appendChild(el("i"));
    var zrLabel = el("span");
    zrLabel.appendChild(el("b", "", "Dải Zoom"));
    zrLabel.appendChild(el("small", "", ribbon ? "Đang dưới LED" : "Không hiện"));
    zrRow.appendChild(zrLabel);
    var zrButton = el("button", "btn", ribbon ? "Gỡ" : "Lên LED");
    zrButton.disabled = disabled;
    zrButton.addEventListener("click", function () { send({ type: "toggleZoomRibbon" }); });
    zrRow.appendChild(zrButton);
    box.appendChild(zrRow);
    var audio = s.audio;
    var audioRow = el("div", "rm-layer ly-audio" + (audio ? "" : " is-empty"));
    audioRow.appendChild(el("i"));
    var audioLabel = el("span");
    audioLabel.appendChild(el("b", "", "Âm thanh"));
    audioLabel.appendChild(el("small", "", audio ? audio.name + (audio.paused ? " · đang dừng" : "") : "Trống"));
    audioRow.appendChild(audioLabel);
    var pause = el("button", "btn", audio && audio.paused ? "Phát tiếp" : "Tạm dừng");
    pause.disabled = disabled || !audio;
    pause.addEventListener("click", function () { send({ type: "toggleAudioPause" }); });
    audioRow.appendChild(pause);
    box.appendChild(audioRow);
    var clearAll = el("button", "btn btn--danger rm-clearall", "Xoá tất cả");
    clearAll.disabled = disabled;
    clearAll.addEventListener("click", function () { send({ type: "clearAll" }); });
    box.appendChild(clearAll);
    return box;
  }

  // MARK: Khởi động

  function start() {
    var input = $("rm-code-input");
    input.addEventListener("input", function () {
      input.value = codeValue();
      $("rm-pair-err").textContent = "";
      paintCode(false);
    });
    input.addEventListener("keydown", function (event) { if (event.key === "Enter") pair(); });
    $("rm-pair-go").addEventListener("click", pair);
    $("rm-repair").addEventListener("click", function () { showPair(""); });
    $("rm-go").addEventListener("click", function () { send({ type: "next" }); });
    $("rm-back").addEventListener("click", function () { send({ type: "previous" }); });
    $("rm-tabs").addEventListener("click", function (event) {
      var button = event.target.closest("[data-tab]");
      if (!button) return;
      tab = button.getAttribute("data-tab");
      render();
    });
    // Mã trong mã QR nằm sau # nên không đi qua mạng; xoá khỏi thanh địa chỉ ngay.
    var match = /(?:^|[#&])c=(\d{6})/.exec(window.location.hash || "");
    if (match && window.history && window.history.replaceState) {
      window.history.replaceState(null, "", window.location.pathname);
    }
    if (match) showPair(match[1]);
    else if (token) connect();
    else showPair("");
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
