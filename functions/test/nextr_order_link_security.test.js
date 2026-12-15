const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');

const {
  normalizePhone,
  phonesMatch,
  maskedEmail,
  maskedPhone,
  createOrderId,
  isEligibleOrder,
  isMatchingPaymentLink,
  rateLimitDecision,
  buildAuditLog,
  isAllowedOrderStatusTransition,
  operationId,
  summarizeTossCancellation,
} = require('../nextr_order_link_security');

test('normalizes Korean mobile numbers and accepts +82 format only when valid', () => {
  assert.equal(normalizePhone('010-1234-5678'), '01012345678');
  assert.equal(normalizePhone('+82 10 1234 5678'), '01012345678');
  assert.equal(normalizePhone('0111234567'), '0111234567');
  assert.equal(normalizePhone('0101234'), '');
  assert.equal(normalizePhone('0201234567'), '');
  assert.equal(phonesMatch('010-1234-5678', '+821012345678'), true);
  assert.equal(phonesMatch('010-1234-5678', '010-9999-5678'), false);
});

test('masks member contact details returned by admin search', () => {
  assert.equal(maskedEmail('honggildong@example.com'), 'ho***@example.com');
  assert.equal(maskedPhone('010-1234-5678'), '***-****-5678');
  assert.equal(maskedEmail(''), '');
  assert.equal(maskedPhone('not-a-phone'), '');
});

test('creates unpredictable NEXTR order IDs without a timestamp prefix', () => {
  const ids = new Set(Array.from({ length: 20 }, () => createOrderId()));
  assert.equal(ids.size, 20);
  for (const id of ids) {
    assert.match(id, /^NEXTR-[0-9a-f]{32}$/);
    assert.notEqual(id.slice(6, 19), String(Date.now()));
  }
});

test('allows only paid group orders linked to a payment link', () => {
  const base = {
    orderType: 'group',
    paymentStatus: 'paid',
    status: 'confirmed',
    paymentLinkId: 'nextr-link-1',
  };
  assert.equal(isEligibleOrder(base), true);
  for (const status of ['pending', 'awaiting_deposit', 'cancelled', 'refunded']) {
    assert.equal(isEligibleOrder({ ...base, status }), false, status);
  }
  assert.equal(isEligibleOrder({ ...base, orderType: 'regular' }), false);
  assert.equal(isEligibleOrder({ ...base, paymentStatus: 'awaiting_deposit' }), false);
  assert.equal(isEligibleOrder({ ...base, paymentLinkId: '' }), false);
  assert.equal(isMatchingPaymentLink({ orderId: 'NEXTR-1' }, 'NEXTR-1'), true);
  assert.equal(isMatchingPaymentLink({ orderId: 'NEXTR-2' }, 'NEXTR-1'), false);
});

test('enforces fixed-window rate limit decisions', () => {
  const first = rateLimitDecision({ now: 1000, startedAt: 0, count: 0, limit: 2, windowMs: 60000 });
  assert.deepEqual(first, { allowed: true, reset: true, startedAt: 1000, count: 1 });
  const second = rateLimitDecision({ now: 2000, startedAt: 1000, count: 1, limit: 2, windowMs: 60000 });
  assert.deepEqual(second, { allowed: true, reset: false, startedAt: 1000, count: 2 });
  const blocked = rateLimitDecision({ now: 3000, startedAt: 1000, count: 2, limit: 2, windowMs: 60000 });
  assert.equal(blocked.allowed, false);
  const renewed = rateLimitDecision({ now: 61000, startedAt: 1000, count: 2, limit: 2, windowMs: 60000 });
  assert.deepEqual(renewed, { allowed: true, reset: true, startedAt: 61000, count: 1 });
});

