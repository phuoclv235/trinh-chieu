#!/usr/bin/env python3
"""Bọc `String(localized:)` quanh câu tiếng Việt đứng ở chỗ kiểu `String` để câu đổi theo ngôn ngữ giao diện (TQ.1).

  scripts/ngon-ngu-boc.py [--dry-run] PATH...   PATH là thư mục hay tệp, tính từ gốc repo

Bọc khi câu là tham số kiểu `String` của hàm, struct trong app hay gói lõi (tra chữ ký trong mã), nhánh `?:`, `??`
trong `Text(…)`/`Button(…)`, `return`, phép gán, phần tử mảng hay bộ. Bỏ qua chỗ tự đổi tiếng sẵn (`Text("…")`, tham số
`LocalizedStringKey`), câu có `%` hay chỗ điền, dòng nhật ký, so sánh, khoá từ điển. In danh sách tham số chưa rõ kiểu
để xem tay. Chạy xong: `swift format format -i` các tệp dòng dài, rồi `scripts/ngon-ngu.py --export`.
"""
from __future__ import annotations
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DRY = "--dry-run" in sys.argv[1:]
TARGETS = [a for a in sys.argv[1:] if a != "--dry-run"]
APP = ROOT / "App/TrinhChieu"
VI = re.compile(r"[ăâđêôơưàáảãạèéẻẽẹìíỉĩịòóỏõọùúủũụỳýỷỹỵấầẩẫậắằẳẵặếềểễệốồổỗộớờởỡợứừửữự]", re.I)
LOG_CALL = re.compile(r"\b\w*(?:logger|log|Log|Logger)\.(?:notice|info|debug|error|warning|fault|critical|trace)\(|\bLogger\(")
BAD_LINE = re.compile(r'^\s*(?:(?:indirect|public)\s+)?case\s+\w+\s*=|==|!=|replacingOccurrences|hasPrefix|hasSuffix|\.contains\(|case "|Set<|forKey|UserDefaults|print\(|fatalError|assert|#Preview|Notification\.Name|identifier:|\.starts\(|firstRange|range\(of|components\(|split\(|NSPredicate|\bid:\s*"|Set\(\[|: Set')
BUILTIN = {"Text","Button","Label","Toggle","Picker","Section","Menu","help","navigationTitle","accessibilityLabel",
 "accessibilityHint","accessibilityValue","TextField","SecureField","LabeledContent","ContentUnavailableView","confirmationDialog",
 "alert","Tab","Stepper","DisclosureGroup","GroupBox","ProgressView","Link","CommandMenu","CommandGroup","Window","WindowGroup",
 "searchable","LocalizedStringKey","badge","ControlGroup","Slider","DatePicker","ColorPicker","navigationSubtitle","Gauge","ShareLink",
 "SettingsLink","Settings","MenuBarExtra","fileImporter","fileExporter","PasteButton","RenameButton","EditButton"}

def mask(text):
    """Thay nội dung chuỗi và chú thích bằng khoảng trắng để đếm ngoặc."""
    out = list(text); i = 0; n = len(text); lits = []
    while i < n:
        c = text[i]
        if text.startswith('"""', i):
            j = text.find('"""', i + 3); j = n if j < 0 else j + 3
            for k in range(i, j):
                if out[k] != "\n": out[k] = " "
            i = j; continue
        if text.startswith("//", i):
            j = text.find("\n", i); j = n if j < 0 else j
            for k in range(i, j): out[k] = " "
            i = j; continue
        if text.startswith("/*", i):
            j = text.find("*/", i); j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != "\n": out[k] = " "
            i = j; continue
        if c == '"' and (i == 0 or text[i-1] != "#"):
            j = i + 1; depth = 0
            while j < n and text[j] != "\n":
                if text[j] == "\\":
                    if j + 1 < n and text[j+1] == "(":
                        # chỗ điền: nhảy qua ngoặc lồng
                        d = 0; j += 1
                        while j < n:
                            if text[j] == "(": d += 1
                            elif text[j] == ")":
                                d -= 1
                                if d == 0: break
                            j += 1
                        j += 1; continue
                    j += 2; continue
                if text[j] == '"': break
                j += 1
            lits.append((i, j + 1))
            for k in range(i + 1, j): out[k] = "x"
            i = j + 1; continue
        i += 1
    return "".join(out), lits

PARAM_SPLIT = re.compile(r",(?![^<\[(]*[>\])])")
def parse_params(s):
    res = []; depth = 0; cur = ""
    for ch in s:
        if ch in "([<": depth += 1
        elif ch in ")]>": depth -= 1
        if ch == "," and depth == 0: res.append(cur); cur = ""
        else: cur += ch
    if cur.strip(): res.append(cur)
    out = []
    for p in res:
        p = p.split("=")[0].strip()
        if ":" not in p: continue
        names, typ = p.split(":", 1)
        names = names.replace("@escaping", "").split()
        names = [x for x in names if x not in ("inout", "isolated", "sending", "borrowing", "consuming")]
        if not names: continue
        label = names[0]
        out.append((None if label == "_" else label, typ.strip()))
    return out

