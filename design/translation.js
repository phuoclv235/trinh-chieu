/*
 * TrinhChieu · Bảng Phiên dịch (TP.1m): dựng khối "Phiên dịch" ở cột phải màn Trực tiếp.
 * Dùng chung cho live.html (một khối, đổi trạng thái qua thanh duyệt mẫu) và translation.html (mọi trạng thái cạnh nhau).
 * Trạng thái: off, listening, paused, resting (đang hát), offline, setup (chưa cài đặt), holding (dòng đang giữ lại).
 */
(function () {
  const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;");
  const STATUS = {
    off: ["", "Tắt"],
    listening: ["is-ok", "Đang nghe"],
    holding: ["is-ok", "Đang nghe"],
    paused: ["", "Tạm dừng, không gửi tiếng đi"],
    resting: ["", "Đang hát, phiên dịch nghỉ"],
    offline: ["is-late", "Mất kết nối, đang nối lại"],
    setup: ["is-idle", "Chưa thiết lập"],
  };
  // Mức âm mẫu: dạng tiếng nói (lên xuống), dạng hát (đều và cao), lặng
  const LEVELS = { speech: [0.35, 0.7, 0.5, 0.9, 0.45, 0.6, 0.3, 0.55], sing: [0.8, 0.85, 0.75, 0.9, 0.8, 0.85, 0.78, 0.82], quiet: [0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1] };
  function level(kind, cls) {
    const v = LEVELS[kind] || LEVELS.quiet;
    return `<span class="level ${cls || ""} ${kind === "quiet" ? "is-idle" : ""}" role="meter" aria-label="Mức âm nguồn tiếng" aria-valuenow="${Math.round(v[3] * 100)}" aria-valuemin="0" aria-valuemax="100">${v.map((h) => `<i style="--h:${h}"></i>`).join("")}</span>`;
  }
  // Đèn "đang gửi tiếng" (TP.4m): sáng chỉ khi tiếng thật sự rời máy (đang nghe, đang giữ dòng); mọi trạng thái khác là vòng rỗng
  const SENDING = { listening: true, holding: true };
  function send(state, mini) {
    const on = !!SENDING[state];
    const tip = on ? "Tiếng đang được gửi lên dịch vụ nhận dạng" : "Hệ thống không gửi tiếng đi";
    return `<span class="tr__send ${on ? "is-on" : ""}" title="${tip}" role="img" aria-label="${tip}"><i class="lamp ${on ? "is-on" : "is-idle"}"></i>${mini ? "" : `<span>${on ? "Đang gửi" : "Không gửi"}</span>`}</span>`;
  }
  function row(lang, text, cls, extra) {
    return `<div class="cap-row ${cls || ""}"><span class="lang">${lang}</span><div><p class="cap-line">${esc(text)}${extra || ""}</p></div></div>`;
  }
  // Dòng vừa được sửa sau khi đã chốt sớm (TP.3b): nháy nền một lần rồi giữ nhãn "Đã sửa"
  const FIXED = `<span class="cap-ref cap-ref--fix" title="Dòng này đã lên màn rồi được sửa lại cho đúng"><svg class="i" aria-hidden="true"><use href="#i-pencil"/></svg>Đã sửa</span>`;
  function ref(r) { return `<span class="cap-ref" title="Lấy nguyên văn từ bản dịch Kinh Thánh"><svg class="i" aria-hidden="true"><use href="#i-book"/></svg>${esc(r)}</span>`; }

  // Dòng hiện trong bảng: lời gốc (EN) rồi bản dịch (VI), dòng cũ mờ hơn
  function lines(state, D) {
    const seg = D.segments, a = seg[2], b = seg[3];
    let en = row("EN", a.en, "is-first is-old") + row("EN", b.en, "is-old");
    let vi = row("VI", a.vi, "is-first is-group", ref(a.ref)) + row("VI", b.vi, "", ref(b.ref));
    if (state === "listening") {
      en += row("EN", seg[4].en, "is-old") + row("EN", D.draft.en, "is-draft");
      vi += row("VI", seg[4].vi, "is-fixed", FIXED);
    }
    if (state === "holding") {
      en = row("EN", seg[4].en, "is-first is-old") + row("EN", seg[5].en, "is-old") + row("EN", D.unsure.en, "is-unsure") +
        `<div class="cap-row is-unsure" style="padding-top:0"><span></span><div class="cap-meta">Nghe chưa rõ, không lên màn</div></div>`;
      vi = row("VI", seg[5].vi, "is-first is-group") +
        `<div class="cap-row is-blocked"><span class="lang">VI</span><div><p class="cap-line">${esc(seg[4].vi)}</p><div class="cap-meta">Đã chặn, không lên màn</div></div></div>` +
        `<div class="cap-row is-held" id="held-row"><span class="lang">VI</span><div><p class="cap-line">${esc(D.held.vi)}</p>` +
        `<div class="cap-meta"><span class="hold" aria-hidden="true"><i style="--p:40%"></i></span><span class="num">Lên màn sau 1,2 giây</span></div></div></div>`;
    }
    return en + vi;
  }

  const OUTS = [
    ["program", "Đầu ra chính", "VI", true],
    ["broadcast", "Cửa sổ phát", "EN", true],
    ["zoom", "Zoom", "EN", false],
    ["stage", "Màn hình nhắc", "VI", false],
  ];

  function panel(state, opts) {
    const D = window.TC_DATA.captions, o = opts || {};
    const [lampCls, statusText] = STATUS[state] || STATUS.off;
    const folded = !!o.folded;
    const head = `<div class="tr__head">` +
      `<button class="tr__fold" aria-expanded="${!folded}" aria-label="Thu gọn hoặc mở bảng Phiên dịch"><svg class="i i--sm" aria-hidden="true"><use href="#i-chevron-down"/></svg></button>` +
      `<span class="tr__title">Phiên dịch</span>` +
      `<span class="tr__status ${state === "offline" ? "is-late" : ""}" role="status"><i class="lamp ${lampCls}"></i><span class="tr__status-text">${statusText}</span></span>` +
      `<span class="tr__mini">${level(state === "off" || state === "setup" ? "quiet" : state === "resting" ? "sing" : "speech")}${send(state, true)}` +
      (state === "off" || state === "setup" ? `<button class="btn btn--sm" data-act="start">Bật</button>` : state === "paused" ? `<button class="btn btn--sm" data-act="pause">Tiếp tục</button>` : `<button class="btn btn--sm" data-act="pause">Tạm dừng</button>`) +
      `</span></div>`;

    let body;
    if (state === "setup") {
      body = `<div class="empty" style="padding:var(--sp-4) 0 var(--sp-2)">` +
        `<span class="empty__icon"><svg class="i i--lg" aria-hidden="true"><use href="#i-caption"/></svg></span>` +
        `<p class="empty__title" style="font-size:var(--fs-15)">Chưa thiết lập phiên dịch</p>` +
        `<p class="empty__body" style="font-size:var(--fs-12)">Chọn nguồn tiếng, cặp ngôn ngữ Anh và Việt, rồi nhập khoá dịch vụ. Mất khoảng 3 phút.</p>` +
        `<div class="empty__actions"><a class="btn" href="settings-translation.html">Thiết lập phiên dịch</a></div></div>`;
    } else if (state === "off") {
      body = `<div class="tr__src"><svg class="i i--sm" aria-hidden="true"><use href="#i-mic"/></svg><span class="truncate" title="${esc(D.source)}">Nguồn tiếng: <b>${esc(D.source)}</b></span><span class="tr__src-end">${level("quiet")}${send(state)}</span></div>` +
        `<p class="tr__note">Hệ thống không nghe và không gửi tiếng đi khi phiên dịch tắt.</p>` +
        `<button class="btn btn--block" data-act="start">Bật phiên dịch<span class="kbd">⌥T</span></button>`;
    } else {
      const lvl = state === "resting" ? "sing" : state === "paused" ? "quiet" : "speech";
      const sub = state === "resting" ? `<p class="tr__note">Mục đang chiếu là bài hát. Hệ thống tự nghe lại khi sang mục kế. <button class="btn btn--quiet btn--sm" style="padding:0;height:auto" data-act="resume">Nghe ngay</button></p>`
        : state === "offline" ? `<p class="tr__note">Thử lại sau <span class="num">4</span> giây, lần thứ 3. Phụ đề trên màn giữ dòng cuối rồi tự xoá sau 6 giây.</p>`
        : state === "paused" ? `<p class="tr__note">Hệ thống không nghe và không gửi tiếng đi. Phụ đề trên màn đã xoá.</p>` : "";
      const outs = OUTS.map(([k, label, lang, on]) => `<button class="tog ${on ? "is-on" : ""}" aria-pressed="${on}" data-out="${k}"><i class="lamp"></i><span>${label}</span><code>${lang}</code></button>`).join("");
      body = `<div class="tr__src"><svg class="i i--sm" aria-hidden="true"><use href="#i-mic"/></svg><span class="truncate" title="${esc(D.source)}">Nguồn tiếng: <b>${esc(D.source)}</b></span><span class="tr__src-end">${level(lvl)}${send(state)}</span></div>` +
        sub +
        `<div class="tr__lines" aria-live="polite">${lines(state, D)}</div>` +
        `<p class="tr__cost">Buổi này: khoảng <span class="num">0,04 USD</span></p>` +
        `<div class="tr__outs"><span class="tr__outs-label">Phụ đề lên</span>${outs}` +
        `<button class="tog tog--wide is-on" aria-pressed="true" data-out="phone"><i class="lamp"></i><span>Điện thoại</span><code>12 người</code></button>` +
        `<label class="tr__qr"><svg class="i i--sm" aria-hidden="true"><use href="#i-qr"/></svg>Thẻ mã QR trên đầu ra<span class="switch"><input type="checkbox" ${o.qr ? "checked" : ""} aria-label="Hiện thẻ mã QR trên đầu ra chính"><span></span></span></label></div>` +
        `<div class="tr__actions">` +
        (state === "paused" ? `<button class="btn" data-act="pause">Tiếp tục<span class="kbd">⌥P</span></button>` : `<button class="btn" data-act="pause" data-icon="pause">Tạm dừng<span class="kbd">⌥P</span></button>`) +
        `<button class="btn" data-act="block" data-icon="block" ${state === "holding" ? "" : 'data-tip="Chặn dòng đang giữ lại, không cho lên màn" data-tip-pos="up"'}>Chặn dòng<span class="kbd">⌥⌫</span></button></div>`;
    }
    return `<section class="block tr ${folded ? "is-folded" : ""} ${state === "paused" ? "is-paused" : ""} ${state === "resting" ? "is-resting" : ""}" aria-label="Phiên dịch" data-tr-state="${state}">${head}<div class="tr__body">${body}</div></section>`;
  }

  // Gắn hành vi cho một khối đã dựng: thu gọn, bật tắt nơi hiện, chặn dòng đang giữ
  function wire(el, onAct) {
    el.addEventListener("click", (e) => {
      const fold = e.target.closest(".tr__fold");
      if (fold) { const sec = fold.closest(".tr"); sec.classList.toggle("is-folded"); fold.setAttribute("aria-expanded", !sec.classList.contains("is-folded")); return; }
      const tog = e.target.closest(".tog");
      if (tog) { const on = !tog.classList.contains("is-on"); tog.classList.toggle("is-on", on); tog.setAttribute("aria-pressed", on); onAct && onAct("out", tog.dataset.out, on); return; }
      const act = e.target.closest("[data-act]");
      if (act) {
        if (act.dataset.act === "block") blockHeld(el);
        onAct && onAct(act.dataset.act);
      }
    });
  }
  function blockHeld(el) {
    const r = el.querySelector("#held-row, .cap-row.is-held");
    if (!r) return false;
    r.classList.remove("is-held"); r.classList.add("is-blocked"); r.removeAttribute("id");
    r.querySelector(".cap-meta").innerHTML = "Đã chặn, không lên màn";
    return true;
  }

  window.TC_TR = { panel, wire, blockHeld, level };
})();
