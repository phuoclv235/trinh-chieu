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
      await page.goto(`file://${dir}/${shot.file}.html?theme=dark&shot=1${shot.state ? `&state=${shot.state}` : ""}`);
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
      await page.screenshot({ path: `${dir}/screenshots/${name}-${w}${(shot.sizes || MAC) === MAC ? "-toi" : ""}.png` });
      await page.close();
    }
  }
  console.log(problems.length ? problems.join("\n") : "Không có lỗi");
  await browser.close();
})();
