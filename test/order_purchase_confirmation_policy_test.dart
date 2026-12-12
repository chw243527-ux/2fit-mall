import 'package:flutter_test/flutter_test.dart';
import 'package:twofit_mall/models/models.dart';

OrderModel _deliveredAt(DateTime deliveredAt) => OrderModel(
  id: 'ORD-AUTO-CONFIRM',
  userId: 'user-1',
  userName: '테스트 사용자',
  userPhone: '010-0000-0000',
  userAddress: '서울시',
  items: <OrderItem>[],
  totalAmount: 100000,
  paymentMethod: '카드',
  status: OrderStatus.delivered,
  createdAt: deliveredAt,
  deliveredAt: deliveredAt,
);

void main() {
  test('배송완료 후 7일 전에는 자동 구매확정하지 않는다', () {
    final order = _deliveredAt(
      DateTime.now().subtract(const Duration(days: 6, hours: 23)),
    );

    expect(order.isAutoConfirmDue, isFalse);
    expect(order.isPurchaseConfirmed, isFalse);
  });

  test('배송완료 후 7일이 지나면 자동 구매확정 대상으로 판정한다', () {
    final order = _deliveredAt(
      DateTime.now().subtract(const Duration(days: 7, minutes: 1)),
    );

    expect(order.isAutoConfirmDue, isTrue);
    expect(order.isPurchaseConfirmed, isTrue);
  });

  test('수동 구매확정 상태는 배송일과 무관하게 구매확정이다', () {
    final order = _deliveredAt(
      DateTime.now(),
    ).copyWith(status: OrderStatus.purchaseConfirmed);

    expect(order.isPurchaseConfirmed, isTrue);
  });
}
