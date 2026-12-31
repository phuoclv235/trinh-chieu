#!/usr/bin/env python3
"""Chặn nút không đổi màu khi rê chuột (Phuoc 2026-12-31: "Tất cả các nút bấm phải có chuyển màu hover").

Trong App/ và Extensions/, `.buttonStyle(.plain)` chỉ được dùng khi nút tự vẽ màu rê; dòng đó phải ghi
`// tự đổi màu khi rê`. Nút tự vẽ khác dùng `.buttonStyle(.hoverPlain)` (HoverPlainButtonStyle trong
App/TrinhChieu/Design/Components.swift), nút khối dùng ControlButtonStyle.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MARK = "// tự đổi màu khi rê"
PATTERN = re.compile(r"\.buttonStyle\(\s*\.plain\s*\)|\.buttonStyle\(\s*PlainButtonStyle\(\)\s*\)")


def main() -> int:
    bad = []
    for base in ("App", "Extensions"):
        for path in sorted((ROOT / base).rglob("*.swift")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if PATTERN.search(line) and MARK not in line:
                    bad.append(f"{path.relative_to(ROOT)}:{number}")
    if bad:
        print("Nút .plain không đổi màu khi rê (dùng .hoverPlain, hoặc tự vẽ màu rê và ghi '" + MARK + "'):")
        for item in bad:
            print("  " + item)
        return 1
    print("kiem-nut-re: mọi nút .plain đều có màu rê.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
