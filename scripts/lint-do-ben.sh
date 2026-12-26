#!/usr/bin/env bash
# TR.1 mục 3: cấm mã tự sập trong đường trình chiếu.
#   scripts/lint-do-ben.sh            quét Packages/*/Sources và App/ (bỏ thư mục test)
#   scripts/lint-do-ben.sh THƯ_MỤC... quét các thư mục chỉ định (dùng cho test tự kiểm)
# Báo lỗi khi gặp: try!, fatalError(, preconditionFailure(, precondition(, ép mở `!` ngay sau lời gọi hàm hoặc chỉ số
# (`)!`, `]!`) hay sau tên biến khi dùng tiếp (`best!.x`, L23), as!, unowned. `assert` không tính (chỉ chạy ở bản debug).
# Ngoại lệ có kiểm soát: dòng mang chú thích `// do-ben: cho phép, <lý do>` ở cuối dòng hoặc ngay dòng trên.
# Tự cho phép: `UUID(uuidString: "<chuỗi hằng>")!` và `URL(string: "<chuỗi hằng>")!` (hằng sai thì test nào nạp
# kiểu đó cũng sập ngay, không lọt tới buổi nhóm).
# Tên máy qua DNS (26/12, luồng chính đứng 35 giây khi xuất gói chẩn đoán): cấm `ProcessInfo.processInfo.hostName` và
#   `Host.current()`; dùng `SCDynamicStoreCopyComputerName`, `SCDynamicStoreCopyLocalHostName` hoặc `gethostname()`.
# Hai kiểu tự văng vì dữ liệu lạ (dò lỗi 25/12, C2, T15, T17, D15):
#   - `Dictionary(uniqueKeysWithValues:)` văng khi khoá trùng (tệp có hai mã giống nhau): cấm hẳn, dùng
#     `Dictionary(_:uniquingKeysWith:)`.
#   - `Int(x.rounded())`, `Int(floor(x))`... văng khi x là NaN, vô hạn hay quá lớn: dùng `Int(saturating:)` (CoreModel).
#     Các chỗ có sẵn trước 25/12 được giữ theo số đếm từng tệp ở `scripts/lint-do-ben-moc-int.txt`; tệp nào có thêm
#     chỗ mới thì báo. Sửa bớt thì chạy `scripts/lint-do-ben.sh --ghi-moc` để hạ mốc.
# Không nuốt lỗi im lặng (TR.9 mục 3.3, năm lỗi im lặng ngày 25/12): `try?` đứng đầu câu bỏ kết quả (`try? x()`,
#   `_ = try? x()`) và khối `catch { }` rỗng phải ghi sự kiện có mã (docs/ma-su-kien.md), hoặc mang chú thích
#   `// im-lang: <lý do>` ở cuối dòng hoặc ngay dòng trên. Giá trị trả về ngầm (`{ try? x }` nhiều dòng) viết `return try? x`. `try? await Task.sleep` không tính (lỗi duy nhất là bị huỷ). Các chỗ có sẵn trước TR.9 giữ theo số đếm từng tệp ở
#   `scripts/lint-do-ben-moc-im-lang.txt`, chỉ được hạ (cùng cách với mốc Int, `--ghi-moc` ghi cả hai mốc).
set -uo pipefail

baseline="scripts/lint-do-ben-moc-int.txt"
silent_baseline="scripts/lint-do-ben-moc-im-lang.txt"
write_baseline=0
if [[ ${1:-} == "--ghi-moc" ]]; then
  write_baseline=1
  shift
fi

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

