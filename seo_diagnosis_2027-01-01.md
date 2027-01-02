# NEXTR 검색 노출 진단 메모

확인 시각: 2027-01-01

## 공개 URL 확인
- 홈페이지: https://nextr.co.kr/
- robots: https://nextr.co.kr/robots.txt
- sitemap: https://nextr.co.kr/sitemap.xml

## 관찰 결과
- 홈페이지 HTTP 응답은 200이며 `robots` 메타는 `index, follow`이다.
- canonical은 `https://nextr.co.kr/`로 설정되어 있다.
- 홈페이지 title은 `NEXTR - 피트니스 전문 패션 쇼핑몰`이다.
- 홈페이지 description, Open Graph, Twitter Card 메타가 존재한다.
- robots.txt는 `/` 크롤링을 허용하고 `Sitemap: https://nextr.co.kr/sitemap.xml`을 선언한다.
- sitemap.xml은 홈페이지, 상품 목록, 카테고리, 단체주문 등 URL을 포함한다.
- 공개 초기 HTML의 body에는 의미 있는 상품·브랜드 본문이 없고 로딩 실패/초기화 메시지 수준만 노출된다. `h1`도 없다.
- 공개 초기 HTML에는 `NEXTR` 문자열은 있으나 `넥스터`, `넥스트알` 브랜드명이 사실상 노출되지 않는다.
- 일반 웹 검색 결과에서는 `https://nextr.co.kr/`가 NEXTR 제목·설명으로 확인되었지만, `넥스터` 검색 결과는 다른 서비스가 우세했고 NEXTR 도메인이 브랜드 검색어로 뚜렷하게 확인되지 않았다.

## 판단
- robots/canonical/meta 자체가 검색을 차단하는 문제는 확인되지 않았다.
- Flutter SPA의 초기 HTML이 빈 앱 셸에 가까워 검색 크롤러가 상품·브랜드 내용을 충분히 읽기 어렵다.
- `넥스터`, `넥스트알` 한글 브랜드명이 title, description, 초기 본문, 구조화 데이터에 충분히 포함되지 않아 한글 브랜드 검색 신호가 약하다.
- 검색엔진 등록/소유권 인증과 sitemap 제출 여부는 공개 응답만으로 확인할 수 없으며 Google Search Console과 Naver Search Advisor에서 확인해야 한다.
