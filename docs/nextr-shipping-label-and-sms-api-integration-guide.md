# NEXTR 택배사 자동 송장 발급 및 SMS 자동 발송 API 연동 가이드

작성일: 2026-12-04  
대상 시스템: Flutter/Dart 쇼핑몰, Firebase Authentication, Firestore, Firebase Functions(Node.js 22)

이 문서는 NEXTR에 아직 연결되지 않은 **택배사 자동 송장 발급**과 **배송·주문 SMS 자동 발송**을 실제 운영에 추가하기 위한 설계·계약·개발 가이드입니다. 이 문서의 작성 범위는 연동 방법과 운영 절차이며, 외부 택배사 계약이나 SMS 발신번호 등록을 대신하지 않습니다.

## 1. 현재 NEXTR 구조와 확인된 상태

현재 주문 문서는 `orders/{orderId}`에 저장되고, 배송 관리 화면은 다음 최상위 필드를 사용합니다.

- `trackingNumber`: 운송장번호
- `shippingCompany`: 택배사명
- `status`: `confirmed`, `processing`, `shipped`, `delivered` 등 주문 상태
- `customOptions`: 단체주문·상담 상태와 기타 확장 필드
- `userPhone` 또는 `ordererPhone`: 고객 연락처
- `items`, `totalAmount`, `userAddress`: 상품·금액·배송지 정보

`OrderService.updateOrderStatusWithTracking()`은 현재 관리자 화면에서 택배사와 운송장번호를 Firestore에 저장하는 역할을 합니다. 따라서 자동 발급을 붙일 때도 Flutter 앱이 택배사 API를 직접 호출하지 않고, Firebase Functions가 발급·저장·문자 발송을 수행하도록 해야 합니다.

문자 쪽은 이미 `functions/index.js`에 SOLAPI HMAC 인증 기반 `_sendSolapiSms()`와 `_sendSolapiAlimtalk()`이 있으며, 주문 상태 변경 트리거에서 결제완료·배송중·배송완료·취소·환불 알림을 처리하고 있습니다. 기존 구현은 `SOLAPI_API_KEY`, `SOLAPI_API_SECRET`을 Firebase Secret으로 바인딩하고, 발신번호는 `SOLAPI_SENDER_PHONE`으로 관리합니다. 신규 기능은 이 구조를 재사용하고, 중복 발송 방지용 발송 기록을 보강하는 것이 안전합니다.

## 2. 권장 아키텍처

권장 흐름은 다음과 같습니다.

```text
관리자 출고 요청
    ↓
Firebase Callable/HTTPS Function
    ↓ 관리자 권한·주문 상태·주소·중복 발급 검증
택배사 Adapter 또는 통합 배송 API
    ↓
송장번호·택배사 응답 저장
    ↓
orders/{orderId} 업데이트
    ├─ trackingNumber
    ├─ shippingCompany
    ├─ shipmentProvider
    ├─ shipmentRequestId
    ├─ shipmentStatus
    └─ shippedAt
    ↓ Firestore 업데이트 트리거
배송중 알림톡 우선 → 실패 시 SMS
    ↓
Webhook 또는 polling으로 배송 상태 동기화
    ↓
배송완료 상태 전환 및 배송완료 알림
```

**택배사 API 키와 고객 배송지는 클라이언트에 노출하지 않습니다.** Flutter는 `orderId`와 출고 요청 의도만 서버에 전달하고, 서버가 Firestore 원문을 읽어 택배사 API 요청을 구성합니다.

### 송장 발급 전제조건

자동 발급은 다음 조건을 모두 만족할 때만 실행합니다.

1. 호출자가 관리자 Custom Claim을 가진 관리자일 것
2. 주문 상태가 `confirmed` 또는 `processing`일 것
3. 취소·환불 주문이 아닐 것
4. 고객명·전화번호·우편번호·주소·상품명·수량이 유효할 것
5. 이미 `trackingNumber` 또는 처리 중인 `shipmentRequestId`가 없을 것
6. 택배사 API가 요구하는 계약 고객번호·출고지·운임구분이 설정되어 있을 것

송장 발급은 결제 완료만으로 자동 실행하지 말고, 상품 검수·포장 완료 후 관리자가 출고 요청을 누르거나 내부 출고 조건을 만족했을 때 실행하는 것을 권장합니다. 특히 NEXTR의 단체주문은 디자인 확정과 제작이 끝난 뒤 배송 준비 단계로 넘어가므로 일반 주문과 별도 출고 조건을 둘 수 있어야 합니다.

