#!/usr/bin/env python3
"""Bảng chuỗi giao diện tiếng Anh (TQ.1, plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md).

Bảng gốc: App/Resources/Localizable.xcstrings, ngôn ngữ gốc `vi`. Khoá là câu tiếng Việt viết trong mã; 616 khoá
tiếng Anh có từ trước giữ nguyên (bản `en` của chúng là chính khoá).

  scripts/ngon-ngu.py --report                 Số chuỗi đã có bản Anh, chưa có, theo thư mục
  scripts/ngon-ngu.py --export PREFIX [FILE]   Ghi JSON {câu Việt: ""} các câu chưa có bản Anh dưới PREFIX
  scripts/ngon-ngu.py --import FILE            Nhận JSON {câu Việt: "English"}, thêm khoá và bản `en` vào bảng
  scripts/ngon-ngu.py --rewrite-verbatim PATH  Đổi `Text(verbatim: "câu Việt")` thành `Text("câu Việt")` dưới PATH để
                                               câu đổi theo ngôn ngữ (bỏ câu có `%` hay chỗ điền)
  scripts/ngon-ngu.py --wrap-strings PATH      Bọc `String(localized:)` quanh câu Việt chỉ để hiện ở kiểu `String`:
                                               hộp thoại (`alert.messageText`…), bảng chọn tệp, và giá trị trả về
                                               của thuộc tính hiện chữ (`var title/label/detail…: String`)
  scripts/ngon-ngu-boc.py PATH...              Bọc `String(localized:)` ở tham số `String`, nhánh `?:`, `return`…
  scripts/ngon-ngu.py --check [--strict]       CI: bản `en` rỗng hay lệch chỗ điền là lỗi; --strict (check.sh dùng)
                                               thêm "câu tiếng Việt trong mã chưa có bản Anh" và "tệp có thêm câu
                                               \\(…) tiếng Việt quá mốc". Bỏ qua đường dẫn ở
                                               scripts/ngon-ngu-giu-tieng-viet.txt và dòng có `// giữ tiếng Việt`
  scripts/ngon-ngu.py --update-baseline        Hạ mốc câu có chỗ điền (scripts/ngon-ngu-moc-cho-dien.json) sau khi
                                               dịch bớt; không bao giờ nâng

Chỉ đọc câu liền một dòng, không có chỗ điền `\\(…)`: câu có chỗ điền do Xcode rút khi build trên Mac (khoá
`%@`, `%lld`), hoặc đổi sang `String(localized:)` / `UIText.f` ở PR sau. Bỏ chú thích, dòng nhật ký (`logger.…(`),
thư mục test và mã chép ngoài (Vendor).
"""

from __future__ import annotations

import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "App/Resources/Localizable.xcstrings"
SOURCE_DIRS = [ROOT / "App/TrinhChieu", ROOT / "Packages/TrinhChieuCore/Sources", ROOT / "Packages/TrinhChieuMedia/Sources"]

VI_MARK = re.compile(r"[ăâđêôơưàáảãạèéẻẽẹìíỉĩịòóỏõọùúủũụỳýỷỹỵấầẩẫậắằẳẵặếềểễệốồổỗộớờởỡợứừửữự]", re.IGNORECASE)
LITERAL = re.compile(r'(?<![#\\])"((?:[^"\\\n]|\\.)*)"')
LOG_CALL = re.compile(r"\b\w*(?:logger|log|Log|Logger)\.(?:notice|info|debug|error|warning|fault|critical|trace)\(|\bLogger\(")
# Chữ không bao giờ lên giao diện: mô tả lỗi giải mã cho người phát triển, nhật ký NSLog.
NOT_UI = re.compile(r"\bdebugDescription:|\bNSLog\(")
KEEP_FILE = ROOT / "scripts/ngon-ngu-giu-tieng-viet.txt"
KEEP_MARK = "giữ tiếng Việt"
# Số câu tiếng Việt có `\\(…)` còn lại theo tệp (mốc 28/12). --strict báo lỗi khi một tệp có nhiều hơn mốc: câu mới
# phải viết `UIText.s("mẫu %@", "\\(x)")` (lõi) hay mẫu có chỗ điền trong bảng chuỗi (App) để có bản Anh.
INTERPOLATED_BASELINE = ROOT / "scripts/ngon-ngu-moc-cho-dien.json"
PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(?:lld|ld|d|lf|f|\.\d+f|@|u|llu)")


def unescape(s: str) -> str:
    s = re.sub(r"\\u\{([0-9A-Fa-f]{1,6})\}", lambda m: chr(int(m.group(1), 16)), s)
    return (s.replace('\\"', '"').replace("\\n", "\n").replace("\\t", "\t").replace("\\\\", "\\"))


