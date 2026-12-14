const crypto = require('crypto');
const {FieldValue, Timestamp} = require('firebase-admin/firestore');

const COLLECTIONS = Object.freeze({
  requests: 'exchange_requests',
  intents: 'exchange_payment_intents',
  operations: 'payment_operations',
});

const ACTIVE_INTENT_STATUSES = new Set(['pending', 'approving', 'recovery_required']);
const TERMINAL_INTENT_STATUSES = new Set(['confirmed', 'failed']);
const LEASE_MS = 2 * 60 * 1000;

class RepositoryError extends Error {
  constructor(code, message = code, status = 409) {
    super(message);
    this.name = 'RepositoryError';
    this.code = code;
    this.status = status;
  }
}

function assertId(value, field) {
  const normalized = String(value || '').trim();
  if (!normalized || normalized.length > 150) {
    throw new RepositoryError(`invalid-${field}`, `${field} is invalid`, 400);
  }
  return normalized;
}

function assertAmount(value, field = 'amount') {
  const amount = Number(value);
  if (!Number.isSafeInteger(amount) || amount < 100 || amount > 50000000) {
    throw new RepositoryError(`invalid-${field}`, `${field} is invalid`, 400);
  }
  return amount;
}

function assertFingerprint(value) {
  const normalized = String(value || '').trim();
  if (!normalized || normalized.length > 2000) {
    throw new RepositoryError('invalid-fingerprint', 'fingerprint is invalid', 400);
  }
  return normalized;
}

function asMillis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  const parsed = new Date(value).getTime();
  return Number.isFinite(parsed) ? parsed : 0;
}

function asDate(value) {
  if (!value) return value;
  if (typeof value.toDate === 'function') return value.toDate();
  if (value instanceof Date) return value;
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? value : parsed;
}

function normalizeDocument(data) {
  if (!data) return data;
  const normalized = {...data};
  for (const field of ['createdAt', 'updatedAt', 'expiresAt', 'approvalStartedAt', 'confirmedAt', 'completedAt', 'startedAt']) {
    if (field in normalized) normalized[field] = asDate(normalized[field]);
  }
  if ('leaseUntil' in normalized) normalized.leaseUntil = asDate(normalized.leaseUntil);
  return normalized;
}

function randomId(prefix) {
  return `${prefix}-${crypto.randomBytes(18).toString('hex')}`;
}

function tossOrderId(requestId, attempt) {
  const digest = crypto.createHash('sha256').update(requestId).digest('hex').slice(0, 24);
  return `EXR-${digest}-${attempt}`;
}

function operationIdFor(requestId, kind) {
  return `exr-${kind}-${requestId}`.slice(0, 150);
}

function normalizeResult(result) {
  return result && typeof result === 'object' ? result : {};
}