## 3. 택배 API 후보와 실제 제공 범위

### 3.1 계약 택배사 직연동: CJ대한통운 등

CJ대한통운 Open API는 계약 전 고객사의 경우 영업 담당자를 통한 사전 승인 후 포털 링크를 받아야 하며, 포털의 이용안내에 따라 자가 개발·테스트 후 배포 요청을 진행하는 방식입니다. Open API 제공 범위 밖의 개발은 별도 검토와 비용이 발생할 수 있습니다.[1]

따라서 CJ를 사용한다면 다음을 먼저 확인해야 합니다.

- NEXTR 사업자와 CJ 계약 고객번호
- 출고지 코드 또는 계약 코드
- 운임구분과 반품 운임 정책
- 송장 발급 API가 제공하는 입력·응답 필드
- 테스트 계정과 운영 전환 승인 절차
- 대량 발급 제한, 취소·재출력·반품 API 제공 여부

계약 택배사 직연동의 장점은 계약 운임과 택배사 공식 처리 흐름을 그대로 사용할 수 있다는 점입니다. 단점은 택배사별 계약·승인·전문 형식이 달라 여러 택배사를 동시에 운영하기 어렵다는 점입니다.

### 3.2 우체국택배 계약 고객 API

우체국 계약고객 전용 시스템은 소포신청 API와 국내·국제 우편물 종추적 API를 제공합니다. 공식 안내상 소포신청 API는 국내 계약소포 신청 및 관련 정보 조회 대상이며, 종추적 API는 계약고객 대상입니다.[2]

우체국을 선택할 때는 비회원 조회 API와 계약소포 신청 API를 구분해야 합니다. 단순 배송조회가 가능하다고 해서 송장 신청 권한까지 자동으로 부여되는 것은 아니므로, 우체국 계약 고객 등록과 Open API 사용신청을 별도로 완료해야 합니다.

### 3.3 통합 배송 API

여러 택배사를 하나의 인터페이스로 연결하려면 통합 배송 API 사업자를 검토할 수 있습니다. 이 경우 보통 다음 기능을 하나의 공급자 계정으로 처리합니다.

- 택배사별 출고 요청
- 송장번호 수신
- 송장 출력용 데이터 또는 라벨
- 배송조회
- 배송 상태 Webhook
- 반품·회수 요청

통합 API를 선택할 때는 단순히 배송조회 택배사 수만 보지 말고, **실제 송장 발급이 가능한지**, NEXTR이 사용하는 택배사 계약을 통합 사업자 계정으로 대체할 수 있는지, 국내 반품·회수까지 지원하는지를 확인해야 합니다. 배송조회만 제공하는 API는 송장 발급 API가 아닙니다.

현재 NEXTR의 `OrderService.autoCheckDelivered()`는 Delivery Tracker GraphQL endpoint를 polling하여 `DELIVERED`를 감지하는 구조입니다. 다만 공개된 V1 문서는 deprecated로 표시되어 신규 개발에는 V2 사용이 권장됩니다.[3] 기존 코드는 즉시 삭제하지 말고, 신규 배송 상태 동기화 계층으로 교체할 때 V2 인증키와 요금·rate limit을 검증해야 합니다.

Delivery Tracker의 현재 Webhook 문서에 따르면 운송장별로 `carrierId`, `trackingNumber`, `callbackUrl`, `expirationTime`을 등록하고, 상태 변화 시 callback을 받을 수 있습니다. callback은 1초 이내에 `202 Accepted`를 반환하고, 실제 `track` 조회는 별도 큐에서 처리하는 방식이 권장됩니다. 2XX가 아닌 경우 expirationTime까지 재시도되며, 계속 추적하려면 만료 전 주기적으로 TTL을 갱신해야 합니다.[4]

### 3.4 추천 선택 순서

초기 운영에서는 다음 순서를 권장합니다.

1. 실제 주력 택배사와의 공식 계약 API가 송장 발급까지 제공하는지 확인합니다.
2. 여러 택배사·반품·라벨 출력을 한 번에 운영해야 할 때 통합 배송 API를 비교합니다.
3. 배송조회만 필요한 영역은 V2 Tracking API 또는 Webhook을 사용합니다.
4. 송장 발급 API가 없는 조회 서비스에 발급 기능을 기대하지 않습니다.