LOCAL = defaultdict(list)  # (tệp, tên hàm) -> chữ ký khai báo trong chính tệp đó


def build_index():
    idx = defaultdict(list)
    files = list(APP.rglob("*.swift")) + [f for f in (ROOT / "Packages").rglob("*.swift") if "/Sources/" in str(f)]
    for p in files:
        text = p.read_text(encoding="utf-8"); m_text, _ = mask(text)
        for m in re.finditer(r"\bfunc\s+(\w+)\s*(?:<[^>]*>)?\s*\(", m_text):
            start = m.end(); d = 1; j = start
            while j < len(m_text) and d:
                if m_text[j] == "(": d += 1
                elif m_text[j] == ")": d -= 1
                j += 1
            idx[m.group(1)].append(parse_params(text[start:j-1]))
            LOCAL[(p, m.group(1))].append(idx[m.group(1)][-1])
        # struct/class: thuộc tính lưu + init
        for m in re.finditer(r"^([ \t]*)(?:[\w@()]+[ \t]+)*(?:struct|class|enum|actor)[ \t]+(\w+)[^{\n]*\{", m_text, re.M):
            indent = len(m.group(1)); name = m.group(2)
            body_start = m.end(); d = 1; j = body_start
            while j < len(m_text) and d:
                if m_text[j] == "{": d += 1
                elif m_text[j] == "}": d -= 1
                j += 1
            body = text[body_start:j-1]; mbody = m_text[body_start:j-1]
            props = []; has_init = False
            for line_m, line in zip(mbody.split("\n"), body.split("\n")):
                ind = len(line) - len(line.lstrip())
                if ind != indent + 4: continue
                s = line.strip()
                if re.match(r"(?:@\w+\s+)*(?:public\s+|internal\s+|nonisolated\s+)?(?:let|var)\s+\w+\s*:", s) and not line_m.rstrip().endswith("{") and "static" not in s and "private" not in s:
                    if s.startswith("let") and "=" in s: continue
                    nm, typ = re.match(r"(?:@\w+\s+)*(?:public\s+|internal\s+|nonisolated\s+)?(?:let|var)\s+(\w+)\s*:\s*([^={]+)", s).groups()
                    props.append((nm, typ.strip()))
            for im in re.finditer(r"^\s{%d}(?:public\s+|private\s+|fileprivate\s+|nonisolated\s+)*init\s*\(" % (indent + 4), mbody, re.M):
                has_init = True; start = im.end(); d = 1; k = start
                while k < len(mbody) and d:
                    if mbody[k] == "(": d += 1
                    elif mbody[k] == ")": d -= 1
                    k += 1
                idx[name].append(parse_params(body[start:k-1]))
            if props: idx[name].append(props)
    return idx

def _flat(seg):
    """Bỏ phần trong ngoặc lồng để chỉ còn nhãn cấp ngoài."""
    out = []; d = 0
    for ch in seg:
        if ch in "([{": d += 1
        elif ch in ")]}": d -= 1
        elif d == 0: out.append(ch)
    return "".join(out)


def norm(t): return t.replace(" ", "").replace("?", "").replace("!", "")

def kind_of(types):
    ks = set()
    for t in types:
        t = norm(t)
        if t in ("String", "[String]", "String...", "any StringProtocol") or t.endswith("<String>"): ks.add("S")
        elif "LocalizedStringKey" in t or t in ("Text", "LocalizedStringResource"): ks.add("L")
        else: ks.add("?")
    return ks

