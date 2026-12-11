import 'package:flutter_test/flutter_test.dart';

import 'package:twofit_mall/models/models.dart';

void main() {
  test('취소된 단체주문은 이전 상담 상태보다 주문 취소를 우선 표시한다', () {
    final order = OrderModel(
      id: 'GRP_STATUS_DISPLAY_TEST',
      userId: 'status-display-test-user',
      userName: '상태 표시 테스트 사용자',
      userPhone: '010-0000-0000',
      userAddress: '서울시',
      items: const [],
      totalAmount: 680000,
      paymentMethod: '카드',
      status: OrderStatus.cancelled,
      orderType: 'group',
      createdAt: DateTime(2026, 12, 12),
      customOptions: const {'consultationStatus': 'in_progress'},
      paymentStatus: 'refunded',
    );

    expect(order.displayStatusLabel, '주문 취소');
  });
}
