# 카카오 로그인 HTTP 500 진단

점검 시각: 2027-01-01

## 사용자 증상
- 카카오 로그인 버튼을 누르면 카카오 인증 화면까지 이동한다.
- 로그인 후 쇼핑몰 화면에 `Kakao login failed (HTTP 500)`가 표시된다.
- 사용자는 도메인 수정 전날까지 카카오 로그인이 작동했다고 보고했다.

## 확인 결과
- 웹 코드의 카카오 OAuth redirect URI는 `window.location.origin + '/kakao_callback.html'`로 동작한다.
- `web/kakao_callback.html`과 `build/web/kakao_callback.html`이 존재한다.
- 카카오 OAuth authorize 요청에 `https://nextr.co.kr/kakao_callback.html`을 사용했을 때 Kakao 서버는 요청을 거부하지 않고 로그인 화면으로 302 리디렉션했다.
- Firebase Functions 소스의 `exchangeKakaoCode` 허용 redirect URI에 `https://nextr.co.kr/kakao_callback.html`과 `https://fit-mall.web.app/kakao_callback.html`이 포함되어 있다.
- `exchangeKakaoCode`, `exchangeKakaoToken` 함수는 Firebase에서 ACTIVE 상태이다.
- 오늘 실행한 Firebase Hosting 배포는 Hosting만 배포했고 Functions는 변경하지 않았다.
- 최근 Functions 로그 조회에서 확인된 카카오 함수 기록은 배포/인스턴스 시작 기록 중심이며, 사용자 로그인 실패 요청의 상세 오류는 확인되지 않았다.

## 관련 설정
- 웹 JavaScript 키: `cc9800839ee51bb010cd0d7046f4b565`
- OAuth authorize client_id/REST API key로 사용되는 값: `e40e809e041559930c7bc85aadd3ee75`
- 서버는 Secret Manager의 `KAKAO_REST_API_KEY`, `KAKAO_CLIENT_SECRET`을 사용한다.
- 토큰 교환 함수 URL: `https://us-central1-fit-mall.cloudfunctions.net/exchangeKakaoCode`
- 기존 토큰 함수 URL: `https://us-central1-fit-mall.cloudfunctions.net/exchangeKakaoToken`

## 현재 판단
- Kakao authorize 단계와 redirect URI 형식은 정상으로 보인다.
- HTTP 500은 인증 코드 교환 또는 서버의 Kakao secret 검증 단계에서 발생할 가능성이 높다.
- 가능성 높은 원인은 `KAKAO_REST_API_KEY`/`KAKAO_CLIENT_SECRET` 값 불일치·만료, Kakao 개발자센터의 Web 플랫폼/Redirect URI 설정 변경, 또는 실제 callback 이후 함수 응답 오류다.
- 현재 `nextr.co.kr` SSL 인증서가 전환 중이므로, 인증서 정상화 후 브라우저 Network와 함수 로그를 동시에 확인해야 원인을 확정할 수 있다.
