const STANDARD_EXCHANGE_RETURN_FEE = 5000;
const REMOTE_EXCHANGE_RETURN_FEE = 6000;
const EXCHANGE_RETURN_WINDOW_DAYS = 7;

const REMOTE_KEYWORDS = [
  '제주',
  '도서산간',
  '울릉',
  '독도',
  '백령',
  '연평',
  '대청',
  '소청',
  '거문도',
  '흑산도',
  '홍도',
  '가파도',
  '마라도',
  '비양도',
];

function normalizeAddress(value) {
  return String(value || '').trim().toLowerCase().replace(/\s+/g, ' ');
}

function extractPostalCode(value) {
  const match = normalizeAddress(value).match(/(?:^|\D)(\d{5})(?:\D|$)/);
  return match ? match[1] : '';
}

function isJejuOrRemoteAddress(address) {
  const normalized = normalizeAddress(address);
  const postalCode = extractPostalCode(normalized);
  // 대한민국 제주 우편번호는 63xxx입니다. 40xxx는 부산을 포함하므로 사용하지 않습니다.
  if (/^63\d{3}$/.test(postalCode)) return true;
  return REMOTE_KEYWORDS.some((keyword) => normalized.includes(keyword));
}

function calculateExchangeReturnShipping({ address, sellerFault }) {
  if (sellerFault === true) {
    return { fee: 0, region: 'standard', payer: 'seller' };
  }
  const remote = isJejuOrRemoteAddress(address);
  return {
    fee: remote ? REMOTE_EXCHANGE_RETURN_FEE : STANDARD_EXCHANGE_RETURN_FEE,
    region: remote ? 'jeju_remote' : 'standard',
    payer: 'customer',
  };
}

function toDate(value) {
  if (!value) return null;
  if (value instanceof Date) return value;
  if (typeof value.toDate === 'function') return value.toDate();
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function isExchangeReturnEligible(order, now = new Date()) {
  if (!order || order.orderType === 'group' || order.isGroupOrder === true) {
    return { eligible: false, reason: 'group-order-not-supported' };
  }
  if (order.purchaseConfirmed === true || order.isPurchaseConfirmed === true) {
    return { eligible: false, reason: 'purchase-confirmed' };
  }
  if (['cancelled', 'refunded', 'return_completed', 'exchange_completed'].includes(String(order.status || ''))) {
    return { eligible: false, reason: 'order-not-active' };
  }
  if (!['shipped', 'delivered'].includes(String(order.status || ''))) {
    return { eligible: false, reason: 'not-shipped' };
  }
  if (order.status === 'delivered') {
    const deliveredAt = toDate(order.deliveredAt) || toDate(order.updatedAt) || toDate(order.createdAt);
    if (!deliveredAt || now.getTime() - deliveredAt.getTime() > EXCHANGE_RETURN_WINDOW_DAYS * 24 * 60 * 60 * 1000) {
      return { eligible: false, reason: 'return-window-expired' };
    }
  }
  return { eligible: true };
}

function buildRefundSettlement({ order, shipping }) {
  const paidAmount = Math.max(0, Math.floor(Number(order?.totalAmount || order?.amount || 0)));
  const refundShippingFee = shipping.payer === 'customer' ? shipping.fee : 0;
  return {
    refundAmount: Math.max(0, paidAmount - refundShippingFee),
    refundShippingFee,
    refundStatus: 'not_started',
  };
}

module.exports = {
  STANDARD_EXCHANGE_RETURN_FEE,
  REMOTE_EXCHANGE_RETURN_FEE,
  EXCHANGE_RETURN_WINDOW_DAYS,
  extractPostalCode,
  isJejuOrRemoteAddress,
  calculateExchangeReturnShipping,
  isExchangeReturnEligible,
  buildRefundSettlement,
};
