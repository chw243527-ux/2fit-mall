const TERMINAL_STATUSES = new Set(['completed', 'refunded']);

const ALLOWED_TRANSITIONS = Object.freeze({
  pending: new Set(['processing', 'pending_payment']),
  pending_payment: new Set(['payment_processing', 'payment_failed']),
  payment_processing: new Set(['payment_paid', 'payment_failed']),
  payment_failed: new Set(['pending_payment']),
  payment_paid: new Set(['approved', 'processing']),
  approved: new Set(['processing', 'refund_pending', 'completed']),
  processing: new Set(['refund_pending', 'completed']),
  refund_pending: new Set(['refunded', 'payment_failed']),
  refunded: new Set(['completed']),
  completed: new Set(),
});

function canTransition(from, to) {
  if (!from || !to || from === to) return false;
  return ALLOWED_TRANSITIONS[from]?.has(to) === true;
}

function assertTransition(from, to) {
  if (!canTransition(from, to)) {
    const error = new Error(`Invalid exchange request transition: ${from} -> ${to}`);
    error.code = 'invalid-exchange-state-transition';
    throw error;
  }
  return true;
}

function canCompleteRequest({type, shippingPaymentStatus, refundStatus}) {
  const shippingReady = ['paid', 'not_required'].includes(shippingPaymentStatus);
  const refundReady = type === 'exchange'
    ? ['not_required', 'completed'].includes(refundStatus || 'not_required')
    : refundStatus === 'completed';
  return shippingReady && refundReady;
}

function isTerminalStatus(status) {
  return TERMINAL_STATUSES.has(status);
}

module.exports = {
  ALLOWED_TRANSITIONS,
  assertTransition,
  canCompleteRequest,
  canTransition,
  isTerminalStatus,
};
