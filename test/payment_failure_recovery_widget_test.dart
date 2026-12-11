import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twofit_mall/screens/payment/payment_result_screen.dart';
import 'package:twofit_mall/services/secure_checkout_service.dart';

void main() {
  Future<PaymentFailureRecoveryResult> result({
    required bool success,
    required bool recoveryRequired,
    String? error,
  }) async {
    return PaymentFailureRecoveryResult(
      success: success,
      recoveryRequired: recoveryRequired,
      error: error,
    );
  }

  Widget harness({
    required Future<PaymentFailureRecoveryResult> Function(String) resolver,
  }) {
    return MaterialApp(
      home: PaymentFailScreen(
        callbackParams: const {
          'orderId': 'ORDER-TEST-1',
          'message': '결제가 취소되었습니다.',
          'code': 'USER_CANCEL',
        },
        recoveryResolver: resolver,
      ),
      routes: {
        '/checkout': (_) => const Scaffold(body: Text('체크아웃 화면')),
        '/mypage': (_) => const Scaffold(body: Text('마이페이지 주문내역')),
      },
    );
  }

  testWidgets('복구 확인 중에는 재시도 버튼을 노출하지 않는다', (tester) async {
    final pending = Completer<PaymentFailureRecoveryResult>();
    await tester.pumpWidget(harness(resolver: (_) => pending.future));

    expect(find.text('결제 상태를 확인하고 있습니다'), findsOneWidget);
    expect(find.text('결제 다시 시도'), findsNothing);
    expect(find.text('마이페이지에서 주문 확인'), findsNothing);

    pending.complete(
      PaymentFailureRecoveryResult(success: true),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('일반 실패는 결제 다시 시도로 체크아웃에 복귀한다', (tester) async {
    await tester.pumpWidget(
      harness(
        resolver: (_) => result(success: true, recoveryRequired: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('결제 다시 시도'), findsOneWidget);
    await tester.tap(find.text('결제 다시 시도'));
    await tester.pumpAndSettle();

    expect(find.text('체크아웃 화면'), findsOneWidget);
  });

  testWidgets('복구 필요 상태에서는 재결제 대신 마이페이지로 이동한다', (tester) async {
    await tester.pumpWidget(
      harness(
        resolver: (_) => result(success: true, recoveryRequired: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('마이페이지에서 주문 확인'), findsOneWidget);
    expect(find.text('결제 다시 시도'), findsNothing);
    await tester.tap(find.text('마이페이지에서 주문 확인'));
    await tester.pumpAndSettle();

    expect(find.text('마이페이지 주문내역'), findsOneWidget);
  });
}
