# Toss 교환·반품 결제 승인·환불 endpoint 설계

## 설계 결론

교환·반품 배송비 결제와 원주문 환불은 별도 결제 흐름으로 분리한다. 고객이 결제하는 배송비는 `exchange_payment_intents`에 기록하고, 반품 시 원주문 결제의 환불은 `exchange_requests`에 연결된 환불 작업으로 기록한다.

모든 금액은 서버가 주문 원본과 `exchange_shipping_policy.js`에서 다시 계산한다. 클라이언트가 보내는 `amount`, `shippingFee`, `refundAmount`, `sellerFault`, `shippingRegion`은 신뢰하지 않는다.

실제 Toss 호출 전후의 Firestore 상태를 멱등적으로 관리한다. Toss 승인·취소가 성공했지만 Firestore 후처리가 실패하면 `recovery_required` 또는 `refund_pending` 상태로 남기고 Scheduler가 재조정한다.

## 현재 코드와 연결할 지점

현재 Functions에는 일반 주문용 `createSecureOrder`, `confirmSecurePayment`, `cancelSecurePayment`가 있다. 이 함수들은 다음 패턴을 제공한다.

- Firebase ID 토큰으로 로그인 사용자 확인
- `payment_intents`에 서버 계산 금액 저장
- Toss 승인 전 `orderId`와 금액 대조
- `TOSS_SECRET_KEY` Secret Manager 사용
- Toss 승인 후 Firestore Transaction으로 주문 확정
- Toss 결과와 내부 상태가 어긋난 경우 reconciliation 대상 표시

교환·반품 전용 구현은 기존 `payment_intents`를 재사용하지 않는다. 일반 주문 intent와 배송비 intent가 섞이면 주문 확정 로직과 환불 정산을 잘못 연결할 수 있기 때문이다.

## endpoint 목록

| Endpoint | 인증 | 목적 | 외부 Toss 호출 |
| --- | --- | --- | --- |
| `prepareExchangeReturnShippingPayment` | 로그인 사용자 | 고객 귀책 배송비 결제 intent 생성 또는 재사용 | 없음 |
| `confirmExchangeReturnShippingPayment` | 로그인 사용자 | Toss 배송비 결제 승인 및 요청 상태 갱신 | `/v1/payments/confirm` |
| `refundExchangeReturn` | 관리자 또는 내부 서버 | 반품 환불액을 원주문 결제에서 환불 | `/v1/payments/{paymentKey}/cancel` |
| `completeExchangeReturnRequest` | 관리자 또는 내부 서버 | 환불·배송비 정산 확인 후 교환·반품 완료 | 없음 |
| `reconcileExchangeReturnPayments` | Scheduler | 승인·환불 후처리 실패 재조정 | Toss 조회 및 필요 시 상태 동기화 |

`completeExchangeReturnRequest`는 Toss를 직접 호출하지 않는다. 배송비 결제와 반품 환불이 완료된 사실을 확인하고 최종 상태만 기록한다. 환불이 필요한 반품은 반드시 `refundExchangeReturn`을 먼저 통과해야 한다.

## 상태 모델

### 교환·반품 요청 상태

```text
pending
  └─ customer fault ─> pending_payment
pending_payment ─> payment_processing ─> payment_paid
payment_processing ─> payment_failed
payment_failed ─> pending_payment
payment_paid ─> approved ─> processing
pending ─> processing
processing ─> refund_pending       # 반품 환불 시작
refund_pending ─> refunded         # 원주문 환불 완료
processing ─> completed             # 교환 또는 무료 반품 완료
refunded ─> completed               # 반품 환불 후 완료
```

상태 전이는 서버 helper에서만 허용한다. `completed`로의 전이는 아래 조건을 모두 만족해야 한다.

- `shippingPaymentStatus`가 `paid` 또는 `not_required`
- 교환이면 `refundStatus`가 `not_required` 또는 `completed`
- 반품이면 `refundStatus`가 `completed` 또는 명시적인 `no_refund`
- 현재 요청이 terminal 상태가 아님

### 배송비 결제 intent 상태

```text
pending
  └─ confirm 호출 ─> approving
approving ─> confirmed
approving ─> pending       # Toss가 거절한 경우
approving ─> recovery_required  # Toss 승인 후 내부 확정 실패
confirmed ─> refunded     # 배송비 자체 환불이 필요한 정책을 추가할 때만 사용
```

