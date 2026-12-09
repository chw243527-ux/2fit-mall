import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../services/auth_service.dart';
import '../models/models.dart';
import '../utils/app_localizations.dart';
import '../services/order_service.dart';
import '../services/email_service.dart';
import '../services/wishlist_coupon_service.dart';
import '../services/product_service.dart';
import '../services/category_service.dart';
import '../services/review_service.dart';
import '../services/translation_service.dart';
import '../services/size_profile_service.dart';
import '../services/banner_service.dart';
import '../services/point_service.dart';
import '../services/personal_storage_scope.dart';

// ── 언어 Provider ──────────────────────────────────────
class LanguageProvider extends ChangeNotifier
    implements LanguageProviderBridge {
  static const _kLangKey = 'selected_language';
  AppLanguage _language = AppLanguage.korean;
  Timer? _translateTimer;
  bool _isTranslating = false;

  AppLanguage get language => _language;
  @override
  AppLocalizations get loc => AppLocalizations(_language);
  bool get isTranslating => _isTranslating;

  LanguageProvider() {
    _loadSavedLanguage();
  }

  Future<void> _loadSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_kLangKey);
      if (code != null) {
        final found = AppLanguage.values
            .where((l) => l.code == code)
            .firstOrNull;
        if (found != null && found != _language) {
          if (found == AppLanguage.korean) {
            _language = found;
            notifyListeners();
          } else {
            // 저장된 외국어 복원: pending 키 등록 대기 후 번역
            _language = found;
            notifyListeners();
            _schedulePendingTranslations(
              delay: const Duration(milliseconds: 600),
            );
          }
        }
      }
    } catch (_) {}
  }

  void setLanguage(AppLanguage lang) {
    if (_language == lang) return;
    _saveLanguage(lang);
    if (lang == AppLanguage.korean) {
      // 한국어 전환은 캐시 초기화 불필요 — 즉시 반영
      AppLocalizations.clearCache();
      _language = lang;
      notifyListeners();
      return;
    }
    // ── 외국어 전환: 현재 등록된 모든 키를 먼저 번역 완료 후 한 번만 UI 갱신 ──
    _preTranslateAll(lang);
  }

  /// 언어 전환 시 현재 화면의 모든 키를 미리 번역 후 단 한 번 notifyListeners()
  Future<void> _preTranslateAll(AppLanguage lang) async {
    if (_isTranslating) {
      // 이전 번역 진행 중이면 취소하고 새 언어로 재시작
      _translateTimer?.cancel();
      _isTranslating = false;
    }
    _isTranslating = true;
    AppLocalizations.clearCache();
    final langCode = lang.code.toLowerCase();

    // 현재 등록된 모든 한국어 키 스냅샷
    final allTexts = Map<String, String>.from(AppLocalizations.allKoreanTexts);

    // 20개씩 병렬 처리 (MyMemory rate limit 여유)
    const batchSize = 20;
    final keys = allTexts.keys.toList();
    for (int i = 0; i < keys.length; i += batchSize) {
      final batch = keys.skip(i).take(batchSize).toList();
      await Future.wait(
        batch.map((key) async {
          final korean = allTexts[key]!;
          if (korean.isEmpty) return;
          if (AppLocalizations.isCached(key, langCode)) return;
          try {
            final translated = await TranslationService.translateSingle(
              korean,
              langCode,
            );
            if (translated != null && translated.isNotEmpty) {
              AppLocalizations.cacheTranslation(key, langCode, translated);
            }
          } catch (_) {}
        }),
      );
    }

    // 모든 번역 완료 후 언어 변경 + 단 한 번 UI 갱신
    _language = lang;
    _isTranslating = false;
    notifyListeners();

    // 이후 새로 진입하는 화면의 pending 키도 처리 (짧은 딜레이)
    _schedulePendingTranslations(delay: const Duration(milliseconds: 300));
  }

  /// 외부(화면)에서 번역 트리거 가능 — initState, 페이지 진입 시 호출
  void triggerTranslation() {
    if (_language == AppLanguage.korean) return;
    _schedulePendingTranslations(delay: const Duration(milliseconds: 80));
  }

  // 백그라운드 번역 스케줄러 (신규 pending 키용)
  void _schedulePendingTranslations({
    Duration delay = const Duration(milliseconds: 150),
  }) {
    _translateTimer?.cancel();
    _translateTimer = Timer(delay, () async {
      await _processNewPendingTranslations();
    });
  }

  /// 새로 등록된 pending 키만 처리 (페이지 전환 후 추가 키용)
  Future<void> _processNewPendingTranslations() async {
    if (_isTranslating) return;
    final langCode = _language.code.toLowerCase();
    final pending = AppLocalizations.pendingKeys
        .where((e) => e.endsWith(':$langCode'))
        .toList();
    if (pending.isEmpty) return;

    _isTranslating = true;
    try {
      const batchSize = 20;
      for (int i = 0; i < pending.length; i += batchSize) {
        final batch = pending.skip(i).take(batchSize).toList();
        await Future.wait(
          batch.map((entry) async {
            final key = entry.substring(0, entry.lastIndexOf(':'));
            final korean = AppLocalizations.koreanFor(key);
            if (korean == null || korean.isEmpty) return;
            if (AppLocalizations.isCached(key, langCode)) return;
            try {
              final translated = await TranslationService.translateSingle(
                korean,
                langCode,
              );
              if (translated != null && translated.isNotEmpty) {
                AppLocalizations.cacheTranslation(key, langCode, translated);
              }
            } catch (_) {
              AppLocalizations.removePending(key, langCode);
            }
          }),
        );
      }
    } finally {
      _isTranslating = false;
      notifyListeners();
    }
  }

  Future<void> _saveLanguage(AppLanguage lang) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLangKey, lang.code);
    } catch (_) {}
  }

  @override
  void dispose() {
    _translateTimer?.cancel();
    super.dispose();
  }
}

class CartProvider extends ChangeNotifier {
  final List<CartItem> _items = [];
  StreamSubscription<List<ProductModel>>? _productsSubscription;
  StreamSubscription<User?>? _authSubscription;
  late final Future<void> _restoration;
  Future<void> _persistQueue = Future<void>.value();
  String? _storageScope;

