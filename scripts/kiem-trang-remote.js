#!/usr/bin/env node
// Chạy thật app.js của trang điều khiển từ xa (remote web) trong một DOM giả dựng từ index.html, không cần thư viện.
// Vì sao có tệp này: PR 501 đặt biến vòng lặp `t` che hàm dịch `t()`, render() ném TypeError nên trang kẹt ở
// "Mất kết nối, đang nối lại" mà remote-replay (chỉ chạy phía máy chủ) không bắt được (CI-47).
// Kịch bản cho cả "vi" và "en": mở trang có mã đã lưu, luồng mở, nhận resync quyền operator, bấm qua 4 thẻ,
// bấm Trang kế (máy trả 403 để thấy thông báo), rồi rớt luồng. Bản "en" còn soát không sót chữ Việt trên trang.
// Chạy: node scripts/kiem-trang-remote.js  (scripts/check.sh gọi tự động).
"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");

const ROOT = path.join(__dirname, "..", "Packages/TrinhChieuCore/Sources/ControlWeb/Resources/remote");
const HTML = fs.readFileSync(path.join(ROOT, "index.html"), "utf8");
const SCRIPT = fs.readFileSync(path.join(ROOT, "app.js"), "utf8");
const VIETNAMESE = /[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]/i;
const VOID = new Set(["meta", "link", "input", "br", "img", "use", "path", "rect"]);

let failures = 0;
function check(ok, message) {
  if (!ok) {
    failures += 1;
    console.log("  LỖI  " + message);
  }
}

// MARK: DOM giả tối thiểu

class Text {
  constructor(value) { this.nodeValue = value; this.parentNode = null; }
  get textContent() { return this.nodeValue; }
}

class Element {
  constructor(tag, attributes) {
    this.tagName = tag.toUpperCase();
    this.attributes = Object.assign({}, attributes || {});
    this.childNodes = [];
    this.parentNode = null;
    this.listeners = {};
    this.hidden = "hidden" in this.attributes;
    this.disabled = "disabled" in this.attributes;
    this.value = "";
    this.className = this.attributes["class"] || "";
  }
  get id() { return this.attributes.id || ""; }
  get firstChild() { return this.childNodes[0] || null; }
  get textContent() { return this.childNodes.map((n) => n.textContent).join(""); }
  set textContent(value) { this.childNodes = []; if (value !== "") this.appendChild(new Text(String(value))); }
  appendChild(node) { node.parentNode = this; this.childNodes.push(node); return node; }
  removeChild(node) { this.childNodes = this.childNodes.filter((n) => n !== node); return node; }
  getAttribute(name) { return Object.prototype.hasOwnProperty.call(this.attributes, name) ? this.attributes[name] : null; }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  addEventListener(type, handler) { (this.listeners[type] = this.listeners[type] || []).push(handler); }
  dispatch(type, event) { (this.listeners[type] || []).forEach((h) => h(Object.assign({ target: this }, event))); }
  focus() {}
  closest(selector) {
    const attribute = /^\[([\w-]+)\]$/.exec(selector);
    for (let node = this; node instanceof Element; node = node.parentNode) {
      if (attribute && node.getAttribute(attribute[1]) !== null) return node;
    }
    return null;
  }
  descendants() {
    const out = [];
    const walk = (node) => node.childNodes.forEach((c) => { if (c instanceof Element) { out.push(c); walk(c); } });
    walk(this);
    return out;
  }
  querySelectorAll(selector) {
    const names = selector.split(",").map((s) => s.trim());
    return this.descendants().filter((node) => names.some((name) => {
      const attribute = /^\[([\w-]+)\]$/.exec(name);
      return attribute ? node.getAttribute(attribute[1]) !== null : node.tagName === name.toUpperCase();
    }));
  }
  // Mọi chữ tĩnh của trang theo thứ tự, kể cả phần tử đang ẩn (để so bản vi với bản en).
  allText() {
    const out = [];
    ["aria-label", "title", "placeholder"].forEach((name) => { if (this.getAttribute(name)) out.push(this.getAttribute(name)); });
    this.childNodes.forEach((c) => {
      if (c instanceof Text) { if (c.nodeValue.trim()) out.push(c.nodeValue.trim()); } else out.push(...c.allText());
    });
    return out;
  }
  // Chữ người dùng thấy: bỏ phần tử ẩn (và cả nhánh dưới nó) cùng <noscript>, <svg>.
  visibleText() {
    if (this.hidden || this.tagName === "NOSCRIPT" || this.tagName === "SVG") return [];
    const out = [];
    this.childNodes.forEach((c) => {
      if (c instanceof Text) { if (c.nodeValue.trim()) out.push(c.nodeValue.trim()); } else out.push(...c.visibleText());
    });
    ["aria-label", "title", "placeholder"].forEach((name) => { if (this.getAttribute(name)) out.push(this.getAttribute(name)); });
    return out;
  }
}

