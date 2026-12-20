import 'package:material_ui/material_ui.dart';
import '../../widgets/net_image.dart';
import '../../widgets/color_picker_widget.dart';
import '../../utils/app_localizations.dart';
import 'package:provider/provider.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../services/category_service.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import 'product_detail_screen.dart';
import '../not_found_screen.dart';
import '../orders/group_order_only_screen.dart';

import '../../utils/theme.dart';
import '../../widgets/pc_layout.dart';

class ProductListScreen extends StatefulWidget {
  final String? initialCategory;
  final String? searchQuery;
  final String? initialSortBy;

  /// 신상품 필터 자동 적용
  final bool initialOnlyNew;

  /// 베스트(인기순) 정렬 자동 적용
  final bool initialOnlyBest;

  /// 기성품 상품만 표시
  final bool initialOnlyReadyMade;

  /// IndexedStack 안에 있을 때 뒤로가기 콜백 (홈탭 이동)
  final VoidCallback? onBack;

  const ProductListScreen({
    super.key,
    this.initialCategory,
    this.searchQuery,
    this.initialSortBy,
    this.initialOnlyNew = false,
    this.initialOnlyBest = false,
    this.initialOnlyReadyMade = false,
    this.onBack,
  });

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  AppLanguage get _lang => context.watch<LanguageProvider>().language;
  late String _selectedCategory;
  String _sortBy = '';
  bool _isGridView = true;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  // 가격 범위 필터
  double _minPrice = 0;
  double _maxPrice = 500000;
  bool _showPriceFilter = false;
  // 추가 필터
  bool _onlyNew = false;
  bool _onlyBest = false;
  bool _onlyReadyMade = false;
  bool _onlySale = false;
  bool _onlyFreeShip = false;
  // 서브카테고리 필터
  String _selectedSubCategory = ''; // '' = 전체
  String? _hoveredProductId;
  static const int _pageSize = 12;
  int _visibleProductCount = _pageSize;
  bool _isLoadingMore = false;

