import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../utils/app_localizations.dart';
import 'package:provider/provider.dart';
import '../providers/providers.dart';
import '../screens/products/category_detail_screen.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/admin/admin_screen.dart';
import '../screens/support/brand_story_screen.dart';
import '../screens/support/notices_screen.dart';
import '../services/category_service.dart';
import '../services/in_app_update_service.dart';

import '../utils/theme.dart';
import '../utils/constants.dart';

// ──────────────────────────────────────────────
// 카테고리 데이터 모델
// ──────────────────────────────────────────────
class CategoryData {
  final String rawName;
  final String name;
  final IconData icon;
  final Color color;
  final List<SubCategory> subCategories;

  const CategoryData({
    required this.rawName,
    required this.name,
    required this.icon,
    required this.color,
    required this.subCategories,
  });
}

class SubCategory {
  final String name; // 표시 이름 (= Firestore subCategory 값과 동일)
  final String filter; // 메인 카테고리 (Firestore category 값)
  final String? tag;
  final String? rawName; // 다국어 표시명과 분리된 Firestore 원문값
  final String? middleName; // 중분류 원문값

  const SubCategory({
    required this.name,
    required this.filter,
    this.tag,
    this.rawName,
    this.middleName,
  });
}

// ── 메인 카테고리별 아이콘·색상 매핑 ──────────────
IconData _iconFor(String cat) {
  switch (cat) {
    case '상의':
      return Icons.dry_cleaning_rounded;
    case '하의':
      return Icons.style_rounded;
    case '세트':
      return Icons.checkroom_rounded;
    case '아우터':
      return Icons.layers_rounded;
    case '스킨슈트':
      return Icons.accessibility_new_rounded;
    case '악세사리':
      return Icons.backpack_rounded;
    case '이벤트':
      return Icons.local_offer_rounded;
    case '단체주문':
      return Icons.groups_rounded;
    default:
      return Icons.category_rounded;
  }
}

Color _colorFor(String cat) {
  // 쇼핑몰 전체 포인트 색상을 첨부 사이즈 가이드의 하늘색 계열로 통일합니다.
  if (cat == '이벤트') return AppColors.accent;
  return const Color(0xFF161616);
}

/// CategoryService 기반 동적 카테고리 목록 생성
/// - 메인: CategoryService.mainCategories
/// - 중위·하위: CategoryService.middleCatsFor/subCatsFor
/// - 첫 번째 탭은 항상 "전체 {mainCat}" (전체탭)
List<CategoryData> getCategories(AppLocalizations loc) {
  return CategoryService.visibleMainCategories.map((mainCat) {
    // 카테고리명 번역 적용
    final translatedMain = loc.t(mainCat, mainCat);
    final allTabName = loc.t('전체 $mainCat', '전체 $mainCat');
    final subList = <SubCategory>[
      SubCategory(name: allTabName, filter: mainCat), // 전체탭
    ];
    for (final middle in CategoryService.visibleMiddleCatsFor(mainCat)) {
      for (final sub in CategoryService.visibleSubCatsFor(mainCat, middle)) {
        final translatedSub = loc.t(sub, sub);
        final displayName = middle == '일반'
            ? translatedSub
            : '${loc.t(middle, middle)} · $translatedSub';
        subList.add(
          SubCategory(
            name: displayName,
            filter: mainCat,
            rawName: sub,
            middleName: middle,
          ),
        );
      }
    }
    return CategoryData(
      rawName: mainCat,
      name: translatedMain,
      icon: _iconFor(mainCat),
      color: _colorFor(mainCat),
      subCategories: subList,
    );
  }).toList();
}

// ──────────────────────────────────────────────
// AppDrawer
// ──────────────────────────────────────────────
class AppDrawer extends StatefulWidget {
  final VoidCallback? onNavigateToMyPage;