  CartProvider() {
    _restoration = _restoreCart();
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      (_) => _reloadForCurrentAccount(),
    );
    _productsSubscription = ProductService.productsStream().listen(
      _syncProducts,
      onError: (Object error, StackTrace stackTrace) {
        if (kDebugMode) debugPrint('client_operation_failed');
      },
    );
  }

  Future<void> _restoreCart() async {
    try {
      _storageScope = await PersonalStorageScope.current();
      final prefs = await SharedPreferences.getInstance();
      final raw =
          prefs.getStringList(_cartStorageKey(_storageScope!)) ??
          const <String>[];
      for (final encoded in raw) {
        final data = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
        final productData = Map<String, dynamic>.from(data['product'] as Map);
        _items.add(
          CartItem(
            id:
                data['id']?.toString() ??
                '${productData['id']}_${DateTime.now().microsecondsSinceEpoch}',
            product: ProductModel.fromJson(productData),
            selectedSize: data['size']?.toString() ?? '',
            selectedColor: data['color']?.toString() ?? '',
            quantity: (data['quantity'] as num?)?.toInt() ?? 1,
            extraPrice: (data['extraPrice'] as num?)?.toDouble() ?? 0,
            customOptions: data['customOptions'] is Map
                ? Map<String, dynamic>.from(data['customOptions'] as Map)
                : null,
          ),
        );
      }
      if (_items.isNotEmpty) notifyListeners();
    } catch (_) {}
  }

  Future<void> ensureRestored() => _restoration;

  String _cartStorageKey(String scope) => 'twofit_cart_v2_$scope';

  Future<void> _reloadForCurrentAccount() async {
    await _restoration;
    final nextScope = await PersonalStorageScope.current();
    if (nextScope == _storageScope) return;
    _storageScope = nextScope;
    _items.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw =
          prefs.getStringList(_cartStorageKey(nextScope)) ?? const <String>[];
      for (final encoded in raw) {
        final data = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
        final productData = Map<String, dynamic>.from(data['product'] as Map);
        _items.add(
          CartItem(
            id:
                data['id']?.toString() ??
                '${productData['id']}_${DateTime.now().microsecondsSinceEpoch}',
            product: ProductModel.fromJson(productData),
            selectedSize: data['size']?.toString() ?? '',
            selectedColor: data['color']?.toString() ?? '',
            quantity: (data['quantity'] as num?)?.toInt() ?? 1,
            extraPrice: (data['extraPrice'] as num?)?.toDouble() ?? 0,
            customOptions: data['customOptions'] is Map
                ? Map<String, dynamic>.from(data['customOptions'] as Map)
                : null,
          ),
        );
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persistCart() async {
    final scope = _storageScope ?? await PersonalStorageScope.current();
    _storageScope = scope;
    _persistQueue = _persistQueue.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final snapshot = _items
          .map(
            (item) => jsonEncode({
              'id': item.id,
              'product': item.product.toJson(),
              'size': item.selectedSize,
              'color': item.selectedColor,
              'quantity': item.quantity,
              'extraPrice': item.extraPrice,
              'customOptions': item.customOptions,
            }),
          )
          .toList();
      await prefs.setStringList(_cartStorageKey(scope), snapshot);
    });
    await _persistQueue;
  }

  void _syncProducts(List<ProductModel> products) {
    if (_items.isEmpty) return;
    final byId = <String, ProductModel>{
      for (final product in products) product.id: product,
    };
    var changed = false;
    final removeIds = <String>{};
    for (final item in _items) {
      final latest = byId[item.product.id];
      if (latest == null) continue;
      item.product = latest;
      final optionStock =
          latest.stockData[item.selectedSize]?[item.selectedColor];
      if (optionStock != null && item.quantity > optionStock) {
        item.quantity = optionStock;
        changed = true;
        if (optionStock <= 0) removeIds.add(item.id);
      }
      changed = true;
    }
    if (removeIds.isNotEmpty) {
      _items.removeWhere((item) => removeIds.contains(item.id));
    }
    if (changed) {
      _persistCart();
      notifyListeners();
    }
  }

  List<CartItem> get items => List.unmodifiable(_items);
  int get itemCount => _items.fold(0, (total, item) => total + item.quantity);

  double get subtotal =>
      _items.fold(0, (total, item) => total + item.totalPrice);
  double get shippingFee =>
      subtotal >= 300000 ? 0 : 4000; // 30만원 이상 무료배송, 미만 4,000원
  double get total => subtotal + shippingFee;

  bool get isEmpty => _items.isEmpty;

  void addItem(
    ProductModel product,
    String size,
    String color, {
    int quantity = 1,
    double extraPrice = 0,
    Map<String, dynamic>? customOptions,
  }) {
    // 색상×사이즈별 재고가 있으면 해당 옵션 조합을 초과하지 않도록 제한
    final optionStock = product.stockData[size]?[color];
    if (optionStock != null) {
      final existingQty = _items
          .where(
            (item) =>
                item.product.id == product.id &&
                item.selectedSize == size &&
                item.selectedColor == color,
          )
          .fold<int>(0, (total, item) => total + item.quantity);
      quantity = quantity.clamp(0, optionStock - existingQty);
      if (quantity <= 0) return;
    }
    // 단체주문/추가제작 아이템은 항상 새로 추가 (customOptions 다를 수 있음)
    final isGroupOrder =
        customOptions != null &&
        (customOptions['orderType'] == 'group' ||
            customOptions['orderType'] == 'additional');
    if (!isGroupOrder) {
      final existingIndex = _items.indexWhere(
        (item) =>
            item.product.id == product.id &&
            item.selectedSize == size &&
            item.selectedColor == color &&
            item.extraPrice == extraPrice &&
            _canonicalOptions(item.customOptions) ==
                _canonicalOptions(customOptions),
      );
      if (existingIndex >= 0) {
        _items[existingIndex].quantity += quantity;
        _persistCart();
        notifyListeners();
        return;
      }
    }
    _items.add(
      CartItem(
        id: '${product.id}_${size}_${color}_${DateTime.now().microsecondsSinceEpoch}',
        product: product,
        selectedSize: size,
        selectedColor: color,
        quantity: quantity,
        extraPrice: extraPrice,
        customOptions: customOptions,
      ),
    );
    _persistCart();
    notifyListeners();
  }

  String _canonicalOptions(Map<String, dynamic>? options) {
    if (options == null || options.isEmpty) return '';
    final keys = options.keys.map((key) => key.toString()).toList()..sort();
    return jsonEncode({for (final key in keys) key: options[key]});
  }

  void removeItem(String itemId) {
    _items.removeWhere((item) => item.id == itemId);
    _persistCart();
    notifyListeners();
  }

  void updateQuantity(String itemId, int quantity) {
    if (quantity <= 0) {
      removeItem(itemId);
      return;
    }
    final index = _items.indexWhere((item) => item.id == itemId);
    if (index < 0) return;

    final item = _items[index];
    final optionStock =
        item.product.stockData[item.selectedSize]?[item.selectedColor];
    // 상품 스트림으로 최신 상품이 반영된 경우에도 장바구니 수량이
    // 현재 사이즈×색상 재고를 초과하지 않도록 제한합니다.
    final cappedQuantity = optionStock == null
        ? quantity
        : quantity.clamp(0, optionStock).toInt();
    if (cappedQuantity <= 0) {
      removeItem(itemId);
      return;
    }
    if (item.quantity != cappedQuantity) {
      item.quantity = cappedQuantity;
      _persistCart();
      notifyListeners();
    }
  }

  void clearCart() {
    _items.clear();
    _persistCart();
    notifyListeners();
  }

  @override
  void dispose() {
    _productsSubscription?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }
}

class UserProvider extends ChangeNotifier {
  UserModel? _user;
  bool _isLoading = false;
  String? _loginError;

  UserModel? get user => _user;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _user != null;
  bool get isAdmin => _user?.isAdmin ?? false;
  String? get loginError => _loginError;

  void setLoading(bool v) {
    _isLoading = v;
    notifyListeners();
  }

  void login(UserModel user) {
    _user = user;
    _loginError = null;
    notifyListeners();
  }

  void logout() {
    // 소셜 로그인 제공자에 맞게 로그아웃
    final provider = _user?.loginProvider ?? 'email';
    AuthService.logout(); // Firebase Auth 로그아웃
    if (provider == 'google') {
      AuthService.signOutGoogle().catchError((_) {});
    } else if (provider == 'kakao') {
      AuthService.signOutKakao().catchError((_) {});
    } else if (provider == 'naver') {
      AuthService.signOutNaver().catchError((_) {});
    }
    _user = null;
    notifyListeners();
  }

