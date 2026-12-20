import 'package:material_ui/material_ui.dart';
import '../../widgets/net_image.dart';
import 'package:provider/provider.dart';
import '../../utils/theme.dart';
import '../../utils/constants.dart';
import '../../utils/app_localizations.dart';
import '../../providers/providers.dart';
import '../../models/models.dart';
import '../../services/wishlist_coupon_service.dart';
import '../../services/auth_service.dart';
import '../../services/payment_service.dart';
import '../../services/secure_checkout_service.dart';
import '../../services/point_service.dart';
import '../../services/analytics_service.dart';
import '../main_screen.dart';
import '../auth/login_screen.dart';
import '../../widgets/address_search_widget.dart';
import '../../widgets/pc_layout.dart';
import '../../utils/navigation_helper.dart';
import '../../widgets/overseas_rate_sheet.dart';
import '../chat/chat_screen.dart';
import '../../utils/responsive.dart';

class CheckoutScreen extends StatefulWidget {
  final CartProvider cart;

  const CheckoutScreen({super.key, required this.cart});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  // 결제수단: 토스페이먼츠로 고정
  final String _selectedPayment = '토스페이먼츠';
  final _ordererNameController = TextEditingController();
  final _ordererPhoneController = TextEditingController();
  final _ordererEmailController = TextEditingController();
  String? _ordererNameError;
  String? _ordererPhoneError;
  String? _ordererEmailError;
  bool _ordererValidationSubmitted = false;
  final _addressController = TextEditingController();
  final _detailAddressController = TextEditingController();
  final _memoController = TextEditingController();
  // 해외 주소 전용 컨트롤러
  final _intlLine1Ctrl = TextEditingController(); // Street address
  final _intlLine2Ctrl = TextEditingController(); // Apt/Suite (선택)
  final _intlCityCtrl = TextEditingController(); // City
  final _intlStateCtrl = TextEditingController(); // State/Province
  final _intlZipCtrl = TextEditingController(); // ZIP/Postal code
  final _intlCountryCtrl = TextEditingController(); // Country
  final _ordererNameFocusNode = FocusNode();
  final _ordererPhoneFocusNode = FocusNode();
  final _ordererEmailFocusNode = FocusNode();
  final _detailAddressFocusNode = FocusNode(); // 상세주소 자동 포커스용
  bool _isProcessing = false;
  String _paymentStage = 'idle';
  bool _cartRestored = false;
  bool _isOverseas = false; // false=국내, true=해외
  String _zonecode = '';
  bool _agreedToCheckoutConditions = false;

  // 쿠폰
  final _couponCodeController = TextEditingController();
  final List<CouponModel> _appliedCoupons = [];
  bool _couponLoading = false;

  // 포인트 사용
  final _pointController = TextEditingController();
  int _usedPoints = 0; // 실제 사용할 포인트
  bool _pointInputError = false;
  bool _useAllPoints = false; // 전액사용 체크박스

  // 번역 헬퍼
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  AppLanguage get _lang => context.watch<LanguageProvider>().language;

  bool get _isReadyMadeOrder => widget.cart.items.every((item) {
    final type = item.customOptions?['orderType']?.toString() ?? '';
    return type != 'group' && type != 'additional';
  });

  bool get _hasCustomOrder => !_isReadyMadeOrder;

  bool get _hasExtendedReadyMadeSize => widget.cart.items.any((item) {
    if (!_isReadyMadeOrder) return false;
    final size = item.selectedSize.trim().toUpperCase();
    return size.isNotEmpty && !{'S', 'M', 'L', 'XL'}.contains(size);
  });

  String get _extendedReadyMadeSizeText => widget.cart.items
      .map((item) => item.selectedSize.trim().toUpperCase())
      .where((size) => size.isNotEmpty && !{'S', 'M', 'L', 'XL'}.contains(size))
      .toSet()
      .join(', ');

  String get _deliveryPeriodText {
    if (_hasCustomOrder) return '디자인 확정 후 제작·검수까지 약 14~21일 소요';
    if (_hasExtendedReadyMadeSize) {
      return '추가 사이즈($_extendedReadyMadeSizeText)는 주문 후 제작·입고까지 약 2~3주 소요';
    }
    return '결제 완료 후 재고에 따라 영업일 2~7일 소요';
  }

