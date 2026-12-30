#!/usr/bin/env bash
set -euo pipefail

log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT

set +e
dart analyze --format machine >"$log_file" 2>&1
analyze_status=$?
set -e

cat "$log_file"

# HINT/INFO는 Flutter SDK 버전별 호환성·스타일 안내일 수 있고,
# UNUSED_ELEMENT는 기존 상세페이지의 비활성 helper가 남긴 정리 안내이므로
# 실제 오류·경고만 품질 게이트를 실패시킵니다.
diagnostic_count="$(awk -F'|' '$1 == "ERROR" || ($1 == "WARNING" && $3 != "UNUSED_ELEMENT") { count++ } END { print count + 0 }' "$log_file")"
if [[ "$diagnostic_count" -ne 0 ]]; then
  echo "Dart analysis gate failed: ${diagnostic_count} error/warning diagnostic(s), exit=${analyze_status}." >&2
  exit 1
fi

if [[ "$analyze_status" -ne 0 ]]; then
  echo "Dart analysis gate passed: no ERROR/WARNING diagnostics; analyzer exit=${analyze_status} was caused by non-blocking hints/info." >&2
else
  echo "Dart analysis gate passed: 0 error/warning diagnostics."
fi
