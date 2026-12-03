/*
 * Mẫu sắp xếp lại màn Trực tiếp (2026-12-03): live.html?bt=a | b | c xếp lại các khối sẵn có của mẫu.
 * a: Cột phát · b: Tường màn hình · c: Ngăn dưới. Không có ?bt thì tệp này không làm gì.
 */
(function () {
  const q = new URLSearchParams(location.search);
  const bt = q.get("bt");
  if (!["a", "b", "c"].includes(bt)) return;
  const $ = (s) => document.querySelector(s);
  const html = (s) => { const t = document.createElement("template"); t.innerHTML = s.trim(); return t.content.firstElementChild; };
  document.documentElement.setAttribute("data-bt", bt);

  // ---------- Cảnh: hình thu nhỏ của bố cục ----------
  const LOOKS = [
    ["Toàn màn", `<rect class="s" x="2" y="2" width="28" height="14" rx="1"/>`],
    ["Chữ trái, hình phải", `<rect class="s" x="3" y="5" width="10" height="2"/><rect class="s" x="3" y="9" width="8" height="2"/><rect class="s" x="16" y="2" width="14" height="14" rx="1"/>`],
    ["Phụ đề trên, lời dưới", `<rect class="s" x="5" y="2" width="22" height="3" rx="1"/><rect class="d" x="2" y="7" width="28" height="9" rx="1"/><rect class="s" x="8" y="11" width="16" height="2"/>`],
    ["Chiếu video", `<rect class="d" x="2" y="2" width="28" height="14" rx="1"/><rect class="s" x="7" y="4" width="18" height="10" rx="1"/>`],
    ["Song ngữ hai cột", `<rect class="s" x="3" y="5" width="11" height="2"/><rect class="s" x="3" y="9" width="9" height="2"/><rect class="s" x="18" y="5" width="11" height="2"/><rect class="s" x="18" y="9" width="8" height="2"/>`],
    ["Nguồn Zoom toàn màn", `<rect class="d" x="2" y="2" width="28" height="14" rx="1"/><circle class="s" cx="16" cy="7.5" r="2.6"/><rect class="s" x="11" y="11.5" width="10" height="3" rx="1.5"/>`],
    ...(bt === "b" ? [
      ["Diễn giả góc phải", `<rect class="d" x="2" y="2" width="28" height="14" rx="1"/><rect class="s" x="20" y="8" width="9" height="7" rx="1"/>`],
      ["Kinh Thánh nửa dưới", `<rect class="d" x="2" y="2" width="28" height="14" rx="1"/><rect class="s" x="4" y="10" width="24" height="2"/><rect class="s" x="4" y="13" width="18" height="1.6"/>`],
      ["Thông báo dải dưới", `<rect class="d" x="2" y="2" width="28" height="10" rx="1"/><rect class="s" x="2" y="13" width="28" height="3" rx="1"/>`],
    ] : []),
  ];
  const glyph = (g) => `<svg viewBox="0 0 32 18" aria-hidden="true"><rect class="f" x="0.5" y="0.5" width="31" height="17" rx="2"/>${g}</svg>`;
  const looksLabel = `<div class="block__label">Cảnh<span><button data-tip="Tick các cảnh hiện ở đây">Chọn cảnh</button><button data-tip="Mở trình soạn cảnh" data-kbd="⌥⌘L">Soạn cảnh…</button></span></div>`;
  const looksBlock = () => html(`<div class="block bt-looks">${looksLabel}<div class="bt-lookgrid">` +
    LOOKS.map(([n, g], i) => `<button class="bt-look${i === 2 ? " is-on" : ""}" title="${n}" data-tip="${n}" data-kbd="⌃⌥${i + 1}">${glyph(g)}<span>${n}</span><span class="kbd kbd--bare">${i + 1}</span></button>`).join("") + `</div></div>`);
  const looksTiles = () => html(`<div class="block bt-looks">${looksLabel}<div class="bt-tiles">` +
    LOOKS.map(([n, g], i) => `<button class="bt-tile${i === 2 ? " is-on" : ""}" title="${n}"><i>${glyph(g)}</i><span><b>${n}</b><span class="kbd kbd--bare">⌃⌥${i + 1}</span></span></button>`).join("") + `</div></div>`);
  document.addEventListener("click", (e) => {
    const b = e.target.closest(".bt-look, .bt-tile");
    if (!b) return;
    b.parentElement.querySelectorAll(".is-on").forEach((x) => x.classList.remove("is-on"));
    b.classList.add("is-on");
  });

  // ---------- Lớp: dải lớp của mẫu, dựng đứng, thêm ô Clip (F7) ----------
  const bar = $("#layerbar");
  function addClip() {
    if (bar.querySelector('[data-cell="clip"]')) return;
    const first = bar.querySelector(".lcell");
    if (!first) return;
    const lvl = first.querySelector(".lvl") ? first.querySelector(".lvl").outerHTML : "";
    first.insertAdjacentHTML("afterend", `<div class="lcell" data-cell="clip"><div class="lcell__top">${lvl}<span>Clip</span><i class="lamp is-idle"></i></div>` +
      `<div class="lcell__what" title="Trống">Trống</div><div class="lcell__tools"><button class="lcell__x" aria-label="Xoá Clip" data-tip="Xoá Clip" data-kbd="F7">${TC.icon("x", "i--sm")}F7</button></div></div>`);
  }
  new MutationObserver(addClip).observe(bar, { childList: true });
  addClip();
  const layersBlock = () => {
    const el = html(`<div class="block bt-layers"><div class="block__label">Lớp đang lên màn<span>trên cùng ở trên</span></div></div>`);
    el.append(bar, $(".layer-actions"));
    return el;
  };

  // ---------- Khối công cụ có thẻ ----------
  const mainBlock = $("#pv-main").closest(".block");
  const stageBlock = $("#pv-stage").closest(".block");
  const clockBlock = $("#clock").closest(".block");
  const trHost = $("#tr-host");
  function stageTools() {
    stageBlock.insertAdjacentHTML("beforeend",
      `<div class="bt-cue"><span>Đếm ngược</span><b>05:00</b><button class="btn btn--sm">Bắt đầu</button><button class="btn btn--sm btn--quiet">Đặt lại</button></div>` +
      `<div class="bt-cue bt-cue--msg"><input value="" placeholder="Thông báo cho người đứng bục…" aria-label="Thông báo lên màn hình nhắc"><button class="btn btn--sm">Gửi</button></div>`);
  }
  function tools(tabs, selected) {
    const el = html(`<div class="bt-tools"><nav class="tabs" aria-label="Công cụ">` +
      tabs.map(([id, name, lamp]) => `<button data-tool="${id}" class="${id === selected ? "is-selected" : ""}">${lamp ? `<i class="lamp ${lamp}"></i>` : ""}${name}</button>`).join("") +
      `</nav><div class="bt-tools__body"></div></div>`);
    const body = el.querySelector(".bt-tools__body");
    tabs.forEach(([id, , , node]) => { node.dataset.toolBody = id; node.hidden = id !== selected; body.append(node); });
    el.querySelector(".tabs").addEventListener("click", (e) => {
      const b = e.target.closest("button");
      if (!b) return;
      el.querySelectorAll(".tabs button").forEach((x) => x.classList.toggle("is-selected", x === b));
      body.querySelectorAll("[data-tool-body]").forEach((x) => { x.hidden = x.dataset.toolBody !== b.dataset.tool; });
    });
    return el;
  }
  const toolbarClock = () => $(".toolbar__group").prepend(html(`<span class="meter bt-clock" data-tip="Giờ thật · mục này bắt đầu 9:10, dự kiến 9:07" data-tip-pos="left"><b>9:12:48</b><span>Trễ 3 phút</span></span>`));

  const right = $(".right");
  if (bt === "a") {
    // Cột phát: Đầu ra chính, Cảnh, Lớp cố định; phần còn lại là thẻ công cụ
    stageTools(); toolbarClock();
    mainBlock.after(looksBlock());
    right.append(layersBlock(), tools([["stage", "Màn nhắc", "", stageBlock], ["tr", "Phiên dịch", "is-ok", trHost], ["clock", "Đồng hồ", "", clockBlock]], "stage"));
  }
  if (bt === "b") {
    // Tường màn hình: một dải trên cùng chứa hai màn, lớp, cảnh, công cụ; bên dưới chỉ còn nội dung
    toolbarClock();
    const band = html(`<div class="bt-band"></div>`);
    stageBlock.classList.add("bt-stagecell");
    // Ô màn hình Zoom: Nhận về (hình cửa sổ Zoom đang bắt) hoặc Gửi đi (hình Cửa sổ phát, camera ảo đang đưa lên Zoom)
    const face = (c) => `<i style="background:${c}"><svg viewBox="0 0 32 18" aria-hidden="true"><circle cx="16" cy="7" r="3.2"/><path d="M9 18c0-4 3-6 7-6s7 2 7 6z"/></svg></i>`;
    const zoomCell = html(`<div class="block bt-zoomcell"><div class="preview"><div class="preview__head"><i class="lamp is-ok"></i><span class="preview__name">Zoom</span>` +
      `<span class="seg seg--sm bt-zoomseg" role="radiogroup" aria-label="Hình Zoom"><button class="is-selected" data-z="in" data-tip="Hình đang nhận từ cửa sổ Zoom">Nhận về</button><button data-z="out" data-tip="Hình Hệ thống đang gửi lên Zoom">Gửi đi</button></span></div>` +
      `<div class="preview__frame"><div class="bt-zoomin">${["#2b3440", "#3a2f2a", "#27353a", "#33303f", "#2f3a2e", "#3b3330"].map(face).join("")}</div><div class="bt-zoomout" hidden></div><span class="preview__badge pill">5 khung/giây</span></div></div></div>`);
    zoomCell.querySelector(".bt-zoomseg").addEventListener("click", (e) => {
      const b = e.target.closest("button");
      if (!b) return;
      const out = b.dataset.z === "out";
      zoomCell.querySelectorAll(".bt-zoomseg button").forEach((x) => x.classList.toggle("is-selected", x === b));
      if (out) zoomCell.querySelector(".bt-zoomout").innerHTML = $("#pv-main .slide-render").outerHTML.replace(/id="[^"]*"/g, "");
      zoomCell.querySelector(".bt-zoomin").hidden = out; zoomCell.querySelector(".bt-zoomout").hidden = !out;
      zoomCell.querySelector(".preview__badge").textContent = out ? "Cửa sổ phát · 30 khung/giây" : "5 khung/giây";
    });
    // Bản 2 (sau tự phản biện 2026-12-03): ba nhóm đọc từ trái sang phải, không còn thẻ ẩn nội dung ở 1920.
    // Nhóm LED: khung LED lớn, Lớp (kèm nút điều khiển video), Cảnh. Nhóm đầu ra phụ: Màn nhắc, Zoom. Rồi Phiên dịch.
    mainBlock.classList.add("bt-maincell");
    stageBlock.classList.add("bt-side");
    zoomCell.classList.add("bt-side");
    stageBlock.insertAdjacentHTML("beforeend",
      `<div class="bt-cue bt-cue--count"><b data-tip="Đếm ngược trên màn hình nhắc. Bấm để đặt phút giây">05:00</b><button class="btn btn--sm">Bắt đầu đếm</button><button class="ibtn ibtn--sm" aria-label="Đặt lại" data-tip="Đặt lại" data-icon="undo"></button></div>` +
      `<div class="bt-cue bt-cue--msg"><input value="" placeholder="Thông báo cho người đứng bục…" aria-label="Thông báo lên màn hình nhắc"><button class="btn btn--sm">Gửi</button></div>`);
    zoomCell.insertAdjacentHTML("beforeend",
      `<div class="bt-cue bt-cue--two"><button class="btn btn--sm" data-tip="Đưa hình Zoom lên LED">Lên LED<span class="kbd">F5</span></button><button class="btn btn--sm" data-tip="Đưa hình Zoom lên màn hình nhắc" data-kbd="⌃⌘Z">Lên màn nhắc</button></div>`);
    // Phiên dịch thu gọn (Phuoc 2026-12-03): trạng thái, bật tắt, nơi nhận, câu mới nhất; nút mở rộng mở bảng đầy đủ
    const trCell = html(`<div class="block bt-trmini"><div class="block__label"><span class="bt-trmini__name"><i class="lamp is-ok"></i>Phiên dịch</span><button class="ibtn ibtn--sm ibtn--bare" aria-label="Mở bảng Phiên dịch đầy đủ" data-tip="Mở bảng đầy đủ: lời đang dịch, mức âm, bối cảnh" data-icon="window"></button></div>` +
      `<div class="bt-trmini__state">Đang nghe · Bàn trộn</div>` +
      `<button class="btn btn--block bt-trmini__power">Tắt dịch</button>` +
      `<select class="select" aria-label="Chiều dịch"><option>Việt ⇄ Anh (hai chiều)</option><option>Việt sang Anh</option><option>Anh sang Việt</option></select>` +
      `<div class="bt-trmini__dest"><span class="faint">Phụ đề lên</span><span class="seg seg--sm seg--block"><button class="is-selected">LED</button><button class="is-selected">Zoom</button><button>Màn nhắc</button></span></div>` +
      `<button class="btn btn--sm btn--block">Người nói mới</button>` +
      `<p class="bt-trmini__last" title="Câu mới nhất">For God so loved the world, that he gave his only begotten Son.</p></div>`);
    trHost.hidden = true;
    document.body.append(trHost);
    clockBlock.remove();
    band.append(mainBlock, layersBlock(), looksBlock(), stageBlock, zoomCell, trCell);
    // Bản 6: Phiên dịch mặc định gập; tự mở khi bật dịch (mẫu: bấm vào thanh để mở).
    if (q.get("tr") !== "open") trCell.classList.add("is-collapsed");
    $("#cols").before(band);
    // Nút điều khiển video ngay trên ô lớp đang phát video
    const addTransport = () => {
      const t = bar.querySelector('[data-cell="bg"][style*="--p"] .lcell__tools');
      if (!t || t.querySelector("[data-tr]")) return;
      t.insertAdjacentHTML("afterbegin", `<button class="ibtn ibtn--sm ibtn--bare" data-tr aria-label="Tạm dừng" data-tip="Tạm dừng video" data-icon="pause"></button><button class="ibtn ibtn--sm ibtn--bare" data-tr aria-label="Phát lại từ đầu" data-tip="Phát lại từ đầu" data-icon="undo"></button>`);
      TC.fill(t);
    };
    new MutationObserver(addTransport).observe(bar, { childList: true });
    addTransport();
    // Nút sang trang ở chân lưới, cạnh chỗ con trỏ đang làm việc
    $(".grid-foot").insertAdjacentHTML("afterbegin", `<span class="bt-nav"><button class="btn btn--sm" data-tip="Trang trước" data-kbd="←">‹ Trước</button><button class="btn btn--sm btn--primary" data-tip="Trang kế tiếp" data-kbd="Space">Kế tiếp ›<span class="kbd">Space</span></button></span>`);
    const seg = $("#layout-seg"); if (seg) seg.hidden = true;
    // Chương trình nổi bật: mục đang chiếu thành phiến lớn, mục kế có nhãn, mục đã qua mờ đi
    const markPlan = () => {
      const rows = [...document.querySelectorAll("#plan .row")];
      const i = rows.findIndex((r) => r.classList.contains("is-selected"));
      if (i < 0 || rows[i].querySelector(".bt-onair")) return;
      rows.forEach((r, k) => { if (!r.classList.contains("row--heading")) r.classList.toggle("bt-past", k < i); });
      rows[i].classList.add("bt-live");
      rows[i].querySelector(".row__sub").insertAdjacentHTML("afterbegin", `<span class="bt-onair">Đang chiếu</span>`);
      const nx = rows.slice(i + 1).find((r) => !r.classList.contains("row--heading"));
      if (nx) { nx.classList.add("bt-next"); nx.querySelector(".row__sub").insertAdjacentHTML("afterbegin", `<span class="bt-upnext">Kế tiếp</span>`); }
    };
    new MutationObserver(markPlan).observe($("#plan"), { childList: true });
    markPlan();
    $(".plan-head").insertAdjacentHTML("afterend", `<div class="bt-planbar"><span>Mục 5 / 10</span><i><b style="width:42%"></b></i><span>còn 53 phút</span></div>`);
    // Khung Media: cột danh sách phát (Phuoc 2026-12-03: "nên có chia playlist để tiện quản lý")
    const LISTS = [["Tất cả", "", 18, 1], ["Hay dùng", "⌃1–9", 9], null, ["Nền thờ phượng", "Nền", 6], ["Clip Mùa Vọng", "Clip", 4], ["Thông báo tuần này", "Lớp phủ", 3], ["Nhạc trước giờ nhóm", "Âm thanh", 5], ["Hình buổi nhóm 30/11", "", 12]];
    const lists = html(`<aside class="bt-lists" aria-label="Danh sách phát">` + LISTS.map((l) => l === null ? `<div class="bt-lists__label">Danh sách phát</div>` :
      `<button class="bt-list${l[3] ? " is-selected" : ""}" title="${l[0]}"><span class="bt-list__name">${l[0]}</span><span class="bt-list__meta">${l[1] ? `<em>${l[1]}</em>` : ""}<b>${l[2]}</b></span></button>`).join("") +
      `<button class="bt-list bt-list--add">+ Danh sách mới</button></aside>`);
    const mrow = html(`<div class="bt-mrow"><div class="bt-mcol"></div></div>`);
    $("#mbody").before(mrow);
    mrow.prepend(lists);
    mrow.querySelector(".bt-mcol").append($("#mnote"), $("#mbody"));
    lists.addEventListener("click", (e) => { const b = e.target.closest(".bt-list:not(.bt-list--add)"); if (!b) return; lists.querySelectorAll(".is-selected").forEach((x) => x.classList.remove("is-selected")); b.classList.add("is-selected"); });
    // Cột trái: bấm vào phần nào thì phần đó cao lên; mặc định Thư viện (Bài hát) cao hơn (Phuoc 2026-12-03)
    const parts = [...document.querySelectorAll(".left > section")];
    const focus = (el) => parts.forEach((x) => x.classList.toggle("bt-focus", x === el));
    parts.forEach((x) => x.addEventListener("pointerdown", () => focus(x), true));
    parts.forEach((x) => x.addEventListener("focusin", () => focus(x)));
    focus(new URLSearchParams(location.search).get("focus") === "lib" ? parts[1] : parts[0]);
    const liveRow = $("#plan .is-live, #plan .is-selected, #plan [aria-current]");
    const sc = liveRow && liveRow.closest(".panel__body");
    if (sc) setTimeout(() => { sc.scrollTop = liveRow.offsetTop - sc.offsetTop - sc.clientHeight / 2 + liveRow.offsetHeight / 2; }, 0);
  }
  if (bt === "c") {
    // Ngăn dưới: cột phải chỉ còn hai màn và lớp; Cảnh và Phiên dịch nằm ngang dưới lưới
    right.insertBefore(layersBlock(), clockBlock);
    trHost.hidden = true;
    const dock = html(`<div class="bt-dock"></div>`);
    dock.append(looksTiles(), html(`<div class="block bt-interp"><div class="block__label"><span style="color:var(--text);font-weight:600;display:inline-flex;align-items:center;gap:6px"><i class="lamp is-ok"></i>Phiên dịch · Đang nghe</span><span>Hai chiều Việt ⇄ Anh</span></div>` +
      `<div class="bt-interp__cols"><p><span class="faint">Tiếng Việt</span>Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài.</p><p><span class="faint">English</span>For God so loved the world, that he gave his only begotten Son.</p></div>` +
      `<div class="bt-interp__row"><button class="btn btn--sm">Tắt dịch</button><button class="btn btn--sm">Người nói mới</button><button class="btn btn--sm">Bối cảnh…</button><button class="btn btn--sm">Phụ đề LED</button></div></div>`));
    $(".center").append(dock);
  }
  if (bt === "b") {
    const band = $(".bt-band"), win = $("#win");
    let K = 1;
    // Thu gọn từng ô của dải: nút ‹ ở đầu ô; bấm vào dải hẹp để mở lại
    [[".bt-layers", "Lớp"], [".bt-looks", "Cảnh"], [".bt-stagecell", "Màn hình nhắc"], [".bt-zoomcell", "Zoom"], [".bt-trmini", "Phiên dịch"]].forEach(([sel, name]) => {
      const c = band.querySelector(sel);
      if (!c) return;
      c.dataset.name = name;
      const head = c.querySelector(".block__label, .preview__head");
      const b = html(`<button class="bt-fold" aria-label="Thu gọn ô ${name}" data-tip="Thu gọn ô ${name}">‹</button>`);
      head.append(b);
      b.addEventListener("click", (e) => { e.stopPropagation(); c.classList.add("is-collapsed"); });
      c.addEventListener("click", () => c.classList.remove("is-collapsed"), true);
      c.addEventListener("click", (e) => { if (e.target === b) c.classList.add("is-collapsed"); });
    });
    // Mép dưới dải: kéo để đổi chiều cao (khung LED lớn nhỏ theo), bấm đúp về mặc định
    const grip = html(`<div class="bt-bandgrip" role="separator" aria-label="Kéo để đổi chiều cao dải màn hình" title="Kéo để khung LED lớn hay nhỏ, bấm đúp để về mặc định"></div>`);
    band.after(grip);
    grip.addEventListener("pointerdown", (e) => {
      e.preventDefault(); grip.setPointerCapture(e.pointerId); grip.classList.add("is-dragging");
      const y0 = e.clientY, h0 = band.getBoundingClientRect().height / K;
      const move = (ev) => band.style.setProperty("--band-h", Math.round(Math.max(200, Math.min(520, h0 + (ev.clientY - y0) / K))) + "px");
      const up = () => { grip.classList.remove("is-dragging"); grip.removeEventListener("pointermove", move); grip.removeEventListener("pointerup", up); };
      grip.addEventListener("pointermove", move); grip.addEventListener("pointerup", up);
    });
    grip.addEventListener("dblclick", () => band.style.removeProperty("--band-h"));
    // Bấm đúp khung LED: phóng cả dải; bấm đúp lần nữa hoặc Esc để về
    $("#pv-main").addEventListener("dblclick", () => band.classList.toggle("is-max"));
    // Nút cạnh phải thanh công cụ (⌥⌘0): ẩn hiện dải, khi ẩn còn khung LED nhỏ ở góc
    const mini = html(`<div class="bt-minipv" hidden title="Bấm để hiện lại dải màn hình"><div class="preview__frame"></div><p>Đầu ra chính · bấm để hiện lại dải</p></div>`);
    win.append(mini);
    const toggleBand = () => {
      band.hidden = !band.hidden; grip.hidden = band.hidden; mini.hidden = !band.hidden;
      if (band.hidden) mini.querySelector(".preview__frame").innerHTML = $("#pv-main .slide-render").outerHTML.replace(/id="[^"]*"/g, "");
    };
    $("#btn-right").addEventListener("click", toggleBand);
    mini.addEventListener("click", toggleBand);
    $("#btn-right").dataset.tip = "Ẩn hoặc hiện dải màn hình";
    // Phiên dịch: nút mở bảng đầy đủ
    const pop = html(`<div class="bt-trpop" hidden></div>`);
    win.append(pop);
    const trBtn = band.querySelector(".bt-trmini .ibtn");
    trBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      if (pop.hidden) {
        pop.append(trHost); trHost.hidden = false;
        const r = band.querySelector(".bt-trmini").getBoundingClientRect(), w = win.getBoundingClientRect();
        pop.style.top = (r.top - w.top) / K + 40 + "px"; pop.style.right = "8px";
      }
      pop.hidden = !pop.hidden;
    });
    addEventListener("keydown", (e) => { if (e.key === "Escape") { pop.hidden = true; band.classList.remove("is-max"); } });
    // Cột danh sách phát: thu gọn
    const lists = $(".bt-lists");
    const lf = html(`<button class="bt-lists__fold" aria-label="Thu gọn hoặc mở cột danh sách phát">‹ Thu gọn</button>`);
    lists.prepend(lf);
    lf.addEventListener("click", () => { const f = lists.classList.toggle("is-folded"); lf.textContent = f ? "›" : "‹ Thu gọn"; });
    // Phong cách
    const setStyle = (v) => { if (v && v !== "ban-tron") document.documentElement.setAttribute("data-style", v); else document.documentElement.removeAttribute("data-style"); };
    setStyle(q.get("style"));
    // Chế độ bấm thử: cửa sổ ứng dụng cố định 1920 điểm, thu phóng cho vừa trang; thanh thử ở trên cùng
    if (window.TC_FIT) {
      const barEl = html(`<div class="bt-testbar"><b>Mẫu bấm thử</b><span>Phong cách</span><span class="seg seg--sm" id="bt-style"><button class="is-selected" data-v="ban-tron">Bàn trộn (hiện tại)</button><button data-v="modun">Mô-đun</button><button data-v="phang">Phẳng</button></span>` +
        `<span class="tip">Thử: kéo vạch dưới dải màn hình · bấm đúp khung LED · nút ‹ ở đầu mỗi ô · bấm vào Chương trình hoặc Bài hát · nút cửa sổ ở ô Phiên dịch · nút góc phải thanh công cụ</span></div>`);
      document.body.append(barEl);
      barEl.querySelector("#bt-style").addEventListener("click", (e) => {
        const b = e.target.closest("button"); if (!b) return;
        barEl.querySelectorAll("#bt-style button").forEach((x) => x.classList.toggle("is-selected", x === b));
        setStyle(b.dataset.v);
      });
      const fit = () => {
        K = Math.min(1, document.documentElement.clientWidth / 1920);
        const hh = Math.max(600, (innerHeight - 38) / K);
        win.style.cssText = `width:1920px;height:${hh}px;zoom:${K};margin-top:${38 / K}px;`;
      };
      document.documentElement.style.overflow = "hidden";
      document.body.style.cssText = "height:auto;overflow:hidden;";
      fit(); addEventListener("resize", fit);
    }
  }
  TC.fill(document.body);
  dispatchEvent(new Event("resize"));
})();
