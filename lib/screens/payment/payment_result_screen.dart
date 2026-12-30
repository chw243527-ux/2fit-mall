// ignore_for_file: use_build_context_synchronously
import '../../utils/theme.dart';
// payment_result_screen.dart
// 토스페이먼츠 결제 완료/실패 후 리디렉션되는 화면
// successUrl: /payment/success?paymentKey=...&orderId=...&amount=...
// failUrl:    /payment/fail?code=...&message=...&orderId=...

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/providers.dart';
import '../../services/auth_service.dart';
import '../../services/secure_checkout_service.dart';
import '../../services/payment_recovery_policy.dart';
import '../mypage/mypage_screen.dart';

// ══════════════════════════════════════════════════════════════
// 결제 성공 화면
// ══════════════════════════════════════════════════════════════
class PaymentSuccessScreen extends StatefulWidget {
  const PaymentSuccessScreen({super.key});

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen> {
  bool _isProcessing = true;
  bool _recoveryRequired = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _processSuccess();
  }

  Future<void> _processSuccess() async {
    try {
      final firebaseReady = await AuthService.waitForFirebaseInitialization(
        timeout: const Duration(seconds: 12),
      );
      if (!firebaseReady) {
        if (!mounted) return;
        setState(() {
          _isProcessing = false;
          _errorMsg = '로그인 정보를 확인하는 중입니다. 잠시 후 다시 시도해 주세요.';
        });
        return;
      }
      // URL 파라미터 파싱
      final uri = Uri.parse(Uri.base.toString());
      // 모바일 브라우저·웹뷰는 콜백을 /#/payment/success?... 형태로
      // 전달할 수 있으므로 일반 query와 fragment query를 모두 확인합니다.
      final fragmentUri = uri.fragment.isNotEmpty
          ? Uri.parse(
              uri.fragment.startsWith('/') ? uri.fragment : '/${uri.fragment}',
            )
          : null;
      final query = <String, String>{
        ...uri.queryParameters,
        if (fragmentUri != null) ...fragmentUri.queryParameters,
      };
      final paymentKey = query['paymentKey'] ?? '';
      final orderId = query['orderId'] ?? '';
      final amountStr = query['amount'] ?? '0';
      final amount = int.tryParse(amountStr) ?? 0;

      if (paymentKey.isEmpty || orderId.isEmpty) {
        setState(() {
          _isProcessing = false;
          _errorMsg = '결제 파라미터가 올바르지 않습니다.';
        });
        return;
      }

      // Firebase 서버가 결제 의도·주문 소유자·금액을 검증한 뒤 토스 승인을 수행합니다.
      final result = await SecureCheckoutService.confirmPayment(
        paymentKey: paymentKey,
        orderId: orderId,
        amount: amount,
      );

      if (!mounted) return;

      if (result.success) {
        // 주문 확정·쿠폰 사용 처리는 서버 트랜잭션에서 이미 완료되었습니다.
        // 결제 승인 응답 직후 Firestore 주문을 다시 읽어 마이페이지가
        // 이전 캐시를 표시하지 않도록 합니다.
        final user = context.read<UserProvider>().user;
        if (user != null && user.id.isNotEmpty) {
          final orderProvider = context.read<OrderProvider>();
          await orderProvider.loadUserOrders(user.id);
        }

        // 장바구니 비우기
        context.read<CartProvider>().clearCart();

        if (!mounted) return;
        setState(() => _isProcessing = false);

        // 주문완료 → 최신 주문목록이 로드된 마이페이지의 주문내역 탭 표시
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MyPageScreen()),
          (route) => false,
        );
      } else {
        setState(() {
          _isProcessing = false;
          _recoveryRequired = result.recoveryRequired;
          _errorMsg = result.recoveryRequired
              ? '결제는 승인되었습니다. 주문을 확인하는 중이므로 중복 결제하지 마세요. 잠시 후 마이페이지에서 주문 상태를 확인해 주세요.'
              : result.error ?? '결제 승인에 실패했습니다.';
        });
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMsg = '오류가 발생했습니다: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: _isProcessing
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primary),
                  SizedBox(height: 20),
                  Text(
                    '결제를 처리하고 있습니다...',
                    style: TextStyle(
                      fontSize: 16,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '잠시만 기다려주세요',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              )
            : _errorMsg != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _recoveryRequired
                        ? Icons.hourglass_top_rounded
                        : Icons.error_outline,
                    color: _recoveryRequired
                        ? AppColors.primary
                        : AppColors.error,
                    size: 64,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _recoveryRequired ? '주문 확인 중' : '결제 처리 오류',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _errorMsg!,
                    style: TextStyle(
                      color: _recoveryRequired
                          ? AppColors.textSecondary
                          : AppColors.error,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/',
                      (r) => false,
                    ),
                    child: const Text('홈으로 돌아가기'),
                  ),
                ],
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 결제 실패 화면
// ══════════════════════════════════════════════════════════════
class PaymentFailScreen extends StatefulWidget {
  final Map<String, String>? callbackParams;
  final Future<PaymentFailureRecoveryResult> Function(String)? recoveryResolver;