`approving` 상태에서 같은 요청이 다시 들어오면 새 Toss 승인 요청을 만들지 않는다. 먼저 intent와 Toss 결제 조회 결과를 확인한다.

### 반품 환불 작업 상태

```text
not_started ─> processing
processing ─> completed
processing ─> partial_completed
processing ─> refund_pending
processing ─> failed
refund_pending ─> completed
refund_pending ─> manual_review
```

`partial_completed`는 서버가 계산한 환불액과 Toss의 누적 취소액이 달라 추가 처리가 필요한 상태다. 이 상태를 일반적인 `completed`로 표시하지 않는다.

## Firestore 데이터 모델

### `exchange_requests/{requestId}`

기존 신청 문서에 다음 서버 필드를 추가한다.

```js
{
  requestId: string,
  orderId: string,
  userId: string,
  type: 'exchange' | 'return',
  isSellerFault: boolean,

  shippingFee: number,
  shippingRegion: 'standard' | 'jeju_remote',
  shippingFeePayer: 'customer' | 'seller',
  shippingPaymentStatus: 'unpaid' | 'processing' | 'paid' | 'not_required' | 'failed',
  shippingPaymentIntentId: string | null,
  shippingPaymentKey: string | null,
  shippingPaymentOrderId: string | null,

  refundAmount: number,
  refundShippingFee: number,
  refundStatus: 'not_started' | 'processing' | 'completed' | 'partial_completed' | 'no_refund' | 'failed' | 'manual_review' | 'not_applicable',
  refundOperationId: string | null,
  refundPaymentKey: string | null,
  refundCompletedAmount: number,

  status: string,
  stateVersion: number,
  updatedAt: timestamp,
  completedAt: timestamp | null
}
```

`shippingFee`, `refundAmount`, `refundShippingFee`, 귀책 및 지역은 고객 요청마다 다시 계산하고 저장한다. 관리자 화면이나 클라이언트가 이 필드를 직접 수정하지 못하도록 Rules와 endpoint 모두에서 보호한다.

### `exchange_payment_intents/{intentId}`

```js
{
  intentId: string,
  requestId: string,
  userId: string,
  orderId: string,
  tossOrderId: string,
  amount: number,
  status: 'pending' | 'approving' | 'confirmed' | 'recovery_required' | 'expired' | 'failed',
  paymentKey: string | null,
  tossMethod: string | null,
  attempt: number,
  idempotencyKey: string,
  expiresAt: timestamp,
  createdAt: timestamp,
  updatedAt: timestamp
}
```

문서 ID는 랜덤 ID를 사용하고, Toss에 보내는 `tossOrderId`는 `EXR-{requestId}-{attempt}` 형식으로 생성한다. Toss `orderId` 제약인 6~64자와 허용 문자 규칙을 만족하는지 서버에서 검사한다.

### `payment_operations/{operationId}`

승인·환불 외부 호출의 감사와 재조정을 위해 다음 문서를 선택적으로 둔다.

```js
{
  operationId: string,
  kind: 'exchange_shipping_confirm' | 'exchange_return_refund',
  requestId: string,
  userId: string,
  tossPaymentKey: string | null,
  tossOrderId: string | null,
  requestedAmount: number,
  idempotencyKey: string,
  status: 'started' | 'succeeded' | 'failed' | 'recovery_required',
  tossCode: string | null,
  createdAt: timestamp,
  updatedAt: timestamp
}
```

결제수단 원문, 카드번호, 시크릿 키, Toss 응답 전체를 저장하지 않는다. 오류 로그에도 `paymentKey`, 주문자 개인정보, 응답 body 전체를 남기지 않는다.

## endpoint별 계약

### 1. `prepareExchangeReturnShippingPayment`

#### 요청

```json
{
  "requestId": "exchange-request-document-id"
}
```

#### 서버 검증

1. 로그인 사용자와 신청 문서의 `userId`가 일치하는지 확인한다.
2. 신청 상태가 `pending_payment`인지 확인한다.
3. 주문 문서의 소유권과 교환·반품 가능 기간을 다시 확인한다.
4. 신청 문서의 사유와 주문 주소로 `sellerFault`, 지역, 배송비를 다시 계산한다.
5. 계산된 배송비와 신청 문서의 서버 snapshot이 다르면 신청 문서를 갱신하고 클라이언트 금액은 버린다.
6. 금액이 100원 이상인 정수인지 확인한다.
7. 살아 있는 `pending` 또는 `approving` intent가 있으면 같은 intent를 반환한다.
8. 실패한 intent만 새 `attempt`와 새 `tossOrderId`로 재생성한다.

