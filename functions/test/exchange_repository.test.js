const test = require('node:test');
const assert = require('node:assert/strict');
const {createExchangeRepository} = require('../exchange_repository');

class FakeDoc {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split('/').pop();
  }

  async get() {
    const value = this.db.documents.get(this.path);
    return {exists: Boolean(value), id: this.id, data: () => value && {...value}};
  }

  async set(data, options = {}) {
    const current = this.db.documents.get(this.path) || {};
    this.db.documents.set(this.path, options.merge ? {...current, ...data} : {...data});
  }

  async update(data) {
    const current = this.db.documents.get(this.path) || {};
    this.db.documents.set(this.path, {...current, ...data});
  }
}

class FakeTx {
  constructor(db) {
    this.db = db;
    this.pending = [];
  }

  async get(ref) {
    return ref.get();
  }

  set(ref, data, options = {}) {
    const current = this.db.documents.get(ref.path) || {};
    this.pending.push({path: ref.path, value: options.merge ? {...current, ...data} : {...data}});
  }

  update(ref, data) {
    const current = this.db.documents.get(ref.path) || {};
    this.pending.push({path: ref.path, value: {...current, ...data}});
  }

  commit() {
    for (const operation of this.pending) this.db.documents.set(operation.path, operation.value);
  }
}

class FakeDb {
  constructor() {
    this.documents = new Map();
  }

  collection(name) {
    return {
      doc: (id) => new FakeDoc(this, `${name}/${id}`),
    };
  }

  async runTransaction(callback) {
    const tx = new FakeTx(this);
    const result = await callback(tx);
    tx.commit();
    return result;
  }

  seed(collection, id, data) {
    this.documents.set(`${collection}/${id}`, {...data});
  }

  read(collection, id) {
    return this.documents.get(`${collection}/${id}`);
  }
}

test('creates and reuses a server-calculated shipping intent atomically', async () => {
  const db = new FakeDb();
  db.seed('exchange_requests', 'req-1', {
    userId: 'user-1',
    orderId: 'ORD-1',
    type: 'exchange',
    status: 'pending_payment',
    shippingFee: 5000,
    shippingPaymentStatus: 'unpaid',
  });
  const repo = createExchangeRepository(db);
  const request = {requestId: 'req-1', userId: 'user-1', orderId: 'ORD-1'};

  const first = await repo.createOrReuseShippingIntent({request, amount: 5000});
  const second = await repo.createOrReuseShippingIntent({request, amount: 5000});

  assert.equal(first.intentId, 'req-1');
  assert.equal(second.intentId, first.intentId);
  assert.equal(second.idempotencyKey, first.idempotencyKey);
  assert.equal(db.read('exchange_payment_intents', 'req-1').attempt, 1);
});

test('claimOperation prevents concurrent duplicate work and is replayable after success', async () => {
  const repo = createExchangeRepository(new FakeDb());
  const input = {
    requestId: 'req-2',
    kind: 'shipping_confirm',
    fingerprint: 'fingerprint-a',
    idempotencyKey: 'idem-a',
  };

  const claimed = await repo.claimOperation(input);
  assert.equal(claimed.kind, 'claimed');
  const processing = await repo.claimOperation(input);
  assert.equal(processing.kind, 'processing');

  await repo.markOperationSucceeded(claimed.operation.operationId, {success: true});
  const replay = await repo.claimOperation(input);
  assert.deepEqual(replay, {kind: 'already_succeeded', result: {success: true}});
});

test('rejects a different fingerprint and takes over an expired lease', async () => {
  const db = new FakeDb();
  const repo = createExchangeRepository(db);
  const input = {
    requestId: 'req-lease',
    kind: 'refund',
    fingerprint: 'fingerprint-a',
    idempotencyKey: 'idem-a',
  };
  const first = await repo.claimOperation(input);
  await assert.rejects(
    repo.claimOperation({...input, fingerprint: 'fingerprint-b'}),
    (error) => error.code === 'operation-payload-mismatch',
  );

  const operationPath = `payment_operations/${first.operation.operationId}`;
  db.documents.set(operationPath, {
    ...db.documents.get(operationPath),
    leaseUntil: new Date(Date.now() - 1000),
  });
  const takeover = await repo.claimOperation(input);
  assert.equal(takeover.kind, 'claimed');
  assert.equal(takeover.operation.attempt, 2);
});

test('rejects an amount mismatch when reusing an existing intent', async () => {
  const db = new FakeDb();
  db.seed('exchange_requests', 'req-amount', {
    userId: 'user-amount', orderId: 'ORD-A', type: 'exchange',
    status: 'pending_payment', shippingFee: 5000,
  });
  const repo = createExchangeRepository(db);
  await assert.rejects(
    repo.createOrReuseShippingIntent({
      request: {requestId: 'req-amount', userId: 'user-amount', orderId: 'ORD-A'},
      amount: 6000,
    }),
    (error) => error.code === 'shipping-fee-snapshot-mismatch',
  );
});

test('shipping approval updates intent and request in one transaction', async () => {
  const db = new FakeDb();
  db.seed('exchange_requests', 'req-3', {
    userId: 'user-3', type: 'exchange', status: 'pending_payment', shippingFee: 6000,
  });
  const repo = createExchangeRepository(db);
  await repo.createOrReuseShippingIntent({
    request: {requestId: 'req-3', userId: 'user-3', orderId: 'ORD-3'},
    amount: 6000,
  });
  await repo.markShippingApproving('req-3', 'pay-key-3');
  await repo.markShippingConfirmed({intentId: 'req-3', paymentKey: 'pay-key-3', method: '카드'});

  assert.equal(db.read('exchange_payment_intents', 'req-3').status, 'confirmed');
  assert.equal(db.read('exchange_requests', 'req-3').shippingPaymentStatus, 'paid');
  assert.equal(db.read('exchange_requests', 'req-3').status, 'approved');
});

test('refund result records the Toss transaction key and prevents amount mutation', async () => {
  const db = new FakeDb();
  db.seed('exchange_requests', 'req-4', {type: 'return', status: 'processing'});
  const repo = createExchangeRepository(db);
  const operation = await repo.claimOperation({
    requestId: 'req-4',
    kind: 'refund',
    fingerprint: 'refund-fingerprint',
    idempotencyKey: 'refund-idem',
  });
  await repo.markRefundProcessing('req-4', operation.operation.operationId);
  await repo.markRefundResult({
    requestId: 'req-4',
    operationId: operation.operation.operationId,
    status: 'completed',
    amount: 5000,
    transactionKey: 'tx-4',
  });

  const request = db.read('exchange_requests', 'req-4');
  assert.equal(request.refundStatus, 'completed');
  assert.equal(request.refundCompletedAmount, 5000);
  assert.equal(request.refundTransactionKey, 'tx-4');
  assert.equal(request.status, 'refunded');
});

test('no_refund changes only refundStatus and preserves the request status', async () => {
  const db = new FakeDb();
  db.seed('exchange_requests', 'req-no-refund', {
    type: 'return', status: 'processing', refundStatus: 'processing',
  });
  const repo = createExchangeRepository(db);
  const operation = await repo.claimOperation({
    requestId: 'req-no-refund', kind: 'refund',
    fingerprint: 'no-refund-fingerprint', idempotencyKey: 'no-refund-idem',
  });
  await repo.markRefundResult({
    requestId: 'req-no-refund', operationId: operation.operation.operationId,
    status: 'no_refund', amount: 0,
  });
  const request = db.read('exchange_requests', 'req-no-refund');
  assert.equal(request.refundStatus, 'no_refund');
  assert.equal(request.status, 'processing');
});