test('allows only forward order status transitions', () => {
  assert.equal(isAllowedOrderStatusTransition('pending', 'confirmed'), true);
  assert.equal(isAllowedOrderStatusTransition('confirmed', 'processing'), true);
  assert.equal(isAllowedOrderStatusTransition('shipped', 'delivered'), true);
  assert.equal(isAllowedOrderStatusTransition('delivered', 'pending'), false);
  assert.equal(isAllowedOrderStatusTransition('refunded', 'confirmed'), false);
  assert.equal(isAllowedOrderStatusTransition('pending', 'pending'), true);
});

test('summarizes full and partial Toss cancellations without treating other states as canceled', () => {
  assert.equal(summarizeTossCancellation({ status: 'DONE', totalAmount: 49000, balanceAmount: 49000 }), null);
  assert.deepEqual(
    summarizeTossCancellation({ status: 'CANCELED', totalAmount: 49000, balanceAmount: 0 }),
    {
      status: 'CANCELED', totalAmount: 49000, balanceAmount: 0,
      refundedAmount: 49000, fullyCanceled: true,
    },
  );
  assert.deepEqual(
    summarizeTossCancellation({ status: 'PARTIAL_CANCELED', totalAmount: 49000, balanceAmount: 10000 }),
    {
      status: 'PARTIAL_CANCELED', totalAmount: 49000, balanceAmount: 10000,
      refundedAmount: 39000, fullyCanceled: false,
    },
  );
});

test('creates stable, sanitized idempotency operation IDs', () => {
  assert.equal(operationId('refund', 'ORD-123'), 'refund_ORD-123');
  assert.equal(operationId('refund/unsafe', 'ORD/123'), 'refundunsafe_ORD123');
});

test('builds bounded audit records without storing raw request metadata', () => {
  const record = buildAuditLog({
    action: 'nextr_order_member_link',
    orderId: 'O'.repeat(200),
    actorUid: 'U'.repeat(200),
    actorEmail: 'admin@example.com',
    targetUserId: 'T'.repeat(200),
    source: 'customer_claim',
    ip: '203.0.113.10',
  });
  assert.equal(record.orderId.length, 120);
  assert.equal(record.actorUid.length, 160);
  assert.equal(record.targetUserId.length, 160);
  assert.equal(record.source, 'customer_claim');
  assert.equal('ip' in record, false);
});

