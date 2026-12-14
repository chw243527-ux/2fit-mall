/*
 * Toss 교환·반품 배송비 승인 및 반품 환불 handler 예제
 *
 * 이 파일은 현재 Functions에 바로 배포하는 코드가 아니라,
 * 기존 Firebase 저장소/인증 계층에 연결하기 위한 TypeScript 설계 예제입니다.
 * 실제 운영에서는 Firebase Secret Manager에서 TOSS_SECRET_KEY를 주입하고,
 * Repository 메서드를 Firestore Transaction으로 구현해야 합니다.
 */

// 예제 파일을 독립적으로 읽을 수 있게 한 최소 Node 전역 타입입니다.
// 실제 프로젝트에서는 @types/node를 devDependency로 추가하세요.
declare const process: {env: Record<string, string | undefined>};
declare const Buffer: {
  from(value: string): {toString(encoding: string): string};
};

type ExchangeType = 'exchange' | 'return';
type ShippingPaymentStatus =
  | 'unpaid'
  | 'processing'
  | 'paid'
  | 'not_required'
  | 'failed';
type RefundStatus =
  | 'not_started'
  | 'processing'
  | 'completed'
  | 'partial_completed'
  | 'no_refund'
  | 'failed'
  | 'manual_review'
  | 'not_applicable';

type Json = Record<string, unknown>;

type HttpRequest = {
  method?: string;
  body?: Json;
  user?: { uid: string; admin?: boolean };
};

type HttpResponse = {
  status(code: number): HttpResponse;
  json(body: Json): void;
};

type ExchangeRequest = {
  requestId: string;
  orderId: string;
  userId: string;
  type: ExchangeType;
  status: string;
  shippingFee: number;
  shippingPaymentStatus: ShippingPaymentStatus;
  shippingPaymentIntentId?: string | null;
  refundAmount: number;
  refundShippingFee: number;
  refundStatus: RefundStatus;
  paymentKey?: string | null;
  updatedAt?: Date;
};

type ShippingIntent = {
  intentId: string;
  requestId: string;
  userId: string;
  tossOrderId: string;
  amount: number;
  status: 'pending' | 'approving' | 'confirmed' | 'recovery_required' | 'failed';
  paymentKey?: string | null;
  idempotencyKey: string;
  expiresAt: Date;
};

type Operation = {
  operationId: string;
  requestId: string;
  kind: 'shipping_confirm' | 'refund';
  fingerprint: string;
  idempotencyKey: string;
  status: 'started' | 'succeeded' | 'recovery_required' | 'manual_review';
  leaseUntil?: Date;
  result?: Json;
};

type ClaimResult =
  | { kind: 'claimed'; operation: Operation }
  | { kind: 'already_succeeded'; result: Json }
  | { kind: 'processing' };

interface ExchangeRepository {
  getRequest(requestId: string): Promise<ExchangeRequest | null>;
  getShippingIntent(intentId: string): Promise<ShippingIntent | null>;
  createOrReuseShippingIntent(input: {
    request: ExchangeRequest;
    amount: number;
  }): Promise<ShippingIntent>;
  claimOperation(input: {
    requestId: string;
    kind: Operation['kind'];
    fingerprint: string;
    idempotencyKey: string;
  }): Promise<ClaimResult>;
  markShippingApproving(intentId: string, paymentKey: string): Promise<void>;
  markShippingFailed(intentId: string, code: string): Promise<void>;
  markShippingConfirmed(input: {
    intentId: string;
    paymentKey: string;
    method?: string;
  }): Promise<void>;
  markOperationRecovery(operationId: string, reason: string): Promise<void>;
  markOperationSucceeded(operationId: string, result: Json): Promise<void>;
  markOperationManualReview(operationId: string, reason: string): Promise<void>;
  markRefundProcessing(requestId: string, operationId: string): Promise<void>;
  markRefundResult(input: {
    requestId: string;
    operationId: string;
    status: RefundStatus;
    amount: number;
    transactionKey?: string;
  }): Promise<void>;
}