awk -v baseline="$baseline" -v silent_baseline="$silent_baseline" -v write_baseline="$write_baseline" '
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function silent_hit(file, lineno, text) {
  silentCount[file]++
  silentHits[file] = silentHits[file] sprintf("%s:%d: cấm nuốt lỗi im lặng: %s\n", file, lineno, trim(text))
}
BEGIN {
  while ((getline entry < baseline) > 0) {
    if (entry ~ /^#/ || entry == "") continue
    split(entry, part, "\t")
    allowedInt[part[1]] = part[2] + 0
  }
  close(baseline)
  while ((getline entry < silent_baseline) > 0) {
    if (entry ~ /^#/ || entry == "") continue
    split(entry, part, "\t")
    allowedSilent[part[1]] = part[2] + 0
  }
  close(silent_baseline)
}
FNR == 1 { prev = ""; pendingCatch = 0 }
{
  raw = $0
  allowed = index(raw, "// do-ben: cho phép,") > 0 || index(prev, "// do-ben: cho phép,") > 0
  quiet = index(raw, "// im-lang:") > 0 || index(prev, "// im-lang:") > 0
  prev = raw
  if (allowed) { pendingCatch = 0; next }
  line = raw
  gsub(/(UUID\(uuidString|URL\(string): "[^"]*"\)!/, "HANG", line)
  gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
  sub(/\/\/.*/, "", line)
  # Không nuốt lỗi im lặng: khối catch mở ở dòng trước, dòng này chỉ có "}" (dòng trống, chú thích ở giữa thì chờ).
  if (pendingCatch > 0) {
    if (index(raw, "// im-lang:") > 0) {
      pendingCatch = 0
    } else if (trim(line) == "") {
      # vẫn chờ
    } else {
      if (trim(line) ~ /^}/) silent_hit(FILENAME, pendingCatch, pendingCatchText)
      pendingCatch = 0
    }
  }
  if (!quiet) {
    if (line ~ /^[ \t]*(_[ \t]*=[ \t]*)?try\?[ \t]/ && line !~ /try\?[ \t]+await[ \t]+Task\.sleep/) {
      silent_hit(FILENAME, FNR, raw)
    } else if (line ~ /catch[^{]*\{[ \t]*\}/) {
      silent_hit(FILENAME, FNR, raw)
    } else if (line ~ /catch[^{]*\{[ \t]*$/) {
      pendingCatch = FNR; pendingCatchText = raw
    }
  }
  rule = ""; hint = ""
  if (line ~ /try!/) {
    rule = "try!"; hint = "dùng do/catch hoặc try? rồi xử lý lỗi (ghi nhật ký, giữ khung cuối)"
  } else if (line ~ /fatalError\(/) {
    rule = "fatalError"; hint = "trả nil, ném lỗi hoặc rơi về giá trị an toàn; init(coder:) của NSView thì return nil"
  } else if (line ~ /preconditionFailure\(/) {
    rule = "preconditionFailure"; hint = "ném lỗi hoặc rơi về giá trị an toàn (danh mục rỗng, bỏ qua lệnh)"
  } else if (line ~ /(^|[^A-Za-z0-9_.])precondition\(/) {
    rule = "precondition"; hint = "dùng guard ... else { return/throw } hoặc assert (chỉ bản debug)"
  } else if (line ~ /[])]![^=]/ || line ~ /[])]!$/ || line ~ /[A-Za-z0-9_]![.\]]/) {
    rule = "ép mở !"; hint = "dùng guard let/if let hoặc ?? với giá trị mặc định"
  } else if (line ~ /as!/) {
    rule = "as!"; hint = "dùng as? và xử lý trường hợp sai kiểu"
  } else if (line ~ /(^|[^A-Za-z0-9_])unowned([^A-Za-z0-9_]|$)/) {
    rule = "unowned"; hint = "dùng weak và guard let"
  } else if (line ~ /uniqueKeysWithValues/) {
    rule = "uniqueKeysWithValues"; hint = "khoá trùng làm văng app, dùng Dictionary(_:uniquingKeysWith: { first, _ in first })"
  } else if (line ~ /processInfo\.hostName/ || line ~ /(^|[^A-Za-z0-9_])Host\.current\(/) {
    rule = "tên máy qua DNS"; hint = "ProcessInfo.hostName và Host.current() chờ tra DNS/mDNS (đứng 35 giây 26/12), dùng SCDynamicStoreCopyComputerName, SCDynamicStoreCopyLocalHostName hoặc gethostname()"
  }
  if (rule == "") {
    intLine = line
    gsub(/Int\(saturating:/, "", intLine)
    intCall = "(^|[^A-Za-z0-9_.])U?Int(8|16|32|64)?\\("
    if (intLine ~ (intCall ".*\\.rounded\\(") || intLine ~ (intCall "(.*[^A-Za-z0-9_.])?(round|floor|ceil|trunc)\\(")) {
      intCount[FILENAME]++
      intHits[FILENAME] = intHits[FILENAME] sprintf("%s:%d: cấm Int(Double) không kẹp: %s\n", FILENAME, FNR, trim(raw))
    }
  }
  if (rule != "") {
    printf "%s:%d: cấm %s: %s\n    gợi ý: %s, hoặc thêm // do-ben: cho phép, <lý do>\n", FILENAME, FNR, rule, trim(raw), hint
    count++
  }
}
END {
  if (write_baseline == 1) {
    print "# Số chỗ Int(Double) không kẹp có sẵn ở mỗi tệp (scripts/lint-do-ben.sh). Chỉ được hạ, không được tăng." > baseline
    n = 0
    for (file in intCount) list[++n] = file
    for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (list[j] < list[i]) { t = list[i]; list[i] = list[j]; list[j] = t }
    for (i = 1; i <= n; i++) printf "%s\t%d\n", list[i], intCount[list[i]] > baseline
    close(baseline)
    printf "lint-do-ben: đã ghi mốc %d tệp vào %s\n", n, baseline
    print "# Số chỗ nuốt lỗi im lặng có sẵn ở mỗi tệp (try? bỏ kết quả, catch rỗng; scripts/lint-do-ben.sh, TR.9 mục 3.3). Chỉ được hạ, không được tăng." > silent_baseline
    m = 0
    for (file in silentCount) slist[++m] = file
    for (i = 1; i <= m; i++) for (j = i + 1; j <= m; j++) if (slist[j] < slist[i]) { t = slist[i]; slist[i] = slist[j]; slist[j] = t }
    for (i = 1; i <= m; i++) printf "%s\t%d\n", slist[i], silentCount[slist[i]] > silent_baseline
    close(silent_baseline)
    printf "lint-do-ben: đã ghi mốc nuốt lỗi %d tệp vào %s\n", m, silent_baseline
  } else {
    for (file in intCount) {
      if (intCount[file] > allowedInt[file] + 0) {
        printf "%s", intHits[file]
        printf "    gợi ý: %s có %d chỗ, mốc cho phép %d; dùng Int(saturating:) cho chỗ mới, hoặc thêm // do-ben: cho phép, <lý do>\n", file, intCount[file], allowedInt[file] + 0
        count += intCount[file] - (allowedInt[file] + 0)
      }
    }
    for (file in silentCount) {
      if (silentCount[file] > allowedSilent[file] + 0) {
        printf "%s", silentHits[file]
        printf "    gợi ý: %s có %d chỗ, mốc cho phép %d; ghi một sự kiện có mã (EventCatalog, docs/ma-su-kien.md) hoặc thêm // im-lang: <lý do>\n", file, silentCount[file], allowedSilent[file] + 0
        count += silentCount[file] - (allowedSilent[file] + 0)
      }
    }
  }
  if (count > 0) {
    printf "\nlint-do-ben: %d chỗ có thể làm sập app khi trình chiếu (TR.1, plans/do-ben/README.md mục 5).\n", count
    exit 1
  }
  print "lint-do-ben: sạch."
}
' "${files[@]}"