test('keeps the client Firebase token and audit-log security contracts wired', () => {
  const service = fs.readFileSync(
    path.join(__dirname, '../../lib/services/nextr_payment_link_service.dart'),
    'utf8',
  );
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  assert.match(service, /signedIn:\s*true/);
  assert.match(service, /headers\['Authorization'\]\s*=\s*'Bearer \$token'/);
  assert.match(functions, /admin_audit_logs/);
  assert.equal((functions.match(/writeNextrOrderLinkAudit\(/g) || []).length >= 3, true);
  assert.match(functions, /nextr-guest-claim:\$\{decoded\.uid\}/);
});

test('keeps payment recovery and webhook idempotency contracts wired', () => {
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  assert.match(functions, /recovery_required/);
  assert.match(functions, /recoveryAttempts/);
  assert.match(functions, /refundFinalizationRequired/);
  assert.match(functions, /crypto\.timingSafeEqual/);
  assert.match(functions, /cleanupExpiredNextrGroupPaymentLinks/);
  assert.match(functions, /Idempotency-Key/);
  assert.match(functions, /reconcileTossCanceledOrders/);
  assert.match(functions, /_fetchTossPaymentByOrderId/);
});

test('wires the Toss secret into every scheduled payment reconciliation function', () => {
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  assert.match(
    functions,
    /exports\.reconcilePaymentIntents = onSchedule\(\{ schedule: 'every 10 minutes', secrets: \[TOSS_SECRET_KEY\] \}/,
  );
  assert.match(
    functions,
    /exports\.reconcileTossCanceledOrders = onSchedule\(\s*\{ schedule: 'every 15 minutes', secrets: \[TOSS_SECRET_KEY\] \}/,
  );
  assert.match(
    functions,
    /exports\.reconcileNextrGroupPaymentIntents = onSchedule\(\s*\{ schedule: 'every 10 minutes', secrets: \[TOSS_SECRET_KEY\] \}/,
  );
});

test('does not send bank-transfer orders to the Toss cancellation reconciler', () => {
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  const reconciler = functions.match(
    /exports\.reconcileTossCanceledOrders[\s\S]*?\.where\('paymentStatus', 'in', \[([^\]]+)\]\)/,
  )?.[1] || '';
  assert.match(reconciler, /'paid'/);
  assert.match(reconciler, /'partially_refunded'/);
  assert.match(reconciler, /'refund_pending'/);
  assert.doesNotMatch(reconciler, /'awaiting_deposit'/);
  assert.match(functions, /toss-payment-lookup-http-\$\{response\.status\}/);
  assert.match(functions, /toss-order-lookup-http-\$\{response\.status\}/);
  assert.match(functions, /toss-order-id-mismatch/);
  assert.match(functions, /toss-amount-mismatch/);
  assert.match(functions, /shop-order-not-found/);
  assert.match(functions, /tossReconciliationError: _tossReconciliationErrorCode\(error\)/);
  assert.match(functions, /const existingToss = await _fetchTossPayment\(order\.paymentKey\)/);
  assert.match(functions, /alreadyCancelled: true/);
  assert.match(functions, /if \(!String\(uid \|\| ''\)\.trim\(\)\) return/);
  assert.match(functions, /if \(order\?\.orderType === 'group' \|\| !order\?\.stockReserved \|\| order\.stockRestoredAt\) return/);
});

test('keeps the Dead Letter Slack test endpoint admin-only and isolated from order data', () => {
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  const endpoint = functions.match(
    /exports\.sendDeadLetterSlackTestAlert = onRequest\(\{[\s\S]*?\n\}\);\n\nexports\.listDeadLetterBankTransferNotifications/,
  )?.[0] || '';
  assert.match(endpoint, /secrets: \[SLACK_DEAD_LETTER_WEBHOOK_URL\]/);
  assert.match(endpoint, /req\.method !== 'POST'/);
  assert.match(endpoint, /requireSignedIn\(req, res, \{ checkRevoked: true \}\)/);
  assert.match(endpoint, /decoded\.admin !== true/);
  assert.match(endpoint, /dead-letter-slack-test:/);
  assert.match(endpoint, /Test Slack alert sent/);
  assert.doesNotMatch(endpoint, /collection\('orders'\)/);
  assert.doesNotMatch(endpoint, /_sendExpiredBankTransferNotifications/);
});

test('connects the admin SMS toggle to an authenticated server policy', () => {
  const functions = fs.readFileSync(path.join(__dirname, '../index.js'), 'utf8');
  assert.match(functions, /ADMIN_NOTIFICATION_POLICY_DOC = 'app_settings\/admin_notification_policy'/);
  assert.match(functions, /exports\.getAdminNotificationPolicy = onRequest\([\s\S]*?req\.method !== 'GET'/);
  assert.match(functions, /exports\.updateAdminNotificationPolicy = onRequest\([\s\S]*?req\.method !== 'PUT'/);
  assert.match(functions, /exports\.getAdminNotificationPolicy = onRequest\([\s\S]*?requireSignedIn\(req, res, \{ checkRevoked: true \}\)[\s\S]*?decoded\.admin !== true/);
  assert.match(functions, /exports\.updateAdminNotificationPolicy = onRequest\([\s\S]*?requireSignedIn\(req, res, \{ checkRevoked: true \}\)[\s\S]*?decoded\.admin !== true/);
  assert.match(functions, /const smsEnabled = req\.body\?\.smsEnabled === true/);
  assert.match(functions, /smsEnabled,\s*adminPhone/);
  assert.match(functions, /if \(!policy\.smsEnabled\)/);
  assert.match(functions, /reason: 'admin_sms_disabled'/);
  assert.match(functions, /phone: policy\.adminPhone/);
});
