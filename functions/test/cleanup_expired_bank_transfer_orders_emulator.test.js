const test = require('node:test');
const assert = require('node:assert/strict');
const {
  cleanupExpiredBankTransferOrders,
  retryFailedBankTransferNotifications,
  monitorDeadLetterBankTransferNotifications,
} = require('../index');
const {getApps, initializeApp} = require('firebase-admin/app');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');

const emulatorAvailable = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
const projectId = process.env.GCLOUD_PROJECT || 'fit-mall-emulator';
const app = getApps()[0] || initializeApp({projectId});
const db = getFirestore(app);

function id(prefix) {
  return `${prefix}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
}

async function runCleanup() {
  await cleanupExpiredBankTransferOrders.run();
}

async function deleteIfExists(ref) {
  await ref.delete().catch(() => {});
}

test('cleanup expires an order and restores stock, coupon, and points', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-expired');
  const uid = id('user');
  const productId = id('product');
  const couponId = id('coupon');
  const orderRef = db.collection('orders').doc(orderId);
  const userRef = db.collection('users').doc(uid);
  const productRef = db.collection('products').doc(productId);
  const couponRef = db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId);
  const historyRef = userRef.collection('point_history').doc(`expire_${orderId}`);

  await Promise.all([
    orderRef.set({
      userId: uid,
      paymentStatus: 'awaiting_deposit',
      status: 'pending_payment',
      expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
      usedPoints: 1200,
      couponIds: [couponId],
      stockReserved: true,
      items: [{productId, selectedSize: 'M', selectedColor: 'black', quantity: 2}],
    }),
    userRef.set({points: 300}),
    productRef.set({stockData: {M: {black: 3}}, stockCount: 3, soldOutSizes: []}),
    couponRef.set({isReserved: true, reservedOrderId: orderId, reservedAt: Timestamp.now()}),
  ]);

  try {
    await runCleanup();

    const [order, user, product, coupon, history] = await Promise.all([
      orderRef.get(), userRef.get(), productRef.get(), couponRef.get(), historyRef.get(),
    ]);
    assert.equal(order.data().status, 'cancelled');
    assert.equal(order.data().paymentStatus, 'expired');
    assert.equal(order.data().cancelReason, '입금 기한 만료');
    assert.ok(order.data().updatedAt);
    assert.ok(order.data().stockRestoredAt);
    assert.equal(user.data().points, 1500);
    assert.equal(product.data().stockData.M.black, 5);
    assert.equal(product.data().stockCount, 5);
    assert.deepEqual(product.data().soldOutSizes, []);
    assert.equal(coupon.data().isReserved, false);
    assert.equal(coupon.data().reservedOrderId, undefined);
    assert.equal(coupon.data().reservedAt, undefined);
    assert.equal(history.data().amount, 1200);
    assert.equal(history.data().orderId, orderId);
  } finally {
    await Promise.all([orderRef, userRef, productRef, couponRef, historyRef].map(deleteIfExists));
  }
});

test('cleanup rechecks state and does not expire an unexpired or already-paid order', {
  skip: !emulatorAvailable,
}, async () => {
  const futureId = id('cleanup-future');
  const paidId = id('cleanup-paid');
  const futureRef = db.collection('orders').doc(futureId);
  const paidRef = db.collection('orders').doc(paidId);

  await Promise.all([
    futureRef.set({
      userId: id('user'),
      paymentStatus: 'awaiting_deposit',
      status: 'pending_payment',
      expiresAt: Timestamp.fromMillis(Date.now() + 60 * 60_000),
    }),
    paidRef.set({
      userId: id('user'),
      paymentStatus: 'paid',
      status: 'confirmed',
      expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    }),
  ]);

  try {
    await runCleanup();
    const [future, paid] = await Promise.all([futureRef.get(), paidRef.get()]);
    assert.equal(future.data().paymentStatus, 'awaiting_deposit');
    assert.equal(future.data().status, 'pending_payment');
    assert.equal(paid.data().paymentStatus, 'paid');
    assert.equal(paid.data().status, 'confirmed');
  } finally {
    await Promise.all([futureRef, paidRef].map(deleteIfExists));
  }
});

test('cleanup is safe to run twice without duplicating restoration', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-replay');
  const uid = id('user');
  const productId = id('product');
  const orderRef = db.collection('orders').doc(orderId);
  const userRef = db.collection('users').doc(uid);
  const productRef = db.collection('products').doc(productId);
  const historyRef = userRef.collection('point_history').doc(`expire_${orderId}`);

  await Promise.all([
    orderRef.set({
      userId: uid,
      paymentStatus: 'awaiting_deposit',
      status: 'pending_payment',
      expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
      usedPoints: 500,
      stockReserved: true,
      items: [{productId, selectedSize: 'L', selectedColor: 'navy', quantity: 1}],
    }),
    userRef.set({points: 0}),
    productRef.set({stockData: {L: {navy: 0}}, stockCount: 0, soldOutSizes: ['L']}),
  ]);

  try {
    await runCleanup();
    await runCleanup();
    const [order, user, product, history] = await Promise.all([
      orderRef.get(), userRef.get(), productRef.get(), historyRef.get(),
    ]);
    assert.equal(order.data().paymentStatus, 'expired');
    assert.equal(user.data().points, 500);
    assert.equal(product.data().stockData.L.navy, 1);
    assert.equal(product.data().stockCount, 1);
    assert.equal(history.data().amount, 500);
  } finally {
    await Promise.all([orderRef, userRef, productRef, historyRef].map(deleteIfExists));
  }
});

test('cleanup records a sent expiration notification marker without calling real providers', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-notification');
  const orderRef = db.collection('orders').doc(orderId);
  const markerRef = orderRef.collection('notification_deliveries').doc('bank_transfer_expired');
  await orderRef.set({
    userId: id('user'),
    paymentStatus: 'awaiting_deposit',
    status: 'pending_payment',
    expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    userName: '테스트 구매자',
    userEmail: `test-${orderId}@example.com`,
    ordererPhone: '01012345678',
    items: [],
  });
  try {
    await runCleanup();
    const marker = (await markerRef.get()).data();
    assert.equal(marker.status, 'sent');
    assert.equal(marker.results.email, 'sent');
    assert.equal(marker.attempts, 1);
    await runCleanup();
    const replayMarker = (await markerRef.get()).data();
    assert.equal(replayMarker.attempts, 1);
  } finally {
    await Promise.all([markerRef, orderRef].map(deleteIfExists));
  }
});

test('cleanup succeeds and records skipped channels when buyer contacts are absent', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-no-contact');
  const orderRef = db.collection('orders').doc(orderId);
  const markerRef = orderRef.collection('notification_deliveries').doc('bank_transfer_expired');
  await orderRef.set({
    userId: id('user'),
    paymentStatus: 'awaiting_deposit',
    status: 'pending_payment',
    expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    items: [],
  });
  try {
    await runCleanup();
    const [order, marker] = await Promise.all([orderRef.get(), markerRef.get()]);
    assert.equal(order.data().paymentStatus, 'expired');
    assert.equal(marker.data().status, 'failed');
    assert.equal(marker.data().results.alimtalk, 'skipped_template_not_configured');
    assert.equal(marker.data().results.email, 'skipped_no_email');
  } finally {
    await Promise.all([markerRef, orderRef].map(deleteIfExists));
  }
});

test('provider failure does not undo committed expiration', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-notification-failure');
  const orderRef = db.collection('orders').doc(orderId);
  const markerRef = orderRef.collection('notification_deliveries').doc('bank_transfer_expired');
  process.env.NOTIFICATION_PROVIDER_MODE = 'fail';
  await orderRef.set({
    userId: id('user'),
    paymentStatus: 'awaiting_deposit',
    status: 'pending_payment',
    expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    userEmail: `failure-${orderId}@example.com`,
    ordererPhone: '01012345678',
    items: [],
  });
  try {
    await runCleanup();
    const [order, marker] = await Promise.all([orderRef.get(), markerRef.get()]);
    assert.equal(order.data().paymentStatus, 'expired');
    assert.equal(marker.data().status, 'failed');
    assert.equal(marker.data().results.email, 'failed_503');
    assert.equal(marker.data().attempts, 1);
    assert.ok(marker.data().nextRetryAtMs > Date.now());

    await markerRef.set({nextRetryAtMs: Date.now() - 1}, {merge: true});
    await retryFailedBankTransferNotifications.run();
    const retriedMarker = (await markerRef.get()).data();
    assert.equal(retriedMarker.status, 'failed');
    assert.equal(retriedMarker.attempts, 2);
    assert.ok(retriedMarker.nextRetryAtMs > Date.now());
  } finally {
    delete process.env.NOTIFICATION_PROVIDER_MODE;
    await Promise.all([markerRef, orderRef].map(deleteIfExists));
  }
});

test('repeated provider failures end in a dead-letter marker after the retry limit', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-dead-letter');
  const orderRef = db.collection('orders').doc(orderId);
  const markerRef = orderRef.collection('notification_deliveries').doc('bank_transfer_expired');
  process.env.NOTIFICATION_PROVIDER_MODE = 'fail';
  await orderRef.set({
    userId: id('user'),
    paymentStatus: 'awaiting_deposit',
    status: 'pending_payment',
    expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    userEmail: `dead-letter-${orderId}@example.com`,
    ordererPhone: '01012345678',
    items: [],
  });
  try {
    await runCleanup();
    for (let attempt = 0; attempt < 4; attempt++) {
      await markerRef.set({nextRetryAtMs: Date.now() - 1}, {merge: true});
      await retryFailedBankTransferNotifications.run();
    }
    const marker = (await markerRef.get()).data();
    assert.equal(marker.status, 'dead_letter');
    assert.equal(marker.attempts, 5);
    assert.equal(marker.deadLetterReason, 'notification-retry-limit-exceeded');
    assert.equal(marker.nextRetryAtMs, null);
  } finally {
    delete process.env.NOTIFICATION_PROVIDER_MODE;
    await Promise.all([markerRef, orderRef].map(deleteIfExists));
  }
});

test('dead-letter monitor alerts once and suppresses duplicate Slack alerts', {
  skip: !emulatorAvailable,
}, async () => {
  const orderId = id('cleanup-dlq-monitor');
  const orderRef = db.collection('orders').doc(orderId);
  const markerRef = orderRef.collection('notification_deliveries').doc('bank_transfer_expired');
  await orderRef.set({paymentStatus: 'expired', status: 'cancelled'});
  await markerRef.set({
    orderId,
    notificationType: 'bank_transfer_expired',
    status: 'dead_letter',
    attempts: 5,
    results: {email: 'failed_503', alimtalk: 'failed_503'},
    deadLetterReason: 'notification-retry-limit-exceeded',
    deadLetterAtMs: Date.now(),
  });
  try {
    await monitorDeadLetterBankTransferNotifications.run();
    const alerted = (await markerRef.get()).data();
    assert.equal(alerted.lastAlertChannel, 'slack');
    assert.ok(alerted.lastAlertedAtMs);
    const firstAlertTime = alerted.lastAlertedAtMs;
    await monitorDeadLetterBankTransferNotifications.run();
    const replayed = (await markerRef.get()).data();
    assert.equal(replayed.lastAlertedAtMs, firstAlertTime);
  } finally {
    await Promise.all([markerRef, orderRef].map(deleteIfExists));
  }
});
