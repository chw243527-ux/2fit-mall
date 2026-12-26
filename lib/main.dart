import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:app_links/app_links.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'firebase_options.dart';
import 'services/fcm_service.dart';
import 'utils/theme.dart';
import 'utils/responsive.dart';
import 'utils/web_refresh_state.dart'
    if (dart.library.html) 'utils/web_refresh_state_html.dart';
import 'providers/providers.dart';
import 'utils/app_localizations.dart';
import 'services/auth_service.dart';
import 'services/order_service.dart';
import 'services/in_app_update_service.dart';
import 'screens/home/splash_screen.dart';
import 'screens/cart/cart_screen.dart';
import 'screens/orders/checkout_screen.dart';
import 'screens/orders/group_order_only_screen.dart';

import 'screens/orders/order_guide_screen.dart';
import 'screens/orders/custom_guide_screen.dart';
import 'screens/orders/group_custom_order_screen.dart';
import 'screens/orders/buyer_design_studio_screen.dart';
import 'models/models.dart';
import 'screens/auth/login_screen.dart';
import 'services/category_service.dart';
import 'screens/chat/chat_screen.dart';
import 'screens/policy/privacy_policy_screen.dart';
import 'screens/policy/account_deletion_screen.dart';
import 'screens/admin/admin_screen.dart';
import 'screens/policy/terms_of_service_screen.dart';
import 'screens/not_found_screen.dart';
import 'screens/products/product_detail_by_id_screen.dart';
import 'screens/products/category_by_name_screen.dart';
import 'screens/mypage/size_profile_screen.dart';
import 'screens/auth/signup_screen.dart';
import 'screens/notifications/notification_center_screen.dart';
import 'screens/main_screen.dart';
import 'screens/payment/payment_result_screen.dart';
import 'screens/payment/payment_checkout_screen.dart';
import 'screens/payment/nextr_group_payment_screen.dart';

Future<bool>? _hiveReadyFuture;

Future<bool> _initializeHiveInBackground() async {
  try {
    await Hive.initFlutter().timeout(const Duration(seconds: 5));
    return true;
  } catch (e) {
    if (kDebugMode) debugPrint('client_operation_failed');
    return false;
  }
}

Future<bool> _initializeFirebaseInBackground() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ).timeout(const Duration(seconds: 10));
    if (!kIsWeb) {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
      FlutterError.onError = crashlytics.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
    }
    await (_hiveReadyFuture ?? Future.value(false));
    await AuthService.configurePersistentAuth();
    AuthService.completeFirebaseInitialization(true);
    if (kDebugMode) debugPrint('✅ Firebase 초기화 성공');
    return true;
  } catch (e) {
    AuthService.completeFirebaseInitialization(false);
    if (kDebugMode) debugPrint('client_operation_failed');
    return false;
  }
}

Future<bool>? _firebaseReadyFuture;

// 관리자 전용 Cloudflare Pages 빌드에서만 true가 됩니다.
const bool adminOnlyBuild = bool.fromEnvironment(
  'ADMIN_ONLY',
  defaultValue: false,
);

class _AppErrorFallback extends StatelessWidget {
  final FlutterErrorDetails details;
  const _AppErrorFallback({required this.details});