## 4. SMS·알림톡 API 선택

### 4.1 현재 선택: SOLAPI 유지

NEXTR에는 이미 SOLAPI 연동이 구현되어 있으므로, 첫 운영 단계에서는 SMS 사업자를 바꾸기보다 기존 구현을 송장 자동화와 연결하는 것이 가장 빠르고 안전합니다.

현재 코드의 핵심 인증 방식은 다음과 같습니다.

```js
const date = new Date().toISOString();
const salt = crypto.randomBytes(16).toString('hex');
const signature = crypto
  .createHmac('sha256', SOLAPI_API_SECRET.value())
  .update(`${date}${salt}`)
  .digest('hex');

const response = await fetch('https://api.solapi.com/messages/v4/send', {
  method: 'POST',
  headers: {
    'Content-Type': 'application/json; charset=utf-8',
    Authorization:
      `HMAC-SHA256 apiKey=${SOLAPI_API_KEY.value()}, date=${date}, ` +
      `salt=${salt}, signature=${signature}`,
  },
  body: JSON.stringify({
    message: {
      to: phone,
      from: SOLAPI_SENDER_PHONE,
      type: text.length > 90 ? 'LMS' : 'SMS',
      text,
    },
  }),
});
```

운송장 알림은 카카오 알림톡 템플릿을 우선 사용하고, 템플릿 미승인·카카오톡 미수신 등 필요한 경우에만 SMS로 대체하는 정책을 권장합니다. 광고성 메시지와 주문·배송 안내를 구분하여 템플릿을 관리해야 합니다.

### 4.2 대안: NAVER Cloud SENS

NAVER Cloud SENS는 SMS·LMS·MMS뿐 아니라 알림톡·브랜드 메시지와 발송 이력 조회를 제공하며, 콘솔 기능 대부분을 API로 자동화할 수 있습니다.[5] SMS 발송은 발신번호 등록이 필요하고, SMS는 최대 90 bytes, LMS/MMS는 최대 2,000 bytes로 안내됩니다. 발송 이력은 최근 90일까지 조회 가능하며, 조회 기간은 30일 이내로 설정해야 합니다. 필요하면 Object Storage로 별도 Export해야 합니다.[6]

SENS를 선택하는 경우 준비할 값은 다음과 같습니다.

- NCP Access Key ID
- NCP Secret Key
- SENS 서비스 ID
- 프로젝트 ID
- 등록된 발신번호
- 알림톡 사용 시 카카오톡 채널과 검수 승인 템플릿

SENS의 API 인증 헤더와 정확한 URI는 계정 리전·API 버전에 따라 공식 API 가이드에서 확인한 후 구현해야 합니다. 이 문서에서는 사업자별 API URI를 추정해 코드에 고정하지 않습니다. 공급자를 교체할 가능성이 있으면 아래와 같이 서버 내부 추상화를 둡니다.

```js
async function sendTransactionalMessage({ phone, templateKey, variables, smsText }) {
  // 1. templateKey에 따라 알림톡 템플릿을 시도
  // 2. 실패·미수신 정책이 허용될 때만 SMS/LMS fallback
  // 3. message_deliveries/{deliveryId}에 결과 저장
}
```

### 4.3 광고성 문자 법적 주의

정보통신망법 제50조는 영리목적 광고성 정보에 대해 원칙적으로 명시적 사전 동의를 요구하고, 수신거부·동의 철회 시 발송하지 못하도록 하며, 전송자 명칭·연락처와 수신거부 방법을 표시하도록 규정합니다. 오후 9시부터 다음 날 오전 8시까지 발송하려면 별도 사전 동의가 필요합니다.[7]

주문 접수, 결제 완료, 송장 등록, 배송 완료처럼 거래 처리에 필요한 정보성 안내는 광고성 문자와 구분해 템플릿을 운영해야 합니다. 상품 추천·쿠폰·프로모션을 함께 넣으면 광고성으로 판단될 수 있으므로, 거래 안내 본문에 홍보 문구를 섞지 않는 것을 권장합니다.

## 5. Firestore 데이터 설계

기존 필드는 유지하고, 자동 연동에 필요한 필드를 추가합니다.

