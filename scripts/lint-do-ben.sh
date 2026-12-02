#!/usr/bin/env bash
# TR.1 mục 3: cấm mã tự sập trong đường trình chiếu.
#   scripts/lint-do-ben.sh            quét Packages/*/Sources và App/ (bỏ thư mục test)
#   scripts/lint-do-ben.sh THƯ_MỤC... quét các thư mục chỉ định (dùng cho test tự kiểm)
# Báo lỗi khi gặp: try!, fatalError(, preconditionFailure(, precondition(, ép mở `!` ngay sau lời gọi hàm hoặc chỉ số
# (`)!`, `]!`), as!, unowned. `assert` không tính (chỉ chạy ở bản debug).
# Ngoại lệ có kiểm soát: dòng mang chú thích `// do-ben: cho phép, <lý do>` ở cuối dòng hoặc ngay dòng trên.
# Tự cho phép: `UUID(uuidString: "<chuỗi hằng>")!` và `URL(string: "<chuỗi hằng>")!` (hằng sai thì test nào nạp
# kiểu đó cũng sập ngay, không lọt tới buổi nhóm).
set -uo pipefail

cd "$(dirname "$0")/.."

if [[ $# -gt 0 ]]; then
  roots=("$@")
else
  roots=(Packages/*/Sources App)
fi

files=()
while IFS= read -r -d '' file; do
  files+=("$file")
done < <(find "${roots[@]}" -name '*.swift' -not -path '*/.build/*' -not -path '*/Tests/*' \
  -not -path '*/TrinhChieuTests/*' -print0 | sort -z)

if [[ ${#files[@]} -eq 0 ]]; then
  echo "lint-do-ben: không có tệp Swift nào trong ${roots[*]}" >&2
  exit 2
fi

awk '
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
FNR == 1 { prev = "" }
{
  raw = $0
  allowed = index(raw, "// do-ben: cho phép,") > 0 || index(prev, "// do-ben: cho phép,") > 0
  prev = raw
  if (allowed) next
  line = raw
  gsub(/(UUID\(uuidString|URL\(string): "[^"]*"\)!/, "HANG", line)
  gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
  sub(/\/\/.*/, "", line)
  rule = ""; hint = ""
  if (line ~ /try!/) {
    rule = "try!"; hint = "dùng do/catch hoặc try? rồi xử lý lỗi (ghi nhật ký, giữ khung cuối)"
  } else if (line ~ /fatalError\(/) {
    rule = "fatalError"; hint = "trả nil, ném lỗi hoặc rơi về giá trị an toàn; init(coder:) của NSView thì return nil"
  } else if (line ~ /preconditionFailure\(/) {
    rule = "preconditionFailure"; hint = "ném lỗi hoặc rơi về giá trị an toàn (danh mục rỗng, bỏ qua lệnh)"
  } else if (line ~ /(^|[^A-Za-z0-9_.])precondition\(/) {
    rule = "precondition"; hint = "dùng guard ... else { return/throw } hoặc assert (chỉ bản debug)"
  } else if (line ~ /[])]![^=]/ || line ~ /[])]!$/) {
    rule = "ép mở !"; hint = "dùng guard let/if let hoặc ?? với giá trị mặc định"
  } else if (line ~ /as!/) {
    rule = "as!"; hint = "dùng as? và xử lý trường hợp sai kiểu"
  } else if (line ~ /(^|[^A-Za-z0-9_])unowned([^A-Za-z0-9_]|$)/) {
    rule = "unowned"; hint = "dùng weak và guard let"
  }
  if (rule != "") {
    printf "%s:%d: cấm %s: %s\n    gợi ý: %s, hoặc thêm // do-ben: cho phép, <lý do>\n", FILENAME, FNR, rule, trim(raw), hint
    count++
  }
}
END {
  if (count > 0) {
    printf "\nlint-do-ben: %d chỗ có thể làm sập app khi trình chiếu (TR.1, plans/do-ben/README.md mục 5).\n", count
    exit 1
  }
  print "lint-do-ben: sạch."
}
' "${files[@]}"
