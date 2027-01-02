import 'package:material_ui/material_ui.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

import '../widgets/net_image.dart';

import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/providers.dart';
import '../utils/app_localizations.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import 'home/home_screen.dart';
import 'products/product_list_screen.dart';
import 'products/category_detail_screen.dart';
import 'cart/cart_screen.dart';
import 'mypage/mypage_screen.dart';
import 'auth/login_screen.dart';
import '../widgets/app_drawer.dart';
import '../widgets/image_lightbox.dart';
import 'orders/order_guide_screen.dart';
import 'chat/chat_screen.dart';
import '../utils/responsive.dart';
import '../utils/web_refresh_state.dart'
    if (dart.library.html) '../utils/web_refresh_state_html.dart';
import '../models/models.dart';
import '../services/wishlist_coupon_service.dart';
import '../services/in_app_update_service.dart';

// PC 기준 breakpoint
const double kPcBreakpoint = 900;

class MainScreen extends StatefulWidget {
  final int initialIndex;
  final String? initialCategory; // /products?category=상의 등 URL 직접 접근용
  final String? initialSearch; // /products?search=키워드 URL 직접 접근용
  const MainScreen({
    super.key,
    this.initialIndex = 0,
    this.initialCategory,
    this.initialSearch,
  });

  @override
  State<MainScreen> createState() => MainScreenState();
}

class MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  late int _currentIndex;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<dynamic> _myPageKey = GlobalKey(); // MyPageScreen 탭 리셋용
  String? _lastUid; // 유저 변경 감지용
  bool _updateAvailable = false;
  bool _updateCheckCompleted = false;
  bool _checkingUpdate = false;
  DateTime? _lastBackPressedAt;
  Timer? _updatePollingTimer;

  void navigateToMyPage() {
    // 탭을 마이페이지(3)로 이동하면서 내부 탭을 "내 주문"(0)으로 리셋
    _myPageKey.currentState?.resetToFirstTab();
    navigateTo(3);
  }

  void _saveCurrentTabRoute() {
    const routes = ['/home', '/products', '/cart-tab', '/mypage'];
    final index = _currentIndex.clamp(0, routes.length - 1).toInt();
    final args = <String, String>{};
    if (index == 1) {
      if (widget.initialCategory?.trim().isNotEmpty ?? false) {
        args['category'] = widget.initialCategory!.trim();
      }
      if (widget.initialSearch?.trim().isNotEmpty ?? false) {
        args['search'] = widget.initialSearch!.trim();
      }
    }
    saveWebRouteState(routes[index], args);
  }

  void navigateTo(int index) {
    // 마이페이지(3)로 이동 시 내부 탭을 "내 주문"(0)으로 리셋
    if (index == 3) {
      _myPageKey.currentState?.resetToFirstTab();
    }
    setState(() => _currentIndex = index);
    _saveCurrentTabRoute();
    // 탭 전환 시 번역 트리거 (새 화면 텍스트 번역)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LanguageProvider>().triggerTranslation();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex;
    _saveCurrentTabRoute();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final userProv = context.read<UserProvider>();
      final uid = userProv.user?.id;
      _lastUid = uid;
      if (mounted && _currentIndex == 0) {
        Future.delayed(const Duration(milliseconds: 300), _showOnlineOpenPopup);
        // 공지 팝업 후 쿠폰 팝업 (약간 늦게)
        Future.delayed(const Duration(milliseconds: 600), _showCouponPopup);
      }
      // 언어가 한국어가 아닌 경우 화면 첫 빌드 후 번역 트리거
      if (mounted) {
        context.read<LanguageProvider>().triggerTranslation();
        await _checkUpdateForBanner();
        Future<void>.delayed(const Duration(seconds: 8), () {
          if (mounted) _checkUpdateForBanner();
        });
        // Play 반영이 앱 실행 직후 늦게 완료되는 경우를 대비해
        // 화면이 열려 있는 동안 주기적으로 업데이트 상태를 재확인합니다.
        _updatePollingTimer?.cancel();
        _updatePollingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
          if (mounted && !_updateAvailable) _checkUpdateForBanner();
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkUpdateForBanner();
    }
  }

  @override
  void dispose() {
    _updatePollingTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkUpdateForBanner() async {
    if (_checkingUpdate || !mounted) return;
    _checkingUpdate = true;
    final available = await InAppUpdateService.isUpdateAvailable();
    if (mounted) {
      setState(() {
        _updateAvailable = available;
        _updateCheckCompleted = true;
      });
    }
    _checkingUpdate = false;
  }

  Widget _buildUpdateBanner() {
    // 실제 Google Play 업데이트가 감지된 경우에만 배너를 표시합니다.
    // 최신 버전이거나 Play 확인이 실패한 경우에는 사용자에게 혼동을 주지 않도록 숨깁니다.
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !_updateCheckCompleted ||
        !_updateAvailable) {
      return const SizedBox.shrink();
    }
    return _UpdateRequiredBanner(
      onDismiss: () => setState(() => _updateAvailable = false),
    );
  }

  /// 다운로드 가능한 쿠폰이 있을 때 팝업 표시
  void _showCouponPopup() async {
    if (!mounted) return;
    if (_currentIndex != 0) return;

    // 오늘 하루 닫기 상태 확인
    final uid = context.read<UserProvider>().user?.id;
    final dismissed = await _isCouponPopupDismissedToday(uid);
    if (dismissed) return;

    if (!mounted) return;
    final userProv = context.read<UserProvider>();
    // 태블릿부터 PC와 동일한 중앙 팝업 구조를 사용한다.
    final isPc = MediaQuery.of(context).size.width >= 600;

    // 쿠폰 팝업은 별도 StatefulWidget이 스트림으로 쿠폰 목록을 직접 관리
    if (isPc) {
      final r = Responsive.of(context);
      showDialog(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        barrierDismissible: true,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(
            horizontal: r.w(40),
            vertical: r.h(60),
          ),
          child: _CouponDownloadPopup(
            userId: userProv.user?.id,
            isPc: true,
            onDismissToday: () => _dismissCouponPopupToday(userProv.user?.id),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        useRootNavigator: false,
        builder: (_) => _CouponDownloadPopup(
          userId: userProv.user?.id,
          isPc: false,
          onDismissToday: () => _dismissCouponPopupToday(userProv.user?.id),
        ),
      );
    }
  }

  /// 쿠폰 팝업 오늘 하루 닫기 키 (유저별 분리)
  static String _couponPopupDismissKey(String? uid) =>
      uid != null && uid.isNotEmpty
      ? 'coupon_popup_dismiss_$uid'
      : 'coupon_popup_dismiss';

  /// 오늘 이미 쿠폰 팝업을 닫았는지 확인
  Future<bool> _isCouponPopupDismissedToday(String? uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_couponPopupDismissKey(uid));
      if (saved == null) return false;
      final date = DateTime.tryParse(saved);
      if (date == null) return false;
      final now = DateTime.now();
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    } catch (_) {
      return false;
    }
  }

  /// 쿠폰 팝업 오늘 하루 닫기 저장
  Future<void> _dismissCouponPopupToday(String? uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _couponPopupDismissKey(uid),
        DateTime.now().toIso8601String(),
      );
    } catch (_) {}
  }

  static String _onlineOpenDismissKey(String? uid) =>
      uid != null && uid.isNotEmpty
      ? 'nextr_online_open_2027_01_01_dismiss_$uid'
      : 'nextr_online_open_2027_01_01_dismiss';

  Future<bool> _isOnlineOpenPopupDismissedToday(String? uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_onlineOpenDismissKey(uid));
      if (saved == null) return false;
      final date = DateTime.tryParse(saved);
      if (date == null) return false;
      final now = DateTime.now();
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    } catch (_) {
      return false;
    }
  }

  Future<void> _dismissOnlineOpenPopupToday(String? uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _onlineOpenDismissKey(uid),
        DateTime.now().toIso8601String(),
      );
    } catch (_) {}
  }

  Future<void> _showOnlineOpenPopup() async {
    if (!mounted) return;
    // 홈탭(index=0)에서만 팝업 표시
    if (_currentIndex != 0) return;
    final userId = context.read<UserProvider>().user?.id;
    if (await _isOnlineOpenPopupDismissedToday(userId)) return;
    if (!mounted || _currentIndex != 0) return;
    // 태블릿부터 PC와 동일한 중앙 팝업 구조를 사용한다.
    final isPc = MediaQuery.of(context).size.width >= 600;

    final popupWidget = _OnlineOpenPopup(
      onDismissToday: () => _dismissOnlineOpenPopupToday(userId),
      isPc: isPc,
    );

    if (isPc) {
      final r = Responsive.of(context);

      // PC: 화면 중앙 다이얼로그
      showDialog(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.5),
        barrierDismissible: true,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(
            horizontal: r.w(40),
            vertical: r.h(60),
          ),
          child: popupWidget,
        ),
      );
    } else {
      // 모바일: 하단 슬라이드 시트
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.5),
        useRootNavigator: false,
        builder: (_) => popupWidget,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    final width = MediaQuery.of(context).size.width;
    // 모바일만 별도 헤더를 사용하고, 태블릿부터 PC와 동일한 GNB를 사용한다.
    final isPc = width >= 600;
    final userProvider = context.watch<UserProvider>();
    final uid = userProvider.user?.id;

    // 유저 변경 감지 → 새 유저 기준 오픈 팝업 dismiss 상태 확인
    // null → uid: 최초 로그인은 initState에서 처리됨, 여기서는 사용자 교체 시만 동작
    if (uid != _lastUid && _lastUid != null) {
      _lastUid = uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_currentIndex == 0) _showOnlineOpenPopup();
      });
    } else if (uid != _lastUid) {
      _lastUid = uid; // null→uid 변경은 _lastUid만 갱신, 팝업 재실행 안 함
    }

    // 비로그인 사용자도 상품·공지·공개 콘텐츠를 볼 수 있습니다.
    // 구매·주문·마이페이지의 보호 기능은 각 화면에서 로그인 여부를 확인합니다.

    if (isPc) {
      return Column(
        children: [
          _buildUpdateBanner(),
          Expanded(
            child: _PcLayout(
              currentIndex: _currentIndex,
              onTabChanged: navigateTo,
              initialCategory: widget.initialCategory,
              initialSearch: widget.initialSearch,
            ),
          ),
        ],
      );
    }

    // ── 모바일 레이아웃 (BottomNav 제거) ──
    // PopScope: 서브탭에서는 홈으로 돌아가고, 홈에서는 두 번 눌러 종료합니다.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_currentIndex != 0) {
          navigateTo(0);
          return;
        }
        final now = DateTime.now();
        final last = _lastBackPressedAt;
        if (last == null || now.difference(last) > const Duration(seconds: 2)) {
          _lastBackPressedAt = now;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('뒤로가기를 한 번 더 누르면 앱이 종료됩니다.')),
          );
        } else {
          _lastBackPressedAt = null;
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: AppDrawer(onNavigateToMyPage: () => navigateToMyPage()),
        body: Column(
          children: [
            _buildUpdateBanner(),
            Expanded(
              child: IndexedStack(
                index: _currentIndex,
                children: [
                  HomeScreen(scaffoldKey: _scaffoldKey, onNavigate: navigateTo),
                  ProductListScreen(
                    onBack: () => navigateTo(0),
                    initialCategory: widget.initialCategory,
                    searchQuery: widget.initialSearch,
                  ),
                  CartScreen(onBack: () => navigateTo(0)),
                  MyPageScreen(key: _myPageKey, onBack: () => navigateTo(0)),
                ],
              ),
            ),
          ],
        ),
        // bottomNavigationBar 제거 — 로고 클릭으로 홈, 앱바 아이콘으로 이동
      ),
    );
  }
}

