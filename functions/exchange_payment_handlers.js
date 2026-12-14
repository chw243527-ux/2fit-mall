const TOSS_API = 'https://api.tosspayments.com/v1';
const REQUEST_TIMEOUT_MS = 8000;

class TossHttpError extends Error {
  constructor(statusCode, tossCode, message = 'Toss API request failed') {
    super(message);
    this.name = 'TossHttpError';
    this.statusCode = statusCode;
    this.tossCode = tossCode;
  }
}

class TossUnknownOutcomeError extends Error {
  constructor(operationId, message = 'Toss result is unknown') {
    super(message);
    this.name = 'TossUnknownOutcomeError';
    this.operationId = operationId;
  }
}

function requireUser(user) {
  const uid = String(user?.uid || '').trim();
  return uid || null;
}

function isValidAmount(value) {
  return Number.isSafeInteger(value) && value >= 100;
}

function fingerprint(value) {
  return JSON.stringify(value, Object.keys(value).sort());
}

function createTossClient({secretKey = process.env.TOSS_SECRET_KEY, fetchImpl = globalThis.fetch} = {}) {
  if (typeof fetchImpl !== 'function') throw new Error('fetch is unavailable');
  return {
    async confirm({paymentKey, orderId, amount, idempotencyKey}) {
      return requestJson(`${TOSS_API}/payments/confirm`, {
        method: 'POST',
        headers: tossHeaders(secretKey, idempotencyKey),
        body: JSON.stringify({paymentKey, orderId, amount}),
      }, idempotencyKey, fetchImpl);
    },
    async cancel({paymentKey, cancelAmount, cancelReason, idempotencyKey}) {
      return requestJson(`${TOSS_API}/payments/${encodeURIComponent(paymentKey)}/cancel`, {
        method: 'POST',
        headers: tossHeaders(secretKey, idempotencyKey),
        body: JSON.stringify({cancelAmount, cancelReason}),
      }, idempotencyKey, fetchImpl);
    },
  };
}

function tossHeaders(secretKey, idempotencyKey) {
  if (!secretKey) throw new Error('TOSS_SECRET_KEY is not configured');
  const headers = {
    Authorization: `Basic ${Buffer.from(`${secretKey}:`).toString('base64')}`,
    'Content-Type': 'application/json',
  };
  if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
  return headers;
}

async function requestJson(url, init, operationId, fetchImpl) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
  try {
    const response = await fetchImpl(url, {...init, signal: controller.signal});
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new TossHttpError(
        response.status,
        String(body.code || 'TOSS_HTTP_ERROR'),
        String(body.message || 'Toss API request failed'),
      );
    }
    return body;
  } catch (error) {
    if (error instanceof TossHttpError) throw error;
    throw new TossUnknownOutcomeError(operationId);
  } finally {
    clearTimeout(timer);
  }
}

async function prepareExchangeShippingPayment({body, user, repo, res}) {
  if (String(user?.uid || '') === '') return res.status(401).json({error: 'Authentication required'});
  const requestId = String(body?.requestId || '').trim();
  const request = await repo.getRequest(requestId);
  if (!request || request.userId !== user.uid) return res.status(403).json({error: 'Exchange request is unavailable'});
  if (request.status !== 'pending_payment') {
    return res.status(409).json({error: 'This request does not require shipping payment'});
  }
  if (!isValidAmount(Number(request.shippingFee))) return res.status(400).json({error: 'Shipping fee is invalid'});
  const intent = await repo.createOrReuseShippingIntent({request, amount: Number(request.shippingFee)});
  return res.status(200).json({
    success: true,
    requestId,
    intentId: intent.intentId,
    tossOrderId: intent.tossOrderId,
    amount: intent.amount,
    expiresAt: new Date(intent.expiresAt).toISOString(),
  });
}

