const assert = require('node:assert/strict');
const test = require('node:test');
const {
  calculateExchangeReturnShipping,
  isJejuOrRemoteAddress,
  isExchangeReturnEligible,
  buildRefundSettlement,
} = require('../exchange_shipping_policy');

test('일반 지역 고객 귀책은 왕복 5,000원', () => {
  assert.deepEqual(calculateExchangeReturnShipping({ address: '06236 서울 강남구', sellerFault: false }), {
    fee: 5000, region: 'standard', payer: 'customer',
  });
});

test('제주 우편번호와 주소는 6,000원', () => {
  assert.equal(isJejuOrRemoteAddress('63243 제주특별자치도 제주시'), true);
  assert.equal(calculateExchangeReturnShipping({ address: '63243 제주 제주시', sellerFault: false }).fee, 6000);
});

test('부산 40xxx는 제주·도서산간으로 오인하지 않음', () => {
  assert.equal(isJejuOrRemoteAddress('48000 부산광역시 남구'), false);
  assert.equal(calculateExchangeReturnShipping({ address: '48000 부산광역시 남구', sellerFault: false }).fee, 5000);
});

test('도서산간 대표 키워드는 6,000원', () => {
  assert.equal(calculateExchangeReturnShipping({ address: '경상북도 울릉군 울릉읍', sellerFault: false }).fee, 6000);
});

test('회사 귀책은 지역과 무관하게 무료', () => {
  assert.deepEqual(calculateExchangeReturnShipping({ address: '63243 제주', sellerFault: true }), {
    fee: 0, region: 'standard', payer: 'seller',
  });
});

test('반품 환불액은 고객 부담 왕복 배송비를 차감', () => {
  assert.deepEqual(buildRefundSettlement({ order: { totalAmount: 100000 }, shipping: { fee: 6000, payer: 'customer' } }), {
    refundAmount: 94000, refundShippingFee: 6000, refundStatus: 'not_started',
  });
});

test('배송완료 7일 초과·구매확정·단체주문은 신청 불가', () => {
  const now = new Date('2026-12-13T00:00:00Z');
  const base = { status: 'delivered', deliveredAt: new Date('2026-12-10T00:00:00Z') };
  assert.equal(isExchangeReturnEligible(base, now).eligible, true);
  assert.equal(isExchangeReturnEligible({ ...base, deliveredAt: new Date('2026-12-01T00:00:00Z') }, now).eligible, false);
  assert.equal(isExchangeReturnEligible({ ...base, purchaseConfirmed: true }, now).eligible, false);
  assert.equal(isExchangeReturnEligible({ ...base, orderType: 'group' }, now).eligible, false);
});