def source_files():
    for base in SOURCE_DIRS:
        if not base.exists():
            continue
        for p in sorted(base.rglob("*.swift")):
            parts = set(p.relative_to(ROOT).parts)
            if parts & {"Tests", "Vendor", ".build"}:
                continue
            yield p


def keep_prefixes() -> list[str]:
    """Tiền tố đường dẫn cố ý giữ tiếng Việt (`scripts/ngon-ngu-giu-tieng-viet.txt`)."""
    if not KEEP_FILE.exists():
        return []
    lines = KEEP_FILE.read_text(encoding="utf-8").splitlines()
    return [line.strip() for line in lines if line.strip() and not line.strip().startswith("#")]


def scan(keep: list[str] | None = None):
    """Trả (câu: [tệp…]) các câu tiếng Việt thường và số câu có chỗ điền theo tệp.

    `keep`: bỏ tệp dưới các tiền tố này và dòng có (hoặc ngay dưới) chú thích `// giữ tiếng Việt`.
    """
    plain: dict[str, list[str]] = {}
    interpolated = Counter()
    for path in source_files():
        rel = str(path.relative_to(ROOT))
        if keep is not None and any(rel.startswith(prefix) for prefix in keep):
            continue
        in_block = False
        multiline = False
        marked = False
        for line in path.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if keep is not None:
                was_marked = marked
                marked = stripped.startswith("//") and KEEP_MARK in stripped
                if was_marked or (KEEP_MARK in line and "//" in line):
                    continue
            if in_block:
                if "*/" in stripped:
                    in_block = False
                continue
            if stripped.startswith("/*"):
                in_block = "*/" not in stripped
                continue
            if stripped.count('"""') % 2 == 1:
                multiline = not multiline
                continue
            if multiline or stripped.startswith("//") or LOG_CALL.search(line) or NOT_UI.search(line):
                continue
            code = line.split(" //")[0] if '"' not in line.split(" //")[-1] else line
            for m in LITERAL.finditer(code):
                raw = m.group(1)
                if not VI_MARK.search(raw) or len(raw.strip()) <= 1:
                    continue
                if "\\(" in raw:
                    interpolated[rel] += 1
                    continue
                plain.setdefault(unescape(raw), []).append(rel)
    return plain, interpolated


def load():
    return json.loads(CATALOG.read_text(encoding="utf-8"))


def save(data):
    CATALOG.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def en_value(entry):
    return entry.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value")


def placeholder_kinds(s: str):
    kinds = []
    for m in PLACEHOLDER.finditer(s):
        token = m.group(0)
        kind = "@" if token.endswith("@") else ("f" if token.endswith("f") else "d")
        kinds.append(kind)
    return sorted(kinds)


def is_vietnamese_key(key: str) -> bool:
    return bool(VI_MARK.search(key))


def report():
    data = load()
    strings = data["strings"]
    plain, interpolated = scan()
    by_dir = Counter()
    done_dir = Counter()
    for text, files in plain.items():
        top = "/".join(Path(files[0]).parts[:3])
        by_dir[top] += 1
        if text in strings and en_value(strings[text]):
            done_dir[top] += 1
    old_keys = [k for k in strings if not is_vietnamese_key(k)]
    old_done = sum(1 for k in old_keys if en_value(strings[k]))
    total = sum(by_dir.values())
    done = sum(done_dir.values())
    print(f"Câu tiếng Việt trong mã: {total}, đã có bản Anh {done}, chưa có {total - done}")
    print(f"Khoá tiếng Anh có sẵn: {len(old_keys)}, đã có bản en {old_done}")
    print(f"Câu có chỗ điền (Xcode rút trên Mac hoặc đổi ở PR sau): {sum(interpolated.values())}")
    print()
    print(f"{'Thư mục':58} {'Đã dịch':>8} {'Tổng':>6}")
    for top in sorted(by_dir):
        print(f"{top:58} {done_dir[top]:>8} {by_dir[top]:>6}")


def export(prefix: str, out: str | None):
    data = load()
    strings = data["strings"]
    plain, _ = scan()
    missing = {}
    for text, files in plain.items():
        if not any(f.startswith(prefix) for f in files):
            continue
        if text in strings and en_value(strings[text]):
            continue
        missing[text] = ""
    payload = json.dumps(missing, ensure_ascii=False, indent=2) + "\n"
    if out:
        Path(out).write_text(payload, encoding="utf-8")
        print(f"Ghi {len(missing)} câu vào {out}")
    else:
        sys.stdout.write(payload)


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def import_file(path: str):
    data = load()
    strings = data["strings"]
    incoming = json.loads(Path(path).read_text(encoding="utf-8"))
    added = updated = skipped = 0
    for key, english in incoming.items():
        if not isinstance(english, str) or not english.strip():
            skipped += 1
            continue
        if placeholder_kinds(key) != placeholder_kinds(english):
            print(f"Bỏ (lệch chỗ điền): {key!r} -> {english!r}", file=sys.stderr)
            skipped += 1
            continue
        entry = strings.get(key)
        if entry is None:
            entry = {"extractionState": "manual", "localizations": {}}
            strings[key] = entry
            added += 1
        else:
            updated += 1
        entry.setdefault("localizations", {})["en"] = unit(english)
    save(data)
    print(f"Thêm {added} khoá, cập nhật {updated}, bỏ {skipped}")


