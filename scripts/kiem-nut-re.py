#!/usr/bin/env python3
"""Chặn nút không đổi màu khi rê chuột (Phuoc 2026-12-31: "Tất cả các nút bấm phải có chuyển màu hover").

Trong App/ và Extensions/, `.buttonStyle(.plain)` chỉ được dùng khi nút tự vẽ màu rê; dòng đó phải ghi
`// tự đổi màu khi rê`. Nút tự vẽ khác dùng `.buttonStyle(.hoverPlain)` (HoverPlainButtonStyle trong
App/TrinhChieu/Design/Components.swift), nút khối dùng ControlButtonStyle.

`Menu` hiện như nút (có `.menuStyle(...)`) phải có màu rê trong chuỗi modifier ngay sau (8 dòng): `.menuHover()`,
`.buttonStyle(.hoverPlain)` hoặc `.onHover` tự vẽ; trên macOS `Menu` không chạy thân ButtonStyle khác khi rê.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MARK = "// tự đổi màu khi rê"
MENU = re.compile(r"\.menuStyle\(")
MENU_OK = (".menuHover(", ".buttonStyle(.hoverPlain)", ".onHover")
PATTERN = re.compile(r"\.buttonStyle\(\s*\.plain\s*\)|\.buttonStyle\(\s*PlainButtonStyle\(\)\s*\)")


def main() -> int:
    bad = []
    for base in ("App", "Extensions"):
        for path in sorted((ROOT / base).rglob("*.swift")):
            lines = path.read_text(encoding="utf-8").splitlines()
            for number, line in enumerate(lines, 1):
                if PATTERN.search(line) and MARK not in line:
                    bad.append(f"{path.relative_to(ROOT)}:{number}")
                if MENU.search(line) and MARK not in line:
                    window = "\n".join(lines[number - 1 : number + 8])
                    if not any(ok in window for ok in MENU_OK):
                        bad.append(f"{path.relative_to(ROOT)}:{number} (Menu: thêm .menuHover())")
    if bad:
        print("Nút .plain không đổi màu khi rê (dùng .hoverPlain, hoặc tự vẽ màu rê và ghi '" + MARK + "'):")
        for item in bad:
            print("  " + item)
        return 1
    print("kiem-nut-re: mọi nút .plain và Menu dạng nút đều có màu rê.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