  const PaymentFailScreen({
    super.key,
    this.callbackParams,
    this.recoveryResolver,
  });

  @override
  State<PaymentFailScreen> createState() => _PaymentFailScreenState();
}

class _PaymentFailScreenState extends State<PaymentFailScreen> {
  bool _recoveryRequired = false;
  bool _isRecovering = true;
  bool _isRetrying = false;
  String? _errorMsg;

  Map<String, String> _callbackParams() {
    if (widget.callbackParams != null) return widget.callbackParams!;
    final uri = Uri.parse(Uri.base.toString());
    final fragment = uri.fragment.trim();
    final fragmentUri = fragment.isEmpty
        ? null
        : Uri.tryParse(fragment.startsWith('/') ? fragment : '/$fragment');
    return <String, String>{
      ...uri.queryParameters,
      if (fragmentUri != null) ...fragmentUri.queryParameters,
    };
  }

  @override
  void initState() {
    super.initState();
    _recoverFailedPayment();
  }

  Future<void> _recoverFailedPayment() async {
    final orderId = _callbackParams()['orderId'] ?? '';
    if (orderId.isEmpty) {
      if (mounted) setState(() => _isRecovering = false);
      return;
    }
    // 실패 리디렉션만으로는 토스 승인이 완료됐을 수 있으므로
    // 일반 주문 취소 API를 호출하지 않습니다.
    try {
      final resolver =
          widget.recoveryResolver ??
          SecureCheckoutService.releaseFailedPaymentIntent;
      final result = await resolver(orderId);
      if (!mounted) return;
      final action = resolvePaymentRecoveryAction(
        success: result.success,
        recoveryRequired: result.recoveryRequired,
      );
      setState(() {
        _isRecovering = false;
        _recoveryRequired = action == PaymentRecoveryAction.reviewOrder;
        _errorMsg = _recoveryRequired
            ? (result.error ??
                  '결제 상태를 확인할 수 없습니다. 중복 결제하지 말고 마이페이지에서 주문을 확인해 주세요.')
            : null;
      });
    } catch (_) {
      // 결제 상태 확인 자체가 실패하면 승인 여부를 알 수 없으므로
      // 재결제를 허용하지 않고 주문 확인 화면으로 보냅니다.
      if (!mounted) return;
      setState(() {
        _isRecovering = false;
        _recoveryRequired = true;
        _errorMsg = '결제 상태를 확인할 수 없습니다. 중복 결제하지 말고 마이페이지에서 주문을 확인해 주세요.';
      });
    }
  }

  Future<void> _retryPayment() async {
    if (_isRecovering || _isRetrying) return;
    if (_recoveryRequired) {
      Navigator.pushNamedAndRemoveUntil(context, '/mypage', (r) => false);
      return;
    }
    setState(() => _isRetrying = true);
    // 장바구니와 체크아웃 입력 상태는 결제 성공 전까지 유지되므로
    // 일반 실패는 동일한 주문 내용을 다시 확인한 뒤 재시도합니다.
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/checkout', (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    final params = _callbackParams();
    final message = params['message'] ?? '결제가 취소되었습니다.';
    final code = params['code'] ?? '';
    final displayMessage = _recoveryRequired ? (_errorMsg ?? message) : message;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _isRecovering
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(color: AppColors.primary),
                        SizedBox(height: 18),
                        Text(
                          '결제 상태를 확인하고 있습니다',
                          style: TextStyle(
                            fontSize: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          '잠시만 기다려 주세요. 중복 결제를 방지하고 있습니다.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFEBEE),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: AppColors.error,
                            size: 44,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          _recoveryRequired ? '주문 확인 중' : '결제 실패',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          displayMessage,
                          textAlign: TextAlign.center,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (!_recoveryRequired && code.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '오류 코드: $code',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 32),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    Navigator.pushNamedAndRemoveUntil(
                                      context,
                                      '/',
                                      (r) => false,
                                    ),
                                child: const Text('홈으로'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _recoveryRequired
                                  ? ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                      ),
                                      onPressed: _retryPayment,
                                      child: const Text(
                                        '마이페이지에서 주문 확인',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                    )
                                  : ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                      ),
                                      onPressed: _isRetrying
                                          ? null
                                          : _retryPayment,
                                      child: _isRetrying
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Text(
                                              '결제 다시 시도',
                                              style: TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