def fill_english_keys():
    """Khoá tiếng Anh có sẵn: bản `en` là chính khoá."""
    data = load()
    count = 0
    for key, entry in data["strings"].items():
        if is_vietnamese_key(key) or en_value(entry):
            continue
        entry.setdefault("localizations", {})["en"] = unit(key)
        count += 1
    save(data)
    print(f"Điền bản en cho {count} khoá tiếng Anh")


VERBATIM = re.compile(r'Text\(verbatim: "((?:[^"\\\n]|\\.)*)"\)')


def rewrite_verbatim(prefix: str):
    """Câu chữ liền trong `Text(verbatim:)` chỉ để hiện: đổi sang `Text("…")` (LocalizedStringKey) là đủ để tra bảng
    chuỗi. Bỏ câu có `%` (sẽ bị hiểu là chỗ điền) và câu có `\\(…)`."""
    base = ROOT / prefix
    changed = 0
    for path in source_files():
        if not str(path).startswith(str(base)):
            continue
        text = path.read_text(encoding="utf-8")

        def repl(m):
            nonlocal changed
            raw = m.group(1)
            if not VI_MARK.search(raw) or any(c in raw for c in "%*`[~") or "\\(" in raw:
                return m.group(0)
            changed += 1
            return f'Text("{raw}")'

        new = VERBATIM.sub(repl, text)
        if new != text:
            path.write_text(new, encoding="utf-8")
    print(f"Đổi {changed} chỗ Text(verbatim:) dưới {prefix}")


ASSIGN_DISPLAY = re.compile(
    r'((?:alert|panel|savePanel|openPanel)\.(?:messageText|informativeText|prompt|message|title|nameFieldLabel)'
    r' = |alert\.addButton\(withTitle: )"((?:[^"\\\n]|\\.)*)"')
DISPLAY_PROP = re.compile(
    r'^\s*(?:(?:public|private|fileprivate|internal|nonisolated|static)\s+)*var\s+'
    r'(title|label|name|displayName|detail|summary|message|hint|help|caption|subtitle|description|shortTitle|'
    r'menuTitle|actionName|placeholder|explanation|reason|text)\s*:\s*String\s*\{')
RETURN_LITERAL = re.compile(r'(^\s*(?:case [^:]+:\s*)?(?:return\s+)?|\?\s*|:\s+)"((?:[^"\\\n]|\\.)*)"(?=\s*(?:$|:|\n))')


def wrappable(raw: str) -> bool:
    return bool(VI_MARK.search(raw)) and "%" not in raw and "\\(" not in raw


def wrap_strings(prefix: str):
    base = ROOT / prefix
    changed = 0
    for path in source_files():
        if not str(path).startswith(str(base)):
            continue
        lines = path.read_text(encoding="utf-8").split("\n")
        out = []
        depth = None
        for line in lines:
            new = line
            stripped = line.strip()
            if not stripped.startswith("//"):
                def repl_assign(m):
                    nonlocal changed
                    if not wrappable(m.group(2)):
                        return m.group(0)
                    changed += 1
                    return f'{m.group(1)}String(localized: "{m.group(2)}")'

                new = ASSIGN_DISPLAY.sub(repl_assign, new)
                if depth is None and DISPLAY_PROP.match(new):
                    depth = 0
                if depth is not None:
                    def repl_ret(m):
                        nonlocal changed
                        if not wrappable(m.group(2)):
                            return m.group(0)
                        changed += 1
                        return f'{m.group(1)}String(localized: "{m.group(2)}")'

                    if not LOG_CALL.search(new) and "==" not in new and "!=" not in new:
                        new = RETURN_LITERAL.sub(repl_ret, new)
                    depth += new.count("{") - new.count("}")
                    if depth <= 0:
                        depth = None
            out.append(new)
        text = "\n".join(out)
        if text != "\n".join(lines):
            path.write_text(text, encoding="utf-8")
    print(f"Bọc {changed} câu dưới {prefix}")