class _UpdateRequiredBanner extends StatelessWidget {
  final VoidCallback onDismiss;
  const _UpdateRequiredBanner({required this.onDismiss});

  Future<void> _openStore(BuildContext context) async {
    final opened = await InAppUpdateService.openPlayStore();
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Google Play를 열 수 없습니다. 잠시 후 다시 시도해 주세요.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF3CD),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.system_update_alt_rounded,
                color: Color(0xFF8A5A00),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '업데이트가 필요합니다',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF6B4700),
                      ),
                    ),
                    SizedBox(height: 3),
                    Text('새 버전을 설치하면 더 안정적인 서비스를 이용할 수 있습니다.'),
                    SizedBox(height: 3),
                    Text(
                      '업데이트 방법: 아래 버튼을 누른 뒤 Google Play에서 ‘업데이트’를 선택하세요.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _openStore(context),
                child: const Text('업데이트'),
              ),
              IconButton(
                tooltip: '닫기',
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────
// PC 레이아웃 (상단 GNB + 본문)
// ─────────────────────────────────────────
class _PcLayout extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTabChanged;
  final String? initialCategory;
  final String? initialSearch;

  const _PcLayout({
    required this.currentIndex,
    required this.onTabChanged,
    this.initialCategory,
    this.initialSearch,
  });

  static const _icons = [
    Icons.home_rounded,
    Icons.grid_view_rounded,
    Icons.shopping_bag_rounded,
    Icons.person_rounded,
  ];

  @override
  State<_PcLayout> createState() => _PcLayoutState();
}