  void _loadMoreProducts(int totalCount) {
    if (_isLoadingMore || _visibleProductCount >= totalCount) return;
    setState(() => _isLoadingMore = true);
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() {
        _visibleProductCount = (_visibleProductCount + _pageSize)
            .clamp(0, totalCount)
            .toInt();
        _isLoadingMore = false;
      });
    });
  }

  bool _handleProductScroll(ScrollNotification notification, int totalCount) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 420) {
      _loadMoreProducts(totalCount);
    }
    return false;
  }

  void _selectSort(String label) {
    setState(() {
      _sortBy = label;
      _visibleProductCount = _pageSize;
    });
  }

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory ?? '';
    _searchQuery = widget.searchQuery ?? '';
    _searchController.text = _searchQuery;
    if (widget.initialSortBy != null) _sortBy = widget.initialSortBy!;
    if (widget.initialOnlyNew) _onlyNew = true;
    if (widget.initialOnlyBest) {
      _onlyBest = true;
      _sortBy = context.loc.t('인기순', '인기순');
    }
    if (widget.initialOnlyReadyMade) _onlyReadyMade = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 언어 변경 시 번역 트리거
      context.read<LanguageProvider>().triggerTranslation();

      // initialCategory='단체주문'이면 GroupOrderOnlyScreen으로 자동 리다이렉트
      if (_selectedCategory == context.loc.t('단체주문', '단체주문')) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const GroupOrderOnlyScreen()),
        );
        return;
      }
      // 베스트/신상품 탭은 전체 상품을 로드해야 함
      final cat = (_onlyBest || _onlyNew || _onlyReadyMade)
          ? context.loc.t('전체', '전체')
          : (_selectedCategory.isEmpty
                ? context.loc.t('전체', '전체')
                : _selectedCategory);
      context.read<ProductProvider>().setCategory(cat);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ProductModel> _getFilteredSorted(List<ProductModel> source) {
    final query = _searchQuery.trim().toLowerCase();
    final isSingletCollectionQuery =
        query == '싱글렛' || query == 'singlet' || query == 'singlets';
    final isTankCollectionQuery =
        query == '슬리브리스' ||
        query == '나시' ||
        query == '민소매' ||
        query == 'sleeveless' ||
        query == 'tank' ||
        query == 'tanks';
    List<ProductModel> list = query.isNotEmpty
        ? source.where((p) {
            final searchable = [
              p.name,
              p.localizedName(_lang),
              p.category,
              p.middleCategory,
              p.subCategory,
              p.description,
            ].join(' ').toLowerCase();
            if (isTankCollectionQuery) {
              // 나시 컬렉션은 싱글렛 컬렉션과 분리해 나시 계열만 노출합니다.
              return [
                '나시',
                '민소매',
                'sleeveless',
                'tank',
              ].any(searchable.contains);
            }
            if (isSingletCollectionQuery) {
              // 싱글렛 컬렉션에서는 나시 계열을 먼저 제외합니다.
              final isTankProduct = [
                '나시',
                '민소매',
                'sleeveless',
                'tank',
              ].any(searchable.contains);
              if (isTankProduct) return false;
              // 싱글렛 A/B 타입과 크롭 상품은 모두 노출합니다.
              return [
                '싱글렛',
                'singlet',
                '싱글렛 a',
                '싱글렛 b',
                'a타입',
                'b타입',
                'a type',
                'b type',
                '크롭',
                'crop',
              ].any(searchable.contains);
            }
            return searchable.contains(query);
          }).toList()
        : List.from(source);
    // 서브카테고리 필터
    if (_selectedSubCategory.isNotEmpty) {
      list = list.where((p) => p.subCategory == _selectedSubCategory).toList();
    }
    // 가격 범위 필터
    list = list
        .where((p) => p.price >= _minPrice && p.price <= _maxPrice)
        .toList();
    // 추가 필터
    if (_onlyNew) {
      final now = DateTime.now();
      list = list.where((p) {
        // isNew 플래그가 있으면 기존 로직, 없어도 등록일 30일 이내면 신상품으로 표시
        if (p.isNew) return p.isNewActive;
        return now.difference(p.createdAt).inDays <= 30;
      }).toList();
    }
    if (_onlySale) list = list.where((p) => p.isSale).toList();
    if (_onlyFreeShip) list = list.where((p) => p.isFreeShipping).toList();
    if (_onlyReadyMade) list = list.where((p) => p.isReadyMade).toList();
    // 신상품은 등록일 기준 최신순을 항상 우선합니다.
    // 초기 상품 캐시 순서에 의존하면 새 상품이 뒤로 밀릴 수 있습니다.
    if (_onlyNew) {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } else if (_onlyBest) {
      final productProvider = context.read<ProductProvider>();
      final totalSales = list.fold(
        0,
        (s, p) => s + productProvider.salesCountFor(p),
      );
      if (totalSales == 0) {
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      } else {
        list.sort((a, b) {
          final cmp = productProvider
              .salesCountFor(b)
              .compareTo(productProvider.salesCountFor(a));
          if (cmp != 0) return cmp;
          return b.createdAt.compareTo(a.createdAt); // 동점이면 최신순
        });
      }
    } else if (_sortBy == loc.sortPriceLow) {
      list.sort((a, b) => a.price.compareTo(b.price));
    } else if (_sortBy == loc.sortPriceHigh) {
      list.sort((a, b) => b.price.compareTo(a.price));
    } else if (_sortBy == loc.sortPopular) {
      list.sort((a, b) => b.reviewCount.compareTo(a.reviewCount));
    } else if (_sortBy == loc.sortRating) {
      list.sort((a, b) => b.rating.compareTo(a.rating));
    } else if (_sortBy == loc.sortLatest) {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } else if (_sortBy == context.loc.t('추천순', '추천순')) {
      list.sort((a, b) {
        final scoreA = a.rating * (a.reviewCount + 1);
        final scoreB = b.rating * (b.reviewCount + 1);
        return scoreB.compareTo(scoreA);
      });
    } else {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  // 활성 필터 수
  int get _activeFilterCount {
    int c = 0;
    if (_minPrice > 0 || _maxPrice < 500000) c++;
    if (_onlyNew) c++;
    if (_onlySale) c++;
    if (_onlyFreeShip) c++;
    return c;
  }

  String _fmt(double v) => v.toInt().toString().replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );

  @override
  Widget build(BuildContext context) {
    if (_selectedCategory.isNotEmpty &&
        _selectedCategory != '전체' &&
        CategoryService.isMainCategoryHidden(_selectedCategory)) {
      return const NotFoundScreen();
    }
    final provider = context.watch<ProductProvider>();
    // 배너에서 진입하는 검색·신상품·베스트 목록은 이미 상품 캐시에 있는
    // 전체 활성 상품을 먼저 사용합니다. Firestore 재조회 중에도 캐시 결과를
    // 바로 그려 로딩 스피너 때문에 목록 진입이 늦어지지 않게 합니다.
    final sourceProducts =
        widget.searchQuery != null || _onlyBest || _onlyNew || _onlyReadyMade
        ? provider.allActiveProducts
        : provider.products;
    final filteredProducts = _getFilteredSorted(sourceProducts);

    if (isPcWeb(context)) {
      return _buildDesktopProductList(provider, filteredProducts);
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          _buildCategoryBar(provider),
          _buildSubCategoryBar(),
          _buildSortFilterBar(filteredProducts.length),
          if (_showPriceFilter) _buildPriceFilterPanel(),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: Colors.white,
              onRefresh: () => context.read<ProductProvider>().refresh(),
              child: provider.isLoading && filteredProducts.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filteredProducts.isEmpty
                  ? _buildEmptyState()
                  : _isGridView
                  ? _buildGridView(filteredProducts)
                  : _buildListView(filteredProducts),
            ),
          ),
        ],
      ),
    );
  }

  /// PC에서는 모바일의 2열 목록을 확대하지 않고 쇼핑몰형 데스크톱
  /// 프레임과 4~5열 상품 그리드를 사용합니다. 필터·정렬·상품 데이터는
  /// 모바일과 동일한 상태를 공유하므로 기능 조건은 달라지지 않습니다.
  Widget _buildDesktopProductList(
    ProductProvider provider,
    List<ProductModel> products,
  ) {
    final visibleProducts = products.take(_visibleProductCount).toList();
    return Scaffold(
      // 상품목록 외곽 여백은 PC·모바일 모두 순수 흰색으로 통일합니다.
      // 상품 카드·필터·상태 영역의 개별 색상은 그대로 유지합니다.
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.primary,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () {
            if (widget.onBack != null) {
              widget.onBack!();
            } else if (Navigator.canPop(context)) {
              Navigator.pop(context);
            }
          },
        ),
        title: widget.searchQuery != null
            ? SizedBox(
                width: 420,
                child: TextField(
                  controller: _searchController,
                  autofocus: true,
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    hintText: loc.productSearchHint,
                    border: InputBorder.none,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              )
            : Text(
                loc.homeAllProducts,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
        actions: [
          IconButton(
            tooltip: context.loc.t('검색', '검색'),
            icon: const Icon(Icons.search_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const ProductListScreen(searchQuery: ''),
              ),
            ),
          ),
          const SizedBox(width: 20),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kPcMaxWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCategoryBar(provider),
                _buildSubCategoryBar(),
                const SizedBox(height: 12),
                _buildDesktopSortFilterBar(products.length),
                if (_showPriceFilter) _buildPriceFilterPanel(),
                const SizedBox(height: 16),
                Expanded(
                  child: RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: () => provider.refresh(),
                    child: provider.isLoading && products.isEmpty
                        ? const Center(child: CircularProgressIndicator())
                        : products.isEmpty
                        ? _buildEmptyState()
                        : NotificationListener<ScrollNotification>(
                            onNotification: (notification) =>
                                _handleProductScroll(
                                  notification,
                                  products.length,
                                ),
                            child: GridView.builder(
                              padding: const EdgeInsets.only(bottom: 24),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 245,
                                    mainAxisExtent: 430,
                                    crossAxisSpacing: 18,
                                    mainAxisSpacing: 24,
                                  ),
                              itemCount: visibleProducts.length + 1,
                              itemBuilder: (_, index) =>
                                  index < visibleProducts.length
                                  ? _buildProductCard(visibleProducts[index])
                                  : _buildLoadMoreFooter(products.length),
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

  Widget _buildDesktopSortFilterBar(int count) {
    final hasFilters = _activeFilterCount > 0 || _showPriceFilter;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Text(
            '${_selectedCategory.isEmpty ? loc.homeAllProducts : _selectedCategory}  ·  $count${loc.productCount}',
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
          if (hasFilters)
            TextButton(
              onPressed: () => setState(() {
                _minPrice = 0;
                _maxPrice = 500000;
                _onlyNew = false;
                _onlySale = false;
                _onlyFreeShip = false;
                _showPriceFilter = false;
              }),
              child: Text(context.loc.t('필터 초기화', '필터 초기화')),
            ),
          OutlinedButton.icon(
            onPressed: _showSortBottomSheet,
            icon: const Icon(Icons.sort_rounded, size: 16),
            label: Text(
              _sortBy.isEmpty ? context.loc.t('추천순', '추천순') : _sortBy,
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () =>
                setState(() => _showPriceFilter = !_showPriceFilter),
            icon: Icon(
              hasFilters ? Icons.tune_rounded : Icons.filter_alt_outlined,
              size: 16,
            ),
            label: Text(context.loc.t('필터', '필터')),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: context.loc.t('보기 방식 전환', '보기 방식 전환'),
            onPressed: () => setState(() => _isGridView = !_isGridView),
            icon: Icon(
              _isGridView ? Icons.grid_view_rounded : Icons.view_list_rounded,
            ),
          ),
        ],
      ),
    );
  }

  // ── 앱바 ──
  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.white,
      foregroundColor: AppColors.primary,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_ios_rounded,
          color: AppColors.primary,
          size: 20,
        ),
        onPressed: () {
          if (widget.onBack != null) {
            widget.onBack!();
          } else if (Navigator.canPop(context)) {
            Navigator.pop(context);
          }
        },
      ),
      title: widget.searchQuery != null
          ? TextField(
              controller: _searchController,
              autofocus: true,
              style: const TextStyle(color: AppColors.primary, fontSize: 15),
              decoration: InputDecoration(
                hintText: loc.productSearchHint,
                hintStyle: TextStyle(
                  color: Colors.black.withValues(alpha: 0.4),
                  fontSize: 14,
                ),
                border: InputBorder.none,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            )
          : Text(
              loc.homeAllProducts,
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
      actions: [
        IconButton(
          icon: const Icon(
            Icons.search_rounded,
            color: AppColors.primary,
            size: 22,
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const ProductListScreen(searchQuery: ''),
            ),
          ),
        ),
        IconButton(
          icon: Icon(
            _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
            color: AppColors.primary,
            size: 22,
          ),
          onPressed: () => setState(() => _isGridView = !_isGridView),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  // ── 카테고리 탭 ──
  Widget _buildCategoryBar(ProductProvider provider) {
    // 특별 탭: 전체 목록 앞에 베스트/신상품 삽입 (전체 탭 다음에 표시)
    return Container(
      color: Colors.white,
      child: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                // ── 순서: 전체 → 베스트 → 신상품 → 단체주문 → 나머지 카테고리 ──

                // [1] 전체 탭
                _buildCatTab(context.loc.t('전체', '전체'), provider),

                // [2] 베스트 탭
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _onlyBest = true;
                      _onlyNew = false;
                      _selectedCategory = '';
                      _selectedSubCategory = '';
                      _sortBy = context.loc.t('인기순', '인기순');
                      _searchQuery = '';
                      _searchController.clear();
                    });
                    provider.setCategory(context.loc.t('전체', '전체'));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _onlyBest ? AppColors.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _onlyBest ? AppColors.primary : AppColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 13,
                          color: _onlyBest
                              ? Colors.white
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          context.loc.t('베스트', '베스트'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: _onlyBest
                                ? Colors.white
                                : const Color(0xFF777777),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // [3] 신상품 탭
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _onlyNew = true;
                      _onlyBest = false;
                      _selectedCategory = '';
                      _selectedSubCategory = '';
                      _sortBy = context.loc.t('최신순', '최신순');
                      _searchQuery = '';
                      _searchController.clear();
                    });
                    provider.setCategory(context.loc.t('전체', '전체'));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _onlyNew ? AppColors.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _onlyNew ? AppColors.primary : AppColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fiber_new_rounded,
                          size: 13,
                          color: _onlyNew
                              ? Colors.white
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          context.loc.t('신상품', '신상품'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: _onlyNew
                                ? Colors.white
                                : const Color(0xFF777777),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // [4] 단체주문 탭 (항상 보라색 고정)
                _buildCatTab(context.loc.t('단체주문', '단체주문'), provider),

                // [5] 나머지 카테고리 탭 (전체·단체주문 제외)
                ...AppConstants.categories
                    .where(
                      (cat) =>
                          cat != context.loc.t('전체', '전체') && cat != '단체주문',
                    )
                    .map((cat) => _buildCatTab(cat, provider)),
              ],
            ),
          ),
          Container(height: 1, color: const Color(0xFFE8E8E8)),
        ],
      ),
    );
  }

  // ── 서브카테고리 바 ──
  Widget _buildSubCategoryBar() {
    // CategoryService 기반 서브카테고리 목록 (드로어와 동일한 소스)
    final subs = CategoryService.visibleSubCatsFor(_selectedCategory);

    // 서브카테고리가 없거나, 베스트/신상품 탭이면 숨김
    if (subs.isEmpty || _onlyBest || _onlyNew) return const SizedBox.shrink();

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                // 전체 칩
                _buildSubCatChip(context.loc.t('전체', '전체'), ''),
                ...subs.map((sub) => _buildSubCatChip(sub, sub)),
              ],
            ),
          ),
          Container(height: 1, color: AppColors.border),
        ],
      ),
    );
  }

  Widget _buildSubCatChip(String label, String value) {
    final isSel = _selectedSubCategory == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedSubCategory = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: isSel ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSel ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
            color: isSel ? Colors.white : const Color(0xFF777777),
          ),
        ),
      ),
    );
  }

  // ── 일반 카테고리 탭 위젯 ──
  Widget _buildCatTab(String cat, ProductProvider provider) {
    final isGroup = cat == '단체주문';
    // 단체주문은 항상 보라색, 그 외는 선택 상태에 따라
    final isSel = _selectedCategory == cat && !_onlyBest && !_onlyNew;
    final bgColor = isGroup
        ? AppColors.primary.withValues(alpha: 0.08) // 단체주문
        : isSel
        ? AppColors
              .primary // 선택됨
        : Colors.transparent; // 미선택
    final borderColor = isGroup
        ? AppColors.primary.withValues(alpha: 0.4)
        : isSel
        ? AppColors.primary
        : AppColors.border;
    final textColor = isGroup
        ? AppColors.primary
        : isSel
        ? Colors.white
        : AppColors.textSecondary;

    return GestureDetector(
      onTap: () {
        if (isGroup) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const GroupOrderOnlyScreen()),
          );
          return;
        }
        setState(() {
          _selectedCategory = cat;
          _onlyBest = false;
          _onlyNew = false;
          _selectedSubCategory = '';
          _searchQuery = '';
          _searchController.clear();
        });
        provider.setCategory(cat);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isGroup) ...[
              const Icon(
                Icons.groups_rounded,
                size: 13,
                color: AppColors.primary,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              cat,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: (isSel || isGroup)
                    ? FontWeight.w800
                    : FontWeight.w500,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 정렬 바텀시트 ──
  void _showSortBottomSheet() {
    final sortOptions = [
      {'key': 'recommend', 'label': context.loc.t('추천순', '추천순')},
      {'key': 'priceLow', 'label': loc.sortPriceLow},
      {'key': 'priceHigh', 'label': loc.sortPriceHigh},
      {'key': 'popular', 'label': loc.sortPopular},
      {'key': 'rating', 'label': loc.sortRating},
      {'key': 'latest', 'label': loc.sortLatest},
    ];
    if (_sortBy.isEmpty) _sortBy = sortOptions[0]['label']!;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: StatefulBuilder(
          builder: (ctx, setModal) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 드래그 핸들
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // 타이틀
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.loc.t('정렬', '정렬'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
              // 구분선
              const Divider(height: 1, color: AppColors.border),
              // 옵션 목록
              ...sortOptions.map((opt) {
                final label = opt['label']!;
                final isSelected = _sortBy == label;
                return InkWell(
                  onTap: () {
                    setModal(() {});
                    _selectSort(label);
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AppColors.border),
                      ),
                    ),
                    child: Row(
                      children: [
                        // 라디오 버튼
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.border,
                              width: isSelected ? 2 : 1.5,
                            ),
                          ),
                          child: isSelected
                              ? Center(
                                  child: Container(
                                    width: 10,
                                    height: 10,
                                    decoration: const BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 14),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              // 하단 여백 (iOS 홈 바 대응)
              SizedBox(height: MediaQuery.of(context).padding.bottom + 12),
            ],
          ),
        ),
      ),
    );
  }

  // ── 정렬/필터 바 ──
  Widget _buildSortFilterBar(int count) {
    final sortOptions = [
      {'key': 'recommend', 'label': context.loc.t('추천순', '추천순')},
      {'key': 'priceLow', 'label': loc.sortPriceLow},
      {'key': 'priceHigh', 'label': loc.sortPriceHigh},
      {'key': 'popular', 'label': loc.sortPopular},
      {'key': 'rating', 'label': loc.sortRating},
      {'key': 'latest', 'label': loc.sortLatest},
    ];
    if (_sortBy.isEmpty) _sortBy = sortOptions[0]['label']!;

    // 현재 선택된 정렬 라벨
    final currentSortLabel = _sortBy.isNotEmpty
        ? _sortBy
        : sortOptions[0]['label']!;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (_onlyBest) ...[
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    context.loc.t('베스트', '베스트'),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
              if (_onlyNew) ...[
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    context.loc.t('신상품', '신상품'),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
              Text(
                '$count${loc.productCount}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              // ── 정렬 버튼 (바텀시트 트리거) ──
              GestureDetector(
                onTap: _showSortBottomSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceGray,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.sort_rounded,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        currentSortLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // ── 필터 버튼 ──
              GestureDetector(
                onTap: () =>
                    setState(() => _showPriceFilter = !_showPriceFilter),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _activeFilterCount > 0 || _showPriceFilter
                        ? AppColors.primary
                        : AppColors.surfaceGray,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _activeFilterCount > 0 || _showPriceFilter
                          ? AppColors.primary
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 14,
                        color: _activeFilterCount > 0 || _showPriceFilter
                            ? Colors.white
                            : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        context.loc.t('필터', '필터'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _activeFilterCount > 0 || _showPriceFilter
                              ? Colors.white
                              : const Color(0xFF777777),
                        ),
                      ),
                      if (_activeFilterCount > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 16,
                          height: 16,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              '$_activeFilterCount',
                              style: const TextStyle(
                                fontSize: 9,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // ── 그리드/리스트 토글 ──
              GestureDetector(
                onTap: () => setState(() => _isGridView = !_isGridView),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceGray,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    _isGridView
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 32,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                _sortQuickChip(
                  loc.sortPopular,
                  Icons.local_fire_department_outlined,
                ),
                _sortQuickChip(loc.sortLatest, Icons.schedule_rounded),
                _sortQuickChip(loc.sortPriceLow, Icons.south_rounded),
                _sortQuickChip(loc.sortPriceHigh, Icons.north_rounded),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sortQuickChip(String label, IconData icon) {
    final selected = _sortBy == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        onSelected: (_) => _selectSort(label),
        avatar: Icon(
          icon,
          size: 15,
          color: selected ? Colors.white : AppColors.textSecondary,
        ),
        label: Text(label),
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected ? Colors.white : AppColors.textPrimary,
        ),
        selectedColor: AppColors.primary,
        backgroundColor: const Color(0xFFF7F7F7),
        side: BorderSide(
          color: selected ? AppColors.primary : const Color(0xFFE5E5E5),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 7),
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  // ── 가격 범위 + 추가 필터 패널 ──
  Widget _buildPriceFilterPanel() {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                loc.filterPriceRange,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const Spacer(),
              Text(
                '${_fmt(_minPrice)}${loc.wonUnit} ~ ${_maxPrice >= 500000 ? loc.productListPriceRange : '${_fmt(_maxPrice)}${loc.wonUnit}'}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          RangeSlider(
            values: RangeValues(_minPrice, _maxPrice),
            min: 0,
            max: 500000,
            divisions: 50,
            activeColor: AppColors.primary,
            inactiveColor: AppColors.border,
            onChanged: (v) => setState(() {
              _minPrice = v.start;
              _maxPrice = v.end;
            }),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              _filterChip(
                loc.filterNewOnly,
                _onlyNew,
                (v) => setState(() => _onlyNew = v),
              ),
              _filterChip(
                loc.filterSale,
                _onlySale,
                (v) => setState(() => _onlySale = v),
              ),
              _filterChip(
                loc.filterFreeShip,
                _onlyFreeShip,
                (v) => setState(() => _onlyFreeShip = v),
              ),
            ],
          ),
          if (_activeFilterCount > 0) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => setState(() {
                _minPrice = 0;
                _maxPrice = 500000;
                _onlyNew = false;
                _onlySale = false;
                _onlyFreeShip = false;
              }),
              child: Text(
                loc.filterResetBtn,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterChip(
    String label,
    bool selected,
    ValueChanged<bool> onChanged,
  ) {
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: selected ? Colors.white : AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
      selected: selected,
      onSelected: onChanged,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      checkmarkColor: Colors.white,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      side: BorderSide.none,
    );
  }

  // ── 그리드 뷰 — Wrap으로 교체 (카드 실제 높이 유지, 이미지 잘림 없음) ──
  Widget _buildGridView(List<ProductModel> products) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        const cols = 2;
        const spacing = 8.0;
        const padding = 10.0;
        final cardW =
            (constraints.maxWidth - padding * 2 - spacing * (cols - 1)) / cols;
        final visibleProducts = products.take(_visibleProductCount).toList();
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) =>
              _handleProductScroll(notification, products.length),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(padding, padding, padding, 0),
              child: Column(
                children: [
                  Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: visibleProducts
                        .map(
                          (p) => SizedBox(
                            width: cardW,
                            child: _buildProductCard(p),
                          ),
                        )
                        .toList(),
                  ),
                  _buildLoadMoreFooter(products.length),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── 리스트 뷰 ──
  Widget _buildListView(List<ProductModel> products) {
    final visibleProducts = products.take(_visibleProductCount).toList();
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) =>
          _handleProductScroll(notification, products.length),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
        itemCount: visibleProducts.length + 1,
        itemBuilder: (_, i) => i < visibleProducts.length
            ? _buildProductListTile(visibleProducts[i])
            : _buildLoadMoreFooter(products.length),
      ),
    );
  }

  Widget _buildLoadMoreFooter(int totalCount) {
    final hasMore = _visibleProductCount < totalCount;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: _isLoadingMore
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              )
            : Text(
                hasMore ? '아래로 내려 더 보기' : '모든 상품을 확인했습니다',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
      ),
    );
  }

  // ── 쇼핑몰 스타일 상품 카드 ──
  Widget _buildProductCard(ProductModel p) {
    final discount = p.originalPrice != null && p.originalPrice! > p.price
        ? ((1 - p.price / p.originalPrice!) * 100).round()
        : 0;
    final isHovered = _hoveredProductId == p.id;
    return Semantics(
      button: true,
      label: '${p.localizedName(_lang)}, ${_fmt(p.price)}${loc.wonUnit}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (isPcWeb(context)) {
            setState(() => _hoveredProductId = p.id);
          }
        },
        onExit: (_) {
          if (isPcWeb(context)) {
            setState(() {
              if (_hoveredProductId == p.id) _hoveredProductId = null;
            });
          }
        },
        child: GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ProductDetailScreen(product: p)),
          ),
          child: AnimatedScale(
            scale: isHovered && isPcWeb(context) ? 1.015 : 1,
            duration: const Duration(milliseconds: 140),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              elevation: isHovered && isPcWeb(context) ? 5 : 0,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 이미지 영역 — 4:5 고정 비율
                      AspectRatio(
                        aspectRatio: 4 / 5,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: p.images.isNotEmpty
                                  ? NetImage(p.images.first, fit: BoxFit.cover)
                                  : Container(
                                      color: AppColors.surfaceGray,
                                      child: const Icon(
                                        Icons.checkroom_rounded,
                                        color: AppColors.border,
                                        size: 48,
                                      ),
                                    ),
                            ),
                            // 배지들
                            if (p.isGroupOnly)
                              Positioned(
                                top: 8,
                                left: 8,
                                child: _badge(
                                  context.loc.t('단체전용', '단체전용'),
                                  AppColors.textSecondary,
                                ),
                              ),
                            if (p.isNewActive)
                              Positioned(
                                top: p.isGroupOnly ? 32 : 8,
                                left: 8,
                                child: _badge('NEW', AppColors.primary),
                              ),
                            if (discount > 0)
                              Positioned(
                                top: p.isGroupOnly
                                    ? (p.isNewActive ? 56 : 32)
                                    : (p.isNewActive ? 32 : 8),
                                left: 8,
                                child: _badge('-$discount%', AppColors.error),
                              ),
                            if (p.isFreeShipping)
                              Positioned(
                                bottom: 8,
                                left: 8,
                                child: _badge(
                                  loc.filterFreeShip,
                                  AppColors.success,
                                ),
                              ),
                            // 찜 버튼
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.1,
                                      ),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.favorite_border_rounded,
                                  size: 16,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 정보 영역
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 12, 2, 14),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 154),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (p.isGroupOnly) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    context.loc.t('단체주문_상품', '단체주문 상품'),
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ),
                              ],
                              SizedBox(
                                height: 11 * 1.3 * 2 + 4,
                                child: Text(
                                  p.localizedName(_lang),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              if (!p.isGroupOnly) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 5),
                                  child: const Text(
                                    '기성품',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                              if (p.subCategory.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  p.subCategory,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                              if (p.colors.isNotEmpty) ...[
                                const SizedBox(height: 7),
                                _buildColorDots(p),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (p.originalPrice != null)
                                        Text(
                                          '${_fmt(p.originalPrice!)}${loc.wonUnit}',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: AppColors.textSecondary,
                                            decoration:
                                                TextDecoration.lineThrough,
                                          ),
                                        ),
                                      Row(
                                        children: [
                                          if (discount > 0) ...[
                                            Text(
                                              '$discount%',
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w900,
                                                color: AppColors.error,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          Text(
                                            '${_fmt(p.price)}${loc.wonUnit}',
                                            style: const TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w900,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isHovered && isPcWeb(context))
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: IgnorePointer(
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          color: AppColors.primary.withValues(alpha: 0.94),
                          child: Text(
                            context.loc.t('상세보기', '상세보기'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // border overlay
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFEAEAEA)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildColorDots(ProductModel p) {
    const palette = AppColorPalette.registeredColors;
    final byName = <String, Map<String, dynamic>>{
      for (final c in palette) c['name'] as String: c,
    };
    return Row(
      children: [
        ...p.colors.take(6).map((name) {
          final entry = byName[name];
          final hex =
              p.colorHexes[name] ?? (entry?['hex'] as int?) ?? 0xFF777777;
          return Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(hex),
                border: Border.all(color: AppColors.border),
              ),
            ),
          );
        }),
        if (p.colors.length > 6)
          Text(
            '+${p.colors.length - 6}',
            style: const TextStyle(
              fontSize: 10,
              color: AppColors.textSecondary,
            ),
          ),
      ],
    );
  }

  // ── 리스트 타일 ──
  Widget _buildProductListTile(ProductModel p) {
    final discount = p.originalPrice != null && p.originalPrice! > p.price
        ? ((1 - p.price / p.originalPrice!) * 100).round()
        : 0;
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ProductDetailScreen(product: p)),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(8),
              ),
              child: Stack(
                children: [
                  SizedBox(
                    width: 110,
                    height: 110,
                    child: p.images.isNotEmpty
                        ? NetImage(p.images.first, fit: BoxFit.cover)
                        : Container(color: AppColors.surfaceGray),
                  ),
                  if (discount > 0)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: _badge('-$discount%', AppColors.error),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (p.isGroupOnly)
                          _badge(
                            context.loc.t('단체전용', '단체전용'),
                            AppColors.textSecondary,
                          ),
                        if (p.isGroupOnly) const SizedBox(width: 4),
                        if (p.isNewActive) _badge('NEW', AppColors.primary),
                        if (p.isNewActive) const SizedBox(width: 4),
                        if (p.isFreeShipping)
                          _badge(loc.filterFreeShip, AppColors.success),
                      ],
                    ),
                    if (p.isGroupOnly || p.isNewActive || p.isFreeShipping)
                      const SizedBox(height: 4),
                    if (!p.isGroupOnly)
                      const Text(
                        '기성품',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    if (!p.isGroupOnly) const SizedBox(height: 3),
                    Text(
                      p.localizedName(_lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    if (p.colors.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _buildColorDots(p),
                    ],
                    const SizedBox(height: 6),
                    if (p.originalPrice != null)
                      Text(
                        '${_fmt(p.originalPrice!)}${loc.wonUnit}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    Row(
                      children: [
                        if (discount > 0) ...[
                          Text(
                            '$discount%',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: AppColors.error,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          '${_fmt(p.price)}${loc.wonUnit}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 12,
                          color: Color(0xFFFFB300),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${p.rating} (${p.reviewCount})',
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
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 8,
        fontWeight: FontWeight.w900,
      ),
    ),
  );

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 64,
            color: AppColors.border,
          ),
          const SizedBox(height: 16),
          Text(
            _searchQuery.isNotEmpty
                ? loc.searchNoResult(_searchQuery)
                : loc.noCategoryProduct,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () {
              setState(() {
                _selectedCategory = loc.catAll;
                _searchQuery = '';
              });
              context.read<ProductProvider>().setCategory(loc.catAll);
            },
            child: Text(
              loc.homeAllProducts,
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
