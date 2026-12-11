enum PaymentRecoveryAction { retryCheckout, reviewOrder }

/// 결제 실패 콜백 이후 재결제를 허용할지 결정합니다.
///
/// 승인 여부를 확인할 수 없거나 서버가 실패를 반환한 경우에는
/// 중복 결제를 막기 위해 반드시 주문 확인 화면으로 보냅니다.
PaymentRecoveryAction resolvePaymentRecoveryAction({
  required bool success,
  required bool recoveryRequired,
}) {
  if (recoveryRequired || !success) {
    return PaymentRecoveryAction.reviewOrder;
  }
  return PaymentRecoveryAction.retryCheckout;
}
