const test = require('node:test');
const assert = require('node:assert/strict');
const {getApps, initializeApp} = require('firebase-admin/app');
const {getFirestore, FieldValue} = require('firebase-admin/firestore');
const {createExchangeRepository} = require('../exchange_repository');
const {
  prepareExchangeShippingPayment,
  confirmExchangeShippingPayment,
  refundExchangeReturn,
} = require('../exchange_payment_handlers');

const emulatorAvailable = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
const projectId = process.env.GCLOUD_PROJECT || 'fit-mall-emulator';
const app = getApps()[0] || initializeApp({projectId});
const db = getFirestore(app);

function responseRecorder() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(body) {
      this.body = body;
      return this;
    },
  };
}

async function deleteCollection(collection) {
  const snapshot = await db.collection(collection).get();
  if (snapshot.empty) return;
  await db.runTransaction(async (tx) => {
    snapshot.docs.forEach((doc) => tx.delete(doc.ref));
  });
}

test('emulator endpoint flow: prepare → confirm updates request and intent', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-exchange-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'emulator-user',
    type: 'exchange',
    status: 'pending_payment',
    shippingFee: 5000,
    shippingPaymentStatus: 'unpaid',
    refundStatus: 'not_applicable',
    createdAt: FieldValue.serverTimestamp(),
  });

  const repo = createExchangeRepository(db);
  const prepareResponse = responseRecorder();
  await prepareExchangeShippingPayment({
    body: {requestId},
    user: {uid: 'emulator-user'},
    repo,
    res: prepareResponse,
  });

  assert.equal(prepareResponse.statusCode, 200);
  assert.equal(prepareResponse.body.amount, 5000);
  assert.equal(prepareResponse.body.intentId, requestId);

  const confirmResponse = responseRecorder();
  const toss = {
    async confirm(input) {
      assert.equal(input.amount, 5000);
      assert.equal(input.orderId, prepareResponse.body.tossOrderId);
      assert.ok(input.idempotencyKey);
      return {
        status: 'DONE',
        orderId: input.orderId,
        totalAmount: 5000,
        paymentKey: 'pay-emulator-1',
        method: '카드',
      };
    },
  };
  await confirmExchangeShippingPayment({
    body: {
      requestId,
      intentId: prepareResponse.body.intentId,
      paymentKey: 'pay-emulator-1',
      amount: 5000,
    },
    user: {uid: 'emulator-user'},
    repo,
    toss,
    res: confirmResponse,
  });

  assert.equal(confirmResponse.statusCode, 200);
  assert.deepEqual(confirmResponse.body, {success: true, status: 'confirmed'});
  const [requestSnap, intentSnap] = await Promise.all([
    requestRef.get(),
    db.collection('exchange_payment_intents').doc(requestId).get(),
  ]);
  assert.equal(requestSnap.data().shippingPaymentStatus, 'paid');
  assert.equal(requestSnap.data().status, 'approved');
  assert.equal(intentSnap.data().status, 'confirmed');
  assert.equal(intentSnap.data().paymentKey, 'pay-emulator-1');
});

test('emulator endpoint flow: refund uses server amount and records transaction key', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-return-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'emulator-user',
    type: 'return',
    status: 'processing',
    paymentKey: 'original-payment-key',
    refundAmount: 95000,
    refundStatus: 'not_started',
    shippingFee: 5000,
    shippingPaymentStatus: 'not_required',
    createdAt: FieldValue.serverTimestamp(),
  });

  const response = responseRecorder();
  const repo = createExchangeRepository(db);
  await refundExchangeReturn({
    body: {requestId, amount: 1, reason: '고객 요청'},
    user: {uid: 'admin-user', admin: true},
    repo,
    toss: {
      async cancel(input) {
        assert.equal(input.cancelAmount, 95000);
        assert.equal(input.paymentKey, 'original-payment-key');
        return {cancels: [{transactionKey: 'refund-tx-emulator', cancelAmount: 95000}]};
      },
    },
    res: response,
  });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.body, {success: true, status: 'completed', amount: 95000});
  const request = (await requestRef.get()).data();
  assert.equal(request.refundStatus, 'completed');
  assert.equal(request.status, 'refunded');
  assert.equal(request.refundTransactionKey, 'refund-tx-emulator');

  const operation = (await db.collection('payment_operations').doc(`exr-refund-${requestId}`).get()).data();
  assert.equal(operation.status, 'succeeded');
  assert.equal(operation.result.amount, 95000);
});

