#!/usr/bin/env python3
"""Lọc Kinh Thánh dạng OSIS hoặc USFX (eBible.org) thành OSIS gọn để nhập bằng "Thêm bản dịch…" của ứng dụng.

Chỉ giữ 66 sách của Kinh Thánh Tin Lành (bỏ thứ kinh), bỏ chú thích, đề mục, đề Thi-thiên và phần dẫn nhập.
Tên tệp ra là mã bản dịch trong ứng dụng (kjv.xml → mã "kjv").
Cách dùng: python3 -I scripts/kinh-thanh-66-sach.py eng-kjv.osis.xml kjv.xml "King James Version" en
Nguồn KJV, WEB (phạm vi công cộng): https://github.com/seven1m/open-bibles
"""
import sys
import xml.sax
from xml.sax.saxutils import escape, quoteattr

BOOKS = [
    ("GEN", "Gen"), ("EXO", "Exod"), ("LEV", "Lev"), ("NUM", "Num"), ("DEU", "Deut"), ("JOS", "Josh"),
    ("JDG", "Judg"), ("RUT", "Ruth"), ("1SA", "1Sam"), ("2SA", "2Sam"), ("1KI", "1Kgs"), ("2KI", "2Kgs"),
    ("1CH", "1Chr"), ("2CH", "2Chr"), ("EZR", "Ezra"), ("NEH", "Neh"), ("EST", "Esth"), ("JOB", "Job"),
    ("PSA", "Ps"), ("PRO", "Prov"), ("ECC", "Eccl"), ("SNG", "Song"), ("ISA", "Isa"), ("JER", "Jer"),
    ("LAM", "Lam"), ("EZK", "Ezek"), ("DAN", "Dan"), ("HOS", "Hos"), ("JOL", "Joel"), ("AMO", "Amos"),
    ("OBA", "Obad"), ("JON", "Jonah"), ("MIC", "Mic"), ("NAM", "Nah"), ("HAB", "Hab"), ("ZEP", "Zeph"),
    ("HAG", "Hag"), ("ZEC", "Zech"), ("MAL", "Mal"), ("MAT", "Matt"), ("MRK", "Mark"), ("LUK", "Luke"),
    ("JHN", "John"), ("ACT", "Acts"), ("ROM", "Rom"), ("1CO", "1Cor"), ("2CO", "2Cor"), ("GAL", "Gal"),
    ("EPH", "Eph"), ("PHP", "Phil"), ("COL", "Col"), ("1TH", "1Thess"), ("2TH", "2Thess"), ("1TI", "1Tim"),
    ("2TI", "2Tim"), ("TIT", "Titus"), ("PHM", "Phlm"), ("HEB", "Heb"), ("JAS", "Jas"), ("1PE", "1Pet"),
    ("2PE", "2Pet"), ("1JN", "1John"), ("2JN", "2John"), ("3JN", "3John"), ("JUD", "Jude"), ("REV", "Rev"),
]
OSIS = dict(BOOKS)
SKIP = {"f", "x", "d", "note", "title", "h", "toc", "id", "ide", "fe", "rem", "cl", "cp", "vp", "s", "periph"}
BREAK = {"p", "q", "b", "qs", "li"}


class Handler(xml.sax.ContentHandler):
    def __init__(self):
        super().__init__()
        self.books = {}  # osis -> {chapter: {verse: text}}
        self.book = None
        self.chapter = 0
        self.verse = None
        self.buffer = []
        self.skip = 0
        # Mỗi phần tử <verse> đang mở: True nếu là câu dạng bọc (đóng thẻ là hết câu), False nếu là mốc.
        self.verse_tags = []

    def flush(self):
        if self.book and self.verse is not None:
            text = " ".join("".join(self.buffer).split())
            if text:
                self.books[self.book].setdefault(self.chapter, {})[self.verse] = text
        self.verse = None
        self.buffer = []

    def startElement(self, name, attrs):
        if self.skip:
            self.skip += 1
            return
        if name == "book" or (name == "div" and attrs.get("type") == "book"):
            self.flush()
            code = attrs.get("id", "")
            self.book = OSIS.get(code) or (attrs.get("osisID") if attrs.get("osisID") in OSIS.values() else None)
            if self.book:
                self.books.setdefault(self.book, {})
            self.chapter = 0
        elif name == "c":
            self.flush()
            self.chapter = int(attrs["id"])
        elif name == "verse":
            # OSIS: `<verse osisID sID/>chữ<verse eID/>` hoặc `<verse osisID>chữ</verse>`.
            self.verse_tags.append("sID" not in attrs and "eID" not in attrs)
            if "eID" in attrs:
                self.flush()
            elif "osisID" in attrs:
                self.flush()
                parts = attrs["osisID"].split()[0].split(".")
                self.chapter = int(parts[1])
                self.verse = int(parts[2])
        elif name == "v":
            self.flush()
            number = "".join(ch for ch in attrs["id"].split("-")[0] if ch.isdigit())
            self.verse = int(number) if number else None
        elif name == "ve":
            self.flush()
        elif name in SKIP:
            self.skip = 1
        elif name in BREAK and self.verse is not None:
            self.buffer.append(" ")

    def endElement(self, name):
        if self.skip:
            self.skip -= 1
        elif name == "verse" and self.verse_tags.pop():
            self.flush()

    def characters(self, content):
        if not self.skip and self.verse is not None:
            self.buffer.append(content)


def main():
    source, target, title, language = sys.argv[1:5]
    handler = Handler()
    xml.sax.parse(source, handler)
    handler.flush()
    count = 0
    with open(target, "w", encoding="utf-8") as out:
        out.write('<?xml version="1.0" encoding="UTF-8"?>\n')
        out.write('<osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace">\n')
        out.write(f"<osisText osisIDWork={quoteattr(title)} xml:lang={quoteattr(language)}>\n")
        out.write(f"<header><work osisWork={quoteattr(title)}><title>{escape(title)}</title>"
                  f"<language>{escape(language)}</language><rights>Public Domain</rights></work></header>\n")
        for _, osis in BOOKS:
            chapters = handler.books.get(osis)
            if not chapters:
                sys.exit(f"Thiếu sách {osis}")
            out.write(f'<div type="book" osisID="{osis}">\n')
            for chapter in sorted(chapters):
                out.write(f'<chapter osisID="{osis}.{chapter}">\n')
                for verse, text in sorted(chapters[chapter].items()):
                    out.write(f'<verse osisID="{osis}.{chapter}.{verse}">{escape(text)}</verse>\n')
                    count += 1
                out.write("</chapter>\n")
            out.write("</div>\n")
        out.write("</osisText>\n</osis>\n")
    print(f"{len(BOOKS)} sách, {count} câu → {target}")


if __name__ == "__main__":
    main()