function parseAttributes(text) {
  const attributes = {};
  const pattern = /([\w-]+)(?:="([^"]*)")?/g;
  for (let match = pattern.exec(text); match; match = pattern.exec(text)) attributes[match[1]] = match[2] || "";
  return attributes;
}

// Dựng cây từ index.html: đủ cho trang này (thẻ đóng mở rõ, không có thuộc tính chứa ">").
function buildDocument(html, lang) {
  const root = new Element("html", { lang: lang });
  const title = /<title>([^<]*)<\/title>/.exec(html)[1];
  const bodyHTML = /<body>([\s\S]*)<\/body>/.exec(html)[1];
  const body = root.appendChild(new Element("body"));
  const stack = [body];
  const pattern = /<(\/?)([a-zA-Z]+)([^>]*?)(\/?)>|([^<]+)/g;
  for (let match = pattern.exec(bodyHTML); match; match = pattern.exec(bodyHTML)) {
    const top = stack[stack.length - 1];
    if (match[5] !== undefined) { top.appendChild(new Text(match[5])); continue; }
    const tag = match[2].toLowerCase();
    if (match[1]) { if (stack.length > 1) stack.pop(); continue; }
    const node = top.appendChild(new Element(tag, parseAttributes(match[3])));
    if (!match[4] && !VOID.has(tag)) stack.push(node);
  }
  const byID = {};
  body.descendants().forEach((node) => { if (node.id) byID[node.id] = node; });
  return {
    readyState: "complete",
    title: title,
    body: body,
    documentElement: root,
    getElementById: (id) => byID[id] || null,
    createElement: (tag) => new Element(tag),
    createTextNode: (value) => new Text(value),
    querySelectorAll: (selector) => body.querySelectorAll(selector),
    addEventListener() {},
    createTreeWalker(start) {
      const texts = [];
      const walk = (node) => node.childNodes.forEach((c) => (c instanceof Text ? texts.push(c) : walk(c)));
      walk(start);
      let index = 0;
      return { nextNode: () => texts[index++] || null };
    }
  };
}

// MARK: Kịch bản

function settle() { return new Promise((resolve) => setImmediate(resolve)); }