test('emulator exception flow: client payment amount mismatch does not call Toss or mutate state', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-amount-mismatch-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'emulator-user',
    type: 'exchange',
    status: 'pending_payment',
    shippingFee: 6000,
    shippingPaymentStatus: 'unpaid',
  });
  const repo = createExchangeRepository(db);
  const prepareResponse = responseRecorder();
  await prepareExchangeShippingPayment({
    body: {requestId}, user: {uid: 'emulator-user'}, repo, res: prepareResponse,
  });
  assert.equal(prepareResponse.statusCode, 200);

  let tossCalled = false;
  const confirmResponse = responseRecorder();
  await confirmExchangeShippingPayment({
    body: {
      requestId,
      intentId: prepareResponse.body.intentId,
      paymentKey: 'pay-amount-mismatch',
      amount: 5000,
    },
    user: {uid: 'emulator-user'},
    repo,
    toss: {async confirm() { tossCalled = true; return {}; }},
    res: confirmResponse,
  });

  assert.equal(confirmResponse.statusCode, 400);
  assert.equal(confirmResponse.body.error, 'Payment amount does not match the intent');
  assert.equal(tossCalled, false);
  const request = (await requestRef.get()).data();
  const intent = (await db.collection('exchange_payment_intents').doc(requestId).get()).data();
  assert.equal(request.shippingPaymentStatus, 'unpaid');
  assert.equal(request.status, 'pending_payment');
  assert.equal(intent.status, 'pending');
});

test('emulator exception flow: duplicate refund replays the stored result without a second Toss call', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-duplicate-refund-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'emulator-user',
    type: 'return',
    status: 'processing',
    paymentKey: 'original-payment-key',
    refundAmount: 12000,
    refundStatus: 'not_started',
  });
  const repo = createExchangeRepository(db);
  let tossCallCount = 0;
  const toss = {
    async cancel(input) {
      tossCallCount += 1;
      assert.equal(input.cancelAmount, 12000);
      return {cancels: [{transactionKey: 'duplicate-safe-tx', cancelAmount: 12000}]};
    },
  };
  const firstResponse = responseRecorder();
  const input = {
    body: {requestId, amount: 1},
    user: {uid: 'admin-user', admin: true},
    repo,
    toss,
  };
  await refundExchangeReturn({...input, res: firstResponse});
  const secondResponse = responseRecorder();
  await refundExchangeReturn({...input, res: secondResponse});

  assert.equal(firstResponse.statusCode, 200);
  assert.deepEqual(firstResponse.body, {success: true, status: 'completed', amount: 12000});
  assert.equal(secondResponse.statusCode, 200);
  assert.deepEqual(secondResponse.body, firstResponse.body);
  assert.equal(tossCallCount, 1);
});

test('emulator exception flow: mismatched Toss refund amount is isolated for manual review', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-refund-mismatch-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'emulator-user',
    type: 'return',
    status: 'processing',
    paymentKey: 'original-payment-key',
    refundAmount: 30000,
    refundStatus: 'not_started',
  });
  const repo = createExchangeRepository(db);
  const response = responseRecorder();
  await refundExchangeReturn({
    body: {requestId},
    user: {uid: 'admin-user', admin: true},
    repo,
    toss: {async cancel() {
      return {cancels: [{transactionKey: 'wrong-amount-tx', cancelAmount: 29900}]};
    }},
    res: response,
  });

  assert.equal(response.statusCode, 409);
  assert.deepEqual(response.body, {success: false, status: 'manual_review', code: 'REFUND_RESULT_MISMATCH'});
  const request = (await requestRef.get()).data();
  const operation = (await db.collection('payment_operations').doc(`exr-refund-${requestId}`).get()).data();
  assert.equal(request.refundStatus, 'processing');
  assert.equal(request.status, 'refund_pending');
  assert.equal(operation.status, 'manual_review');
});