async function confirmExchangeShippingPayment({body, user, repo, toss, res}) {
  if (String(user?.uid || '') === '') return res.status(401).json({error: 'Authentication required'});
  const requestId = String(body?.requestId || '').trim();
  const intentId = String(body?.intentId || '').trim();
  const paymentKey = String(body?.paymentKey || '').trim();
  const intent = await repo.getShippingIntent(intentId);
  if (!intent || intent.requestId !== requestId || intent.userId !== user.uid) {
    return res.status(403).json({error: 'Payment intent is unavailable'});
  }
  if (!paymentKey || intent.amount !== Number(body?.amount)) {
    return res.status(400).json({error: 'Payment amount does not match the intent'});
  }
  if (intent.status === 'confirmed') {
    if (intent.paymentKey !== paymentKey) return res.status(409).json({error: 'Payment key does not match the intent'});
    return res.status(200).json({success: true, status: 'confirmed'});
  }
  const operationId = `exchange-confirm-${intent.intentId}`;
  const claimed = await repo.claimOperation({
    requestId,
    kind: 'shipping_confirm',
    fingerprint: fingerprint({operationId, paymentKey, orderId: intent.tossOrderId, amount: intent.amount}),
    idempotencyKey: intent.idempotencyKey,
  });
  if (claimed.kind === 'already_succeeded') return res.status(200).json(claimed.result);
  if (claimed.kind === 'processing') return res.status(202).json({success: false, status: 'checking'});

  await repo.markShippingApproving(intent.intentId, paymentKey);
  try {
    const payment = await toss.confirm({
      paymentKey,
      orderId: intent.tossOrderId,
      amount: intent.amount,
      idempotencyKey: claimed.operation.idempotencyKey,
    });
    if (payment.status !== 'DONE' || payment.orderId !== intent.tossOrderId || Number(payment.totalAmount) !== intent.amount) {
      throw new TossHttpError(400, 'PAYMENT_RESULT_MISMATCH');
    }
    await repo.markShippingConfirmed({intentId: intent.intentId, paymentKey, method: payment.method});
    const result = {success: true, status: 'confirmed'};
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    return res.status(200).json(result);
  } catch (error) {
    if (error instanceof TossUnknownOutcomeError) {
      await repo.markOperationRecovery(claimed.operation.operationId, 'toss-outcome-unknown');
      return res.status(202).json({success: false, status: 'checking'});
    }
    const code = error instanceof TossHttpError ? error.tossCode : 'CONFIRM_FAILED';
    await repo.markShippingFailed(intent.intentId, code);
    return res.status(400).json({success: false, status: 'failed', code});
  }
}

async function refundExchangeReturn({body, user, repo, toss, res}) {
  if (user?.admin !== true) return res.status(403).json({error: 'Administrator permission required'});
  const requestId = String(body?.requestId || '').trim();
  const request = await repo.getRequest(requestId);
  if (!request || request.type !== 'return' || !request.paymentKey) {
    return res.status(409).json({error: 'Refund is not available for this request'});
  }
  const operationId = `exchange-refund-${requestId}`;
  const claimed = await repo.claimOperation({
    requestId,
    kind: 'refund',
    fingerprint: fingerprint({operationId, paymentKey: request.paymentKey, cancelAmount: request.refundAmount}),
    idempotencyKey: operationId,
  });
  if (claimed.kind === 'already_succeeded') {
    const stored = claimed.result || {};
    return res.status(200).json({
      success: true,
      status: stored.status || stored.refundStatus || 'completed',
      amount: Number(stored.amount || 0),
    });
  }
  if (claimed.kind === 'processing') return res.status(202).json({success: false, status: 'checking'});

  if (!isValidAmount(Number(request.refundAmount))) {
    const result = {success: true, status: 'no_refund', amount: 0};
    await repo.markRefundResult({requestId, operationId: claimed.operation.operationId, status: 'no_refund', amount: 0});
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    return res.status(200).json(result);
  }

  await repo.markRefundProcessing(requestId, claimed.operation.operationId);
  try {
    const payment = await toss.cancel({
      paymentKey: request.paymentKey,
      cancelAmount: request.refundAmount,
      cancelReason: String(body?.reason || '교환·반품 환불').slice(0, 100),
      idempotencyKey: claimed.operation.idempotencyKey,
    });
    const cancel = Array.isArray(payment.cancels) ? payment.cancels[payment.cancels.length - 1] : null;
    if (!cancel?.transactionKey || Number(cancel.cancelAmount) !== Number(request.refundAmount)) {
      throw new TossHttpError(409, 'REFUND_RESULT_MISMATCH');
    }
    await repo.markRefundResult({
      requestId,
      operationId: claimed.operation.operationId,
      status: 'completed',
      amount: Number(request.refundAmount),
      transactionKey: cancel.transactionKey,
    });
    const result = {success: true, status: 'completed', amount: Number(request.refundAmount)};
    await repo.markOperationSucceeded(claimed.operation.operationId, result);
    return res.status(200).json(result);
  } catch (error) {
    if (error instanceof TossUnknownOutcomeError) {
      await repo.markOperationRecovery(claimed.operation.operationId, 'refund-outcome-unknown');
      return res.status(202).json({success: false, status: 'checking'});
    }
    const code = error instanceof TossHttpError ? error.tossCode : 'REFUND_FAILED';
    await repo.markOperationManualReview(claimed.operation.operationId, code);
    return res.status(409).json({success: false, status: 'manual_review', code});
  }
}

module.exports = {
  TossHttpError,
  TossUnknownOutcomeError,
  createTossClient,
  prepareExchangeShippingPayment,
  confirmExchangeShippingPayment,
  refundExchangeReturn,
};