  @override
  Widget build(BuildContext context) {
    final message = kDebugMode
        ? details.exceptionAsString()
        : '화면을 불러오는 중 문제가 발생했습니다.';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: Color(0xFF6A1B9A),
                ),
                const SizedBox(height: 16),
                const Text(
                  '화면을 불러오지 못했습니다.',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text('잠시 후 다시 시도해 주세요.', textAlign: TextAlign.center),
                if (kDebugMode) ...[
                  const SizedBox(height: 12),
                  SelectableText(message, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => runApp(const TwoFitMallApp()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('다시 시도'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (details) => _AppErrorFallback(details: details);

  // Kakao SDK 2.x는 runApp() 전에 비동기 초기화가 완료되어야 합니다.
  try {
    await kakao.KakaoSdk.init(
      nativeAppKey: '590de0b0412c1c14f49369bf99268914',
      javaScriptAppKey: 'cc9800839ee51bb010cd0d7046f4b565',
    );
    if (kDebugMode) debugPrint('✅ KakaoSdk 초기화 성공');
  } catch (e) {
    if (kDebugMode) debugPrint('client_operation_failed');
  }
  runApp(const TwoFitMallApp());

  Future<void>(() async {
    _hiveReadyFuture = _initializeHiveInBackground();
    _firebaseReadyFuture = _initializeFirebaseInBackground();

    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    // 선택적 네트워크 초기화는 Firebase 완료 후 첫 프레임 뒤 실행합니다.
    _firebaseReadyFuture!.then((firebaseReady) {
      if (!firebaseReady) return;
      Future<void>(() async {
        try {
          await FcmService.initialize().timeout(const Duration(seconds: 8));
        } catch (e) {
          if (kDebugMode) debugPrint('client_operation_failed');
        }
        try {
          await CategoryService.load().timeout(const Duration(seconds: 8));
          if (kDebugMode) {
            debugPrint(
              '✅ CategoryService 로드: ${CategoryService.mainCategories}',
            );
          }
        } catch (e) {
          if (kDebugMode) debugPrint('client_operation_failed');
        }
      });
    });
  });
}

// 전역 navigatorKey - 브라우저 뒤로가기와 Flutter Navigator 연동
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class _WebInitialRoute {
  final String name;
  final Map<String, String> arguments;

  const _WebInitialRoute(this.name, [this.arguments = const {}]);
}

/// Flutter 웹의 path URL과 hash URL을 앱의 기존 named route로 변환합니다.
///
/// MaterialApp에 `home`이 지정되어 있으면 Flutter가 브라우저의 최초 path를
/// 자동으로 onGenerateRoute에 전달하지 않을 수 있으므로, 초기화 완료 후
/// _AppInit에서 이 값을 pushNamed합니다.
/// URL 경로 조각의 퍼센트 인코딩을 풉니다. (예: %EC%83%81%EC%9D%98 -> 상의)
/// Uri.base.path는 인코딩된 형태라, 풀지 않으면 한글 카테고리명이
/// 카테고리 목록과 일치하지 않아 직접 주소가 NotFound로 떨어집니다.
String _decodeSegment(String segment) {
  try {
    return Uri.decodeComponent(segment);
  } catch (_) {
    return segment;
  }
}

_WebInitialRoute? _readWebInitialRoute() {
  if (!kIsWeb) return null;

  try {
    final base = Uri.base;
    var path = base.path;
    var query = base.queryParameters;

    // Hash URL 방식(예: /#/custom-guide)도 지원합니다.
    if (base.fragment.startsWith('/')) {
      final fragment = Uri.tryParse(base.fragment);
      if (fragment != null) {
        path = fragment.path;
        query = fragment.queryParameters;
      }
    }

    if (path.isEmpty) path = '/';
    final segments = path.split('/')..removeWhere((segment) => segment.isEmpty);

    if (path == '/' || path == '/home') {
      return null;
    }
    if (path == '/product' && query['id']?.isNotEmpty == true) {
      return _WebInitialRoute('/product', {'id': query['id']!});
    }
    if (segments.length == 2 && segments.first == 'product') {
      return _WebInitialRoute('/product', {
        'id': _decodeSegment(segments.last),
      });
    }
    if (path == '/category' && query['name']?.isNotEmpty == true) {
      return _WebInitialRoute('/category', {'name': query['name']!});
    }
    if (segments.length == 2 && segments.first == 'category') {
      return _WebInitialRoute('/category', {
        'name': _decodeSegment(segments.last),
      });
    }
    if (path.startsWith('/payment/group/')) {
      // 결제 링크 라우트는 onGenerateRoute가 path/query 전체를 해석합니다.
      final encodedQuery = Uri(queryParameters: query).query;
      final route = encodedQuery.isEmpty ? path : '$path?$encodedQuery';
      return _WebInitialRoute(route);
    }

    const directRoutes = {
      '/login',
      '/cart',
      '/checkout',
      '/group-order',
      '/group-guide',
      '/group-form',
      '/bulk-order',
      '/group-only',
      '/group-custom-order',
      '/group-order-form',
      '/buyer-design-studio',
      '/order-guide',
      '/custom-guide',
      '/our-designs',
      '/chat',
      '/privacy-policy',
      '/account-deletion',
      '/terms-of-service',
      '/refund-policy',
      '/products',
      '/cart-tab',
      '/mypage',
      '/signup',
      '/size-profile',
      '/notifications',
      '/admin',
      '/payment/success',
      '/payment/fail',
      '/payment/checkout',
    };
    if (!directRoutes.contains(path)) return null;

    final arguments = <String, String>{};
    for (final key in ['id', 'name', 'category', 'search', 'tab']) {
      final value = query[key];
      if (value != null && value.isNotEmpty) arguments[key] = value;
    }
    return _WebInitialRoute(path, arguments);
  } catch (_) {
    return null;
  }
}

/// 웹 새로고침 후 복원할 수 있는 named route만 sessionStorage에 기록합니다.
/// ProductModel 같은 비직렬화 인자는 저장하지 않고, URL 복원에 필요한 ID·이름만 저장합니다.
class _WebRouteStateObserver extends NavigatorObserver {
  void _save(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name == null || name.isEmpty) return;
    final raw = route!.settings.arguments;
    final args = <String, String>{};
    if (raw is Map) {
      for (final key in ['id', 'name', 'category', 'search']) {
        final value = raw[key];
        if (value is String && value.trim().isNotEmpty) {
          args[key] = value;
        }
      }
    } else if (raw is String && raw.trim().isNotEmpty) {
      args['value'] = raw;
    }
    saveWebRouteState(name, args);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _save(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _save(previousRoute);
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _save(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

class TwoFitMallApp extends StatefulWidget {
  const TwoFitMallApp({super.key});

  @override
  State<TwoFitMallApp> createState() => _TwoFitMallAppState();
}

class _TwoFitMallAppState extends State<TwoFitMallApp> {
  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => OrderProvider()),
        ChangeNotifierProvider<LanguageProvider>(
          create: (_) => LanguageProvider(),
        ),
        // LanguageProviderBridge로도 접근 가능하게 (context.loc 사용)
        ProxyProvider<LanguageProvider, LanguageProviderBridge>(
          update: (ctx, lp, _) => lp,
        ),
        ChangeNotifierProvider(create: (_) => ReviewProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => NoticeProvider()),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => SizeProfileProvider()),
        ChangeNotifierProvider(create: (_) => BannerProvider()),
        ChangeNotifierProvider(create: (_) => CouponProvider()),
        ChangeNotifierProvider(create: (_) => PointProvider()),
      ],
      child: MaterialApp(
        title: 'NEXTR',
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        navigatorObservers: [_WebRouteStateObserver()],
        // 웹에서 마우스/터치 드래그 스크롤 모두 활성화
        scrollBehavior: const _AppScrollBehavior(),
        // ── 전역 반응형 처리 ──────────────────────────────────
        // 1) 시스템 textScaler를 0.9~1.2 범위로 클램프
        //    → 접근성 설정에 의해 레이아웃 깨지는 현상 방지
        // 2) 화면 너비 기반 AppTheme(반응형 TextTheme) 적용
        builder: (context, child) {
          final sw = MediaQuery.of(context).size.width;
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: clampedTextScaler(context)),
            child: Theme(
              data: AppTheme.lightTheme(screenWidth: sw),
              child: child!,
            ),
          );
        },
        home: const _AppInit(),
        // 기본 테마 (builder에서 반응형으로 덮어씀)
        theme: AppTheme.lightTheme().copyWith(
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
              TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
              TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
            },
          ),
        ),
        onGenerateRoute: (settings) {
          final routeName = settings.name ?? '';
          // NEXTR 공개 결제 링크: 로그인 없이 서버에서 링크 상태와 금액을 조회합니다.
          if (routeName.startsWith('/payment/group/')) {
            final uri = Uri.tryParse(routeName);
            final segments = uri?.pathSegments ?? const <String>[];
            final success = segments.length >= 3 && segments[2] == 'success';
            final fail = segments.length >= 3 && segments[2] == 'fail';
            final token = success || fail
                ? (uri?.queryParameters['token'] ?? '')
                : (segments.length >= 3 ? segments[2] : '');
            if (token.isNotEmpty) {
              return MaterialPageRoute(
                builder: (_) => NextrGroupPaymentScreen(
                  token: token,
                  isSuccess: success,
                  query: uri?.queryParameters ?? const {},
                ),
                settings: settings,
              );
            }
          }
          // Android가 custom scheme을 Flutter 초기 route로 전달하는 경우
          // twofitmall://naver가 앱의 404 화면으로 빠지지 않게 합니다.
          // 실제 code/state 처리는 AppLinks listener가 AuthService로 전달합니다.
          final lowerRoute = routeName.toLowerCase();
          final isNaverDeepLink =
              lowerRoute.contains('twofitmall:/naver') ||
              lowerRoute.startsWith('/naver') ||
              lowerRoute.startsWith('naver?') ||
              lowerRoute.contains('naver_callback');
          if (isNaverDeepLink) {
            // Android may normalize a custom scheme as twofitmall:/naver,
            // twofitmall://naver, /naver?..., or a callback route. Normalize
            // all forms before handing the URI to AuthService so none can
            // fall through to the generic Flutter 404 screen.
            var raw = routeName;
            if (raw.startsWith('twofitmall:/') &&
                !raw.startsWith('twofitmall://')) {
              raw = raw.replaceFirst('twofitmall:/', 'twofitmall://');
            } else if (raw.startsWith('/naver')) {
              raw = 'twofitmall://naver${raw.substring('/naver'.length)}';
            } else if (raw.startsWith('naver?')) {
              raw = 'twofitmall://naver${raw.substring('naver'.length)}';
            }
            final deepLink = Uri.tryParse(raw);
            if (deepLink != null && deepLink.host == 'naver') {
              AuthService.handleNaverDeepLink(deepLink);
            }
            return MaterialPageRoute(
              builder: (_) => const _AppInit(),
              settings: settings,
            );
          }
          switch (settings.name) {
            case '/login':
              return MaterialPageRoute(
                builder: (_) => const LoginScreen(),
                settings: settings,
              );
            case '/cart':
              return MaterialPageRoute(
                builder: (_) => const CartScreen(),
                settings: settings,
              );
            case '/checkout':
              return MaterialPageRoute(
                builder: (ctx) =>
                    CheckoutScreen(cart: ctx.read<CartProvider>()),
                settings: settings,
              );
            case '/group-order':
            case '/group-guide':
            case '/group-form':
              // 레거시 고객용 링크는 안내/주문서 대신 상품 목록으로 전환합니다.
              return MaterialPageRoute(
                builder: (_) => const GroupOrderOnlyScreen(),
                settings: settings,
              );
            case '/bulk-order':
              return MaterialPageRoute(
                builder: (_) => const GroupOrderOnlyScreen(eligibleOnly: true),
                settings: settings,
              );
            case '/group-only':
              return MaterialPageRoute(
                builder: (_) => const GroupOrderOnlyScreen(),
                settings: settings,
              );
            case '/order-guide':
              return MaterialPageRoute(
                builder: (_) => const OrderGuideScreen(),
                settings: settings,
              );
            case '/custom-guide':
              return MaterialPageRoute(
                builder: (_) => const CustomGuideScreen(),
                settings: settings,
              );
            case '/our-designs':
              return MaterialPageRoute(
                builder: (_) =>
                    const CustomGuideScreen(showDesignGallery: true),
                settings: settings,
              );
            case '/group-custom-order':
            case '/group-order-form':
              // 상품 상세에서만 product 파라미터와 함께 push합니다.
              // 상품 없이 직접 접근하면 홈이 아니라 단체주문 상품 목록으로 안내합니다.
              final product = settings.arguments;
              if (product is ProductModel) {
                return MaterialPageRoute(
                  builder: (_) => GroupCustomOrderScreen(product: product),
                  settings: settings,
                );
              }
              return MaterialPageRoute(
                builder: (_) => const GroupOrderOnlyScreen(),
                settings: settings,
              );
            case '/buyer-design-studio':
              final product = settings.arguments;
              if (product is ProductModel) {
                return MaterialPageRoute(
                  builder: (_) => BuyerDesignStudioScreen(product: product),
                  settings: settings,
                );
              }
              return MaterialPageRoute(
                builder: (_) => const GroupOrderOnlyScreen(),
                settings: settings,
              );
            case '/chat':
              return MaterialPageRoute(
                builder: (_) => const ChatScreen(),
                settings: settings,
              );
            case '/privacy-policy':
              return MaterialPageRoute(
                builder: (_) => const PrivacyPolicyScreen(),
                settings: settings,
              );
            case '/account-deletion':
              return MaterialPageRoute(
                builder: (_) => const AccountDeletionScreen(),
                settings: settings,
              );
            case '/terms-of-service':
              return MaterialPageRoute(
                builder: (_) => const TermsOfServiceScreen(),
                settings: settings,
              );
            // ── 신규 URL 직접 접근 라우트 ──────────────────────
            // 홈
            case '/':
            case '/home':
              return MaterialPageRoute(
                builder: (_) => const MainScreen(initialIndex: 0),
                settings: settings,
              );
            // 상품 목록
            case '/products':
              final args = settings.arguments;
              final category = args is Map ? args['category'] as String? : null;
              final search = args is Map ? args['search'] as String? : null;
              return MaterialPageRoute(
                builder: (_) => MainScreen(
                  initialIndex: 1,
                  initialCategory: category,
                  initialSearch: search,
                ),
                settings: settings,
              );
            // 상품 상세 (/products/:id)
            case '/product':
              final pArgs = settings.arguments;
              final pid = pArgs is Map
                  ? pArgs['id'] as String?
                  : pArgs as String?;
              if (pid != null && pid.isNotEmpty) {
                return MaterialPageRoute(
                  builder: (_) => ProductDetailByIdScreen(productId: pid),
                  settings: settings,
                );
              }
              return MaterialPageRoute(
                builder: (_) => const NotFoundScreen(),
                settings: settings,
              );
            // 카테고리 (/category/:name)
            case '/category':
              final cArgs = settings.arguments;
              final cname = cArgs is Map
                  ? cArgs['name'] as String?
                  : cArgs as String?;
              if (cname != null && cname.isNotEmpty) {
                return MaterialPageRoute(
                  builder: (_) => CategoryByNameScreen(categoryName: cname),
                  settings: settings,
                );
              }
              return MaterialPageRoute(
                builder: (_) => const NotFoundScreen(),
                settings: settings,
              );
            // 장바구니
            case '/cart-tab':
              return MaterialPageRoute(
                builder: (_) => const MainScreen(initialIndex: 2),
                settings: settings,
              );
            // 마이페이지
            case '/mypage':
              return MaterialPageRoute(
                builder: (_) => const MainScreen(initialIndex: 3),
                settings: settings,
              );
            // 회원가입
            case '/signup':
              return MaterialPageRoute(
                builder: (_) => const SignUpScreen(),
                settings: settings,
              );
            // 사이즈 프로필
            case '/size-profile':
              return MaterialPageRoute(
                builder: (_) => const SizeProfileScreen(),
                settings: settings,
              );
            // 알림 센터
            case '/notifications':
              return MaterialPageRoute(
                builder: (_) => const NotificationCenterScreen(),
                settings: settings,
              );
            // 환불 정책 (이용약관의 교환/환불 조항 직접 연결)
            case '/refund-policy':
              return MaterialPageRoute(
                builder: (_) => const TermsOfServiceScreen(),
                settings: settings,
              );
            case '/admin':
              final args = settings.arguments is Map
                  ? Map<String, dynamic>.from(settings.arguments as Map)
                  : const <String, dynamic>{};
              final initialAdminTab = int.tryParse('${args['tab'] ?? ''}');
              return MaterialPageRoute(
                builder: (_) => LoginScreen(
                  redirectPath: '/admin',
                  adminOnly: true,
                  initialAdminTab: initialAdminTab,
                ),
                settings: settings,
              );
            // 토스페이먼츠 결제 성공 콜백
            case '/payment/success':
              return MaterialPageRoute(
                builder: (_) => const PaymentSuccessScreen(),
                settings: settings,
              );
            // 토스페이먼츠 결제 실패 콜백
            case '/payment/fail':
              return MaterialPageRoute(
                builder: (_) => const PaymentFailScreen(),
                settings: settings,
              );
            // 토스페이먼츠 Payment Widget 결제 화면
            case '/payment/checkout':
              return MaterialPageRoute(
                builder: (_) => const PaymentCheckoutScreen(),
                settings: settings,
              );
            default:
              return MaterialPageRoute(
                builder: (_) => const NotFoundScreen(),
                settings: settings,
              );
          }
        },
      ),
    );
  }
}