```text
orders/{orderId}
  trackingNumber: string | null
  shippingCompany: string | null
  shipmentProvider: "cj" | "epost" | "aggregator" | null
  shipmentRequestId: string | null
  shipmentStatus: "not_requested" | "processing" | "issued" | "failed" | "cancelled"
  shipmentRequestedAt: timestamp | null
  shipmentIssuedAt: timestamp | null
  shippedAt: timestamp | null
  deliveredAt: timestamp | null
  shipmentLastEventAt: timestamp | null
  shipmentLastEventCode: string | null
  shipmentErrorCode: string | null
  shipmentAttemptCount: number
```

발송 중복을 막기 위해 주문 하위 컬렉션을 둡니다.

```text
orders/{orderId}/shipment_events/{eventId}
orders/{orderId}/notification_deliveries/{deliveryKey}
```

`deliveryKey` 예시는 `shipped_sms`, `delivered_alimtalk`, `shipment_issued_20261204`와 같이 결정적으로 생성합니다. 단순히 `onDocumentUpdated`가 실행될 때마다 문자를 보내지 말고, 트랜잭션으로 `status: processing`을 선점한 뒤 실제 발송 결과를 `sent` 또는 `failed`로 기록합니다.

## 6. 송장 발급 Function 예시

아래 코드는 특정 택배사의 실제 필드명을 가정하지 않은 골격입니다. CJ·우체국·통합 API의 계약 문서에 따라 `createShipmentAtProvider()`를 구현해야 합니다.

```js
const { onCall } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');

const SHIPPING_API_KEY = defineSecret('SHIPPING_API_KEY');
const SHIPPING_API_SECRET = defineSecret('SHIPPING_API_SECRET');

exports.issueShipmentLabel = onCall(
  {
    region: 'asia-northeast3',
    secrets: [SHIPPING_API_KEY, SHIPPING_API_SECRET],
  },
  async (request) => {
    if (request.auth?.token?.admin !== true) {
      throw new HttpsError('permission-denied', '관리자만 출고할 수 있습니다.');
    }

    const orderId = String(request.data?.orderId || '').trim();
    if (!orderId) {
      throw new HttpsError('invalid-argument', 'orderId가 필요합니다.');
    }

    const orderRef = db.collection('orders').doc(orderId);
    const claim = await db.runTransaction(async (tx) => {
      const snap = await tx.get(orderRef);
      if (!snap.exists) throw new HttpsError('not-found', '주문이 없습니다.');
      const order = snap.data() || {};
      if (order.trackingNumber || order.shipmentStatus === 'issued') {
        return { alreadyIssued: true, order };
      }
      if (!['confirmed', 'processing'].includes(order.status)) {
        throw new HttpsError('failed-precondition', '출고 가능한 주문 상태가 아닙니다.');
      }
      tx.set(orderRef, {
        shipmentStatus: 'processing',
        shipmentRequestedAt: FieldValue.serverTimestamp(),
        shipmentAttemptCount: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return { alreadyIssued: false, order };
    });

    if (claim.alreadyIssued) return { success: true, alreadyIssued: true };

    try {
      const issued = await createShipmentAtProvider(claim.order);
      if (!issued.trackingNumber) throw new Error('provider-missing-tracking-number');
      await orderRef.set({
        trackingNumber: issued.trackingNumber,
        shippingCompany: issued.shippingCompany,
        shipmentProvider: issued.provider,
        shipmentRequestId: issued.requestId || null,
        shipmentStatus: 'issued',
        shipmentIssuedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return { success: true, trackingNumber: issued.trackingNumber };
    } catch (error) {
      await orderRef.set({
        shipmentStatus: 'failed',
        shipmentErrorCode: _errorCode(error, 'shipment-provider-failed'),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      throw new HttpsError('internal', '송장 발급에 실패했습니다.');
    }
  },
);
```

실제 운영에서는 `onCall`만 사용하는 것보다 관리자 화면의 출고 요청을 `shipment_jobs/{jobId}` 큐에 넣고 task queue Function이 외부 API를 호출하는 방식을 권장합니다. 외부 API가 느리거나 일시 실패해도 사용자 요청을 기다리게 하지 않고, 재시도·rate limit·동시성 제한을 통제할 수 있기 때문입니다. Firebase 공식 문서는 Cloud Tasks 기반 task queue에서 `maxAttempts`, `minBackoffSeconds`, `maxConcurrentDispatches`를 설정할 수 있다고 설명합니다.[8]

## 7. 배송중 SMS 자동 발송 연결