interface TossClient {
  confirm(input: {
    paymentKey: string;
    orderId: string;
    amount: number;
    idempotencyKey: string;
  }): Promise<TossPayment>;
  getPayment(paymentKey: string): Promise<TossPayment>;
  cancel(input: {
    paymentKey: string;
    cancelAmount?: number;
    cancelReason: string;
    idempotencyKey: string;
  }): Promise<TossPayment>;
}

type TossCancel = {
  transactionKey?: string;
  cancelAmount?: number;
  cancelReason?: string;
};

type TossPayment = {
  status?: string;
  orderId?: string;
  totalAmount?: number;
  paymentKey?: string;
  method?: string;
  cancels?: TossCancel[];
};

class TossHttpError extends Error {
  constructor(
    public readonly statusCode: number,
    public readonly tossCode: string,
    message = 'Toss API request failed',
  ) {
    super(message);
    this.name = 'TossHttpError';
  }
}

class TossUnknownOutcomeError extends Error {
  constructor(public readonly operationId: string, message = 'Toss result is unknown') {
    super(message);
    this.name = 'TossUnknownOutcomeError';
  }
}

const TOSS_API = 'https://api.tosspayments.com/v1';
const REQUEST_TIMEOUT_MS = 8_000;
const MIN_AMOUNT = 100;

function requireSecret(): string {
  const secret = process.env.TOSS_SECRET_KEY;
  if (!secret) throw new Error('TOSS_SECRET_KEY is not configured');
  return secret;
}