def main():
    idx = build_index()
    unknown = Counter(); stats = Counter(); global samples; samples = {}
    for tgt in TARGETS:
        for path in sorted((ROOT / tgt).rglob("*.swift")) if (ROOT / tgt).is_dir() else [ROOT / tgt]:
            text = path.read_text(encoding="utf-8"); m_text, lits = mask(text)
            edits = []
            for (a, b) in lits:
                raw = text[a+1:b-1]
                if not VI.search(raw) or "%" in raw or "\\(" in raw: continue
                ls = text.rfind("\n", 0, a) + 1; le = text.find("\n", b); le = len(text) if le < 0 else le
                line = text[ls:le]
                if LOG_CALL.search(line) or BAD_LINE.search(line): stats["badline"] += 1; continue
                before = m_text[ls:a].rstrip()
                if re.search(r"(localized:|verbatim:|LocalizedStringKey\(|String\(format:)$", before): continue
                after = m_text[b:le].lstrip()
                prev_tok = before[-1:] if before else ""
                if after.startswith(":") and not before.endswith("?"): stats["dictkey"] += 1; continue
                # tìm ngoặc mở gần nhất
                d = 0; j = a - 1; opener = None
                while j >= 0:
                    ch = m_text[j]
                    if ch in ")]}": d += 1
                    elif ch in "([{":
                        if d == 0: opener = (ch, j); break
                        d -= 1
                    j -= 1
                decision = None
                if opener and opener[0] == "(":
                    k = opener[1] - 1
                    while k >= 0 and m_text[k] in " \t": k -= 1
                    e = k + 1
                    while k >= 0 and (m_text[k].isalnum() or m_text[k] == "_"): k -= 1
                    callee = m_text[k+1:e]
                    seg_start = opener[1] + 1; dd = 0; commas = 0; last = seg_start; unlabeled = 0
                    for q in range(seg_start, a):
                        ch = m_text[q]
                        if ch in "([{": dd += 1
                        elif ch in ")]}": dd -= 1
                        elif ch == "," and dd == 0:
                            if not re.match(r"\s*\w+\s*:(?!:)", m_text[last:q]): unlabeled += 1
                            commas += 1; last = q + 1
                    # mọi nhãn của lời gọi (để đoán kiểu của `.init(…)`)
                    close = a; dd = 0
                    while close < len(m_text):
                        ch = m_text[close]
                        if ch in "([{": dd += 1
                        elif ch in ")]}":
                            if dd == 0: break
                            dd -= 1
                        close += 1
                    call_labels = set(re.findall(r"(?:^|,)\s*(\w+)\s*:(?!:)", _flat(m_text[seg_start:close])))
                    seg = m_text[last:a]
                    lm = re.match(r"\s*(\w+)\s*:", seg)
                    label = lm.group(1) if lm else None
                    rest = seg[lm.end():] if lm else seg
                    bare = rest.strip() == "" and re.match(r"\s*[,)]", m_text[b:b+40] + ")") is not None
                    if callee == "String" and label == "localized": continue
                    if callee in ("", "return", "in", "else", "case"):
                        ctx = "\n".join(text[:a].split("\n")[-8:])
                        decision = "skip" if "LocalizedStringKey" in ctx else "wrap"
                    if decision: pass
                    elif callee in BUILTIN:
                        decision = "skip" if bare else "wrap"
                    elif callee and callee[0].isupper() and callee not in idx and not bare:
                        decision = "wrap" if re.search(r"[?:]|\?\?", rest) and False else None
                    if decision is None:
                        # Hàm cùng tên khai báo trong chính tệp thì dùng chữ ký đó (vd. `hint(_ text: String)` riêng
                        # của một bảng, trong khi tệp khác có `hint(_ text: LocalizedStringKey)`).
                        sigs = LOCAL.get((path, callee)) or idx.get(callee, [])
                        if callee == "init" and m_text[k:k+1] == "." and call_labels:
                            sigs = [sig for sigs_ in idx.values() for sig in sigs_
                                    if call_labels <= {l for (l, _) in sig if l}]
                        types = []
                        for sig in sigs:
                            if label:
                                types += [t for (l, t) in sig if l == label]
                            else:
                                pos = [t for (l, t) in sig if l is None]
                                if unlabeled < len(pos): types.append(pos[unlabeled])
                        ks = kind_of(types)
                        if not types:
                            # tham số không rõ: chỉ bọc khi câu nằm trong nhánh ?: / ?? (luôn là String khi kết quả không phải literal)
                            unknown[f"{callee}({label or commas})"] += 1; decision = "skip"; samples.setdefault(f"{callee}({label or commas})", []).append(f"{path.name}:{text.count(chr(10),0,a)+1} {line.strip()[:110]}")
                        elif ks == {"S"}: decision = "wrap"
                        else: decision = "skip"
                elif opener and opener[0] == "[":
                    decl = text[text.rfind("\n", 0, opener[1]) + 1:opener[1]]
                    decision = "skip" if ("LocalizedStringKey" in decl or "Set" in decl) else "wrap"
                else:
                    # câu lệnh: return / gán / nhánh
                    if "LocalizedStringKey" in line: decision = "skip"
                    else:
                        # thuộc tính/hàm bao ngoài trả LocalizedStringKey?
                        head = text[:ls].split("\n")[-25:]
                        ind = len(line) - len(line.lstrip())
                        decision = "wrap"
                        for h in reversed(head):
                            hi = len(h) - len(h.lstrip())
                            if hi < ind and re.search(r"\b(var|func|let)\b", h):
                                if "LocalizedStringKey" in h or re.search(r"(->|:)\s*Text\b", h): decision = "skip"
                                break
                if decision == "wrap":
                    edits.append((a, b)); stats["wrap"] += 1
                else: stats["skip"] += 1
            if edits:
                for a, b in reversed(edits):
                    text = text[:a] + "String(localized: " + text[a:b] + ")" + text[b:]
                if not DRY:
                    path.write_text(text, encoding="utf-8")
    print(dict(stats))
    for k, v in unknown.most_common(40):
        print(v, k)
        for x in samples[k][:6]: print("    ", x)

if __name__ == "__main__":
    main()