def check(strict: bool) -> int:
    data = load()
    errors = []
    if data.get("sourceLanguage") != "vi":
        errors.append("sourceLanguage phải là vi")
    for key, entry in data["strings"].items():
        locs = entry.get("localizations", {})
        if "en" not in locs:
            continue
        value = en_value(entry)
        if not value or not value.strip():
            errors.append(f"bản en rỗng: {key!r}")
            continue
        source = locs.get("vi", {}).get("stringUnit", {}).get("value", key)
        if placeholder_kinds(source) != placeholder_kinds(value):
            errors.append(f"lệch chỗ điền: {key!r} -> {value!r}")
    if strict:
        _, interpolated = scan(keep_prefixes())
        baseline = json.loads(INTERPOLATED_BASELINE.read_text(encoding="utf-8")) if INTERPOLATED_BASELINE.exists() else {}
        for rel, count in sorted(interpolated.items()):
            allowed = baseline.get(rel, 0)
            if count > allowed:
                errors.append(
                    f"câu tiếng Việt có \\(…) chưa qua bảng chuỗi: {rel} có {count}, mốc {allowed}. Viết "
                    f"UIText.s(\"mẫu %@\", \"\\(x)\") rồi thêm bản Anh, hoặc ghi // {KEEP_MARK}: <lý do> nếu không lên giao diện"
                )
    if strict:
        help_dir = ROOT / "App/Resources/Help"
        for article in sorted(help_dir.glob("*.md")) if help_dir.exists() else []:
            if article.name.endswith(".en.md"):
                continue
            if not article.with_name(article.stem + ".en.md").exists():
                errors.append(f"bài Hướng dẫn chưa có bản Anh: {article.relative_to(ROOT)} (thêm {article.stem}.en.md)")
    for key in data["strings"]:
        if "\\u{" in key:
            errors.append(f"khoá còn dạng \\u{{…}} của Swift, phải là ký tự thật: {key!r}")
    if strict:
        plain, _ = scan(keep_prefixes())
        strings = data["strings"]
        for text, files in sorted(plain.items()):
            if text not in strings or not en_value(strings[text]):
                errors.append(f"chưa có bản Anh: {text!r} ({files[0]})")
    for e in errors[:400]:
        print(e, file=sys.stderr)
    if errors:
        print(f"{len(errors)} lỗi bảng chuỗi (scripts/ngon-ngu.py)", file=sys.stderr)
        if strict:
            print(
                "Cách sửa: thêm bản Anh bằng `scripts/ngon-ngu.py --import tệp.json` ({\"câu Việt\": \"English\"}); "
                "câu kiểu String phải qua String(localized:) (App) hay UIText.t / UIText.s (lõi) mới đổi tiếng. "
                "Chữ không lên giao diện của người điều khiển (LED, màn nhắc, trang hội chúng, dữ liệu, nhật ký): "
                "ghi `// giữ tiếng Việt: <lý do>` ngay trên dòng, hay thêm đường dẫn vào scripts/ngon-ngu-giu-tieng-viet.txt.",
                file=sys.stderr,
            )
        return 1
    print("Bảng chuỗi giao diện: đạt")
    return 0


def update_baseline():
    """Ghi lại mốc câu có chỗ điền: chỉ hạ (tệp đã dịch bớt), không bao giờ nâng."""
    _, interpolated = scan(keep_prefixes())
    old = json.loads(INTERPOLATED_BASELINE.read_text(encoding="utf-8")) if INTERPOLATED_BASELINE.exists() else None
    new = {}
    for rel, count in sorted(interpolated.items()):
        new[rel] = count if old is None else min(count, old.get(rel, 0))
    new = {rel: count for rel, count in new.items() if count > 0}
    INTERPOLATED_BASELINE.write_text(json.dumps(new, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Mốc câu có chỗ điền: {sum(new.values())} câu ở {len(new)} tệp")


def main(argv):
    if not argv or argv[0] in {"-h", "--help"}:
        print(__doc__)
        return 0
    cmd = argv[0]
    if cmd == "--report":
        report()
        return 0
    if cmd == "--export" and len(argv) >= 2:
        export(argv[1], argv[2] if len(argv) > 2 else None)
        return 0
    if cmd == "--import" and len(argv) == 2:
        import_file(argv[1])
        return 0
    if cmd == "--fill-english-keys":
        fill_english_keys()
        return 0
    if cmd == "--rewrite-verbatim" and len(argv) == 2:
        rewrite_verbatim(argv[1])
        return 0
    if cmd == "--wrap-strings" and len(argv) == 2:
        wrap_strings(argv[1])
        return 0
    if cmd == "--update-baseline":
        update_baseline()
        return 0
    if cmd == "--check":
        return check("--strict" in argv[1:])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