/// 웹/데스크톱에서 마우스 드래그 스크롤 활성화 + 물리적 스크롤 부드럽게
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  };
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// 앱 초기화 (자동 로그인 세션 복구)
class _AppInit extends StatefulWidget {
  const _AppInit();
  @override
  State<_AppInit> createState() => _AppInitState();
}

class _AppInitState extends State<_AppInit> {
  Timer? _deliveryCheckTimer;
  StreamSubscription<Uri>? _deepLinkSub;
  StreamSubscription<RemoteMessage>? _notificationTapSub;

  @override
  void initState() {
    super.initState();
    _restoreSession();
    // 첫 화면을 막지 않고 Google Play 인앱 업데이트를 백그라운드에서 확인합니다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        InAppUpdateService.checkAndPrompt(context);
      }
    });
    // AppLinks와 모바일 알림 탭 listener는 웹에서 지원되지 않을 수 있으므로
    // 웹 첫 프레임을 방해하지 않도록 Android/iOS에서만 등록합니다.
    if (!kIsWeb) {
      final appLinks = AppLinks();
      // Handle a callback that launched/recreated the app before the stream
      // subscription was attached.
      appLinks.getInitialLink().then((uri) {
        if (uri != null) AuthService.handleNaverDeepLink(uri);
      });
      _deepLinkSub = appLinks.uriLinkStream.listen(
        AuthService.handleNaverDeepLink,
      );
      _notificationTapSub = FirebaseMessaging.onMessageOpenedApp.listen((
        message,
      ) {
        if (!mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) navigatorKey.currentState?.pushNamed('/notifications');
        });
      });
    }
    // 앱 시작 후 1분 뒤 첫 번째 배송완료 자동 체크, 이후 30분마다 반복
    Future.delayed(const Duration(minutes: 1), () {
      if (!mounted) return;
      OrderService.autoCheckDelivered().then((n) {
        if (kDebugMode && n > 0) debugPrint('🚚 자동 배송완료 처리: $n건');
      });
    });
    _deliveryCheckTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      OrderService.autoCheckDelivered().then((n) {
        if (kDebugMode && n > 0) debugPrint('🚚 자동 배송완료 처리: $n건');
      });
    });
  }

  @override
  void dispose() {
    _deliveryCheckTimer?.cancel();
    _deepLinkSub?.cancel();
    _notificationTapSub?.cancel();
    super.dispose();
  }

  Future<void> _restoreSession() async {
    try {
      // Firebase 초기화가 완료된 뒤에만 인증 복구를 시도합니다.
      await (_firebaseReadyFuture ?? Future<bool>.value(false));
      // 종료 상태에서 알림을 눌러 실행된 경우에도 알림센터로 이동합니다.
      RemoteMessage? initialNotification;
      try {
        initialNotification = await FirebaseMessaging.instance
            .getInitialMessage();
      } catch (e) {
        if (kDebugMode) debugPrint('client_operation_failed');
      }
      // 3초 안에 안 되면 포기하고 로그인 화면에서 처리
      final result = await AuthService.restoreSession().timeout(
        const Duration(seconds: 3),
        onTimeout: () => const AuthResult(success: false),
      );
      if (!mounted) return;
      if (result.success && result.user != null) {
        final user = result.user!;
        context.read<UserProvider>().login(user);
        // 모두 백그라운드 비동기 (await 없음 - 스플래시 차단 방지)
        context.read<OrderProvider>().loadUserOrders(user.id);
        context.read<UserProvider>().syncWishlistFromFirestore();
        context.read<NotificationProvider>().loadFromFirestore(user.id);
        context.read<SizeProfileProvider>().loadProfiles(user.id);
        context.read<CouponProvider>().loadValidCoupons(user.id);
        context.read<PointProvider>().loadPoints(user.id);
        FcmService.saveTokenToFirestore(user.id).catchError((e) {
          if (kDebugMode) debugPrint('client_operation_failed');
        });
      }
      // 관리자용 전체 주문 백그라운드 로드
      context.read<OrderProvider>().loadAllOrders();
      if (initialNotification != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) navigatorKey.currentState?.pushNamed('/notifications');
        });
      } else if (mounted) {
        // 최초 웹 URL이 있으면 sessionStorage의 이전 route보다 우선합니다.
        // 그래야 /custom-guide 같은 직접 접근이 stale한 이전 화면으로 바뀌지 않습니다.
        // 신규 route 상태가 없으면 이전 상품 상세 전용 저장값도 호환합니다.
        final initialWebRoute = _readWebInitialRoute();
        final routeState = initialWebRoute == null ? readWebRouteState() : null;
        String? routeName;
        Map<String, String> routeArgs = {};
        if (initialWebRoute != null) {
          routeName = initialWebRoute.name;
          routeArgs = initialWebRoute.arguments;
        } else if (routeState != null && routeState['route'] is String) {
          routeName = routeState['route'] as String;
          final rawArgs = routeState['arguments'];
          if (rawArgs is Map) {
            routeArgs = rawArgs.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            );
          }
        } else {
          final legacyState = readWebRefreshState();
          if (legacyState != null && legacyState.startsWith('product:')) {
            final productId = legacyState.substring('product:'.length).trim();
            if (productId.isNotEmpty) {
              routeName = '/product';
              routeArgs = {'id': productId};
            }
          }
        }
        if (routeName != null && routeName != '/' && routeName != '/home') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              navigatorKey.currentState?.pushNamed(
                routeName!,
                arguments: routeArgs,
              );
            }
          });
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return adminOnlyBuild ? const _AdminAuthGate() : const SplashScreen();
  }
}

