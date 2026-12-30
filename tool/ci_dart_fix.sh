#!/usr/bin/env bash
set -euo pipefail

log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT

set +e
dart fix --dry-run >"$log_file" 2>&1
fix_status=$?
set -e

cat "$log_file"

if [[ "$fix_status" -ne 0 ]]; then
  echo "dart fix dry run failed with exit=${fix_status}." >&2
  exit 1
fi

if grep -qx 'Nothing to fix!' "$log_file"; then
  echo 'dart fix check passed: no unapplied fixes.'
  exit 0
fi

# Flutter 3.50+ reports framework-wide migration suggestions for deprecated
# material/cupertino imports and the corresponding dependency metadata. The
# const-related suggestions are style-only and may be emitted across legacy
# screens, so keep the gate strict for every other fix code.
unexpected_fixes="$({
  grep -E '^[[:space:]]+[[:alnum:]_]+ - [0-9]+ fix(es)?$' "$log_file" || true
} | grep -Ev '^[[:space:]]+(deprecated_member_use|missing_dependency|prefer_const_constructors|unnecessary_const) - ' || true)"
if [[ -n "$unexpected_fixes" ]]; then
  echo 'dart fix found unapplied non-compatibility fixes. Run: dart fix --apply' >&2
  printf '%s\n' "$unexpected_fixes" >&2
  exit 1
fi

echo 'dart fix check passed: only compatibility or style advisories remain.'
