#!/usr/bin/env python3
"""Bảng chuỗi giao diện tiếng Anh (TQ.1, plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md).

Bảng gốc: App/Resources/Localizable.xcstrings, ngôn ngữ gốc `vi`. Khoá là câu tiếng Việt viết trong mã; 616 khoá
tiếng Anh có từ trước giữ nguyên (bản `en` của chúng là chính khoá).

  scripts/ngon-ngu.py --report                 Số chuỗi đã có bản Anh, chưa có, theo thư mục
  scripts/ngon-ngu.py --export PREFIX [FILE]   Ghi JSON {câu Việt: ""} các câu chưa có bản Anh dưới PREFIX
  scripts/ngon-ngu.py --import FILE            Nhận JSON {câu Việt: "English"}, thêm khoá và bản `en` vào bảng
  scripts/ngon-ngu.py --check [--strict]       CI: bản `en` rỗng hay lệch chỗ điền là lỗi; --strict thêm
                                               "câu tiếng Việt trong mã chưa có bản Anh"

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
LOG_CALL = re.compile(r"\b(?:logger|log)\.(?:notice|info|debug|error|warning|fault|critical|trace)\(|\bLogger\(")
PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(?:lld|ld|d|lf|f|\.\d+f|@|u|llu)")


def unescape(s: str) -> str:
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


def scan():
    """Trả (câu: [tệp…]) các câu tiếng Việt thường và số câu có chỗ điền theo tệp."""
    plain: dict[str, list[str]] = {}
    interpolated = Counter()
    for path in source_files():
        rel = str(path.relative_to(ROOT))
        in_block = False
        multiline = False
        for line in path.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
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
            if multiline or stripped.startswith("//") or LOG_CALL.search(line):
                continue
            code = line.split(" //")[0] if '"' not in line.split(" //")[-1] else line
            for m in LITERAL.finditer(code):
                raw = m.group(1)
                if not VI_MARK.search(raw):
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
        plain, _ = scan()
        strings = data["strings"]
        for text, files in sorted(plain.items()):
            if text not in strings or not en_value(strings[text]):
                errors.append(f"chưa có bản Anh: {text!r} ({files[0]})")
    for e in errors[:200]:
        print(e, file=sys.stderr)
    if errors:
        print(f"{len(errors)} lỗi bảng chuỗi (scripts/ngon-ngu.py)", file=sys.stderr)
        return 1
    print("Bảng chuỗi giao diện: đạt")
    return 0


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
    if cmd == "--check":
        return check("--strict" in argv[1:])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