#### 응답

```json
{
  "success": true,
  "requestId": "...",
  "intentId": "...",
  "tossOrderId": "EXR-...",
  "orderName": "교환 배송비",
  "amount": 5000,
  "expiresAt": "..."
}
```

응답 금액은 화면 표시용이다. 승인 endpoint는 이 응답을 신뢰하지 않고 Firestore intent를 다시 읽는다.

### 2. `confirmExchangeReturnShippingPayment`

#### 요청

```json
{
  "requestId": "...",
  "intentId": "...",
  "paymentKey": "...",
  "tossOrderId": "...",
  "amount": 5000
}
```

#### 서버 처리 순서

1. 로그인 사용자와 intent의 `userId`를 비교한다.
2. `requestId`, `intentId`, `tossOrderId`, `paymentKey` 형식과 소유권을 검증한다.
3. Firestore intent의 `amount`와 요청 금액을 비교한다.
4. 신청 문서에서 계산된 배송비와 intent 금액을 비교한다.
5. 이미 `confirmed`면 저장된 `paymentKey`와 금액이 같은 경우에만 성공을 반환한다.
6. intent를 Transaction으로 `approving`으로 바꾸고 `paymentKey`를 저장한다.
7. Toss `/v1/payments/confirm`을 호출한다.
8. 헤더에 `Idempotency-Key: exchange-confirm-{intentId}`를 넣는다.
9. Toss 응답의 `orderId`, `totalAmount`, 성공 상태를 검증한다.
10. Transaction으로 intent를 `confirmed`, 신청을 `payment_paid`로 바꾼다.
11. Toss 승인 후 Transaction이 실패하면 `recovery_required`를 기록하고 202를 반환한다.

#### 승인 실패 처리

- `PAY_PROCESS_CANCELED`, `PAY_PROCESS_ABORTED`: 결제 실패로 기록하고 같은 intent의 재시도를 허용한다.
- `INVALID_REJECT_CARD`, `EXCEEDS_TRANSFER_AMOUNT_MAXIMUM`: 사용자에게 재시도 안내를 표시하되 원문 오류는 노출하지 않는다.
- `IDEMPOTENT_REQUEST_PROCESSING`: 같은 Idempotency-Key로 결과 조회를 재시도한다.
- 네트워크 timeout: 승인 실패로 단정하지 않고 `approving`을 유지하거나 Toss 결제 조회 대상에 넣는다.
- Toss 승인 성공 후 내부 오류: `recovery_required`로 남기며 결제 실패 화면을 표시하지 않는다.

### 3. `refundExchangeReturn`

관리자 UI가 금액을 받아 직접 환불하지 않는다. 요청 ID만 받아 서버가 원주문과 신청 원본으로 환불액을 계산한다.

#### 요청

```json
{
  "requestId": "...",
  "reason": "고객 귀책 반품 환불"
}
```

#### 서버 검증

1. 관리자 Custom Claim 또는 내부 호출 서명을 확인한다.
2. 신청 유형이 `return`인지 확인한다.
3. 배송비 결제 상태가 고객 귀책이면 `paid`인지 확인한다.
4. 원주문에 유효한 `paymentKey`가 있는지 확인한다.
5. 주문 금액과 서버 계산 환불액을 다시 계산한다.
6. 기존 Toss 취소 내역을 조회해 이미 환불된 금액을 계산한다.
7. 남은 취소 가능 금액이 서버 계산 환불액과 일치하는지 확인한다.
8. 0원 환불이면 Toss 호출 없이 `refundStatus: no_refund`로 기록한다.
9. 이미 `completed` 또는 같은 operation이 성공했으면 같은 성공 응답을 반환한다.
10. Transaction으로 `refundStatus: processing`과 operation을 기록한다.
11. Toss 취소 API를 호출한다.
12. `cancelReason`과 필요한 경우 `cancelAmount`만 전송한다.
13. `Idempotency-Key: exchange-refund-{requestId}-{operationId}`를 사용한다.
14. 응답의 `cancels` 누적 금액과 transaction key를 검증한다.
15. Transaction으로 `refundStatus: completed`, `status: refunded`를 기록한다.

#### 환불 금액 규칙