송장 발급이 성공했다고 바로 배송중으로 확정할지, 실제 집화 이후에 배송중으로 전환할지는 택배사 응답의 의미에 따라 결정해야 합니다.

권장 기본 정책은 다음과 같습니다.

- 송장번호만 발급됨: `shipmentStatus = issued`, 주문 상태는 `processing` 유지
- 집화 또는 배송 시작 이벤트 확인: 주문 상태를 `shipped`로 전환
- 배송완료 이벤트 확인: 주문 상태를 `delivered`로 전환
- 주문 상태가 `shipped`로 최초 전환된 순간에만 배송 안내 발송

배송중 알림을 보낼 때는 다음과 같은 정보성 템플릿을 사용합니다.

```text
[NEXTR] #{고객명}님 상품이 발송되었습니다.
주문번호: #{주문번호}
택배사: #{택배사}
운송장번호: #{운송장번호}
```

기존 `onOrderStatusChanged`에서 이미 배송중 SMS 경로가 있으므로, 새 Function에서 같은 문자를 직접 추가하지 말고 주문 상태 전환만 수행해 기존 트리거가 한 번 처리하도록 합니다. 기존 문자 발송도 `notification_deliveries/shipped` 선점 기록을 추가하는 것이 좋습니다.

## 8. Webhook과 polling 동기화

### Webhook 우선

배송조회 사업자의 Webhook을 사용할 때는 callback에서 다음만 빠르게 처리합니다.

1. 서명 또는 허용된 인증 검증
2. `carrierId`와 `trackingNumber` 형식 검증
3. 원본 callback을 `shipment_events`에 idempotent하게 저장
4. 즉시 `202 Accepted` 반환
5. 별도 task queue가 최신 배송 상태를 조회
6. 주문과 상태 이벤트를 트랜잭션으로 반영

Delivery Tracker 공식 문서도 callback에서 즉시 track API를 호출하기보다 callback queue와 worker를 분리하는 방식을 권장하고, callback URL을 아는 외부 호출을 신뢰하지 말고 검증하도록 안내합니다.[4]

### polling 보완

Webhook을 지원하지 않는 택배사는 Cloud Scheduler로 다음 주문만 조회합니다.

- `shipmentStatus = issued` 또는 주문 `status = shipped`
- `trackingNumber`가 존재
- 최근 조회 후 일정 시간이 지난 주문
- `delivered`·`cancelled`·`refunded`가 아닌 주문

초기에는 30~60분 간격으로 충분하며, 배송완료가 장시간 감지되지 않을 때만 수동 재조회 버튼을 제공합니다. API rate limit과 요금을 확인한 뒤 주기를 조정합니다.

## 9. 재시도·중복 발급·실패 처리

### 중복 발급 방지

동일 주문에 대해 다음 세 단계로 방지합니다.

- Firestore transaction으로 `shipmentStatus = processing` 선점
- 외부 요청에 NEXTR의 결정적 `clientReference = orderId` 전달
- 응답 전 타임아웃이 발생하면 먼저 공급자 조회 API로 기존 발급 여부 확인

외부 API가 요청을 접수했지만 응답이 끊긴 경우 무조건 재발급하지 않습니다. `shipmentRequestId`, `clientReference`, 고객·주소·상품 요약을 기준으로 발급 결과를 조회한 뒤 결과가 없을 때만 재시도합니다.

### 재시도 기준

- 네트워크 timeout, 408, 429, 500~599: 지수 백오프 재시도
- 인증 실패, 계약 고객번호 오류, 필수 필드 오류: 즉시 실패 및 관리자 확인
- 주소 정제 실패: 고객 주소 보완 후 수동 재처리
- 중복 발급 응답: 공급자 조회 후 기존 운송장번호 저장
- 5회 이상 실패: `requiresManualReview = true`로 저장하고 관리자 알림 생성

문자도 같은 방식으로 `processing → sent/failed`를 기록합니다. 외부 발송 API가 접수 응답을 반환한 뒤 네트워크가 끊기면 동일 문자가 중복될 수 있으므로, 공급자의 메시지 ID 또는 내부 delivery key를 저장하고 재시도 전 발송 결과 조회가 가능한지 확인해야 합니다.

## 10. Secret·환경변수 관리

