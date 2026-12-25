#!/usr/bin/env bash
# Test tự kiểm của scripts/lint-do-ben.sh: thư mục vi phạm phải báo đúng số dòng "VI PHẠM", thư mục sạch phải đạt.
set -uo pipefail

cd "$(dirname "$0")/../.."

fail=0
output=$(scripts/lint-do-ben.sh scripts/tests/do-ben/vi-pham)
status=$?
expected=$(grep -c 'VI PHẠM' scripts/tests/do-ben/vi-pham/ViPham.swift)
expected=$((expected - 1)) # dòng chú thích đầu tệp cũng chứa chữ "VI PHẠM"
reported=$(grep -c ': cấm ' <<<"$output")
if [[ $status -ne 1 || $reported -ne $expected ]]; then
  echo "LỖI: thư mục vi phạm: mã thoát $status (cần 1), báo $reported chỗ (cần $expected)"
  echo "$output"
  fail=1
fi
lines_expected=$(grep -n 'VI PHẠM' scripts/tests/do-ben/vi-pham/ViPham.swift | tail -n +2 | cut -d: -f1 | sort -n | tr '\n' ' ')
lines_reported=$(grep -o 'ViPham.swift:[0-9]*' <<<"$output" | cut -d: -f2 | sort -n | tr '\n' ' ')
if [[ "$lines_expected" != "$lines_reported" ]]; then
  echo "LỖI: dòng báo ($lines_reported) khác dòng cần báo ($lines_expected)"
  fail=1
fi

if ! output=$(scripts/lint-do-ben.sh scripts/tests/do-ben/sach); then
  echo "LỖI: thư mục sạch bị báo:"
  echo "$output"
  fail=1
fi

if [[ $fail -eq 0 ]]; then
  echo "lint-do-ben-test: đạt"
fi
exit "$fail"