- 일반 고객 귀책: 서버 계산 반품 환불액 = 원주문 결제액 - 5,000원
- 제주·도서산간 고객 귀책: 서버 계산 반품 환불액 = 원주문 결제액 - 6,000원
- 회사 귀책: 배송비 차감 없이 원주문 결제액 전액 환불
- 환불액이 0원이면 Toss에 0원 취소를 보내지 않고 `no_refund`로 남긴다.
- 환불액이 이미 일부 환불된 금액과 중복되면 `manual_review`로 중단한다.

기존 `cancelSecurePayment`에도 Toss 취소 요청의 `Idempotency-Key`를 추가해야 한다. 현재 설계에서는 교환·반품 환불 endpoint를 먼저 별도로 구현한 뒤 일반 주문 취소 endpoint에도 같은 호출 helper를 적용한다.

### 4. `completeExchangeReturnRequest`

#### 요청

```json
{
  "requestId": "...",
  "adminNote": "검수 및 처리를 완료했습니다."
}
```

#### 허용 조건

- 교환: `shippingPaymentStatus`가 `paid` 또는 `not_required`이고, 실제 처리 상태가 `processing` 이상
- 반품: `refundStatus`가 `completed` 또는 `no_refund`
- 요청이 이미 `completed`이면 멱등 성공
- `adminNote`는 길이 제한을 적용하고 결제정보를 포함하지 않도록 한다.

완료 endpoint는 클라이언트 Firestore `update`를 대체한다. 관리자 화면에서 직접 `status: completed`를 쓰는 경로는 제거한다.

## 인증과 권한

- 고객 endpoint는 Firebase ID token을 검증한다.
- 고객은 자신의 `exchange_requests`만 조회하고 자신의 request ID만 처리할 수 있다.
- 관리자 endpoint는 `admin: true` Custom Claim을 확인한다.
- 관리자 이메일이나 users 문서의 `isAdmin` 필드를 권한 근거로 사용하지 않는다.
- Toss Secret Key는 `defineSecret('TOSS_SECRET_KEY')`로만 읽는다.
- 클라이언트는 `paymentKey`를 전달할 수 있지만 승인 권한을 갖지 않는다.
- 클라이언트가 전달한 금액은 화면 표시용으로만 취급한다.
- Firestore Rules는 고객의 `exchange_requests` 생성·정산 필드 변경을 계속 차단한다.

## 멱등성·동시성 규칙

Toss 외부 호출과 Firestore 상태 갱신 사이에는 네트워크 단절이 발생할 수 있다. 따라서 다음 규칙을 고정한다.

- 배송비 승인 멱등키는 intent ID 기반으로 고정한다.
- 환불 멱등키는 request ID와 환불 operation ID 기반으로 고정한다.
- 동일 operation에서 요청 금액이 달라지면 409로 거절한다.
- `approving` 또는 `processing` 상태의 문서는 Transaction에서 lease 또는 `startedAt`을 확인한다.
- lease 만료 전에는 두 번째 외부 호출을 만들지 않는다.
- Toss 응답을 받지 못한 경우 새 Idempotency-Key를 만들어 즉시 재시도하지 않는다.
- `IDEMPOTENT_REQUEST_PROCESSING`은 같은 키로 결과를 확인한다.
- 15일이 지난 Toss 멱등키는 재조정 시 새 키를 사용하되, 먼저 Toss 결제 조회로 실제 결과를 확인한다.

### 외부 작업 fingerprint

Firestore의 operation 문서에는 외부 요청을 재현할 수 있는 fingerprint를 저장한다.

```js
fingerprint = sha256(JSON.stringify({
  method: 'POST',
  path: '/v1/payments/confirm',
  paymentKey,
  orderId: tossOrderId,
  amount,
}));
```

환불 fingerprint에는 `paymentKey`, `cancelAmount`, `cancelReason`의 정규화된 값이 들어간다. 같은 operation ID로 들어온 요청의 fingerprint가 달라지면 Toss를 호출하지 않고 `409 OPERATION_PAYLOAD_MISMATCH`를 반환한다. 금액만 바꾼 재시도를 허용하면 하나의 멱등키가 서로 다른 결제를 의미하게 되므로 반드시 차단한다.

### 두 단계 멱등성 잠금

멱등성은 애플리케이션과 Toss 양쪽에서 보장한다.