  const AppDrawer({super.key, this.onNavigateToMyPage});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  int? _expandedIndex;
  final Set<String> _expandedMiddleKeys = <String>{};
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 언어 변경 시 번역 트리거
      context.read<LanguageProvider>().triggerTranslation();
    });
    // 드로어를 열 때마다 Firestore의 최신 카테고리를 확인합니다.
    // 관리자에서 소분류 순서·추가·삭제를 변경한 뒤에도
    // 앱을 완전히 재시작하지 않고 다음 드로어 오픈 시 반영됩니다.
    CategoryService.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final result = await InAppUpdateService.checkManually(context);
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    final message = switch (result) {
      ManualUpdateResult.started => '업데이트를 시작했습니다.',
      ManualUpdateResult.noUpdate =>
        'Google Play에서 현재 제공되는 업데이트가 없습니다. 내부 테스트 참여와 Play Store 계정을 확인해 주세요.',
      ManualUpdateResult.storeOpened =>
        'Google Play 앱 페이지를 열었습니다. 업데이트 버튼을 확인해 주세요.',
      ManualUpdateResult.unavailable =>
        'Google Play에서 설치한 Android 앱에서만 업데이트할 수 있습니다.',
      ManualUpdateResult.failed => '업데이트 확인에 실패했습니다. Play Store에서 직접 확인해 주세요.',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<UserProvider>().isAdmin;
    final categories = getCategories(loc);

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.82,
      backgroundColor: Colors.white,
      child: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _sectionLabel('SHOP'),
                ...categories.asMap().entries.map(
                  (e) => _buildCategoryTile(context, e.key, e.value),
                ),
                _nikeRule(),
                _sectionLabel('단체주문하기'),
                _buildMenuTile(
                  context,
                  icon: Icons.design_services_rounded,
                  label: '단체주문하기',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/custom-guide');
                  },
                ),
                _buildMenuTile(
                  context,
                  icon: Icons.auto_awesome_rounded,
                  label: 'OUR TEAMS',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/our-designs');
                  },
                ),
                _nikeRule(),
                _sectionLabel('SUPPORT'),
                _buildMenuTile(
                  context,
                  icon: Icons.chat_bubble_outline_rounded,
                  label: loc.chatTitle,
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChatScreen()),
                    );
                  },
                ),
                _buildMenuTile(
                  context,
                  icon: Icons.campaign_outlined,
                  label: '공지사항',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const NoticesScreen()),
                    );
                  },
                ),
                _buildMenuTile(
                  context,
                  icon: Icons.info_outline_rounded,
                  label: loc.brandInfo,
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const BrandStoryScreen(),
                      ),
                    );
                  },
                ),
                if (isAdmin) ...[
                  _nikeRule(),
                  _sectionLabel('ADMIN'),
                  _buildAdminTile(context),
                ],
                const SizedBox(height: 32),
              ],
            ),
          ),
          _buildFooter(context),
        ],
      ),
    );
  }

  Widget _nikeRule() => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    color: AppColors.border,
  );

  Widget _sectionLabel(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
          color: AppColors.textHint,
          letterSpacing: 2.5,
        ),
      ),
    );
  }

  Widget _buildCategoryTile(BuildContext context, int index, CategoryData cat) {
    final isExpanded = _expandedIndex == index;
    return Column(
      children: [
        InkWell(
          splashColor: const Color(0x0F111111),
          highlightColor: const Color(0x07111111),
          onTap: () => setState(() {
            _expandedIndex = isExpanded ? null : index;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
            child: Row(
              children: [
                Icon(
                  cat.icon,
                  size: 18,
                  color: isExpanded ? cat.color : AppColors.textSecondary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    cat.name,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isExpanded
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: isExpanded
                          ? AppColors.textPrimary
                          : AppColors.textPrimary,
                      letterSpacing: isExpanded ? 0.3 : 0,
                    ),
                  ),
                ),
                // ALL 버튼 → 전체탭(0번)으로 진입
                GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CategoryDetailScreen(
                          categoryName: cat.name,
                          categoryColor: cat.color,
                          categoryIcon: cat.icon,
                          subCategories: cat.subCategories,
                          initialTabIndex: 0,
                        ),
                      ),
                    );
                  },
                  child: const Text(
                    'ALL',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textHint,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedRotation(
                  turns: isExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: isExpanded
                        ? AppColors.textSecondary
                        : AppColors.textHint,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox(width: double.infinity, height: 0),
          secondChild: _buildSubCategories(context, cat),
          crossFadeState: isExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
        ),
      ],
    );
  }

  Widget _buildSubCategories(BuildContext context, CategoryData cat) {
    final grouped = <String, List<SubCategory>>{};
    for (final sub in cat.subCategories.skip(1)) {
      grouped.putIfAbsent(sub.middleName ?? '일반', () => []).add(sub);
    }

    void openCategory(int tabIndex) {
      Navigator.pop(context);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CategoryDetailScreen(
            categoryName: cat.name,
            categoryColor: cat.color,
            categoryIcon: cat.icon,
            subCategories: cat.subCategories,
            initialTabIndex: tabIndex,
          ),
        ),
      );
    }

    Widget buildSubRow(SubCategory sub) {
      final tabIndex = cat.subCategories.indexOf(sub);
      return InkWell(
        splashColor: const Color(0x0F111111),
        onTap: () => openCategory(tabIndex),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(88, 8, 20, 8),
          child: Row(
            children: [
              Container(width: 2, height: 14, color: AppColors.border),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  sub.rawName == null
                      ? sub.name
                      : loc.t(sub.rawName!, sub.rawName!),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: AppColors.border,
              ),
            ],
          ),
        ),
      );
    }

    Widget buildMiddleRow(String middle, List<SubCategory> subs) {
      final key = '${cat.rawName}::$middle';
      final isExpanded = _expandedMiddleKeys.contains(key);
      final translatedMiddle = loc.t(middle, middle);
      return Column(
        children: [
          InkWell(
            splashColor: const Color(0x0F111111),
            onTap: () {
              if (subs.isEmpty) {
                openCategory(0);
                return;
              }
              setState(() {
                if (isExpanded) {
                  _expandedMiddleKeys.remove(key);
                } else {
                  _expandedMiddleKeys.add(key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(52, 10, 20, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 17,
                    color: isExpanded ? cat.color : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      translatedMiddle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isExpanded
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '${subs.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textHint,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.textHint,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: Column(children: subs.map(buildSubRow).toList()),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 180),
          ),
        ],
      );
    }

    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          InkWell(
            splashColor: const Color(0x0F111111),
            onTap: () => openCategory(0),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(52, 10, 20, 10),
              child: Row(
                children: [
                  Icon(Icons.apps_rounded, size: 17, color: AppColors.accent),
                  SizedBox(width: 12),
                  Text(
                    '전체 보기',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...grouped.entries.map(
            (entry) => buildMiddleRow(entry.key, entry.value),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    String? badge,
  }) {
    return InkWell(
      splashColor: const Color(0x0F111111),
      highlightColor: const Color(0x07111111),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF0000),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: AppColors.border,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminTile(BuildContext context) {
    return InkWell(
      onTap: () {
        Navigator.pop(context);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AdminScreen()),
        );
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.admin_panel_settings_rounded,
              color: AppColors.textPrimary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loc.adminDashboard,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    loc.adminManageDesc,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_rounded,
              color: AppColors.textPrimary,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Consumer<UserProvider>(
      builder: (context, userProvider, _) {
        final user = userProvider.user;
        return Container(
          width: double.infinity,
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 16,
            left: 20,
            right: 12,
            bottom: 20,
          ),
          color: AppColors.textPrimary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    height: 36,
                    child: Image.asset(
                      'assets/images/nextr_logo_sidebar.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  widget.onNavigateToMyPage?.call();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.person_outline_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Consumer<LanguageProvider>(
                        builder: (_, lp, __) => Text(
                          lp.loc.navMyPage,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        color: Colors.white54,
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),
              if (user != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.textPrimary,
                        border: Border.all(color: AppColors.border, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          user.name.isNotEmpty
                              ? user.name[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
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
                            user.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user.email,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ] else ...[
                GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LoginScreen()),
                    );
                  },
                  child: Row(
                    children: [
                      Text(
                        loc.loginSignup,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(
                          color: AppColors.textPrimary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Consumer<UserProvider>(
      builder: (context, userProvider, _) {
        return Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 16,
            top: 14,
            bottom: MediaQuery.of(context).padding.bottom + 14,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  AppConstants.copyright,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.border,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (userProvider.isLoggedIn)
                GestureDetector(
                  onTap: () {
                    userProvider.logout();
                    Navigator.pop(context);
                  },
                  child: const Text(
                    'LOG OUT',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textHint,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  // 고객 메뉴 연결은 현재 브랜드 소개 라우트로 통합됨.
  // ignore: unused_element
  void _showBrandInfo(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 3,
                margin: const EdgeInsets.only(bottom: 24),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'NEXTR',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'SPORTS & FITNESS WEAR',
              style: TextStyle(
                color: AppColors.textHint,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 20),
            const Divider(color: AppColors.border, height: 1),
            const SizedBox(height: 20),
            Consumer<LanguageProvider>(
              builder: (_, lp, __) => Text(
                lp.loc.brandDescription,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.8,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () async {
                final uri = Uri.parse(AppConstants.kakaoChannelUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              borderRadius: BorderRadius.circular(6),
              child: Row(
                children: [
                  const Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 14,
                    color: AppColors.textHint,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    context.loc.t('카카오채널 문의하기', 'Contact Kakao Channel'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: 13,
                    color: AppColors.textHint,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const Row(
              children: [
                Icon(Icons.email_rounded, size: 14, color: AppColors.textHint),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppConstants.customerServiceEmail,
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.access_time_rounded,
                  size: 14,
                  color: AppColors.textHint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.loc.t(
                      '평일 10001800    토·일·공휴일 휴무',
                      '평일 10:00-18:00  |  토·일·공휴일 휴무',
                    ),
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const SizedBox(width: 22),
                Text(
                  context.loc.t('점심시간 12001400 제외', '점심시간 12:00-14:00 제외'),
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.textHint,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _checkingUpdate ? null : _checkForUpdates,
                icon: _checkingUpdate
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.system_update_rounded, size: 17),
                label: Text(_checkingUpdate ? '업데이트 확인 중...' : '업데이트 확인'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  minimumSize: const Size.fromHeight(40),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