  // 관리자 FCM 토큰 등록 (Cloud Functions 트리거용)
  // ignore: unused_element
  Future<void> _registerAdminFcmToken() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }

      String? token;
      if (kIsWeb) {
        token = await messaging
            .getToken(
              vapidKey:
                  'BNR5gKg1dAUGcgrbSw8MMf0ekkB9zK2mWLM5EqTINWn7CQTpqsQewNo3KtuYJyTZ3OHs05nGBtCydQKCqpSIx-U',
            )
            .catchError((_) => null);
      } else {
        token = await messaging.getToken();
      }
      if (token == null || token.isEmpty) return;

      // admin_fcm_tokens 컬렉션에 저장 → Cloud Functions가 자동 처리
      await FirebaseFirestore.instance.collection('admin_fcm_tokens').add({
        'token': token,
        'registeredAt': FieldValue.serverTimestamp(),
        'platform': kIsWeb ? 'web' : 'android',
      });
      if (kDebugMode) debugPrint('✅ 관리자 FCM 토큰 등록 완료');
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  Future<void> updateUserProfile({
    String? name,
    String? nickname,
    String? phone,
    String? cashReceiptNum,
    bool? orderNotificationsEnabled,
    bool? marketingNotificationsEnabled,
  }) async {
    if (_user == null) return;
    // cashReceiptNum: '' 전달 시 삭제 처리 (null로 저장)
    final newCashReceipt = (cashReceiptNum != null && cashReceiptNum.isEmpty)
        ? null
        : cashReceiptNum ?? _user!.cashReceiptNum;
    _user = UserModel(
      id: _user!.id,
      name: name ?? _user!.name,
      nickname: nickname ?? _user!.nickname,
      email: _user!.email,
      phone: phone ?? _user!.phone,
      address: _user!.address,
      isAdmin: _user!.isAdmin,
      wishlist: _user!.wishlist,
      memberTier: _user!.memberTier,
      createdAt: _user!.createdAt,
      addresses: _user!.addresses,
      loginProvider: _user!.loginProvider,
      cashReceiptNum: newCashReceipt,
      points: _user!.points,
      orderNotificationsEnabled:
          orderNotificationsEnabled ?? _user!.orderNotificationsEnabled,
      marketingNotificationsEnabled:
          marketingNotificationsEnabled ?? _user!.marketingNotificationsEnabled,
    );
    notifyListeners();
    // Firestore 동기화
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(_user!.id)
          .update({
            if (name != null) 'name': name,
            if (nickname != null) 'nickname': nickname,
            if (phone != null) 'phone': phone,
            // 빈 문자열로 삭제 요청 시 → 필드 자체 삭제
            if (cashReceiptNum != null)
              'cashReceiptNum': cashReceiptNum.isEmpty
                  ? FieldValue.delete()
                  : cashReceiptNum,
            if (orderNotificationsEnabled != null)
              'orderNotificationsEnabled': orderNotificationsEnabled,
            if (marketingNotificationsEnabled != null)
              'marketingNotificationsEnabled': marketingNotificationsEnabled,
            'updatedAt': FieldValue.serverTimestamp(),
          });
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  void updateAddresses(List<AddressModel> addresses) {
    if (_user == null) return;
    _user = UserModel(
      id: _user!.id,
      name: _user!.name,
      nickname: _user!.nickname,
      email: _user!.email,
      phone: _user!.phone,
      address: _user!.address,
      isAdmin: _user!.isAdmin,
      wishlist: _user!.wishlist,
      memberTier: _user!.memberTier,
      createdAt: _user!.createdAt,
      addresses: addresses,
      profileImageUrl: _user!.profileImageUrl,
      loginProvider: _user!.loginProvider,
      cashReceiptNum: _user!.cashReceiptNum,
      points: _user!.points,
      orderNotificationsEnabled: _user!.orderNotificationsEnabled,
      marketingNotificationsEnabled: _user!.marketingNotificationsEnabled,
    );
    notifyListeners();
    // Firestore 동기화 (비동기, 실패해도 UI 즉시 반영)
    FirebaseFirestore.instance
        .collection('users')
        .doc(_user!.id)
        .update({
          'addresses': addresses.map((a) => a.toJson()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        })
        .catchError((e) {
          if (kDebugMode) debugPrint('client_operation_failed');
        });
  }

  void toggleWishlist(String productId) {
    if (_user == null) return;
    if (_user!.wishlist.contains(productId)) {
      _user!.wishlist.remove(productId);
    } else {
      _user!.wishlist.add(productId);
    }
    notifyListeners();
    // Firestore 동기화 (비동기, 실패해도 UI는 즉시 반영)
    WishlistService.toggleWishlist(_user!.id, productId).catchError((e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    });
  }

  // 로그인 시 Firestore 찜 목록 동기화
  Future<void> syncWishlistFromFirestore() async {
    if (_user == null) return;
    try {
      final wishlist = await WishlistService.getWishlist(_user!.id);
      _user!.wishlist
        ..clear()
        ..addAll(wishlist);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  bool isInWishlist(String productId) {
    return _user?.wishlist.contains(productId) ?? false;
  }
}

class OrderProvider extends ChangeNotifier {
  final List<OrderModel> _orders = [];
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  _orderSubscriptions = {};
  String? _orderSaveError; // 주문 저장 실패 시 orderId 저장

  String? get orderSaveError => _orderSaveError;
  void clearOrderSaveError() {
    _orderSaveError = null;
    notifyListeners();
  }

  List<OrderModel> get orders => List.unmodifiable(_orders);
  List<OrderModel> get myOrders => _orders.toList();

  void addOrder(OrderModel order) {
    _orders.insert(0, order);
    notifyListeners();
    // Firestore에 저장 + 이메일 발송 + 포인트 적립 (백그라운드)
    Future(() async {
      try {
        await OrderService.saveOrder(order);
        // ── 1% 포인트 자동 적립 (개인 일반주문만) ──────────────
        if (order.userId.isNotEmpty && order.userId != 'guest') {
          await PointService.earnFromOrder(
            userId: order.userId,
            orderId: order.id,
            totalAmount: order.totalAmount,
            orderType: order.orderType,
          );
        }
      } catch (e) {
        if (kDebugMode) debugPrint('client_operation_failed');
        // 저장 실패 시 로컬에서 제거하고 실패 이벤트 발행 → UI에서 처리
        _orders.removeWhere((o) => o.id == order.id);
        _orderSaveError = order.id;
        notifyListeners();
      }
      if (order.userEmail.isNotEmpty) {
        try {
          if (order.paymentMethod == '무통장입금') {
            await EmailService.sendBankTransferAdminAlert(order);
          }
          await EmailService.sendOrderConfirmEmail(order);
        } catch (e) {
          if (kDebugMode) debugPrint('client_operation_failed');
        }
      }
    });
  }

  List<OrderModel> getUserOrders(String userId) {
    return _orders.where((o) => o.userId == userId).toList();
  }

  void updateOrderStatus(String orderId, OrderStatus status) {
    final index = _orders.indexWhere((o) => o.id == orderId);
    if (index >= 0) {
      // 상태만 바꾸고 배송완료 시각·결제키·배송정보 등 나머지 필드는 보존합니다.
      _orders[index] = _orders[index].copyWith(status: status);
      notifyListeners();
    }
  }

  /// Firestore에서 해당 사용자의 주문 로드
  /// 기존 메모리 데이터에서 이 유저 주문을 최신 Firestore 데이터로 교체
  Future<void> loadUserOrders(String userId) async {
    final saved = await OrderService.getUserOrders(userId);
    // 이 유저의 기존 주문을 모두 제거 후 최신 데이터로 교체 (stale 방지)
    _orders.removeWhere((o) => o.userId == userId);
    _orders.addAll(saved);
    // 최신순 정렬
    _orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
    _watchUserOrders(userId);
  }

  void _watchUserOrders(String userId) {
    if (_orderSubscriptions.containsKey(userId)) return;
    final query = FirebaseFirestore.instance
        .collection('orders')
        .where('userId', isEqualTo: userId);
    _orderSubscriptions[userId] = query.snapshots().listen((_) {
      loadUserOrders(userId);
    });
  }

  @override
  void dispose() {
    for (final subscription in _orderSubscriptions.values) {
      subscription.cancel();
    }
    _orderSubscriptions.clear();
    super.dispose();
  }

  /// Hive에서 전체 주문 로드 (관리자용)
  Future<void> loadAllOrders() async {
    final saved = await OrderService.getAllOrders();
    _orders.clear();
    _orders.addAll(saved);
    notifyListeners();
  }
}

// ── 쿠폰 Provider ─────────────────────────────────────
class CouponProvider extends ChangeNotifier {
  List<CouponModel> _coupons = [];
  bool _loading = false;
  StreamSubscription<List<CouponModel>>? _couponSubscription;

  List<CouponModel> get coupons => List.unmodifiable(_coupons);
  List<CouponModel> get validCoupons =>
      _coupons.where((c) => c.isValid).toList();
  bool get isLoading => _loading;

  /// 로그인한 사용자가 직접 다운로드한 유효 쿠폰을 실시간 로드합니다.
  void loadValidCoupons(String userId) {
    _couponSubscription?.cancel();
    _loading = true;
    notifyListeners();
    _couponSubscription = CouponService.watchUserCoupons(userId).listen(
      (list) {
        _coupons = list;
        _loading = false;
        notifyListeners();
      },
      onError: (e) {
        _coupons = [];
        _loading = false;
        notifyListeners();
        if (kDebugMode) debugPrint('client_operation_failed');
      },
    );
  }

  /// 코드로 보유 쿠폰 검색
  CouponModel? findByCode(String code) {
    try {
      return _coupons.firstWhere(
        (c) => c.code.toUpperCase() == code.toUpperCase() && c.isValid,
      );
    } catch (_) {
      return null;
    }
  }

  /// 로그아웃 시 초기화
  void clear() {
    _couponSubscription?.cancel();
    _couponSubscription = null;
    _coupons = [];
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _couponSubscription?.cancel();
    super.dispose();
  }
}

// ── 리뷰 Provider ─────────────────────────────────────
class ReviewProvider extends ChangeNotifier {
  // 로컬 캐시 (상품별)
  final Map<String, List<ReviewModel>> _cache = {};
  final Map<String, double> _ratings = {};

  List<ReviewModel> getProductReviews(String productId) =>
      _cache[productId] ?? [];

  double getProductRating(String productId) => _ratings[productId] ?? 0;

  // 상품별 실시간 스트림 구독
  Stream<List<ReviewModel>> watchProductReviews(String productId) {
    return ReviewService.watchProductReviews(productId)..listen((reviews) {
      _cache[productId] = reviews;
      if (reviews.isNotEmpty) {
        _ratings[productId] =
            reviews.fold(0.0, (s, r) => s + r.rating) / reviews.length;
      }
      notifyListeners();
    });
  }

  // 유저별 스트림 (마이페이지)
  Stream<List<ReviewModel>> watchUserReviews(String userId) =>
      ReviewService.watchUserReviews(userId);

  // 리뷰 추가
  Future<void> addReview(ReviewModel review) async {
    await ReviewService.addReview(review);
    final list = List<ReviewModel>.from(_cache[review.productId] ?? []);
    list.insert(0, review);
    _cache[review.productId] = list;
    if (list.isNotEmpty) {
      _ratings[review.productId] =
          list.fold(0.0, (s, r) => s + r.rating) / list.length;
    }
    notifyListeners();
  }

  // 리뷰 수정
  Future<void> updateReview(ReviewModel review) async {
    await ReviewService.updateReview(review);
    final list = _cache[review.productId] ?? [];
    final idx = list.indexWhere((r) => r.id == review.id);
    if (idx >= 0) {
      list[idx] = review;
      _cache[review.productId] = list;
      notifyListeners();
    }
  }

  // 리뷰 삭제
  Future<void> deleteReview(String reviewId, String productId) async {
    await ReviewService.deleteReview(reviewId, productId);
    final list = _cache[productId];
    if (list != null) {
      list.removeWhere((r) => r.id == reviewId);
      notifyListeners();
    }
  }
}

// ── 알림 모델 & Provider ──────────────────────────────
class NotificationModel {
  final String id;
  final String title;
  final String body;
  final String type; // order, promo, info
  bool isRead;
  final DateTime createdAt;

  NotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    this.isRead = false,
    required this.createdAt,
  });
}

class NotificationProvider extends ChangeNotifier {
  final List<NotificationModel> _notifications = [];

  List<NotificationModel> get notifications =>
      List.unmodifiable(_notifications);
  int get unreadCount => _notifications.where((n) => !n.isRead).length;

  /// Firestore에서 알림 로드
  Future<void> loadFromFirestore(String userId) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('notifications')
          .where('userId', isEqualTo: userId)
          .get();
      final loaded = snapshot.docs.map((doc) {
        final d = doc.data();
        return NotificationModel(
          id: doc.id,
          title: d['title'] ?? '',
          body: d['body'] ?? '',
          type: d['type'] ?? 'info',
          isRead: d['isRead'] ?? false,
          createdAt: (d['createdAt'] as dynamic)?.toDate() ?? DateTime.now(),
        );
      }).toList();
      loaded.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _notifications
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  void markAsRead(String id) {
    final idx = _notifications.indexWhere((n) => n.id == id);
    if (idx >= 0) {
      _notifications[idx].isRead = true;
      notifyListeners();
    }
  }

  void markAllAsRead() {
    for (final n in _notifications) {
      n.isRead = true;
    }
    notifyListeners();
  }

  void addNotification(NotificationModel notification) {
    _notifications.insert(0, notification);
    notifyListeners();
  }
}

// ══════════════════════════════════════════════════════════════
// NoticeThemeHelper — 제목/내용 키워드 → 테마 자동 감지 + 이미지 매핑
// ══════════════════════════════════════════════════════════════
class NoticeThemeHelper {
  // ── A) 테마별 이모지 배너 (이미지 없을 때 텍스트 배너로 표시) ──
  static const Map<String, String> themeEmoji = {
    'general': '📢',
    'event': '🎉',
    'delivery': '🚚',
    'warning': '⚠️',
    'update': '✅',
    'promo': '🛒',
    'holiday': '🗓️',
    'weather': '🌤️',
    'newitem': '🆕',
    'review': '⭐',
  };

  static const Map<String, String> themeLabel = {
    'general': '일반 공지',
    'event': '이벤트',
    'delivery': '배송 안내',
    'warning': '주의 사항',
    'update': '업데이트',
    'promo': '할인/프로모션',
    'holiday': '휴무/일정',
    'weather': '날씨/계절',
    'newitem': '신상품',
    'review': '리뷰/후기',
  };

  // ── B) 테마별 일러스트 이미지 URL (무료 오픈소스 SVG — unDraw / OpenMoji) ──
  static const Map<String, String> themeImageUrl = {
    'holiday':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/1f4c5.svg',
    'event':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/1f389.svg',
    'delivery':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/1f69a.svg',
    'warning':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/26a0.svg',
    'update':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/2705.svg',
    'promo':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/1f6d2.svg',
    'newitem':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/1f195.svg',
    'weather':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/26c5.svg',
    'review':
        'https://cdn.jsdelivr.net/gh/twitter/twemoji@latest/assets/svg/2b50.svg',
    'general': '', // 일반공지는 이미지 없음
  };

  // ── 키워드 → 테마 자동 감지 ──
  static String detectTheme(String title, String content) {
    final text = '${title.toLowerCase()} ${content.toLowerCase()}';

    // 휴무/일정 (달력)
    if (_has(text, [
      '휴무',
      '휴일',
      '공휴일',
      '달력',
      '일정',
      '영업시간',
      '운영시간',
      '쉬는날',
      '명절',
      '연휴',
      '설날',
      '추석',
      '크리스마스',
    ])) {
      return 'holiday';
    }

    // 이벤트
    if (_has(text, [
      '이벤트',
      '기념',
      '축제',
      '파티',
      '선물',
      '경품',
      '추첨',
      'event',
      '기회',
      '특별',
    ])) {
      return 'event';
    }

    // 배송
    if (_has(text, [
      '배송',
      '출고',
      '택배',
      '발송',
      '배달',
      '도착',
      '운송',
      'delivery',
      '입고',
      '재고',
    ])) {
      return 'delivery';
    }

    // 신상품
    if (_has(text, ['신상', '신제품', '새로운', '출시', '런칭', 'new', '신규'])) {
      return 'newitem';
    }

    // 할인/프로모
    if (_has(text, [
      '할인',
      '세일',
      '프로모',
      '쿠폰',
      '적립',
      '혜택',
      '특가',
      'sale',
      '% off',
      '무료',
      '증정',
    ])) {
      return 'promo';
    }

    // 주의/안내
    if (_has(text, ['주의', '경고', '중요', '긴급', '안전', '필독', '꼭 확인'])) {
      return 'warning';
    }

    // 업데이트
    if (_has(text, ['업데이트', '개선', '변경', '수정', '패치', '버전', '기능 추가'])) {
      return 'update';
    }

    // 날씨/계절
    if (_has(text, ['날씨', '기온', '여름', '겨울', '봄', '가을', '비', '눈', '더위', '추위'])) {
      return 'weather';
    }

    // 리뷰
    if (_has(text, ['리뷰', '후기', '평점', '만족', '추천'])) return 'review';

    return 'general';
  }

  static bool _has(String text, List<String> keywords) =>
      keywords.any((k) => text.contains(k));

  // ── 테마에 어울리는 자동 이미지 URL 반환 (없으면 빈 문자열) ──
  static String autoImageUrl(String theme) => themeImageUrl[theme] ?? '';
}

// ── 공지사항 Provider ──────────────────────────────────────
class NoticeModel {
  final String id;
  final String titleKo;
  final String contentKo;
  final Map<String, String> titleTranslations;
  final Map<String, String> contentTranslations;
  final bool isActive;
  final DateTime createdAt;

  /// 테마: 'general'|'event'|'delivery'|'warning'|'update'|'promo'
  final String theme;

  /// 본문 위에 표시할 이미지 URL (선택)
  final String imageUrl;

  /// 노출 시작일 (null=제한없음)
  final DateTime? startDate;

  /// 노출 종료일 (null=제한없음)
  final DateTime? endDate;

  /// 홈 팝업 노출 여부. 공지 목록 노출과 별도로 제어합니다.
  final bool showAsPopup;

  /// 팝업 중요도. 숫자가 클수록 먼저 노출됩니다.
  final int popupPriority;

  const NoticeModel({
    required this.id,
    this.titleKo = '',
    this.contentKo = '',
    this.titleTranslations = const {},
    this.contentTranslations = const {},
    this.isActive = true,
    required this.createdAt,
    this.theme = 'general',
    this.imageUrl = '',
    this.startDate,
    this.endDate,
    this.showAsPopup = true,
    this.popupPriority = 0,
  });

  /// 현재 시각 기준 기간 내 활성 여부
  bool get isInSchedule {
    final now = DateTime.now();
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null && now.isAfter(endDate!)) return false;
    return true;
  }

  String localizedTitle(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.english:
        return titleTranslations['en']?.isNotEmpty == true
            ? titleTranslations['en']!
            : titleKo;
      case AppLanguage.japanese:
        return titleTranslations['ja']?.isNotEmpty == true
            ? titleTranslations['ja']!
            : titleKo;
      case AppLanguage.chinese:
        return titleTranslations['zh']?.isNotEmpty == true
            ? titleTranslations['zh']!
            : titleKo;
      case AppLanguage.mongolian:
        return titleTranslations['mn']?.isNotEmpty == true
            ? titleTranslations['mn']!
            : titleKo;
      default:
        return titleKo;
    }
  }

  String localizedContent(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.english:
        return contentTranslations['en']?.isNotEmpty == true
            ? contentTranslations['en']!
            : contentKo;
      case AppLanguage.japanese:
        return contentTranslations['ja']?.isNotEmpty == true
            ? contentTranslations['ja']!
            : contentKo;
      case AppLanguage.chinese:
        return contentTranslations['zh']?.isNotEmpty == true
            ? contentTranslations['zh']!
            : contentKo;
      case AppLanguage.mongolian:
        return contentTranslations['mn']?.isNotEmpty == true
            ? contentTranslations['mn']!
            : contentKo;
      default:
        return contentKo;
    }
  }

  factory NoticeModel.fromFirestore(Map<String, dynamic> data, String id) {
    DateTime createdAt;
    final raw = data['createdAt'];
    if (raw is Timestamp) {
      createdAt = raw.toDate();
    } else if (raw is String) {
      createdAt = DateTime.tryParse(raw) ?? DateTime.now();
    } else {
      createdAt = DateTime.now();
    }
    DateTime? parseDate(dynamic v) {
      if (v == null) return null;
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return NoticeModel(
      id: id,
      titleKo: data['titleKo'] as String? ?? data['title'] as String? ?? '',
      contentKo:
          data['contentKo'] as String? ?? data['content'] as String? ?? '',
      titleTranslations: data['titleTranslations'] != null
          ? Map<String, String>.from(data['titleTranslations'] as Map)
          : const {},
      contentTranslations: data['contentTranslations'] != null
          ? Map<String, String>.from(data['contentTranslations'] as Map)
          : const {},
      isActive: data['isActive'] as bool? ?? true,
      createdAt: createdAt,
      theme: data['theme'] as String? ?? 'general',
      imageUrl: data['imageUrl'] as String? ?? '',
      startDate: parseDate(data['startDate']),
      endDate: parseDate(data['endDate']),
      showAsPopup: data['showAsPopup'] as bool? ?? true,
      popupPriority: (data['popupPriority'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'titleKo': titleKo,
    'contentKo': contentKo,
    'titleTranslations': titleTranslations,
    'contentTranslations': contentTranslations,
    'isActive': isActive,
    'createdAt': Timestamp.fromDate(createdAt),
    'theme': theme,
    'imageUrl': imageUrl,
    'startDate': startDate != null ? Timestamp.fromDate(startDate!) : null,
    'endDate': endDate != null ? Timestamp.fromDate(endDate!) : null,
    'showAsPopup': showAsPopup,
    'popupPriority': popupPriority,
  };
}

class NoticeProvider extends ChangeNotifier {
  bool _dismissedToday = false;
  DateTime? _dismissedDate;
  bool _isLoading = false;
  // 현재 로그인된 유저 UID (유저별 dismiss 키 분리용)
  String? _currentUid;

  static const String _kPopupDismissKey = 'popup_dismiss_date';

  // UID 포함 dismiss 키 → 유저별로 팝업 상태 분리
  String _dismissKey(String? uid) => uid != null && uid.isNotEmpty
      ? '${_kPopupDismissKey}_$uid'
      : _kPopupDismissKey;

  /// 로그인한 유저가 바뀔 때 호출 — 새 유저의 dismiss 상태 로드
  Future<void> onUserChanged(String? uid) async {
    if (_currentUid == uid) return; // 같은 유저면 무시
    _currentUid = uid;
    // 상태 초기화 후 새 유저 기준으로 재로드
    _dismissedToday = false;
    _dismissedDate = null;
    notifyListeners();
    await loadDismissState(uid: uid);
  }

  /// MainScreen 진입 시 항상 호출 — _currentUid 중복 가드 없이 dismiss 상태 강제 재로드
  /// 웹에서 기존 로그인 세션으로 진입 시 팝업이 안 뜨는 문제 방지
  Future<void> forceLoadDismissState(String? uid) async {
    _currentUid = uid;
    _dismissedToday = false;
    _dismissedDate = null;
    await loadDismissState(uid: uid);
  }

  /// 앱 시작 또는 유저 변경 시 SharedPreferences에서 닫기 날짜 복원
  Future<void> loadDismissState({String? uid}) async {
    final key = _dismissKey(uid ?? _currentUid);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(key);
      if (saved != null) {
        final date = DateTime.tryParse(saved);
        if (date != null) {
          final now = DateTime.now();
          final isToday =
              date.year == now.year &&
              date.month == now.month &&
              date.day == now.day;
          if (isToday) {
            // 오늘 날짜 → 유효한 dismiss 상태 복원
            _dismissedDate = date;
            _dismissedToday = true;
          } else {
            // 오늘이 아닌 날짜 → 만료된 키 삭제
            await prefs.remove(key);
            _dismissedDate = null;
            _dismissedToday = false;
          }
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  final List<NoticeModel> _notices = [];

  List<NoticeModel> get activeNotices {
    final notices = _notices
        .where((n) => n.isActive && n.isInSchedule)
        .toList();
    notices.sort((a, b) {
      final priority = b.popupPriority.compareTo(a.popupPriority);
      return priority != 0 ? priority : b.createdAt.compareTo(a.createdAt);
    });
    return notices;
  }

  List<NoticeModel> get popupNotices =>
      activeNotices.where((n) => n.showAsPopup).toList();
  bool get isLoading => _isLoading;

  bool get shouldShow {
    if (_dismissedToday && _dismissedDate != null) {
      final now = DateTime.now();
      if (_dismissedDate!.year == now.year &&
          _dismissedDate!.month == now.month &&
          _dismissedDate!.day == now.day) {
        return false;
      }
    }
    return popupNotices.isNotEmpty;
  }

  void markShown() {}

  Future<void> dismissToday() async {
    _dismissedToday = true;
    _dismissedDate = DateTime.now();
    // UID 포함 키로 저장 → 유저별 독립 관리
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _dismissKey(_currentUid),
        _dismissedDate!.toIso8601String(),
      );
    } catch (_) {}
    notifyListeners();
  }

  Future<void> loadFromFirestore() async {
    _isLoading = true;
    notifyListeners();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('notices')
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(const Duration(seconds: 10));

      final loaded = snap.docs
          .map((d) => NoticeModel.fromFirestore(d.data(), d.id))
          .toList();
      // 중요도 우선, 같은 중요도는 최신순으로 정렬합니다.
      loaded.sort((a, b) {
        final priority = b.popupPriority.compareTo(a.popupPriority);
        return priority != 0 ? priority : b.createdAt.compareTo(a.createdAt);
      });
      // Firestore 결과로 완전 교체 (하드코딩 샘플 제거)
      _notices
        ..clear()
        ..addAll(loaded);
      if (loaded.isNotEmpty) _autoTranslateNotices(loaded);
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _autoTranslateNotices(List<NoticeModel> notices) async {
    for (final notice in notices) {
      final needsTitle =
          notice.titleTranslations.isEmpty ||
          !notice.titleTranslations.containsKey('en');
      final needsContent =
          notice.contentTranslations.isEmpty ||
          !notice.contentTranslations.containsKey('en');
      if (!needsTitle && !needsContent) continue;
      try {
        Map<String, String> titleT = notice.titleTranslations;
        Map<String, String> contentT = notice.contentTranslations;
        if (needsTitle && notice.titleKo.isNotEmpty) {
          titleT = await TranslationService.translateWithCache(notice.titleKo);
        }
        if (needsContent && notice.contentKo.isNotEmpty) {
          contentT = await TranslationService.translateLongText(
            notice.contentKo,
          );
        }
        if (titleT.isNotEmpty || contentT.isNotEmpty) {
          final updateData = <String, dynamic>{};
          if (titleT.isNotEmpty) updateData['titleTranslations'] = titleT;
          if (contentT.isNotEmpty) updateData['contentTranslations'] = contentT;
          await FirebaseFirestore.instance
              .collection('notices')
              .doc(notice.id)
              .set(updateData, SetOptions(merge: true));
          final idx = _notices.indexWhere((n) => n.id == notice.id);
          if (idx >= 0) {
            final old = _notices[idx];
            _notices[idx] = NoticeModel(
              id: old.id,
              titleKo: old.titleKo,
              contentKo: old.contentKo,
              titleTranslations: titleT.isNotEmpty
                  ? titleT
                  : old.titleTranslations,
              contentTranslations: contentT.isNotEmpty
                  ? contentT
                  : old.contentTranslations,
              isActive: old.isActive,
              createdAt: old.createdAt,
              theme: old.theme,
              imageUrl: old.imageUrl,
              startDate: old.startDate,
              endDate: old.endDate,
              showAsPopup: old.showAsPopup,
              popupPriority: old.popupPriority,
            );
            notifyListeners();
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('client_operation_failed');
      }
    }
  }

  void addNotice(NoticeModel notice) {
    _notices.insert(0, notice);
    notifyListeners();
  }

  void removeNotice(String id) {
    _notices.removeWhere((n) => n.id == id);
    notifyListeners();
  }

  // ── Firestore 저장 (신규 등록 + 수정 공용) ──
  Future<void> saveNotice(NoticeModel notice) async {
    try {
      await FirebaseFirestore.instance
          .collection('notices')
          .doc(notice.id)
          .set(notice.toFirestore(), SetOptions(merge: true));
      // 로컬 목록 갱신
      final idx = _notices.indexWhere((n) => n.id == notice.id);
      if (idx >= 0) {
        _notices[idx] = notice;
      } else {
        _notices.insert(0, notice);
      }
      notifyListeners();
      _autoTranslateNotices([notice]);
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  // ── Firestore 삭제 ──
  Future<void> deleteNotice(String id) async {
    try {
      await FirebaseFirestore.instance.collection('notices').doc(id).delete();
      _notices.removeWhere((n) => n.id == id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  // ── 활성/비활성 토글 ──
  Future<void> toggleNoticeActive(String id) async {
    final idx = _notices.indexWhere((n) => n.id == id);
    if (idx < 0) return;
    final old = _notices[idx];
    final updated = NoticeModel(
      id: old.id,
      titleKo: old.titleKo,
      contentKo: old.contentKo,
      titleTranslations: old.titleTranslations,
      contentTranslations: old.contentTranslations,
      isActive: !old.isActive,
      createdAt: old.createdAt,
      theme: old.theme,
      imageUrl: old.imageUrl,
      startDate: old.startDate,
      endDate: old.endDate,
      showAsPopup: old.showAsPopup,
      popupPriority: old.popupPriority,
    );
    _notices[idx] = updated;
    notifyListeners();
    try {
      await FirebaseFirestore.instance.collection('notices').doc(id).update({
        'isActive': updated.isActive,
      });
    } catch (e) {
      // 실패 시 롤백
      _notices[idx] = old;
      notifyListeners();
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  // ── 전체 공지 로드 (관리자용 – 비활성 포함) ──
  Future<void> loadAllForAdmin() async {
    _isLoading = true;
    notifyListeners();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('notices')
          .orderBy('createdAt', descending: true)
          .get()
          .timeout(const Duration(seconds: 10));
      if (snap.docs.isNotEmpty) {
        final loaded = snap.docs
            .map((d) => NoticeModel.fromFirestore(d.data(), d.id))
            .toList();
        loaded.sort((a, b) {
          final priority = b.popupPriority.compareTo(a.popupPriority);
          return priority != 0 ? priority : b.createdAt.compareTo(a.createdAt);
        });
        _notices.clear();
        _notices.addAll(loaded);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    _isLoading = false;
    notifyListeners();
  }

  List<NoticeModel> get allNotices => List.unmodifiable(_notices);
}

// ── 상품 Provider (로컬 데이터 기반) ──────────────────────────────
class ProductProvider extends ChangeNotifier {
  List<ProductModel> _products = [];
  List<ProductModel> _adminProducts = [];
  List<ProductModel> _groupOnlyProducts = []; // 단체주문 전용 상품
  bool _isLoading = false;
  bool _isAdminLoading = false;
  bool _isGroupOnlyLoading = false; // 단체주문 전용 로딩 상태
  String? _error;
  String _currentCategory = '전체';

  /// 상품ID → 실제 판매 수량 캐시
  Map<String, int> _salesCountMap = {};
  StreamSubscription<List<ProductModel>>? _productsSub;

  /// 판매 수 집계 로드 완료 여부
  bool _salesCountsLoaded = false;

  /// 카테고리 숨김 상태가 바뀐 뒤에도 이미 로드된 캐시가 고객 화면에
  /// 남지 않도록 getter 단계에서 한 번 더 공개 여부를 확인합니다.
  List<ProductModel> get products => _products
      .where(
        (p) =>
            p.isActive &&
            CategoryService.isCategoryPathVisible(
              p.category,
              p.middleCategory,
              p.subCategory,
            ),
      )
      .toList();

  /// 카테고리 화면에서 교차 이동할 때 사용할 전체 활성 상품 원본입니다.
  /// [products]는 현재 선택 카테고리로 이미 필터된 목록일 수 있습니다.
  List<ProductModel> get allActiveProducts =>
      ProductService.getAllProductsSync()
          .where(
            (p) =>
                p.isActive &&
                CategoryService.isCategoryPathVisible(
                  p.category,
                  p.middleCategory,
                  p.subCategory,
                ),
          )
          .toList();

  /// 관리자 전용: isActive 무관 전체 상품 목록
  List<ProductModel> get adminProducts => _adminProducts;

  /// 단체주문 전용 상품 목록 (isGroupOnly=true, isActive=true)
  List<ProductModel> get groupOnlyProducts => _groupOnlyProducts
      .where(
        (p) =>
            p.isActive &&
            CategoryService.isCategoryPathVisible(
              p.category,
              p.middleCategory,
              p.subCategory,
            ),
      )
      .toList();
  bool get isLoading => _isLoading;
  bool get isAdminLoading => _isAdminLoading;
  bool get isGroupOnlyLoading => _isGroupOnlyLoading;
  String? get error => _error;
  String get currentCategory => _currentCategory;

  /// 판매 수 집계 로드 완료 여부 (홈화면 베스트 섹션 로딩 표시용)
  bool get salesCountsLoaded => _salesCountsLoaded;

  /// 취소·환불 제외 실구매 기준 판매량 상위 상품 (salesCount > 0 인 것만)
  /// - 집계 로드 전(_salesCountsLoaded=false)이면 빈 리스트 반환 → 섹션 숨김
  /// - 로드 후 실구매 이력 없으면 빈 리스트 → 섹션 숨김
  List<ProductModel> get bestProducts {
    if (!_salesCountsLoaded) return [];
    final withSales =
        _products
            .where(
              (p) =>
                  p.isActive &&
                  CategoryService.isCategoryPathVisible(
                    p.category,
                    p.middleCategory,
                    p.subCategory,
                  ) &&
                  (_salesCountMap[p.id] ?? p.salesCount) > 0,
            )
            .toList()
          ..sort((a, b) {
            final sa = _salesCountMap[a.id] ?? a.salesCount;
            final sb = _salesCountMap[b.id] ?? b.salesCount;
            return sb.compareTo(sa);
          });
    return withSales.take(10).toList();
  }

  ProductProvider() {
    // 웹과 동일하게 Firestore를 단일 상품 원본으로 사용한다.
    // 로컬 내장 상품을 먼저 노출하면 앱과 웹의 상품·가격·이미지가 달라질 수 있다.
    _products = [];
    _adminProducts = [];
    _listenToProducts();
    _loadCategory('전체');
    // 실제 판매 수 집계 비동기 로드
    _loadSalesCounts();
    // 단체주문 전용 상품 로드
    loadGroupOnlyProducts();
    // CategoryService는 Firebase 초기화 뒤 비동기로 로드되므로 상품 스트림보다
    // 늦게 도착할 수 있다. 설정 도착 후 고객용 목록을 한 번 더 정리한다.
    _refreshAfterCategorySettingsLoad();
  }

  Future<void> _refreshAfterCategorySettingsLoad() async {
    await CategoryService.load();
    _products = _filterProductsForCategory(_products, _currentCategory);
    _groupOnlyProducts = _groupOnlyProducts
        .where(
          (p) =>
              p.isActive &&
              CategoryService.isCategoryPathVisible(
                p.category,
                p.middleCategory,
                p.subCategory,
              ),
        )
        .toList();
    notifyListeners();
  }

  /// Firestore 상품 변경을 앱 전체에 실시간 반영한다.
  void _listenToProducts() {
    _productsSub = ProductService.productsStream().listen(
      (allProducts) {
        final active = allProducts.where((p) => p.isActive).toList();
        _products = _filterProductsForCategory(active, _currentCategory);
        _groupOnlyProducts = active
            .where((p) => p.isGroupOnly || p.isGroup)
            .toList();
        ProductService.updateCache(active);
        _isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (kDebugMode) debugPrint('client_operation_failed');
        _error = '상품 실시간 동기화에 실패했습니다. 잠시 후 다시 시도해 주세요.';
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  List<ProductModel> _filterProductsForCategory(
    List<ProductModel> products,
    String category,
  ) {
    final visible = products
        .where(
          (p) =>
              p.isActive &&
              CategoryService.isCategoryPathVisible(
                p.category,
                p.middleCategory,
                p.subCategory,
              ),
        )
        .toList();
    if (category == '전체') return visible;
    if (category == '신상품') {
      return visible.where((p) => p.isNewActive).toList();
    }
    if (category == '세일') {
      return visible.where((p) => p.isSale).toList();
    }
    if (category == '단체주문') {
      return visible.where((p) => p.isGroupOnly).toList();
    }
    return visible.where((p) => p.category == category).toList();
  }

  /// 단체주문 전용 상품을 Firestore에서 직접 로드
  Future<void> loadGroupOnlyProducts() async {
    _isGroupOnlyLoading = true;
    notifyListeners();
    try {
      final prods = await ProductService.getGroupOnlyProducts();
      _groupOnlyProducts = prods;
      _isGroupOnlyLoading = false;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      _isGroupOnlyLoading = false;
      // 폴백: 전체 상품에서 필터링
      _groupOnlyProducts = _products
          .where((p) => (p.isGroupOnly || p.isGroup) && p.isActive)
          .toList();
      notifyListeners();
    }
  }

  void setCategory(String category) {
    if (_currentCategory == category) return;
    _currentCategory = category;
    final cached = ProductService.getAllProductsSync();
    if (cached.isNotEmpty) {
      _products = _filterProductsForCategory(
        cached.where((p) => p.isActive).toList(),
        category,
      );
      notifyListeners();
    }
    _loadCategory(category);
  }

  /// 관리자에서 카테고리 표시 상태가 변경된 직후 고객용 목록을 갱신합니다.
  /// 카테고리 숨김은 상품 문서를 수정하지 않으므로 상품 스트림만으로는
  /// 이미 렌더링된 홈/카테고리 카드가 즉시 사라지지 않을 수 있습니다.
  Future<void> refreshCategoryVisibility() async {
    await _loadCategory(_currentCategory);
    await loadGroupOnlyProducts();
  }

  Future<void> _loadCategory(String category) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final prods = category == '전체'
          ? await ProductService.getAllProducts().timeout(
              const Duration(seconds: 12),
            )
          : await ProductService.getProductsByCategory(
              category,
            ).timeout(const Duration(seconds: 12));
      _products = prods;
      ProductService.updateCache(prods);
      _isLoading = false;
      _error = null;
      notifyListeners();
      // 번역 없는 상품은 백그라운드에서 자동 번역
      _autoTranslateMissingProducts(prods);
    } catch (e) {
      // 상품 원본은 Firestore 하나로 고정한다. 오류 시 다른 상품 목록을
      // 임의로 노출하지 않고 오류 상태를 표시해 웹·앱 데이터 불일치를 막는다.
      _isLoading = false;
      _error = '상품 정보를 불러오지 못했습니다. 네트워크를 확인해 주세요.';
      _products = [];
      notifyListeners();
      return;
    }
    notifyListeners();
  }

  /// 번역이 없는 상품에 대해 백그라운드 자동 번역 수행
  Future<void> _autoTranslateMissingProducts(List<ProductModel> prods) async {
    for (final product in prods) {
      final needsNameTranslation =
          product.nameTranslations.isEmpty ||
          !product.nameTranslations.containsKey('en') ||
          (product.nameTranslations['en']?.isEmpty ?? true);
      final needsDescTranslation =
          product.descriptionTranslations.isEmpty ||
          !product.descriptionTranslations.containsKey('en') ||
          (product.descriptionTranslations['en']?.isEmpty ?? true);

      if (!needsNameTranslation && !needsDescTranslation) continue;

      try {
        Map<String, String> nameT = product.nameTranslations;
        Map<String, String> descT = product.descriptionTranslations;

        if (needsNameTranslation) {
          nameT = await TranslationService.translateWithCache(product.name);
        }
        if (needsDescTranslation && product.description.isNotEmpty) {
          descT = await TranslationService.translateLongText(
            product.description,
          );
        }

        if (nameT.isNotEmpty || descT.isNotEmpty) {
          final updatedProduct = product.copyWithTranslations(
            nameTranslations: nameT.isNotEmpty ? nameT : null,
            descriptionTranslations: descT.isNotEmpty ? descT : null,
          );
          // Firestore에 번역 저장
          await ProductService.updateTranslations(
            productId: product.id,
            nameTranslations: nameT.isNotEmpty ? nameT : null,
            descriptionTranslations: descT.isNotEmpty ? descT : null,
          );
          // 로컬 목록도 업데이트
          final idx = _products.indexWhere((p) => p.id == product.id);
          if (idx >= 0) {
            _products[idx] = updatedProduct;
            notifyListeners();
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('client_operation_failed');
      }
    }
  }

  /// 실제 구매 집계 (취소·환불 제외 전 주문 → productId별 수량 합산)
  Future<void> _loadSalesCounts() async {
    try {
      _salesCountMap = await OrderService.getSalesCountMap();
    } catch (_) {
      _salesCountMap = {};
    } finally {
      _salesCountsLoaded = true;
      notifyListeners();
    }
  }

  /// 외부에서 강제 갱신 (주문 상태 변경 후 호출)
  Future<void> refreshSalesCounts() => _loadSalesCounts();

  Future<void> refresh() async {
    // _loaded 플래그를 초기화하여 Firestore에서 강제 재로드
    // (이미 _loaded=true인 경우에도 최신 데이터를 가져옴)
    await ProductService.forceReloadFromFirestore();
    // forceReloadFromFirestore가 이미 전체 상품을 로드했으므로
    // _loadCategory는 캐시를 그대로 읽어 _products에 세팅하고 notifyListeners() 호출
    await _loadCategory(_currentCategory);
    await _loadSalesCounts();
  }

  @override
  void dispose() {
    _productsSub?.cancel();
    super.dispose();
  }

  /// 카테고리 상세 화면 전용: 항상 '전체' 상품을 Firestore에서 강제 재로드.
  /// _currentCategory가 무엇이든 상관없이 전체 상품 목록을 가져오므로
  /// CategoryDetailScreen의 _getProducts(filter) 필터링이 올바르게 작동함.
  Future<void> refreshAll() async {
    _isLoading = true;
    notifyListeners();
    try {
      await ProductService.forceReloadFromFirestore();
      final prods = await ProductService.getAllProducts();
      _products = prods;
      ProductService.updateCache(prods);
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      final fallback = ProductService.getAllProductsSync();
      if (_products.isEmpty || fallback.isNotEmpty) {
        _products = fallback;
      }
      notifyListeners();
    }
  }

  /// 관리자 전용: isActive 무관 전체 상품 새로 로드
  Future<void> loadAdminProducts() async {
    _isAdminLoading = true;
    notifyListeners();
    try {
      final all = await ProductService.getAllProductsForAdmin();
      _adminProducts = all;
      _isAdminLoading = false;
      notifyListeners();
    } catch (e) {
      _isAdminLoading = false;
      _adminProducts = ProductService.getAllProductsSync();
      notifyListeners();
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  Future<void> addProduct(ProductModel product) async {
    await ProductService.addProduct(product);
    await refresh();
    await loadAdminProducts();
  }

  Future<bool> updateProduct(ProductModel product) async {
    final result = await ProductService.updateProduct(product);
    await refresh();
    await loadAdminProducts();
    return result;
  }

  Future<bool> setProductsActive(Iterable<String> ids, bool active) async {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return true;
    final originalAdmin = List<ProductModel>.from(_adminProducts);
    final originalPublic = List<ProductModel>.from(_products);
    var allSucceeded = true;
    for (final id in targetIds) {
      final index = _adminProducts.indexWhere((product) => product.id == id);
      if (index < 0) continue;
      final updated = _adminProducts[index].copyWith(isActive: active);
      _adminProducts[index] = updated;
      final publicIndex = _products.indexWhere((product) => product.id == id);
      if (publicIndex >= 0) _products[publicIndex] = updated;
      final succeeded = await ProductService.updateProduct(updated);
      if (!succeeded) allSucceeded = false;
    }
    if (!allSucceeded) {
      _adminProducts = originalAdmin;
      _products = originalPublic;
    }
    notifyListeners();
    await refresh();
    await loadAdminProducts();
    return allSucceeded;
  }

  Future<bool> deleteProduct(String id) async {
    final originalAdmin = List<ProductModel>.from(_adminProducts);
    final originalPublic = List<ProductModel>.from(_products);
    // 1) 메모리에서 즉시 제거 → UI 즉시 반영
    _adminProducts.removeWhere((p) => p.id == id);
    _products.removeWhere((p) => p.id == id);
    notifyListeners();
    // 2) Firestore 실제 삭제
    final result = await ProductService.deleteProduct(id);
    if (!result) {
      _adminProducts = originalAdmin;
      _products = originalPublic;
      notifyListeners();
    }
    // 3) 실제 서버 결과를 기준으로 재동기화
    await refresh();
    await loadAdminProducts();
    return result;
  }

  /// 섹션 이미지 업데이트 → 즉시 notifyListeners (상세 페이지 실시간 반영)
  Future<bool> updateSectionImages(
    String productId,
    String sectionKey,
    List<String> urls,
  ) async {
    final result = await ProductService.updateSectionImages(
      productId,
      sectionKey,
      urls,
    );
    if (result) {
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        final p = _products[idx];
        final newMap = Map<String, List<String>>.from(p.sectionImages);
        if (urls.isEmpty) {
          newMap.remove(sectionKey);
        } else {
          newMap[sectionKey] = List<String>.from(urls);
        }
        _products[idx] = p.copyWithSectionImages(newMap);
        notifyListeners();
      }
      // 섹션관리 화면은 adminProducts를 사용하므로 일반 상품 목록만
      // 갱신하면 저장 직후 해당 섹션 이미지가 화면에 나타나지 않습니다.
      await loadAdminProducts();
    }
    return result;
  }

  /// 상품별 섹션 설명을 저장하고 관리자 상품 목록에 즉시 반영합니다.
  Future<bool> updateSectionDescription(
    String productId,
    String sectionKey,
    String description,
  ) async {
    final result = await ProductService.updateSectionDescription(
      productId,
      sectionKey,
      description,
    );
    if (!result) return false;
    // 관리자 목록만 재조회하면 일반 사용자 상세 화면이 이미 들고 있는
    // _products의 오래된 ProductModel을 계속 사용할 수 있습니다. Firestore
    // 저장 직후 두 캐시를 함께 갱신해 텍스트만 있는 섹션도 즉시 반영합니다.
    void updateCachedProduct(List<ProductModel> products) {
      final index = products.indexWhere((p) => p.id == productId);
      if (index < 0) return;
      final product = products[index];
      final descriptions = Map<String, String>.from(
        product.sectionDescriptions,
      );
      if (description.trim().isEmpty) {
        descriptions.remove(sectionKey);
      } else {
        descriptions[sectionKey] = description.trim();
      }
      products[index] = product.copyWith(sectionDescriptions: descriptions);
    }

    updateCachedProduct(_products);
    updateCachedProduct(_adminProducts);
    await loadAdminProducts();
    notifyListeners();
    return true;
  }

  /// 상품별 섹션 원형 이미지·설명 항목을 저장합니다.
  Future<bool> updateSectionCardItems(
    String productId,
    String sectionKey,
    List<Map<String, dynamic>> items,
  ) async {
    final result = await ProductService.updateSectionCardItems(
      productId,
      sectionKey,
      items,
    );
    if (!result) return false;
    await loadAdminProducts();
    notifyListeners();
    return true;
  }

  Future<bool> updateSectionFabricWeights(
    String productId,
    String sectionKey,
    List<String> weights,
  ) async {
    final result = await ProductService.updateSectionFabricWeights(
      productId,
      sectionKey,
      weights,
    );
    if (!result) return false;
    await loadAdminProducts();
    notifyListeners();
    return true;
  }

  Future<bool> updateSectionImageLayout(
    String productId,
    String sectionKey,
    double heightRatio,
  ) async {
    final result = await ProductService.updateSectionImageLayout(
      productId,
      sectionKey,
      heightRatio,
    );
    if (!result) return false;
    await loadAdminProducts();
    notifyListeners();
    return true;
  }

  Future<bool> updateSectionConstructionGroups(
    String productId,
    String sectionKey,
    List<Map<String, dynamic>> groups,
  ) async {
    final result = await ProductService.updateSectionConstructionGroups(
      productId,
      sectionKey,
      groups,
    );
    if (!result) return false;
    await loadAdminProducts();
    notifyListeners();
    return true;
  }

  /// 메인 이미지 업데이트 → 즉시 notifyListeners
  Future<bool> updateMainImages(String productId, List<String> urls) async {
    final result = await ProductService.updateMainImages(productId, urls);
    if (result) {
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        final p = _products[idx];
        _products[idx] = ProductModel(
          id: p.id,
          name: p.name,
          category: p.category,
          subCategory: p.subCategory,
          price: p.price,
          originalPrice: p.originalPrice,
          description: p.description,
          images: urls,
          sizes: p.sizes,
          colors: p.colors,
          material: p.material,
          isNew: p.isNew,
          newExpiresAt: p.newExpiresAt,
          isSale: p.isSale,
          isFreeShipping: p.isFreeShipping,
          isGroupOnly: p.isGroupOnly,
          isGroup: p.isGroup,
          isActive: p.isActive,
          rating: p.rating,
          reviewCount: p.reviewCount,
          stockCount: p.stockCount,
          salesCount: p.salesCount,
          createdAt: p.createdAt,
          sectionImages: p.sectionImages,
          sectionDescriptions: p.sectionDescriptions,
          productSettings: p.productSettings,
        );
        notifyListeners();
      }
    }
    return result;
  }
}

// ══════════════════════════════════════════════════════
// SizeProfileProvider — 사이즈 프로필 상태 관리
// ══════════════════════════════════════════════════════
class SizeProfileProvider extends ChangeNotifier {
  List<SizeProfile> _profiles = [];
  bool _loading = false;
  String? _error;

  List<SizeProfile> get profiles => List.unmodifiable(_profiles);
  bool get loading => _loading;
  String? get error => _error;
  bool get hasProfiles => _profiles.isNotEmpty;

  /// 로그인 후 호출 — Firestore 실시간 스트림 구독
  void loadProfiles(String userId) {
    _loading = true;
    notifyListeners();
    SizeProfileService.watchProfiles(userId).listen(
      (list) {
        _profiles = list;
        _loading = false;
        _error = null;
        notifyListeners();
      },
      onError: (_) {
        _error = '사이즈 프로필을 불러오지 못했습니다.';
        _loading = false;
        notifyListeners();
      },
    );
  }

  /// 저장 (신규 or 수정)
  Future<String?> saveProfile(String userId, SizeProfile profile) async {
    try {
      if (_profiles.length >= SizeProfileService.maxProfiles &&
          profile.id.isEmpty) {
        return '사이즈 프로필은 최대 ${SizeProfileService.maxProfiles}개까지 저장할 수 있습니다.';
      }
      await SizeProfileService.saveProfile(userId, profile);
      return null; // 성공
    } catch (_) {
      return '사이즈 프로필을 저장하지 못했습니다.';
    }
  }

  /// 삭제
  Future<String?> deleteProfile(String userId, String profileId) async {
    try {
      await SizeProfileService.deleteProfile(userId, profileId);
      return null;
    } catch (_) {
      return '사이즈 프로필을 삭제하지 못했습니다.';
    }
  }

  /// 로그아웃 시 초기화
  void clear() {
    _profiles = [];
    _loading = false;
    _error = null;
    notifyListeners();
  }
}

// ── 배너 Provider ─────────────────────────────────────────────────────────
/// Firestore /banners 컬렉션 실시간 구독.
/// HomeScreen·AdminScreen 양쪽이 동일한 데이터를 참조한다.
class BannerProvider extends ChangeNotifier {
  List<BannerModel> _banners = [];
  bool _loading = false;
  String? _error;
  StreamSubscription<List<BannerModel>>? _bannerSub;

  static const _singletCollectionBanner = BannerModel(
    id: 'singlet_collection_2026',
    order: 0,
    title: '2FIT 싱글렛 컬렉션',
    tag: 'PERFORMANCE / NEW SEASON',
    titleKo: '컬러와 그래픽으로 완성한\n싱글렛',
    titleEn: '2FIT SINGLET\nCOLLECTION',
    ctaKo: '싱글렛 제품 보기',
    ctaEn: 'VIEW SINGLET COLLECTION',
    imageUrl: 'assets/images/banners/2fit_singlet_current_style_pc.png',
    mobileImageUrl:
        'assets/images/banners/2fit_singlet_current_style_mobile_actual.png',
    accentColor: 0xFF111827,
    btnAction: 5,
  );

  static const _tankCollectionBanner = BannerModel(
    id: 'tank_collection_2026',
    order: 1,
    title: '2FIT 슬리브리스 컬렉션',
    tag: 'PERFORMANCE SLEEVELESS COLLECTION',
    titleKo: '가볍게 움직이고\n선명하게 완성하는 슬리브리스',
    titleEn: 'MOVE LIGHT\nPERFORM BRIGHT',
    ctaKo: '슬리브리스 제품 보기',
    ctaEn: 'VIEW SLEEVELESS COLLECTION',
    imageUrl: 'assets/images/banners/tank_collection_pc.webp',
    mobileImageUrl: 'assets/images/banners/tank_collection_mobile.webp',
    accentColor: 0xFF173B46,
    btnAction: 7,
  );

  List<BannerModel> get banners => _banners;
  bool get loading => _loading;
  String? get error => _error;

  /// 홈 화면에서 표시할 활성 배너 (active==true, order 정렬)
  List<BannerModel> get activeBanners {
    // 미디어가 비어 있는 Firestore 배너는 고객 화면의 단색 fallback으로
    // 노출하지 않는다. 새 배너를 추가할 때도 이미지·영상이 있는 배너만 표시한다.
    final active = _banners
        .where(
          (b) =>
              b.active &&
              (b.imageUrl.trim().isNotEmpty ||
                  (b.mobileImageUrl?.trim().isNotEmpty ?? false) ||
                  (b.videoUrl?.trim().isNotEmpty ?? false)),
        )
        .toList();
    if (!active.any((b) => b.id == _singletCollectionBanner.id)) {
      active.add(_singletCollectionBanner);
    }
    if (!active.any((b) => b.id == _tankCollectionBanner.id)) {
      active.add(_tankCollectionBanner);
    }
    // order 기준 정렬 (이미 서비스에서 정렬되지만 이중 보장)
    active.sort((a, b) => a.order.compareTo(b.order));
    // 자동 컬렉션 배너는 운영 배너의 order 값과 무관하게 연속 노출합니다.
    final singletIndex = active.indexWhere(
      (banner) => banner.id == _singletCollectionBanner.id,
    );
    if (singletIndex >= 0) {
      active.removeWhere(
        (banner) =>
            banner.id == _singletCollectionBanner.id ||
            banner.id == _tankCollectionBanner.id,
      );
      var insertAt = singletIndex;
      if (insertAt > active.length) insertAt = active.length;
      active.insert(insertAt, _singletCollectionBanner);
      active.insert(insertAt + 1, _tankCollectionBanner);
    }
    return active;
  }

  BannerProvider() {
    _init();
  }

  void _init() async {
    // 기본 데이터 없으면 시드 (에러 무시 - 이미 데이터 있으면 스킵됨)
    try {
      await BannerService.seedDefaultBanners();
      await BannerService.ensureWinterMainBanner();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }

    // 기존 구독 취소 후 재구독
    await _bannerSub?.cancel();
    _bannerSub = BannerService.watchAllBanners().listen(
      (list) {
        _banners = list;
        _loading = false;
        _error = null;
        notifyListeners();
      },
      onError: (_) {
        if (kDebugMode) debugPrint('client_operation_failed');
        _error = '배너를 불러오지 못했습니다.';
        _loading = false;
        notifyListeners();
        // 에러 발생 시 3초 후 재시도
        Future.delayed(const Duration(seconds: 3), _retryStream);
      },
    );
  }

  /// 스트림 에러 발생 시 재연결 시도
  void _retryStream() {
    if (_banners.isNotEmpty) return; // 이미 데이터 있으면 재시도 불필요
    if (kDebugMode) debugPrint('BannerProvider: retrying stream connection...');
    _bannerSub?.cancel();
    _bannerSub = BannerService.watchAllBanners().listen(
      (list) {
        _banners = list;
        _loading = false;
        _error = null;
        notifyListeners();
      },
      onError: (_) {
        if (kDebugMode) debugPrint('client_operation_failed');
        _error = '배너를 불러오지 못했습니다.';
        _loading = false;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _bannerSub?.cancel();
    super.dispose();
  }
}

// ══════════════════════════════════════════════════════════════
// PointProvider — 포인트 잔액 + 내역 실시간 관리
// ══════════════════════════════════════════════════════════════
class PointProvider extends ChangeNotifier {
  int _balance = 0;
  List<PointHistory> _history = [];
  bool _loading = false;
  StreamSubscription<int>? _balanceSub;
  StreamSubscription<List<PointHistory>>? _historySub;

  int get balance => _balance;
  List<PointHistory> get history => List.unmodifiable(_history);
  bool get isLoading => _loading;

  /// 로그인 후 호출: 잔액 + 내역 실시간 구독
  void loadPoints(String userId) {
    _loading = true;
    // 포인트 화면 진입 시 만료 포인트를 정리합니다. 서비스는 멱등 처리됩니다.
    PointService.expirePoints(userId).catchError((_) => 0);
    notifyListeners();

    // 잔액 구독
    _balanceSub?.cancel();
    _balanceSub = PointService.watchBalance(userId).listen(
      (bal) {
        _balance = bal;
        _loading = false;
        notifyListeners();
      },
      onError: (e) {
        _loading = false;
        notifyListeners();
        if (kDebugMode) debugPrint('client_operation_failed');
      },
    );

    // 내역 구독
    _historySub?.cancel();
    _historySub = PointService.watchHistory(userId).listen(
      (list) {
        _history = list;
        notifyListeners();
      },
      onError: (e) {
        if (kDebugMode) debugPrint('client_operation_failed');
      },
    );
  }

  /// 로그아웃 시 초기화
  void clear() {
    _balanceSub?.cancel();
    _historySub?.cancel();
    _balance = 0;
    _history = [];
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _balanceSub?.cancel();
    _historySub?.cancel();
    super.dispose();
  }
}