1. Firestore Transaction으로 operation 문서를 `started`로 선점한다.
2. 이미 `succeeded`인 operation은 저장된 결과를 그대로 반환한다.
3. `started`인데 `leaseUntil`이 지나지 않았으면 중복 외부 호출을 만들지 않고 `202 PROCESSING`을 반환한다.
4. `leaseUntil`이 지났으면 Toss 조회로 실제 결과를 확인한 뒤에만 같은 operation을 복구한다.
5. Toss 호출에는 operation에 저장된 동일한 `Idempotency-Key`를 사용한다.

예시 상태 선점 로직은 다음과 같다.

```js
await db.runTransaction(async (tx) => {
  const snap = await tx.get(operationRef);
  const current = snap.data() || {};

  if (current.status === 'succeeded') return {kind: 'already_succeeded'};
  if (current.fingerprint !== fingerprint) throw conflict('OPERATION_PAYLOAD_MISMATCH');
  if (current.status === 'started' && current.leaseUntil > now) {
    return {kind: 'processing'};
  }

  tx.set(operationRef, {
    status: 'started',
    leaseUntil: new Date(now + LEASE_MS),
    attempt: Number(current.attempt || 0) + 1,
    updatedAt: FieldValue.serverTimestamp(),
  }, {merge: true});
  return {kind: 'claimed'};
});
```

Transaction 결과가 `processing`이면 HTTP 202를 반환한다. 클라이언트는 결제 실패로 화면을 전환하지 않고 신청내역을 다시 조회한다.

### Toss 멱등키 규칙

멱등키는 요청마다 새로 생성하지 않고 operation 생성 시 한 번만 만든다. 다음 형식을 사용한다.

```text
exr-confirm-{requestId}-{operationId}
exr-refund-{requestId}-{operationId}
```

실제 값은 허용 문자와 300자 이하 길이를 검사한다. operation ID는 충분히 예측하기 어려운 랜덤 ID로 만든다. request ID만 단독으로 키로 쓰면 재환불 작업과 최초 환불 작업이 충돌할 수 있다.

Toss의 멱등키는 최초 요청일부터 15일 동안 유효하다. 같은 API 주소·HTTP method·API key 조합에서 같은 키를 재사용한다. Toss가 `IDEMPOTENT_REQUEST_PROCESSING`을 반환하면 키를 바꾸지 않고 짧은 지연 후 같은 키로 결과를 확인한다. Toss가 오류를 반환했다는 이유만으로 키를 바꿔 즉시 재전송하지 않는다.

## 네트워크 타임아웃 예외 처리

### 타임아웃을 결제 실패로 취급하지 않는 이유

서버가 timeout을 받은 시점에는 Toss가 요청을 받지 못했는지, 결제를 승인했지만 응답만 유실됐는지 구분할 수 없다. 따라서 승인·환불 모두 timeout을 `unknown outcome`으로 기록한다.

### 타임아웃 분류

HTTP helper는 다음 오류를 `network-unknown`으로 정규화한다.

- DNS, TCP, TLS 연결 실패
- `AbortError` 또는 요청 전체 timeout
- headers timeout
- response body 읽기 timeout
- 연결이 끊겨 HTTP status와 body를 받지 못한 경우

HTTP 응답을 받은 경우에는 network timeout으로 분류하지 않는다. `409 IDEMPOTENT_REQUEST_PROCESSING`, `429`, `5xx`도 응답을 받은 오류이므로 기존 operation과 멱등키를 유지한 채 처리한다.

### 승인 timeout 처리

승인 endpoint는 다음 순서로 처리한다.

1. operation을 `started`로 선점하고 `paymentKey`, `tossOrderId`, 금액 fingerprint를 저장한다.
2. Toss 승인 요청을 보낸다.
3. timeout이면 operation을 `recovery_required`, intent를 `approving`으로 기록한다.
4. 클라이언트에는 `202`와 `paymentStatus: checking`을 반환한다.
5. 즉시 새로운 승인 요청을 보내지 않는다.
6. Scheduler가 paymentKey 조회 API로 결제 상태를 확인한다.
7. Toss 결제 객체가 `DONE`이고 `orderId`·`totalAmount`가 일치하면 내부 주문과 intent를 Transaction으로 확정한다.
8. Toss에 결제 객체가 없거나 승인 실패 상태면 intent를 `pending` 또는 `payment_failed`로 되돌리고 재시도를 허용한다.
9. 조회도 timeout이면 `recovery_required`를 유지하고 다음 주기에 다시 조회한다.
10. 금액·주문번호·paymentKey 불일치면 자동 재시도하지 않고 `manual_review`로 격리한다.