function tossHeaders(idempotencyKey?: string): Record<string, string> {
  const secret = requireSecret();
  const headers: Record<string, string> = {
    Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}`,
    'Content-Type': 'application/json',
  };
  if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
  return headers;
}

async function fetchJson<T>(
  url: string,
  init: RequestInit,
  operationId: string,
): Promise<T> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
  try {
    const response = await fetch(url, {...init, signal: controller.signal});
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      const error = body as {code?: string; message?: string};
      throw new TossHttpError(
        response.status,
        String(error.code || 'TOSS_HTTP_ERROR'),
        String(error.message || 'Toss API request failed'),
      );
    }
    return body as T;
  } catch (error) {
    if (error instanceof TossHttpError) throw error;
    // 응답을 받지 못한 오류는 결제 미실패와 구분해야 한다.
    throw new TossUnknownOutcomeError(operationId);
  } finally {
    clearTimeout(timer);
  }
}

function createTossClient(): TossClient {
  return {
    confirm: (input) => fetchJson<TossPayment>(
      `${TOSS_API}/payments/confirm`,
      {
        method: 'POST',
        headers: tossHeaders(input.idempotencyKey),
        body: JSON.stringify({
          paymentKey: input.paymentKey,
          orderId: input.orderId,
          amount: input.amount,
        }),
      },
      input.idempotencyKey,
    ),
    getPayment: (paymentKey) => fetchJson<TossPayment>(
      `${TOSS_API}/payments/${encodeURIComponent(paymentKey)}`,
      {method: 'GET', headers: tossHeaders()},
      `lookup-${paymentKey}`,
    ),
    cancel: (input) => fetchJson<TossPayment>(
      `${TOSS_API}/payments/${encodeURIComponent(input.paymentKey)}/cancel`,
      {
        method: 'POST',
        headers: tossHeaders(input.idempotencyKey),
        body: JSON.stringify({
          cancelReason: input.cancelReason,
          ...(input.cancelAmount !== undefined
            ? {cancelAmount: input.cancelAmount}
            : {}),
        }),
      },
      input.idempotencyKey,
    ),
  };
}

function jsonFingerprint(value: Json): string {
  // 운영에서는 stable stringify + SHA-256을 사용한다.
  return JSON.stringify(value, Object.keys(value).sort());
}

function isValidAmount(value: unknown): value is number {
  return typeof value === 'number'
    && Number.isSafeInteger(value)
    && value >= MIN_AMOUNT;
}

function sendMethodNotAllowed(res: HttpResponse): void {
  res.status(405).json({error: 'Method Not Allowed'});
}

function requireUser(req: HttpRequest, res: HttpResponse): string | null {
  if (!req.user?.uid) {
    res.status(401).json({error: 'Authentication required'});
    return null;
  }
  return req.user.uid;
}

function requireAdmin(req: HttpRequest, res: HttpResponse): boolean {
  if (req.user?.admin !== true) {
    res.status(403).json({error: 'Administrator permission required'});
    return false;
  }
  return true;
}

/** 고객 귀책 배송비 결제 intent 생성 */
export async function prepareExchangeShippingPayment(
  req: HttpRequest,
  res: HttpResponse,
  repo: ExchangeRepository,
): Promise<void> {
  if (req.method !== 'POST') return sendMethodNotAllowed(res);
  const uid = requireUser(req, res);
  if (!uid) return;

  const requestId = String(req.body?.requestId || '').trim();
  const request = await repo.getRequest(requestId);
  if (!request || request.userId !== uid) {
    res.status(403).json({error: 'Exchange request is unavailable'});
    return;
  }
  if (request.status !== 'pending_payment') {
    res.status(409).json({error: 'This request does not require shipping payment'});
    return;
  }
  if (!isValidAmount(request.shippingFee)) {
    res.status(400).json({error: 'Shipping fee is invalid'});
    return;
  }

  // 금액은 req.body가 아니라 request에 저장된 서버 계산값만 사용한다.
  const intent = await repo.createOrReuseShippingIntent({
    request,
    amount: request.shippingFee,
  });
  res.status(200).json({
    success: true,
    requestId,
    intentId: intent.intentId,
    tossOrderId: intent.tossOrderId,
    amount: intent.amount,
    expiresAt: intent.expiresAt.toISOString(),
  });
}

/** Toss 배송비 결제 승인 */
export async function confirmExchangeShippingPayment(
  req: HttpRequest,
  res: HttpResponse,
  repo: ExchangeRepository,
  toss: TossClient = createTossClient(),
): Promise<void> {
  if (req.method !== 'POST') return sendMethodNotAllowed(res);
  const uid = requireUser(req, res);
  if (!uid) return;

  const requestId = String(req.body?.requestId || '').trim();
  const intentId = String(req.body?.intentId || '').trim();
  const paymentKey = String(req.body?.paymentKey || '').trim();
  const intent = await repo.getShippingIntent(intentId);
  if (!intent || intent.requestId !== requestId || intent.userId !== uid) {
    res.status(403).json({error: 'Payment intent is unavailable'});
    return;
  }
  if (!paymentKey || intent.amount !== Number(req.body?.amount)) {
    res.status(400).json({error: 'Payment amount does not match the intent'});
    return;
  }
  if (intent.status === 'confirmed') {
    if (intent.paymentKey !== paymentKey) {
      res.status(409).json({error: 'Payment key does not match the intent'});
      return;
    }
    res.status(200).json({success: true, status: 'confirmed'});
    return;
  }

  const operationId = `exchange-confirm-${intent.intentId}`;
  const fingerprint = jsonFingerprint({
    operationId,
    paymentKey,
    orderId: intent.tossOrderId,
    amount: intent.amount,
  });
  const claimed = await repo.claimOperation({
    requestId,
    kind: 'shipping_confirm',
    fingerprint,
    idempotencyKey: intent.idempotencyKey,
  });
  if (claimed.kind === 'already_succeeded') {
    res.status(200).json(claimed.result);
    return;
  }
  if (claimed.kind === 'processing') {
    res.status(202).json({success: false, status: 'checking'});
    return;
  }

  await repo.markShippingApproving(intent.intentId, paymentKey);
  try {
    const payment = await toss.confirm({
      paymentKey,
      orderId: intent.tossOrderId,
      amount: intent.amount,
      idempotencyKey: claimed.operation.idempotencyKey,
    });
    if (
      payment.status !== 'DONE' ||
      payment.orderId !== intent.tossOrderId ||
      Number(payment.totalAmount) !== intent.amount
    ) {
      throw new TossHttpError(400, 'PAYMENT_RESULT_MISMATCH');
    }
    await repo.markShippingConfirmed({
      intentId: intent.intentId,
      paymentKey,
      method: payment.method,
    });
    const result = {success: true, status: 'confirmed'};
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    res.status(200).json(result);
  } catch (error) {
    if (error instanceof TossUnknownOutcomeError) {
      await repo.markOperationRecovery(claimed.operation.operationId, 'toss-outcome-unknown');
      res.status(202).json({success: false, status: 'checking'});
      return;
    }
    const code = error instanceof TossHttpError ? error.tossCode : 'CONFIRM_FAILED';
    await repo.markShippingFailed(intent.intentId, code);
    res.status(400).json({success: false, status: 'failed', code});
  }
}

/** 서버 계산 환불액으로 반품을 환불 */
export async function refundExchangeReturn(
  req: HttpRequest,
  res: HttpResponse,
  repo: ExchangeRepository,
  toss: TossClient = createTossClient(),
): Promise<void> {
  if (req.method !== 'POST') return sendMethodNotAllowed(res);
  if (!requireAdmin(req, res)) return;

  const requestId = String(req.body?.requestId || '').trim();
  const request = await repo.getRequest(requestId);
  if (!request || request.type !== 'return' || !request.paymentKey) {
    res.status(409).json({error: 'Refund is not available for this request'});
    return;
  }
  const operationId = `exchange-refund-${requestId}`;
  const fingerprint = jsonFingerprint({
    operationId,
    paymentKey: request.paymentKey,
    cancelAmount: request.refundAmount,
  });
  const claimed = await repo.claimOperation({
    requestId,
    kind: 'refund',
    fingerprint,
    idempotencyKey: operationId,
  });
  if (claimed.kind === 'already_succeeded') {
    res.status(200).json(claimed.result);
    return;
  }
  if (claimed.kind === 'processing') {
    res.status(202).json({success: false, status: 'checking'});
    return;
  }

  if (!isValidAmount(request.refundAmount)) {
    const result = {success: true, status: 'no_refund', amount: 0};
    await repo.markRefundResult({
      requestId,
      operationId: claimed.operation.operationId,
      status: 'no_refund',
      amount: 0,
    });
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    res.status(200).json(result);
    return;
  }

  await repo.markRefundProcessing(requestId, claimed.operation.operationId);
  try {
    const payment = await toss.cancel({
      paymentKey: request.paymentKey,
      cancelAmount: request.refundAmount,
      cancelReason: String(req.body?.reason || '교환·반품 환불').slice(0, 100),
      idempotencyKey: claimed.operation.idempotencyKey,
    });
    const cancel = payment.cancels?.at(-1);
    if (!cancel?.transactionKey || Number(cancel.cancelAmount) !== request.refundAmount) {
      throw new TossHttpError(409, 'REFUND_RESULT_MISMATCH');
    }
    await repo.markRefundResult({
      requestId,
      operationId: claimed.operation.operationId,
      status: 'completed',
      amount: request.refundAmount,
      transactionKey: cancel.transactionKey,
    });
    const result = {
      success: true,
      status: 'completed',
      amount: request.refundAmount,
    };
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    res.status(200).json(result);
  } catch (error) {
    if (error instanceof TossUnknownOutcomeError) {
      await repo.markOperationRecovery(claimed.operation.operationId, 'refund-outcome-unknown');
      res.status(202).json({success: false, status: 'checking'});
      return;
    }
    const code = error instanceof TossHttpError ? error.tossCode : 'REFUND_FAILED';
    await repo.markOperationManualReview(claimed.operation.operationId, code);
    res.status(409).json({success: false, status: 'manual_review', code});
  }
}

/*
 * Scheduler 재조정 핵심 예시:
 *
 * 1. recovery_required operation을 조회한다.
 * 2. POST를 바로 반복하지 않고 toss.getPayment(paymentKey)를 호출한다.
 * 3. 승인 결과가 DONE이고 orderId/amount가 일치하면 내부 상태만 확정한다.
 * 4. 환불은 cancels 배열의 transactionKey와 누적 금액을 먼저 대조한다.
 * 5. 조회도 timeout이면 operation을 유지하고 다음 주기에 다시 실행한다.
 * 6. 금액 불일치나 다른 취소 내역이면 manual_review로 격리한다.
 */
