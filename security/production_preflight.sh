#!/usr/bin/env bash
# Read-only production readiness preflight. No Firebase data or secrets are read.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

fail() { echo "FAIL  $1" >&2; exit 1; }
pass() { echo "PASS  $1"; }

[[ -f .firebaserc ]] || fail ".firebaserc is missing"
grep -Eq '"default"[[:space:]]*:[[:space:]]*"fit-mall"' .firebaserc \
  || fail "default Firebase project is not fit-mall"
pass "Firebase project configuration points to fit-mall"

tracked_sensitive="$(git ls-files -z -- '*.env' '*.env.*' '*.pem' '*.key' '*service-account*.json' '*firebase-adminsdk*.json' | tr '\0' '\n' || true)"
[[ -z "$tracked_sensitive" ]] || fail "environment or credential file is tracked"
pass "environment and credential files are not tracked"

required_secrets=(TOSS_SECRET_KEY SOLAPI_API_KEY SOLAPI_API_SECRET RESEND_API_KEY NAVER_CLIENT_SECRET KAKAO_REST_API_KEY KAKAO_CLIENT_SECRET)
for secret in "${required_secrets[@]}"; do
  grep -Eq "defineSecret\(['\"]${secret}['\"]\)" functions/index.js \
    || fail "Secret Manager declaration missing: ${secret}"
done
pass "all required Secret Manager declarations exist"

grep -q "firebase deploy" .github/workflows/release-deploy.yml \
  || fail "release workflow does not deploy Cloud Functions"
grep -q "fit-mall" .github/workflows/deploy.yml \
  || fail "deploy workflow does not verify fit-mall"
pass "release workflow contains project and Cloud Functions deployment markers"

node --check functions/index.js >/dev/null || fail "Functions syntax check failed"
pass "Functions syntax check passed"

echo "Production preflight: PASSED (values and production data were not accessed)"
