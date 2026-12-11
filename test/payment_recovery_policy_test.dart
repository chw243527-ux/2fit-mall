import 'package:flutter_test/flutter_test.dart';
import 'package:twofit_mall/services/payment_recovery_policy.dart';

void main() {
  test('정상적으로 해제된 결제는 체크아웃 재시도를 허용한다', () {
    expect(
      resolvePaymentRecoveryAction(success: true, recoveryRequired: false),
      PaymentRecoveryAction.retryCheckout,
    );
  });

  test('승인 여부 확인이 필요한 결제는 주문 확인으로 보낸다', () {
    expect(
      resolvePaymentRecoveryAction(success: true, recoveryRequired: true),
      PaymentRecoveryAction.reviewOrder,
    );
  });

  test('복구 API가 실패하면 중복 결제를 막기 위해 주문 확인으로 보낸다', () {
    expect(
      resolvePaymentRecoveryAction(success: false, recoveryRequired: false),
      PaymentRecoveryAction.reviewOrder,
    );
  });
}
