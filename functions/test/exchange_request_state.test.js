const test = require('node:test');
const assert = require('node:assert/strict');

const {
  assertTransition,
  canCompleteRequest,
  canTransition,
  isTerminalStatus,
} = require('../exchange_request_state');

test('customer-fault shipping payment follows pending_payment -> payment_processing -> payment_paid', () => {
  assert.equal(canTransition('pending_payment', 'payment_processing'), true);
  assert.equal(canTransition('payment_processing', 'payment_paid'), true);
  assert.equal(canTransition('pending_payment', 'completed'), false);
});

test('failed payment can be retried but terminal requests cannot move', () => {
  assert.equal(canTransition('payment_processing', 'payment_failed'), true);
  assert.equal(canTransition('payment_failed', 'pending_payment'), true);
  assert.equal(canTransition('completed', 'processing'), false);
  assert.equal(isTerminalStatus('completed'), true);
});

test('invalid transitions throw a stable error code', () => {
  assert.throws(
    () => assertTransition('pending_payment', 'completed'),
    {code: 'invalid-exchange-state-transition'},
  );
});

test('completion requires verified shipping payment and return refund settlement', () => {
  assert.equal(canCompleteRequest({
    type: 'exchange',
    shippingPaymentStatus: 'paid',
    refundStatus: 'not_required',
  }), true);
  assert.equal(canCompleteRequest({
    type: 'return',
    shippingPaymentStatus: 'paid',
    refundStatus: 'pending',
  }), false);
  assert.equal(canCompleteRequest({
    type: 'return',
    shippingPaymentStatus: 'not_required',
    refundStatus: 'completed',
  }), true);
});
