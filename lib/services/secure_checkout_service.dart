import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class SecureCheckoutService {
  static const _baseUrl = 'https://us-central1-fit-mall.cloudfunctions.net';

  static Future<SecureOrderResult> createOrder({
    required List<Map<String, dynamic>> items,
    required String deliveryAddress,
    required String paymentMethod,
    String? customerName,
    String? customerPhone,
    String? customerEmail,
    String? memo,
    List<String> couponIds = const [],
    String? couponId,
    int usedPoints = 0,
  }) async {
    return _post(
      path: 'createSecureOrder',
      body: {
        'items': items,
        'deliveryAddress': deliveryAddress,
        'paymentMethod': paymentMethod,
        'customerName': customerName ?? '',
        'customerPhone': customerPhone ?? '',
        'customerEmail': customerEmail ?? '',
        'memo': memo ?? '',
        'couponIds': couponIds.isNotEmpty
            ? couponIds
            : (couponId == null || couponId.isEmpty ? <String>[] : [couponId]),
        'usedPoints': usedPoints,
      },
      parser: (data) => SecureOrderResult(
        success: data['success'] == true,
        orderId: data['orderId'] as String?,
        orderName: data['orderName'] as String?,
        amount: (data['amount'] as num?)?.toInt(),
        bankTransfer: data['bankTransfer'] == true,
        error: data['error'] as String?,
      ),
      onFailure: (message) => SecureOrderResult(success: false, error: message),
    );
  }

  static Future<SecurePaymentResult> confirmPayment({
    required String paymentKey,
    required String orderId,
    required int amount,
  }) async {
    return _post(
      path: 'confirmSecurePayment',
      body: {'paymentKey': paymentKey, 'orderId': orderId, 'amount': amount},
      parser: (data) => SecurePaymentResult(
        success: data['success'] == true,
        orderId: data['orderId'] as String?,
        paymentKey: data['paymentKey'] as String?,
        method: data['method'] as String?,
        recoveryRequired: data['recoveryRequired'] == true,
        error: data['error'] as String?,
      ),
      onFailure: (message) =>
          SecurePaymentResult(success: false, error: message),
    );
  }

  static Future<String> downloadCoupon(String couponId) async {
    return _post(
      path: 'downloadSecureCoupon',
      body: {'couponId': couponId},
      parser: (data) => data['result'] as String? ?? '',
      onFailure: (message) => message,
    );
  }

  static Future<PaymentCancellationResult> cancelPaymentIntent(
    String orderId, {
    String cancelReason = '고객 요청',
    String cancelType = 'customer_change',
  }) async {
    return _post<PaymentCancellationResult>(
      path: 'cancelSecurePayment',
      body: {
        'orderId': orderId,
        'cancelReason': cancelReason,
        'cancelType': cancelType,
      },
      parser: (data) => PaymentCancellationResult(
        success: data['success'] == true,
        alreadyCancelled: data['alreadyCancelled'] == true,
        refundPending: data['refundPending'] == true,
        notice: data['notice'] as String?,
        couponNotice: data['couponNotice'] as String?,
        noRefund: data['noRefund'] == true,
        noRefundNotice: data['noRefundNotice'] as String?,
        error: data['error'] as String?,
      ),
      onFailure: (message) =>
          PaymentCancellationResult(success: false, error: message),
    );
  }

  static Future<PaymentFailureRecoveryResult> releaseFailedPaymentIntent(
    String orderId,
  ) async {
    return _post<PaymentFailureRecoveryResult>(
      path: 'releaseFailedPaymentIntent',
      body: {'orderId': orderId},
      parser: (data) => PaymentFailureRecoveryResult(
        success: data['success'] == true,
        recoveryRequired: data['recoveryRequired'] == true,
        error: data['error'] as String?,
      ),
      onFailure: (message) =>
          PaymentFailureRecoveryResult(success: false, error: message),
    );
  }

  static Future<T> _post<T>({
    required String path,
    required Map<String, dynamic> body,
    required T Function(Map<String, dynamic>) parser,
    required T Function(String) onFailure,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return onFailure('로그인이 필요합니다.');
      }

      // 결제 서버는 폐기·만료된 토큰을 거부하므로 최신 토큰을 사용합니다.
      var token = await user.getIdToken(true);
      if (token == null || token.isEmpty) {
        return onFailure('로그인이 필요합니다.');
      }

      Future<http.Response> send(String idToken) => http
          .post(
            Uri.parse('$_baseUrl/$path'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));

      var response = await send(token);
      // 세션 갱신 지연으로 401이 반환되면 최신 토큰으로 한 번만 재시도합니다.
      if (response.statusCode == 401) {
        token = await user.getIdToken(true);
        if (token == null || token.isEmpty) {
          return onFailure('로그인이 만료되었습니다. 다시 로그인해 주세요.');
        }
        response = await send(token);
      }

      final dynamic decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
      final data = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return parser(data);
      }
      return onFailure(data['error'] as String? ?? '안전한 결제 요청 처리에 실패했습니다.');
    } catch (_) {
      return onFailure('서버 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.');
    }
  }
}

class SecureOrderResult {
  final bool success;
  final String? orderId;
  final String? orderName;
  final int? amount;
  final bool bankTransfer;
  final String? error;

  const SecureOrderResult({
    required this.success,
    this.orderId,
    this.orderName,
    this.amount,
    this.bankTransfer = false,
    this.error,
  });
}

class SecurePaymentResult {
  final bool success;
  final String? orderId;
  final String? paymentKey;
  final String? method;
  final bool recoveryRequired;
  final String? error;

  const SecurePaymentResult({
    required this.success,
    this.orderId,
    this.paymentKey,
    this.method,
    this.recoveryRequired = false,
    this.error,
  });
}

class PaymentCancellationResult {
  final bool success;
  final bool alreadyCancelled;
  final bool refundPending;
  final String? notice;
  final String? couponNotice;
  final bool noRefund;
  final String? noRefundNotice;
  final String? error;

  const PaymentCancellationResult({
    required this.success,
    this.alreadyCancelled = false,
    this.refundPending = false,
    this.notice,
    this.couponNotice,
    this.noRefund = false,
    this.noRefundNotice,
    this.error,
  });
}

class PaymentFailureRecoveryResult {
  final bool success;
  final bool recoveryRequired;
  final String? error;

  const PaymentFailureRecoveryResult({
    required this.success,
    this.recoveryRequired = false,
    this.error,
  });
}