권장 초기값은 연결·응답 전체 timeout 8초, operation lease 2분, 재조정 주기 5분이다. 실제 값은 샌드박스 지연시간과 Functions cold start 측정 후 조정한다.

### 환불 timeout 처리

환불은 승인보다 중복 취소 위험이 크므로 timeout 뒤에 POST를 바로 재전송하지 않는다.

1. operation을 `started`, request를 `refund_pending`으로 기록한다.
2. Toss 취소 API에 동일한 `Idempotency-Key`를 넣어 한 번 호출한다.
3. timeout이면 operation을 `recovery_required`로 바꾸고 `refund_pending`을 유지한다.
4. Scheduler가 `GET /v1/payments/{paymentKey}`로 `cancels` 배열을 조회한다.
5. 해당 operation의 `cancelAmount`와 일치하는 취소 내역이 있으면 환불 성공으로 확정한다.
6. 누적 취소액이 서버 계산액보다 적고 결제 상태가 취소 가능하면, 같은 operation과 같은 멱등키로 결과 확인을 먼저 시도한다.
7. 취소 내역이 없다는 조회 결과를 받은 경우에만 같은 operation의 POST 재시도를 검토한다.
8. 조회 timeout, 부분 취소 불일치, 이미 다른 사유로 취소된 내역이 있으면 `manual_review`로 남긴다.

Toss 취소 응답의 `cancels[].transactionKey`와 누적 취소액을 저장한다. `paymentStatus: refunded`만 보고 환불 성공으로 판단하지 않는다.

### HTTP 응답 계약

| 상황 | HTTP | 내부 상태 | 클라이언트 동작 |
| --- | ---: | --- | --- |
| 같은 operation 성공 재요청 | 200 | `succeeded` | 성공 화면 또는 완료 상태 표시 |
| 동일 operation 처리 중 | 202 | `started` | 신청내역 재조회 |
| Toss 승인·환불 결과 확인 중 | 202 | `recovery_required`/`refund_pending` | 실패로 표시하지 않음 |
| 사용자 취소·카드 거절 | 400 또는 409 | `failed` | 같은 intent 재시도 |
| 금액·소유권·fingerprint 불일치 | 403 또는 409 | 상태 변경 없음 또는 `manual_review` | 재시도 차단 |
| Toss 일시 오류가 확정된 경우 | 503 | `failed` 또는 `retryable` | 같은 operation 재요청 |

응답 body에는 `paymentKey`, Toss 원문 메시지, 인증 헤더를 포함하지 않는다. `recovery_required`일 때는 “결제 결과를 확인 중입니다”처럼 결과 미확정 상태를 표시한다.

## 실패 복구와 Scheduler

`reconcileExchangeReturnPayments`는 다음 문서를 주기적으로 조회한다.

- `exchange_payment_intents.status == recovery_required`
- `exchange_payment_intents.status == approving`이고 lease가 만료됨
- `exchange_requests.refundStatus == refund_pending`
- `payment_operations.status == recovery_required`

재조정은 다음 순서로 진행한다.

1. 원주문 또는 배송비 결제의 Toss payment 상태를 조회한다.
2. `paymentKey`, `orderId`, 누적 취소액을 내부 snapshot과 비교한다.
3. Toss 성공이면 내부 상태만 Transaction으로 확정한다.
4. Toss 미승인 또는 실패면 재시도 가능한 상태로 되돌린다.
5. 금액 불일치, 부분 취소 불일치, paymentKey 불일치는 `manual_review`로 중단한다.
6. 로그에는 request ID, operation ID, Toss 오류 code만 남긴다.

재조정 작업은 operation의 `attempt`, `lastCheckedAt`, `nextCheckAt`을 갱신한다. 재시도 간격은 1분, 5분, 15분, 30분처럼 증가시키고 최대 재시도 횟수 또는 최대 보류시간을 둔다. 최대 보류시간을 넘으면 자동 POST를 중단하고 관리자 확인 대상으로 바꾼다.

## Firestore Rules 변경 계획

현재 `exchange_requests`의 직접 생성 차단은 유지한다. 다음 조건을 추가한다.

