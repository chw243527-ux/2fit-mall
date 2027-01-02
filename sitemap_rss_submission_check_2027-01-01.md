# NEXTR 사이트맵·RSS 제출 상태 점검

점검 대상: `https://nextr.co.kr/`
점검일: 2027-01-01

## 공개 엔드포인트 점검 결과

| 항목 | URL | 상태 | 판정 |
|---|---|---:|---|
| robots.txt | https://nextr.co.kr/robots.txt | 200 | 정상 |
| XML 사이트맵 | https://nextr.co.kr/sitemap.xml | 200 / application/xml | 정상 제공 |
| RSS | https://nextr.co.kr/rss.xml | 404 | 미설정 |
| RSS 대체 경로 | https://nextr.co.kr/feed.xml | 404 | 미설정 |
| RSS 대체 경로 | https://nextr.co.kr/feed | 404 | 미설정 |
| Atom 대체 경로 | https://nextr.co.kr/atom.xml | 404 | 미설정 |

## robots.txt

robots.txt는 전체 공개 경로를 허용하고 다음 사이트맵 주소를 선언합니다.

`Sitemap: https://nextr.co.kr/sitemap.xml`

Googlebot과 네이버 Yeti도 별도로 허용되어 있습니다. 현재 robots.txt 때문에 사이트맵이나 홈페이지가 차단되는 상태는 확인되지 않았습니다.

## 사이트맵

운영 중인 sitemap.xml은 XML 형식으로 정상 응답하며 현재 11개 URL을 포함합니다. 로컬 원본 `web/sitemap.xml`도 Python 표준 XML 파서 검증을 통과했습니다.

검색 대상에 적합한 URL은 홈페이지, 상품 목록, 상의·하의·세트 카테고리, 단체주문, 단체 맞춤 주문, 개인정보처리방침, 이용약관입니다.

현재 `https://nextr.co.kr/cart`와 `https://nextr.co.kr/login`이 사이트맵에 포함되어 있습니다. 장바구니와 로그인은 개인별·상태별 기능 페이지이므로 검색 유입을 위한 URL이 아니며 sitemap에서 제외하는 것이 좋습니다. 실제 공개 상품 상세 URL이 있다면 해당 URL을 상품별로 추가하는 것이 우선입니다.

사이트맵의 `lastmod`가 모든 URL에서 `2026-12-25`로 동일합니다. 실제 페이지 수정일과 일치하지 않는다면 최신 실제 수정일로 갱신해야 합니다.

## RSS

현재 RSS 또는 Atom 피드는 구현되어 있지 않습니다. `/rss.xml`, `/feed.xml`, `/rss`, `/feed`, `/atom.xml`, `/blog/rss.xml`은 모두 404입니다.

NEXTR은 뉴스·블로그 게시물 중심 사이트가 아니라 상품·카테고리·단체주문 안내 중심 쇼핑몰이므로 RSS는 필수 사항이 아닙니다. 네이버 공식 가이드도 RSS보다 사이트맵을 적극 활용할 것을 안내합니다. 다만 상품 신규 등록이나 공지사항을 지속적으로 발행하고 이를 빠르게 알리고 싶다면 공개 상품·공지 URL만 포함하는 RSS를 별도로 만들 수 있습니다.

## 검색엔진 제출 상태

실제 네이버 서치어드바이저와 Google Search Console 계정의 제출 이력, 마지막 수집 시각, 오류 여부는 계정 로그인 후 콘솔에서만 확인할 수 있습니다. 공개 웹 응답만으로는 제출 완료 여부를 판별할 수 없습니다.

제출해야 할 기본 주소는 다음과 같습니다.

- 네이버 서치어드바이저 사이트맵: `https://nextr.co.kr/sitemap.xml`
- 네이버 RSS: 현재 제출할 주소 없음
- Google Search Console 사이트맵: `https://nextr.co.kr/sitemap.xml`
- Google RSS/Atom: 현재 제출할 주소 없음

## 권장 조치 순서

1. sitemap.xml에서 `/cart`와 `/login`을 제거합니다.
2. 실제 공개 상품 상세 URL을 sitemap.xml에 추가합니다.
3. 실제 수정일 기준으로 `lastmod`를 갱신합니다.
4. 배포 후 네이버 서치어드바이저의 `요청 → 사이트맵 제출`에서 sitemap.xml을 제출합니다.
5. Google Search Console의 `Sitemaps` 보고서에서 동일한 sitemap.xml을 제출합니다.
6. 두 콘솔에서 마지막 읽은 날짜, 발견된 URL 수, 오류 메시지를 확인합니다.
7. RSS는 공지·상품 발행 피드를 운영할 계획이 있을 때만 추가합니다.