test('emulator exception flow: non-admin cannot initiate a refund', {
  skip: !emulatorAvailable,
}, async () => {
  const response = responseRecorder();
  let tossCalled = false;
  await refundExchangeReturn({
    body: {requestId: 'does-not-matter'},
    user: {uid: 'regular-user', admin: false},
    repo: {getRequest: async () => { throw new Error('repository must not be called'); }},
    toss: {async cancel() { tossCalled = true; return {}; }},
    res: response,
  });
  assert.equal(response.statusCode, 403);
  assert.equal(tossCalled, false);
});

test('emulator concurrency flow: concurrent prepare requests create one intent', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-race-prepare-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'race-user',
    type: 'exchange',
    status: 'pending_payment',
    shippingFee: 5000,
    shippingPaymentStatus: 'unpaid',
  });
  const repo = createExchangeRepository(db);
  const makePrepare = async () => {
    const response = responseRecorder();
    await prepareExchangeShippingPayment({
      body: {requestId}, user: {uid: 'race-user'}, repo, res: response,
    });
    return response;
  };
  const [first, second] = await Promise.all([makePrepare(), makePrepare()]);

  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 200);
  assert.equal(first.body.intentId, requestId);
  assert.equal(second.body.intentId, requestId);
  assert.equal(first.body.tossOrderId, second.body.tossOrderId);
  assert.equal(first.body.amount, second.body.amount);
  assert.ok(new Date(first.body.expiresAt).getTime() > Date.now());
  assert.ok(new Date(second.body.expiresAt).getTime() > Date.now());
  const intents = await db.collection('exchange_payment_intents').get();
  assert.equal(intents.docs.filter((doc) => doc.id === requestId).length, 1);
  assert.equal(intents.docs.find((doc) => doc.id === requestId).data().attempt, 1);
});

test('emulator concurrency flow: concurrent confirms call Toss once and replay or report processing', {
  skip: !emulatorAvailable,
}, async () => {
  const requestId = `emulator-race-confirm-${Date.now()}`;
  const requestRef = db.collection('exchange_requests').doc(requestId);
  await requestRef.set({
    requestId,
    orderId: `order-${requestId}`,
    userId: 'race-user',
    type: 'exchange',
    status: 'pending_payment',
    shippingFee: 7000,
    shippingPaymentStatus: 'unpaid',
  });
  const repo = createExchangeRepository(db);
  const prepareResponse = responseRecorder();
  await prepareExchangeShippingPayment({
    body: {requestId}, user: {uid: 'race-user'}, repo, res: prepareResponse,
  });

  let tossCallCount = 0;
  const toss = {
    async confirm(input) {
      tossCallCount += 1;
      await new Promise((resolve) => setTimeout(resolve, 150));
      return {
        status: 'DONE', orderId: input.orderId, totalAmount: 7000,
        paymentKey: 'race-payment-key', method: '카드',
      };
    },
  };
  const makeConfirm = async () => {
    const response = responseRecorder();
    await confirmExchangeShippingPayment({
      body: {
        requestId, intentId: requestId, paymentKey: 'race-payment-key', amount: 7000,
      },
      user: {uid: 'race-user'}, repo, toss, res: response,
    });
    return response;
  };
  const [first, second] = await Promise.all([makeConfirm(), makeConfirm()]);
  const statuses = [first.statusCode, second.statusCode].sort();
  assert.equal(tossCallCount, 1);
  assert.ok(statuses.includes(200));
  assert.ok(statuses.includes(202) || statuses.filter((status) => status === 200).length === 2);
  if (first.statusCode === 202) assert.equal(first.body.status, 'checking');
  if (second.statusCode === 202) assert.equal(second.body.status, 'checking');

  const [requestSnap, intentSnap, operationSnap] = await Promise.all([
    requestRef.get(),
    db.collection('exchange_payment_intents').doc(requestId).get(),
    db.collection('payment_operations').doc(`exr-shipping_confirm-${requestId}`).get(),
  ]);
  assert.equal(requestSnap.data().shippingPaymentStatus, 'paid');
  assert.equal(intentSnap.data().status, 'confirmed');
  assert.equal(operationSnap.data().status, 'succeeded');
});

test.after(async () => {
  if (!emulatorAvailable) return;
  await Promise.all([
    deleteCollection('exchange_requests'),
    deleteCollection('exchange_payment_intents'),
    deleteCollection('payment_operations'),
  ]);
});