function createExchangeRepository(db) {
  if (!db || typeof db.runTransaction !== 'function' || typeof db.collection !== 'function') {
    throw new TypeError('A Firebase Admin Firestore instance is required');
  }

  const requestRef = (requestId) => db.collection(COLLECTIONS.requests).doc(assertId(requestId, 'requestId'));
  const intentRef = (intentId) => db.collection(COLLECTIONS.intents).doc(assertId(intentId, 'intentId'));
  const operationRef = (operationId) => db.collection(COLLECTIONS.operations).doc(assertId(operationId, 'operationId'));

  async function getRequest(requestId) {
    const snap = await requestRef(requestId).get();
    return snap.exists ? {requestId: snap.id, ...normalizeDocument(snap.data())} : null;
  }

  async function getShippingIntent(intentId) {
    const snap = await intentRef(intentId).get();
    return snap.exists ? {intentId: snap.id, ...normalizeDocument(snap.data())} : null;
  }

  async function createOrReuseShippingIntent({request, amount}) {
    if (!request || !request.requestId || !request.userId) {
      throw new RepositoryError('invalid-exchange-request', 'Exchange request is invalid', 400);
    }
    const requestId = assertId(request.requestId, 'requestId');
    const userId = assertId(request.userId, 'userId');
    const fee = assertAmount(amount, 'shippingFee');
    const requestDocument = requestRef(requestId);
    const intentDocument = intentRef(requestId);

    return db.runTransaction(async (tx) => {
      const [requestSnap, intentSnap] = await Promise.all([
        tx.get(requestDocument),
        tx.get(intentDocument),
      ]);
      if (!requestSnap.exists || requestSnap.data()?.userId !== userId) {
        throw new RepositoryError('exchange-request-unavailable', 'Exchange request is unavailable', 403);
      }
      const currentRequest = requestSnap.data() || {};
      if (currentRequest.status !== 'pending_payment') {
        throw new RepositoryError('shipping-payment-not-required', 'Shipping payment is not required', 409);
      }
      if (Number(currentRequest.shippingFee) !== fee) {
        throw new RepositoryError('shipping-fee-snapshot-mismatch', 'Shipping fee snapshot mismatch', 409);
      }

      if (intentSnap.exists) {
        const existing = intentSnap.data() || {};
        if (existing.userId !== userId || existing.requestId !== requestId) {
          throw new RepositoryError('payment-intent-owner-mismatch', 'Payment intent owner mismatch', 403);
        }
        if (Number(existing.amount) !== fee) {
          throw new RepositoryError('payment-intent-amount-mismatch', 'Payment intent amount mismatch', 409);
        }
        if (ACTIVE_INTENT_STATUSES.has(existing.status) || existing.status === 'confirmed') {
          return {intentId: intentSnap.id, ...normalizeDocument(existing)};
        }
      }

      const previous = intentSnap.exists ? intentSnap.data() || {} : {};
      const attempt = Math.max(0, Number(previous.attempt || 0)) + 1;
      const now = new Date();
      const created = {
        intentId: requestId,
        requestId,
        orderId: assertId(request.orderId, 'orderId'),
        userId,
        tossOrderId: tossOrderId(requestId, attempt),
        amount: fee,
        status: 'pending',
        paymentKey: null,
        idempotencyKey: randomId('exr-confirm'),
        attempt,
        expiresAt: new Date(now.getTime() + 30 * 60 * 1000),
        createdAt: previous.createdAt || FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      tx.set(intentDocument, created);
      tx.update(requestDocument, {
        shippingPaymentIntentId: requestId,
        shippingPaymentStatus: 'unpaid',
        updatedAt: FieldValue.serverTimestamp(),
      });
      return created;
    });
  }

  async function claimOperation({requestId, kind, fingerprint, idempotencyKey}) {
    const normalizedRequestId = assertId(requestId, 'requestId');
    if (!['shipping_confirm', 'refund'].includes(kind)) {
      throw new RepositoryError('invalid-operation-kind', 'Operation kind is invalid', 400);
    }
    const normalizedFingerprint = assertFingerprint(fingerprint);
    const normalizedKey = assertId(idempotencyKey, 'idempotencyKey');
    const operationId = operationIdFor(normalizedRequestId, kind);
    const ref = operationRef(operationId);

    return db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const current = snap.exists ? snap.data() || {} : null;
      if (current) {
        if (current.fingerprint !== normalizedFingerprint) {
          throw new RepositoryError('operation-payload-mismatch', 'Operation payload mismatch', 409);
        }
        if (current.status === 'succeeded') {
          return {kind: 'already_succeeded', result: normalizeResult(current.result)};
        }
        if (current.status === 'started' && asMillis(current.leaseUntil) > Date.now()) {
          return {kind: 'processing'};
        }
      }

      const operation = {
        operationId,
        requestId: normalizedRequestId,
        kind,
        fingerprint: normalizedFingerprint,
        idempotencyKey: current?.idempotencyKey || normalizedKey,
        status: 'started',
        attempt: Number(current?.attempt || 0) + 1,
        leaseUntil: new Date(Date.now() + LEASE_MS),
        startedAt: current?.startedAt || FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      tx.set(ref, operation, {merge: true});
      return {kind: 'claimed', operation};
    });
  }

  async function markShippingApproving(intentId, paymentKey) {
    const normalizedIntentId = assertId(intentId, 'intentId');
    const normalizedPaymentKey = assertId(paymentKey, 'paymentKey');
    const intentDocument = intentRef(normalizedIntentId);
    await db.runTransaction(async (tx) => {
      const intentSnap = await tx.get(intentDocument);
      if (!intentSnap.exists) throw new RepositoryError('payment-intent-not-found', 'Payment intent not found', 404);
      const intent = intentSnap.data() || {};
      const requestDocument = requestRef(intent.requestId);
      if (!['pending', 'approving', 'recovery_required'].includes(intent.status)) {
        throw new RepositoryError('payment-intent-not-approvable', 'Payment intent is not approvable', 409);
      }
      tx.update(intentDocument, {
        status: 'approving',
        paymentKey: normalizedPaymentKey,
        approvalStartedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(requestDocument, {
        shippingPaymentStatus: 'processing',
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  async function markShippingFailed(intentId, code) {
    const normalizedIntentId = assertId(intentId, 'intentId');
    const safeCode = String(code || 'payment-failed').slice(0, 120);
    const intentDocument = intentRef(normalizedIntentId);
    await db.runTransaction(async (tx) => {
      const intentSnap = await tx.get(intentDocument);
      if (!intentSnap.exists) return;
      const intent = intentSnap.data() || {};
      const requestDocument = requestRef(intent.requestId);
      if (intent.status === 'confirmed' || !['pending', 'approving'].includes(intent.status)) return;
      tx.update(intentDocument, {
        status: 'failed',
        lastErrorCode: safeCode,
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(requestDocument, {
        shippingPaymentStatus: 'failed',
        status: 'payment_failed',
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  async function markShippingConfirmed({intentId, paymentKey, method}) {
    const normalizedIntentId = assertId(intentId, 'intentId');
    const normalizedPaymentKey = assertId(paymentKey, 'paymentKey');
    const intentDocument = intentRef(normalizedIntentId);
    await db.runTransaction(async (tx) => {
      const intentSnap = await tx.get(intentDocument);
      if (!intentSnap.exists) {
        throw new RepositoryError('settlement-document-not-found', 'Settlement document not found', 404);
      }
      const intent = intentSnap.data() || {};
      const requestDocument = requestRef(intent.requestId);
      const requestSnap = await tx.get(requestDocument);
      if (!requestSnap.exists) {
        throw new RepositoryError('settlement-document-not-found', 'Settlement document not found', 404);
      }
      if (intent.paymentKey && intent.paymentKey !== normalizedPaymentKey) {
        throw new RepositoryError('payment-key-mismatch', 'Payment key mismatch', 409);
      }
      if (Number(intent.amount) !== Number(requestSnap.data()?.shippingFee)) {
        throw new RepositoryError('shipping-fee-snapshot-mismatch', 'Shipping fee snapshot mismatch', 409);
      }
      tx.update(intentDocument, {
        status: 'confirmed',
        paymentKey: normalizedPaymentKey,
        tossMethod: String(method || '').slice(0, 40),
        confirmedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(requestDocument, {
        shippingPaymentStatus: 'paid',
        status: requestSnap.data()?.type === 'exchange' ? 'approved' : 'processing',
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  async function markOperationRecovery(operationId, reason) {
    const ref = operationRef(operationId);
    await ref.set({
      status: 'recovery_required',
      recoveryReason: String(reason || 'unknown-outcome').slice(0, 120),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
  }

  async function markOperationSucceeded(operationId, result) {
    const ref = operationRef(operationId);
    await ref.set({
      status: 'succeeded',
      result: normalizeResult(result),
      leaseUntil: null,
      completedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
  }

  async function markOperationManualReview(operationId, reason) {
    const ref = operationRef(operationId);
    await ref.set({
      status: 'manual_review',
      reviewReason: String(reason || 'manual-review-required').slice(0, 120),
      leaseUntil: null,
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
  }

  async function markRefundProcessing(requestId, operationId) {
    const requestDocument = requestRef(requestId);
    const operationDocument = operationRef(operationId);
    await db.runTransaction(async (tx) => {
      const [requestSnap, operationSnap] = await Promise.all([
        tx.get(requestDocument),
        tx.get(operationDocument),
      ]);
      if (!requestSnap.exists || !operationSnap.exists) {
        throw new RepositoryError('refund-document-not-found', 'Refund document not found', 404);
      }
      const request = requestSnap.data() || {};
      const operation = operationSnap.data() || {};
      if (request.type !== 'return') {
        throw new RepositoryError('refund-type-invalid', 'Only return requests can be refunded', 409);
      }
      if (operation.requestId !== String(requestId) || operation.kind !== 'refund') {
        throw new RepositoryError('refund-operation-mismatch', 'Refund operation does not belong to request', 409);
      }
      if (!['not_started', 'failed', 'refund_pending', 'processing'].includes(request.refundStatus || 'not_started')) {
        throw new RepositoryError('refund-not-processable', 'Refund is not processable in the current state', 409);
      }
      tx.update(requestDocument, {
        refundStatus: 'processing',
        status: 'refund_pending',
        refundOperationId: operationId,
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(operationDocument, {
        status: 'started',
        leaseUntil: new Date(Date.now() + LEASE_MS),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  async function markRefundResult({requestId, operationId, status, amount, transactionKey}) {
    const allowed = new Set(['completed', 'partial_completed', 'no_refund', 'failed', 'manual_review']);
    if (!allowed.has(status)) throw new RepositoryError('invalid-refund-status', 'Refund status is invalid', 400);
    const requestDocument = requestRef(requestId);
    const operationDocument = operationRef(operationId);
    const refundAmount = Math.max(0, Math.floor(Number(amount || 0)));
    await db.runTransaction(async (tx) => {
      const [requestSnap, operationSnap] = await Promise.all([
        tx.get(requestDocument),
        tx.get(operationDocument),
      ]);
      if (!requestSnap.exists || !operationSnap.exists) {
        throw new RepositoryError('refund-document-not-found', 'Refund document not found', 404);
      }
      const operation = operationSnap.data() || {};
      if (operation.requestId !== String(requestId) || operation.kind !== 'refund') {
        throw new RepositoryError('refund-operation-mismatch', 'Refund operation does not belong to request', 409);
      }
      tx.update(requestDocument, {
        refundStatus: status,
        refundCompletedAmount: refundAmount,
        ...(transactionKey ? {refundTransactionKey: String(transactionKey).slice(0, 160)} : {}),
        ...(status === 'completed'
          ? {status: 'refunded', refundedAt: FieldValue.serverTimestamp()}
          : {}),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(operationDocument, {
        // request 상태와 Toss transaction key를 먼저 원자적으로 기록한다.
        // 공개 API 결과는 handler의 markOperationSucceeded가 최종 저장한다.
        status: status === 'manual_review' ? 'manual_review' : 'refund_applied',
        result: {
          refundStatus: status,
          amount: refundAmount,
          ...(transactionKey ? {transactionKey: String(transactionKey).slice(0, 160)} : {}),
        },
        leaseUntil: null,
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  return {
    getRequest,
    getShippingIntent,
    createOrReuseShippingIntent,
    claimOperation,
    markShippingApproving,
    markShippingFailed,
    markShippingConfirmed,
    markOperationRecovery,
    markOperationSucceeded,
    markOperationManualReview,
    markRefundProcessing,
    markRefundResult,
  };
}

module.exports = {
  COLLECTIONS,
  RepositoryError,
  createExchangeRepository,
  asMillis,
  tossOrderId,
};