async function run(lang) {
  console.log("Trang remote, ngôn ngữ " + lang);
  const document = buildDocument(HTML, lang);
  const storage = { "tc.remote.token": "ma-thu", "tc.remote.seq": "0" };
  const sources = [];
  const errors = [];
  const timers = [];
  class FakeEventSource {
    constructor(url) { this.url = url; this.listeners = {}; sources.push(this); }
    addEventListener(type, handler) { this.listeners[type] = handler; }
    close() { this.closed = true; }
    fire(type, data) {
      const handler = this.listeners[type];
      if (!handler) return;
      try { handler({ data: data === undefined ? undefined : JSON.stringify(data) }); } catch (e) { errors.push(type + ": " + e.message); }
    }
  }
  const context = {
    document: document,
    window: {
      localStorage: {
        getItem: (k) => (k in storage ? storage[k] : null),
        setItem: (k, v) => { storage[k] = String(v); },
        removeItem: (k) => { delete storage[k]; }
      },
      location: { hash: "", pathname: "/remote/" },
      history: { replaceState() {} }
    },
    NodeFilter: { SHOW_TEXT: 4 },
    EventSource: FakeEventSource,
    fetch: () => Promise.resolve({
      status: 403,
      text: () => Promise.resolve('{"error":"forbidden"}'),
      headers: { get: () => null }
    }),
    setTimeout: (fn) => { timers.push(fn); return timers.length; },
    clearTimeout() {},
    JSON: JSON,
    Object: Object,
    Math: Math,
    String: String,
    parseInt: parseInt,
    encodeURIComponent: encodeURIComponent
  };
  const $ = (id) => document.getElementById(id);
  const en = lang === "en";

  try {
    vm.runInNewContext(SCRIPT, context, { filename: "app.js" });
  } catch (e) {
    check(false, "app.js ném lỗi khi mở trang: " + e.message);
    return [];
  }
  const staticText = [document.title, ...document.body.allText()];

  check(sources.length === 1, "có mã đã lưu thì phải mở luồng sự kiện");
  check(!$("rm-ctl").hidden && $("rm-pair").hidden, "có mã đã lưu thì vào thẳng màn điều khiển");
  check(!$("rm-offline").hidden, "trước khi luồng mở phải hiện dải mất kết nối");
  const source = sources[0];
  if (!source) return staticText;

  source.fire("open");
  check(errors.length === 0, "luồng mở làm trang ném lỗi: " + errors.join("; "));
  check($("rm-offline").hidden, "luồng mở rồi mà dải mất kết nối vẫn hiện (lỗi PR 501)");
  check(!$("rm-go").disabled && !$("rm-back").disabled, "luồng mở rồi mà nút Trang kế, Trước vẫn mờ");
  check($("rm-conn-text").textContent === (en ? "Connected" : "Đã nối"), "đèn kết nối ghi sai: " + $("rm-conn-text").textContent);
  check($("rm-next").textContent === (en ? "End of item" : "Hết mục"), "chưa có trang kế phải ghi Hết mục: " + $("rm-next").textContent);

  source.fire("resync", {
    role: "operator",
    state: {
      frozen: false, itemID: "item-1", itemTitle: "Song 1", locked: false, nextText: "Line 2", rehearsal: false,
      rev: 1, slideCount: 2, slideIndex: 0, slideText: "Line 1", activeQuickSlots: [],
      layers: { slide: "Song 1" }, audio: { name: "Music", paused: true }, ledCountdown: 1, zoomRibbon: false
    },
    content: {
      contentRev: 1, planTitle: "Sunday service",
      items: [{ id: "h", kind: "header", title: "Part 1" }, { id: "item-1", kind: "song", title: "Song 1" }],
      slides: [{ label: "Câu 1", preview: "Line 1" }, { label: "Điệp khúc", preview: "Chorus" }],
      quickSlots: [{ index: 0, title: "Clip", kind: "video", available: false }],
      looks: [], macros: []
    }
  });
  check(errors.length === 0, "resync làm trang ném lỗi: " + errors.join("; "));
  check($("rm-num").textContent === "1 / 2", "số trang sai: " + $("rm-num").textContent);
  check($("rm-next").textContent === "Line 2", "trang kế sai: " + $("rm-next").textContent);
  check($("rm-role").textContent === (en ? "Full control" : "Điều khiển đầy đủ"), "nhãn quyền sai: " + $("rm-role").textContent);

  const tabs = $("rm-tabs").querySelectorAll("button");
  check(tabs.length === 4, "phải có 4 thẻ, thấy " + tabs.length);
  const seen = [];
  for (const button of tabs) {
    try { $("rm-tabs").dispatch("click", { target: button }); } catch (e) { errors.push("thẻ " + button.getAttribute("data-tab") + ": " + e.message); }
    check(!button.disabled, "thẻ " + button.getAttribute("data-tab") + " bị mờ khi đang nối");
    check(button.className === "is-selected", "bấm thẻ " + button.getAttribute("data-tab") + " mà thẻ không được chọn");
    check($("rm-pane").childNodes.length > 0, "thẻ " + button.getAttribute("data-tab") + " không vẽ gì");
    seen.push(...document.body.visibleText());
  }
  check(errors.length === 0, "bấm thẻ làm trang ném lỗi: " + errors.join("; "));

  $("rm-go").dispatch("click", {});
  await settle();
  await settle();
  check(!$("rm-toast").hidden, "máy trả 403 mà không hiện thông báo");
  check($("rm-toast").textContent === (en ? "This device isn't allowed to do that." : "Thiết bị này không có quyền làm việc này."),
    "thông báo 403 sai: " + $("rm-toast").textContent);
  seen.push(...document.body.visibleText());

  source.fire("error");
  check(errors.length === 0, "rớt luồng làm trang ném lỗi: " + errors.join("; "));
  check(!$("rm-offline").hidden && $("rm-go").disabled, "rớt luồng thì phải hiện dải mất kết nối và làm mờ nút");
  seen.push(...document.body.visibleText());

  if (en) {
    // Nhãn đoạn ("Câu 1", "Điệp khúc") là dữ liệu của bài, giữ nguyên như máy gửi.
    const data = new Set(["Câu 1", "Điệp khúc"]);
    const left = [...new Set(seen.filter((text) => VIETNAMESE.test(text) && !data.has(text)))];
    check(left.length === 0, "bản tiếng Anh còn chữ Việt: " + left.join(" | "));
    check(document.title === "Remote control", "tiêu đề trang chưa dịch: " + document.title);
  }
  return staticText;
}

// Chữ tĩnh của index.html phải khác nhau giữa vi và en. Bắt cả chữ không dấu như "Trang", "Lớp" mà phép soát dấu bỏ
// sót (thẻ "Trang" còn tiếng Việt, 25/12). Chữ giống nhau ở hai thứ tiếng thì ghi vào SAME.
const SAME = new Set(["Zoom"]);
function compareStatic(vi, en) {
  check(vi.length === en.length, "số chữ tĩnh vi và en khác nhau: " + vi.length + " / " + en.length);
  const left = vi.filter((text, i) => text === en[i] && /\p{L}/u.test(text) && !SAME.has(text));
  check(left.length === 0, "bản tiếng Anh còn chữ chưa dịch trong index.html: " + [...new Set(left)].join(" | "));
}

(async () => {
  const vi = await run("vi");
  const en = await run("en");
  compareStatic(vi, en);
  if (failures) {
    console.log(failures + " lỗi.");
    process.exit(1);
  }
  console.log("Trang remote chạy đúng cả tiếng Việt và tiếng Anh.");
})();