- 고객의 `update`는 계속 거부한다.
- 관리자도 `completed` 전환 시 서버 정산 조건을 만족해야 한다.
- `shippingFee`, `refundAmount`, `refundShippingFee`, `shippingPaymentStatus`, `refundStatus`, `paymentKey`는 직접 임의 수정하지 못하게 한다.
- 완료 상태는 Cloud Function이 Admin SDK로만 기록한다.
- 새 `exchange_payment_intents`와 `payment_operations`는 클라이언트 읽기·쓰기를 기본 거부한다.

Rules만으로 Toss 응답의 진위를 검증할 수 없으므로 최종 정산은 endpoint와 Admin SDK 경로에서 처리한다.

## 테스트 설계

### 순수 단위 테스트

- 일반 지역 5,000원, 제주·도서산간 6,000원
- 회사 귀책 0원
- 클라이언트 금액이 서버 계산과 다를 때 거절
- 상태 전이 외 경로 거절
- 동일 operation의 동일 요청은 같은 결과 반환
- 동일 operation의 금액 변경은 거절
- 환불액 0원은 `no_refund`
- 부분 환불 누적액 불일치는 `manual_review`

### HTTP 함수 테스트

Toss 호출 helper를 mock한다.

- 승인 성공
- 승인 거절
- Toss timeout
- `IDEMPOTENT_REQUEST_PROCESSING`
- Toss 승인 후 Firestore Transaction 실패
- 다른 사용자 request ID 접근
- 만료된 intent
- paymentKey·orderId·amount 불일치
- 관리자 아닌 사용자의 환불 요청

### Emulator Rules 테스트

- 비로그인 사용자의 request 조회 실패
- 다른 사용자 request 조회 실패
- 고객의 request 직접 생성 실패
- 고객의 금액·귀책·환불 상태 수정 실패
- 정산 전 관리자 `completed` 변경 실패
- 정산 완료 조건을 갖춘 서버/Admin 경로만 완료 가능

### Toss Sandbox 테스트

Toss Sandbox에서 테스트 paymentKey를 발급해 다음을 검증한다.

1. 배송비 5,000원 승인
2. 같은 성공 URL 재호출
3. 결제 취소 후 재시도
4. 승인 테스트 오류 코드 재현
5. 원주문 부분 환불
6. 동일 환불 요청 재전송
7. Toss 취소 성공 후 내부 finalize 오류를 모의한 recovery

라이브 Secret과 운영 주문으로 이 테스트를 수행하지 않는다.

## 구현 순서

1. 공통 Toss HTTP helper를 추출한다.
   - Basic 인증
   - timeout
   - `Idempotency-Key`
   - 상태·code 정규화
   - 민감정보 제거 로그
2. `exchange_payment_intents`와 상태 helper를 구현한다.
3. `prepareExchangeReturnShippingPayment`를 구현한다.
4. `confirmExchangeReturnShippingPayment`와 mock HTTP 테스트를 구현한다.
5. `refundExchangeReturn`와 원주문 환불 reconciliation을 구현한다.
6. `completeExchangeReturnRequest`로 관리자 직접 Firestore update를 대체한다.
7. Flutter 고객 화면을 배송비 결제창 호출 흐름에 연결한다.
8. 관리자 화면을 endpoint 호출 방식으로 전환한다.
9. Rules와 Scheduler를 추가한다.
10. Sandbox 시나리오를 통과한 뒤 별도 승인 후 운영 배포한다.

## 배포 전 승인 기준

- Toss Secret Manager 값이 `fit-mall` 프로젝트에서 존재한다.
- 테스트 Secret과 라이브 Secret이 함수 환경별로 분리되어 있다.
- 모든 승인·환불 endpoint가 rate limit을 갖는다.
- 실제 금액 계산이 클라이언트 입력을 사용하지 않는다.
- HTTP 테스트와 Rules Emulator 테스트가 통과한다.
- Toss Sandbox에서 승인·부분 환불·중복 요청·실패 복구가 통과한다.
- 운영 데이터에 대한 dry-run reconciliation 결과가 비어 있거나 검토 완료 상태다.
- 운영 배포는 별도 사용자 승인 후 수행한다.

## 공식 참고 문서

- [Toss 결제 흐름 이해하기](https://docs.tosspayments.com/guides/v2/get-started/payment-flow)
- [Toss 결제 취소하기](https://docs.tosspayments.com/guides/v2/cancel-payment)
- [Toss 인증 및 Idempotency-Key](https://docs.tosspayments.com/reference/using-api/authorization)
- [Toss API 오류 코드](https://docs.tosspayments.com/reference/error-codes)
