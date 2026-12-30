#!/usr/bin/env python3
"""Bản đồ mã: giữ `CLAUDE.md` của từng module và `docs/ban-do-ma.md` khớp với mã thật.

Cách dùng:
  scripts/ban-do.py --check   # CI và check.sh: đỏ khi bản đồ lệch mã
  scripts/ban-do.py --sync    # thêm dòng cho tệp mới (mô tả lấy từ chú thích ///), bỏ dòng tệp đã xoá
  scripts/ban-do.py --list    # in danh sách module và số tệp

Luật kiểm (docs/ban-do-ma.md mục 5):
  1. Mỗi module (bảng MODULE_RULES) có `CLAUDE.md` riêng, và được nhắc trong docs/ban-do-ma.md.
  2. Bảng "Tệp" trong `CLAUDE.md` của module liệt kê đúng mọi tệp mã của module: thiếu, thừa hay sai tên đều đỏ.
  3. Mô tả tệp không được để trống hay còn dấu "TODO".
  4. Mọi đường dẫn trong dấu `...` ở CLAUDE.md gốc, docs/ban-do-ma.md và CLAUDE.md module phải tồn tại.
  5. Mọi tên kiểu ở mục "Kiểu chính" của module phải còn được khai báo trong mã của module đó.
  6. Thư mục mã mới không thuộc module nào thì đỏ.
  7. Mã ứng dụng không gọi thẳng `Logger(subsystem:)`: dùng `Logger(.<mã module>, "Tên")`.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(os.environ.get("BAN_DO_ROOT") or Path(__file__).resolve().parent.parent)
CODE_EXT = {".swift", ".m", ".h", ".mm", ".c", ".metal"}
INDEX = ROOT / "docs" / "ban-do-ma.md"
BEGIN = "<!-- ban-do:tep -->"
END = "<!-- /ban-do:tep -->"

# Gốc tìm mã và cách chia module. Mỗi thư mục con trực tiếp của các gốc dưới là một module.
MODULE_PARENTS = [
    "Packages/TrinhChieuCore/Sources",
    "Packages/TrinhChieuMedia/Sources",
    "App/TrinhChieu",
]
# Module cả cây (một CLAUDE.md cho mọi thư mục con).
WHOLE_MODULES = [
    "Extensions/VirtualCamera",
    "Extensions/Curtain",
    "Extensions/ZoomBridge",
    "Tools/zoom-probe",
    "Tools/channel-probe",
    "Tools/web-probe",
    "Tools/youtube-probe",
    "Packages/Vendor/Syphon",
]
# Mã chép nguyên từ bên ngoài (không sửa tay, có kịch bản cập nhật): không liệt kê từng tệp trong bản đồ.
VENDORED_DIRS = {"Packages/Vendor/Syphon/Sources/Syphon/Syphon"}
# Thư mục chứa mã nhưng không thuộc bản đồ (test, tài nguyên, tệp gói).
IGNORED_DIRS = {"Tests", "TrinhChieuTests", ".build", "Resources", "Assets.xcassets", ".git", "node_modules"}
SEARCH_ROOTS = ["App", "Packages", "Extensions", "Tools"]


def _visible_files() -> set[Path] | None:
    """Tệp git theo dõi cộng tệp mới chưa bị `.gitignore` bỏ (`git ls-files -co --exclude-standard`).

    Bản build cũ nằm trong thư mục mã (ví dụ `Tools/zoom-probe/build/`, đã bị `.gitignore` bỏ) không được tính là mã
    của module: trước đây kiểm trên máy báo lệch hàng chục nghìn dòng dù CI xanh (PR 420, 421). Không có git (thư mục
    tạm của test tự kiểm) thì `None`: tính mọi tệp như cũ.
    """
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT), "ls-files", "-z", "-co", "--exclude-standard"],
            capture_output=True, check=True, timeout=60,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    return {(ROOT / name).resolve() for name in out.decode("utf-8", "surrogateescape").split("\0") if name}


VISIBLE = _visible_files()


def is_code(path: Path) -> bool:
    if path.suffix not in CODE_EXT or path.name == "Package.swift":
        return False
    return VISIBLE is None or path.resolve() in VISIBLE


def walk_code(base: Path):
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = sorted(
            d
            for d in dirnames
            if d not in IGNORED_DIRS and (Path(dirpath) / d).relative_to(ROOT).as_posix() not in VENDORED_DIRS
        )
        for name in sorted(filenames):
            p = Path(dirpath) / name
            if is_code(p):
                yield p


def modules() -> list[Path]:
    """Danh sách thư mục module (đường dẫn tương đối gốc repo)."""
    found: list[Path] = []
    for parent in MODULE_PARENTS:
        base = ROOT / parent
        if not base.is_dir():
            continue
        for child in sorted(base.iterdir()):
            if child.is_dir() and child.name not in IGNORED_DIRS and any(walk_code(child)):
                found.append(child.relative_to(ROOT))
    for whole in WHOLE_MODULES:
        if (ROOT / whole).is_dir():
            found.append(Path(whole))
    # Tệp nằm ngay ở App/TrinhChieu (TrinhChieuApp.swift) thuộc module gốc ứng dụng.
    return found


ROOT_FILE_MODULES = {"App/TrinhChieu"}  # module chỉ gồm tệp ở ngay thư mục, không gồm thư mục con


def module_files(mod: Path) -> list[str]:
    base = ROOT / mod
    if str(mod) in ROOT_FILE_MODULES:
        return sorted(p.name for p in base.iterdir() if p.is_file() and is_code(p))
    return sorted(str(p.relative_to(base)) for p in walk_code(base))


def all_modules() -> list[Path]:
    mods = modules()
    for m in ROOT_FILE_MODULES:
        base = ROOT / m
        if base.is_dir() and any(is_code(p) for p in base.iterdir() if p.is_file()):
            mods.append(Path(m))
    return mods


def owner(path: Path, mods: list[Path]) -> Path | None:
    rel = path.relative_to(ROOT)
    best = None
    for m in mods:
        if str(m) in ROOT_FILE_MODULES:
            if rel.parent == m:
                return m
            continue
        if rel.is_relative_to(m) and (best is None or len(m.parts) > len(best.parts)):
            best = m
    return best


# ---- Đọc và ghi bảng tệp -------------------------------------------------------------------------------------------

ROW = re.compile(r"^\|\s*`([^`]+)`\s*\|\s*(.*?)\s*\|\s*$")


def read_table(text: str) -> tuple[dict[str, str], int, int] | None:
    start = text.find(BEGIN)
    end = text.find(END)
    if start < 0 or end < 0 or end < start:
        return None
    rows: dict[str, str] = {}
    for line in text[start:end].splitlines():
        m = ROW.match(line)
        if m:
            rows[m.group(1)] = m.group(2)
    return rows, start, end


def render_table(rows: dict[str, str]) -> str:
    lines = [BEGIN, "", "| Tệp | Nội dung |", "| --- | --- |"]
    for name in sorted(rows):
        lines.append(f"| `{name}` | {rows[name]} |")
    lines += ["", END]
    return "\n".join(lines)


TOP_DECL = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:public |internal |package |private |fileprivate |open |final |nonisolated |indirect )*"
    r"(struct|class|enum|protocol|actor|extension|@interface|@implementation|@protocol|kernel|vertex|fragment)\s+(?:\w+\s+)?(\w+)"
)
OBJC_DECL = re.compile(r"^(@interface|@implementation|@protocol)\s+(\w+)")


def first_sentence(doc: list[str]) -> str:
    text = re.sub(r"\s+", " ", " ".join(x for x in doc if x)).strip()
    if not text:
        return ""
    sentence = re.split(r"(?<=[.;])\s|(?<=:)\s(?=[A-ZĐ])", text, maxsplit=1)[0]
    return sentence.replace("|", "\\|")[:200].rstrip(" :;")


def describe(path: Path) -> str:
    """Tên các kiểu khai báo ở mức tệp, kèm câu đầu chú thích của kiểu chính (trùng tên tệp nếu có)."""
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return "TODO"
    decls: list[tuple[str, str, str]] = []  # (loại, tên, câu đầu chú thích)
    doc: list[str] = []
    header: list[str] = []
    seen_code = False
    depth = 0  # độ sâu #if ở mức tệp: khai báo bên trong thụt 4 dấu cách mỗi tầng
    for raw in lines:
        s = raw.strip()
        if raw.startswith("#if"):
            depth += 1
        elif raw.startswith("#endif"):
            depth = max(0, depth - 1)
        indent = " " * (4 * depth)
        line = raw[len(indent):] if raw.startswith(indent) else raw
        if s.startswith("///"):
            doc.append(s[3:].strip())
            continue
        if s.startswith("/**") or (doc and s.startswith("*") and not s.startswith("*/")):
            doc.append(s.lstrip("/*").strip())
            continue
        if s.startswith("//"):
            if not seen_code:
                header.append(s[2:].strip())
            continue
        m = TOP_DECL.match(line) or OBJC_DECL.match(line)
        if m:
            decls.append((m.group(1), m.group(2), first_sentence(doc)))
            doc = []
            seen_code = True
            continue
        if s and not s.startswith(("@", "*/")):
            if not s.startswith(("import", "#")):
                seen_code = True
            doc = []
    stem = path.stem.split("+")[0]
    names: list[str] = []
    for kind, name, _ in decls:
        label = f"`{name}` (mở rộng)" if kind == "extension" else f"`{name}`"
        if label not in names and f"`{name}`" not in names:
            names.append(label)
    main = next((d for d in decls if d[1] == stem and d[2]), None)
    main = main or next((d for d in decls if d[0] != "extension" and d[2]), None)
    main = main or next((d for d in decls if d[2]), None)
    sentence = main[2] if main else first_sentence(header)
    head = ", ".join(names[:6]) + (", ..." if len(names) > 6 else "")
    if head and sentence:
        return f"{head}: {sentence}"
    return head or sentence or "TODO"


# ---- Kiểm ----------------------------------------------------------------------------------------------------------

BACKTICK_PATH = re.compile(r"`((?:App|Packages|Extensions|Tools|docs|plans|scripts|design|\.github)/[^`\s*]+)`")
KEY_TYPES_HEADING = re.compile(r"^##\s+Kiểu chính\s*$", re.M)


def check_paths(doc: Path, errors: list[str]) -> None:
    text = doc.read_text(encoding="utf-8")
    for m in BACKTICK_PATH.finditer(text):
        raw = m.group(1).rstrip("/.,:")
        raw = raw.split("#")[0].split("?")[0]
        if any(ch in raw for ch in "<>{}"):
            continue  # mẫu đường dẫn, không phải đường dẫn thật
        if not (ROOT / raw).exists():
            errors.append(f"{doc.relative_to(ROOT)}: đường dẫn `{raw}` không còn tồn tại")


def declared_names(mod: Path) -> set[str]:
    names: set[str] = set()
    base = ROOT / mod
    files = [base / f for f in module_files(mod)]
    pat = re.compile(
        r"(?:\b(?:struct|class|enum|protocol|actor|typealias|func|case|var|let)|@interface|@protocol)\s+`?(\w+)"
    )
    for f in files:
        try:
            names.update(pat.findall(f.read_text(encoding="utf-8", errors="replace")))
        except OSError:
            pass
    return names


def check_key_types(mod: Path, text: str, errors: list[str]) -> None:
    m = KEY_TYPES_HEADING.search(text)
    if not m:
        errors.append(f"{mod}/CLAUDE.md: thiếu mục `## Kiểu chính`")
        return
    rest = text[m.end():]
    nxt = re.search(r"^##\s", rest, re.M)
    section = rest[: nxt.start()] if nxt else rest
    wanted = set()
    for token in re.findall(r"`([A-Za-z_][\w.]*)`", section):
        head = token.split(".")[0]
        if head[:1].isupper():
            wanted.add(head)
    if not wanted:
        return
    have = declared_names(mod)
    for name in sorted(wanted - have):
        errors.append(f"{mod}/CLAUDE.md: kiểu `{name}` ở mục Kiểu chính không còn khai báo trong module")


# Luật 7: nhật ký trong ứng dụng mang mã module (docs/ban-do-ma.md mục 3), không tự đặt subsystem.
LOGGER_ROOTS = ["App/TrinhChieu", "Packages/TrinhChieuMedia/Sources/RenderEngine"]
LOGGER_ALLOWED = {"ModuleLogger.swift"}
RAW_LOGGER = re.compile(r"\bLogger\(\s*subsystem:")


def check_loggers(errors: list[str]) -> None:
    for r in LOGGER_ROOTS:
        base = ROOT / r
        if not base.is_dir():
            continue
        for p in walk_code(base):
            if p.name in LOGGER_ALLOWED or p.suffix != ".swift":
                continue
            for n, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                if RAW_LOGGER.search(line) and not line.lstrip().startswith("//"):
                    errors.append(
                        f"{p.relative_to(ROOT)}:{n}: dùng `Logger(.<mã>, \"Tên\")` thay cho `Logger(subsystem:)`"
                    )


def run(sync: bool) -> int:
    errors: list[str] = []
    mods = all_modules()
    index_text = INDEX.read_text(encoding="utf-8") if INDEX.exists() else ""
    if not index_text:
        errors.append("thiếu docs/ban-do-ma.md")

    # Luật 6: mọi tệp mã phải thuộc một module.
    for r in SEARCH_ROOTS:
        if not (ROOT / r).is_dir():
            continue
        for p in walk_code(ROOT / r):
            if owner(p, mods) is None:
                errors.append(f"{p.relative_to(ROOT)}: không thuộc module nào trong bản đồ (sửa MODULE_RULES ở scripts/ban-do.py)")

    for mod in mods:
        claude = ROOT / mod / "CLAUDE.md"
        if f"`{mod}/`" not in index_text and f"`{mod}`" not in index_text:
            errors.append(f"docs/ban-do-ma.md: chưa nhắc module `{mod}/`")
        files = module_files(mod)
        if not claude.exists():
            if sync:
                rows = {f: describe(ROOT / mod / f) for f in files}
                claude.write_text(
                    f"# {mod.name}\n\nMã nhật ký: TODO\n\n## Việc\n\nTODO\n\n## Kiểu chính\n\nTODO\n\n"
                    f"## Tệp nguy hiểm\n\nKhông.\n\n## Test\n\nTODO\n\n## Tệp\n\n{render_table(rows)}\n",
                    encoding="utf-8",
                )
                print(f"tạo {mod}/CLAUDE.md: điền các mục TODO")
            else:
                errors.append(f"{mod}: thiếu CLAUDE.md (chạy scripts/ban-do.py --sync rồi điền)")
            continue
        text = claude.read_text(encoding="utf-8")
        parsed = read_table(text)
        if parsed is None:
            errors.append(f"{mod}/CLAUDE.md: thiếu bảng tệp giữa {BEGIN} và {END}")
            continue
        rows, start, end = parsed
        missing = [f for f in files if f not in rows]
        extra = [f for f in rows if f not in files]
        if sync and (missing or extra):
            for f in extra:
                rows.pop(f)
            for f in missing:
                rows[f] = describe(ROOT / mod / f)
            text = text[:start] + render_table(rows) + text[end + len(END):]
            claude.write_text(text, encoding="utf-8")
            print(f"{mod}/CLAUDE.md: +{len(missing)} -{len(extra)} dòng tệp; xem lại mô tả tự sinh")
        else:
            for f in missing:
                errors.append(f"{mod}/CLAUDE.md: thiếu dòng cho tệp `{f}`")
            for f in extra:
                errors.append(f"{mod}/CLAUDE.md: tệp `{f}` không còn tồn tại")
        for f, desc in rows.items():
            if f in files and (not desc or "TODO" in desc):
                errors.append(f"{mod}/CLAUDE.md: tệp `{f}` chưa có mô tả")
        if "TODO" in text.split(BEGIN)[0]:
            errors.append(f"{mod}/CLAUDE.md: còn mục TODO")
        check_key_types(mod, text, errors)
        check_paths(claude, errors)

    check_loggers(errors)

    for doc in (ROOT / "CLAUDE.md", INDEX):
        if doc.exists():
            check_paths(doc, errors)

    if errors:
        print("Bản đồ mã lệch với mã (docs/ban-do-ma.md mục 5):", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        print("Sửa: scripts/ban-do.py --sync, rồi viết lại mô tả và mục Kiểu chính cho đúng.", file=sys.stderr)
        return 1
    print(f"Bản đồ mã khớp: {len(mods)} module, {sum(len(module_files(m)) for m in mods)} tệp.")
    return 0


def main() -> int:
    arg = sys.argv[1] if len(sys.argv) > 1 else "--check"
    if arg == "--list":
        for m in all_modules():
            print(f"{len(module_files(m)):4d} {m}")
        return 0
    if arg not in {"--check", "--sync"}:
        print(__doc__)
        return 2
    return run(sync=arg == "--sync")


if __name__ == "__main__":
    sys.exit(main())