Firebase 공식 문서는 `defineSecret()`으로 Cloud Secret Manager 값을 선언하고, 해당 secret을 사용하는 Function에 `secrets`로 바인딩하도록 안내합니다. Secret은 바인딩한 Function 프로세스에서만 사용할 수 있고, 배포 시 필요한 값이 없으면 배포가 차단됩니다.[9]

권장 Secret 목록은 다음과 같습니다.

```text
SHIPPING_API_KEY
SHIPPING_API_SECRET
SHIPPING_CUSTOMER_CODE
SHIPPING_ORIGIN_CODE
SOLAPI_API_KEY
SOLAPI_API_SECRET
SOLAPI_SENDER_PHONE
SENS_ACCESS_KEY_ID       # SENS 선택 시
SENS_SECRET_KEY          # SENS 선택 시
SENS_SERVICE_ID          # SENS 선택 시
DELIVERY_TRACKER_CLIENT_ID
DELIVERY_TRACKER_CLIENT_SECRET
DELIVERY_WEBHOOK_SECRET
```

`functions/.env`는 로컬 테스트용 민감 파일이므로 Git에 커밋하지 않습니다. 운영 Secret은 Firebase Secret Manager 또는 공급자 전용 Secret Manager에 넣고, 로그·예외·Firestore 발송 기록에 API 키, 서명, 전체 전화번호, 전체 주소를 남기지 않습니다.

예시 설정 명령은 프로젝트의 실제 Firebase CLI 권한과 Secret Manager 정책을 확인한 뒤 실행합니다.

```bash
firebase functions:secrets:set SHIPPING_API_KEY
firebase functions:secrets:set SHIPPING_API_SECRET
firebase functions:secrets:set SOLAPI_API_KEY
firebase functions:secrets:set SOLAPI_API_SECRET
firebase deploy --only functions:issueShipmentLabel
```

## 11. 개인정보·보관·접근통제

택배 발급에는 고객명·전화번호·배송주소가 필요하지만, API 호출 목적을 벗어난 장기 보관은 피해야 합니다.

- 외부 택배사에는 계약과 배송에 필요한 최소 정보만 전송
- SMS 로그에는 전화번호 원문 대신 마스킹·해시 또는 Firestore 문서 ID 사용
- 관리자 화면에서는 전화번호·주소를 역할에 따라 제한 표시
- 배송 완료 후에도 반품·분쟁·법정 보존 필요성을 검토해 보관기간을 정함
- Webhook 원문에 주소·전화번호가 들어오면 별도 저장하지 않고 필요한 상태만 추출
- 공급자와 개인정보 처리위탁 계약 및 개인정보처리방침의 위탁사·업무·보유기간을 최신화
- 광고성 문자 동의와 거래 안내 수신은 별도 필드와 별도 템플릿으로 관리

문자 발송 이력은 공급자의 보관기간과 NEXTR의 분쟁 대응·회계·개인정보 보존 정책을 함께 확인합니다. SENS 공식 안내는 발송 이력을 최근 90일까지 조회할 수 있고, 필요한 경우 Export하여 별도 관리해야 한다고 설명합니다.[6]

## 12. 개발·검수·운영 전환 절차

### 개발 환경

- Firebase Emulator에서 주문 상태·발송 marker·관리자 권한을 테스트
- 택배사 sandbox 또는 테스트 계약번호 사용
- 실제 고객 번호가 아닌 내부 테스트 번호 사용
- SMS는 테스트 발송을 최소화하고 공급자 과금·발신번호 정책 확인
- 송장번호 중복·timeout·429·5xx 응답 fixture를 준비

### 검수 시나리오

1. 정상 주문에서 송장 1회 발급 후 `trackingNumber`가 저장되는지 확인
2. 같은 주문을 두 관리자가 동시에 출고 요청해도 송장 1개만 발급되는지 확인
3. 외부 API timeout 후 재시도 시 기존 발급 결과를 조회하는지 확인
4. 주소·전화번호 누락 시 API 호출 없이 관리자 오류로 종료되는지 확인
5. 송장 발급 후 배송중 이벤트가 오면 알림이 한 번만 발송되는지 확인
6. 배송완료 Webhook이 중복으로 와도 상태와 문자가 중복 처리되지 않는지 확인
7. Webhook이 1초 내 `202`를 반환하고 실제 조회는 task queue에서 처리되는지 확인
8. 광고성 문구가 거래 안내 템플릿에 섞이지 않는지 확인
9. 발송 실패가 `failed`와 관리자 알림으로 남는지 확인
10. 택배사 계약 해지·API 키 폐기 시 앱이 안전한 수동 송장 입력으로 전환되는지 확인