/// 관리자 전용 웹 빌드의 시작 화면입니다.
/// Firebase Auth가 복구된 관리자만 대시보드에 들어갈 수 있습니다.
class _AdminAuthGate extends StatefulWidget {
  const _AdminAuthGate();

  @override
  State<_AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends State<_AdminAuthGate> {
  AuthResult? _result;
  int? _initialAdminTab;

  @override
  void initState() {
    super.initState();
    final rawTab = _readWebInitialRoute()?.arguments['tab'];
    _initialAdminTab = int.tryParse(rawTab ?? '');
    _restoreAdminSession();
  }

  Future<void> _restoreAdminSession() async {
    await (_firebaseReadyFuture ?? Future<bool>.value(false));
    final result = await AuthService.restoreSession().timeout(
      const Duration(seconds: 8),
      onTimeout: () => const AuthResult(success: false),
    );
    if (!mounted) return;
    if (result.success && result.user?.isAdmin == true) {
      context.read<UserProvider>().login(result.user!);
    }
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (result.success && result.user?.isAdmin == true) {
      return AdminScreen(initialTab: _initialAdminTab ?? 0, adminOnly: true);
    }
    return const LoginScreen(adminOnly: true);
  }
}

// ── 웹 브라우저 뒤로가기 → Flutter Navigator.pop() 연동 ──
class _WebBackButtonHandler extends StatefulWidget {
  final Widget child;
  const _WebBackButtonHandler({required this.child});
  @override
  State<_WebBackButtonHandler> createState() => _WebBackButtonHandlerState();
}

class _WebBackButtonHandlerState extends State<_WebBackButtonHandler> {
  @override
  Widget build(BuildContext context) {
    // Router가 없을 때도 동작하는 PopScope 대신
    // NavigatorState를 직접 활용
    return widget.child;
  }
}
