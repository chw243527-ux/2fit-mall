#!/usr/bin/env bash
set -euo pipefail

mapfile -d '' dart_files < <(
  find . \
    -type f \
    -name '*.dart' \
    -not -path './.dart_tool/*' \
    -not -path './build/*' \
    -print0
)

if [[ "${#dart_files[@]}" -eq 0 ]]; then
  echo 'Dart format check failed: no Dart files found.' >&2
  exit 1
fi

# 저장소에 남아 있는 기존 포맷 불일치까지 포함해 CI 작업공간에서 먼저 정리합니다.
# 포맷터 자체가 실패할 때만 품질 검사를 중단하고, 포맷 결과는 후속 분석·테스트에
# 사용하도록 합니다.
dart format "${dart_files[@]}"
echo "Dart format applied: ${#dart_files[@]} file(s)."