  @override
  void initState() {
    super.initState();
    widget.cart.ensureRestored().then((_) {
      if (mounted) setState(() => _cartRestored = true);
    });
    final user = Provider.of<UserProvider>(context, listen: false).user;
    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => const LoginScreen(redirectPath: '/cart'),
          ),
        );
      });
      return;
    }

    _ordererNameController.text = user.name;
    _ordererPhoneController.text = user.phone;
    _ordererEmailController.text = user.email;

    // 주문 저장 실패 감지 → 사용자 알림
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<OrderProvider>(
        context,
        listen: false,
      ).addListener(_onOrderSaveError);
    });

    // 단체주문 주소 자동 채우기 (customOptions.address 우선)
    String? groupAddress;
    String? groupOrdererName;
    String? groupOrdererPhone;
    String? groupOrdererEmail;
    for (final item in widget.cart.items) {
      final opts = item.customOptions;
      if (opts == null) continue;
      final t = opts['orderType'] as String? ?? '';
      if (t == 'group' || t == 'additional') {
        groupAddress = opts['address'] as String?;
        groupOrdererName = (opts['managerName'] ?? opts['manager']) as String?;
        groupOrdererPhone = opts['phone'] as String?;
        groupOrdererEmail = opts['email'] as String?;
        // 상세주소도 함께 가져오기
        final groupDetail = opts['addressDetail'] as String?;
        if (groupDetail != null && groupDetail.isNotEmpty) {
          _detailAddressController.text = groupDetail;
        }
        break;
      }
    }
    if (groupAddress != null && groupAddress.isNotEmpty) {
      _addressController.text = groupAddress;
      // ignore: unnecessary_null_comparison
    } else if (user != null) {
      // 기본 저장 배송지가 있으면 자동 채우기
      final defaultAddr =
          user.addresses.where((a) => a.isDefault).firstOrNull ??
          (user.addresses.isNotEmpty ? user.addresses.first : null);
      if (defaultAddr != null) {
        _zonecode = defaultAddr.zipCode;
        _addressController.text = defaultAddr.address1;
        _detailAddressController.text = defaultAddr.address2;
        if (defaultAddr.recipient.trim().isNotEmpty) {
          _ordererNameController.text = defaultAddr.recipient;
        }
        if (defaultAddr.phone.trim().isNotEmpty) {
          _ordererPhoneController.text = defaultAddr.phone;
        }
      } else if (user.address.isNotEmpty) {
        _addressController.text = user.address;
      }
    }
    if (groupOrdererName?.trim().isNotEmpty == true) {
      _ordererNameController.text = groupOrdererName!.trim();
    }
    if (groupOrdererPhone?.trim().isNotEmpty == true) {
      _ordererPhoneController.text = groupOrdererPhone!.trim();
    }
    if (groupOrdererEmail?.trim().isNotEmpty == true) {
      _ordererEmailController.text = groupOrdererEmail!.trim();
    }
  }

  @override
  void dispose() {
    Provider.of<OrderProvider>(
      context,
      listen: false,
    ).removeListener(_onOrderSaveError);
    _ordererNameController.dispose();
    _ordererPhoneController.dispose();
    _ordererEmailController.dispose();
    _addressController.dispose();
    _detailAddressController.dispose();
    _memoController.dispose();
    _couponCodeController.dispose();
    _pointController.dispose();
    _intlLine1Ctrl.dispose();
    _intlLine2Ctrl.dispose();
    _intlCityCtrl.dispose();
    _intlStateCtrl.dispose();
    _intlZipCtrl.dispose();
    _intlCountryCtrl.dispose();
    _ordererNameFocusNode.dispose();
    _ordererPhoneFocusNode.dispose();
    _ordererEmailFocusNode.dispose();
    _detailAddressFocusNode.dispose();
    super.dispose();
  }

  // 주문 저장 실패 감지 핸들러
  void _onOrderSaveError() {
    final orderProvider = Provider.of<OrderProvider>(context, listen: false);
    if (orderProvider.orderSaveError != null && mounted) {
      orderProvider.clearOrderSaveError();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            loc.t(
              'order_save_failed',
              '주문 저장에 실패했습니다. 고객센터에 문의하거나 다시 시도해 주세요.',
            ),
          ),
          backgroundColor: AppColors.error,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: loc.t('retry', '다시 시도'),
            textColor: Colors.white,
            onPressed: _processPayment,
          ),
        ),
      );
    }
  }

  // 쿠폰 할인액: 선택 순서대로 남은 금액에 순차 적용합니다.
  double get _couponDiscount {
    var remaining = widget.cart.total;
    var discount = 0.0;
    for (final coupon in _appliedCoupons) {
      final current = coupon.calculateDiscountAt(
        widget.cart.total,
        discountBase: remaining,
      );
      discount += current;
      remaining -= current;
    }
    return discount;
  }

  double _discountForCouponAt(int index) {
    var remaining = widget.cart.total;
    for (var i = 0; i <= index; i++) {
      final discount = _appliedCoupons[i].calculateDiscountAt(
        widget.cart.total,
        discountBase: remaining,
      );
      if (i == index) return discount;
      remaining -= discount;
    }
    return 0;
  }

  // 현재 정책은 쿠폰만 허용하며 포인트는 일시적으로 적용하지 않습니다.
  double get _pointDiscount => 0;
  double get _finalTotal =>
      (widget.cart.total - _couponDiscount - _pointDiscount).clamp(
        0,
        double.infinity,
      );

  String get _paymentStageLabel {
    switch (_paymentStage) {
      case 'restoringCart':
        return '장바구니 확인 중';
      case 'creatingOrder':
        return '주문 정보 생성 중';
      case 'openingPayment':
        return '결제창으로 이동 중';
      case 'finalizingOrder':
        return '주문 확정 중';
      case 'validating':
      default:
        return '결제 정보 확인 중';
    }
  }

  Widget _buildPaymentProgress() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Text(
          _paymentStageLabel,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    if (!_cartRestored) {
      return wrapWithPopScope(
        context,
        const Scaffold(
          backgroundColor: AppColors.background,
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (widget.cart.isEmpty) {
      return wrapWithPopScope(
        context,
        Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: Text(loc.checkoutPayment),
            backgroundColor: AppColors.primary,
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.shopping_cart_outlined,
                    size: 48,
                    color: AppColors.textHint,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.loc.t('장바구니가 비어 있습니다.', '장바구니가 비어 있습니다.'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => goBackOrHome(context),
                    child: Text(context.loc.t('장바구니로 돌아가기', '장바구니로 돌아가기')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (isPcWeb(context)) return _buildPcLayout(context);

    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(loc.checkoutPayment),
          backgroundColor: AppColors.primary,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(r.contentGutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildOrdererInfo(),
                    const SizedBox(height: 16),
                    _buildShippingInfo(),
                    const SizedBox(height: 16),
                    _buildOrderItems(),
                    const SizedBox(height: 16),
                    _buildCouponSection(),
                    const SizedBox(height: 16),
                    _buildPriceSummary(),
                    const SizedBox(height: 16),
                    _buildCheckoutConditions(),
                  ],
                ),
              ),
            ),
            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  // ── PC 전용 2컬럼 레이아웃 ──
  Widget _buildPcLayout(BuildContext context) {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.surfaceGray,
        appBar: AppBar(
          title: Text(loc.checkoutPayment),
          backgroundColor: Colors.white,
          foregroundColor: AppColors.primary,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.border),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 24,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── 좌측: 주문 입력 정보 ──
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildOrdererInfo(),
                                const SizedBox(height: 16),
                                _buildShippingInfo(),
                                const SizedBox(height: 16),
                                _buildOrderItems(),
                                const SizedBox(height: 16),
                                _buildCouponSection(),
                                const SizedBox(height: 16),
                                const SizedBox(height: 80),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 24),
                        // ── 우측: 주문 요약 + 결제 버튼 ──
                        SizedBox(
                          width: 340,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildPriceSummary(),
                              const SizedBox(height: 16),
                              _buildCheckoutConditions(),
                              const SizedBox(height: 16),
                              // 결제 버튼 (PC에서는 사이드에 위치)
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.06,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      loc.checkoutAgree,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 14),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 56,
                                      child: ElevatedButton(
                                        onPressed: _isProcessing
                                            ? null
                                            : _processPayment,
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                        child: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          child: _isProcessing
                                              ? KeyedSubtree(
                                                  key: ValueKey(_paymentStage),
                                                  child:
                                                      _buildPaymentProgress(),
                                                )
                                              : Text(
                                                  '토스페이먼츠\n${_formatPrice(_finalTotal)}원 결제',
                                                  key: const ValueKey('idle'),
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w800,
                                                    color: Colors.white,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 13,
                                          color: AppColors.textSecondary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          context
                                              .watch<LanguageProvider>()
                                              .loc
                                              .sslSecure,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        const Icon(
                                          Icons.replay_rounded,
                                          size: 13,
                                          color: AppColors.textSecondary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          context
                                              .watch<LanguageProvider>()
                                              .loc
                                              .returnIn7Days,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrdererInfo() {
    return _buildSection(
      loc.checkoutOrdererInfo,
      Column(
        children: [
          TextFormField(
            controller: _ordererNameController,
            focusNode: _ordererNameFocusNode,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            decoration: InputDecoration(
              labelText: '${loc.checkoutNameLabel} *',
              prefixIcon: const Icon(Icons.person_outline_rounded),
              errorText: _ordererNameError,
            ),
            onChanged: (_) => _onOrdererChanged('name'),
            onEditingComplete: () {
              _validateOrdererField('name');
              FocusScope.of(context).nextFocus();
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _ordererPhoneController,
            focusNode: _ordererPhoneFocusNode,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: '${loc.checkoutPhoneLabel} *',
              prefixIcon: const Icon(Icons.phone_outlined),
              errorText: _ordererPhoneError,
            ),
            onChanged: (_) => _onOrdererChanged('phone'),
            onEditingComplete: () {
              _validateOrdererField('phone');
              FocusScope.of(context).nextFocus();
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _ordererEmailController,
            focusNode: _ordererEmailFocusNode,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: loc.checkoutEmailLabel,
              prefixIcon: const Icon(Icons.email_outlined),
              errorText: _ordererEmailError,
            ),
            onChanged: (_) => _onOrdererChanged('email'),
            onEditingComplete: () {
              _validateOrdererField('email');
              FocusScope.of(context).unfocus();
            },
          ),
          const SizedBox(height: 6),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '주문서에 입력한 정보가 자동으로 입력됩니다. 필요하면 직접 수정하거나 저장된 주소록을 선택하세요.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  void _onOrdererChanged(String field) {
    if (_ordererValidationSubmitted) {
      _validateOrdererField(field);
      return;
    }
    setState(() {
      if (field == 'name') _ordererNameError = null;
      if (field == 'phone') _ordererPhoneError = null;
      if (field == 'email') _ordererEmailError = null;
    });
  }

  void _validateOrdererField(String field) {
    final name = _ordererNameController.text.trim();
    final phone = _ordererPhoneController.text.trim();
    final email = _ordererEmailController.text.trim();
    final phoneDigits = phone.replaceAll(RegExp(r'\D'), '');
    final emailValid =
        email.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
    setState(() {
      if (field == 'name') {
        _ordererNameError = name.isEmpty ? '주문자명을 입력해 주세요.' : null;
      } else if (field == 'phone') {
        _ordererPhoneError = phone.isEmpty
            ? '전화번호를 입력해 주세요.'
            : (phoneDigits.length < 7 ? '전화번호를 다시 확인해 주세요.' : null);
      } else if (field == 'email') {
        _ordererEmailError = emailValid ? null : '올바른 이메일 주소를 입력해 주세요.';
      }
    });
  }

  bool _validateOrdererInfo() {
    _ordererValidationSubmitted = true;
    _validateOrdererField('name');
    _validateOrdererField('phone');
    _validateOrdererField('email');
    final email = _ordererEmailController.text.trim();
    final nameValid = _ordererNameController.text.trim().isNotEmpty;
    final phoneValid =
        _ordererPhoneController.text
            .trim()
            .replaceAll(RegExp(r'\D'), '')
            .length >=
        7;
    final emailValid =
        email.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
    if (!nameValid || !phoneValid || !emailValid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final focusNode = !nameValid
            ? _ordererNameFocusNode
            : (!phoneValid ? _ordererPhoneFocusNode : _ordererEmailFocusNode);
        FocusScope.of(context).requestFocus(focusNode);
      });
    }
    return nameValid && phoneValid && emailValid;
  }

  Future<void> _searchAddress() async {
    final result = await showAddressSearch(context);
    if (result != null) {
      final selectedAddress = result.address.trim().isNotEmpty
          ? result.address.trim()
          : (result.roadAddress.trim().isNotEmpty
                ? result.roadAddress.trim()
                : result.jibunAddress.trim());
      if (selectedAddress.isEmpty) return;
      setState(() {
        _zonecode = result.zonecode.trim();
        _addressController.text = selectedAddress;
        // 상세주소 초기화 (새 주소 선택 시 이전 상세주소 제거)
        _detailAddressController.clear();
      });
      // 주소 선택 직후 상세주소 입력란으로 자동 포커스
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // 언어 변경 시 번역 트리거
        context.read<LanguageProvider>().triggerTranslation();

        if (mounted) {
          FocusScope.of(context).requestFocus(_detailAddressFocusNode);
        }
      });
    }
  }

  // 최종 주소 문자열 조합
  String get _finalAddress {
    if (_isOverseas) {
      final parts = [
        _intlLine1Ctrl.text.trim(),
        if (_intlLine2Ctrl.text.trim().isNotEmpty) _intlLine2Ctrl.text.trim(),
        _intlCityCtrl.text.trim(),
        if (_intlStateCtrl.text.trim().isNotEmpty) _intlStateCtrl.text.trim(),
        _intlZipCtrl.text.trim(),
        _intlCountryCtrl.text.trim(),
      ].where((s) => s.isNotEmpty).toList();
      return parts.join(', ');
    } else {
      final base = _addressController.text.trim();
      final detail = _detailAddressController.text.trim();
      return detail.isNotEmpty ? '$base $detail' : base;
    }
  }

  bool get _addressFilled {
    if (_isOverseas) {
      return _intlLine1Ctrl.text.trim().isNotEmpty &&
          _intlCityCtrl.text.trim().isNotEmpty &&
          _intlCountryCtrl.text.trim().isNotEmpty;
    } else {
      return _addressController.text.trim().isNotEmpty;
    }
  }

  Widget _buildShippingInfo() {
    return _buildSection(
      loc.checkoutShippingInfo,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 국내 / 해외 탭 ──
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceGray,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.all(3),
            child: Row(
              children: [
                _addrTab(
                  '🇰🇷  ${context.loc.t('국내_배송', '국내 배송')}',
                  !_isOverseas,
                  () => setState(() {
                    _isOverseas = false;
                  }),
                ),
                _addrTab(
                  '🌏  ${context.loc.t('해외_배송', '해외 배송')}',
                  _isOverseas,
                  () => setState(() {
                    _isOverseas = true;
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── 해외 배송 안내 배너 ──
          if (_isOverseas) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.info.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                children: [
                  // 상단: 안내 문구
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: AppColors.info,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            context.loc.t(
                              '해외_배송비_국가별_상이_안내',
                              '해외 배송비는 국가 및 무게에 따라 상이합니다.\n정확한 배송비는 채팅상담으로 확인해 주세요.',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.info,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 하단: 버튼 2개
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Row(
                      children: [
                        // 요금표 보기
                        Expanded(
                          child: GestureDetector(
                            onTap: _showOverseasShippingRates,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.info.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.table_chart_outlined,
                                    size: 12,
                                    color: AppColors.info,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    context.loc.t('국가별_요금표_보기', '국가별 요금표'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.info,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // 채팅상담
                        Expanded(
                          child: GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ChatScreen(),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(
                                color: AppColors.info,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    context.loc.t('채팅상담', '채팅상담'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // ── 국내 주소 ──
          if (!_isOverseas) ...[
            _buildDomesticAddress(),
          ] else ...[
            _buildOverseasAddress(),
          ],

          const SizedBox(height: 10),
          // ── 배송 메모 ──
          TextFormField(
            controller: _memoController,
            decoration: InputDecoration(
              labelText: loc.checkoutShippingMemo,
              hintText: loc.checkoutShippingMemoHint,
              prefixIcon: const Icon(Icons.notes_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _addrTab(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : [],
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
              color: active ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  // 국내 주소 입력
  Widget _buildDomesticAddress() {
    final hasAddress = _addressController.text.isNotEmpty;
    final user = context.watch<UserProvider>().user;
    final savedList = user?.addresses ?? [];

    return Column(
      children: [
        // ── 저장된 배송지 버튼 (1개 이상 있을 때만 표시) ──
        if (savedList.isNotEmpty) ...[
          GestureDetector(
            onTap: () => _showSavedAddressSheet(savedList),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F4FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF0064FF).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.bookmark_rounded,
                    color: Color(0xFF0064FF),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${context.loc.t('저장된_배송지', '저장된 배송지')} ${savedList.length}${context.loc.t('개', '개')}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0064FF),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF0064FF),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  context.loc.t('또는_새_주소_입력', '또는 새 주소 입력'),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (savedList.isEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 2),
              child: Text(
                context.loc.t(
                  '주소록_안내',
                  '저장된 배송지가 없습니다. 주소를 검색한 뒤 이 주소 저장하기를 눌러 주소록에 추가할 수 있습니다.',
                ),
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ),
          ),
        ],

        // ── 카카오 주소 검색 버튼 ──
        GestureDetector(
          onTap: _searchAddress,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hasAddress ? AppColors.primary : AppColors.border,
                width: hasAddress ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  color: hasAddress
                      ? AppColors.primary
                      : AppColors.textSecondary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: hasAddress
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_zonecode.isNotEmpty)
                              Text(
                                '[$_zonecode]',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF0064FF),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            Text(
                              _addressController.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                            if (_detailAddressController.text.isNotEmpty)
                              Text(
                                _detailAddressController.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                          ],
                        )
                      : Text(
                          loc.checkoutAddressSearch,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    loc.checkoutSearch,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // ── 상세주소 ──
        TextFormField(
          controller: _detailAddressController,
          focusNode: _detailAddressFocusNode,
          decoration: InputDecoration(
            hintText: hasAddress
                ? loc.checkoutDetailAddressHint
                : loc.checkoutDetailAddressSearch,
            prefixIcon: const Icon(Icons.home_rounded),
            enabled: hasAddress,
            filled: true,
            fillColor: hasAddress ? Colors.white : AppColors.surfaceGray,
          ),
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
        ),
        // ── 이 주소 저장 버튼 (주소 입력된 경우) ──
        if (hasAddress) ...[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _saveCurrentAddress,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.bookmark_add_outlined,
                    size: 16,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    context.loc.t('이_주소_저장하기', '이 주소 저장하기'),
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ── 저장된 배송지 바텀시트 ──
  void _showSavedAddressSheet(List<AddressModel> savedList) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SavedAddressSheet(
        addresses: savedList,
        onSelect: (addr) {
          setState(() {
            _zonecode = addr.zipCode;
            _addressController.text = addr.address1;
            _detailAddressController.text = addr.address2;
            if (addr.recipient.trim().isNotEmpty) {
              _ordererNameController.text = addr.recipient;
            }
            if (addr.phone.trim().isNotEmpty) {
              _ordererPhoneController.text = addr.phone;
            }
            _ordererNameError = null;
            _ordererPhoneError = null;
            _ordererEmailError = null;
          });
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.loc.t('배송지가_적용되었습니다', '배송지와 주문자 정보가 적용되었습니다.'),
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && addr.address2.isEmpty) {
              FocusScope.of(context).requestFocus(_detailAddressFocusNode);
            }
          });
        },
        onDelete: (addr) async {
          final user = context.read<UserProvider>().user;
          if (user == null) return;
          final updated = user.addresses.where((a) => a.id != addr.id).toList();
          context.read<UserProvider>().updateAddresses(updated);
          await AuthService.updateAddresses(user.email, updated);
        },
        onSetDefault: (addr) async {
          final user = context.read<UserProvider>().user;
          if (user == null) return;
          final updated = user.addresses.map((a) {
            return AddressModel(
              id: a.id,
              label: a.label,
              recipient: a.recipient,
              phone: a.phone,
              zipCode: a.zipCode,
              address1: a.address1,
              address2: a.address2,
              isDefault: a.id == addr.id,
            );
          }).toList();
          context.read<UserProvider>().updateAddresses(updated);
          await AuthService.updateAddresses(user.email, updated);
        },
      ),
    );
  }

  // ── 현재 입력된 주소 저장 ──
  Future<void> _saveCurrentAddress() async {
    final user = context.read<UserProvider>().user;
    if (user == null) return;
    final addr1 = _addressController.text.trim();
    if (addr1.isEmpty) return;

    final recipient = _ordererNameController.text.trim().isNotEmpty
        ? _ordererNameController.text.trim()
        : user.name;
    final phone = _ordererPhoneController.text.trim().isNotEmpty
        ? _ordererPhoneController.text.trim()
        : user.phone;

    // 같은 주소라도 주문자명·전화번호 조합이 다르면 별도 배송지로 저장합니다.
    final alreadyExists = user.addresses.any(
      (a) =>
          a.address1 == addr1 &&
          a.address2 == _detailAddressController.text.trim() &&
          a.recipient == recipient &&
          a.phone == phone,
    );
    if (alreadyExists) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('이미 저장된 주소입니다', '이미 저장된 주소입니다')),
            backgroundColor: AppColors.textSecondary,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    if (user.addresses.length >= 10) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.loc.t(
                '배송지는_최대_10개까지_저장할_수_있습니다',
                '배송지는 최대 10개까지 저장할 수 있습니다.',
              ),
            ),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    final newAddr = AddressModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      label: context.loc.t('배송지', '배송지'),
      recipient: recipient,
      phone: phone,
      zipCode: _zonecode,
      address1: addr1,
      address2: _detailAddressController.text.trim(),
      isDefault: user.addresses.isEmpty,
    );

    final updated = [...user.addresses, newAddr];
    context.read<UserProvider>().updateAddresses(updated);
    await AuthService.updateAddresses(user.email, updated);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.bookmark_added_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(context.loc.t('배송지가 저장되었습니다', '배송지가 저장되었습니다')),
            ],
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // 해외 주소 입력
  Widget _buildOverseasAddress() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 안내 배너
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFE3F2FD),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF90CAF9)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: AppColors.info,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.checkoutEnglishAddress,
                  style: const TextStyle(fontSize: 12, color: AppColors.info),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _intlField(
          'Street Address *',
          _intlLine1Ctrl,
          hint: '123 Main St',
          required: true,
        ),
        const SizedBox(height: 8),
        _intlField('Apt / Suite / Floor (선택)', _intlLine2Ctrl, hint: 'Apt 4B'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _intlField(
                'City *',
                _intlCityCtrl,
                hint: 'New York',
                required: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _intlField('State / Province', _intlStateCtrl, hint: 'NY'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: _intlField(
                'ZIP / Postal Code',
                _intlZipCtrl,
                hint: '10001',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: _intlField(
                'Country *',
                _intlCountryCtrl,
                hint: 'United States',
                required: true,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _intlField(
    String label,
    TextEditingController ctrl, {
    String hint = '',
    bool required = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            text: label.replaceAll(' *', ''),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
            children: required
                ? const [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: AppColors.error),
                    ),
                  ]
                : [],
          ),
        ),
        const SizedBox(height: 4),
        TextFormField(
          controller: ctrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.border, fontSize: 13),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
      ],
    );
  }

  // 단체주문 여부 및 옵션 빠른 접근
  // ignore: unused_element
  bool get _isGroupOrder => widget.cart.items.any((item) {
    final t = item.customOptions?['orderType'] as String? ?? '';
    return t == 'group' || t == 'additional';
  });

  Map<String, dynamic>? get _groupOrderOpts {
    for (final item in widget.cart.items) {
      final t = item.customOptions?['orderType'] as String? ?? '';
      if (t == 'group' || t == 'additional') return item.customOptions;
    }
    return null;
  }

  Widget _buildGroupOrderBanner() {
    final opts = _groupOrderOpts;
    if (opts == null) return const SizedBox.shrink();
    final teamName = opts['teamName'] as String? ?? '';
    final persons = (opts['persons'] as List?)?.length ?? opts['totalCount'];
    final isAdditional = opts['orderType'] == 'additional';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isAdditional
              ? [const Color(0xFF1B5E20), const Color(0xFF388E3C)]
              : [AppColors.primaryLight, AppColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            isAdditional
                ? Icons.add_circle_outline_rounded
                : Icons.groups_rounded,
            color: Colors.white,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAdditional ? context.loc.t('추가제작 주문', '추가제작 주문') : '단체주문',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (teamName.isNotEmpty)
                  Text(
                    '팀명: $teamName${persons != null ? ') · $persons명' : ''}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              isAdditional ? context.loc.t('추가', '추가') : '단체',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 단체주문 기본정보 상세 카드
  Widget _buildGroupOrderInfoCard() {
    final opts = _groupOrderOpts;
    if (opts == null) return const SizedBox.shrink();

    // 단체주문서의 최신 인쇄 옵션 문구와 동일하게 표시합니다.
    // 싱글렛·싱글렛 세트는 5개, 라운드티는 앞의 4개를 사용하고,
    // 그 외 카테고리는 0번(색상변경)만 사용합니다.
    final printTypeLabels = [
      context.loc.t('디자인_유지_색상_변경', '디자인 유지 + 색상 변경'),
      context.loc.t('디자인_유지_단체명_색상_변경', '디자인 유지 + 단체명 + 색상 변경'),
      context.loc.t('디자인_변경_단체명_색상_변경', '디자인 변경 + 단체명 + 색상 변경'),
      context.loc.t('디자인_유지_색상_단체명_이름_후면', '디자인 유지 + 색상변경 + 단체명 + 이름(후면)'),
      context.loc.t('디자인_변경_색상_단체명_이름_후면', '디자인 변경 + 색상변경 + 단체명 + 이름(후면)'),
    ];
    final printType = opts['printType'] as int? ?? 0;
    final printLabel = printType < printTypeLabels.length
        ? printTypeLabels[printType]
        : context.loc.t('알_수_없음', '알 수 없음');

    final teamName = opts['teamName'] as String? ?? '';
    final manager = opts['manager'] as String? ?? '';
    final phone =
        opts['phone'] as String? ?? opts['userPhone'] as String? ?? '';
    final email =
        opts['email'] as String? ?? opts['userEmail'] as String? ?? '';
    final address = opts['address'] as String? ?? '';
    final addressDetail = opts['addressDetail'] as String? ?? '';
    final fullAddress = [
      address,
      addressDetail,
    ].where((s) => s.isNotEmpty).join(' ');
    final mainColor = opts['mainColor'] as String? ?? '';
    final fabric =
        opts['fabric'] as String? ?? opts['fabricType'] as String? ?? '';
    final waistband = opts['waistbandOption'] as String? ?? '';
    final exclusive = opts['exclusive'] as bool? ?? false;
    final persons = (opts['persons'] as List?) ?? [];
    final totalCount = opts['totalCount'] as int? ?? persons.length;
    final memo = opts['memo'] as String? ?? '';
    final isAdditional = opts['orderType'] == 'additional';

    // 팀원 명단 요약 (최대 5명 표시)
    final previewPersons = persons.take(5).toList();
    final moreCount = persons.length - 5;

    Widget infoRow(IconData icon, String label, String value, {Color? color}) {
      if (value.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 14, color: AppColors.primary),
            const SizedBox(width: 8),
            SizedBox(
              width: 72,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color ?? AppColors.primary,
                ),
                overflow: TextOverflow.visible,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 헤더
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.07),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isAdditional
                      ? Icons.add_circle_outline_rounded
                      : Icons.groups_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  isAdditional
                      ? context.loc.t('추가제작 기본정보', '추가제작 기본정보')
                      : '단체주문 기본정보',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
                const Spacer(),
                if (totalCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$totalCount명',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // 정보 목록
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (teamName.isNotEmpty)
                  infoRow(
                    Icons.group_work_rounded,
                    context.loc.t('단체명', '단체명'),
                    teamName,
                  ),
                if (manager.isNotEmpty)
                  infoRow(
                    Icons.person_outline_rounded,
                    context.loc.t('담당자', '담당자'),
                    manager,
                  ),
                if (phone.isNotEmpty)
                  infoRow(
                    Icons.phone_outlined,
                    context.loc.t('연락처', '연락처'),
                    phone,
                  ),
                if (email.isNotEmpty)
                  infoRow(
                    Icons.email_outlined,
                    context.loc.t('이메일', '이메일'),
                    email,
                  ),
                if (fullAddress.isNotEmpty)
                  infoRow(
                    Icons.location_on_outlined,
                    context.loc.t('배송_주소', '배송 주소'),
                    fullAddress,
                  ),
                infoRow(
                  Icons.print_rounded,
                  context.loc.t('인쇄타입', '인쇄타입'),
                  printLabel,
                  color: AppColors.primaryLight,
                ),
                if (mainColor.isNotEmpty)
                  infoRow(
                    Icons.palette_outlined,
                    context.loc.t('색상', '색상'),
                    mainColor,
                  ),
                if (fabric.isNotEmpty)
                  infoRow(
                    Icons.texture_rounded,
                    context.loc.t('원단', '원단'),
                    fabric,
                  ),
                if (waistband.isNotEmpty)
                  infoRow(
                    Icons.style_rounded,
                    context.loc.t('허리밴드', '허리밴드'),
                    waistband,
                  ),
                if (exclusive)
                  infoRow(
                    Icons.star_rounded,
                    context.loc.t('독점_디자인', '독점 디자인'),
                    context.loc.t(
                      '1년간_동일_디자인_색상_미판매_1년_후_NEXTR몰_단독_판매',
                      '1년간 동일 디자인/색상 미판매 · 1년 후 NEXTR몰 단독 판매',
                    ),
                    color: AppColors.primary,
                  ),
                if (memo.isNotEmpty)
                  infoRow(Icons.notes_rounded, context.loc.t('메모', '메모'), memo),
                // 팀원 명단 요약
                if (persons.isNotEmpty) ...[
                  const Divider(height: 16),
                  Row(
                    children: [
                      const Icon(
                        Icons.people_alt_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${context.loc.t('팀원_명단', '팀원 명단')} (${persons.length}명)',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 팀원 요약 칩
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...previewPersons.map((p) {
                        final m = p as Map;
                        final name = m['name']?.toString() ?? '';
                        final top = m['topSize']?.toString() ?? '';
                        final bot = m['bottomSize']?.toString() ?? '';
                        final gender = m['gender']?.toString() ?? '';
                        final label = name.isNotEmpty
                            ? '$name ($top/$bot)'
                            : '${m['index'] ?? ''}번 $gender ($top/$bot)';
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: gender == context.loc.t('남', '남')
                                ? const Color(0xFFE3F2FD)
                                : const Color(0xFFFCE4EC),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            label.trim(),
                            style: TextStyle(
                              fontSize: 11,
                              color: gender == context.loc.t('남', '남')
                                  ? AppColors.info
                                  : const Color(0xFFC62828),
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }),
                      if (moreCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceGray,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '+ $moreCount명 더보기',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderItems() {
    return _buildSection(
      loc.orderItemsCount(widget.cart.items.length),
      Column(
        children: [
          _buildGroupOrderBanner(),
          _buildGroupOrderInfoCard(),
          ...widget.cart.items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // SizedBox로 감싸서 tight constraint 전달 → NetImage(_WebImage Stack) 올바른 렌더링
                  SizedBox(
                    width: 60,
                    height: 60,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: item.product.images.isNotEmpty
                          ? NetImage(
                              item.product.images.first,
                              width: 60,
                              height: 60,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              color: AppColors.border,
                              child: const Icon(
                                Icons.image_not_supported_outlined,
                                color: Colors.grey,
                                size: 24,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.product.localizedName(_lang),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${item.selectedColor} / ${item.selectedSize} × ${item.quantity}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (item.extraPrice > 0)
                          Text(
                            loc.extraPriceLabel(_formatPrice(item.extraPrice)),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${_formatPrice(item.totalPrice)}원',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (item.extraPrice > 0)
                        Text(
                          '(단가 ${_formatPrice(item.unitPrice)}원)',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildPaymentMethod() {
    return _buildSection(
      loc.paymentMethod,
      Column(
        children: [
          ...AppConstants.paymentMethods.map((method) {
            final isSelected = _selectedPayment == method;
            return GestureDetector(
              onTap: null, // 결제수단 고정 (토스페이먼츠)
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.05)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.border,
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textHint,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    _buildPaymentIcon(method),
                    const SizedBox(width: 8),
                    Text(
                      method,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          // ── 무통장입금 선택 시 즉시 안내문구 ──
          if (_selectedPayment == context.loc.t('무통장입금', '무통장입금') ||
              _selectedPayment.contains(context.loc.t('무통장', '무통장')))
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFFCA28), width: 1.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.account_balance_rounded,
                    size: 16,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.loc.t(
                            '무통장입금_시_반드시_담당자_이름으로_입금해_주세요',
                            '무통장입금 시 반드시 담당자 이름으로 입금해 주세요',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.warning,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.loc.t(
                            '입금자명_주문자명_다를_경우_지연_24시간',
                            '• 입금자명이 주문자명과 다를 경우 입금 확인이 지연될 수 있습니다.\n• 주문 완료 후 표시되는 계좌로 24시간 이내 입금해 주세요.',
                          ),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF795548),
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaymentIcon(String method) {
    IconData icon;
    Color color;
    switch (method) {
      case '카카오페이': // KakaoPay
        icon = Icons.chat_rounded;
        color = const Color(0xFFFFE500);
        break;
      case '신용/체크카드': // Credit card
        icon = Icons.credit_card_rounded;
        color = AppColors.primary;
        break;
      case '무통장입금': // Bank transfer
        icon = Icons.account_balance_rounded;
        color = AppColors.success;
        break;
      case '네이버페이': // NaverPay
        icon = Icons.search_rounded;
        color = const Color(0xFF03C75A);
        break;
      default:
        icon = Icons.payment_rounded;
        color = AppColors.accent;
    }
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(icon, size: 16, color: color),
    );
  }

  Widget _buildPriceSummary() {
    final subtotal = widget.cart.subtotal;
    final shippingFee = widget.cart.shippingFee;
    const threshold = 300000.0;
    final isFreeShipping = shippingFee == 0;
    final remaining = (threshold - subtotal).clamp(0.0, threshold);
    final progress = (subtotal / threshold).clamp(0.0, 1.0);
    // 해외 배송 여부
    final isOverseas = _isOverseas;

    return _buildSection(
      loc.paymentAmountTitle,
      Column(
        children: [
          // ── 무료배송 진행바 ──
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isFreeShipping
                  ? AppColors.success.withValues(alpha: 0.07)
                  : AppColors.info.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isFreeShipping
                    ? AppColors.success.withValues(alpha: 0.3)
                    : AppColors.info.withValues(alpha: 0.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isFreeShipping
                          ? Icons.local_shipping_rounded
                          : Icons.local_shipping_outlined,
                      size: 16,
                      color: isFreeShipping
                          ? AppColors.success
                          : AppColors.info,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isOverseas
                            ? context.loc.t('해외_배송비_안내_뱃지', '🌏 해외 배송비는 국가별 상이')
                            : isFreeShipping
                            ? context.loc.t('무료배송_조건_달성', '🎉 무료배송 조건 달성!')
                            : '${_formatPrice(remaining)}${context.loc.t('원_더_담으면_무료배송', '원 더 담으면 무료배송!')}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isFreeShipping
                              ? AppColors.success
                              : AppColors.info,
                        ),
                      ),
                    ),
                    Text(
                      loc.freeShippingThreshold,
                      style: TextStyle(
                        fontSize: 10,
                        color: isFreeShipping
                            ? const Color(0xFF4CAF50)
                            : const Color(0xFF90A4AE),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // 진행바
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: AppColors.border,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isFreeShipping
                          ? AppColors.success
                          : const Color(0xFF1E88E5),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      loc.currentAmountLabel(_formatPrice(subtotal)),
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      loc.freeShippingThreshold,
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _buildPriceRow(loc.productAmount, subtotal),
          // 쿠폰 할인
          for (var i = 0; i < _appliedCoupons.length; i++)
            _buildPriceRow(
              context.loc.t('쿠폰_할인', '쿠폰 할인 (${_appliedCoupons[i].name})'),
              -_discountForCouponAt(i),
              isDiscount: true,
            ),
          // 포인트 할인
          if (_usedPoints > 0)
            _buildPriceRow(
              '포인트 사용 (-${_formatPrice(_usedPoints.toDouble())}P)',
              -_pointDiscount,
              isDiscount: true,
            ),
          // 배송비 행 (무료배송 시 강조 / 해외 시 국가별 상이 안내)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  loc.shippingFeeLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                Row(
                  children: [
                    if (isOverseas) ...[
                      // 해외: 요금표 보기 버튼
                      GestureDetector(
                        onTap: _showOverseasShippingRates,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.info,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.table_chart_outlined,
                                size: 11,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                context.loc.t('요금표', '요금표'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        context.loc.t('별도_안내', '별도 안내'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.info,
                        ),
                      ),
                    ] else ...[
                      if (isFreeShipping) ...[
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            loc.freeShippingThreshold,
                            style: const TextStyle(
                              fontSize: 9,
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      Text(
                        isFreeShipping
                            ? loc.freeLabel
                            : '${_formatPrice(shippingFee)}${context.loc.t('원', '원')}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: isFreeShipping
                              ? AppColors.success
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                loc.finalPayment,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${_formatPrice(_finalTotal)}원',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── 해외 배송비 요금표 모달 (공용 위젯 위임) ──
  void _showOverseasShippingRates() => showOverseasRateSheet(context);

  // ─── 쿠폰 섹션 ────────────────────────────────────────────────

  // ── 포인트 사용 섹션 (향후 재활성화를 위해 보존) ─────────────
  // ignore: unused_element
  Widget _buildPointSection() {
    final pointBalance = context.watch<PointProvider>().balance;
    const minUse = PointService.minUsePoints; // 10,000
    // 최대 사용 가능: 쿠폰 적용 후 상품금액의 99% & 보유잔액 중 작은 값
    final maxUsable = ((widget.cart.total - _couponDiscount) * 0.99)
        .floor()
        .clamp(0, pointBalance);
    final canUse = pointBalance >= minUse && maxUsable >= minUse;

    return _buildSection(
      '포인트 사용',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 보유 포인트 + 기준 안내 ──────────────────────────
          Row(
            children: [
              const Icon(
                Icons.stars_rounded,
                color: Color(0xFFFF6D00),
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                '보유 포인트: ${_formatPrice(pointBalance.toDouble())}P',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (!canUse)
                Text(
                  '${_formatPrice(minUse.toDouble())}P 이상부터 사용',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),

          // ── 기준 포인트 미달 → 입력줄 숨김 ──────────────────
          if (canUse) ...[
            const SizedBox(height: 10),

            // 전액사용 체크박스
            GestureDetector(
              onTap: _usedPoints > 0
                  ? null // 이미 적용 중이면 체크박스 비활성
                  : () {
                      setState(() {
                        _useAllPoints = !_useAllPoints;
                        if (_useAllPoints) {
                          _pointController.text = maxUsable.toString();
                          _pointInputError = false;
                        } else {
                          _pointController.clear();
                        }
                      });
                    },
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: (_useAllPoints && _usedPoints == 0)
                          ? const Color(0xFFFF6D00)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: (_useAllPoints && _usedPoints == 0)
                            ? const Color(0xFFFF6D00)
                            : AppColors.border,
                        width: 1.5,
                      ),
                    ),
                    child: (_useAllPoints && _usedPoints == 0)
                        ? const Icon(Icons.check, size: 14, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '전액사용  (최대 ${_formatPrice(maxUsable.toDouble())}P)',
                    style: TextStyle(
                      fontSize: 13,
                      color: _usedPoints > 0
                          ? AppColors.border
                          : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // 입력 필드 + 적용/취소 버튼
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _pointController,
                    keyboardType: TextInputType.number,
                    enabled: _usedPoints == 0,
                    onChanged: (v) {
                      // 직접 입력 시 전액사용 체크 해제
                      if (_useAllPoints) setState(() => _useAllPoints = false);
                      if (_pointInputError) {
                        setState(() => _pointInputError = false);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: '사용할 포인트 직접 입력',
                      prefixIcon: const Icon(
                        Icons.stars_rounded,
                        color: Color(0xFFFF6D00),
                        size: 20,
                      ),
                      suffixText: 'P',
                      errorText: _pointInputError
                          ? '${_formatPrice(minUse.toDouble())}P 이상 ${_formatPrice(maxUsable.toDouble())}P 이하'
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      filled: true,
                      fillColor: _usedPoints > 0
                          ? AppColors.surfaceGray
                          : Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _usedPoints > 0
                        // 취소
                        ? () => setState(() {
                            _usedPoints = 0;
                            _useAllPoints = false;
                            _pointController.clear();
                            _pointInputError = false;
                          })
                        // 적용
                        : () {
                            final raw =
                                int.tryParse(
                                  _pointController.text
                                      .replaceAll(',', '')
                                      .trim(),
                                ) ??
                                0;
                            if (raw < minUse || raw > maxUsable) {
                              setState(() => _pointInputError = true);
                              return;
                            }
                            setState(() {
                              _usedPoints = raw;
                              _pointInputError = false;
                            });
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _usedPoints > 0
                          ? AppColors.textSecondary
                          : const Color(0xFFFF6D00),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    child: Text(
                      _usedPoints > 0 ? '취소' : '적용',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // 적용 완료 배너
            if (_usedPoints > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFFF6D00).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFFFF6D00),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_formatPrice(_usedPoints.toDouble())}P 적용  ·  -${_formatPrice(_usedPoints.toDouble())}원 할인',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ] else ...[
            // 기준 포인트 미달 → 안내 메시지만 표시 (입력줄 숨김)
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                '포인트는 ${_formatPrice(minUse.toDouble())}P 이상 보유 시 사용할 수 있습니다.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCouponSection() {
    final allCoupons = context.watch<CouponProvider>().validCoupons;
    final orderTotal = widget.cart.total;
    final appliedIds = _appliedCoupons.map((c) => c.id).toSet();
    final canStackWithCurrent = CouponModel.canStack(_appliedCoupons);
    final usableCoupons = allCoupons
        .where((coupon) => orderTotal >= coupon.minOrderAmount)
        .toList();
    final unusableCoupons = allCoupons
        .where((coupon) => orderTotal < coupon.minOrderAmount)
        .toList();

    return _buildSection(
      '쿠폰 할인',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (allCoupons.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.local_activity_outlined,
                    color: AppColors.border,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Text(
                    '보유한 유효 쿠폰이 없습니다',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (_appliedCoupons.isNotEmpty) ...[
              if (_appliedCoupons.any((coupon) => coupon.isEvent))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    border: Border.all(color: const Color(0xFFFFCC80)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: Color(0xFFE65100),
                      ),
                      SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '이벤트성 쿠폰은 주문 취소 또는 환불 시 복구되지 않습니다.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: Color(0xFFE65100),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ...List.generate(_appliedCoupons.length, (index) {
                final coupon = _appliedCoupons[index];
                final discount = _discountForCouponAt(index);
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: AppColors.success.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.success,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${coupon.name} · -${_formatPrice(discount)}원',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.success,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        onPressed: () => _removeCoupon(coupon),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        color: AppColors.textSecondary,
                        tooltip: '쿠폰 해제',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                );
              }),
              if (_appliedCoupons.length > 1)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _clearCoupons,
                    child: const Text('적용 쿠폰 모두 해제'),
                  ),
                ),
              if (!canStackWithCurrent)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    '현재 쿠폰은 단독 사용만 가능합니다. 다른 쿠폰을 추가하려면 먼저 해제해 주세요.',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
            Text(
              _appliedCoupons.isEmpty ? '사용할 쿠폰 선택' : '추가할 쿠폰 선택',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            ...usableCoupons.map((coupon) {
              final selected = appliedIds.contains(coupon.id);
              final canSelect =
                  selected ||
                  (_appliedCoupons.isEmpty ||
                      (canStackWithCurrent && coupon.isStackable));
              return CheckboxListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                controlAffinity: ListTileControlAffinity.leading,
                value: selected,
                onChanged: canSelect ? (_) => _toggleCoupon(coupon) : null,
                activeColor: AppColors.primary,
                title: Text(
                  '${coupon.name}  (-${_formatPrice(coupon.calculateDiscount(orderTotal))}원)',
                  style: TextStyle(
                    fontSize: 13,
                    color: canSelect
                        ? AppColors.textPrimary
                        : AppColors.textHint,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  coupon.isStackable ? '중복 사용 가능' : '단독 사용만 가능',
                  style: TextStyle(
                    fontSize: 11,
                    color: coupon.isStackable
                        ? const Color(0xFF1565C0)
                        : AppColors.textSecondary,
                  ),
                ),
              );
            }),
            if (unusableCoupons.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text(
                '최소 주문금액 미달',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
              ...unusableCoupons.map(
                (coupon) => ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: const Icon(
                    Icons.local_activity_outlined,
                    size: 18,
                    color: AppColors.border,
                  ),
                  title: Text(
                    '${coupon.name} (${_formatPrice(coupon.minOrderAmount)}원 이상)',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textHint,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  '코드 직접 입력',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _couponCodeController,
                  enabled: !_couponLoading,
                  decoration: const InputDecoration(
                    hintText: '쿠폰 코드 입력',
                    prefixIcon: Icon(Icons.local_activity_rounded, size: 20),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _couponLoading ? null : _applyCoupon,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  child: _couponLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          '적용',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _applyCoupon() async {
    final code = _couponCodeController.text.trim();
    if (code.isEmpty) return;
    setState(() => _couponLoading = true);
    try {
      final coupon = await CouponService.validateCode(code);
      if (!mounted) return;
      if (coupon == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('유효하지_않은_쿠폰', '유효하지 않은 쿠폰 코드입니다.')),
            backgroundColor: AppColors.error,
          ),
        );
      } else if (!coupon.isValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('만료된_쿠폰', '만료되었거나 이미 사용된 쿠폰입니다.')),
            backgroundColor: AppColors.error,
          ),
        );
      } else if (widget.cart.total < coupon.minOrderAmount) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.loc.t(
                '최소_주문금액_미달',
                '최소 주문 금액 ${_formatPrice(coupon.minOrderAmount)}원 이상일 때 사용할 수 있습니다.',
              ),
            ),
            backgroundColor: AppColors.error,
          ),
        );
      } else if (_appliedCoupons.any((c) => c.id == coupon.id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('이미 적용된 쿠폰입니다.'),
            backgroundColor: AppColors.error,
          ),
        );
      } else if (!CouponModel.canStack([..._appliedCoupons, coupon])) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('중복 사용 허용으로 설정된 쿠폰끼리만 함께 사용할 수 있습니다.'),
            backgroundColor: AppColors.error,
          ),
        );
      } else {
        setState(() {
          _appliedCoupons.add(coupon);
          _couponCodeController.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('쿠폰_적용됨', '쿠폰이 적용되었습니다!')),
            backgroundColor: AppColors.success,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _couponLoading = false);
    }
  }

  void _toggleCoupon(CouponModel coupon) {
    if (_appliedCoupons.any((c) => c.id == coupon.id)) {
      _removeCoupon(coupon);
      return;
    }
    if (!CouponModel.canStack([..._appliedCoupons, coupon])) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('중복 사용 허용으로 설정된 쿠폰끼리만 함께 사용할 수 있습니다.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    setState(() => _appliedCoupons.add(coupon));
  }

  void _removeCoupon(CouponModel coupon) {
    setState(() => _appliedCoupons.removeWhere((c) => c.id == coupon.id));
  }

  void _clearCoupons() {
    setState(() {
      _appliedCoupons.clear();
      _couponCodeController.clear();
    });
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Text(
              context.watch<LanguageProvider>().loc.checkoutAgree,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _isProcessing ? null : _processPayment,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
                backgroundColor: AppColors.primary,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _isProcessing
                    ? KeyedSubtree(
                        key: ValueKey(_paymentStage),
                        child: _buildPaymentProgress(),
                      )
                    : Text(
                        '토스페이먼츠로 ${_formatPrice(_finalTotal)}원 결제하기',
                        key: const ValueKey('idle'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckoutConditions() {
    return _buildSection(
      '결제 전 거래조건 확인',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCheckoutConditionRow(
            Icons.local_shipping_outlined,
            '배송 안내',
            _deliveryPeriodText,
          ),
          if (_hasExtendedReadyMadeSize) ...[
            const SizedBox(height: 8),
            _buildCheckoutConditionRow(
              Icons.straighten_outlined,
              '추가 사이즈 안내',
              '기성품 기본 사이즈(S·M·L·XL) 외 사이즈는 주문 후 제작·입고 상품으로 약 2~3주가 소요됩니다.',
            ),
          ],
          const SizedBox(height: 8),
          _buildCheckoutConditionRow(
            Icons.payments_outlined,
            '결제 금액',
            '상품금액·배송비·할인 적용 후 최종 결제금액 ${_formatPrice(_finalTotal)}원',
          ),
          const SizedBox(height: 8),
          _buildCheckoutConditionRow(
            Icons.assignment_return_outlined,
            '교환·반품·환불',
            '기성품은 수령 후 7일 이내 신청할 수 있으며, 상품 불량·오제작·오배송은 예외적으로 처리됩니다.',
          ),
          const SizedBox(height: 8),
          _buildCheckoutConditionRow(
            Icons.info_outline_rounded,
            '배송비 안내',
            '도서산간 지역은 추가 운임이 발생할 수 있고, 반품 사유에 따라 배송비 부담 주체가 달라질 수 있습니다.',
          ),
          if (_hasCustomOrder) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.2),
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.design_services_outlined,
                    size: 17,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '주문제작 상품은 디자인 확정 후 제작이 시작됩니다. 제작 착수 후에는 단순 변심·사이즈 변경·개인 사유에 의한 청약철회가 제한될 수 있습니다. 단, 상품 불량·오제작·오배송은 관련 기준에 따라 교환·환불됩니다.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              value: _agreedToCheckoutConditions,
              onChanged: _isProcessing
                  ? null
                  : (value) => setState(
                      () => _agreedToCheckoutConditions = value ?? false,
                    ),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                '주문제작 기간과 제작 착수 후 청약철회 제한 내용을 확인했습니다.',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCheckoutConditionRow(
    IconData icon,
    String title,
    String description,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: AppColors.textPrimary,
              ),
              children: [
                TextSpan(
                  text: '$title: ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: description),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSection(String title, Widget content) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          content,
        ],
      ),
    );
  }

  Widget _buildPriceRow(String label, double price, {bool isDiscount = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            isDiscount
                ? '-${_formatPrice(-price)}원'
                : price == 0
                ? loc.checkoutPaymentFree
                : '${_formatPrice(price)}원',
            style: TextStyle(
              fontSize: 13,
              color: isDiscount
                  ? AppColors.success
                  : price == 0
                  ? AppColors.success
                  : AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ─── 결제하기 버튼 클릭 ─────────────────────────────────────
  Future<void> _processPayment() async {
    if (_isProcessing) return;
    try {
      await _runPaymentFlow();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _paymentStage = 'idle';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('결제를 준비하는 중 문제가 발생했습니다. 다시 시도해 주세요.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _runPaymentFlow() async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _paymentStage = 'validating';
    });
    if (_hasCustomOrder && !_agreedToCheckoutConditions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('주문제작 상품의 제작기간과 청약철회 제한 내용을 확인해 주세요.'),
          backgroundColor: AppColors.error,
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }
    // 주소 미입력 체크
    if (!_addressFilled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isOverseas
                ? context.loc.t(
                    'street_address_city_country는_필',
                    'Street Address, City, Country는 필수입니다.',
                  )
                : loc.checkoutNoAddress,
          ),
          backgroundColor: AppColors.error,
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }

    final user = Provider.of<UserProvider>(context, listen: false).user;

    // 비로그인 상태 주문 차단
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.t('login_required_to_order', '주문하려면 먼저 로그인해 주세요.')),
          backgroundColor: AppColors.error,
          action: SnackBarAction(
            label: loc.t('login', '로그인'),
            textColor: Colors.white,
            onPressed: () {
              Navigator.of(context).pushNamed('/login');
            },
          ),
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }

    if (!_validateOrdererInfo()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('주문자 정보를 확인해 주세요.'),
          backgroundColor: AppColors.error,
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }

    final customerName = _ordererNameController.text.trim();
    final customerPhone = _ordererPhoneController.text.trim();
    final customerEmail = _ordererEmailController.text.trim().isNotEmpty
        ? _ordererEmailController.text.trim()
        : user.email;
    if (customerName.isEmpty || customerPhone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.loc.t('주문자_이름과_전화번호를_입력해_주세요', '주문자 이름과 전화번호를 입력해 주세요.'),
          ),
          backgroundColor: AppColors.error,
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }

    // 새로고침 직후에는 로컬 장바구니 복원이 끝난 뒤 결제를 준비합니다.
    setState(() => _paymentStage = 'restoringCart');
    await widget.cart.ensureRestored();
    if (!mounted || widget.cart.items.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.loc.t('장바구니가_비어_있습니다', '장바구니가 비어 있습니다. 상품을 다시 담아 주세요.'),
            ),
          ),
        );
        setState(() => _isProcessing = false);
      }
      return;
    }

    // 서버가 상품 가격·배송비·쿠폰·포인트를 다시 계산하고 결제 의도를 생성합니다.
    setState(() => _paymentStage = 'creatingOrder');
    final secureOrder = await SecureCheckoutService.createOrder(
      items: widget.cart.items
          .map(
            (item) => {
              'productId': item.product.id,
              'size': item.selectedSize,
              'color': item.selectedColor,
              'quantity': item.quantity,
              'customOptions': item.customOptions,
            },
          )
          .toList(),
      deliveryAddress: _finalAddress,
      paymentMethod: _selectedPayment,
      customerName: customerName,
      customerPhone: customerPhone,
      memo: _memoController.text.trim(),
      couponIds: _appliedCoupons.map((coupon) => coupon.id).toList(),
      usedPoints: 0,
    );
    if (!mounted) return;
    if (!secureOrder.success ||
        secureOrder.orderId == null ||
        secureOrder.amount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(secureOrder.error ?? '주문 준비에 실패했습니다.'),
          backgroundColor: AppColors.error,
        ),
      );
      setState(() => _isProcessing = false);
      return;
    }

    AnalyticsService.logBeginCheckout(
      totalValue: secureOrder.amount!.toDouble(),
      items: widget.cart.items
          .map(
            (item) => {
              'item_id': item.product.id,
              'item_name': item.product.name,
              'price': item.unitPrice,
              'quantity': item.quantity,
              'item_category': item.product.category,
            },
          )
          .toList(),
    );

    // 무통장입금은 서버에서 검증된 대기 주문을 생성한 뒤 주문 내역으로 이동합니다.
    if (secureOrder.bankTransfer) {
      setState(() => _paymentStage = 'finalizingOrder');
      widget.cart.clearCart();
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil('/mypage', (route) => false);
      return;
    }

    // 카드·간편결제는 서버가 발급한 주문 ID·금액으로만 토스 결제 화면을 엽니다.
    setState(() => _paymentStage = 'openingPayment');
    await Navigator.pushNamed(
      context,
      '/payment/checkout',
      arguments: PaymentCheckoutArgs(
        orderId: secureOrder.orderId!,
        orderName: secureOrder.orderName ?? 'NEXTR 주문',
        amount: secureOrder.amount!,
        customerName: customerName,
        customerEmail: customerEmail,
        customerPhone: customerPhone,
        deliveryAddress: _finalAddress,
        selectedPayment: _selectedPayment,
        couponIds: _appliedCoupons.map((coupon) => coupon.id).toList(),
        couponDiscount: _couponDiscount,
        usedPoints: 0,
        pointDiscount: _pointDiscount,
      ),
    );
    // 결제 취소·뒤로가기 후 Checkout으로 돌아오면 재결제할 수 있어야 합니다.
    if (mounted) {
      setState(() {
        _isProcessing = false;
        _paymentStage = 'idle';
      });
    }
  }

  // ─── 주문완료 전체화면 ────────────────────────────────────────
  // ignore: unused_element
  void _showOrderCompleteScreen(OrderModel order) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => _OrderCompleteScreen(order: order)),
    );
  }

  String _formatPrice(double price) {
    return price.toInt().toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 토스페이먼츠 결제 다이얼로그 (실제 쇼핑몰 UI)
// ══════════════════════════════════════════════════════════════
class _TossPaymentDialog extends StatefulWidget {
  final String orderId;
  final String orderName;
  final int amount;
  final String customerName;
  final String paymentMethod;

  const _TossPaymentDialog({
    required this.orderId,
    required this.orderName,
    required this.amount,
    required this.customerName,
    required this.paymentMethod,
  });

  @override
  State<_TossPaymentDialog> createState() => _TossPaymentDialogState();
}

class _TossPaymentDialogState extends State<_TossPaymentDialog> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // 단계: 0=입력, 1=처리중, 2=완료, 3=실패
  int _step = 0;
  String? _errorMsg;

  // 카드 입력 컨트롤러
  final _cardNumCtrl = TextEditingController(text: '4330-0000-0000-0000');
  final _expiryCtrl = TextEditingController(text: '12/26');
  final _pwCtrl = TextEditingController(text: '00');
  final _birthCtrl = TextEditingController(text: '000101');

  @override
  void dispose() {
    _cardNumCtrl.dispose();
    _expiryCtrl.dispose();
    _pwCtrl.dispose();
    _birthCtrl.dispose();
    super.dispose();
  }

  String get _amtFmt => widget.amount.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );

  Future<void> _pay() async {
    setState(() {
      _step = 1;
      _errorMsg = null;
    });

    // 실제 결제 승인 시뮬레이션 (토스 API 연동 시 여기서 호출)
    await Future.delayed(const Duration(milliseconds: 1800));

    // 테스트: 카드번호가 올바른 테스트 번호면 성공
    final cardNum = _cardNumCtrl.text.replaceAll('-', '').replaceAll(' ', '');
    if (cardNum.length == 16) {
      setState(() => _step = 2);
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.pop(context, true);
    } else {
      setState(() {
        _step = 3;
        _errorMsg = loc.checkoutCardInvalid;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(),
            _buildOrderSummary(),
            const Divider(height: 1, color: AppColors.border),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Padding(
                key: ValueKey(_step),
                padding: const EdgeInsets.all(20),
                child: _step == 1
                    ? _buildProcessing()
                    : _step == 2
                    ? _buildSuccess()
                    : _buildCardForm(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 헤더
  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: Color(0xFF0064FF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(
              Icons.lock_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              TossConfig.isLiveMode
                  ? loc.checkoutPayment
                  : loc.checkoutTestPayment,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
          if (!TossConfig.isLiveMode)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'TEST',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
          if (_step == 0) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => Navigator.pop(context, false),
              child: const Icon(
                Icons.close_rounded,
                color: Colors.white70,
                size: 22,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // 주문 요약
  Widget _buildOrderSummary() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: const Color(0xFFF8F9FA),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.orderName,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  widget.orderId,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$_amtFmt${loc.wonUnit}',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }

  // 카드 입력 폼
  Widget _buildCardForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 테스트 안내 배너 (테스트 모드에서만 표시)
        if (!TossConfig.isLiveMode) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFD54F)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.testPaymentNotice,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.warning,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 결제수단 뱃지
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF0064FF), width: 1.5),
            borderRadius: BorderRadius.circular(10),
            color: const Color(0xFFF0F5FF),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.credit_card_rounded,
                color: Color(0xFF0064FF),
                size: 22,
              ),
              const SizedBox(width: 10),
              Text(
                widget.paymentMethod,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0064FF),
                  fontSize: 14,
                ),
              ),
              const Spacer(),
              const Text(
                'Visa / Master',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 카드번호
        _buildField(
          loc.checkoutCardNumberLabel,
          _cardNumCtrl,
          hint: '1234-5678-9012-3456',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildField(
                loc.checkoutExpiryLabel,
                _expiryCtrl,
                hint: 'MM/YY',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildField(
                loc.checkoutPwLabel,
                _pwCtrl,
                hint: '••',
                obscure: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildField(
          loc.checkoutBirthLabel,
          _birthCtrl,
          hint: 'YYMMDD',
          keyboardType: TextInputType.number,
        ),

        if (_errorMsg != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEBEE),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEF9A9A)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(
                      color: AppColors.error,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),

        // 결제 버튼
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _pay,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0064FF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_rounded, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  '$_amtFmt원 결제하기',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              loc.cancel,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // 결제중 화면
  Widget _buildProcessing() {
    return SizedBox(
      height: 160,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              color: Color(0xFF0064FF),
              strokeWidth: 3,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            loc.checkoutProcessing,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            loc.checkoutPleaseWait,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // 결제완료 화면
  Widget _buildSuccess() {
    return SizedBox(
      height: 160,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFF00C853),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_rounded,
              color: Colors.white,
              size: 34,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            loc.checkoutPaymentApproved,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            loc.checkoutOrderReceived,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    String hint = '',
    bool obscure = false,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          obscureText: obscure,
          keyboardType: keyboardType,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.border, fontSize: 13),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFF0064FF), width: 2),
            ),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 주문완료 전체화면
// ══════════════════════════════════════════════════════════════
class _OrderCompleteScreen extends StatelessWidget {
  final OrderModel order;

  const _OrderCompleteScreen({required this.order});

  String _fmt(double v) => v.toInt().toString().replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );

  @override
  Widget build(BuildContext context) {
    final loc = context.watch<LanguageProvider>().loc;
    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              // ── 상단 완료 배너 ──
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 40),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primary, Color(0xFF16213E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: const BoxDecoration(
                        color: Color(0xFF00C853),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 48,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      loc.checkoutOrderComplete,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        order.id,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // ── 주문 상품 목록 ──
              _card(
                title: loc.checkoutOrderedItems,
                child: Column(
                  children: order.items
                      .map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: [
                              Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  color: AppColors.border,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.checkroom_rounded,
                                  color: AppColors.textSecondary,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.productName,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item.color} / ${item.size} · ${item.quantity}개',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${_fmt(item.price * item.quantity)}원',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),

              const SizedBox(height: 10),

              // ── 배송 정보 ──
              _card(
                title: loc.checkoutShippingInfo,
                child: Column(
                  children: [
                    _infoRow(loc.checkoutRecipient, order.userName),
                    _infoRow(loc.checkoutPhoneLabel, order.userPhone),
                    _infoRow(
                      loc.checkoutAddressLabel,
                      order.userAddress,
                      multiLine: true,
                    ),
                    if (order.memo != null && order.memo!.isNotEmpty)
                      _infoRow(loc.checkoutDeliveryMemo, order.memo!),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // ── 결제 정보 ──
              _card(
                title: loc.checkoutPaymentInfo,
                child: Column(
                  children: [
                    _priceRow(
                      loc.productAmount,
                      order.totalAmount +
                          (order.shippingFee) -
                          order.shippingFee,
                    ),
                    _priceRow(
                      loc.cartShipping,
                      order.shippingFee,
                      sub: order.shippingFee == 0
                          ? loc.checkoutPaymentFree
                          : null,
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          loc.cartTotal,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${_fmt(order.totalAmount)}원',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          loc.payMethod,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          order.paymentMethod,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // ── 포인트 적립 예정 안내 (개인 일반주문만) ──
              if (order.orderType == 'personal')
                Builder(
                  builder: (ctx) {
                    final earnedPt = (order.totalAmount * 0.01).floor();
                    // ignore: unused_local_variable
                    final loc2 = ctx.watch<LanguageProvider>().loc;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF6F00), Color(0xFFFFCA28)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.stars_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ctx.loc.t('포인트_적립_예정', '포인트 적립 예정'),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    '+${earnedPt.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')} P',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    ctx.loc.t(
                                      '구매금액_1%_적립_마이페이지_확인',
                                      '구매금액의 1% 자동 적립 · 마이페이지 > 포인트에서 확인',
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

              const SizedBox(height: 10),

              // ── 배송 안내 ──
              _card(
                title: loc.checkoutDeliveryGuide,
                child: Column(
                  children: [
                    _guideRow(Icons.schedule_rounded, loc.checkoutDeliveryDays),
                    _guideRow(
                      Icons.local_shipping_rounded,
                      context.loc.t(
                        '한진택배 · 배송조회는 마이페이지에서',
                        '한진택배 · 배송조회는 마이페이지에서',
                      ),
                    ),
                    _guideRow(
                      Icons.support_agent_rounded,
                      loc.checkoutKakaoInquiry,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // ── 버튼 ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () {
                          // MainScreen으로 돌아가서 마이페이지(주문내역) 탭으로
                          Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(
                              builder: (_) => const MainScreen(initialIndex: 3),
                            ),
                            (route) => false,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          loc.checkoutViewOrders,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () {
                          // 홈으로 이동
                          Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(
                              builder: (_) => const MainScreen(),
                            ),
                            (route) => false,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          loc.checkoutShopContinue,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {bool multiLine = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: multiLine
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceRow(String label, double price, {String? sub}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            sub ?? '${_fmt(price)}원',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: sub != null ? AppColors.success : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _guideRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 무통장입금 전용 다이얼로그
// ══════════════════════════════════════════════════════════════
// ignore: unused_element
class _BankTransferDialog extends StatelessWidget {
  final String orderId;
  final String orderName;
  final int amount;
  final String customerName;

  const _BankTransferDialog({
    required this.orderId,
    required this.orderName,
    required this.amount,
    required this.customerName,
  });

  // ── 🏦 실제 입금 계좌 정보 ── (여기만 수정하면 됩니다)
  static const String _bankName = '새마을금고';
  static const String _accountNo = '9003-29-9657740';
  static const String _accountHolder = '최혜원';
  static const String _depositDeadline = '24시간 이내';

  String get _amtFmt => amount.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── 헤더 ──
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                color: AppColors.success,
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.account_balance_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.loc.t('무통장입금_안내', '무통장입금 안내'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context, false),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── 주문 정보 ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F9FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          orderName,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          orderId,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$_amtFmt원',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 입금 계좌 정보 ──
                  Text(
                    context.loc.t('입금_계좌', '입금 계좌'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FFF0),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.success, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        _infoRow(
                          context.loc.t('은행', '은행'),
                          _bankName,
                          isBold: true,
                        ),
                        const SizedBox(height: 8),
                        _infoRow(
                          context.loc.t('계좌번호', '계좌번호'),
                          _accountNo,
                          isBold: true,
                          highlight: true,
                        ),
                        const SizedBox(height: 8),
                        _infoRow(context.loc.t('예금주', '예금주'), _accountHolder),
                        const SizedBox(height: 8),
                        _infoRow(
                          context.loc.t('입금기한', '입금기한'),
                          _depositDeadline,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ── 입금자명 안내 ──
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8E1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFFD54F)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.loc.t('입금_시_주의사항', '입금 시 주의사항'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.warning,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                context.loc.t(
                                  '입금_안내_주의사항',
                                  '• 입금자명을 반드시 "$customerName"으로 입력해 주세요.\n• 입금 확인 후 주문이 처리됩니다 (영업일 기준 1일 이내).\n• 기한 내 미입금 시 주문이 자동 취소됩니다.',
                                ),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF795548),
                                  height: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── 확인 버튼 ──
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        context.loc.t('입금_정보_확인_완료_주문하기', '입금 정보 확인 완료 → 주문하기'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(
                        context.loc.t('취소', '취소'),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(
    String label,
    String value, {
    bool isBold = false,
    bool highlight = false,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: highlight ? 16 : 13,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
              color: highlight ? const Color(0xFF1B5E20) : AppColors.primary,
              letterSpacing: highlight ? 1.2 : 0,
            ),
          ),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════
// 저장된 배송지 바텀시트
// ════════════════════════════════════════════
class _SavedAddressSheet extends StatefulWidget {
  final List<AddressModel> addresses;
  final void Function(AddressModel) onSelect;
  final void Function(AddressModel) onDelete;
  final void Function(AddressModel) onSetDefault;

  const _SavedAddressSheet({
    required this.addresses,
    required this.onSelect,
    required this.onDelete,
    required this.onSetDefault,
  });

  @override
  State<_SavedAddressSheet> createState() => _SavedAddressSheetState();
}

class _SavedAddressSheetState extends State<_SavedAddressSheet> {
  late List<AddressModel> _list;

  @override
  void initState() {
    super.initState();
    _list = List.from(widget.addresses);
    _list.sort((a, b) => b.isDefault ? 1 : (a.isDefault ? -1 : 0));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 4),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.bookmark_rounded,
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.loc.t('저장된_배송지', '저장된 배송지'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 22),
                  onPressed: () => Navigator.pop(context),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Flexible(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              shrinkWrap: true,
              itemCount: _list.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: AppColors.surfaceGray),
              itemBuilder: (_, i) => _buildAddressItem(_list[i]),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildAddressItem(AddressModel addr) {
    return InkWell(
      onTap: () => widget.onSelect(addr),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 2, right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: addr.isDefault
                    ? AppColors.primary
                    : AppColors.surfaceGray,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                addr.isDefault ? context.loc.t('기본', '기본') : addr.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: addr.isDefault
                      ? Colors.white
                      : AppColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (addr.zipCode.isNotEmpty)
                    Text(
                      '[${addr.zipCode}]',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF0064FF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  Text(
                    addr.address1,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (addr.address2.isNotEmpty)
                    Text(
                      addr.address2,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '${addr.recipient}  ${addr.phone}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
              padding: EdgeInsets.zero,
              itemBuilder: (_) => [
                if (!addr.isDefault)
                  PopupMenuItem(
                    value: 'default',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(context.loc.t('기본 배송지로 설정', '기본 배송지로 설정')),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: AppColors.error,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.loc.t('삭제', '삭제'),
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ],
                  ),
                ),
              ],
              onSelected: (val) {
                if (val == 'delete') {
                  setState(() => _list.removeWhere((a) => a.id == addr.id));
                  widget.onDelete(addr);
                } else if (val == 'default') {
                  setState(() {
                    for (final a in _list) {
                      a.isDefault = a.id == addr.id;
                    }
                  });
                  widget.onSetDefault(addr);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
