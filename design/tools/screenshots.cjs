// Chụp ảnh mẫu: node design/tools/screenshots.cjs [màn...]
// Chỉ giao diện tối (Phuoc bỏ giao diện sáng 2026-11-28), deviceScaleFactor 2.
// Báo lỗi console, tràn ngang và chữ bị cắt mà không có chú giải (title hoặc aria-label).
// Mỗi mục: tệp, tên ảnh, trạng thái (?state=), phần tử cần cuộn tới, bộ cỡ.
const { chromium } = require("playwright");
const path = require("path");
const dir = path.resolve(__dirname, "..");
const MAC = [[1280, 800], [1512, 945], [1920, 1080]];   // cửa sổ ứng dụng Mac
const PHONE = [[390, 844], [820, 1180], [1280, 800]];   // trang web trên điện thoại, máy tính bảng
const OUTPUT = [[1920, 1080]];                           // hình ra đầu ra
const SHOTS = [
  { file: "live" },
  { file: "editor" },
  { file: "library" },
  { file: "settings-outputs" },
  { file: "stage" },
  // TZ.1: cửa sổ phát
  { file: "settings-outputs", name: "settings-outputs-phat", scroll: "#bc-title" },
  { file: "live", name: "live-phat-nho", state: "broadcast-small" },
  // TZ.2: camera ảo
  { file: "settings-outputs", name: "settings-outputs-camera-cho-duyet", state: "cam-approve", scroll: "#bc-title" },
  { file: "settings-outputs", name: "settings-outputs-camera-mo-lai", state: "cam-relaunch", scroll: "#bc-title" },
  { file: "settings-outputs", name: "settings-outputs-camera-dang-dung", state: "cam-inuse", scroll: "#bc-title" },
  { file: "settings-outputs", name: "settings-outputs-camera-go", state: "cam-uninstall", scroll: "#bc-title" },
  { file: "settings-outputs", name: "settings-outputs-camera-thu-muc", state: "cam-move", scroll: "#bc-title" },
  // TP.1m: phiên dịch
  { file: "translation" },
  { file: "live", name: "live-phien-dich", state: "tr-holding", scroll: "#tr-host" },
  { file: "settings-translation" },
  { file: "settings-translation", name: "settings-translation-an-toan", scroll: "#g-safe" },
  { file: "settings-translation", name: "settings-translation-xoa", state: "confirm" },
  // TP.4m: bổ sung hai dịch vụ, mã Zoom, dòng sửa, chi phí buổi này, đèn gửi tiếng
  { file: "settings-translation", name: "settings-translation-dich-vu", scroll: "#g-svc" },
  { file: "settings-translation", name: "settings-translation-khoa-loi", state: "key-fail", scroll: "#g-svc" },
  { file: "settings-translation", name: "settings-translation-zoom", state: "zoom-ok", scroll: "#g-zoom" },
  { file: "settings-translation", name: "settings-translation-zoom-loi", state: "zoom-bad", scroll: "#g-zoom" },
  { file: "live", name: "live-phien-dich-dang-nghe", state: "tr-listening", scroll: "#tr-host" },
  // TA.2 Trợ lý soạn (mẫu PR 2): cửa sổ lớn, trái lời gốc, phải bản nháp các trang như trên LED
  { file: "compose-assistant", name: "tro-ly-soan-luat", state: "rules" },
  { file: "compose-assistant", name: "tro-ly-soan-ai", state: "ai-done" },
  { file: "compose-assistant", name: "tro-ly-soan-ai-dang-chay", state: "ai-running", sizes: [MAC[1]] },
  { file: "compose-assistant", name: "tro-ly-soan-ai-loi", state: "ai-error", sizes: [MAC[0]] },
  { file: "compose-assistant", name: "tro-ly-soan-sua-trang", state: "edit", sizes: [MAC[1], MAC[2]] },
  { file: "compose-assistant", name: "tro-ly-soan-mot-o", state: "mixed", sizes: [MAC[0]] },
  { file: "compose-assistant", name: "tro-ly-soan-trong", state: "empty", sizes: [MAC[0]] },
  { file: "compose-assistant", name: "tro-ly-soan-chuong-trinh", state: "plan", sizes: [MAC[0], MAC[2]] },
  // TA.1 Gợi ý câu Kinh Thánh (mẫu PR 2): A dải trong tab Kinh Thánh (khuyến nghị), B dòng trong khối Phiên dịch
  { file: "live", name: "live-goi-y-cau-a", state: "sg-strip" },
  { file: "live", name: "live-goi-y-cau-xem-truoc", state: "sg-preview" },
  { file: "live", name: "live-goi-y-cau-tab-khac", state: "sg-dot", sizes: [MAC[0]] },
  { file: "live", name: "live-goi-y-cau-chi-nghe", state: "sg-listen", scroll: "#tr-host", sizes: [MAC[0], MAC[2]] },
  { file: "live", name: "live-goi-y-cau-b", state: "sg-panel", scroll: "#tr-host" },
  // TD.7 Bảng bấm nhanh, TD.6 Vòng trước giờ nhóm (mẫu bổ sung vào live)
  { file: "live", name: "live-bam-nhanh-a", query: "layout=a" },
  { file: "live", name: "live-bam-nhanh-b", query: "layout=b", sizes: [MAC[0], MAC[1]] },
  { file: "live", name: "live-bam-nhanh-dang-len-a", state: "q-active", query: "layout=a" },
  { file: "live", name: "live-bam-nhanh-mat-dich-a", state: "q-lost", query: "layout=a", sizes: [MAC[1], MAC[2]] },
  { file: "live", name: "live-bam-nhanh-mo-rong-a", state: "q-expand", query: "layout=a" },
  { file: "live", name: "live-bam-nhanh-mo-rong-b", state: "q-expand", query: "layout=b", sizes: [MAC[1], MAC[2]] },
  { file: "live", name: "live-bam-nhanh-menu-a", state: "q-menu", query: "layout=a" },
  { file: "live", name: "live-bam-nhanh-menu-ghim-a", state: "q-menu-pinned", query: "layout=a", sizes: [MAC[1], MAC[2]] },
  { file: "live", name: "live-vong-hop-thoai", state: "loop-dialog" },
  { file: "live", name: "live-vong-dang-chay", state: "loop-plan" },
  { file: "live", name: "live-vong-toi-gio", state: "loop-due" },
  { file: "stage", name: "stage-phu-de", state: "captions" },
  // Giai đoạn 5 M1: remote web (điện thoại), Cài đặt › Từ xa, Cài đặt › Phím tắt
  { file: "remote-web", sizes: PHONE },
  ...[["pair", "ghep"], ["pair-wrong", "ghep-sai"], ["advance", "chi-sang-trang"], ["plan", "chuong-trinh"], ["quick", "bam-nhanh"],
    ["layers", "lop"], ["offline", "mat-ket-noi"], ["locked", "dang-khoa"], ["revoked", "bi-go"]].map(([state, n]) =>
    ({ file: "remote-web", name: `remote-web-${n}`, state, sizes: state === "advance" || state === "plan" ? PHONE : [PHONE[0]] })),
  { file: "settings-remote" },
  ...[["pairing", "ghep"], ["confirm", "go"], ["empty", "trong"], ["port", "cong-ban"], ["off", "tat"]].map(([state, n]) =>
    ({ file: "settings-remote", name: `settings-remote-${n}`, state, sizes: [MAC[0]] })),
  { file: "settings-shortcuts" },
  ...[["recording", "ghi-phim"], ["duplicate", "trung"], ["system", "phim-he-thong"], ["menu", "phim-menu"], ["typing", "phim-chu"],
    ["stage", "de-bang-san-khau"], ["clicker", "phim-bam-chuyen-trang"], ["missing", "mat-dich"], ["search", "tim"], ["reset", "tra-mac-dinh"]].map(([state, n]) =>
    ({ file: "settings-shortcuts", name: `settings-shortcuts-${n}`, state, sizes: [MAC[0]] })),
  { file: "captions-phone", sizes: PHONE },
  { file: "captions-phone", name: "captions-phone-cho", state: "waiting", sizes: [PHONE[0]] },
  { file: "captions-phone", name: "captions-phone-tam-dung", state: "paused", sizes: [PHONE[0]] },
  { file: "captions-phone", name: "captions-phone-mat-ket-noi", state: "offline", sizes: [PHONE[0]] },
  { file: "captions-phone", name: "captions-phone-dung-cuon", state: "scrolled", sizes: [PHONE[0]] },
  ...["b", "c", "khoi"].flatMap((k) => [
    { file: "captions-output", name: `captions-output-${k}-trang-vi`, query: `style=${k}&pos=duoi&bg=slide&lang=vi`, sizes: OUTPUT },
    { file: "captions-output", name: `captions-output-${k}-video-en`, query: `style=${k}&pos=duoi&bg=video&lang=en`, sizes: OUTPUT },
    { file: "captions-output", name: `captions-output-${k}-chu-duoi-vi`, query: `style=${k}&pos=duoi&bg=lower&lang=vi`, sizes: OUTPUT },
  ]),
  { file: "captions-output", name: "captions-output-khoi-mo-dun-vi", query: "style=khoi&pos=phai&bg=module&lang=vi", sizes: OUTPUT },
  { file: "captions-output", name: "captions-output-khoi-mo-dun-en", query: "style=khoi&pos=phai&bg=module&lang=en&guides=1", sizes: OUTPUT },
  { file: "captions-output", name: "captions-output-vung", query: "style=b&bg=lower&lang=vi&guides=1", sizes: OUTPUT },
  { file: "captions-output", name: "captions-output-qr", query: "style=b&bg=slide&lang=vi&qr=1", sizes: OUTPUT },
  // TP.1m bổ sung (TB.2): trình soạn Cảnh đầu ra
  { file: "looks" },
  { file: "looks", name: "looks-dung-san", state: "builtin" },
  { file: "looks", name: "looks-de-chu", state: "overlap" },
  { file: "looks", name: "looks-da-ap-dung", state: "applied", sizes: [MAC[1]] },
  { file: "looks", name: "looks-dai-led", state: "strip" },
  { file: "looks", name: "looks-khoi-phu-de", state: "khoi" },
  { file: "looks", name: "looks-cua-so-phat", state: "broadcast", sizes: [MAC[1]] },
  { file: "settings-outputs", name: "settings-outputs-canh", scroll: "#look-title" },
  // T1.14 PR 1: Cửa sổ Soạn thảo riêng và bản nháp
  { file: "editor", name: "editor-cua-so-rieng", state: "win" },
  { file: "editor", name: "editor-ban-nhap", state: "win-draft" },
  { file: "editor", name: "editor-live-bat", state: "win-live" },
  { file: "editor", name: "editor-sua-noi-khac", state: "win-conflict", sizes: [MAC[0]] },
  { file: "editor", name: "editor-khoi-phuc-nhap", state: "win-restored", sizes: [MAC[1]] },
  { file: "editor", name: "editor-bo-nhap", state: "win-discard", sizes: [MAC[0]] },
  { file: "editor", name: "editor-dong-cua-so", state: "win-close", sizes: [MAC[0]] },
  { file: "editor", name: "editor-cua-so-hep", state: "win-drawer", sizes: [[960, 600]] },
  // T1.26: khung Thư viện trong trình soạn (A cột riêng, B hai thẻ, C bảng mở nhanh)
  { file: "editor", name: "editor-thu-vien-a", state: "lib" },
  { file: "editor", name: "editor-thu-vien-a-noi-dung", state: "lib-content" },
  { file: "editor", name: "editor-thu-vien-a-moi", state: "lib-new", sizes: [MAC[1]] },
  { file: "editor", name: "editor-thu-vien-a-menu-dong", state: "lib-row-menu", sizes: [MAC[1]] },
  { file: "editor", name: "editor-thu-vien-b", state: "lib-b", sizes: [MAC[1]] },
  { file: "editor", name: "editor-thu-vien-c", state: "lib-c", sizes: [MAC[1]] },
  { file: "live", name: "live-dang-sua-rieng", state: "editing" },
  // T1.17 PR 1: khung Media song song, dải lớp; A cạnh nhau, B dải dưới
  { file: "live", name: "live-media-a", query: "layout=a" },
  { file: "live", name: "live-media-b", query: "layout=b" },
  { file: "live", name: "live-media-lop-phu-a", state: "m-overlay", query: "layout=a", sizes: [MAC[1], MAC[2]] },
  { file: "live", name: "live-media-lop-phu-b", state: "m-overlay", query: "layout=b", sizes: [MAC[0]] },
  { file: "live", name: "live-media-cong-tac-a", state: "m-dest-ov", query: "layout=a", sizes: [MAC[1]] },
  { file: "live", name: "live-media-zoom-b", state: "m-zoom", query: "layout=b", sizes: [MAC[0]] },
  { file: "live", name: "live-media-nhan-phim-a", state: "m-focus", query: "layout=a", sizes: [MAC[2]] },
  { file: "live", name: "live-media-xem-truoc-a", state: "m-peek", query: "layout=a", sizes: [MAC[1]] },
  { file: "live", name: "live-media-xem-truoc-b", state: "m-peek", query: "layout=b", sizes: [MAC[0]] },
  { file: "live", name: "live-media-keo-a", state: "m-drag", query: "layout=a", sizes: [MAC[1]] },
  { file: "live", name: "live-media-am-thanh-b", state: "m-audio", query: "layout=b", sizes: [MAC[0], MAC[1]] },
  { file: "live", name: "live-media-theo-trang-a", state: "m-follow", query: "layout=a", sizes: [MAC[1]] },
  { file: "live", name: "live-media-co-gian-a", state: "m-resize", query: "layout=a", sizes: [MAC[2]] },
  { file: "live", name: "live-media-co-gian-b", state: "m-resize", query: "layout=b", sizes: [MAC[0]] },
  { file: "live", name: "live-media-an", state: "m-hidden", sizes: [MAC[0]] },
  // Sắp xếp lại màn Trực tiếp (2026-12-03): a Cột phát, b Tường màn hình, c Ngăn dưới
  { file: "live", name: "live-bo-tri-a", state: "tr-listening", query: "layout=a&bt=a" },
  { file: "live", name: "live-bo-tri-b", state: "tr-listening", query: "layout=a&bt=b" },
  { file: "live", name: "live-bo-tri-b-thu-vien", state: "tr-listening", query: "layout=a&bt=b&focus=lib", sizes: [MAC[2]] },
  { file: "live", name: "live-bo-tri-b-modun", state: "tr-listening", query: "layout=a&bt=b&style=modun", sizes: [MAC[2]] },
  { file: "live", name: "live-bo-tri-b-phang", state: "tr-listening", query: "layout=a&bt=b&style=phang", sizes: [MAC[2]] },
  { file: "live", name: "live-bo-tri-c", state: "tr-listening", query: "layout=a&bt=c", sizes: [MAC[0], MAC[2]] },
  // TZ.3: Nguồn Zoom
  { file: "zoom-source", name: "zoom-source-chon", sizes: [MAC[0]] },
  { file: "zoom-source", name: "zoom-source-cat", state: "crop", sizes: [MAC[0]] },
  { file: "zoom-source", name: "zoom-source-quyen", state: "permission", sizes: [MAC[0]] },
  { file: "zoom-source", name: "zoom-source-tu-choi", state: "denied", sizes: [MAC[0]] },
  { file: "zoom-source", name: "zoom-source-chua-mo", state: "no-zoom", sizes: [MAC[0]] },
  // TZ.4 PR 2: Nguồn bắt hình trong khung Media, hộp thiết lập nguồn
  { file: "input-sources" },
  { file: "input-sources", name: "input-sources-them", state: "add-menu", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-thiet-lap", state: "setup" },
  { file: "input-sources", name: "input-sources-ca-man", state: "setup-display", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-het-luot", state: "limit", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-mat-cua-so", state: "lost", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-chua-phep", state: "denied", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-chuot-phai", state: "menu", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-trong", state: "empty", sizes: [MAC[0]] },
  // TZ.8 + TZ.12: ô Zoom (đợt 1: phòng, Vào/Rời, Lên LED) và Bảng Sân khấu (đợt 2)
  { file: "zoom-stage" },
  { file: "zoom-stage", name: "zoom-stage-dot-1", state: "dot1" },
  { file: "zoom-stage", name: "zoom-stage-phong", state: "rooms" },
  { file: "zoom-stage", name: "zoom-stage-phong-tam", state: "quick", sizes: [MAC[0]] },
  { file: "zoom-stage", name: "zoom-stage-chua-vao", state: "idle", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-dang-vao", state: "joining", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-cho-quyen", state: "permission", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-chua-thiet-lap", state: "setup", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-roi-phong", state: "leave", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-tieu-diem", state: "spot" },
  { file: "zoom-stage", name: "zoom-stage-canh-nhau", state: "side", sizes: [MAC[2]] },
  { file: "zoom-stage", name: "zoom-stage-chia-se", state: "share", sizes: [MAC[2]] },
  { file: "zoom-stage", name: "zoom-stage-trang-2", state: "page2", sizes: [MAC[0]] },
  { file: "zoom-stage", name: "zoom-stage-chuot-phai", state: "menu", sizes: [MAC[2]] },
  { file: "zoom-stage", name: "zoom-stage-khoa", state: "locked", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-luu-bo-cuc", state: "save", sizes: [MAC[1]] },
  { file: "zoom-stage", name: "zoom-stage-mat-cau-noi", state: "lost", sizes: [MAC[1]] },
  // T1.23 Ngăn media theo lớp (Phuoc 2026-12-11)
  { file: "media-roles", name: "media-ngan-nen", state: "bg", sizes: [MAC[0], MAC[2]] },
  { file: "media-roles", name: "media-ngan-clip", state: "clip", sizes: [MAC[2]] },
  { file: "media-roles", name: "media-ngan-lop-phu", state: "ov", sizes: [MAC[2]] },
  { file: "media-roles", name: "media-ngan-chuyen", state: "menu", sizes: [MAC[0]] },
  { file: "media-roles", name: "media-ngan-keo", state: "drag", sizes: [MAC[2]] },
  { file: "media-roles", name: "media-ngan-tu-xep", state: "first", sizes: [MAC[1]] },
  // Chặng 1c: một lần duyệt cho TD.2, TD.8, TD.1, TD.4, TD.5 (Phuoc đồng ý thứ tự 2026-12-08)
  { file: "service-flow", name: "dong-chay-khoa", state: "lock", sizes: [MAC[2]] },
  { file: "service-flow", name: "dong-chay-kiem-tra", state: "check", sizes: [MAC[2]] },
  { file: "service-flow", name: "dong-chay-mau", state: "templates", sizes: [MAC[2]] },
  { file: "service-flow", name: "dong-chay-hanh-dong", state: "actions", sizes: [MAC[2]] },
  { file: "service-flow", name: "dong-chay-dong-ho", state: "timers", sizes: [MAC[2]] },
  // TD.9 Hành động theo mục (Phuoc chọn B 2026-12-15)
  { file: "service-flow", name: "hanh-dong-muc", state: "item-actions", full: true },
  // T1.25 Lớp đang lên màn, Bảng bấm nhanh, Thư viện, nút Live (Phuoc 2026-12-15)
  { file: "live-glance", name: "glance-a", state: "a" },
  { file: "live-glance", name: "glance-a-live-tat", state: "a-off", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-a-tam-dung", state: "a-paused", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-b", state: "b", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-khong-mau", state: "mono", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-media-lon", state: "media-lon", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-chi-chu", state: "chu", sizes: [MAC[0], MAC[2]] },
  { file: "live-glance", name: "glance-20-danh-sach", state: "pl-20", sizes: [MAC[2]] },
  { file: "live-glance", name: "glance-tim", state: "search", sizes: [MAC[0], MAC[2]] },
  // TV.0m camera và ghi hình (giai đoạn 3, mẫu chờ Phuoc duyệt)
  { file: "input-sources", name: "input-sources-camera-them", state: "cam-setup" },
  { file: "input-sources", name: "input-sources-camera-chua-cam", state: "cam-unplugged", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-camera-chua-phep", state: "cam-denied", sizes: [MAC[1]] },
  { file: "input-sources", name: "input-sources-camera-bi-dung", state: "cam-busy", sizes: [MAC[0]] },
  { file: "input-sources", name: "input-sources-camera-chuot-phai", state: "cam-menu", sizes: [MAC[2]] },
  { file: "looks", name: "looks-camera-gui-zoom", state: "cam-send" },
  { file: "looks", name: "looks-camera-them-vung", state: "cam-add", sizes: [MAC[1], MAC[2]] },
  { file: "looks", name: "looks-camera-chua-co", state: "cam-none", sizes: [MAC[0]] },
  { file: "recording", name: "recording-dang-ghi" },
  { file: "recording", name: "recording-san-sang", state: "ready", sizes: [MAC[1]] },
  { file: "recording", name: "recording-sap-day", state: "warn", sizes: [MAC[0], MAC[2]] },
  { file: "recording", name: "recording-khong-tieng", state: "warn-audio", sizes: [MAC[1]] },
  { file: "recording", name: "recording-loi", state: "error", sizes: [MAC[2]] },
  { file: "recording", name: "recording-hoi-dung", state: "stop", sizes: [MAC[1]] },
  { file: "recording", name: "recording-hoi-thoat", state: "quit", sizes: [MAC[0]] },
  { file: "recording", name: "recording-sau-khi-sap", state: "crash", sizes: [MAC[0]] },
  { file: "recording", name: "settings-recording", state: "settings" },
  { file: "recording", name: "settings-recording-rieng", state: "settings-own", sizes: [MAC[1]] },
  { file: "recording", name: "settings-audio-kenh-clip", state: "audio" },
  { file: "recording", name: "settings-audio-loa-2-kenh", state: "audio-2ch", sizes: [MAC[0]] },
  // Mẫu gom M-N (LED nâng cao, điều khiển ngoài): N11.4, N11.5, N7.3, N3a.3, N3b.2, N8.3.
  ...[["midi-listen", "cho-nut"], ["midi-assigned", "da-gan-nut"], ["midi-dup", "trung-nut"], ["midi-away", "nut-vang"]].map(([state, n]) =>
    ({ file: "settings-shortcuts", name: `settings-shortcuts-${n}`, state, sizes: [MAC[0]] })),
  { file: "settings-control-devices" },
  ...[["token", "ma-dieu-khien"], ["add", "them-thiet-bi"], ["test-ok", "gui-thu-duoc"], ["test-fail", "gui-thu-loi"], ["midi-away", "ban-midi-vang"], ["osc-off", "osc-tat"], ["port", "cong-ban"], ["empty", "trong"]].map(([state, n]) =>
    ({ file: "settings-control-devices", name: `settings-control-devices-${n}`, state, sizes: [MAC[0]] })),
  { file: "service-flow", name: "service-flow-lenh-thiet-bi", state: "device-cmd" },
  { file: "generated-backgrounds" },
  ...[["menu", "chuot-phai"], ["edit", "sua"], ["live", "dang-len-led"], ["builtin", "dung-san"], ["warn", "chu-kho-doc"], ["broken", "tep-hong"]].map(([state, n]) =>
    ({ file: "generated-backgrounds", name: `generated-backgrounds-${n}`, state, sizes: state === "edit" ? MAC : [MAC[0]] })),
  ...[["adjust", "chinh-hinh"], ["adjust-pick", "lay-trang"], ["adjust-compare", "so-voi-goc"], ["adjust-copy", "chep-sang"]].map(([state, n]) =>
    ({ file: "input-sources", name: `input-sources-${n}`, state, sizes: state === "adjust" ? MAC : [MAC[0]] })),
  ...[["m-marks", "moc"], ["m-hover", "moc-re-chuot"], ["m-panel", "moc-bang"], ["m-empty", "moc-trong"], ["m-broken", "moc-hong"]].map(([state, n]) =>
    ({ file: "clip-seek", name: `clip-seek-${n}`, state, sizes: [MAC[2]] })),
  ...[["warp", "keo-goc"], ["warp-drag", "keo-goc-dang-keo"], ["warp-repaired", "keo-goc-sua-lai"], ["warp-confirm", "keo-goc-hoi"]].map(([state, n]) =>
    ({ file: "settings-outputs", name: `settings-outputs-${n}`, state, sizes: state === "warp" ? MAC : [MAC[0]] })),
  { file: "test-patterns", name: "test-patterns-menu" },
  ...[["on", "dang-len"], ["confirm", "hoi"], ["kinds", "bon-kieu"]].map(([state, n]) =>
    ({ file: "test-patterns", name: `test-patterns-${n}`, state, sizes: state === "kinds" ? [MAC[2]] : [MAC[0]] })),
  // T1.19 Khi phát hết (mục 6.1 của đặc tả)
  { file: "end-action" },
  { file: "end-action", name: "end-action-trinh-don", state: "menu" },
  { file: "end-action", name: "end-action-chon-dich", state: "pick" },
  { file: "end-action", name: "end-action-chuoi", state: "chain", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-mat-dich", state: "lost", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-muoi-giay-cuoi", state: "last10" },
  { file: "end-action", name: "end-action-da-het", state: "ended" },
  { file: "end-action", name: "end-action-doi-y", state: "override" },
  { file: "end-action", name: "end-action-da-doi-y", state: "overridden", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-chuot-phai", state: "ctx", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-bam-nhanh", state: "quick", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-tu-sang-trang", state: "slide", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-muc-chuong-trinh", state: "plan", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-pa-khac-tu-chon", state: "opt-diff", sizes: [MAC[1]] },
  { file: "end-action", name: "end-action-pa-man-hinh-nhac", state: "opt-stage", sizes: [MAC[1]] },
  // TB.3 PR 3: Thêm lớp và Bộ lọc trong trình soạn Cảnh đầu ra (mục 4.2 của đặc tả)
  { file: "looks", name: "looks-nhieu-lop", state: "l3" },
  { file: "looks", name: "looks-them-lop", state: "l3-add" },
  { file: "looks", name: "looks-chon-anh", state: "l3-pick", sizes: [MAC[1]] },
  { file: "looks", name: "looks-mang-mau", state: "l3-color", sizes: [MAC[1]] },
  { file: "looks", name: "looks-lam-mo-nen", state: "l3-bg-blur", sizes: [MAC[1]] },
  { file: "looks", name: "looks-chinh-mau", state: "l3-zoom-bw", sizes: [MAC[1]] },
  { file: "looks", name: "looks-cat", state: "l3-crop", sizes: [MAC[1]] },
  { file: "looks", name: "looks-doi-ten-lop", state: "l3-rename", sizes: [MAC[1]] },
  { file: "looks", name: "looks-chuot-phai-lop", state: "l3-menu", sizes: [MAC[1]] },
  { file: "looks", name: "looks-bo-loc-chu", state: "l3-text", sizes: [MAC[1]] },
  { file: "looks", name: "looks-lop-mo-thu-ba", state: "l3-blur-limit", sizes: [MAC[2]] },
  { file: "looks", name: "looks-du-16-lop", state: "l3-limit16", sizes: [MAC[1]] },
  { file: "looks", name: "looks-thieu-anh", state: "l3-missing", sizes: [MAC[1]] },
  { file: "looks", name: "looks-pa-ten-vung", state: "l3-vung", sizes: [MAC[1]] },
  // TL.4m Đèn bản gọn: ô Đèn ở Trực tiếp, cửa sổ Cảnh đèn, Cài đặt › Đèn (mẫu chờ Phuoc duyệt)
  { file: "lighting", name: "lighting-live", query: "view=live" },
  ...[["module-off", "tat-mang-den"], ["fading", "chuyen-canh"], ["overlay", "chong"], ["blackout", "tat-den"], ["gm", "can-tong"], ["lost", "rot-day"], ["noroute", "chua-co-duong"], ["offer", "moi-chay-lai"], ["compact", "cot-hep"]].map(([state, n]) =>
    ({ file: "lighting", name: `lighting-live-${n}`, state, query: "view=live", sizes: [MAC[0]] })),
  { file: "lighting", name: "lighting-scenes", query: "view=scenes" },
  ...[["preview", "xem-thu"], ["keep", "giu-nguyen"], ["override", "sua-rieng"], ["overlay", "canh-chong"], ["issue", "trung-ten"], ["dark", "toi-han"]].map(([state, n]) =>
    ({ file: "lighting", name: `lighting-scenes-${n}`, state, query: "view=scenes", sizes: [MAC[0]] })),
  { file: "lighting", name: "lighting-settings", query: "view=settings" },
  ...[["module-off", "tat-mang-den"], ["nodevice", "chua-thay-day"], ["lost", "rot-day"], ["overlap", "chong-dia-chi"], ["test", "thu-kenh"], ["grouped", "gom-nhom"]].map(([state, n]) =>
    ({ file: "lighting", name: `lighting-settings-${n}`, state, query: "view=settings", sizes: [MAC[0]] })),
  // Giai đoạn 7 (M1–M6): nhật ký buổi nhóm, bảo trì thư viện, trang hội chúng, tìm theo nghĩa và xuất, nhịp trang và dò
  // lời hát, người nói
  { file: "service-log" },
  ...[["xuat", "export"], ["ban-chep", "transcript"], ["hong", "damaged"]].map(([n, state]) => ({ file: "service-log", name: `service-log-${n}`, state, sizes: [MAC[1]] })),
  { file: "library-care" },
  ...[["chua-doc-duoc", "blocked"], ["thung-rac", "trash"], ["xung-dot", "conflict"], ["xung-dot-dang-chieu", "conflict-live"], ["xung-dot-chuong-trinh", "conflict-other"], ["sao-luu", "backup"], ["sao-luu-qua-lich", "backup-late"]]
    .map(([n, state]) => ({ file: "library-care", name: `library-care-${n}`, state, sizes: [MAC[1]] })),
  { file: "audience-web", sizes: PHONE },
  ...[["kinh-thanh", "scripture"], ["cho", "waiting"], ["chuong-trinh", "program"], ["loi-nhan", "message"], ["da-gui", "sent"], ["qua-nhanh", "too-soon"], ["da-dong", "closed"], ["mat-ket-noi", "offline"]]
    .map(([n, state]) => ({ file: "audience-web", name: `audience-web-${n}`, state, sizes: [PHONE[0]] })),
  { file: "audience-control", sizes: [MAC[1], MAC[2]] },
  ...[["cai-dat", "settings"], ["qr-tren-led", "qr"], ["chan", "mute"]].map(([n, state]) => ({ file: "audience-control", name: `audience-control-${n}`, state, sizes: [MAC[1]] })),
  { file: "library-meaning" },
  ...[["tat", "off"], ["dang-dung", "building"], ["to-loi", "sheet"], ["to-chuong-trinh", "sheet-program"], ["anh", "images"]].map(([n, state]) => ({ file: "library-meaning", name: `library-meaning-${n}`, state, sizes: [MAC[1]] })),
  { file: "live-follow" },
  ...[["tam-dung", "paused"], ["goi-y", "hint"], ["chua-nghe", "no-asr"], ["soan-thao", "editor"], ["dang-ghi", "recording"], ["cai-dat", "settings"]].map(([n, state]) => ({ file: "live-follow", name: `live-follow-${n}`, state, sizes: [MAC[1]] })),
  { file: "settings-speakers" },
  ...[["tat", "auto-off"], ["thieu-kenh", "missing"], ["chua-co-khoa", "paraphrase-nokey"], ["bang-phien-dich", "panel"]].map(([n, state]) => ({ file: "settings-speakers", name: `settings-speakers-${n}`, state, sizes: [MAC[1]] })),
  // TM.0m Máy con: Cài đặt › Máy con, cụm máy con trên thanh công cụ, cửa sổ và màn ghép của máy con (mẫu chờ Phuoc duyệt)
  { file: "nodes", name: "nodes-settings", state: "settings" },
  { file: "nodes", name: "nodes-settings-pair", state: "settings-pair", sizes: [MAC[1]] },
  { file: "nodes", name: "nodes-settings-pair-wrong", state: "settings-pair-wrong", sizes: [MAC[1]] },
  { file: "nodes", name: "nodes-settings-issues", state: "settings-issues", sizes: [MAC[1]] },
  { file: "nodes", name: "nodes-settings-empty", state: "settings-empty", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-toolbar", state: "toolbar", sizes: [MAC[1]] },
  { file: "nodes", name: "nodes-node-window", state: "node-window", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-window-lost", state: "node-window-lost", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-window-pair", state: "node-window-pair", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-window-version", state: "node-window-version", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-window-leave", state: "node-window-leave", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-welcome", state: "node-welcome", sizes: [MAC[0]] },
  { file: "nodes", name: "nodes-node-pairing", state: "node-pairing", sizes: [MAC[2]] },
  { file: "nodes", name: "nodes-node-pairing-search", state: "node-pairing-search", sizes: [MAC[2]] },
  { file: "nodes", name: "nodes-node-paired-waiting", state: "node-paired-waiting", sizes: [MAC[2]] },
  // TM.8m mẫu bổ sung máy con (2026-12-18): Cảnh đầu ra riêng từng màn (TM.8), Zoom và camera (TM.9), Đổi đồng khung,
  // nhập địa chỉ máy chủ (TM.7 để lại). Chờ Phuoc duyệt
  { file: "nodes", name: "nodes-settings-look", state: "settings-look", scroll: "#g-nodes" },
  { file: "nodes", name: "nodes-settings-look-menu", state: "settings-look-menu", scroll: "#g-nodes" },
  { file: "nodes", name: "nodes-settings-look-missing", state: "settings-look-missing", scroll: "#g-nodes" },
  { file: "nodes", name: "nodes-settings-inputs", state: "settings-inputs", scroll: ".nd[data-i='0']" },
  { file: "nodes", name: "nodes-settings-inputs-over", state: "settings-inputs-over", scroll: ".nd[data-i='0']" },
  { file: "nodes", name: "nodes-settings-sync", state: "settings-sync", scroll: "#g-opt" },
  { file: "nodes", name: "nodes-node-pairing-manual", state: "node-pairing-manual" },
  { file: "nodes", name: "nodes-node-window-look", state: "node-window-look" },
  // TM.12m mẫu bổ sung 2026-12-18: camera cắm ở máy con gửi hình về máy chủ (TM.12 mục 3.6). Chờ Phuoc duyệt
  { file: "nodes", name: "nodes-node-window-camera-off", state: "node-window-camera-off" },
  { file: "nodes", name: "nodes-node-window-camera-on", state: "node-window-camera-on" },
  { file: "nodes", name: "nodes-node-window-camera-denied", state: "node-window-camera-denied" },
  { file: "nodes", name: "nodes-settings-node-camera", state: "settings-node-camera", scroll: ".nd[data-i='1']" },
  { file: "input-sources", name: "input-sources-camera-may-con-them", state: "camera-add-node" },
  { file: "input-sources", name: "input-sources-camera-may-con-mat-lien-lac", state: "camera-node-lost" },
  { file: "input-sources", name: "input-sources-camera-doi-chinh", state: "camera-switch" },
];
const only = process.argv.slice(2);
(async () => {
  const browser = await chromium.launch();
  const problems = [];
  for (const shot of SHOTS) {
    const name = shot.name || shot.file;
    if (only.length && !only.includes(shot.file) && !only.includes(name)) continue;
    for (const [w, h] of shot.sizes || MAC) {
      const tag = `${name} ${w}`;
      const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 2 });
      page.on("console", (m) => m.type() === "error" && problems.push(`${tag}: console ${m.text()}`));
      page.on("pageerror", (e) => problems.push(`${tag}: ${e.message}`));
      await page.goto(`file://${dir}/${shot.file}.html?theme=dark&shot=1${shot.state ? `&state=${shot.state}` : ""}${shot.query ? `&${shot.query}` : ""}`);
      await page.evaluate(() => document.fonts.ready);
      if (shot.scroll) await page.evaluate((s) => document.querySelector(s).scrollIntoView({ block: "start" }), shot.scroll);
      await page.waitForTimeout(150);
      const r = await page.evaluate(() => {
        const out = { overflow: document.documentElement.scrollWidth > innerWidth, clipped: [] };
        document.querySelectorAll(".truncate, .row__title, .row__sub, .slide-card__label, .table td, .node__main span, .out-node span, .preview__screen, .cap-line").forEach((el) => {
          if (el.scrollWidth > el.clientWidth + 1 && !el.closest("[title],[aria-label]") && !el.title) out.clipped.push(el.textContent.trim().slice(0, 40));
        });
        return out;
      });
      if (r.overflow) problems.push(`${tag}: tràn ngang`);
      if (r.clipped.length) problems.push(`${tag}: chữ bị cắt không chú giải: ${r.clipped.slice(0, 4).join(" | ")}${r.clipped.length > 4 ? ` (+${r.clipped.length - 4})` : ""}`);
      await page.screenshot({ fullPage: !!shot.full, path: `${dir}/screenshots/${name}-${w}${(shot.sizes || MAC).every((s) => MAC.includes(s)) ? "-toi" : ""}.png` });
      await page.close();
    }
  }
  console.log(problems.length ? problems.join("\n") : "Không có lỗi");
  await browser.close();
})();
