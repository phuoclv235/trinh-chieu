// Trang điều khiển từ xa (giai đoạn 5, X4). Giao thức: docs/giao-thuc-remote-web.md.
// JavaScript thuần, không tải gì từ ngoài, không mã nội tuyến; chữ luôn đặt bằng textContent.
(function () {
  "use strict";

  var KEY_TOKEN = "tc.remote.token";
  var KEY_SEQ = "tc.remote.seq";
  var KEY_NAME = "tc.remote.name";
  var GROUPS = [["Dạo đầu", "g-intro"], ["Điệp khúc", "g-chorus"], ["Cầu nối", "g-bridge"], ["Kết", "g-ending"], ["Câu", "g-verse"]];
  var LAYERS = [["background", "Nền"], ["slide", "Trang chiếu"], ["zoom", "Zoom"], ["clip", "Clip"], ["overlay", "Lớp phủ"]];

  // Chữ tiếng Anh (TQ.1): máy chủ đặt <html lang="en"> khi Hệ thống dùng giao diện tiếng Anh. Khoá là câu tiếng
  // Việt; thiếu bản Anh thì giữ câu Việt. Chữ trên LED và tên đoạn nhận từ máy giữ nguyên.
  var LANG = document.documentElement.getAttribute("lang") === "en" ? "en" : "vi";
  var EN = {
      "Nền": "Background",
      "Trang chiếu": "Slides",
      "Trang": "Slides",
      "Lớp phủ": "Overlay",
      "Đã nối": "Connected",
      "Đang nối lại": "Reconnecting",
      "Chưa ghép": "Not paired",
      "Điều khiển đầy đủ": "Full control",
      "Chỉ sang trang": "Slides only",
      "Mã không đúng hoặc đã hết hạn.": "The code is wrong or has expired.",
      "Thử sai quá nhiều lần. Chờ {n} phút rồi thử lại.": "Too many wrong attempts. Wait {n} min and try again.",
      "Máy trình chiếu đã ghép đủ 8 thiết bị. Nhờ người trực gỡ bớt một thiết bị.": "The presentation computer already has 8 paired devices. Ask the operator to remove one.",
      "Chưa có mã ghép đang mở, hoặc mã đã hết hạn. Xin người trực mở mã mới.": "No pairing code is open, or it has expired. Ask the operator for a new code.",
      "Không nối được máy trình chiếu. Kiểm tra điện thoại đang ở Wi-Fi của ban kỹ thuật.": "Couldn't reach the presentation computer. Check that this phone is on the tech team's Wi-Fi.",
      "Thiết bị này không có quyền làm việc này.": "This device isn't allowed to do that.",
      "Bấm chậm lại một chút.": "Slow down a little.",
      "Đã đồng bộ lại. Bấm lại nếu cần.": "Synced again. Tap again if needed.",
      "Máy trình chiếu đang Khoá.": "The presentation computer is Locked.",
      "Không còn nội dung này trên máy trình chiếu.": "This content is no longer on the presentation computer.",
      "Điều khiển từ xa": "Remote control",
      "Chưa có trang nào trên màn.": "Nothing on screen yet.",
      "Hết mục": "End of item",
      "Mục đang lên không có trang.": "The current item has no slides.",
      "Đoạn": "Sections",
      "Trang trống": "Blank slide",
      "Chưa có chương trình buổi nhóm.": "No service plan yet.",
      "Bảng bấm nhanh đang trống.": "The Quick board is empty.",
      "Trang bảng": "Page",
      "Không tìm thấy": "Not found",
      "Trống": "Empty",
      "Xoá": "Clear",
      "Đếm ngược LED": "LED countdown",
      "Đồng hồ {n} đang hiện": "Timer {n} showing",
      "Không hiện": "Hidden",
      "Gỡ": "Remove",
      "Lên LED": "Show on LED",
      "Dải Zoom": "Zoom strip",
      "Đang dưới LED": "Showing under LED",
      "Âm thanh": "Audio",
      " · đang dừng": " · paused",
      "Phát tiếp": "Resume",
      "Tạm dừng": "Pause",
      "Xoá tất cả": "Clear all",
      "Bấm nhanh": "Quick",
      "Chương trình": "Plan",
      "Chỉ dùng được trong Wi-Fi của ban kỹ thuật. Mã đổi sau 2 phút.": "Works only on the tech team's Wi-Fi. The code changes every 2 minutes.",
      "Ghép": "Pair",
      "Ghép điện thoại với Hệ thống": "Pair this phone with the system",
      "Kế": "Next",
      "Lớp": "Layers",
      "Máy trình chiếu": "Presentation computer",
      "Máy trình chiếu đang Khoá": "The presentation computer is Locked",
      "Mã ghép 6 số": "6-digit pairing code",
      "Mất kết nối với máy trình chiếu": "Lost connection to the presentation computer",
      "Người trực ở máy trình chiếu đã gỡ quyền điều khiển của điện thoại này. Muốn điều khiển lại thì xin một mã ghép mới.": "The operator at the presentation computer removed this phone's control. To control again, ask for a new pairing code.",
      "Nhập mã ghép mới": "Enter a new pairing code",
      "Thiết bị này đã bị gỡ": "This device was removed",
      "Trang kế": "Next slide",
      "Trang trước": "Previous slide",
      "Trang điều khiển cần JavaScript.": "The remote page needs JavaScript.",
      "Trên máy trình chiếu, mở Cài đặt › Điều khiển từ xa › Ghép thiết bị, rồi nhập mã 6 số đang hiện.": "On the presentation computer, open Settings › Remote control › Pair device, then enter the 6-digit code shown.",
      "Trước": "Previous",
      "Tên thiết bị": "Device name",
      "Tên thiết bị này": "This device's name",
      "Vẫn sang trang được. Đổi mục, bấm nhanh và xoá lớp tạm bị chặn tới khi người trực mở Khoá.": "You can still change slides. Changing items, Quick and clearing layers are blocked until the operator unlocks.",
      "Đang lên màn": "On screen",
      "Đang nối lại. Nút tạm mờ, lệnh bấm lúc này không được gửi dồn.": "Reconnecting. Buttons are dimmed; taps now aren't queued.",
      "Điều khiển": "Controls"
  };
  function t(text) { return (LANG === "en" && Object.prototype.hasOwnProperty.call(EN, text)) ? EN[text] : text; }
  function translatePage() {
    if (LANG !== "en") return;
    document.title = t(document.title);
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (var node = walker.nextNode(); node; node = walker.nextNode()) {
      var trimmed = node.nodeValue.trim();
      if (trimmed && trimmed !== t(trimmed)) node.nodeValue = node.nodeValue.replace(trimmed, t(trimmed));
    }
    var labelled = document.querySelectorAll("[aria-label],[title],[placeholder]");
    for (var i = 0; i < labelled.length; i++) {
      ["aria-label", "title", "placeholder"].forEach(function (name) {
        var value = labelled[i].getAttribute(name);
        if (value) labelled[i].setAttribute(name, t(value));
      });
    }
  }

  var $ = function (id) { return document.getElementById(id); };
  // D20: trình duyệt chặn lưu trữ cục bộ thì giữ trong bộ nhớ của trang (số thứ tự lệnh vẫn tăng, lệnh sau chạy được).
  var memory = {};
  var store = {
    get: function (key) {
      try { var value = window.localStorage.getItem(key); if (value !== null) return value; } catch (e) { /* bỏ qua */ }
      return Object.prototype.hasOwnProperty.call(memory, key) ? memory[key] : null;
    },
    set: function (key, value) {
      memory[key] = value;
      try { window.localStorage.setItem(key, value); } catch (e) { /* chế độ riêng tư */ }
    },
    remove: function (key) {
      delete memory[key];
      try { window.localStorage.removeItem(key); } catch (e) { /* bỏ qua */ }
    }
  };

  var token = store.get(KEY_TOKEN);
  var role = "advance";
  var state = null;
  var content = null;
  var online = false;
  var tab = "slides";
  var source = null;
  var retryTimer = null;
  // D9: luồng bị từ chối (503, 404 khi remote vừa tắt bật) thì EventSource đóng hẳn; nối lại tay, giãn dần tới 30 giây.
  var reopenDelay = 3000;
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
    text.textContent = kind === "ok" ? t("Đã nối") : kind === "late" ? t("Đang nối lại") : t("Chưa ghép");
    var paired = kind !== "idle";
    $("rm-role").hidden = !paired;
    $("rm-role").textContent = role === "operator" ? t("Điều khiển đầy đủ") : t("Chỉ sang trang");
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
      var message = t("Mã không đúng hoặc đã hết hạn.");
      if (reply.status === 429) {
        var minutes = Math.max(1, Math.ceil((parseInt(reply.retryAfter, 10) || 300) / 60));
        message = t("Thử sai quá nhiều lần. Chờ {n} phút rồi thử lại.").replace("{n}", minutes);
      } else if (reply.status === 409) {
        message = t("Máy trình chiếu đã ghép đủ 8 thiết bị. Nhờ người trực gỡ bớt một thiết bị.");
      } else if (error === "no-code") {
        message = t("Chưa có mã ghép đang mở, hoặc mã đã hết hạn. Xin người trực mở mã mới.");
      } else if (reply.status === 0) {
        message = t("Không nối được máy trình chiếu. Kiểm tra điện thoại đang ở Wi-Fi của ban kỹ thuật.");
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
      var closed = !!source && source.readyState === 2;
      clearTimeout(retryTimer);
      retryTimer = setTimeout(function () { checkToken(closed); }, closed ? reopenDelay : 3000);
    });
  }

  function checkToken(reopen) {
    if (!token || online) return;
    request("GET", "/remote/state", undefined, true).then(function (reply) {
      if (reply.status === 401) { disconnect(); forget(); return; }
      if (reopen && token && !online) {
        reopenDelay = Math.min(reopenDelay * 2, 30000);
        connect();
      }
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
    if (value) reopenDelay = 3000;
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
      if (reply.status === 403) { toast(t("Thiết bị này không có quyền làm việc này.")); return; }
      if (reply.status === 429) { toast(t("Bấm chậm lại một chút.")); return; }
      var result = reply.body || {};
      if (result.result !== "ignored") return;
      if (result.reason === "stale" && typeof result.lastSeq === "number") {
        store.set(KEY_SEQ, String(result.lastSeq));
        toast(t("Đã đồng bộ lại. Bấm lại nếu cần."));
      } else if (result.reason === "locked") {
        toast(t("Máy trình chiếu đang Khoá."));
      } else if (result.reason === "unavailable") {
        toast(t("Không còn nội dung này trên máy trình chiếu."));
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
    $("rm-church").textContent = (content && content.planTitle) || t("Điều khiển từ xa");
    var index = typeof s.slideIndex === "number" ? s.slideIndex : null;
    var count = s.slideCount || 0;
    $("rm-num").textContent = index === null || !count ? "" : (index + 1) + " / " + count;
    $("rm-title").textContent = s.itemTitle || "";
    var slides = (content && content.slides) || [];
    $("rm-label").textContent = index !== null && slides[index] ? slides[index].label : "";
    var text = $("rm-text");
    text.textContent = s.slideText || t("Chưa có trang nào trên màn.");
    text.className = "rm-slide__text" + (s.slideText ? "" : " is-empty");
    $("rm-next").textContent = s.nextText ? s.nextText.split("\n")[0] : t("Hết mục");
    $("rm-back").disabled = !online;
    $("rm-go").disabled = !online;
    var tabs = $("rm-tabs").querySelectorAll("button");
    // Không đặt tên biến `t`: trùng hàm dịch `t()` thì trang ném lỗi và kẹt ở "Đang nối lại" (CI-47).
    for (var ti = 0; ti < tabs.length; ti++) {
      var selected = tabs[ti].getAttribute("data-tab") === tab;
      tabs[ti].className = selected ? "is-selected" : "";
      tabs[ti].setAttribute("aria-selected", selected ? "true" : "false");
      tabs[ti].disabled = !online;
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
    if (!slides.length) { box.appendChild(empty(t("Mục đang lên không có trang."))); return box; }
    var groups = el("div", "rm-groups");
    groups.setAttribute("role", "group");
    groups.setAttribute("aria-label", t("Đoạn"));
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
      button.appendChild(el("span", "", slide.preview || slide.label || t("Trang trống")));
      button.disabled = disabled;
      button.addEventListener("click", function () { send({ type: "goToSlide", index: i }); });
      list.appendChild(button);
    });
    box.appendChild(list);
    return box;
  }

  function planPane(s, disabled) {
    var items = (content && content.items) || [];
    if (!items.length) return empty(t("Chưa có chương trình buổi nhóm."));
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

  // Bảng bấm nhanh 4 trang (2027-01-01): hiện mọi ô, chia theo trang; bấm gửi mã ô nên không lệch khi màn điều khiển
  // đổi trang. Bản app cũ chưa gửi mã ô thì gửi số ô như trước.
  function quickPane(s, disabled) {
    var slots = (content && content.quickSlots) || [];
    if (!slots.length) return empty(t("Bảng bấm nhanh đang trống."));
    var active = s.activeQuickSlots || [];
    var box = el("div");
    var pages = [];
    slots.forEach(function (slot) {
      var page = Math.floor(slot.index / 9);
      if (pages.indexOf(page) < 0) pages.push(page);
    });
    pages.forEach(function (page) {
      if (pages.length > 1) box.appendChild(el("h3", "rm-quick-page", t("Trang bảng") + " " + (page + 1)));
      var grid = el("div", "rm-grid");
      slots.forEach(function (slot) {
        if (Math.floor(slot.index / 9) !== page) return;
        var button = el("button", "rm-tile" + (active.indexOf(slot.index) >= 0 ? " is-live" : ""));
        button.appendChild(el("span", "", slot.title));
        button.appendChild(el("small", "", slot.available ? slot.kind : t("Không tìm thấy")));
        button.disabled = disabled || !slot.available;
        button.addEventListener("click", function () {
          if (slot.id) send({ type: "runQuickItem", id: slot.id });
          else send({ type: "quickSlot", index: slot.index });
        });
        grid.appendChild(button);
      });
      box.appendChild(grid);
    });
    return box;
  }

  function layersPane(s, disabled) {
    var layers = s.layers || {};
    var box = el("div", "rm-layers");
    LAYERS.forEach(function (entry) {
      var name = layers[entry[0]];
      var row = el("div", "rm-layer ly-" + entry[0] + (name ? "" : " is-empty"));
      row.appendChild(el("i"));
      var label = el("span");
      label.appendChild(el("b", "", t(entry[1])));
      label.appendChild(el("small", "", name || t("Trống")));
      row.appendChild(label);
      var button = el("button", "btn", t("Xoá"));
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
    cdLabel.appendChild(el("b", "", t("Đếm ngược LED")));
    cdLabel.appendChild(el("small", "", countdown ? t("Đồng hồ {n} đang hiện").replace("{n}", countdown) : t("Không hiện")));
    cdRow.appendChild(cdLabel);
    var cdButton = el("button", "btn", countdown ? t("Gỡ") : t("Lên LED"));
    cdButton.disabled = disabled;
    cdButton.addEventListener("click", function () { send({ type: "toggleLedCountdown" }); });
    cdRow.appendChild(cdButton);
    box.appendChild(cdRow);
    // Dải Zoom dưới LED (TB.6): cần máy đã vào phòng Zoom bằng Cầu nối, không thì máy bỏ qua lệnh.
    var ribbon = !!s.zoomRibbon;
    var zrRow = el("div", "rm-layer ly-zoom" + (ribbon ? "" : " is-empty"));
    zrRow.appendChild(el("i"));
    var zrLabel = el("span");
    zrLabel.appendChild(el("b", "", t("Dải Zoom")));
    zrLabel.appendChild(el("small", "", ribbon ? t("Đang dưới LED") : t("Không hiện")));
    zrRow.appendChild(zrLabel);
    var zrButton = el("button", "btn", ribbon ? t("Gỡ") : t("Lên LED"));
    zrButton.disabled = disabled;
    zrButton.addEventListener("click", function () { send({ type: "toggleZoomRibbon" }); });
    zrRow.appendChild(zrButton);
    box.appendChild(zrRow);
    var audio = s.audio;
    var audioRow = el("div", "rm-layer ly-audio" + (audio ? "" : " is-empty"));
    audioRow.appendChild(el("i"));
    var audioLabel = el("span");
    audioLabel.appendChild(el("b", "", t("Âm thanh")));
    audioLabel.appendChild(el("small", "", audio ? audio.name + (audio.paused ? t(" · đang dừng") : "") : t("Trống")));
    audioRow.appendChild(audioLabel);
    var pause = el("button", "btn", audio && audio.paused ? t("Phát tiếp") : t("Tạm dừng"));
    pause.disabled = disabled || !audio;
    pause.addEventListener("click", function () { send({ type: "toggleAudioPause" }); });
    audioRow.appendChild(pause);
    box.appendChild(audioRow);
    var clearAll = el("button", "btn btn--danger rm-clearall", t("Xoá tất cả"));
    clearAll.disabled = disabled;
    clearAll.addEventListener("click", function () { send({ type: "clearAll" }); });
    box.appendChild(clearAll);
    return box;
  }

  // MARK: Khởi động

  function start() {
    translatePage();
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
