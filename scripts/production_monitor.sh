#!/usr/bin/env bash
set -Eeuo pipefail

URL="${PRODUCTION_WEB_URL:-${1:-}}"
if [[ -z "${URL}" ]]; then
  echo "Usage: PRODUCTION_WEB_URL=https://example.com $0" >&2
  exit 2
fi

OUT_DIR="${MONITOR_OUTPUT_DIR:-monitoring-output}"
mkdir -p "${OUT_DIR}"
SUMMARY_FILE="${OUT_DIR}/summary.md"
JSON_FILE="${OUT_DIR}/summary.json"
STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
FAILURES=0
# Cloudflare·네트워크의 일시적인 지연으로 단 한 번의 8초 초과가
# 서비스 장애로 판정되지 않도록 여유 있는 운영 경고 기준을 사용합니다.
SLOW_RESPONSE_THRESHOLD_MS="${SLOW_RESPONSE_THRESHOLD_MS:-12000}"

printf '# NEXTR Production Monitoring\n\n' > "${SUMMARY_FILE}"
printf -- '- **Checked at (UTC):** `%s`\n- **Base URL:** `%s`\n\n' "${STARTED_AT}" "${URL}" >> "${SUMMARY_FILE}"
printf '| Check | Result | Detail |\n|---|---|---|\n' >> "${SUMMARY_FILE}"

check() {
  local name="$1" result="$2" detail="$3"
  printf '| %s | %s | %s |\n' "$name" "$result" "$detail" >> "${SUMMARY_FILE}"
  [[ "$result" == "PASS" ]] || FAILURES=$((FAILURES + 1))
}

check_asset_content_type() {
  local path="$1" expected="$2" label="$3"
  local asset_headers="${OUT_DIR}/asset-${label}.headers"
  local content_type
  if curl --fail-with-body --retry 2 --retry-all-errors -sSIL --max-time 20 \
      -o "${asset_headers}" "${URL}${path}"; then
    content_type="$(awk -F': ' 'tolower($1)=="content-type"{print tolower($2)}' "${asset_headers}" | tail -1 | tr -d '\r')"
    if [[ "${content_type}" == "${expected}"* && "${content_type}" != text/html* ]]; then
      check "Asset ${label} MIME" 'PASS' "${content_type}"
    else
      check "Asset ${label} MIME" 'FAIL' "expected ${expected}, got ${content_type:-missing}"
    fi
  else
    check "Asset ${label} MIME" 'FAIL' 'request failed'
  fi
}

check_asset_status() {
  local path="$1" expected_code="$2" label="$3"
  local asset_headers="${OUT_DIR}/status-${label}.headers"
  local code
  if curl --retry 2 --retry-all-errors -sSIL --max-time 20 \
      -o "${asset_headers}" -w '%{http_code}' "${URL}${path}" > "${OUT_DIR}/status-${label}.code"; then
    code="$(cat "${OUT_DIR}/status-${label}.code")"
    check "Asset ${label} status" "$([[ "${code}" == "${expected_code}" ]] && echo PASS || echo FAIL)" "HTTP ${code}, expected ${expected_code}"
  else
    check "Asset ${label} status" 'FAIL' 'request failed'
  fi
}

headers_file="${OUT_DIR}/headers.txt"
body_file="${OUT_DIR}/index.html"
metrics_file="${OUT_DIR}/curl-metrics.txt"
if curl --retry 3 --retry-delay 2 --retry-all-errors --fail-with-body -sSIL --max-time 20 -o "${headers_file}" -w 'http_code=%{http_code}\ntime_total_ms=%{time_total}\ntls_verify=%{ssl_verify_result}\nremote_ip=%{remote_ip}\n' "${URL}" > "${metrics_file}"; then
  code="$(awk -F= '$1=="http_code"{print $2}' "${metrics_file}")"
  total="$(awk -F= '$1=="time_total_ms"{printf "%.0f", $2 * 1000}' "${metrics_file}")"
  check 'HTTPS response' "$([[ "$code" == 2* || "$code" == 3* ]] && echo PASS || echo FAIL)" "HTTP ${code}, ${total} ms"
  if [[ "${total}" =~ ^[0-9]+$ ]] && (( total > SLOW_RESPONSE_THRESHOLD_MS )); then
    check 'Response latency' 'FAIL' "${total} ms exceeds ${SLOW_RESPONSE_THRESHOLD_MS} ms"
  else
    check 'Response latency' 'PASS' "${total} ms"
  fi
else
  check 'HTTPS response' 'FAIL' 'Request failed or timed out'
  check 'Response latency' 'FAIL' 'Unavailable'
fi

if curl --fail-with-body -sSL --max-time 20 -o "${body_file}" "${URL}" && grep -qi '<html' "${body_file}"; then
  check 'HTML document' 'PASS' 'HTML response received'
else
  check 'HTML document' 'FAIL' 'HTML response missing'
fi

# pwa-strategy=none 배포에서는 FCM Worker만 사용합니다. 실제 정적 파일이
# SPA fallback HTML로 위장되지 않는지 확인해 캐시·Service Worker 회귀를 감지합니다.
check_asset_content_type '/manifest.json' 'application/json' 'manifest'
check_asset_content_type '/flutter_bootstrap.js' 'application/javascript' 'bootstrap'
check_asset_content_type '/main.dart.js' 'application/javascript' 'main-bundle'
check_asset_content_type '/firebase-messaging-sw.js' 'application/javascript' 'fcm-worker'
check_asset_status '/flutter_service_worker.js' '404' 'flutter-worker-disabled'
check_asset_status '/AssetManifest.json' '404' 'asset-manifest-disabled'

for marker in 'strict-transport-security:' 'x-content-type-options:' 'x-frame-options:' 'referrer-policy:' 'permissions-policy:'; do
  label="${marker%:}"
  if grep -qi "^${marker}" "${headers_file}"; then
    check "Header ${label}" 'PASS' 'Present'
  else
    check "Header ${label}" 'FAIL' 'Missing'
  fi
done

if command -v openssl >/dev/null 2>&1 && [[ "${URL}" =~ ^https://([^/]+) ]]; then
  host="${BASH_REMATCH[1]}"
  expiry="$(timeout 15 openssl s_client -servername "${host}" -connect "${host}:443" </dev/null 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2 || true)"
  if [[ -n "${expiry}" ]]; then
    expiry_epoch="$(date -d "${expiry}" +%s)"
    days_left=$(( (expiry_epoch - $(date +%s)) / 86400 ))
    if (( days_left < 14 )); then check 'TLS certificate' 'FAIL' "${days_left} days remaining"; else check 'TLS certificate' 'PASS' "${days_left} days remaining"; fi
  else
    check 'TLS certificate' 'FAIL' 'Certificate expiry unavailable'
  fi
fi

cat > "${JSON_FILE}" <<JSON
{
  "checkedAt": "${STARTED_AT}",
  "url": "${URL}",
  "failures": ${FAILURES},
  "status": "$( (( FAILURES == 0 )) && echo healthy || echo degraded )"
}
JSON
printf '\n## Overall status\n\n**%s** (%d failing checks)\n' "$( (( FAILURES == 0 )) && echo HEALTHY || echo DEGRADED )" "${FAILURES}" >> "${SUMMARY_FILE}"
cat "${SUMMARY_FILE}"
if (( FAILURES > 0 )); then exit 1; fi