class _PcLayoutState extends State<_PcLayout> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  final GlobalKey<ScaffoldState> _pcScaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<dynamic> _pcMyPageKey = GlobalKey(); // MyPageScreen 탭 리셋용

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    final tabs = [loc.navHome, loc.navProducts, loc.navCart, loc.pcMyPage];
    // PopScope: 태블릿/PC에서도 안드로이드 뒤로가기 처리
    // 서브탭 → 홈탭, 홈탭에서는 아무 동작 안 함 (홈이 마지막 종착지)
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (widget.currentIndex != 0) {
          widget.onTabChanged(0);
        }
        // 홈탭(0)에서는 아무것도 하지 않음 → 홈이 마지막 종착지
      },
      child: Scaffold(
        key: _pcScaffoldKey,
        backgroundColor: AppColors.surfaceGray,
        drawer: _buildPcCategoryDrawer(context, loc),
        floatingActionButton: widget.currentIndex == 0
            ? FloatingActionButton.extended(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ChatScreen()),
                ),
                backgroundColor: const Color(0xFF4CAF50),
                icon: const Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: Colors.white,
                ),
                label: Text(
                  loc.pcKakaoChannel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            : null,
        body: Column(
          children: [
            _PcTopBar(
              currentIndex: widget.currentIndex,
              onTabChanged: widget.onTabChanged,
              tabs: tabs,
              icons: _PcLayout._icons,
              scaffoldKey: _pcScaffoldKey,
            ),
            Expanded(
              child: IndexedStack(
                index: widget.currentIndex,
                children: [
                  HomeScreen(onNavigate: widget.onTabChanged),
                  ProductListScreen(
                    onBack: () => widget.onTabChanged(0),
                    initialCategory: widget.initialCategory,
                    searchQuery: widget.initialSearch,
                  ),
                  CartScreen(onBack: () => widget.onTabChanged(0)),
                  MyPageScreen(
                    key: _pcMyPageKey,
                    onBack: () => widget.onTabChanged(0),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPcCategoryDrawer(BuildContext context, AppLocalizations loc) {
    final r = Responsive.of(context);
    return Drawer(
      width: 300,
      backgroundColor: Colors.white,
      child: Column(
        children: [
          // 헤더
          Container(
            color: Colors.white,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 12,
              left: 20,
              right: 8,
              bottom: 16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.category_rounded,
                      color: AppColors.textSecondary,
                      size: 18,
                    ),
                    SizedBox(width: r.w(8)),
                    Text(
                      loc.categoryLabel,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: r.sp(16),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                        size: 20,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                SizedBox(height: r.h(12)),
                // 마이페이지 버튼
                GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    widget.onTabChanged(3);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: r.w(14),
                      vertical: r.h(10),
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceGray,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          color: AppColors.textSecondary,
                          size: 16,
                        ),
                        SizedBox(width: r.w(8)),
                        Text(
                          loc.myPageLabel,
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: r.sp(13),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.textHint,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          // 전체 상품 링크
          ListTile(
            leading: const Icon(
              Icons.grid_view_rounded,
              size: 20,
              color: AppColors.primary,
            ),
            title: Text(
              loc.allProducts,
              style: TextStyle(
                fontSize: r.sp(14),
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      const ProductListScreen(initialCategory: '전체'),
                ),
              );
            },
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
          // 카테고리 목록
          Expanded(
            child: ListView.builder(
              itemCount: getCategories(loc).length,
              itemBuilder: (_, i) {
                final cat = getCategories(loc)[i];
                return _PcDrawerCategoryTile(
                  cat: cat,
                  onClose: () => Navigator.pop(context),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────
// PC 상단 GNB (쇼핑몰 스타일 헤더)
// ─────────────────────────────────────────
class _PcTopBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTabChanged;
  final List<String> tabs;
  final List<IconData> icons;
  final GlobalKey<ScaffoldState>? scaffoldKey;

  const _PcTopBar({
    required this.currentIndex,
    required this.onTabChanged,
    required this.tabs,
    required this.icons,
    this.scaffoldKey,
  });

  @override
  State<_PcTopBar> createState() => _PcTopBarState();
}

// ─── PC 언어 선택 버튼 (독립 위젯) ───
class _PcLanguageBtn extends StatelessWidget {
  const _PcLanguageBtn();

  void _showSheet(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => ChangeNotifierProvider.value(
        value: context.read<LanguageProvider>(),
        child: const _LangDialog(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Consumer<LanguageProvider>(
      builder: (_, lp, __) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _showSheet(context),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: r.w(12),
              vertical: r.h(7),
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F8FA),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  lp.language.flagEmoji,
                  style: TextStyle(fontSize: r.sp(16)),
                ),
                SizedBox(width: r.w(6)),
                Text(
                  lp.language.code,
                  style: TextStyle(
                    fontSize: r.sp(12),
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(width: r.w(4)),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: Color(0xFF777777),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── 언어 선택 다이얼로그 (Consumer 분리) ───
class _LangDialog extends StatefulWidget {
  const _LangDialog();
  @override
  State<_LangDialog> createState() => _LangDialogState();
}

class _LangDialogState extends State<_LangDialog> {
  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    final langProv = context.watch<LanguageProvider>();
    final loc = langProv.loc;
    final isTranslating = langProv.isTranslating;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          padding: EdgeInsets.all(r.w(20)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── 헤더 ──
              Row(
                children: [
                  const Icon(
                    Icons.language_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: r.w(8)),
                  Expanded(
                    child: Text(
                      loc.mainLanguageSelect,
                      style: TextStyle(
                        fontSize: r.sp(15),
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              SizedBox(height: r.h(16)),
              // ── 번역 진행 표시 ──
              if (isTranslating && langProv.language != AppLanguage.korean)
                Padding(
                  padding: EdgeInsets.only(bottom: r.h(12)),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: r.w(12),
                      vertical: r.h(8),
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F7FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF90CAF9)),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(width: r.w(8)),
                        Text(
                          loc.t('번역_중', '번역 중...'),
                          style: TextStyle(
                            fontSize: r.sp(12),
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              // ── 언어 목록 ──
              ...AppLanguage.values.map((lang) {
                final r = Responsive.of(context);
                final isSel = langProv.language == lang;
                return Padding(
                  padding: EdgeInsets.only(bottom: r.h(8)),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        langProv.setLanguage(lang);
                        Navigator.pop(context);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: EdgeInsets.symmetric(
                          horizontal: r.w(16),
                          vertical: r.h(12),
                        ),
                        decoration: BoxDecoration(
                          color: isSel
                              ? AppColors.primary
                              : const Color(0xFFF7F8FA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSel
                                ? AppColors.primary
                                : const Color(0xFFE8E8E8),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              lang.flagEmoji,
                              style: TextStyle(fontSize: r.sp(20)),
                            ),
                            SizedBox(width: r.w(12)),
                            Expanded(
                              child: Text(
                                lang.nativeName,
                                style: TextStyle(
                                  fontSize: r.sp(14),
                                  fontWeight: FontWeight.w700,
                                  color: isSel
                                      ? Colors.white
                                      : AppColors.primary,
                                ),
                              ),
                            ),
                            Text(
                              lang.code,
                              style: TextStyle(
                                fontSize: r.sp(11),
                                fontWeight: FontWeight.w600,
                                color: isSel
                                    ? Colors.white70
                                    : AppColors.textHint,
                              ),
                            ),
                            if (isSel) ...[
                              SizedBox(width: r.w(6)),
                              const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _PcTopBarState extends State<_PcTopBar> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    final isLoggedIn = context.watch<UserProvider>().isLoggedIn;
    final isTablet = MediaQuery.of(context).size.width < kPcBreakpoint;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isTablet)
            // ══════════════════════════════════════════
            // 줄 1: 최상단 유틸바 (화이트 미니멀)
            // ══════════════════════════════════════════
            Container(
              height: 36,
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.border, width: 0.8),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: r.w(24)),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.local_shipping_outlined,
                          color: AppColors.textSecondary,
                          size: 13,
                        ),
                        SizedBox(width: r.w(6)),
                        Text(
                          loc.pcFreeShipping,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: r.sp(12),
                          ),
                        ),
                        const Spacer(),
                        _utilBtn(
                          loc.pcCustomerCenter,
                          Icons.headset_mic_outlined,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ChatScreen(),
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(24)),
                        _utilBtn(
                          loc.pcOrderLookup,
                          Icons.receipt_long_outlined,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const OrderGuideScreen(),
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(24)),
                        _utilBtn(
                          loc.pcKakaoChannel,
                          Icons.chat_bubble_outline_rounded,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ChatScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // ══════════════════════════════════════════
          // 줄 2: 햄버거 + 로고 + 검색창 + 마이페이지/장바구니
          // ══════════════════════════════════════════
          Container(
            height: 80,
            color: Colors.white,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: r.w(24)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // ── 햄버거 메뉴 (로고 왼쪽) ──
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () =>
                              widget.scaffoldKey?.currentState?.openDrawer(),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceGray,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.menu_rounded,
                              size: 20,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: r.w(16)),

                      // ── 로고 ──
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => widget.onTabChanged(0),
                          child: SizedBox(
                            height: 44,
                            child: Image.asset(
                              'assets/images/nextr_logo.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: isTablet ? r.w(12) : r.w(32)),

                      // ── 검색창 (중앙 확장) ──
                      Expanded(child: _SearchBar(loc: loc)),
                      SizedBox(width: isTablet ? r.w(8) : r.w(20)),

                      // ── 로그인 또는 마이페이지 ──
                      _topIcon(
                        icon: isLoggedIn
                            ? Icons.person_outline_rounded
                            : Icons.login_rounded,
                        label: isLoggedIn ? loc.pcMyPage : loc.login,
                        onTap: isLoggedIn
                            ? () => widget.onTabChanged(3)
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LoginScreen(
                                    redirectPath: switch (widget.currentIndex) {
                                      1 => '/products',
                                      2 => '/cart',
                                      3 => '/mypage',
                                      _ => null,
                                    },
                                  ),
                                ),
                              ),
                      ),
                      SizedBox(width: r.w(8)),

                      // ── 장바구니 (뱃지) ──
                      Consumer<CartProvider>(
                        builder: (_, cart, __) => _topIconBadge(
                          icon: Icons.shopping_bag_outlined,
                          label: loc.pcCartLabel,
                          badge: cart.itemCount,
                          onTap: () => widget.onTabChanged(2),
                        ),
                      ),
                      SizedBox(width: isTablet ? r.w(8) : r.w(16)),

                      // ── 구분선 ──
                      Container(width: 1, height: 28, color: AppColors.border),
                      SizedBox(width: isTablet ? r.w(8) : r.w(16)),

                      // ── 언어 선택 버튼 ──
                      const _PcLanguageBtn(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── 유틸바 버튼 ───
  Widget _utilBtn(String label, IconData icon, {VoidCallback? onTap}) {
    final r = Responsive.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, color: AppColors.textSecondary, size: 12),
            SizedBox(width: r.w(4)),
            Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(11.5),
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── 2줄 아이콘 (아이콘 + 라벨) ───
  Widget _topIcon({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final r = Responsive.of(context);
    final compact = MediaQuery.of(context).size.width < kPcBreakpoint;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: compact ? 92 : 116,
            minHeight: compact ? 56 : 46,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? r.w(7) : r.w(14),
            vertical: r.h(7),
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border, width: 0.8),
          ),
          child: compact
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 22, color: AppColors.primary),
                    SizedBox(height: r.h(2)),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 20, color: AppColors.primary),
                    SizedBox(width: r.w(7)),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: r.sp(12),
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  // ─── 2줄 아이콘 + 뱃지 ───
  Widget _topIconBadge({
    required IconData icon,
    required String label,
    required int badge,
    required VoidCallback onTap,
  }) {
    final r = Responsive.of(context);
    final compact = MediaQuery.of(context).size.width < kPcBreakpoint;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: compact ? 92 : 116,
            minHeight: compact ? 56 : 46,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? r.w(7) : r.w(14),
            vertical: r.h(7),
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border, width: 0.8),
          ),
          child: compact
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _cartIcon(icon, badge, r, 24),
                    SizedBox(height: r.h(2)),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _cartIcon(icon, badge, r, 20),
                    SizedBox(width: r.w(7)),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: r.sp(12),
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _cartIcon(IconData icon, int badge, Responsive r, double size) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, size: size, color: AppColors.primary),
        if (badge > 0)
          Positioned(
            top: -6,
            right: -8,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: EdgeInsets.all(r.w(2)),
              decoration: const BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  badge > 9 ? '9+' : '$badge',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: r.sp(9),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────
// PC 검색창 위젯
// ─────────────────────────────────────────
class _SearchBar extends StatefulWidget {
  final AppLocalizations loc;
  const _SearchBar({required this.loc});

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  final _ctrl = TextEditingController();

  void _search() {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductListScreen(searchQuery: q)),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    return SizedBox(
      height: 48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFF7F8FA),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(width: 14),
            const Icon(
              Icons.search_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _ctrl,
                onSubmitted: (_) => _search(),
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  hintText: widget.loc.pcSearchHint,
                  hintStyle: TextStyle(
                    color: AppColors.textHint,
                    fontSize: r.sp(13),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                style: TextStyle(fontSize: r.sp(13), color: AppColors.primary),
              ),
            ),
            // 검색 버튼 — 고정 패딩으로 잘림 방지
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: _search,
                child: Container(
                  margin: const EdgeInsets.all(5),
                  constraints: const BoxConstraints(minWidth: 76),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    widget.loc.pcSearchBtn,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w700,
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
}

// ─────────────────────────────────────────
// PC 하단 푸터
// ─────────────────────────────────────────
// ignore: unused_element
class _PcFooter extends StatelessWidget {
  final ValueChanged<int>? onTabChanged;
  // ignore: unused_element_parameter
  const _PcFooter({this.onTabChanged});

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    return Container(
      color: AppColors.primary,
      padding: EdgeInsets.symmetric(vertical: r.h(40)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: r.w(24)),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 브랜드
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => onTabChanged?.call(0),
                            child: Text(
                              'NEXTR',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: r.sp(22),
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                          SizedBox(height: r.h(10)),
                          Text(
                            loc.footerBrandDesc,
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: r.sp(13),
                              height: 1.7,
                            ),
                          ),
                          SizedBox(height: r.h(20)),
                          _footerInfoRow('🏢 ${AppConstants.companyName}', r),
                          _footerInfoRow('👤 대표자: ${AppConstants.ceoName}', r),
                          _footerInfoRow(
                            '📍 ${AppConstants.companyAddress}',
                            r,
                          ),
                          _footerInfoRow(
                            '📋 사업자등록번호: ${AppConstants.businessRegNumber}',
                            r,
                          ),
                          _footerInfoRow(
                            '🛒 통신판매업신고번호: ${AppConstants.ecommerceRegNumber.isEmpty ? "심사 중" : AppConstants.ecommerceRegNumber}',
                            r,
                          ),
                          _footerInfoRow(
                            '📞 ${AppConstants.customerServicePhone}',
                            r,
                          ),
                          _footerInfoRow(
                            '✉ ${AppConstants.customerServiceEmail}',
                            r,
                          ),
                          _footerInfoRow(
                            '💬 카카오톡 ${AppConstants.kakaoTalkId}',
                            r,
                          ),
                          _footerInfoRow(
                            '🕐 ${AppConstants.customerServiceHours.replaceAll("\n", " / ")}',
                            r,
                          ),
                          _footerInfoRow(
                            context.loc.t('토일공휴일_휴무', '🚫 토·일·공휴일 휴무'),
                            r,
                          ),
                          SizedBox(height: r.h(12)),
                          // ── 엘리트 선수 전용 안내 ──
                          GestureDetector(
                            onTap: () async {
                              final uri = Uri(
                                scheme: 'tel',
                                path: AppConstants.eliteAthletePhone.replaceAll(
                                  '-',
                                  '',
                                ),
                              );
                              // ignore: deprecated_member_use
                              if (await canLaunchUrl(uri)) launchUrl(uri);
                            },
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: r.w(12),
                                vertical: r.h(10),
                              ),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    AppColors.primary,
                                    AppColors.primaryLight,
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.emoji_events_rounded,
                                    color: Colors.amber,
                                    size: 18,
                                  ),
                                  SizedBox(width: r.w(8)),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          context.loc.t(
                                            '엘리트_선수_주문_전용_상담',
                                            '🏅 엘리트 선수 주문 전용 상담',
                                          ),
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: r.sp(11),
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        SizedBox(height: r.h(2)),
                                        Text(
                                          AppConstants.eliteAthletePhone,
                                          style: TextStyle(
                                            color: Colors.amber,
                                            fontSize: r.sp(13),
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: r.w(8),
                                      vertical: r.h(4),
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.amber,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.phone_rounded,
                                          size: 12,
                                          color: Colors.black87,
                                        ),
                                        SizedBox(width: r.w(3)),
                                        Text(
                                          context.loc.t('전화', '전화'),
                                          style: TextStyle(
                                            fontSize: r.sp(11),
                                            fontWeight: FontWeight.w800,
                                            color: Colors.black87,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(height: r.h(16)),
                          // 소셜 링크 버튼
                          Row(
                            children: [
                              _socialBtn(
                                loc.footerKakao,
                                const Color(0xFFFFE000),
                                Colors.black,
                                () => Navigator.pushNamed(context, '/chat'),
                                r,
                              ),
                              SizedBox(width: r.w(8)),
                              _socialBtn(
                                loc.pcCustomerCenter,
                                AppColors.primary,
                                Colors.white,
                                () => Navigator.pushNamed(context, '/chat'),
                                r,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: r.w(40)),
                    // 링크 그룹들
                    _footerLinkCol(loc.footerShopGuide, [
                      _FooterLink(
                        loc.footerProductList,
                        () => onTabChanged?.call(1),
                      ),
                      _FooterLink(
                        loc.footerDeliveryGuide,
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const OrderGuideScreen(),
                          ),
                        ),
                      ),
                      _FooterLink(
                        loc.footerReturnPolicy,
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const OrderGuideScreen(),
                          ),
                        ),
                      ),
                      _FooterLink(
                        loc.footerSizeGuide,
                        () => onTabChanged?.call(1),
                      ),
                    ], r),
                    SizedBox(width: r.w(40)),
                    _footerLinkCol(loc.footerOrderService, [
                      _FooterLink(loc.footerKakaoChannel, () async {
                        final appUrl = Uri.parse(
                          'https://pf.kakao.com/_MQxjXX/chat',
                        );
                        final webUrl = Uri.parse(
                          'https://pf.kakao.com/_MQxjXX/chat',
                        );
                        if (await canLaunchUrl(appUrl)) {
                          await launchUrl(appUrl);
                        } else if (await canLaunchUrl(webUrl)) {
                          await launchUrl(
                            webUrl,
                            mode: LaunchMode.externalApplication,
                          );
                        }
                      }),
                      _FooterLink(
                        loc.footerOrderStatus,
                        () => onTabChanged?.call(3),
                      ),
                      _FooterLink(loc.navCart, () => onTabChanged?.call(2)),
                    ], r),
                    SizedBox(width: r.w(40)),
                    _footerLinkCol(loc.footerSupport, [
                      _FooterLink(
                        loc.footerInquiry,
                        () => Navigator.pushNamed(context, '/chat'),
                      ),
                      _FooterLink(
                        loc.footerFaq,
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const OrderGuideScreen(),
                          ),
                        ),
                      ),
                      _FooterLink(loc.pcMyPage, () => onTabChanged?.call(3)),
                      _FooterLink(
                        loc.footerKakaoChannel,
                        () => Navigator.pushNamed(context, '/chat'),
                      ),
                    ], r),
                  ],
                ),
                SizedBox(height: r.h(28)),
                const Divider(color: Colors.white12),
                SizedBox(height: r.h(16)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      AppConstants.copyright,
                      style: TextStyle(
                        color: Colors.white30,
                        fontSize: r.sp(12),
                      ),
                    ),
                    Row(
                      children: [
                        InkWell(
                          onTap: () =>
                              Navigator.pushNamed(context, '/terms-of-service'),
                          child: Text(
                            loc.footerTerms,
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: r.sp(12),
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(16)),
                        InkWell(
                          onTap: () =>
                              Navigator.pushNamed(context, '/privacy-policy'),
                          child: Text(
                            loc.footerPrivacy,
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: r.sp(12),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(16)),
                        InkWell(
                          onTap: () =>
                              Navigator.pushNamed(context, '/account-deletion'),
                          child: Text(
                            context.loc.t('계정 삭제 요청', '계정 삭제 요청'),
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: r.sp(12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footerInfoRow(String text, Responsive r) {
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(5)),
      child: Text(
        text,
        style: TextStyle(color: Colors.white54, fontSize: r.sp(12.5)),
      ),
    );
  }

  Widget _socialBtn(
    String label,
    Color bg,
    Color fg,
    VoidCallback onTap,
    Responsive r,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: r.w(14), vertical: r.h(7)),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: r.sp(12),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _footerLinkCol(String title, List<_FooterLink> links, Responsive r) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: r.sp(14),
            ),
          ),
          SizedBox(height: r.h(14)),
          ...links.map(
            (link) => Padding(
              padding: EdgeInsets.only(bottom: r.h(10)),
              child: link.onTap != null
                  ? InkWell(
                      onTap: link.onTap,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 2,
                        ),
                        child: Text(
                          link.label,
                          style: TextStyle(
                            color: AppColors.textHint,
                            fontSize: r.sp(13),
                          ),
                        ),
                      ),
                    )
                  : Text(
                      link.label,
                      style: TextStyle(
                        color: Colors.white38,
                        fontSize: r.sp(13),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterLink {
  final String label;
  final VoidCallback? onTap;
  const _FooterLink(this.label, this.onTap);
}

// ─────────────────────────────────────────
// NEXTR 온라인 오픈 팝업 (2027.01.01)
// ─────────────────────────────────────────
class _OnlineOpenPopup extends StatelessWidget {
  final VoidCallback onDismissToday;
  final bool isPc;

  const _OnlineOpenPopup({required this.onDismissToday, required this.isPc});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final popupWidth = isPc ? 480.0 : width;
    // 원본 파일은 1080×1050입니다. 이전에는 존재하지 않는 1080×1435
    // 비율을 사용해 하단에 불필요한 여백이 생기고 상세 내용이 작아 보였습니다.
    final imageHeight = popupWidth * 1050 / 1080;

    return Container(
      width: popupWidth,
      constraints: BoxConstraints(
        // 모바일에서는 팝업이 화면 대부분을 덮지 않도록 제한하고,
        // 긴 공지 이미지는 내부에서만 스크롤합니다.
        maxHeight: screenHeight * (isPc ? 0.90 : 0.82),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(18),
          bottom: isPc ? const Radius.circular(18) : Radius.zero,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Scrollbar(
        thumbVisibility: isPc,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isPc)
                SizedBox(
                  height: 46,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      Positioned(
                        right: 8,
                        top: 5,
                        child: IconButton(
                          tooltip: '닫기',
                          icon: const Icon(Icons.close_rounded, size: 22),
                          color: AppColors.textSecondary,
                          splashRadius: 22,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
              GestureDetector(
                onTap: () => showImageLightbox(context, const [
                  'asset:assets/images/nextr_online_open_2027_01_01.png',
                ]),
                child: Image.asset(
                  'assets/images/nextr_online_open_2027_01_01.png',
                  width: popupWidth,
                  height: imageHeight,
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topCenter,
                ),
              ),
              Container(
                color: Colors.white,
                height: isPc ? 60 : 64,
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () {
                          onDismissToday();
                          Navigator.of(context).pop();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          shape: const RoundedRectangleBorder(),
                          minimumSize: const Size(0, 56),
                        ),
                        child: const Text(
                          '오늘 하루 보지 않기',
                          style: TextStyle(fontSize: 15),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          shape: const RoundedRectangleBorder(),
                          minimumSize: const Size(0, 56),
                        ),
                        child: const Text(
                          '닫기',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: isPc ? 0 : MediaQuery.paddingOf(context).bottom),
            ],
          ),
        ),
      ),
    );
  }
}

// _MobileBottomNav 제거됨 — 하단 네비게이션바 사용하지 않음

// ─────────────────────────────────────────
// 공지사항 팝업 다이얼로그 (MainScreen 레벨에서 표시)
// ─────────────────────────────────────────
class _NoticePopupDialog extends StatefulWidget {
  final List<NoticeModel> notices;
  final AppLanguage language;
  final AppLocalizations loc;
  final VoidCallback onDismissToday;
  final bool isPc;

  const _NoticePopupDialog({
    required this.notices,
    required this.language,
    required this.loc,
    required this.onDismissToday,
    required this.isPc,
  });

  @override
  State<_NoticePopupDialog> createState() => _NoticePopupDialogState();
}

class _NoticePopupDialogState extends State<_NoticePopupDialog> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  int _page = 0;
  double? _imageAspectRatio; // 실제 이미지 가로/세로 비율 (동적 로드)

  @override
  void initState() {
    super.initState();
    _loadImageSize();
  }

  void _loadImageSize() {
    final url = widget.notices[_page].imageUrl;
    if (url.isEmpty) return;
    setState(() => _imageAspectRatio = null);
    final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
    stream.addListener(
      ImageStreamListener((info, _) {
        if (!mounted) return;
        final w = info.image.width.toDouble();
        final h = info.image.height.toDouble();
        if (w > 0 && h > 0) setState(() => _imageAspectRatio = w / h);
      }),
    );
  }

  // ── 테마별 그라디언트 (이미지 없을 때 배너 배경) ──
  static const Map<String, List<Color>> _themeGradients = {
    'general': [AppColors.primary, AppColors.primaryLight],
    'event': [AppColors.primary, AppColors.primaryLight],
    'delivery': [AppColors.primary, AppColors.primaryLight],
    'warning': [AppColors.primary, AppColors.primaryLight],
    'update': [AppColors.primary, AppColors.primaryLight],
    'promo': [AppColors.primary, AppColors.primaryLight],
    'holiday': [AppColors.primary, AppColors.primaryLight],
    'newitem': [AppColors.primary, AppColors.primaryLight],
    'weather': [AppColors.primary, AppColors.primaryLight],
    'review': [AppColors.primary, AppColors.primaryLight],
  };

  List<Color> _gradientColors(String theme) =>
      _themeGradients[theme] ?? _themeGradients['general']!;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    final notice = widget.notices[_page];
    final title = notice.localizedTitle(widget.language);
    final content = notice.localizedContent(widget.language);
    final total = widget.notices.length;
    final sw = MediaQuery.of(context).size.width;
    final sh = MediaQuery.of(context).size.height;
    final hasImage = notice.imageUrl.isNotEmpty;
    final gradColors = _gradientColors(notice.theme);
    final emoji = NoticeThemeHelper.themeEmoji[notice.theme] ?? '📢';

    // 하단 시트 최대 너비 (PC 대응)
    final sheetW = sw > 600 ? 480.0 : sw;
    // 실제 이미지 비율로 정확한 높이 계산 (위아래 여백 없음)
    // - 비율 로드 전: 화면 높이 30% shimmer placeholder
    // - 비율 로드 후: sheetW / ratio (최대 sh*0.80)
    final imgH = hasImage
        ? (_imageAspectRatio != null
              ? (sheetW / _imageAspectRatio!).clamp(80.0, sh * 0.80)
              : (sh * 0.30).clamp(120.0, 200.0))
        : (sh * 0.35).clamp(180.0, 300.0);

    // 팝업 외곽은 흰색 미니멀 컨셉에 맞춰 각진 사각형으로 표시한다.
    const borderRadius = BorderRadius.zero;

    return Container(
      width: sheetW,
      constraints: BoxConstraints(maxHeight: sh * 0.90),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: borderRadius,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Scrollbar(
          thumbVisibility: widget.isPc,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                // ① 이미지 / 그라디언트 배너
                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                Stack(
                  children: [
                    // 배경: 이미지 or 그라디언트
                    // 이미지: 정확한 비율 높이로 컨테이너 고정 → 위아래 여백 없음
                    SizedBox(
                      width: sheetW,
                      height: imgH,
                      child: hasImage
                          ? NetImage(
                              notice.imageUrl,
                              width: sheetW,
                              height: imgH,
                              fit: BoxFit.fill, // 컨테이너=이미지 비율 → fill로 딱 맞춤
                              alignment: Alignment.topCenter,
                            )
                          : _buildGradientBg(gradColors, emoji, title),
                    ),

                    // ── 드래그 핸들: 모바일 + 이미지 위에 오버레이 ──
                    if (!widget.isPc)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),

                    // 우상단 X 닫기 버튼
                    Positioned(
                      top: 12,
                      right: 12,
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.32),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                      ),
                    ),

                    // 좌하단 '01 / 01' 캡슐
                    Positioned(
                      left: 16,
                      bottom: 14,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: r.w(11),
                          vertical: r.h(5),
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.50),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${(_page + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: r.sp(11),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                // ② 제목 + 본문 텍스트 영역
                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                Container(
                  color: Colors.white,
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    r.w(20),
                    r.h(16),
                    r.w(20),
                    r.h(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: r.sp(21),
                          fontWeight: FontWeight.w800,
                          height: 1.4,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (content.isNotEmpty) ...[
                        SizedBox(height: r.h(6)),
                        Text(
                          content,
                          style: TextStyle(
                            fontSize: r.sp(16),
                            color: AppColors.textSecondary,
                            height: 1.7,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                // ③ 하단 버튼 바
                // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
                Container(
                  color: Colors.white,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(height: 1, color: AppColors.border),
                      SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Expanded(
                              child: TextButton(
                                onPressed: () {
                                  widget.onDismissToday();
                                  Navigator.of(context).pop();
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  padding: EdgeInsets.zero,
                                  shape: const RoundedRectangleBorder(),
                                  minimumSize: const Size(0, 52),
                                ),
                                child: Text(
                                  widget.loc.noticeDontShowToday,
                                  style: TextStyle(
                                    fontSize: r.sp(15),
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: TextButton(
                                onPressed: total > 1 && _page < total - 1
                                    ? () {
                                        setState(() => _page++);
                                        _loadImageSize();
                                      }
                                    : () => Navigator.of(context).pop(),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textPrimary,
                                  padding: EdgeInsets.zero,
                                  shape: const RoundedRectangleBorder(),
                                  minimumSize: const Size(0, 52),
                                ),
                                child: Text(
                                  total > 1 && _page < total - 1
                                      ? widget.loc.noticeNext
                                      : widget.loc.noticeConfirm,
                                  style: TextStyle(
                                    fontSize: r.sp(15),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // iOS 홈 인디케이터 여백 (모바일만)
                      if (!widget.isPc)
                        SizedBox(height: MediaQuery.of(context).padding.bottom),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 테마 그라디언트 배너 (이미지 없을 때)
  Widget _buildGradientBg(List<Color> colors, String emoji, String title) {
    final r = Responsive.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // 그라디언트 배경
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        // 장식용 반투명 원
        Positioned(
          right: -40,
          top: -40,
          child: Container(
            width: 200,
            height: 200,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
        ),
        Positioned(
          left: -30,
          bottom: -30,
          child: Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
        ),
        // 이모지 + 제목 (하단 왼쪽 정렬)
        Positioned(
          left: 22,
          right: 22,
          bottom: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: TextStyle(fontSize: r.sp(52))),
              SizedBox(height: r.h(12)),
              Text(
                title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: r.sp(20),
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                  letterSpacing: -0.3,
                  shadows: const [Shadow(color: Colors.black26, blurRadius: 8)],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────
// PC 드로어 카테고리 타일 (아코디언)
// ─────────────────────────────────────────
class _PcDrawerCategoryTile extends StatefulWidget {
  final CategoryData cat;
  final VoidCallback onClose;
  const _PcDrawerCategoryTile({required this.cat, required this.onClose});

  @override
  State<_PcDrawerCategoryTile> createState() => _PcDrawerCategoryTileState();
}

class _PcDrawerCategoryTileState extends State<_PcDrawerCategoryTile> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    // ignore: unused_local_variable
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    final cat = widget.cat;
    return Column(
      children: [
        ListTile(
          leading: Icon(cat.icon, size: 20, color: cat.color),
          title: Text(
            cat.name,
            style: TextStyle(
              fontSize: r.sp(13),
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          trailing: cat.subCategories.isNotEmpty
              ? Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                )
              : const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
          onTap: () {
            if (cat.subCategories.isNotEmpty) {
              setState(() => _expanded = !_expanded);
            } else {
              widget.onClose();
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CategoryDetailScreen(
                    categoryName: cat.name,
                    categoryColor: cat.color,
                    categoryIcon: cat.icon,
                    subCategories: cat.subCategories,
                  ),
                ),
              );
            }
          },
        ),
        if (_expanded && cat.subCategories.isNotEmpty)
          ...cat.subCategories.map(
            (sub) => ListTile(
              contentPadding: EdgeInsets.only(left: r.w(56), right: r.w(16)),
              title: Text(
                sub.name,
                style: TextStyle(
                  fontSize: r.sp(12),
                  color: AppColors.textSecondary,
                ),
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: AppColors.border,
              ),
              dense: true,
              onTap: () {
                widget.onClose();
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CategoryDetailScreen(
                      categoryName: cat.name,
                      categoryColor: cat.color,
                      categoryIcon: cat.icon,
                      subCategories: cat.subCategories,
                    ),
                  ),
                );
              },
            ),
          ),
        const Divider(height: 1, indent: 16, endIndent: 16),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════
// 쿠폰 다운로드 팝업
// ══════════════════════════════════════════════════════
class _CouponDownloadPopup extends StatefulWidget {
  final String? userId;
  final bool isPc;

  /// 오늘 하루 닫기 콜백 (null이면 버튼 미표시 — 배너 팝업 등에서 재사용 시)
  final VoidCallback? onDismissToday;

  const _CouponDownloadPopup({
    this.userId,
    required this.isPc,
    this.onDismissToday,
  });

  @override
  State<_CouponDownloadPopup> createState() => _CouponDownloadPopupState();
}

class _CouponDownloadPopupState extends State<_CouponDownloadPopup> {
  Set<String> _downloadedIds = {};
  // couponId → true(다운로드 중), false(완료/대기)
  final Map<String, bool> _loadingMap = {};
  bool _initLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadDownloaded();
  }

  Future<void> _loadDownloaded() async {
    if (widget.userId != null) {
      final ids = await CouponService.getDownloadedCouponIds(widget.userId!);
      if (mounted) setState(() => _downloadedIds = ids);
    }
    if (mounted) setState(() => _initLoaded = true);
  }

  Future<void> _download(CouponModel coupon) async {
    if (widget.userId == null) {
      // 로그인 필요 안내
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('로그인 후 쿠폰을 다운로드할 수 있습니다.'),
          backgroundColor: AppColors.primary,
        ),
      );
      return;
    }
    setState(() => _loadingMap[coupon.id] = true);
    final result = await CouponService.downloadCoupon(
      userId: widget.userId!,
      coupon: coupon,
    );
    if (!mounted) return;
    setState(() => _loadingMap.remove(coupon.id));

    if (result == '' || result == 'already_downloaded') {
      setState(() => _downloadedIds.add(coupon.id));
      if (result == '') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text('「${coupon.name}」 쿠폰이 저장되었습니다!'),
              ],
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } else if (result == 'limit_exceeded') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('다운로드 수량이 모두 소진되었습니다.'),
          backgroundColor: AppColors.warning,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result), backgroundColor: AppColors.error),
      );
    }
  }

  String _fmtDiscount(CouponModel c) {
    if (c.type == CouponType.percent) {
      final base = '${c.value.toInt()}% 할인';
      if (c.maxDiscountAmount != null) {
        final max = c.maxDiscountAmount!.toInt().toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
        return '$base (최대 $max원)';
      }
      return base;
    } else {
      final v = c.value.toInt().toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]},',
      );
      return '$v원 할인';
    }
  }

  String _fmtExpiry(DateTime d) =>
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')} 까지';

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);

    return StreamBuilder<List<CouponModel>>(
      stream: CouponService.watchDownloadableCoupons(),
      builder: (context, snap) {
        final coupons = snap.data ?? [];

        // 쿠폰이 없으면 팝업 자체를 표시하지 않음
        if (snap.connectionState != ConnectionState.waiting &&
            coupons.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.pop(context);
          });
          return const SizedBox.shrink();
        }

        if (widget.isPc) {
          return _buildPcDialog(context, r, coupons);
        } else {
          return _buildMobileSheet(context, r, coupons);
        }
      },
    );
  }

  Widget _buildPcDialog(
    BuildContext context,
    Responsive r,
    List<CouponModel> coupons,
  ) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.zero,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(r),
            Flexible(child: _buildCouponList(r, coupons)),
            _buildFooter(r),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSheet(
    BuildContext context,
    Responsive r,
    List<CouponModel> coupons,
  ) {
    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.zero,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 드래그 핸들
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            _buildHeader(r),
            Flexible(child: _buildCouponList(r, coupons)),
            _buildFooter(r),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(Responsive r) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(20), vertical: r.h(16)),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.primaryLight, AppColors.primaryLight],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.zero,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.local_activity_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          SizedBox(width: r.w(12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '🎁 쿠폰 받아가세요!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: r.sp(16),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '지금 바로 다운로드하고 할인 혜택을 누리세요',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: r.sp(12),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(
              Icons.close_rounded,
              color: Colors.white70,
              size: 22,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildCouponList(Responsive r, List<CouponModel> coupons) {
    if (!_initLoaded) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(12)),
      itemCount: coupons.length,
      separatorBuilder: (_, __) => SizedBox(height: r.h(8)),
      itemBuilder: (_, i) => _buildCouponItem(r, coupons[i]),
    );
  }

  Widget _buildCouponItem(Responsive r, CouponModel coupon) {
    final isDownloaded = _downloadedIds.contains(coupon.id);
    final isLoading = _loadingMap[coupon.id] == true;
    final isPercent = coupon.type == CouponType.percent;
    final accentColor = isPercent ? AppColors.primary : AppColors.primaryLight;

    // 잔여 수량 표시
    String? remainText;
    if (coupon.downloadLimit != null) {
      final remain = coupon.downloadLimit! - coupon.downloadCount;
      remainText = remain > 0 ? '잔여 $remain개' : '마감';
    }
    final isSoldOut = remainText == '마감';

    return Container(
      decoration: BoxDecoration(
        color: isSoldOut ? const Color(0xFFF9F9F9) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDownloaded
              ? AppColors.primaryLight.withValues(alpha: 0.3)
              : AppColors.border,
          width: isDownloaded ? 1.5 : 1,
        ),
        boxShadow: isSoldOut
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Opacity(
        opacity: isSoldOut ? 0.6 : 1.0,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: r.w(14), vertical: r.h(12)),
          child: Row(
            children: [
              // 타입 아이콘
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isPercent
                      ? Icons.percent_rounded
                      : Icons.attach_money_rounded,
                  color: accentColor,
                  size: 22,
                ),
              ),
              SizedBox(width: r.w(12)),
              // 쿠폰 정보
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      coupon.name,
                      style: TextStyle(
                        fontSize: r.sp(14),
                        fontWeight: FontWeight.w700,
                        color: isSoldOut ? Colors.grey : AppColors.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: r.h(3)),
                    Text(
                      _fmtDiscount(coupon),
                      style: TextStyle(
                        fontSize: r.sp(13),
                        color: accentColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: r.h(2)),
                    Row(
                      children: [
                        Text(
                          _fmtExpiry(coupon.expiresAt),
                          style: TextStyle(
                            fontSize: r.sp(11),
                            color: Colors.grey,
                          ),
                        ),
                        if (remainText != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: isSoldOut
                                  ? Colors.grey.withValues(alpha: 0.1)
                                  : const Color(0xFFFFF8E1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              remainText,
                              style: TextStyle(
                                fontSize: r.sp(10),
                                fontWeight: FontWeight.w700,
                                color: isSoldOut
                                    ? Colors.grey
                                    : AppColors.accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: r.w(10)),
              // 다운로드 버튼
              _buildDownloadButton(
                r,
                coupon,
                isDownloaded,
                isLoading,
                isSoldOut,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadButton(
    Responsive r,
    CouponModel coupon,
    bool isDownloaded,
    bool isLoading,
    bool isSoldOut,
  ) {
    if (isDownloaded) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(8)),
        decoration: BoxDecoration(
          color: AppColors.accentLight,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_rounded,
              size: 14,
              color: AppColors.primaryLight,
            ),
            SizedBox(width: r.w(4)),
            Text(
              '받기완료',
              style: TextStyle(
                fontSize: r.sp(12),
                fontWeight: FontWeight.w700,
                color: AppColors.primaryLight,
              ),
            ),
          ],
        ),
      );
    }
    if (isSoldOut) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(8)),
        decoration: BoxDecoration(
          color: AppColors.surfaceGray,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '마감',
          style: TextStyle(
            fontSize: r.sp(12),
            fontWeight: FontWeight.w700,
            color: Colors.grey,
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: isLoading ? null : () => _download(coupon),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: r.w(14), vertical: r.h(8)),
        decoration: BoxDecoration(
          gradient: isLoading
              ? null
              : const LinearGradient(
                  colors: [AppColors.primaryLight, AppColors.primaryLight],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
          color: isLoading ? Colors.grey[200] : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: isLoading
            ? SizedBox(
                width: r.w(40),
                height: r.h(16),
                child: const Center(
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.grey,
                    ),
                  ),
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.download_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                  SizedBox(width: r.w(4)),
                  Text(
                    '받기',
                    style: TextStyle(
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildFooter(Responsive r) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(12)),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.surfaceGray)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 13, color: Colors.grey[400]),
          SizedBox(width: r.w(6)),
          Expanded(
            child: Text(
              '다운로드한 쿠폰은 마이페이지 > 쿠폰함에서 확인하세요',
              style: TextStyle(fontSize: r.sp(11), color: Colors.grey),
            ),
          ),
          // 오늘 하루 닫기 버튼 (onDismissToday가 제공된 경우만 표시)
          if (widget.onDismissToday != null)
            TextButton(
              onPressed: () {
                widget.onDismissToday!();
                Navigator.pop(context);
              },
              style: TextButton.styleFrom(
                foregroundColor: Colors.grey[500],
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(8),
                  vertical: r.h(4),
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text('오늘 하루 닫기', style: TextStyle(fontSize: r.sp(12))),
            ),
          if (widget.onDismissToday != null) SizedBox(width: r.w(4)),
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              foregroundColor: Colors.grey,
              padding: EdgeInsets.symmetric(
                horizontal: r.w(8),
                vertical: r.h(4),
              ),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text('닫기', style: TextStyle(fontSize: r.sp(13))),
          ),
        ],
      ),
    );
  }
}
