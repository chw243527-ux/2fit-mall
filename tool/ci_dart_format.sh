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

# 임시 진단: CI formatter가 생성하는 diff를 로그로 확인합니다.
dart format "${dart_files[@]}"
git diff -- lib/providers/providers.dart
exit 1
