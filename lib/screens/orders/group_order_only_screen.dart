import '../../utils/theme.dart';
// group_order_only_screen.dart
// 단체주문 전용 상품 목록 — 카테고리 탭 + 그리드 뷰
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../widgets/net_image.dart';
import 'package:provider/provider.dart';
import '../../providers/providers.dart';
import '../../services/product_service.dart';
import '../../services/group_order_policy_service.dart';
import '../../utils/app_localizations.dart';
import '../../models/models.dart';
import '../../widgets/pc_layout.dart';
import '../../widgets/product_card.dart';
import '../../utils/navigation_helper.dart';
import '../products/product_detail_screen.dart';

class GroupOrderOnlyScreen extends StatefulWidget {
  final bool eligibleOnly;
  const GroupOrderOnlyScreen({super.key, this.eligibleOnly = false});
  @override
  State<GroupOrderOnlyScreen> createState() => _GroupOrderOnlyScreenState();
}

class _GroupOrderOnlyScreenState extends State<GroupOrderOnlyScreen>
    with SingleTickerProviderStateMixin {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  TabController? _tabCtrl;
  List<String> _tabs = [];
  bool _isGridView = true;
  List<ProductModel> _eligibleProducts = [];

  bool _isSingletSet(ProductModel product) {
    final label =
        '${product.name} ${product.category} ${product.middleCategory} '
                '${product.subCategory}'
            .toLowerCase()
            .replaceAll(' ', '');
    return label.contains('싱글렛세트') ||
        label.contains('singletset') ||
        label.contains('싱글렛a타입세트');
  }

  // 카테고리 메타 (아이콘 + 색상)
  static const Map<String, Map<String, dynamic>> _catMeta = {
    '전체': {'icon': Icons.apps_rounded, 'color': AppColors.primary},
    '싱글렛 A타입세트': {'icon': Icons.sports_rounded, 'color': AppColors.info},
    '타이즈': {'icon': Icons.fitness_center_rounded, 'color': AppColors.primary},
    '스킨슈트': {'icon': Icons.directions_run_rounded, 'color': AppColors.success},
    '트레이닝복세트': {'icon': Icons.dry_cleaning_rounded, 'color': AppColors.accent},
    '기타': {'icon': Icons.category_rounded, 'color': Color(0xFF546E7A)},
  };

  // ignore: unused_element
  String _fmt(double v) => v.toInt().toString().replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 언어 변경 시 번역 트리거
      context.read<LanguageProvider>().triggerTranslation();

      final pp = context.read<ProductProvider>();
      if (widget.eligibleOnly) {
        _loadEligibleProducts();
      } else {
        // 기존 단체주문 전용 상품 목록은 기존 흐름을 유지합니다.
        pp.loadGroupOnlyProducts().then((_) {
          if (mounted) _initTabs();
        });
        pp.addListener(_onProductsUpdated);
        if (pp.groupOnlyProducts.isNotEmpty) _initTabs();
      }
    });
  }

  Future<void> _loadEligibleProducts() async {
    final policy = await GroupOrderPolicyService.getPolicy();
    final products = await ProductService.getBulkOrderProducts(
      predicate: (product) => policy.allowsProduct(
        category: product.category,
        name: product.name,
        subCategory: product.subCategory,
      ),
    );
    if (!mounted) return;
    setState(() {
      _eligibleProducts = products.where((p) => !_isSingletSet(p)).toList();
      _tabs = [
        '전체',
        ...products.map((p) => p.category).where((c) => c.isNotEmpty).toSet(),
      ];
      _tabCtrl?.dispose();
      _tabCtrl = TabController(length: _tabs.length, vsync: this);
    });
  }

  List<ProductModel> _sourceProducts(ProductProvider pp) => widget.eligibleOnly
      ? _eligibleProducts
      : pp.groupOnlyProducts.where((p) => !_isSingletSet(p)).toList();

  void _onProductsUpdated() {
    if (widget.eligibleOnly || !mounted) return;
    _initTabs();
  }

  void _initTabs() {
    if (widget.eligibleOnly || !mounted) return;
    final pp = context.read<ProductProvider>();
    // 단체주문 전용 상품 로딩 중이고 아직 데이터 없으면 대기
    if (pp.isGroupOnlyLoading && pp.groupOnlyProducts.isEmpty) return;
    // groupOnlyProducts: Firestore에서 직접 로드된 isGroupOnly=true & isActive=true 상품
    final groupProducts = _sourceProducts(pp);

    // subCategory 유니크 목록 (등장 순서 유지)
    final seen = <String>{};
    final subCats = <String>[];
    for (final p in groupProducts) {
      if (p.subCategory.isNotEmpty && seen.add(p.subCategory)) {
        subCats.add(p.subCategory);
      }
    }

    final tabs = ['전체', ...subCats];

    // 탭이 실제로 바뀐 경우에만 갱신 (동일하면 스킵)
    final tabsChanged =
        _tabs.length != tabs.length ||
        !List.generate(
          tabs.length,
          (i) => _tabs.length > i && _tabs[i] == tabs[i],
        ).every((e) => e);
    if (!tabsChanged && _tabCtrl != null) return;

    setState(() {
      _tabs = tabs;
      _tabCtrl?.dispose();
      _tabCtrl = TabController(
        length: tabs.isEmpty ? 1 : tabs.length,
        vsync: this,
      );
    });
  }

  @override
  void dispose() {
    // ProductProvider 리스너 해제
    try {
      context.read<ProductProvider>().removeListener(_onProductsUpdated);
    } catch (_) {}
    _tabCtrl?.dispose();
    super.dispose();
  }

  // ────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final pp = context.watch<ProductProvider>();

    // Firestore 로딩 중이고 탭이 아직 없으면 로딩 표시
    if ((pp.isLoading || pp.isGroupOnlyLoading) && _tabs.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppColors.accent),
              const SizedBox(height: 16),
              Text(
                context.loc.t('단체주문_상품을_불러오는_중', '단체주문 상품을 불러오는 중...'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 탭이 비어있으면 기본 탭 하나 생성
    if (_tabs.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _initTabs());
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: CircularProgressIndicator(color: AppColors.accent)),
      );
    }

    return isPcWeb(context) ? _buildPcLayout() : _buildMobileLayout();
  }

  // ════════════════════════════════════════════
  // 모바일 레이아웃
  // ════════════════════════════════════════════
  Widget _buildMobileLayout() {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        body: NestedScrollView(
          headerSliverBuilder: (_, __) => [
            // ── SliverAppBar (히어로 배너 포함) ──
            SliverAppBar(
              expandedHeight: 200,
              pinned: true,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              leading: Navigator.canPop(context)
                  ? IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                      onPressed: () => goBackOrHome(context),
                    )
                  : null,
              actions: [
                // 그리드/리스트 토글
                IconButton(
                  icon: Icon(
                    _isGridView
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    color: Colors.white70,
                    size: 22,
                  ),
                  onPressed: () => setState(() => _isGridView = !_isGridView),
                ),
                // 단체주문 상담은 카카오채널로 통일
                IconButton(
                  tooltip: '카카오채널 상담하기',
                  onPressed: _openKakaoConsult,
                  icon: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: AppColors.accent,
                    size: 21,
                  ),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.parallax,
                background: _buildHeroBanner(compact: true),
              ),
              bottom: TabBar(
                controller: _tabCtrl,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: AppColors.accent,
                indicatorWeight: 3,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white54,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
                tabs: _tabs.map((t) => Tab(text: t)).toList(),
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabCtrl,
            children: _tabs.map((tab) {
              return Consumer<ProductProvider>(
                builder: (_, pp, __) {
                  final list = _filterByTab(_sourceProducts(pp), tab);
                  return _buildProductBody(list, gridColumns: 2);
                },
              );
            }).toList(),
          ),
        ),
        // 하단 고객 문의 버튼
        bottomNavigationBar: _buildBottomCta(),
      ),
    );
  }

  // ════════════════════════════════════════════
  // PC 레이아웃
  // ════════════════════════════════════════════
  Widget _buildPcLayout() {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.primary,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: Navigator.canPop(context)
              ? IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  onPressed: () => goBackOrHome(context),
                )
              : null,
          title: Text(
            context.loc.t('단체주문_상품', '단체주문 상품'),
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 17,
              color: AppColors.primary,
            ),
          ),
          actions: [
            // 그리드/리스트 토글
            IconButton(
              icon: Icon(
                _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
                color: AppColors.textSecondary,
                size: 22,
              ),
              onPressed: () => setState(() => _isGridView = !_isGridView),
            ),
            const SizedBox(width: 8),
            // 단체주문 상담은 카카오채널로 통일
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: OutlinedButton.icon(
                onPressed: _openKakaoConsult,
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                label: const Text(
                  '판매자에게 문의',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.border),
          ),
        ),
        body: Consumer<ProductProvider>(
          builder: (_, pp, __) {
            return Column(
              children: [
                // 히어로 배너 (PC)
                _buildHeroBanner(compact: false),

                // 탭바
                Container(
                  color: Colors.white,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
                      child: TabBar(
                        controller: _tabCtrl,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        indicatorColor: AppColors.primary,
                        indicatorWeight: 3,
                        labelColor: AppColors.primary,
                        unselectedLabelColor: AppColors.textSecondary,
                        labelStyle: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                        dividerHeight: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        tabs: _tabs.map((t) {
                          final meta =
                              _catMeta[t] ??
                              {
                                'icon': Icons.category_rounded,
                                'color': AppColors.primary,
                              };
                          return Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(meta['icon'] as IconData, size: 15),
                                const SizedBox(width: 6),
                                Text(t),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
                Container(height: 1, color: AppColors.border),

                // 상품 그리드
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    children: _tabs.map((tab) {
                      final list = _filterByTab(_sourceProducts(pp), tab);
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1280),
                          child: _buildProductBody(list, gridColumns: 4),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ════════════════════════════════════════════
  // 히어로 배너
  // ════════════════════════════════════════════
  Widget _buildHeroBanner({required bool compact}) {
    if (compact) {
      // 모바일용 — FlexibleSpaceBar background
      return Stack(
        fit: StackFit.expand,
        children: [
          const NetImage(
            'https://images.unsplash.com/photo-1571019613454-1cb2f99b2d8b?w=800',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
          // 그라데이션 오버레이
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.25),
                  Colors.black.withValues(alpha: 0.75),
                ],
              ),
            ),
          ),
          // 텍스트
          Positioned(
            left: 20,
            bottom: 52,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.info,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const Text(
                    'GROUP ORDER ONLY',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.loc.t('단체주문_n전용_상품', '단체주문\n전용 상품'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.loc.t(
                    '10인_이상_팀_맞춤_제작__bb552f',
                    '10인 이상 팀 맞춤 제작 · 무료배송',
                  ),
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // PC용 히어로
    return SizedBox(
      height: 180,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const NetImage(
            'https://images.unsplash.com/photo-1571019613454-1cb2f99b2d8b?w=1600',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.black.withValues(alpha: 0.80),
                  Colors.black.withValues(alpha: 0.30),
                ],
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Row(
                  children: [
                    // 좌측 텍스트
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.info,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text(
                              'GROUP ORDER ONLY',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            context.loc.t('단체주문_상품', '단체주문 상품'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            context.loc.t(
                              '10인_이상_팀_맞춤_제작__d95012',
                              '10인 이상 팀 맞춤 제작 전용 · 무료배송 · 14~21일 제작',
                            ),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 우측 CTA 카드들
                    Row(
                      children: [
                        _heroCta(
                          icon: Icons.local_shipping_rounded,
                          label: context.loc.t('무료배송', '무료배송'),
                          sub: context.loc.t('단체전용', '단체전용'),
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 12),
                        _heroCta(
                          icon: Icons.discount_rounded,
                          label: context.loc.t('단체_맞춤', '단체 맞춤'),
                          sub: '5인 이상',
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 12),
                        _heroCta(
                          icon: Icons.palette_rounded,
                          label: context.loc.t('맞춤_제작', '맞춤 제작'),
                          sub: context.loc.t('컬러_로고_마킹', '컬러·로고·마킹'),
                          color: AppColors.info,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroCta({
    required IconData icon,
    required String label,
    required String sub,
    required Color color,
  }) {
    return Container(
      width: 120,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════
  // 상품 리스트 / 그리드 바디
  // ════════════════════════════════════════════
  Widget _buildProductBody(
    List<ProductModel> list, {
    required int gridColumns,
  }) {
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: AppColors.surfaceGray,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 40,
                  color: AppColors.textHint,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.loc.t('준비_중인_상품입니다', '준비 중인 상품입니다'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.loc.t('단체주문_문의는_카카오채널로', '단체주문 문의는 카카오채널로 남겨주세요.'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: _openKakaoConsult,
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('판매자에게 문의하기'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.info,
                  side: const BorderSide(color: AppColors.info),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 상단 카운트 + 뷰 토글 헤더
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildListHeader(list.length),
        Expanded(
          child: _isGridView
              ? _buildGridView(list, columns: gridColumns)
              : _buildListView(list),
        ),
      ],
    );
  }

  Widget _buildListHeader(int count) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Text(
            '$count개 상품',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          // 그리드/리스트 토글 (모바일용 - appBar에도 있지만 여기에도 작은 토글 표시)
          GestureDetector(
            onTap: () => setState(() => _isGridView = !_isGridView),
            child: Row(
              children: [
                Icon(
                  _isGridView
                      ? Icons.grid_view_rounded
                      : Icons.view_list_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  _isGridView
                      ? context.loc.t('그리드', '그리드')
                      : context.loc.t('리스트', '리스트'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── 그리드 뷰 ──
  Widget _buildGridView(List<ProductModel> list, {int columns = 2}) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 16,
        // 4:5 이미지 아래에 배지·3줄 상품명·색상·가격이 모두 들어가도록
        // 카드 높이를 확보합니다. 가격이 카드 경계 아래에서 잘리지 않게 합니다.
        childAspectRatio: columns >= 4
            ? 0.56
            : columns == 3
            ? 0.50
            : 0.47,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) => ProductCard(
        product: list[i],
        groupOrderContext: true,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProductDetailScreen(
              product: list[i],
              groupOrderContext: true,
              fromGroupOrderCatalog: true,
            ),
          ),
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildGridCard(ProductModel p) {
    // ignore: unused_local_variable
    final accentColor =
        _catMeta[p.subCategory]?['color'] as Color? ?? AppColors.info;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: p,
            groupOrderContext: true,
            fromGroupOrderCatalog: true,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 이미지 영역 — 패딩+라운드로 카드 배경색 살짝 보이도록
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AspectRatio(
                    aspectRatio: 4 / 5,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(
                          child: p.images.isNotEmpty
                              ? NetImage(
                                  p.images.first,
                                  fit: BoxFit.cover,
                                  alignment: Alignment.topCenter,
                                )
                              : _imgPlaceholder(full: true),
                        ),
                        if (p.isSale || p.isNewActive)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (p.isSale)
                                  _gridBadge('SALE', const Color(0xFFC62828)),
                                if (p.isSale && p.isNewActive)
                                  const SizedBox(height: 4),
                                if (p.isNewActive)
                                  _gridBadge('NEW', AppColors.info),
                              ],
                            ),
                          ),
                        if (p.isFreeShipping)
                          Positioned(
                            bottom: 8,
                            right: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                context.loc.t('무료배송', '무료배송'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        if (p.stockCount <= 0)
                          Positioned.fill(
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.55),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.95),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'SOLD OUT',
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ),
                              ),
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
      ),
    );
  }

  // ── 리스트 뷰 ──
  Widget _buildListView(List<ProductModel> list) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: list.length,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ProductCard(
          product: list[i],
          groupOrderContext: true,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProductDetailScreen(
                product: list[i],
                groupOrderContext: true,
                fromGroupOrderCatalog: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildListCard(ProductModel p) {
    // ignore: unused_local_variable
    final accentColor =
        _catMeta[p.subCategory]?['color'] as Color? ?? AppColors.info;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: p,
            groupOrderContext: true,
            fromGroupOrderCatalog: true,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: AspectRatio(
            aspectRatio: 4 / 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                p.images.isNotEmpty
                    ? NetImage(
                        p.images.first,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                      )
                    : _imgPlaceholder(full: true),
                if (p.stockCount <= 0)
                  Container(
                    color: Colors.black.withValues(alpha: 0.5),
                    child: const Center(
                      child: Text(
                        'SOLD OUT',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════════
  // 하단 CTA (모바일 전용)
  // ════════════════════════════════════════════
  Widget _buildBottomCta() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.of(context).padding.bottom + 12,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton.icon(
          onPressed: _openKakaoConsult,
          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
          label: const Text(
            '카카오채널 상담하기',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════════
  // 헬퍼
  // ════════════════════════════════════════════
  List<ProductModel> _filterByTab(List<ProductModel> groupOnly, String tab) {
    if (tab == '전체') return groupOnly;
    // _initTabs()는 상품의 subCategory로 탭을 생성하므로 동일한 필드로
    // 필터링해야 합니다. category(예: 아우터)와 비교하면 바람막이·조끼패딩
    // 탭에서 상품이 없는 것으로 표시됩니다.
    return groupOnly.where((p) => p.subCategory == tab).toList();
  }

  Future<void> _openKakaoConsult() async {
    const message =
        '단체주문 상담을 요청합니다.\n원하는 상품명, 상품 ID, 상품 유형, 상담 수량, 팀명과 로고 파일을 함께 전달해 주세요.';
    await Clipboard.setData(const ClipboardData(text: message));
    final appUrl = Uri.parse('https://pf.kakao.com/_MQxjXX/chat');
    final webUrl = Uri.parse('https://pf.kakao.com/_MQxjXX/chat');
    try {
      final opened = await canLaunchUrl(appUrl)
          ? await launchUrl(appUrl)
          : await launchUrl(webUrl, mode: LaunchMode.externalApplication);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              opened
                  ? '상담 안내 문구를 복사했습니다. 카카오채널에 붙여 넣어 주세요.'
                  : '카카오채널을 열 수 없습니다. 잠시 후 다시 시도해 주세요.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('카카오채널을 열 수 없습니다. 잠시 후 다시 시도해 주세요.')),
        );
      }
    }
  }

  Widget _gridBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _imgPlaceholder({bool full = false}) => Container(
    width: full ? double.infinity : 110,
    height: full ? double.infinity : 120,
    color: AppColors.border,
    child: const Icon(
      Icons.checkroom_rounded,
      color: AppColors.textHint,
      size: 36,
    ),
  );
}