### 운영 전환

- 택배사 계약·API 사용 승인 완료
- 발신번호 등록과 본인 확인 완료
- 알림톡 템플릿 검수 승인 완료
- 개인정보 처리위탁 문서와 수신동의 문구 검토 완료
- Secret 등록 및 Functions별 secret 바인딩 완료
- staging에서 실제 테스트 송장 1건과 SMS 1건 검증
- 운영 배포 후 관리자 1명이 소량 주문으로 smoke test
- 실패율·중복 발급·429·문자 실패율을 모니터링
- 첫 1~2주는 자동 발급과 수동 발급을 병행하고, 정상 확인 후 자동 범위를 확대

## 13. NEXTR에서 사용자가 준비해야 할 정보

실제 구현을 시작하려면 다음 정보를 준비해야 합니다.

1. 주력 택배사명과 계약 여부
2. 택배사 계약 고객번호·출고지 코드·반품지 코드
3. 송장 발급 API 사용 승인 담당자와 테스트 계정
4. 여러 택배사를 사용할 경우 통합 배송 API 사업자 선택
5. 알림톡 우선 여부와 카카오 채널 ID
6. 발신번호 및 문자 사업자 계정
7. 주문 상태를 `processing`에서 `shipped`로 바꿀 기준: 송장 발급 시점인지, 집화 시점인지
8. 반품·회수 자동 발급 필요 여부
9. 운송장 라벨 출력 방식: PDF, 프린터, 공급자 다운로드
10. 문자 보관·개인정보 처리위탁 정책과 광고성 문자 수신동의 운영 기준

## 14. 구현 우선순위

NEXTR에는 다음 순서가 가장 현실적입니다.

1. 기존 SOLAPI 발송 로직에 `notification_deliveries` 중복 방지와 실패 재처리를 추가합니다.
2. 실제 계약 택배사의 송장 발급 API 승인 여부를 확인합니다.
3. `issueShipmentLabel` 서버 Function과 관리자 출고 요청 버튼을 추가합니다.
4. 송장 발급 성공 시 주문에 배송 메타데이터를 저장합니다.
5. 배송 상태는 우선 기존 polling을 유지하면서 V2 인증·요금을 검증합니다.
6. Webhook을 지원하는 공급자라면 callback → task queue → 상태 반영 구조로 전환합니다.
7. 배송중·배송완료 알림 템플릿을 알림톡 우선, SMS fallback으로 운영합니다.
8. 반품·회수와 라벨 출력은 정상 출고가 안정화된 뒤 별도 단계로 추가합니다.

이 가이드만으로는 실제 송장번호가 발급되지 않습니다. 택배사 계약·API 사용 승인과 발신번호·문자 서비스 권한이 먼저 필요하며, 공급자별 실제 request/response 스키마를 받은 뒤 `createShipmentAtProvider()`와 상태 코드 매핑을 구현해야 합니다.

## References

[1]: https://docs.channel.io/cjlogistics/ko/articles/-CJ%EB%8C%80%ED%95%9C%ED%86%B5%EC%9A%B4-Open-API-f96f7c4c "CJ대한통운 Open API"

[2]: https://biz.epost.go.kr/ui/index.jsp?sysType=PORTAL&menuId=PORTAL_2_1 "우체국택배 오픈API소개"

[3]: https://tracker.delivery/docs/api-versioning/v1 "Delivery Tracker V1 API 및 deprecated 안내"

[4]: https://tracker.delivery/docs/tracking-webhook-api "Delivery Tracker Tracking Webhook API"

[5]: https://guide.ncloud-docs.com/docs/sens-overview "NAVER Cloud Simple & Easy Notification Service 개요"

[6]: https://guide.ncloud-docs.com/docs/sens-smsmessage "NAVER Cloud SENS SMS 메시지 발송 및 이력"

[7]: https://law.go.kr/lsLinkCommonInfo.do?lsJoLnkSeq=1021613913&utm_source=chatgpt.com "정보통신망법 제50조 영리목적의 광고성 정보 전송 제한"

[8]: https://firebase.google.com/docs/functions/task-functions "Firebase Cloud Functions task queue functions"

[9]: https://firebase.google.com/docs/functions/config-env "Firebase Cloud Functions 환경 구성과 Secret"
