import 'package:flutter/material.dart';

import '../../widgets/net_image.dart';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../utils/theme.dart';
import '../../utils/constants.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/color_picker_widget.dart';
import '../../widgets/image_lightbox.dart';
import '../../widgets/store_notice_card.dart';
import '../../utils/app_localizations.dart';
import '../../services/analytics_service.dart';
import '../../services/category_service.dart';
import '../../services/product_service.dart';
import '../../services/recent_product_service.dart';
import '../../services/storage_service.dart';
import '../../utils/navigation_helper.dart';
import '../../utils/web_refresh_state.dart'
    if (dart.library.html) '../../utils/web_refresh_state_html.dart';
import '../main_screen.dart';
import '../chat/chat_screen.dart';
import '../orders/group_custom_order_screen.dart';
import '../../utils/responsive.dart';
import '../not_found_screen.dart';

/// 주니어 사이즈 판별 (J- 접두어 또는 2~3자리 숫자)
/// 예: J-S, J-M, J-L, J-XL, J-2XL, 060, 065, 070 등
bool _isJuniorSizeLabel(String s) =>
    s.startsWith('J-') || RegExp(r'^\d{2,3}$').hasMatch(s);

// ══════════════════════════════════════════════════════════════
// ProductDetailScreen
// ══════════════════════════════════════════════════════════════
class ProductDetailScreen extends StatefulWidget {
  final ProductModel product;

  /// 단체주문 전용 목록에서 진입했는지 여부입니다.
  /// 기성품 겸용 상품은 일반 목록에서는 일반 구매를 유지하고,
  /// 단체주문 목록에서만 단체주문 흐름을 표시합니다.
  final bool groupOrderContext;

  /// 사이드바 단체주문 상품목록에서 진입한 경우 디자인 이미지 적용을 끕니다.
  final bool fromGroupOrderCatalog;

  const ProductDetailScreen({
    super.key,
    required this.product,
    this.groupOrderContext = false,
    this.fromGroupOrderCatalog = false,
  });

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen>
    with SingleTickerProviderStateMixin {
  bool _isGroupOrderProduct(ProductModel product) {
    return widget.groupOrderContext ||
        (product.isGroupOnly && !product.isReadyMade);
  }

  bool _isSingletGroupProduct(ProductModel product) {
    final haystack = '${product.name} ${product.subCategory}'.toLowerCase();
    return (product.isGroupOnly || product.isGroup) &&
        (haystack.contains('싱글렛') || haystack.contains('singlet'));
  }

  /// 판매자 상담 후 결제하는 상의 카테고리의 공통 주문 안내 이미지입니다.
  bool _isGroupOrderGuideProduct(ProductModel product) {
    final label = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return label.contains('싱글렛') ||
        label.contains('singlet') ||
        label.contains('라운드티') ||
        label.contains('roundtee') ||
        label.contains('roundt-shirt') ||
        label.contains('roundtshirt') ||
        label.contains('나시') ||
        label.contains('민소매') ||
        label.contains('sleeveless');
  }

  bool _isRoundTeeProduct(ProductModel product) {
    final label = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return label.contains('라운드티') ||
        label.contains('roundtee') ||
        label.contains('roundt-shirt') ||
        label.contains('roundtshirt');
  }

  bool _isSleevelessNativeDetailProduct(ProductModel product) {
    final label = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    // 상품명·카테고리에 싱글렛 표기가 함께 있어도 명시적인
    // 슬리브리스/나시 표기를 우선하여 슬리브리스 상세를 사용합니다.
    final isExplicitSleeveless =
        label.contains('슬리브리스') ||
        label.contains('나시') ||
        label.contains('민소매') ||
        label.contains('sleeveless') ||
        label.contains('tank');
    if (isExplicitSleeveless) return true;

    // 네이티브 상세는 슬리브리스 계열과 라운드티에만 적용합니다.
    // 타이즈·바람막이·카라티 등 다른 상품이 싱글렛 상세로 잘못
    // 진입하지 않도록 '싱글렛이 아닌 모든 상품'을 대상으로 삼지 않습니다.
    return isExplicitSleeveless || _isRoundTeeProduct(product);
  }

  static const _seamlessPatternAsset =
      'assets/images/nextr_seamless_uniform_pattern.png';
  static const _singletColorChangeGuideAsset =
      'assets/images/nextr_color_change_guide_4x5.webp';
  static const _groupOrderGuideAsset =
      'assets/images/nextr_group_order_guide.png';
  static const _sportswearStructuredFallbackImages = <String, List<String>>{
    'pattern_guide': ['assets/images/singlet_detail/01_pattern.png'],
    'fabric_guide': ['assets/images/singlet_detail/02_fabric_weight.png'],
    'custom_process': ['assets/images/singlet_detail/03_sewing_finish.png'],
    'quick_spec_guide': ['assets/images/singlet_detail/04_quick_spec.png'],
    'size_guide': ['assets/images/singlet_detail/05_size_guide.png'],
    'washing_guide': ['assets/images/singlet_detail/06_washing_tip.png'],
    'seller_notice': ['assets/images/singlet_detail/07_seller_notice.png'],
    'customer_center': ['assets/images/singlet_detail/08_customer_center.png'],
    'reviews_questions': [
      'assets/images/singlet_detail/09_reviews_questions.png',
    ],
  };

  // 첨부된 9장 상세 이미지의 고정 순서입니다. 상품별 업로드 디자인과
  // 별도로 싱글렛 상세 본문에 항상 표시합니다.
  static const _fixedSingletDetailAssets = <String>[
    'assets/images/singlet_detail/fixed/01_pattern.webp',
    'assets/images/singlet_detail/fixed/02_sewing_finish.webp',
    'assets/images/singlet_detail/fixed/03_fabric_weight.webp',
    'assets/images/singlet_detail/fixed/04_fabric_compare.webp',
    'assets/images/singlet_detail/fixed/05_color_code.webp',
    'assets/images/singlet_detail/fixed/06_size_guide.webp',
    'assets/images/singlet_detail/fixed/07_washing.webp',
    'assets/images/singlet_detail/fixed/08_seller_notice.webp',
    'assets/images/singlet_detail/fixed/09_customer_center.webp',
  ];

  static const _sportswearSectionDescriptions = <String, String>{
    'singlet_hero': '싱글렛·라운드티·나시의 앞면과 뒷면, 착용 목적과 주문 전 확인사항을 안내합니다.',
    'fabric_guide':
        '원단 무게에 따라 두께와 질감, 비침과 착용감이 달라집니다. 이미지를 확대해 원단 차이를 확인할 수 있습니다.',
    'pattern_guide': 'A TYPE과 B TYPE 패턴을 비교하고 남성·여성 정면과 후면 구성을 확인해 주세요.',
    'size_guide': '색상코드 안내 후 사이즈 측정표와 신체 치수 측정 방법을 확인해 주세요.',
    'color_guide':
        '원하는 색상과 색상코드를 상담 시 함께 전달해 주세요. 모니터 환경에 따라 실제 색상은 달라질 수 있습니다.',
    'custom_process': '일반봉제와 심리스 봉제 마감의 차이를 확인하고 상품에 맞는 제작 방식을 선택할 수 있습니다.',
    'delivery_notice': '세탁, 배송, 교환·환불·반품, 고객센터, 상품 리뷰와 문의 이용 안내를 확인해 주세요.',
    'quick_spec_guide': '원단 무게별 착용감과 활용도를 한눈에 비교해 보세요.',
    'washing_guide': '상품을 오래 입기 위한 세탁 및 관리 방법을 확인해 주세요.',
    'seller_notice': '판매처 정보와 배송·교환·환불·반품 이용 안내입니다.',
    'customer_center': '상담 가능 시간과 고객센터 연락처를 확인해 주세요.',
    'reviews_questions': '상품 리뷰와 상품 문의를 확인하고 상담을 이용해 주세요.',
  };
  static const _sportswearSectionTitles = <String, String>{
    'singlet_hero': '싱글렛·라운드티·나시 안내',
    'fabric_guide': '원단 무게 및 질감 안내',
    'pattern_guide': '싱글렛 제작사양안내',
    'size_guide': '사이즈 측정표',
    'color_guide': '컬러 가이드',
    'custom_process': '봉제 마감 안내',
    'delivery_notice': '배송·고객센터·교환반품 안내',
    'quick_spec_guide': '원단 무게 한눈에 비교',
    'washing_guide': '제품을 오래 입기 위한 세탁 안내',
    'seller_notice': '판매처 및 이용 안내',
    'customer_center': '고객센터',
    'reviews_questions': '상품 리뷰 및 문의',
  };

  String _sportswearFallbackDescription(ProductModel product, String key) {
    if (!_isGroupOrderGuideProduct(product)) return '';
    return _sportswearSectionDescriptions[key] ?? '';
  }

  static const _fabricConstructionGuideAsset =
      'assets/images/nextr_fabric_construction_guide.webp';
  static const _fabricConstructionGuideMobileAsset =
      'assets/images/nextr_fabric_construction_guide_mobile.webp';

  /// 상품명·분류·소재·설명에 심리스 표기가 있는 상품만 유니폼 패턴
  /// 기본 이미지를 적용합니다.
  bool _isSeamlessProduct(ProductModel product) {
    final label = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
      product.material,
      product.description,
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return label.contains('심리스') || label.contains('seamless');
  }

  /// 싱글렛과 싱글렛세트 상세페이지에 색상코드 전달 가이드를 표시합니다.
  // ignore: unused_element
  bool _isSingletColorGuideProduct(ProductModel product) {
    final label = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return label.contains('싱글렛') ||
        label.contains('singlet') ||
        label.contains('싱글렛세트') ||
        label.contains('singletset');
  }

  /// 기존 에디토리얼 본문을 유지할 상품군입니다.
  /// 싱글렛 단품은 기존 상세 카피를 사용하고, 싱글렛세트는 타이즈 하의
  /// 상품만 기존 본문을 사용합니다. 그 외 상품은 관리 섹션 기반의
  /// 화이트 미니멀 상세페이지를 사용합니다.
  // ignore: unused_element
  bool _useLegacySingletEditorial(ProductModel product) {
    final label = '${product.category} ${product.subCategory} ${product.name}'
        .toLowerCase();
    final isSinglet = label.contains('싱글렛') || label.contains('singlet');
    if (!isSinglet) return false;

    final isSet =
        label.contains('싱글렛세트') ||
        label.contains('싱글렛 세트') ||
        label.contains('singlet set');
    final isTights = label.contains('타이즈') || label.contains('tights');
    return !isSet || isTights;
  }

  // ── 이미지 관련 ──
  int _mainImageIndex = 0;
  final PageController _pageCtrl = PageController();
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<double> _imageOffsetNotifier = ValueNotifier(
    0,
  ); // 패럴랙스 오프셋 (setState 없이)

  // ── 상품 선택 ──
  // ignore: unused_field
  String? _selectedSize;
  String? _selectedBottomLength;

  // ── 싱글렛/싱글렛세트 전용 ──
  String _singletGender = '남'; // '남' or '여'
  String _singletType = 'A'; // 'A' or 'B' (A타입 레이서백 / B타입 스쿱넥)

  // ── 기성품 원단 선택 (일반원단 / 심리스) ──
  String _selectedFabricType = '일반원단'; // '일반원단' or '심리스'

  // ── 탭 ──
  late TabController _tabCtrl;
  int _selectedTabIndex = 0;

  // ── 섹션 스크롤 키 ──
  final GlobalKey _keyInfo = GlobalKey();
  final GlobalKey _keySize = GlobalKey();
  final GlobalKey _keyReview = GlobalKey();
  final GlobalKey _keyQna = GlobalKey();
  // ignore: unused_field
  final GlobalKey _keyNotice = GlobalKey();
  final GlobalKey _keyWashing = GlobalKey();
  final GlobalKey _keyDesign = GlobalKey(); // 디자인 이미지 섹션 스크롤 대상
  final Map<String, GlobalKey> _pcDetailSectionKeys = {};
  final Map<String, GlobalKey> _mobileDetailSectionKeys = {};

  Future<void> _scrollToPcSection(String key) async {
    final target = _pcDetailSectionKeys[key]?.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  // ── 로컬 섹션 이미지 캐시 (관리자 업로드 시 즉시 반영) ──
  late Map<String, List<String>> _sectionImages;
  // ── 메인 상품 이미지 캐시 (Firestore fresh 로드 후 갱신) ──
  late List<String> _mainImages;
  // Firestore 최신 로드 완료 여부 (중복 로드 방지)
  bool _sectionImagesLoaded = false;
  // 레거시 공통 섹션 설명 폴백 (상품별 설명이 없을 때만 사용)
  final Map<String, String> _sectionDescriptions = {};
  final Map<String, String> _productSectionDescriptions = {};
  final Map<String, String> _sectionLabels = {};
  final Map<String, String> _sectionTitles = {};
  final Map<String, String> _sectionSubtitles = {};
  final Map<String, int> _sectionNumbers = {};
  final Set<String> _activeSectionKeys = {};
  // 관리자 카탈로그를 읽었는지 여부와 활성 섹션이 0개인 상태를 구분합니다.
  bool _sectionCatalogConfigured = false;
  final List<String> _sectionOrder = [
    's1',
    's2',
    's2_seamless',
    's2_fiber',
    's3',
    's4',
    's5',
    's6',
  ];
  bool _sectionCatalogLoaded = false;

  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // ignore: unused_element
  AppLanguage get _lang => context.watch<LanguageProvider>().language;

  @override
  void initState() {
    super.initState();
    // 최근 본 상품 기능: 저장 실패는 상세페이지 이용을 방해하지 않도록 비동기로 처리합니다.
    RecentProductService.record(widget.product);
    // 웹 새로고침 뒤에도 현재 상품 상세페이지를 복원합니다.
    saveWebRefreshState('product:${widget.product.id}');
    saveWebRouteState('/product', {'id': widget.product.id});
    _tabCtrl = TabController(length: 3, vsync: this);
    _sectionImages = Map<String, List<String>>.from(
      widget.product.sectionImages,
    );
    _mainImages = List<String>.from(widget.product.images);
    _productSectionDescriptions.addAll(widget.product.sectionDescriptions);
    // 성별 기본값: 남성 → 하의 5부 자동 설정
    _singletGender = context.loc.t('남', '남');
    _selectedBottomLength = context.loc.t('k_5부', '5부');
    // 패럴랙스 비활성화: 이미지 잘림 방지를 위해 오프셋 항상 0 유지
    _imageOffsetNotifier.value = 0;
    // 스크롤 위치에 따라 탭 자동 추적
    _scrollCtrl.addListener(_updateTabByScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 언어 변경 시 번역 트리거
      context.read<LanguageProvider>().triggerTranslation();

      // GA4: 상품 조회 이벤트
      AnalyticsService.logViewItem(
        itemId: widget.product.id,
        itemName: widget.product.name,
        price: widget.product.price,
        category: widget.product.category,
      );
      // Firestore 최신 sectionImages 강제 로드
      _refreshSectionImagesFromFirestore();
      // 관리자 섹션 설명을 상세페이지 헤더에 반영
      _loadSectionCatalog();
    });
  }

  Future<void> _loadSectionCatalog() async {
    if (_sectionCatalogLoaded) return;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('admin_content_catalog')
          .get(const GetOptions(source: Source.server));
      if (!mounted) return;
      _sectionCatalogConfigured = true;
      final rawSections = snapshot.data()?['sections'];
      if (rawSections is List) {
        final orderedKeys = <String>[];
        for (final raw in rawSections) {
          if (raw is! Map) continue;
          final key = raw['key']?.toString().trim() ?? '';
          final label = raw['label']?.toString().trim() ?? '';
          final title = raw['title']?.toString().trim() ?? '';
          final subtitle = raw['subtitle']?.toString().trim() ?? '';
          final description = raw['description']?.toString().trim() ?? '';
          if (key.isNotEmpty && !orderedKeys.contains(key)) {
            orderedKeys.add(key);
          }
          if (key.isNotEmpty && raw['active'] != false) {
            _activeSectionKeys.add(key);
          }
          if (key.isNotEmpty && label.isNotEmpty) {
            _sectionLabels[key] = label;
          }
          if (key.isNotEmpty && title.isNotEmpty) {
            _sectionTitles[key] = title;
          }
          if (key.isNotEmpty && subtitle.isNotEmpty) {
            _sectionSubtitles[key] = subtitle;
          }
          if (key.isNotEmpty) {
            final rawNumber = raw['number'];
            final parsedNumber = rawNumber is num
                ? rawNumber.toInt()
                : int.tryParse(rawNumber?.toString() ?? '');
            if (parsedNumber != null && parsedNumber > 0) {
              _sectionNumbers[key] = parsedNumber;
            }
          }
          if (key.isNotEmpty && description.isNotEmpty) {
            _sectionDescriptions[key] = description;
          }
        }
        if (orderedKeys.isNotEmpty) {
          _sectionOrder
            ..clear()
            ..addAll(orderedKeys);
        }
      }
      // 카탈로그 저장 직후 상품 문서가 먼저 도착하거나, 구버전
      // 카탈로그에 사용자 정의 키가 빠져 있어도 상품에 저장된
      // 설명·이미지 섹션은 고객 화면에 즉시 표시합니다.
      final productKeys = <String>{
        ..._productSectionDescriptions.keys,
        ..._sectionImages.keys,
        ..._productSettingsSectionCardKeys(),
      };
      for (final key in productKeys) {
        if (key.trim().isEmpty) continue;
        if (!_sectionOrder.contains(key)) _sectionOrder.add(key);
        _activeSectionKeys.add(key);
      }
      _sectionCatalogLoaded = true;
      if (mounted) setState(() {});
    } catch (_) {
      // 저장된 설명을 읽지 못하면 기존 기본 문구를 유지합니다.
      for (final key in {
        ..._productSectionDescriptions.keys,
        ..._sectionImages.keys,
        ..._productSettingsSectionCardKeys(),
      }) {
        if (key.trim().isEmpty) continue;
        if (!_sectionOrder.contains(key)) _sectionOrder.add(key);
        _activeSectionKeys.add(key);
      }
      _sectionCatalogConfigured = true;
      _sectionCatalogLoaded = true;
    }
  }

  Set<String> _productSettingsSectionCardKeys() {
    final raw = widget.product.productSettings['sectionCardItems'];
    final rawWeights = widget.product.productSettings['sectionFabricWeights'];
    final rawConstruction =
        widget.product.productSettings['sectionConstructionGroups'];
    final keys = <String>{};
    if (raw is Map) keys.addAll(raw.keys.map((key) => key.toString()));
    if (rawWeights is Map) {
      keys.addAll(rawWeights.keys.map((key) => key.toString()));
    }
    if (rawConstruction is Map) {
      keys.addAll(rawConstruction.keys.map((key) => key.toString()));
    }
    return keys
        .map((key) => key.toString().trim())
        .where((key) => key.isNotEmpty)
        .toSet();
  }

  /// 스크롤 위치를 감지해 탭 하이라이트 자동 추적
  void _updateTabByScroll() {
    if (!_scrollCtrl.hasClients) return;
    // 각 섹션의 화면상 Y 위치로 현재 뷰포트에 보이는 섹션을 판별
    // 화면 상단에서 80px 아래를 기준선으로 사용
    const threshold = 80.0;
    final keys = [_keyInfo, _keyReview, _keyQna];
    int newTab = 0;
    for (int i = keys.length - 1; i >= 0; i--) {
      final ctx = keys[i].currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.attached) continue;
      // 위젯의 화면상 절대 Y 좌표
      final posY = ro.localToGlobal(Offset.zero).dy;
      if (posY <= threshold) {
        newTab = i;
        break;
      }
    }
    if (newTab != _selectedTabIndex) {
      setState(() => _selectedTabIndex = newTab);
    }
  }

  @override
  void didUpdateWidget(covariant ProductDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Provider에서 product가 업데이트됐을 때 sectionImages 동기화
    // (관리자가 이미지 업로드 후 notifyListeners → 여기서 반영)
    if (oldWidget.product.id != widget.product.id) {
      // 다른 상품으로 교체된 경우 전체 초기화
      _sectionImages = Map<String, List<String>>.from(
        widget.product.sectionImages,
      );
      _mainImages = List<String>.from(widget.product.images);
      _productSectionDescriptions
        ..clear()
        ..addAll(widget.product.sectionDescriptions);
      _sectionImagesLoaded = false;
      _refreshSectionImagesFromFirestore();
    } else {
      // 같은 상품의 관리자 저장 내용도 즉시 동기화합니다.
      final incoming = widget.product.sectionImages;
      final incomingDescriptions = widget.product.sectionDescriptions;
      var descriptionChanged = false;
      if (_productSectionDescriptions.length != incomingDescriptions.length ||
          incomingDescriptions.entries.any(
            (entry) => _productSectionDescriptions[entry.key] != entry.value,
          )) {
        _productSectionDescriptions
          ..clear()
          ..addAll(incomingDescriptions);
        descriptionChanged = true;
      }
      var imagesChanged = false;
      for (final key in incoming.keys) {
        if (_sectionImages[key]?.join() != incoming[key]?.join()) {
          _sectionImages[key] = List<String>.from(incoming[key]!);
          imagesChanged = true;
        }
      }
      if (imagesChanged || descriptionChanged) {
        setState(() {});
      }
    }
  }

  /// Firestore에서 최신 상품 데이터를 직접 가져와 sectionImages 및 메인 이미지를 갱신
  /// (앱 첫 진입 시 1회만 실행 – 관리자가 업로드한 이미지를 일반 사용자에게 즉시 반영)
  Future<void> _refreshSectionImagesFromFirestore() async {
    if (_sectionImagesLoaded) return;
    try {
      final fresh = await ProductService.getProductByIdFresh(widget.product.id);
      if (!mounted) return;
      _sectionImagesLoaded = true;

      // Firestore 로드 실패(null)여도 Provider 캐시의 최신값으로 폴백
      final freshImages = fresh?.sectionImages ?? widget.product.sectionImages;
      bool changed = false;
      if (fresh != null) {
        final previousDescriptions = Map<String, String>.from(
          _productSectionDescriptions,
        );
        _productSectionDescriptions
          ..clear()
          ..addAll(fresh.sectionDescriptions);
        if (previousDescriptions.length != fresh.sectionDescriptions.length ||
            fresh.sectionDescriptions.entries.any(
              (entry) => previousDescriptions[entry.key] != entry.value,
            )) {
          changed = true;
        }
      }

      // ── 메인 상품 이미지 갱신 (Firestore fresh 우선, picsum/placeholder 제거)
      if (fresh != null) {
        final freshMain = fresh.images
            .where((u) => u.startsWith('http') && !u.contains('picsum.photos'))
            .toList();
        if (freshMain.isNotEmpty && _mainImages.join() != freshMain.join()) {
          _mainImages = freshMain;
          changed = true;
        }
      }

      // ── 섹션 이미지 갱신
      // 새로 받은 키 반영
      for (final key in freshImages.keys) {
        final newList = List<String>.from(freshImages[key]!);
        if (_sectionImages[key]?.join() != newList.join()) {
          _sectionImages[key] = newList;
          changed = true;
        }
      }
      // Firestore에서 삭제된 키 제거 (fresh가 null이면 건너뜀)
      if (fresh != null) {
        for (final key in _sectionImages.keys.toList()) {
          if (!freshImages.containsKey(key)) {
            _sectionImages.remove(key);
            changed = true;
          }
        }
      }
      if (changed && mounted) setState(() {});
    } catch (e) {
      debugPrint('client_operation_failed');
      _sectionImagesLoaded = true;
      // 실패 시 widget.product의 sectionImages로 폴백
      if (mounted && widget.product.sectionImages.isNotEmpty) {
        setState(() {
          for (final key in widget.product.sectionImages.keys) {
            _sectionImages[key] = List<String>.from(
              widget.product.sectionImages[key]!,
            );
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _scrollCtrl.removeListener(_updateTabByScroll);
    _scrollCtrl.dispose();
    _tabCtrl.dispose();
    _imageOffsetNotifier.dispose();
    super.dispose();
  }

  String _fmt(double p) => p
      .toStringAsFixed(0)
      .replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]},',
      );

  // ═══════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final r = Responsive.of(context);
    final isAdmin = context.watch<UserProvider>().isAdmin;
    final productProvider = context.watch<ProductProvider>();
    final liveProduct = productProvider.products.firstWhere(
      (p) => p.id == widget.product.id,
      orElse: () => widget.product,
    );
    final product = liveProduct;

    // 고객에게 숨긴 대·중·소분류 상품은 오래된 화면 캐시나
    // 다른 화면에서 전달된 ProductModel을 통한 우회 진입도 차단합니다.
    if (!isAdmin &&
        !CategoryService.isCategoryPathVisible(
          product.category,
          product.middleCategory,
          product.subCategory,
        )) {
      return const NotFoundScreen();
    }

    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);

    // 모든 상품은 동일한 새 롱폼 상세 템플릿을 사용합니다.
    // 과거의 싱글렛·라운드티·슬리브리스 전용 네이티브 레이아웃은
    // 상품명 판별 결과에 따라 다시 노출되지 않도록 이 경로에서 차단합니다.
    return _buildFullEditorialDetailLayout(context, product, isAdmin);
  }

  /// 레거시 섹션·탭·판매처 안내를 사용하지 않는 신규 상세 화면입니다.
  /// 대표 이미지·디자인 이미지·상품 기본정보와 구매바를 유지하고,
  /// 본문에는 확정 9개 섹션을 표시합니다.
  Widget _buildNineImageOnlyDetailLayout(ProductModel product, bool isAdmin) {
    if (Responsive.of(context).isPc) {
      return _buildPcNineImageDetailLayout(product, isAdmin);
    }
    final r = Responsive.of(context);
    final designImages = _sectionImages['design'] ?? const <String>[];
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(
            '상품 상세',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(15),
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        body: Stack(
          children: [
            ListView(
              controller: _scrollCtrl,
              padding: EdgeInsets.only(bottom: r.h(112)),
              children: [
                _buildImageSlider(product),
                _buildThumbnailBar(product),
                _buildBasicInfo(product),
                if (designImages.isNotEmpty)
                  _buildVerticalDesignImages(
                    designImages,
                    isAdmin,
                    product,
                    displayScale: 0.72,
                    displayHeightScale: 1.08,
                    itemGap: 6,
                  ),
                _buildNativeSleevelessDetail(product),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomBar(product),
            ),
          ],
        ),
      ),
    );
  }

  /// PC에서는 대표 이미지·상품 정보를 2열로 배치하고, 확정 9개 섹션은
  /// 읽기 좋은 단일 콘텐츠 폭으로 배치합니다. 모바일과 동일한 상품,
  /// 옵션, 구매 위젯을 사용하므로 주문 기능과 정책은 공유됩니다.
  Widget _buildPcBreadcrumb(ProductModel product) {
    final labels = [
      if (product.category.trim().isNotEmpty) product.category,
      if (product.middleCategory.trim().isNotEmpty) product.middleCategory,
      if (product.subCategory.trim().isNotEmpty) product.subCategory,
    ];
    return Row(
      children: [
        const Icon(
          Icons.home_outlined,
          size: 16,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 6),
        const Text(
          '홈',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        for (final label in labels) ...[
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 7),
            child: Icon(Icons.chevron_right, size: 16, color: AppColors.border),
          ),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPcSectionToc() {
    const keys = <String>[
      'pattern_guide',
      'custom_process',
      'fabric_guide',
      'quick_spec_guide',
      'size_guide',
      'washing_guide',
      'seller_notice',
      'customer_center',
    ];
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: const Color(0xfffafafa),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              '상품 상세 목차',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            for (var i = 0; i < keys.length; i++)
              ActionChip(
                label: Text(
                  '${i + 1}. ${_sportswearSectionTitles[keys[i]] ?? keys[i]}',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => _scrollToPcSection(keys[i]),
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPcNineImageDetailLayout(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final designImages = _sectionImages['design'] ?? const <String>[];
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.surfaceGray,
        body: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              elevation: 1,
              title: const Text(
                '상품 상세',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                onPressed: () => goBackOrHome(context),
              ),
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: kPcMaxWidth),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildPcBreadcrumb(product),
                        const SizedBox(height: 14),
                        _buildPcSectionToc(),
                        const SizedBox(height: 18),
                        Card(
                          margin: EdgeInsets.zero,
                          elevation: 0,
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 11,
                                  child: Column(
                                    children: [
                                      _buildImageSlider(product),
                                      const SizedBox(height: 14),
                                      _buildThumbnailBar(product),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 40),
                                Expanded(
                                  flex: 9,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildBasicInfo(product),
                                      const SizedBox(height: 18),
                                      _buildBottomBar(product),
                                      if (designImages.isNotEmpty) ...[
                                        const SizedBox(height: 18),
                                        _buildVerticalDesignImages(
                                          designImages,
                                          isAdmin,
                                          product,
                                          displayScale: 0.9,
                                          displayHeightScale: 1,
                                          itemGap: 8,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Container(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 48),
                    padding: EdgeInsets.symmetric(vertical: r.h(8)),
                    child: _buildNativeSleevelessDetail(product),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 사용자가 제공한 라운드티·슬리브리스 상세 시안의 패널을 원본 순서대로
  /// 표시합니다. 임의의 CustomPainter 도식이나 별도 문구를 섞지 않습니다.
  Widget _buildNativeSleevelessDetail(ProductModel product) {
    final isRoundTee = _isRoundTeeProduct(product);
    final assets = isRoundTee
        ? const [
            'assets/images/roundtee_detail/fixed/01_pattern_original_71139.png',
            'assets/images/roundtee_detail/fixed/02_sewing_original_71142.png',
            'assets/images/roundtee_detail/fixed/04_size_chart_original_71102.png',
            'assets/images/singlet_detail/fixed/07_washing.webp',
            'assets/images/singlet_detail/fixed/08_seller_notice.webp',
            'assets/images/singlet_detail/fixed/09_customer_center.webp',
          ]
        : const [
            'assets/images/sleeveless_detail/fixed/01_spec_pattern_original_71157.png',
            'assets/images/sleeveless_detail/fixed/02_sewing_fabric_original.png',
            'assets/images/sleeveless_detail/fixed/03_fabric_weight_quick_spec_original_71163.png',
            'assets/images/sleeveless_detail/fixed/04_size_chart_original_71165.png',
            'assets/images/singlet_detail/fixed/07_washing.webp',
            'assets/images/singlet_detail/fixed/08_seller_notice.webp',
            'assets/images/singlet_detail/fixed/09_customer_center.webp',
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: assets.map(_buildExactDetailImage).toList(),
    );
  }

  Widget _buildExactDetailImage(String assetPath) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Image.asset(
      assetPath,
      width: double.infinity,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    ),
  );

  Widget _buildSleevelessNativeIntro(Responsive r, {bool isRoundTee = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(22), r.w(20), r.h(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'FABRIC & CONSTRUCTION · 05',
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.7,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            isRoundTee ? '라운드티 제작사양안내' : '슬리브리스 제작사양안내',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(25),
              fontWeight: FontWeight.w900,
              height: 1.15,
              letterSpacing: -1,
            ),
          ),
          SizedBox(height: r.h(10)),
          Text(
            isRoundTee
                ? '라운드티 패턴과 원단·봉제 마감을 확인하고\n간편주문 제작 사양을 선택해보세요.'
                : '슬리브리스 패턴과 원단·봉제 마감을 확인하고\n간편주문 제작 사양을 선택해보세요.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(13),
              height: 1.65,
            ),
          ),
          SizedBox(height: r.h(18)),
          const Divider(height: 1, color: AppColors.border),
        ],
      ),
    );
  }

  Widget _buildRoundTeePatternContent() {
    final r = Responsive.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _buildNativeRoundTeeDiagram('앞면')),
            SizedBox(width: r.w(12)),
            Expanded(child: _buildNativeRoundTeeDiagram('뒷면', back: true)),
          ],
        ),
      ],
    );
  }

  Widget _buildNativeRoundTeeDiagram(String label, {bool back = false}) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.all(r.w(10)),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          SizedBox(
            height: r.h(150),
            child: CustomPaint(
              painter: _RoundTeePatternPainter(back: back),
              child: const SizedBox.expand(),
            ),
          ),
          SizedBox(height: r.h(4)),
          Text(
            label,
            style: TextStyle(fontSize: r.sp(12), fontWeight: FontWeight.w800),
          ),
          Text(
            '라운드 넥 · 반팔 소매',
            style: TextStyle(
              fontSize: r.sp(10),
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSleevelessPatternSummary() {
    final r = Responsive.of(context);
    return Column(
      children: [
        _buildSleevelessPatternOption(
          title: '남성용 패턴 1',
          subtitle: '앞면 · 뒷면',
          fitted: false,
        ),
        SizedBox(height: r.h(12)),
        _buildSleevelessPatternOption(
          title: '여성용 패턴 2',
          subtitle: '앞면 · 뒷면',
          fitted: true,
        ),
      ],
    );
  }

  Widget _buildSleevelessPatternOption({
    required String title,
    required String subtitle,
    required bool fitted,
  }) {
    final r = Responsive.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(r.w(12), r.h(14), r.w(12), r.h(12)),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(fontSize: r.sp(17), fontWeight: FontWeight.w900),
          ),
          SizedBox(height: r.h(4)),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: r.h(10)),
          Row(
            children: [
              Expanded(child: _buildNativeGarmentDiagram('앞면', fitted: fitted)),
              SizedBox(width: r.w(10)),
              Expanded(
                child: _buildNativeGarmentDiagram(
                  '뒷면',
                  fitted: fitted,
                  back: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNativeGarmentDiagram(
    String label, {
    required bool fitted,
    bool back = false,
  }) {
    final r = Responsive.of(context);
    return Column(
      children: [
        SizedBox(
          height: r.h(118),
          child: CustomPaint(
            painter: _SleevelessPatternPainter(fitted: fitted, back: back),
            child: const SizedBox.expand(),
          ),
        ),
        SizedBox(height: r.h(4)),
        Text(
          label,
          style: TextStyle(fontSize: r.sp(11), color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildRoundTeePatternLabel(String title, String description) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: r.h(18), horizontal: r.w(10)),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(15),
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: r.h(6)),
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(11),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoundTeeConstructionContent() {
    return _buildSewingAndFabricSummary(sleeveless: false);
  }

  Widget _buildSleevelessConstructionSummary() {
    return _buildSewingAndFabricSummary(sleeveless: true);
  }

  Widget _buildSewingAndFabricSummary({required bool sleeveless}) {
    final r = Responsive.of(context);
    final cards = sleeveless
        ? const [
            ('심리스 봉제', '봉제선 없이 원단을 접어 안쪽에서 본딩 처리해 피부 자극을 줄이고 깔끔하게 마감합니다.'),
            ('일반 봉제', '안정적인 봉제선으로 형태를 잡아주며 깔끔한 실루엣과 내구성을 갖춥니다.'),
          ]
        : const [('일반 봉제', '안정적인 봉제선으로 형태를 잡아주며 깔끔한 실루엣과 내구성을 갖춥니다.')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sleeveless)
          Wrap(
            spacing: r.w(10),
            runSpacing: r.h(10),
            children: const [
              _NativeDiagramCard(
                title: '심리스 봉제',
                painter: _SeamFinishPainter(seamless: true),
              ),
              _NativeDiagramCard(
                title: '일반 봉제',
                painter: _SeamFinishPainter(seamless: false),
              ),
            ],
          ),
        if (!sleeveless)
          const _NativeDiagramCard(
            title: '일반 봉제',
            painter: _SeamFinishPainter(seamless: false),
          ),
        SizedBox(height: r.h(10)),
        Wrap(
          spacing: r.w(10),
          runSpacing: r.h(10),
          children: cards
              .map(
                (card) => SizedBox(
                  width: sleeveless
                      ? (MediaQuery.sizeOf(context).width - r.w(50)) / 2
                      : double.infinity,
                  child: _buildInfoCard(card.$1, card.$2),
                ),
              )
              .toList(),
        ),
        SizedBox(height: r.h(18)),
        Text(
          '원단 무게 안내',
          style: TextStyle(fontSize: r.sp(18), fontWeight: FontWeight.w900),
        ),
        SizedBox(height: r.h(8)),
        Row(
          children: [
            Expanded(
              child: _buildFabricWeightCard(
                '80g · 경량 원단',
                '가볍고 산뜻한 착용감\n빠른 움직임과 여름철 운동에 적합합니다.',
                painter: const _FabricSwatchPainter(light: true),
              ),
            ),
            SizedBox(width: r.w(10)),
            Expanded(
              child: _buildFabricWeightCard(
                '90g · 밸런스 원단',
                '가벼움과 안정적인 형태감을 균형 있게 갖춰\n다양한 운동에 활용하기 좋습니다.',
                painter: const _FabricSwatchPainter(light: false),
              ),
            ),
          ],
        ),
        SizedBox(height: r.h(8)),
        Text(
          '※ 80g·90g은 가로 90cm × 세로 90cm(한 마) 기준의 원단 무게입니다.',
          style: TextStyle(
            fontSize: r.sp(11),
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildInfoCard(String title, String body) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF7FBFC),
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Text(
          body,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.55),
        ),
      ],
    ),
  );

  Widget _buildFabricWeightCard(
    String title,
    String body, {
    CustomPainter? painter,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF7FBFC),
      border: Border(left: BorderSide(color: AppColors.accent, width: 3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (painter != null)
          SizedBox(
            height: 58,
            width: double.infinity,
            child: CustomPaint(painter: painter),
          ),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text(
          body,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    ),
  );

  Widget _buildNativeMeasurementDiagram({required bool roundTee}) => SizedBox(
    height: 210,
    child: CustomPaint(
      painter: _SleevelessMeasurementPainter(roundTee: roundTee),
    ),
  );

  Widget _buildColorCodeSummary({required bool isRoundTee}) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '원하는 부위에 색상을 표시하고 HEX 색상코드를 함께 전달해 주세요.',
          style: TextStyle(
            fontSize: r.sp(13),
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
        SizedBox(height: r.h(12)),
        Row(
          children: [
            Expanded(
              child: _buildColorCodeChip(
                '메인 색상',
                isRoundTee ? '#141213' : '#DA762A',
                const Color(0xFF141213),
              ),
            ),
            SizedBox(width: r.w(10)),
            Expanded(
              child: _buildColorCodeChip('로고 색상', '#FFFFFF', Colors.white),
            ),
          ],
        ),
        SizedBox(height: r.h(12)),
        SizedBox(
          height: 210,
          child: CustomPaint(
            painter: _SleevelessColorChangePainter(roundTee: isRoundTee),
          ),
        ),
        SizedBox(height: r.h(10)),
        Text(
          '메인 색상과 로고 색상을 각각 표시하면 원하는 색상으로 정확하게 제작할 수 있습니다.',
          style: TextStyle(fontSize: r.sp(11), color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildColorCodeChip(String label, String code, Color color) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.border),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    code,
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

  Widget _buildSleevelessNativeSection({
    required String title,
    required String englishTitle,
    required String description,
    required Widget child,
  }) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(24), r.w(20), r.h(30)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSportswearSectionHeader(
            title,
            englishTitle,
            description: description,
          ),
          SizedBox(height: r.h(18)),
          child,
        ],
      ),
    );
  }

  Widget _buildSleevelessPatternGrid(List<String> assets) {
    final r = Responsive.of(context);
    return Column(
      children: [
        _buildSleevelessPatternGroup('A TYPE', assets.take(4).toList()),
        SizedBox(height: r.h(18)),
        _buildSleevelessPatternGroup('B TYPE', assets.skip(4).toList()),
      ],
    );
  }

  Widget _buildSleevelessPatternGroup(String label, List<String> assets) {
    final r = Responsive.of(context);
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Divider(color: AppColors.border)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: r.w(10)),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(16),
                  vertical: r.h(6),
                ),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: r.sp(11),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            const Expanded(child: Divider(color: AppColors.border)),
          ],
        ),
        SizedBox(height: r.h(10)),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: assets.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: r.w(8),
            mainAxisSpacing: r.h(8),
            childAspectRatio: 1.18,
          ),
          itemBuilder: (_, index) => _buildSportswearImage(assets[index]),
        ),
      ],
    );
  }

  Widget _buildSleevelessFinishCards() {
    return _buildSleevelessImageTextCards([
      (
        '심리스 봉제',
        '봉제선 자극을 줄이고 안쪽 본딩으로 깔끔하게 마감합니다.',
        'assets/images/nextr_sportswear_seamless_finish.png',
      ),
      (
        '일반 봉제',
        '안정적인 봉제선으로 형태를 잡고 내구성을 높입니다.',
        'assets/images/nextr_sportswear_standard_finish.png',
      ),
    ]);
  }

  Widget _buildSleevelessImageTextCards(List<(String, String, String)> items) {
    final r = Responsive.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = r.w(10);
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: r.h(12),
          children: items.map((item) {
            return SizedBox(
              width: width,
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FBFB),
                  border: Border(
                    left: BorderSide(color: AppColors.accent, width: 3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSportswearImage(item.$3, height: width * .72),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        r.w(10),
                        r.h(10),
                        r.w(10),
                        r.h(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: r.sp(14),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: r.h(6)),
                          Text(
                            item.$2,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: r.sp(11),
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildSleevelessColorGuide(ProductModel product) {
    final r = Responsive.of(context);
    final colors = product.colors.isEmpty
        ? const ['블랙', '화이트', '네이비', '원하는 색상 상담']
        : product.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(r.w(14)),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF7F8),
            border: Border.all(color: AppColors.accent.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '색상 변경 요청 방법\n변경을 원하는 부위에 색상을 표시하고, HEX 색상코드를 함께 작성해 보내주세요.\n모니터와 원단에 따라 실제 색상은 달라질 수 있습니다.',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(12),
              height: 1.6,
            ),
          ),
        ),
        SizedBox(height: r.h(14)),
        Wrap(
          spacing: r.w(8),
          runSpacing: r.h(8),
          children: colors
              .map(
                (color) => Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(12),
                    vertical: r.h(9),
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F8F8),
                    border: Border.all(
                      color: AppColors.accent.withValues(alpha: .35),
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    color,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildSleevelessCareGuide() {
    return _buildSleevelessBulletRows([
      '세제를 풀어 놓은 물에 담가 두지 마시고 찬물 세탁을 권장합니다.',
      '땀과 물에 젖었을 경우 즉시 세탁하십시오.',
      '세탁 시 지퍼나 단추를 잠근 상태에서 세탁하여 주세요.',
      '흰색 제품과 유색 제품은 반드시 구분하여 별도 세탁하십시오.',
      '색상이 있는 옷은 단독 세탁을 권장하며 표백제 사용을 피해주세요.',
      '탈수 후 뭉친 상태로 두지 말고 바로 건조해 주세요.',
      '열풍 건조는 제품 수축의 원인이 될 수 있으므로 피해주세요.',
    ]);
  }

  Widget _buildSleevelessSellerNotice() {
    return _buildSleevelessBulletRows([
      '상호: 넥스트알(NEXTR) · 대표자: 최혜원',
      '상품 준비 기간은 재고와 제작 사양에 따라 달라질 수 있습니다.',
      '배송비와 무료배송 기준은 쇼핑몰 결제 화면의 현재 정책을 적용합니다.',
      '상품 수령 후 7일 이내, 상품 훼손·사용 전 교환·반품을 신청해 주세요.',
      '제작 상품은 상담 및 제작 진행 후 단순 변심에 의한 취소가 제한될 수 있습니다.',
      '색상은 화면 설정과 원단 생산 시기에 따라 실제와 다르게 보일 수 있습니다.',
    ]);
  }

  Widget _buildSleevelessCustomerCenter() {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.all(r.w(16)),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFA),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'NEXTR 고객센터',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(16),
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: r.h(10)),
          Text(
            '상품·단체주문·색상 변경 상담',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(12),
            ),
          ),
          SizedBox(height: r.h(6)),
          Text(
            '평일 10:00–17:00 · 점심 12:00–13:00',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(12),
            ),
          ),
          SizedBox(height: r.h(6)),
          Text(
            '채널톡 또는 상품 상세의 상담 버튼을 이용해 주세요.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(12),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSleevelessBulletRows(List<String> rows) {
    final r = Responsive.of(context);
    return Column(
      children: rows
          .asMap()
          .entries
          .map(
            (entry) => Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: r.h(11)),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (entry.key + 1).toString().padLeft(2, '0'),
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: r.sp(12),
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  // ignore: unused_element
  /// 기존 관리자 고정 이미지 미리보기와의 호환을 위해 남겨둔 레거시 렌더러입니다.
  /// 원본 이미지의 문구·사진·도식은 변경하지 않고 반응형 폭만 조정합니다.
  // ignore: unused_element
  Widget _buildStructuredNineSectionDetail() {
    final r = Responsive.of(context);
    const sectionKeys = <String>[
      'pattern_guide',
      'custom_process',
      'fabric_guide',
      'quick_spec_guide',
      'color_guide',
      'size_guide',
      'washing_guide',
      'seller_notice',
      'customer_center',
    ];
    final sections = <Map<String, dynamic>>[
      for (var i = 0; i < sectionKeys.length; i++)
        {
          'key': sectionKeys[i],
          'asset': _fixedSingletDetailAssets[i],
          'images': _sectionImages[sectionKeys[i]],
        },
    ];
    // 영상 레퍼런스의 롱폼 순서는 유지하되, 이번 요청에서는 색상 안내를
    // 상세 본문에서 제외합니다. 다른 상품별 패널 데이터는 그대로 보존합니다.
    sections.removeWhere((section) => section['key'] == 'color_guide');
    if (_sectionCatalogConfigured) {
      sections.removeWhere(
        (section) =>
            _sectionOrder.contains(section['key']) &&
            !_activeSectionKeys.contains(section['key']),
      );
      sections.sort((a, b) {
        final ai = _sectionOrder.indexOf(a['key'] as String);
        final bi = _sectionOrder.indexOf(b['key'] as String);
        return (ai < 0 ? 999 : ai).compareTo(bi < 0 ? 999 : bi);
      });
    }
    // 관리자 카탈로그의 저장 순서와 관계없이 상품 상세의 고정 순서는
    // 싱글렛 패턴 → 봉제 마감 → 원단 무게로 유지합니다.
    const fixedIntroOrder = <String>[
      'pattern_guide',
      'custom_process',
      'fabric_guide',
    ];
    final fixedIntroSections = <Map<String, dynamic>>[];
    sections.removeWhere((section) {
      final key = section['key'] as String;
      if (!fixedIntroOrder.contains(key)) return false;
      fixedIntroSections.add(section);
      return true;
    });
    fixedIntroSections.sort(
      (a, b) => fixedIntroOrder
          .indexOf(a['key'] as String)
          .compareTo(fixedIntroOrder.indexOf(b['key'] as String)),
    );
    final insertAt = sections.isEmpty
        ? 0
        : sections.indexWhere(
            (section) => section['key'] == 'quick_spec_guide',
          );
    sections.insertAll(
      insertAt < 0 ? sections.length : insertAt,
      fixedIntroSections,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = constraints.maxWidth >= 980
            ? 980.0
            : constraints.maxWidth;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: contentWidth),
            child: Padding(
              padding: EdgeInsets.only(top: r.h(8), bottom: r.h(8)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < sections.length; i++)
                    Builder(
                      builder: (context) {
                        final sectionKey = sections[i]['key'] as String;
                        final anchor = _pcDetailSectionKeys.putIfAbsent(
                          sectionKey,
                          GlobalKey.new,
                        );
                        return KeyedSubtree(
                          key: anchor,
                          child: RepaintBoundary(
                            key: ValueKey('fixed-detail-section-$i'),
                            child: Semantics(
                              container: true,
                              label: '상품 상세 섹션 ${i + 1}',
                              child: Container(
                                color: Colors.white,
                                margin: EdgeInsets.only(bottom: r.h(8)),
                                child: _buildManagedDetailSection(
                                  sections[i],
                                  r,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildManagedDetailSection(
    Map<String, dynamic> section,
    Responsive r,
  ) {
    final key = section['key'] as String;
    final managedImages = (section['images'] as List<String>?) ?? const [];
    final sources = managedImages.isNotEmpty
        ? managedImages
        : <String>[section['asset'] as String];
    final description = _productSectionDescriptions[key]?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (description.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(14), r.w(16), r.h(10)),
            child: Text(
              description,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(15),
                height: 1.65,
              ),
            ),
          ),
        for (final source in sources)
          source.startsWith('http')
              ? NetImage(source, width: double.infinity, fit: BoxFit.fitWidth)
              : Image.asset(
                  source,
                  width: double.infinity,
                  fit: BoxFit.fitWidth,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
      ],
    );
  }

  /// 참고 시안처럼 대표 이미지부터 구매 정보, 디테일, 사이즈, 정책까지
  /// 한 흐름으로 읽히는 전체 상세페이지 템플릿입니다.
  // ignore: unused_element
  Widget _buildFullEditorialDetailLayout(
    BuildContext context,
    ProductModel product,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    final width = MediaQuery.of(context).size.width;
    final maxWidth = width >= 1200
        ? 980.0
        : width >= 600
        ? 820.0
        : width;

    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            CustomScrollView(
              controller: _scrollCtrl,
              cacheExtent: 900,
              slivers: [
                _buildSliverAppBarOnly(product),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _ToptenTabBarDelegate(_buildToptenTabBar()),
                ),
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildImageSlider(product),
                          _buildThumbnailBar(product),
                          KeyedSubtree(child: _buildBasicInfo(product)),
                          // 모든 상품은 제목 고정·관리자 업로드형 롱폼으로 표시합니다.
                          _buildFreshLongformDetail(product, isAdmin),
                          SizedBox(
                            height: r.isMobile
                                ? 124.0 +
                                      MediaQuery.viewPaddingOf(context).bottom
                                : r.h(112),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomBar(product),
            ),
            if (r.isMobile)
              Positioned(
                right: r.contentGutter,
                bottom: 92.0 + MediaQuery.viewPaddingOf(context).bottom,
                child: _buildMobileQuickJumpButton(),
              ),
          ],
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildEditorialHeroGallery(ProductModel product) {
    final r = Responsive.of(context);
    final images = _mainImages.isNotEmpty ? _mainImages : product.images;
    if (images.isEmpty) return _imagePlaceholder();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < images.length; i++)
          GestureDetector(
            onTap: () => _showLightbox(product, i),
            child: Container(
              color: Colors.white,
              margin: EdgeInsets.only(
                bottom: i == images.length - 1 ? 0 : r.h(2),
              ),
              child: AspectRatio(
                aspectRatio: i == 0 ? 0.82 : 1,
                child: NetImage(
                  images[i],
                  fit: BoxFit.contain,
                  width: double.infinity,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 모든 상품에 동일한 화이트 상세 프레임과 텍스트 위계를 적용합니다.
  /// 상품별 섹션 내용과 이미지는 기존 데이터를 그대로 사용합니다.
  // ignore: unused_element
  Widget _buildUniversalDetailLayout(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    return Container(
      color: const Color(0xFFF8F8F6),
      padding: EdgeInsets.only(top: r.h(12), bottom: r.h(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(18), r.h(22), r.w(18), r.h(18)),
            child: _buildUniversalDetailIntro(product, r),
          ),
          _buildEditorialProductDetail(product, isAdmin),
        ],
      ),
    );
  }

  Widget _buildUniversalDetailIntro(ProductModel product, Responsive r) {
    final category = product.middleCategory.trim().isNotEmpty
        ? product.middleCategory.trim()
        : product.category.trim().isNotEmpty
        ? product.category.trim()
        : 'PRODUCT';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PRODUCT DETAIL  /  ${category.toUpperCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.accent,
            fontSize: r.sp(10),
            fontWeight: FontWeight.w900,
            letterSpacing: 1.55,
          ),
        ),
        SizedBox(height: r.h(9)),
        Text(
          '상품 상세 안내',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: r.sp(24),
            fontWeight: FontWeight.w900,
            height: 1.15,
            letterSpacing: -0.75,
          ),
        ),
        SizedBox(height: r.h(8)),
        Text(
          '디자인과 소재, 사이즈 및 구매 전 안내사항을 순서대로 확인해 보세요.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: r.sp(13),
            height: 1.6,
            letterSpacing: -0.1,
          ),
        ),
      ],
    );
  }

  // ignore: unused_element
  Widget _buildFixedSingletSectionShell({
    required String eyebrow,
    required String title,
    required Widget child,
  }) {
    final r = Responsive.of(context);
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(32), r.w(20), r.h(34)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: r.h(24)),
          Text(
            eyebrow,
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(11),
              fontWeight: FontWeight.w900,
              letterSpacing: 2.2,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(24),
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
            ),
          ),
          SizedBox(height: r.h(22)),
          child,
          SizedBox(height: r.h(12)),
          const Divider(height: 1, color: AppColors.border),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildFixedSingletSizeData(ProductModel product) {
    final r = Responsive.of(context);
    return _buildFixedSingletSectionShell(
      eyebrow: 'SIZE GUIDE',
      title: '상품별 판매 사이즈',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '첨부된 사이즈 측정표는 신체 치수 기준입니다. 아래 표에서 상품별 판매 사이즈를 확인해 주세요.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(12),
              height: 1.6,
            ),
          ),
          SizedBox(height: r.h(18)),
          FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: r.w(720),
              child: _buildSection6SizeChart(product, false),
            ),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildFixedSingletWashingData() {
    return _buildFixedSingletSectionShell(
      eyebrow: 'CARE GUIDE',
      title: '세탁 및 관리 안내',
      child: Column(
        children: _washingTips
            .asMap()
            .entries
            .map(
              (entry) => _buildFixedSingletInfoRow(
                label: (entry.key + 1).toString().padLeft(2, '0'),
                value: entry.value,
              ),
            )
            .toList(),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildFixedSingletInfoRow({
    required String label,
    required String value,
  }) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: r.h(10)),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: r.w(86),
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(12),
                height: 1.5,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: r.sp(12),
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildFixedSingletShippingNotice(ProductModel product) {
    final r = Responsive.of(context);
    final isGroup = _isGroupOrderProduct(product);
    final preparation = isGroup
        ? '주문 확정 후 제작·검수, 14~21일 소요'
        : '재고에 따라 2일에서 7일 소요';
    final shipping = product.isFreeShipping
        ? '무료배송'
        : '${_fmt(AppConstants.standardShippingFee)}원 (${_fmt(AppConstants.freeShippingThreshold)}원 이상 구매 시 무료)';
    final returnPeriod = isGroup
        ? '단체 맞춤제작은 단순 변심·사이즈 변경·개인 사유로 교환·반품 불가'
        : '상품 수령 후 7일 이내, 상품 훼손·사용 전 신청';
    final groups = [
      (
        '판매처 정보',
        <(String, String)>[
          ('상호', AppConstants.companyName),
          ('대표자', AppConstants.ceoName),
          ('사업자등록번호', AppConstants.businessRegNumber),
          ('통신판매업 신고번호', AppConstants.ecommerceRegNumber),
          ('사업장 주소', AppConstants.companyAddress),
          ('고객센터', AppConstants.customerServicePhone),
          ('이메일', AppConstants.customerServiceEmail),
        ],
      ),
      (
        '배송 안내',
        <(String, String)>[
          ('상품 준비', preparation),
          ('배송비', shipping),
          ('배송 지연', '주문량·연휴·재고 상황에 따라 출고가 지연되거나 품절될 수 있습니다.'),
          ('도서·산간', '지역에 따라 추가 운임이 발생할 수 있습니다.'),
        ],
      ),
      (
        '교환·환불·반품 안내',
        <(String, String)>[
          ('신청 기간', returnPeriod),
          ('반품 주소', '${AppConstants.companyAddress} (접수 전 고객센터 확인)'),
          (
            '왕복 배송비',
            '${_fmt(AppConstants.standardShippingFee * 2)}원 (단순 변심 기준)',
          ),
          ('포장 방법', '상품과 구성품을 훼손 없이 원래 포장 상태에 가깝게 재포장해 주세요.'),
          ('주의사항', '사용 흔적, 세탁, 오염, 구성품 누락 시 제한될 수 있습니다.'),
        ],
      ),
      (
        '고객센터',
        <(String, String)>[
          ('전화', AppConstants.customerServicePhone),
          ('상담시간', AppConstants.customerServiceHours),
          ('이메일', AppConstants.customerServiceEmail),
        ],
      ),
    ];
    return _buildFixedSingletSectionShell(
      eyebrow: 'NOTICE',
      title: '판매처 및 이용 안내',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 680 ? 2 : 1;
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: groups.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: r.w(42),
              mainAxisSpacing: r.h(24),
              mainAxisExtent: r.h(300),
            ),
            itemBuilder: (_, index) {
              final group = groups[index];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    group.$1,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: r.sp(17),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(height: r.h(8)),
                  ...group.$2.map(
                    (row) =>
                        _buildFixedSingletInfoRow(label: row.$1, value: row.$2),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  // ignore: unused_element
  Widget _buildEditorialLead(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final copy = _generalEditorialCopy(product);
    final profile = _categoryProfile(product);
    final description = product.localizedDescription(_lang).trim();
    return Container(
      color: const Color(0xFFF8F8F6),
      padding: EdgeInsets.fromLTRB(r.w(24), r.h(46), r.w(24), r.h(48)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isAdmin)
            Text(
              '00 / ${profile.sectionLabel}',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: r.sp(10),
                fontWeight: FontWeight.w900,
                letterSpacing: 1.3,
              ),
            ),
          SizedBox(height: r.h(14)),
          Text(
            copy.headline,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(30),
              fontWeight: FontWeight.w900,
              height: 1.03,
              letterSpacing: -1.1,
            ),
          ),
          SizedBox(height: r.h(18)),
          Text(
            description.isNotEmpty ? description : profile.leadCopy,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(14),
              height: 1.75,
            ),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildEditorialSizeSection(ProductModel product, bool isAdmin) {
    if (!isAdmin) {
      return _buildSportswearSizeSection(product);
    }
    final r = Responsive.of(context);
    final profile = _categoryProfile(product);
    return Container(
      color: const Color(0xFFF8F8F6),
      padding: EdgeInsets.fromLTRB(r.w(24), r.h(42), r.w(24), r.h(48)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isAdmin)
            Text(
              '06 / SIZE CONSIDERED',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: r.sp(10),
                fontWeight: FontWeight.w900,
                letterSpacing: 1.3,
              ),
            ),
          SizedBox(height: r.h(12)),
          Text(
            profile.sizeHeadline,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(25),
              fontWeight: FontWeight.w900,
              height: 1.08,
              letterSpacing: -0.9,
            ),
          ),
          SizedBox(height: r.h(12)),
          Text(
            profile.sizeAdvice,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(13),
              height: 1.65,
            ),
          ),
          SizedBox(height: r.h(22)),
          _buildSection6SizeChart(product, isAdmin),
        ],
      ),
    );
  }

  Widget _buildSportswearSizeSection(ProductModel product) {
    final r = Responsive.of(context);
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(40), r.w(20), r.h(42)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSportswearSectionHeader(
            '사이즈 측정표',
            'SIZE GUIDE',
            description: '줄자를 옷이 아닌 몸에 한 바퀴 둘러 측정해 주세요.',
          ),
          SizedBox(height: r.h(20)),
          _buildSportswearMeasurementGuide(),
          SizedBox(height: r.h(28)),
          _buildSection6SizeChart(product, false),
        ],
      ),
    );
  }

  Widget _buildSportswearMeasurementGuide() {
    final r = Responsive.of(context);
    const measurements = [
      ('01', '가슴둘레', '가슴의 가장 넓은 부분을 수평으로 한 바퀴 측정'),
      ('02', '허리둘레', '허리의 가장 잘록한 부분을 편안하게 한 바퀴 측정'),
      ('03', '엉덩이둘레', '엉덩이의 가장 넓은 부분을 수평으로 한 바퀴 측정'),
      ('04', '키', '신발을 벗고 똑바로 서서 머리끝부터 발바닥까지 측정'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '신체 둘레 측정 안내',
          style: TextStyle(
            fontSize: r.sp(20),
            fontWeight: FontWeight.w900,
            color: AppColors.textPrimary,
          ),
        ),
        SizedBox(height: r.h(6)),
        Text(
          '줄자를 옷이 아닌 몸에 한 바퀴 둘러 측정해 주세요.',
          style: TextStyle(
            fontSize: r.sp(12),
            color: AppColors.textSecondary,
            height: 1.55,
          ),
        ),
        SizedBox(height: r.h(17)),
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = r.w(14);
            final width = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: r.h(17),
              children: measurements
                  .map(
                    (item) => SizedBox(
                      width: width,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1,
                            style: TextStyle(
                              fontSize: r.sp(11),
                              fontWeight: FontWeight.w900,
                              color: AppColors.accent,
                            ),
                          ),
                          SizedBox(width: r.w(9)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.$2,
                                  style: TextStyle(
                                    fontSize: r.sp(14),
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                SizedBox(height: r.h(4)),
                                Text(
                                  item.$3,
                                  style: TextStyle(
                                    fontSize: r.sp(11),
                                    color: AppColors.textSecondary,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        SizedBox(height: r.h(18)),
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(r.w(12), r.h(12), r.w(12), r.h(12)),
          decoration: const BoxDecoration(
            color: Color(0xFFF4FBFC),
            border: Border(left: BorderSide(color: AppColors.accent, width: 3)),
          ),
          child: Text(
            '도해의 고리는 줄자를 신체에 한 바퀴 둘러 재는 위치를 나타냅니다. 표의 수치는 신체 둘레이며, 옷의 단면·총장 실측값이 아닙니다.',
            style: TextStyle(
              fontSize: r.sp(11),
              color: AppColors.textSecondary,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
  }

  // ── 모바일 상세 (<600px) — 기존 레이아웃 보관본 ──
  // ignore: unused_element
  Widget _buildMobileDetailLayout(
    BuildContext context,
    ProductModel product,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            CustomScrollView(
              controller: _scrollCtrl,
              cacheExtent: 600,
              slivers: [
                _buildSliverAppBarOnly(product),
                SliverToBoxAdapter(child: _buildImageSlider(product)),
                SliverToBoxAdapter(child: _buildThumbnailBar(product)),
                SliverToBoxAdapter(
                  child: KeyedSubtree(
                    key: _keyDesign,
                    child: _buildBasicInfo(product),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(
                        height: 1,
                        color: AppColors.border,
                        thickness: 1,
                      ),
                      _buildToptenBrandSection(product),
                      const Divider(
                        height: 1,
                        color: AppColors.border,
                        thickness: 1,
                      ),
                    ],
                  ),
                ),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _ToptenTabBarDelegate(_buildToptenTabBar()),
                ),
                SliverToBoxAdapter(
                  child: _buildMobileDesignImageBanner(product),
                ),
                SliverToBoxAdapter(
                  child: KeyedSubtree(
                    key: _keyInfo,
                    child: _buildToptenInfoSection(product),
                  ),
                ),
                SliverToBoxAdapter(
                  child: RepaintBoundary(
                    child: _buildEditorialProductDetail(product, isAdmin),
                  ),
                ),
                SliverToBoxAdapter(child: _buildAiImageNoticeBanner()),
                SliverToBoxAdapter(
                  child: RepaintBoundary(
                    key: _keySize,
                    child: _buildSection6SizeChart(product, isAdmin),
                  ),
                ),
                SliverToBoxAdapter(
                  child: KeyedSubtree(
                    key: _keyWashing,
                    child: _buildWashingTipSection(product),
                  ),
                ),
                SliverToBoxAdapter(
                  child: RepaintBoundary(
                    key: _keyReview,
                    child: _buildReviewSection(product),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildSameDesignColorRecommendations(product),
                ),
                SliverToBoxAdapter(child: SizedBox(height: r.h(120))),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomBar(product),
            ),
          ],
        ),
      ),
    );
  }

  // ── 태블릿 상세 (600~899px) — 기존 레이아웃 보관본 ──
  // ignore: unused_element
  Widget _buildTabletDetailLayout(
    BuildContext context,
    ProductModel product,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            CustomScrollView(
              controller: _scrollCtrl,
              cacheExtent: 600,
              slivers: [
                _buildSliverAppBarOnly(product),
                // 콘텐츠 영역 maxWidth 720 중앙 정렬
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Container(
                        color: Colors.white,
                        child: Column(
                          children: [
                            _buildImageSlider(product),
                            _buildThumbnailBar(product),
                            KeyedSubtree(
                              key: _keyDesign,
                              child: _buildBasicInfo(product),
                            ),
                            // 태블릿에서는 상품 정보 바로 아래에 구매 액션을 표시합니다.
                            _buildBottomBar(product),
                            _buildSameDesignColorRecommendations(product),
                            const Divider(
                              height: 1,
                              color: AppColors.border,
                              thickness: 1,
                            ),
                            _buildToptenBrandSection(product),
                            const Divider(
                              height: 1,
                              color: AppColors.border,
                              thickness: 1,
                            ),
                            _buildMobileDesignImageBanner(product),
                            KeyedSubtree(
                              key: _keyInfo,
                              child: _buildToptenInfoSection(product),
                            ),
                            RepaintBoundary(
                              child: _buildEditorialProductDetail(
                                product,
                                isAdmin,
                              ),
                            ),
                            _buildAiImageNoticeBanner(),
                            RepaintBoundary(
                              key: _keySize,
                              child: _buildSection6SizeChart(product, isAdmin),
                            ),
                            KeyedSubtree(
                              key: _keyWashing,
                              child: _buildWashingTipSection(product),
                            ),
                            RepaintBoundary(
                              key: _keyReview,
                              child: _buildReviewSection(product),
                            ),
                            SizedBox(height: r.h(120)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── PC 상세 (≥900px) — 기존 레이아웃 보관본 ──
  // ignore: unused_element
  Widget _buildPcDetailLayout(
    BuildContext context,
    ProductModel product,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    final screenW = MediaQuery.of(context).size.width;
    final screenH = MediaQuery.of(context).size.height;
    // 전체 최대 1280, 좌우 나눔: 이미지 45% / 정보 55%
    final contentW = screenW.clamp(900.0, 1280.0);
    final imgColW = contentW * 0.45;
    final infoColW = contentW * 0.55;

    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            // ── 상단 앱바 (전체 너비) ──
            Material(
              color: Colors.white,
              elevation: 0.5,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      // 뒤로가기
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        onPressed: () => goBackOrHome(context),
                      ),
                      // 홈
                      _appBarIconBtn(
                        icon: Icons.home_outlined,
                        onTap: () => Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const MainScreen(initialIndex: 0),
                          ),
                          (r) => false,
                        ),
                      ),
                      _appBarIconBtn(
                        icon: Icons.search_rounded,
                        onTap: () => Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const MainScreen(initialIndex: 1),
                          ),
                          (r) => false,
                        ),
                      ),
                      _appBarIconBtn(
                        icon: Icons.shopping_bag_outlined,
                        onTap: () => Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const MainScreen(initialIndex: 2),
                          ),
                          (r) => false,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // ── 본문: 2컬럼 ──
            Expanded(
              child: Center(
                child: SizedBox(
                  width: contentW,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── 좌: 이미지 슬라이더 (스크롤해도 고정) ──
                      SizedBox(
                        width: imgColW,
                        height: screenH - 56,
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              _buildImageSlider(product),
                              _buildThumbnailBar(product),
                              KeyedSubtree(
                                key: _keyDesign,
                                child: _buildBasicInfo(product),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // 세로 구분선
                      Container(width: 1, color: AppColors.border),
                      // ── 우: 상품 정보 + 스크롤 ──
                      SizedBox(
                        width: infoColW - 1,
                        height: screenH - 56,
                        child: Stack(
                          children: [
                            CustomScrollView(
                              controller: _scrollCtrl,
                              cacheExtent: 600,
                              slivers: [
                                SliverToBoxAdapter(
                                  child: Container(
                                    color: Colors.white,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // 기본 정보
                                        // PC에서는 상품 정보 패널 바로 아래에 표시합니다.
                                        _buildBottomBar(product),
                                        _buildSameDesignColorRecommendations(
                                          product,
                                        ),
                                        const Divider(
                                          height: 1,
                                          color: AppColors.border,
                                          thickness: 1,
                                        ),
                                        _buildToptenBrandSection(product),
                                        const Divider(
                                          height: 1,
                                          color: AppColors.border,
                                          thickness: 1,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                // 탭바 sticky
                                SliverPersistentHeader(
                                  pinned: true,
                                  delegate: _ToptenTabBarDelegate(
                                    _buildToptenTabBar(),
                                  ),
                                ),
                                SliverToBoxAdapter(
                                  child: Container(
                                    color: Colors.white,
                                    child: Column(
                                      children: [
                                        _buildMobileDesignImageBanner(product),
                                        KeyedSubtree(
                                          key: _keyInfo,
                                          child: _buildToptenInfoSection(
                                            product,
                                          ),
                                        ),
                                        RepaintBoundary(
                                          child: _buildEditorialProductDetail(
                                            product,
                                            isAdmin,
                                          ),
                                        ),
                                        _buildAiImageNoticeBanner(),
                                        RepaintBoundary(
                                          key: _keySize,
                                          child: _buildSection6SizeChart(
                                            product,
                                            isAdmin,
                                          ),
                                        ),
                                        KeyedSubtree(
                                          key: _keyWashing,
                                          child: _buildWashingTipSection(
                                            product,
                                          ),
                                        ),
                                        RepaintBoundary(
                                          key: _keyReview,
                                          child: _buildReviewSection(product),
                                        ),
                                        SizedBox(height: r.h(120)),
                                      ],
                                    ),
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════
  // SLIVER HEADER (이미지 + 패럴랙스)
  // ═══════════════════════════════════════
  // ── 탑텐 스타일: 상단 앱바 (투명 → 스크롤 시 흰색) ──
  Widget _buildSliverAppBarOnly(ProductModel product) {
    final r = Responsive.of(context);
    return SliverAppBar(
      pinned: true,
      backgroundColor: AppColors.background,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      shadowColor: Colors.black.withValues(alpha: 0.1),
      leading: Container(
        margin: EdgeInsets.all(r.w(8)),
        decoration: const BoxDecoration(
          color: AppColors.surfaceGray,
          shape: BoxShape.circle,
        ),
        child: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_rounded,
            color: AppColors.primary,
            size: 18,
          ),
          onPressed: () => goBackOrHome(context),
          padding: EdgeInsets.zero,
        ),
      ),
      actions: [
        // 홈 버튼 (탑텐 스타일)
        _appBarIconBtn(
          icon: Icons.home_outlined,
          onTap: () => Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => const MainScreen(initialIndex: 0),
            ),
            (route) => false,
          ),
        ),
        // 검색 버튼
        _appBarIconBtn(
          icon: Icons.search_rounded,
          onTap: () => Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => const MainScreen(initialIndex: 1),
            ),
            (route) => false,
          ),
        ),
        // 장바구니 버튼
        _appBarIconBtn(
          icon: Icons.shopping_bag_outlined,
          onTap: () => Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => const MainScreen(initialIndex: 2),
            ),
            (route) => false,
          ),
          margin: EdgeInsets.only(right: r.w(8), top: r.h(8), bottom: r.h(8)),
        ),
      ],
    );
  }

  // 앱바 원형 아이콘 버튼 헬퍼
  Widget _appBarIconBtn({
    required IconData icon,
    required VoidCallback onTap,
    EdgeInsetsGeometry? margin,
  }) {
    final r = Responsive.of(context);
    return Container(
      margin:
          margin ?? EdgeInsets.only(right: r.w(2), top: r.h(8), bottom: r.h(8)),
      decoration: const BoxDecoration(
        color: AppColors.surfaceGray,
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: Icon(icon, color: AppColors.primary, size: 20),
        onPressed: onTap,
        padding: EdgeInsets.zero,
      ),
    );
  }

  // ── 이미지 슬라이더 (탑텐 스타일: 전체화면형, 하단 바 인디케이터) ──
  // ignore: unused_element
  Widget _buildImageSlider(ProductModel product) {
    // _mainImages: Firestore fresh 로드 후 갱신된 메인 이미지 (배포 후에도 유지)
    final imgs = _mainImages.isNotEmpty ? _mainImages : product.images;
    final imgCount = imgs.isNotEmpty ? imgs.length : 1;

    // LayoutBuilder로 실제 부모 너비 기준 → PC/태블릿/모바일 모두 자동 대응
    return LayoutBuilder(
      builder: (_, constraints) {
        final r = Responsive.of(context);

        final w = constraints.maxWidth;
        final imgH = r.isMobile
            ? (w * (5 / 4)).clamp(320.0, 520.0).toDouble()
            : w * (5 / 4); // 4:5 비율 고정, 모바일은 과도한 세로 길이 제한

        return Container(
          width: w,
          height: imgH,
          color: Colors.white,
          child: Stack(
            children: [
              // 메인 PageView
              PageView.builder(
                controller: _pageCtrl,
                itemCount: imgCount,
                onPageChanged: (i) => setState(() => _mainImageIndex = i),
                itemBuilder: (_, i) {
                  final url = imgs.isNotEmpty ? imgs[i] : '';
                  return GestureDetector(
                    onTap: () => _showLightbox(product, i),
                    child: url.isNotEmpty
                        ? NetImage(
                            url,
                            fit: BoxFit.contain,
                            width: w,
                            height: imgH,
                          )
                        : _imagePlaceholder(),
                  );
                },
              ),
              // ── 탑텐 스타일: 하단 가득 채운 얇은 바 인디케이터 ──
              if (imgCount > 1)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Row(
                    children: List.generate(imgCount, (i) {
                      return Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          height: _mainImageIndex == i ? 3.0 : 2.0,
                          margin: EdgeInsets.only(
                            right: i < imgCount - 1 ? 2 : 0,
                          ),
                          decoration: BoxDecoration(
                            color: _mainImageIndex == i
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              // ── 탑텐 스타일: 우하단 이미지 카운터 (작고 심플) ──
              Positioned(
                bottom: 12,
                right: 14,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(10),
                    vertical: r.h(4),
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_mainImageIndex + 1} / $imgCount',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: r.sp(11),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              // ── 좌상단 AI 생성 고지 텍스트 ──
              Positioned(
                top: 12,
                left: 14,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(9),
                    vertical: r.h(6),
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.loc.t(
                          '디자인_이미지를_제외한_상품_사진은_AI_생성_이미지입니다',
                          '※ 디자인 이미지를 제외한 상품 사진은 AI 생성 이미지입니다',
                        ),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: r.sp(10),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
                        ),
                      ),
                      SizedBox(height: r.h(3)),
                      Text(
                        context.loc.t(
                          '디자인_이미지를_반드시_확인해주세요_확인_필수',
                          '▶ 디자인 이미지를 반드시 확인해주세요 [확인 필수]',
                        ),
                        style: TextStyle(
                          color: const Color(0xFFFFD966),
                          fontSize: r.sp(10),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ], // end Stack children
          ), // end Stack
        ); // end Container return
      }, // LayoutBuilder builder
    );
  }

  Widget _imagePlaceholder() => Container(
    color: AppColors.border,
    child: const Center(
      child: Icon(Icons.image_outlined, size: 80, color: AppColors.border),
    ),
  );

  // ══ 상품 공유 ══
  void _shareProduct(ProductModel product) {
    final r = Responsive.of(context);

    final productUrl = 'https://nextr.co.kr/#/product/${product.id}';
    final price = product.price > 0
        ? '₩${product.price.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}원'
        : '';
    final text =
        '''[NEXTR] ${product.name}
$price
$productUrl

NEXTR에서 최고의 스포츠웨어를 만나보세요!''';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: EdgeInsets.fromLTRB(r.w(20), r.h(16), r.w(20), r.h(32)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: r.h(16)),
            Text(
              context.loc.t('공유하기', '공유하기'),
              style: TextStyle(fontSize: r.sp(17), fontWeight: FontWeight.w800),
            ),
            SizedBox(height: r.h(20)),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // 링크 복사
                _shareOption(
                  icon: Icons.link_rounded,
                  color: AppColors.accent,
                  label: context.loc.t('링크_복사', '링크 복사'),
                  onTap: () {
                    Navigator.pop(context);
                    Clipboard.setData(ClipboardData(text: productUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.loc.t('링크가 복사되었습니다', '링크가 복사되었습니다 ✓'),
                        ),
                        backgroundColor: const Color(0xFF4CAF50),
                      ),
                    );
                  },
                ),
                // 카카오톡 공유 (URL scheme)
                _shareOption(
                  icon: Icons.chat_bubble_rounded,
                  color: const Color(0xFFFFE812),
                  iconColor: const Color(0xFF3A1D1D),
                  label: context.loc.t('카카오톡', '카카오톡'),
                  onTap: () async {
                    Navigator.pop(context);
                    await _shareViaKakao(product, productUrl);
                  },
                ),
                // 기타 공유
                _shareOption(
                  icon: Icons.share_rounded,
                  color: AppColors.primary,
                  label: context.loc.t('기타_공유', '기타 공유'),
                  onTap: () {
                    Navigator.pop(context);
                    SharePlus.instance.share(
                      ShareParams(text: text, subject: product.name),
                    );
                  },
                ),
                // 쇼핑몰 내부 채팅 상담
                _shareOption(
                  icon: Icons.support_agent_rounded,
                  color: AppColors.primary,
                  label: context.loc.t('판매자_문의', '판매자에게 문의하기'),
                  outlined: true,
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChatScreen()),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _shareOption({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
    Color? iconColor,
    bool outlined = false,
  }) {
    final r = Responsive.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: outlined ? Colors.white : color,
              shape: BoxShape.circle,
              border: outlined
                  ? Border.all(color: AppColors.border, width: 0.8)
                  : null,
            ),
            child: Icon(
              icon,
              color: iconColor ?? (outlined ? color : Colors.white),
              size: 24,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            label,
            style: TextStyle(
              fontSize: r.sp(11),
              fontWeight: FontWeight.w400,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _shareViaKakao(ProductModel product, String url) async {
    // ignore: unused_local_variable
    final r = Responsive.of(context);
    // 카카오톡 앱 링크로 공유 (웹 폴백 포함)
    final kakaoShareUrl = Uri.parse(
      'kakaolink://send?url=${Uri.encodeComponent(url)}&text=${Uri.encodeComponent(product.name)}',
    );
    final webFallbackUrl = Uri.parse(
      'https://story.kakao.com/share?url=${Uri.encodeComponent(url)}',
    );

    if (await canLaunchUrl(kakaoShareUrl)) {
      await launchUrl(kakaoShareUrl);
    } else {
      // 웹 브라우저 폴백 또는 일반 공유
      if (await canLaunchUrl(webFallbackUrl)) {
        await launchUrl(webFallbackUrl, mode: LaunchMode.externalApplication);
      } else {
        // 최후 폴백: 클립보드에 복사
        await Clipboard.setData(ClipboardData(text: url));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.loc.t(
                  '링크가 복사되었습니다 카카오톡에 직접 붙여넣기해 주세요',
                  '링크가 복사되었습니다 (카카오톡에 직접 붙여넣기해 주세요) ✓',
                ),
              ),
            ),
          );
        }
      }
    }
  }

  /// 상품 상세페이지에서 쇼핑몰 내부 채팅 상담을 시작합니다.
  /// 상품 정보는 첫 메시지로 자동 전달되어 판매자가 바로 상담을 이어갈 수 있습니다.
  Future<void> _openInternalProductChat(
    ProductModel product, {
    int? quantity,
  }) async {
    final productType = product.middleCategory.isNotEmpty
        ? product.middleCategory
        : product.category;
    final productCode = product.productCode.isEmpty ? '-' : product.productCode;
    final initialMessage = [
      '단체주문 상담을 요청합니다.',
      '상품명: ${product.name}',
      '상품번호: $productCode',
      '상품 ID: ${product.id}',
      '상품 유형: $productType',
      if (quantity != null) '상담 수량: $quantity장',
      '',
      '수량, 팀명, 로고 파일, 제작 일정 등을 상담하고 싶습니다.',
    ].join('\n');

    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(initialMessage: initialMessage),
      ),
    );
  }

  /// 상품 상세에서 쇼핑몰 내부 단체주문서를 엽니다.
  Future<void> _openGroupOrderForm(ProductModel product) async {
    final quantity = await _selectGroupOrderQuantity();
    if (quantity == null || !mounted) return;
    if (!context.read<UserProvider>().isLoggedIn) {
      await Navigator.pushNamed(context, '/login');
      if (!mounted || !context.read<UserProvider>().isLoggedIn) return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupCustomOrderScreen(
          product: product,
          sellerInquiry: false,
          includeDesignImages: !widget.fromGroupOrderCatalog,
          initialQuantity: quantity,
        ),
      ),
    );
  }

  /// 모든 단체주문은 5장 이상부터 가능합니다.
  /// 주문서 또는 판매자 상담으로 이동하기 전에 수량을 먼저 확정합니다.
  Future<int?> _selectGroupOrderQuantity() async {
    int? quantity = AppConstants.groupMinimumQuantity;
    final controller = TextEditingController(text: '$quantity');
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          void setQuantity(int value) {
            final next = value < AppConstants.groupMinimumQuantity
                ? AppConstants.groupMinimumQuantity
                : value;
            quantity = next;
            controller.text = '$next';
            controller.selection = TextSelection.collapsed(
              offset: controller.text.length,
            );
            setDialogState(() {});
          }

          return AlertDialog(
            title: Text(context.loc.t('단체주문수량선택', '단체주문 수량 선택')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.loc.t('단체주문최소수량안내', '단체주문은 최소 5장부터 가능합니다.'),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed:
                          quantity != null &&
                              quantity! > AppConstants.groupMinimumQuantity
                          ? () => setQuantity(quantity! - 1)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    SizedBox(
                      width: 88,
                      child: TextField(
                        controller: controller,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          suffixText: context.loc.t('장', '장'),
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          quantity =
                              parsed != null &&
                                  parsed >= AppConstants.groupMinimumQuantity
                              ? parsed
                              : null;
                          setDialogState(() {});
                        },
                      ),
                    ),
                    IconButton(
                      onPressed: () => setQuantity(
                        (quantity ?? AppConstants.groupMinimumQuantity) + 1,
                      ),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(context.loc.t('취소', '취소')),
              ),
              ElevatedButton(
                onPressed:
                    quantity != null &&
                        quantity! >= AppConstants.groupMinimumQuantity
                    ? () => Navigator.pop(dialogContext, quantity!)
                    : null,
                child: Text(context.loc.t('다음', '다음')),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return result;
  }

  // ══ 라이트박스 ══
  void _showLightbox(ProductModel product, int initialIndex) {
    // _mainImages: Firestore fresh 로드 후 갱신된 메인 이미지 사용
    final images = _mainImages.isNotEmpty
        ? _mainImages
        : (product.images.isNotEmpty ? product.images : ['']);
    showImageLightbox(context, images, initialIndex: initialIndex);
  }

  // ══ 공통 구매 전 안내 및 AI 이미지 고지 ══
  Widget _buildAiImageNoticeBanner() {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return StoreNoticeCard(compact: isMobile);
  }

  /// 싱글렛·라운드티·나시 상세페이지에서 디자인 이미지보다 먼저 보여주는
  /// 판매자 상담 및 결제 진행 안내 이미지입니다.
  // ignore: unused_element
  Widget _buildGroupOrderGuideImage() {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(8), r.w(16), r.h(18)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          _groupOrderGuideAsset,
          width: double.infinity,
          fit: BoxFit.contain,
          semanticLabel: '싱글렛 라운드티 나시 단체주문 진행 안내',
        ),
      ),
    );
  }

  /// 싱글렛·라운드티·나시 상세페이지의 제작사양·색상코드·사이즈·
  /// 세탁 및 이용 안내를 하나의 긴 안내 이미지로 표시합니다.
  // ignore: unused_element
  Widget _buildFabricConstructionGuideImage() {
    final r = Responsive.of(context);
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(8), r.w(16), r.h(18)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          isMobile
              ? _fabricConstructionGuideMobileAsset
              : _fabricConstructionGuideAsset,
          width: double.infinity,
          fit: BoxFit.contain,
          semanticLabel: '싱글렛 제작사양과 사이즈 및 이용 안내',
        ),
      ),
    );
  }

  // ══ 모바일: 메인이미지 아래 디자인 이미지 배너 ══
  Widget _buildMobileDesignImageBanner(ProductModel product) {
    // ignore: unused_local_variable
    final r = Responsive.of(context);
    // 디자인 이미지는 풀사이즈 배너로 표시하지 않음
    // → 상품정보 탭의 '디자인 이미지' 섹션(_buildDesignImageSection)에서만 표시
    return const SizedBox.shrink();
  }

  // ══ 탑텐 스타일: 썸네일 바 (심플 정사각형, 선택 시 검정 테두리) ══
  // ignore: unused_element
  Widget _buildThumbnailBar(ProductModel product) {
    final r = Responsive.of(context);
    // _mainImages: Firestore fresh 로드 후 갱신된 메인 이미지 사용
    final imgs = _mainImages.isNotEmpty ? _mainImages : product.images;
    if (imgs.length <= 1) return const SizedBox.shrink();
    return Container(
      height: 78,
      color: Colors.white,
      padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(8)),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: imgs.length,
        separatorBuilder: (_, __) => SizedBox(width: r.w(6)),
        itemBuilder: (_, i) {
          // ignore: unused_local_variable
          final r = Responsive.of(context);
          final selected = _mainImageIndex == i;
          return GestureDetector(
            onTap: () {
              _pageCtrl.animateToPage(
                i,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
              );
              setState(() => _mainImageIndex = i);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 58,
              height: 62,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: selected ? AppColors.primary : AppColors.border,
                  width: selected ? 2.0 : 1.0,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: NetImage(
                  imgs[i],
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ═══════════════════════════════════════
  // 섬유 혼용율 인라인 (상품명 아래)
  // ═══════════════════════════════════════
  // ignore: unused_element
  Widget _buildFiberRatioInline(ProductModel product) {
    final r = Responsive.of(context);
    final table = loc.fiberTableData;
    final name = product.localizedName(_lang).toLowerCase();
    final cat = product.category.toLowerCase();
    final sub = product.subCategory.toLowerCase();

    // 상품 카테고리/이름으로 해당 혼용율 행 매칭
    List<String>? matched;
    if (name.contains(context.loc.t('타이즈', '타이즈')) ||
        sub.contains(context.loc.t('타이즈', '타이즈')) ||
        cat.contains(context.loc.t('하의', '하의'))) {
      matched = table.firstWhere(
        (r) =>
            r[0].contains(context.loc.t('골지', '골지')) ||
            r[0].contains('Golgi') ||
            r[0].contains('タイツ'),
        orElse: () => table.isNotEmpty ? table[1] : [],
      );
    } else if (name.contains(context.loc.t('크롭', '크롭')) ||
        name.contains('crop') ||
        name.contains(context.loc.t('삼각', '삼각')) ||
        name.contains(context.loc.t('원피스', '원피스'))) {
      // 에어로브라이트 또는 브라이트
      matched = table.length >= 4 ? table[2] : null;
    } else {
      // 싱글렛, 라운드티 기본
      matched = table.isNotEmpty ? table[0] : null;
    }
    if (matched == null || matched.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: r.w(7), vertical: r.h(3)),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8FF),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
          ),
          child: Text(
            matched[1],
            style: TextStyle(
              fontSize: r.sp(11),
              color: AppColors.info,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (matched.length > 2)
          Container(
            padding: EdgeInsets.symmetric(horizontal: r.w(7), vertical: r.h(3)),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F8FF),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
            ),
            child: Text(
              matched[2],
              style: TextStyle(
                fontSize: r.sp(11),
                color: AppColors.info,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  // ═══════════════════════════════════════
  // 기본 정보 (탑텐 스타일)
  // ═══════════════════════════════════════
  Widget _buildBasicInfo(ProductModel product) {
    final r = Responsive.of(context);
    final discount =
        product.originalPrice != null && product.originalPrice! > product.price
        ? ((1 - product.price / product.originalPrice!) * 100).round()
        : 0;
    return Container(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ═══════════════════════════════════════════════
          // 상품 속성 뱃지 (단체전용 / 기성품)
          // ═══════════════════════════════════════════════
          if (!_isSingletGroupProduct(product) && product.isReadyMade)
            Padding(
              padding: EdgeInsets.fromLTRB(r.w(16), r.h(10), r.w(16), r.h(0)),
              child: Row(
                children: [
                  _toptenTabChip(
                    context.loc.t('기성품', '기성품'),
                    true,
                    activeColor: AppColors.primary,
                  ),
                ],
              ),
            ),
          if (_isSingletGroupProduct(product))
            Padding(
              padding: EdgeInsets.fromLTRB(r.w(16), r.h(10), r.w(16), r.h(0)),
              child: Row(
                children: [
                  _toptenTabChip(
                    context.loc.t('단체전용', '단체전용'),
                    true,
                    activeColor: AppColors.primary,
                  ),
                  if (product.isReadyMade) ...[
                    SizedBox(width: r.w(8)),
                    _toptenTabChip(
                      context.loc.t('기성품', '기성품'),
                      true,
                      activeColor: AppColors.primary,
                    ),
                  ],
                ],
              ),
            ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 브랜드명 > + 공유 버튼
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(12), r.w(16), r.h(0)),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {},
                  child: Row(
                    children: [
                      Text(
                        'NEXTR',
                        style: TextStyle(
                          fontSize: r.sp(13),
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: 0.3,
                        ),
                      ),
                      SizedBox(width: r.w(2)),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => _shareProduct(product),
                  child: const Icon(
                    Icons.share_outlined,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 상품명 (영문 소제목 + 한국어 대제목)
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(4), r.w(16), r.h(0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 카테고리 소제목
                Text(
                  product.category,
                  style: TextStyle(
                    fontSize: r.sp(14),
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: r.h(4)),
                // 상품명 대제목
                Text(
                  product.localizedName(_lang),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: r.sp(24),
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary,
                    height: 1.35,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 별점 + 리뷰건수 >
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(6), r.w(16), r.h(0)),
            child: GestureDetector(
              onTap: () {},
              child: Row(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 15,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: r.w(3)),
                  Text(
                    product.rating > 0
                        ? product.rating.toStringAsFixed(1)
                        : '4.8',
                    style: TextStyle(
                      fontSize: r.sp(13),
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: r.w(4)),
                  Text(
                    '리뷰 ${product.reviewCount > 0 ? product.reviewCount : 0}건',
                    style: TextStyle(
                      fontSize: r.sp(15),
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 가격 영역 (파란 할인율 + 현재가 + 취소선)
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(10), r.w(16), r.h(0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product.originalPrice != null &&
                    product.originalPrice! > product.price) ...[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        // 파란색 할인율
                        Text(
                          '$discount%',
                          style: TextStyle(
                            fontSize: r.sp(26),
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFF1976D2),
                            letterSpacing: -0.3,
                          ),
                        ),
                        SizedBox(width: r.w(8)),
                        // 현재가
                        Text(
                          '${_fmt(product.price)}${loc.wonUnit}',
                          style: TextStyle(
                            fontSize: r.sp(26),
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        SizedBox(width: r.w(8)),
                        // 취소선 원가
                        Text(
                          _fmt(product.originalPrice!),
                          style: TextStyle(
                            fontSize: r.sp(14),
                            color: AppColors.textHint,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: AppColors.textHint,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Text(
                    '${_fmt(product.price)}${loc.wonUnit}',
                    style: TextStyle(
                      fontSize: r.sp(26),
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                      letterSpacing: -0.5,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 색상 선택 원형 그리드 (단체주문 상품은 색상 선택 UI 없음)
          // ═══════════════════════════════════════════════
          if (product.colors.isNotEmpty &&
              !_isSingletGroupProduct(product)) ...[
            SizedBox(height: r.h(14)),
            const Divider(height: 1, color: AppColors.surfaceGray),
            _buildToptenColorSection(product),
          ],

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 시즌 | 상품번호
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(8), r.w(16), r.h(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '분류 : ${_categoryPath(product)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: r.h(4)),
                Text(
                  '시즌 : SS26  |  상품번호 : ${product.productCode.isNotEmpty ? product.productCode.toUpperCase() : product.id.toUpperCase()}',
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: AppColors.textHint,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 해시태그 칩
          // ═══════════════════════════════════════════════
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(0), r.w(16), r.h(10)),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _hashtagChip('#nextr'),
                _hashtagChip(context.loc.t('스포츠웨어', '#스포츠웨어')),
                if (product.isFreeShipping)
                  _hashtagChip(context.loc.t('무료배송', '#무료배송')),
                if (product.isNewActive)
                  _hashtagChip(context.loc.t('신상품', '#신상품')),
                if (product.isSale) _hashtagChip(context.loc.t('세일', '#세일')),
                _hashtagChip('#${product.category}'),
              ],
            ),
          ),

          // ═══════════════════════════════════════════════
          // 탑텐 스타일: 배송비 + 포인트 섹션
          // ═══════════════════════════════════════════════
          const Divider(height: 1, color: AppColors.surfaceGray),
          _buildToptenShippingSection(product),
        ],
      ),
    );
  }

  // ── 탑텐 스타일: PAYBACK/특별사이즈 탭 칩 ──
  Widget _toptenTabChip(String label, bool selected, {Color? activeColor}) {
    final r = Responsive.of(context);
    final accent = activeColor ?? AppColors.primary;
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(4)),
      child: Text(
        label,
        style: TextStyle(
          fontSize: r.sp(12),
          fontWeight: FontWeight.w800,
          color: selected ? accent : AppColors.textSecondary,
          letterSpacing: 0.2,
          decoration: selected ? TextDecoration.underline : TextDecoration.none,
          decorationThickness: 1.5,
          decorationColor: accent,
        ),
      ),
    );
  }

  // ── 탑텐 스타일: 색상 원형 그리드 선택 UI ──
  Widget _buildToptenColorSection(ProductModel product) {
    String selectedColor = product.colors.isNotEmpty
        ? product.colors.first
        : '';
    // 골지 텍스처 적용 대상: 타이즈, 단체주문 하의, 5부, 2.5부
    final sub = product.subCategory;
    final name = product.name;
    final showRib =
        _isSingletGroupProduct(product) && product.category == '하의' ||
        sub.contains(context.loc.t('타이즈', '타이즈')) ||
        name.contains(context.loc.t('타이즈', '타이즈')) ||
        sub.contains(context.loc.t('k_5부', '5부')) ||
        name.contains(context.loc.t('k_5부', '5부')) ||
        sub.contains(context.loc.t('k_25부', '2.5부')) ||
        name.contains(context.loc.t('k_25부', '2.5부'));

    return StatefulBuilder(
      builder: (ctx, setSt) {
        final r = Responsive.of(context);

        return Padding(
          padding: EdgeInsets.fromLTRB(r.w(16), r.h(14), r.w(16), r.h(0)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 색상 라벨 + 선택된 색상명
              Row(
                children: [
                  Text(
                    context.loc.t('색상', '색상'),
                    style: TextStyle(
                      fontSize: r.sp(13),
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Text(
                    selectedColor,
                    style: TextStyle(
                      fontSize: r.sp(13),
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
              SizedBox(height: r.h(12)),
              // 원형 색상 버튼 그리드
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: product.colors.map((colorName) {
                  final isSelected = selectedColor == colorName;
                  final dotColor = _registeredColorForName(colorName);
                  final isLight = dotColor.computeLuminance() > 0.5;
                  return GestureDetector(
                    onTap: () => setSt(() => selectedColor = colorName),
                    child: RibColorSwatch(
                      color: dotColor,
                      size: 36,
                      isSelected: isSelected,
                      accentColor: AppColors.primary,
                      isLight: isLight,
                      borderRadius: 18,
                      showRib: showRib,
                      // 선택 상태는 색상 원형과 테두리만으로 표시합니다.
                      // 기성품 색상 스와치에는 체크 아이콘을 표시하지 않습니다.
                    ),
                  );
                }).toList(),
              ),
              SizedBox(height: r.h(8)),
              // 색상 안내 disclaimer
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 11,
                    color: AppColors.textHint,
                  ),
                  SizedBox(width: r.w(4)),
                  Expanded(
                    child: Text(
                      context.loc.t(
                        '화면에_표시된_색상은_모니터_환경에_따라_실제_제품과_약간의__21558e',
                        '화면에 표시된 색상은 모니터 환경에 따라 실제 제품과 약간의 차이가 있을 수 있습니다.',
                      ),
                      style: TextStyle(
                        fontSize: r.sp(10),
                        color: AppColors.textHint,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 탑텐 스타일: 해시태그 칩 ──
  Widget _hashtagChip(String label) {
    final r = Responsive.of(context);
    return Text(
      label,
      style: TextStyle(
        fontSize: r.sp(12),
        color: AppColors.textSecondary,
        fontWeight: FontWeight.w400,
      ),
    );
  }

  // ── 탑텐 스타일: 배송비 + 포인트 구조형 섹션 ──
  Widget _buildToptenShippingSection(ProductModel product) {
    final r = Responsive.of(context);
    return Column(
      children: [
        // 배송비 행
        Padding(
          padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(13)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  context.loc.t('배송비', '배송비'),
                  style: TextStyle(
                    fontSize: r.sp(13),
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.isFreeShipping
                          ? context.loc.t('무료배송', '무료배송')
                          : context.loc.t(
                              '4_000원_300_000원_이상_구매시_무료',
                              '4,000원 (300,000원 이상 구매시 무료)',
                            ),
                      style: TextStyle(
                        fontSize: r.sp(13),
                        color: product.isFreeShipping
                            ? AppColors.success
                            : AppColors.primary,
                        fontWeight: product.isFreeShipping
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                    if (!product.isFreeShipping)
                      Text(
                        context.loc.t(
                          '도서산간_배송시_3_000원_추가',
                          '(도서산간 배송시 3,000원 추가)',
                        ),
                        style: TextStyle(
                          fontSize: r.sp(11),
                          color: AppColors.textHint,
                        ),
                      ),
                    // 포인트 섹션 제거됨 (요청 반영)
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── 탑텐 스타일: 브랜드 로고 박스 섹션 ──
  Widget _buildToptenBrandSection(ProductModel product) {
    return Consumer<UserProvider>(
      builder: (_, up, __) {
        final r = Responsive.of(context);

        final isWish = up.isInWishlist(product.id);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(14)),
          child: Row(
            children: [
              // 브랜드 로고 — NEXTR 이미지
              SizedBox(
                width: 90,
                height: 40,
                child: Image.asset(
                  'assets/images/nextr_logo.png',
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                ),
              ),
              SizedBox(width: r.w(10)),
              // 브랜드명 텍스트
              GestureDetector(
                onTap: () {},
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NEXTR PERFORMANCE',
                      style: TextStyle(
                        fontFamily: AppTheme.brandFontFamily,
                        fontSize: r.sp(14),
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      'NEXTR',
                      style: TextStyle(
                        fontSize: r.sp(11),
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // 찜하기 하트 + 카운트
              GestureDetector(
                onTap: () {
                  if (up.isLoggedIn) {
                    up.toggleWishlist(product.id);
                  } else {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(loc.loginRequired)));
                  }
                },
                child: Column(
                  children: [
                    Icon(
                      isWish
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: isWish ? AppColors.error : AppColors.textSecondary,
                      size: 26,
                    ),
                    Text(
                      (up.user?.wishlist.length ?? 0).toString(),
                      style: TextStyle(
                        fontSize: r.sp(11),
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 상세페이지 고정 탭 (상세정보/리뷰/Q&A) ──
  // 탭 클릭 → 해당 섹션으로 즉시 스크롤
  void _scrollToSection(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
        alignment: 0.0,
      );
    } else {
      // context가 아직 null이면 다음 프레임에 재시도
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final retryCtx = key.currentContext;
        if (retryCtx != null && mounted) {
          Scrollable.ensureVisible(
            retryCtx,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            alignment: 0.0,
          );
        }
      });
    }
  }

  Widget _buildToptenTabBar() {
    final tabs = [
      (context.loc.t('상세정보', '상세정보'), 0, _keyInfo),
      (context.loc.t('리뷰', '리뷰'), 1, _keyReview),
      ('Q&A', 2, _keyQna),
    ];
    return Container(
      color: AppColors.background,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Row(
        children: tabs.map((t) {
          final r = Responsive.of(context);

          final label = t.$1;
          final idx = t.$2;
          final key = t.$3;
          final sel = _selectedTabIndex == idx;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() => _selectedTabIndex = idx);
                _scrollToSection(key);
              },
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: r.h(13)),
                child: Column(
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: r.sp(13),
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                        color: sel
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: r.h(10)),
                    Container(
                      height: 2,
                      color: sel ? AppColors.primary : Colors.transparent,
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// 상품명·분류·관리자 소재명에 따른 섬유 혼용률입니다.
  /// 관리자가 브라이트/에어로브라이트 원단명을 입력하면 해당 원단의 비율을 우선 적용합니다.
  String _materialTextForProduct(
    ProductModel product, {
    bool includeEditorial = true,
  }) {
    if (_isLoukesIvoryDown(product)) {
      return '겉감: 나일론 88% / 폴리우레탄(스판) 12%\n'
          '안감: 폴리에스터 100%\n'
          '몸통 충전재: 화이트 덕다운 90% (솜털 90% / 깃털 10%)\n'
          '카라 충전재: 폴리에스터 100% 인조솜';
    }
    // 상품별 에디토리얼 상세 본문이 저장되어 있으면 카테고리 기본 문구보다
    // 우선 표시합니다. 줄바꿈은 상세페이지의 본문 단락으로 유지합니다.
    if (includeEditorial && product.editorialMaterialText.trim().isNotEmpty) {
      return product.editorialMaterialText.trim();
    }
    final label =
        '${product.category} ${product.subCategory} ${product.name} ${product.material}'
            .toLowerCase();
    const legacyDefaults = {
      '78% Nylon, 22% Spandex / 4-way Stretch',
      '78% Nylon, 22% Spandex',
    };
    final customMaterial = product.material.trim();
    final hasCustomMaterial =
        customMaterial.isNotEmpty && !legacyDefaults.contains(customMaterial);
    final isSingletSet =
        product.category == '세트' ||
        label.contains('싱글렛세트') ||
        label.contains('싱글렛 세트');
    final isSingletOrRoundTee =
        !isSingletSet &&
        (label.contains('싱글렛') ||
            label.contains('라운드티') ||
            label.contains('라운드 티'));
    final isGoljiTights =
        label.contains('골지타이즈') ||
        label.contains('골지 타이즈') ||
        (product.category == '하의' && label.contains('골지'));
    final isPearlWear =
        label.contains('크롭탑') ||
        label.contains('크롭 탑') ||
        label.contains('삼각') ||
        label.contains('원피스');

    if (isSingletSet) {
      return '상의: 폴리에스터 92% / 라이크라 8%\n하의: 나일론 75% / 라이크라 25%';
    }
    if (isSingletOrRoundTee) return '폴리에스터 92% / 라이크라 8%';
    if (isGoljiTights) return '나일론 75% / 라이크라 25%';
    if (label.contains('에어로브라이트')) {
      return '에어로브라이트 원단(펄원단)\n폴리에스터 78% / 크레오라 22%';
    }
    if (label.contains('브라이트') || isPearlWear) {
      return '브라이트 원단(펄원단)\n폴리에스터 80% / 크레오라 20%';
    }
    if (hasCustomMaterial) return customMaterial;
    return '상품별 소재 정보 확인';
  }

  // ── 탑텐 스타일: 상품 상세 정보 (INFO/PRODUCT/MATERIAL/COLOR/WASHING TIP) ──
  Widget _buildToptenInfoSection(ProductModel product) {
    final r = Responsive.of(context);
    final productCode = product.productCode.isNotEmpty
        ? product.productCode.toUpperCase()
        : product.id.toUpperCase();

    final cat = product.category;
    final sub = product.subCategory;
    final name = product.name;

    // ── 카테고리 판별 헬퍼 ──────────────────────────────────────
    final isSingletSet =
        cat == context.loc.t('세트', '세트') ||
        sub.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        name.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        name.contains(context.loc.t('싱글렛 세트', '싱글렛 세트'));
    // ignore: unused_local_variable
    final isSingletTop =
        !isSingletSet &&
        (cat == context.loc.t('상의', '상의') ||
            sub.contains(context.loc.t('싱글렛', '싱글렛')) ||
            name.contains(context.loc.t('싱글렛', '싱글렛')));
    final isTaiz =
        sub.contains(context.loc.t('타이즈', '타이즈')) ||
        name.contains(context.loc.t('타이즈', '타이즈')) ||
        cat == context.loc.t('하의', '하의');
    final isGroupOnly = _isSingletGroupProduct(product);

    // ── 1) MATERIAL: 상품 유형별 섬유 혼용률 ─────────────────────
    // 싱글렛·라운드티·골지타이즈·펄원단 상품은 확정된 기준값을 우선 적용합니다.
    // 에디토리얼 전체 본문은 아래 상세 섹션에서만 표시합니다.
    // 기본 상품정보에는 소재·혼용률만 표시해 같은 내용이 반복되지 않도록 합니다.
    final materialText = _materialTextForProduct(
      product,
      includeEditorial: false,
    );

    // ── 2) COLOR: 카테고리/구매방식별 표시 ──────────────────────
    // 단체주문: 골지 19색 모두 선택 가능
    // 기성품 싱글렛세트: 상의=디자인 색상 고정, 하의=K/PP 선택
    // 기성품 싱글렛(상의 단품): 제품 디자인 색상 그대로
    // 하의 타이즈: K 또는 PP 선택
    // 기타: 등록된 색상만
    Widget colorContent;
    if (isGroupOnly && (isSingletSet || isTaiz)) {
      final r = Responsive.of(context);

      // 단체주문 싱글렛세트·하의: 골지 19색 전체 안내
      colorContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _infoColorBadge(
            label: context.loc.t('단체주문_전용', '단체주문 전용'),
            labelColor: AppColors.primaryLight,
            text: context.loc.t(
              '골지원단_19가지_기본_색상_중_원하는_색상으로_자유롭게_제작_가능',
              '골지원단 19가지 기본 색상 중 원하는 색상으로 자유롭게 제작 가능',
            ),
          ),
          SizedBox(height: r.h(10)),
          _infoColorChipRow([
            'K',
            'N',
            'W',
            'G',
            'DG',
            'SB',
            'B',
            'DB',
            'SP',
            'LP',
            'IO',
            'LG',
            'R',
            'PP',
            'ND',
            'BB',
            'FP',
            'FO',
            'FG',
          ], useRib: false),
          SizedBox(height: r.h(12)),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: r.h(10)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '01',
                style: TextStyle(
                  fontSize: r.sp(10),
                  color: AppColors.accent,
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(width: r.w(9)),
              Expanded(
                child: Text(
                  '${context.loc.t('19가지_기본_색상_외에도_제작_가능', '19가지 기본 색상 외에도 제작 가능')}\n${context.loc.t('원하시는_색상이_있다면_주문_시_별도로_알려주세요', '원하시는 색상이 있다면 주문 시 별도로 알려주세요.')}',
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: AppColors.textSecondary,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      // 기성품: 타이즈·5부·2.5부는 골지, 그 외(숏츠 등)는 단색
      final isRibBottom =
          sub.contains(context.loc.t('타이즈', '타이즈')) ||
          name.contains(context.loc.t('타이즈', '타이즈')) ||
          sub.contains(context.loc.t('k_5부', '5부')) ||
          name.contains(context.loc.t('k_5부', '5부')) ||
          sub.contains(context.loc.t('k_25부', '2.5부')) ||
          name.contains(context.loc.t('k_25부', '2.5부'));
      final useRib = isRibBottom;
      colorContent = product.colors.isNotEmpty
          ? _infoColorChipRow(product.colors, useRib: useRib)
          : Text(
              context.loc.t('등록된_색상_정보가_없습니다', '등록된 색상 정보가 없습니다.'),
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textSecondary,
              ),
            );
    }

    // ── 3) PRODUCT 테이블 행: 하의길이 행 추가 ──────────────────
    // 우선순위: ① 관리자 직접 입력값(bottomLength) → ② 카테고리 기본값
    String? bottomLengthValue;
    if (product.bottomLength.isNotEmpty) {
      // 관리자가 직접 입력한 값 최우선 사용
      bottomLengthValue = product.bottomLength;
    } else if (!isGroupOnly && isSingletSet) {
      // 싱글렛세트 기성품 기본값
      bottomLengthValue = context.loc.t(
        '남성_5부_고정_여성_25부_고정',
        '남성: 5부 고정  /  여성: 2.5부 고정',
      );
    } else if (!isGroupOnly && isTaiz) {
      // 하의 타이즈 기성품: subCategory에 길이 정보 있으면 사용
      final lengthLabel = sub.contains('9부')
          ? '9부'
          : sub.contains(context.loc.t('k_5부', '5부'))
          ? '5부'
          : sub.contains(context.loc.t('k_4부', '4부'))
          ? '4부'
          : sub.contains(context.loc.t('k_3부', '3부'))
          ? '3부'
          : sub.contains(context.loc.t('k_25부', '2.5부'))
          ? '2.5부'
          : sub.contains(context.loc.t('숏쇼츠', '숏쇼츠'))
          ? context.loc.t('숏쇼츠', '숏쇼츠')
          : null;
      if (lengthLabel != null) bottomLengthValue = lengthLabel;
    }

    // 블록 번호 동적 계산
    int blockNum = 2;
    final int productBlockNum = ++blockNum; // 02 PRODUCT (항상)
    final int materialBlockNum = ++blockNum; // 03 MATERIAL (항상)
    final int colorBlockNum = ++blockNum; // 04 COLOR (항상)

    return Container(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 1, color: const Color(0xFFE8E8E8)),
          SizedBox(height: r.h(8)),

          // ── 01 INFO: 제품 설명
          _toptenInfoBlock(
            num: '01',
            label: 'INFO',
            labelSub: context.loc.t('제품_설명', '제품 설명'),
            content: Text(
              product.localizedDescription(_lang),
              style: TextStyle(
                fontSize: r.sp(13),
                color: AppColors.textSecondary,
                height: 1.85,
                fontWeight: FontWeight.w400,
                letterSpacing: 0.1,
              ),
            ),
          ),

          // ── 02 PRODUCT: 제품 기본 정보 테이블
          _toptenInfoBlock(
            num: productBlockNum.toString().padLeft(2, '0'),
            label: 'PRODUCT',
            labelSub: context.loc.t('제품_기본_정보', '제품 기본 정보'),
            content: _toptenInfoTable([
              (context.loc.t('제품명', '제품명'), product.localizedName(_lang)),
              if (product.middleCategory.isNotEmpty)
                (context.loc.t('중위 카테고리', '중위 카테고리'), product.middleCategory),
              if (product.subCategory.isNotEmpty)
                (context.loc.t('하위 카테고리', '하위 카테고리'), product.subCategory),
              (context.loc.t('상품코드', '상품코드'), productCode),
              (context.loc.t('시즌', '시즌'), 'SS26'),
              // 하의길이 행: 해당 카테고리만
              if (bottomLengthValue != null)
                (context.loc.t('하의길이', '하의길이'), bottomLengthValue),
            ]),
          ),

          // ── 03 MATERIAL: 카테고리별 소재 텍스트
          _toptenInfoBlock(
            num: materialBlockNum.toString().padLeft(2, '0'),
            label: 'MATERIAL',
            labelSub: context.loc.t('소재_정보', '소재 정보'),
            content: Text(
              materialText,
              style: TextStyle(
                fontSize: r.sp(13),
                color: AppColors.textSecondary,
                height: 1.85,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),

          // ── 04 COLOR: 카테고리/구매방식별 색상 안내
          _toptenInfoBlock(
            num: colorBlockNum.toString().padLeft(2, '0'),
            label: 'COLOR',
            labelSub: context.loc.t('색상_안내', '색상 안내'),
            content: colorContent,
            isLast: true,
          ),
        ],
      ),
    );
  }

  // ── 색상 안내 배지 (라벨 + 설명 텍스트) ──
  Widget _infoColorBadge({
    required String label,
    required Color labelColor,
    required String text,
  }) {
    final r = Responsive.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label ·',
          style: TextStyle(
            color: labelColor,
            fontSize: r.sp(10),
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
          ),
        ),
        SizedBox(width: r.w(8)),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
  }

  // ── 골지 19색 + 일반 색상 공통 맵
  // 실물 촬영 이미지 픽셀 직접 추출 — median sampling (2026-05-28)
  static const Map<String, Color> _goljiColorMap = {
    // ── 골지 19색 (코드 기준) ──────────────────────────────
    'K': Color(0xFF3A3A3A), // 블랙
    'N': Color(0xFF2A3668), // 네이비
    'W': Color(0xFFF2F2F2), // 화이트
    'G': Color(0xFF9E9E9E), // 그레이
    'DG': Color(0xFF424242), // 다크그레이
    'SB': Color(0xFF92C9F8), // 스카이블루
    'B': Color(0xFF3A6ACD), // 블루
    'DB': Color(0xFF485685), // 다크블루
    'SP': Color(0xFFE7C6BF), // 스킨핑크
    'LP': Color(0xFFE6A8B1), // 라이트핑크
    'IO': Color(0xFFD2CEC3), // 아이보리
    'LG': Color(0xFFBDBDBD), // 라이트그레이
    'R': Color(0xFFE03430), // 레드
    'PP': Color(0xFF363752), // 퍼플네이비
    'ND': Color(0xFF4B5441), // 올리브그린
    'BB': Color(0xFF116977), // 틸블루
    'FP': Color(0xFFFD1691), // 형광핑크
    'FO': Color(0xFFFE6502), // 형광오렌지
    'FG': Color(0xFF7FD905), // 형광그린
    // ── 영문 색상명 매핑 ──────────────────────────────────
    'Black': Color(0xFF3A3A3A),
    'White': Color(0xFFF2F2F2),
    'Navy': Color(0xFF2A3668),
    'Gray': Color(0xFF9E9E9E),
    'Red': Color(0xFFE03430),
    'Blue': Color(0xFF3A6ACD),
    'Pink': Color(0xFFE6A8B1),
    'Purple': Color(0xFF363752),
    'Sky Blue': Color(0xFF92C9F8),
    'Green': Color(0xFF4B5441),
    'Yellow': AppColors.accent,
    'Brown': Color(0xFF795548),
    'Beige': Color(0xFFD2CEC3),
    'Orange': Color(0xFFFE6502),
    'Mint': Color(0xFF26C9A0),
    // ── 한글 색상명 매핑 ──────────────────────────────────
    '블랙': Color(0xFF3A3A3A),
    '화이트': Color(0xFFF2F2F2),
    '네이비': Color(0xFF2A3668),
    '그레이': Color(0xFF9E9E9E),
    '다크그레이': Color(0xFF424242),
    '스카이블루': Color(0xFF92C9F8),
    '블루': Color(0xFF3A6ACD),
    '다크블루': Color(0xFF485685),
    '스킨핑크': Color(0xFFE7C6BF),
    '라이트핑크': Color(0xFFE6A8B1),
    '아이보리': Color(0xFFD2CEC3),
    '라이트그레이': Color(0xFFBDBDBD),
    '레드': Color(0xFFE03430),
    '퍼플네이비': Color(0xFF363752),
    '올리브그린': Color(0xFF4B5441),
    '틸블루': Color(0xFF116977),
    '형광핑크': Color(0xFFFD1691),
    '형광오렌지': Color(0xFFFE6502),
    '형광그린': Color(0xFF7FD905),
    '퍼플': Color(0xFF363752),
    '핑크': Color(0xFFE6A8B1),
    '그린': Color(0xFF4B5441),
    '옐로우': AppColors.accent,
    '브라운': Color(0xFF795548),
    '베이지': Color(0xFFD2CEC3),
    '민트': Color(0xFF26C9A0),
  };

  Color _registeredColorForName(String name) {
    final storedHex = widget.product.colorHexes[name];
    if (storedHex != null) return Color(storedHex);
    final normalized = name.trim().toLowerCase();
    for (final entry in AppConstants.twoFitColors) {
      final local = (entry['name'] as String?)?.trim().toLowerCase();
      final english = (entry['nameEn'] as String?)?.trim().toLowerCase();
      if ((local == normalized || english == normalized) &&
          entry['hex'] is int) {
        return Color(entry['hex'] as int);
      }
    }
    return _goljiColorMap[name] ??
        _goljiColorMap[name.toUpperCase()] ??
        AppColors.border;
  }

  // ── 색상 칩: 원형 스와치 (useRib=true 이면 골지 텍스처, false 이면 단색)
  Widget _infoColorChipRow(List<String> codes, {bool useRib = false}) {
    return Wrap(
      spacing: 10,
      runSpacing: 14,
      children: codes.map((c) {
        final r = Responsive.of(context);

        final dotColor = _registeredColorForName(c);
        final isLight = dotColor.computeLuminance() > 0.5;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            useRib
                // 골지 텍스처 원형 스와치 (borderRadius=18 → 완전 원형)
                ? RibColorSwatch(
                    color: dotColor,
                    size: 36,
                    isLight: isLight,
                    borderRadius: 18,
                    showRib: true,
                  )
                // 단색 원형 스와치 (숏츠 등 골지 없는 원단)
                : Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isLight
                            ? Colors.black.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.18),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: dotColor.withValues(alpha: 0.30),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
            SizedBox(height: r.h(5)),
            // 코드명
            Text(
              c.toUpperCase(),
              style: TextStyle(
                fontSize: r.sp(9),
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
                letterSpacing: 0.3,
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  // ── 탑텐 스타일: 번호+라벨+컨텐츠 블록
  Widget _toptenInfoBlock({
    required String num,
    required String label,
    required String labelSub,
    required Widget content,
    bool isLast = false,
  }) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 상단 분리선
        Container(
          margin: EdgeInsets.symmetric(horizontal: r.w(20)),
          height: 1,
          color: AppColors.border,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(20), r.h(16), r.w(20), r.h(16)),
          child: content,
        ),
        if (isLast) SizedBox(height: r.h(8)),
      ],
    );
  }

  // ── 탑텐 스타일: 키-값 테이블
  Widget _toptenInfoTable(List<(String, String)> rows) {
    final r = Responsive.of(context);
    return Column(
      children: rows.asMap().entries.map((entry) {
        final i = entry.key;
        final row = entry.value;
        final isLast = i == rows.length - 1;
        return Padding(
          padding: EdgeInsets.only(bottom: isLast ? 0 : r.h(10)),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: r.w(78),
                    child: Text(
                      row.$1.toUpperCase(),
                      style: TextStyle(
                        fontSize: r.sp(10),
                        fontWeight: FontWeight.w800,
                        color: AppColors.textHint,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: TextStyle(
                        fontSize: r.sp(12),
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              if (!isLast) ...[
                SizedBox(height: r.h(10)),
                const Divider(height: 1, color: AppColors.border),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }

  // 세탁 주의사항 리스트
  // static const → runtime loc.t 사용, getter로 대체
  List<String> get _washingTips => [
    context.loc.t(
      '세제를_풀어_놓은_물에_담가_두지_마시고',
      '세제를 풀어 놓은 물에 담가 두지 마시고 세탁 시 수축 및 변형 방지를 위해 찬물 세탁을 권장합니다.',
    ),
    context.loc.t('땀과_물에_젖었을_경우_즉시_세탁', '땀과 물에 젖었을 경우 즉시 세탁하십시오.'),
    context.loc.t('세탁_시_지퍼나_단추를_잠근_상태', '세탁 시 지퍼나 단추를 잠근 상태에서 세탁하여 주십시오.'),
    context.loc.t('흰색_제품과_유색_제품은_반드시', '흰색 제품과 유색 제품은 반드시 구분하여 별도 세탁하십시오.'),
    context.loc.t(
      '이염_방지를_위해_색상이_있는_옷',
      '이염 방지를 위해 색상이 있는 옷은 단독 세탁 권장 드리며, 염소, xs백 제품은 사용하지 않는 것을 권장 드립니다.',
    ),
    context.loc.t(
      '탈수_시_약하게_짜시고_탈수_후',
      '탈수 시 약하게 짜시고 탈수 후 뭉친 상태로 두시면 이염이 될 수 있으니 바로 건조하여 주십시오.',
    ),
    context.loc.t(
      '열풍_건조는_제품_수축의_원인',
      '열풍 건조는 제품 수축의 원인이 될 수 있으므로 열풍 건조를 하지 마십시오.',
    ),
  ];

  // ── 최하단 WASHING TIP 독립 섹션 (탑텐 스타일) ──
  Widget _buildWashingTipSection(ProductModel product) {
    final r = Responsive.of(context);
    final washGuide = [
      (
        Icons.water_drop_outlined,
        context.loc.t('찬물_세탁', '찬물 세탁'),
        context.loc.t('30_C_이하_찬물_사용_권장', '30°C 이하 찬물 사용 권장'),
      ),
      (
        Icons.front_hand_outlined,
        '손세탁 권장',
        context.loc.t('세탁기 사용 시 단독 세탁', '세탁기 사용 시 단독 세탁'),
      ),
      (
        Icons.air_outlined,
        '자연 건조',
        context.loc.t('열풍 건조 금지  수축 원인', '열풍 건조 금지 — 수축 원인'),
      ),
      (
        Icons.lock_outline_rounded,
        '지퍼/단추 잠금',
        context.loc.t('세탁 전 지퍼·단추를 잠근 후 세탁', '세탁 전 지퍼·단추를 잠근 후 세탁'),
      ),
      (
        Icons.color_lens_outlined,
        '색상 분리',
        context.loc.t('흰색·유색 제품 반드시 분리 세탁', '흰색·유색 제품 반드시 분리 세탁'),
      ),
      (
        Icons.timer_outlined,
        '즉시 세탁',
        context.loc.t('땀·물에 젖은 즉시 세탁', '땀·물에 젖은 즉시 세탁'),
      ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(46), r.w(20), r.h(44)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1, color: AppColors.textPrimary),
          SizedBox(height: r.h(20)),
          Text(
            'WASHING TIP',
            style: TextStyle(
              fontSize: r.sp(11),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
              color: AppColors.accent,
            ),
          ),
          SizedBox(height: r.h(15)),
          GridView.count(
            crossAxisCount: r.isNarrowMobile ? 2 : 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: r.h(18),
            crossAxisSpacing: r.w(10),
            childAspectRatio: 1.04,
            children: washGuide
                .map(
                  (guide) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(guide.$1, size: 20, color: AppColors.textPrimary),
                      SizedBox(height: r.h(7)),
                      Text(
                        guide.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: r.sp(10),
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: r.h(3)),
                      Text(
                        guide.$3,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: r.sp(9),
                          color: AppColors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                )
                .toList(),
          ),
          SizedBox(height: r.h(30)),
          ..._washingTips.asMap().entries.map((entry) {
            final isLast = entry.key == _washingTips.length - 1;
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: r.h(12)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (entry.key + 1).toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: r.sp(10),
                          color: AppColors.accent,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(width: r.w(10)),
                      Expanded(
                        child: Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            color: AppColors.textSecondary,
                            height: 1.65,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isLast) const Divider(height: 1, color: AppColors.border),
              ],
            );
          }),
          SizedBox(height: r.h(20)),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: r.h(13)),
          Text(
            context.loc.t(
              '재고는_조기_소진될_수_있으며_소비자_부주의로_인한_제품_손상_dc3ff0',
              '재고는 조기 소진될 수 있으며, 소비자 부주의로 인한 제품 손상은 보상이 되지 않으므로 위의 세탁 방법을 반드시 준수 바랍니다.',
            ),
            style: TextStyle(
              fontSize: r.sp(11),
              color: AppColors.textSecondary,
              height: 1.65,
            ),
          ),
        ],
      ),
    );
  }

  // 탑텐 스타일: 섹션 내 소타이틀 (기존 _infoBlockTitle 대체)
  // ignore: unused_element
  Widget _infoBlockTitle(String title) {
    final r = Responsive.of(context);
    return Row(
      children: [
        Container(width: 12, height: 1.5, color: AppColors.primary),
        SizedBox(width: r.w(7)),
        Text(
          title,
          style: TextStyle(
            fontSize: r.sp(11),
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }

  // 탑텐 스타일: 키-값 한 줄 (기존 _infoLabelRow 대체)
  // ignore: unused_element
  Widget _infoLabelRow(String label, String value) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: r.h(7)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
              ),
            ),
          ),
          Container(
            width: 1,
            height: 14,
            color: AppColors.border,
            margin: EdgeInsets.only(top: r.h(1), right: r.w(12)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: r.sp(12),
                color: const Color(0xFF222222),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 탑텐 스타일: 태그 위젯 ──
  // ignore: unused_element
  Widget _toptenTag(IconData icon, String label, Color color) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(9), vertical: r.h(5)),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          SizedBox(width: r.w(4)),
          Text(
            label,
            style: TextStyle(
              fontSize: r.sp(11),
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // ── 탑텐 스타일: 배송/혜택 정보 심플 라인형 ──
  // ignore: unused_element
  Widget _buildToptenShippingInfo(ProductModel product) {
    final r = Responsive.of(context);
    final items = [
      {
        'icon': Icons.local_shipping_outlined,
        'label': loc.shippingLabel,
        'value': product.isFreeShipping
            ? loc.freeShipping
            : loc.basicShippingFeeInfo,
        'highlight': product.isFreeShipping,
      },
      {
        'icon': Icons.access_time_rounded,
        'label': loc.dispatchLabel,
        'value': loc.dispatchDaysInfo,
        'highlight': false,
      },
      {
        'icon': Icons.stars_rounded,
        'label': loc.pointLabel,
        'value': loc.pointAccumulateInfo,
        'highlight': false,
      },
      {
        'icon': Icons.swap_horiz_rounded,
        'label': loc.exchangeReturnLabel,
        'value': loc.exchangeReturnInfo,
        'highlight': false,
      },
    ];
    return Column(
      children: items.asMap().entries.map((entry) {
        final item = entry.value;
        final isHighlight = item['highlight'] as bool;
        final isLast = entry.key == items.length - 1;
        return Container(
          padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(13)),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isLast ? Colors.transparent : AppColors.surfaceGray,
                width: 1,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                item['icon'] as IconData,
                size: 15,
                color: isHighlight
                    ? AppColors.success
                    : AppColors.textSecondary,
              ),
              SizedBox(width: r.w(10)),
              SizedBox(
                width: 52,
                child: Text(
                  item['label'] as String,
                  style: TextStyle(
                    fontSize: r.sp(12),
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  item['value'] as String,
                  style: TextStyle(
                    fontSize: r.sp(12),
                    color: isHighlight
                        ? AppColors.success
                        : AppColors.textPrimary,
                    fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ignore: unused_element
  Widget _infoRow(IconData icon, String label, String value) {
    final r = Responsive.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: AppColors.textSecondary),
        SizedBox(width: r.w(8)),
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  // 상의 색상 안내 배너용 행 위젯
  // ignore: unused_element
  Widget _colorNoticeRow(
    IconData icon,
    String label,
    String desc, {
    required bool highlight,
  }) {
    final r = Responsive.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 14,
          color: highlight ? const Color(0xFFFFD54F) : Colors.white70,
        ),
        SizedBox(width: r.w(8)),
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: TextStyle(
              fontSize: r.sp(12),
              fontWeight: FontWeight.w800,
              color: highlight ? const Color(0xFFFFD54F) : Colors.white70,
            ),
          ),
        ),
        Expanded(
          child: Text(
            desc,
            style: TextStyle(
              fontSize: r.sp(12),
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
              color: highlight ? Colors.white : Colors.white70,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  /// 타이즈 또는 싱글렛세트만 하의 색상 선택 배너 표시
  bool _showBottomColorBadge(ProductModel p) {
    final isTaiz =
        p.category == '하의' ||
        p.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
        p.name.contains(context.loc.t('타이즈', '타이즈'));
    final isSingletSet =
        p.category == '세트' ||
        p.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        p.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'));
    return isTaiz || isSingletSet;
  }

  /// 상품명 아래 기성품 색상 안내 뱃지 (싱글렛세트 / 상의 구분)
  // ignore: unused_element
  Widget _buildColorInfoBadge(ProductModel product) {
    final r = Responsive.of(context);
    // 타이즈와 싱글렛세트 모두 "하의 색상 선택" 표시
    final isTaiz =
        product.category == '하의' ||
        product.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
        product.name.contains(context.loc.t('타이즈', '타이즈'));
    final label = isTaiz
        ? context.loc.t('타이즈', '타이즈')
        : context.loc.t('기성품', '기성품');
    final subtitle = isTaiz
        ? context.loc.t('색상을 선택하세요 19가지', '색상을 선택하세요 (19가지)')
        : context.loc.t(
            '상의는 디자인 색상 그대로 제작 하의 색상은 선택 가능합니다',
            '상의는 디자인 색상 그대로 제작, 하의 색상은 선택 가능합니다.',
          );
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: r.w(14), vertical: r.h(12)),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F8FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.info.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(r.w(7)),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.palette_rounded,
              size: 16,
              color: AppColors.info,
            ),
          ),
          SizedBox(width: r.w(10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(7),
                        vertical: r.h(2),
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.info,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: r.sp(10),
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    SizedBox(width: r.w(6)),
                    Text(
                      context.loc.t('하의_색상_선택', '하의 색상 선택'),
                      style: TextStyle(
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w800,
                        color: AppColors.info,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: r.h(3)),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _tag(String text, Color color) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(8), vertical: r.h(3)),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontSize: r.sp(10),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // ═══════════════════════════════════════
  // ═══════════════════════════════════════
  // 하의 길이 선택 (인라인)
  // ═══════════════════════════════════════
  // ignore: unused_element
  Widget _buildInlineLengthSection() {
    final r = Responsive.of(context);
    const lengths = AppConstants.bottomLengths;
    final product = widget.product;
    final isSingletSet =
        (product.category == '세트' &&
            (product.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
                product.subCategory.contains(
                  context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
                ))) ||
        product.category.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        product.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        product.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트')) ||
        (product.category == context.loc.t('세트', '세트') &&
            product.name.contains(context.loc.t('싱글렛', '싱글렛')));

    // 싱글렛세트: 남/여 선택 → 5부/2.5부 자동고정 UI
    if (isSingletSet) {
      final r = Responsive.of(context);

      // 성별에 따라 하의길이 자동반영
      final autoLength = _singletGender == '남' ? '5부' : '2.5부';
      // 상태가 아직 반영 안 됐으면 반영
      if (_selectedBottomLength != autoLength) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _selectedBottomLength = autoLength);
        });
      }

      return Padding(
        padding: EdgeInsets.fromLTRB(r.w(16), r.h(10), r.w(16), r.h(0)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 1),
            SizedBox(height: r.h(10)),
            // 제목 + 안내
            Row(
              children: [
                Text(
                  loc.bottomLengthTitle,
                  style: TextStyle(
                    fontSize: r.sp(13),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: r.w(6)),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(6),
                    vertical: r.h(2),
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    loc.genderAutoFix,
                    style: TextStyle(
                      fontSize: r.sp(10),
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: r.h(8)),

            // 남/여 선택 버튼
            Row(
              children: [
                _inlineGenderBtn('남', loc.male, loc.maleBottomSub),
                SizedBox(width: r.w(8)),
                _inlineGenderBtn('여', loc.female, loc.femaleBottomSub),
              ],
            ),
            SizedBox(height: r.h(8)),

            // 확정된 길이 표시
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: r.w(12),
                vertical: r.h(9),
              ),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.straighten_rounded,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: r.w(6)),
                  Text(
                    '하의 기장 ${_singletGender == "남" ? "5부 (~55cm)" : "2.5부 (~30cm)"} 확정',
                    style: TextStyle(
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryLight,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 일반 상품: 기존 하의길이 선택 UI
    List<String>? allowedLengths;
    for (final entry in AppConstants.productLengthRestrictions.entries) {
      if (product.name.contains(entry.key)) {
        allowedLengths = entry.value;
        break;
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(10), r.w(16), r.h(0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          SizedBox(height: r.h(10)),
          Row(
            children: [
              Text(
                loc.bottomLengthSelectTitle,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (allowedLengths != null) ...[
                SizedBox(width: r.w(6)),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(6),
                    vertical: r.h(2),
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.info.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: AppColors.info.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    loc.restrictedLabel,
                    style: TextStyle(
                      fontSize: r.sp(10),
                      color: AppColors.info,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: r.h(8)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: lengths.map((l) {
              final r = Responsive.of(context);

              final label = l['label']!;
              final isAllowed =
                  allowedLengths == null || allowedLengths.contains(label);
              final sel = _selectedBottomLength == label;
              return GestureDetector(
                onTap: isAllowed
                    ? () => setState(() => _selectedBottomLength = label)
                    : () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              loc.restrictedLengthNote.replaceAll(
                                '%s',
                                allowedLengths!.join('·'),
                              ),
                            ),
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        );
                      },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(10),
                    vertical: r.h(6),
                  ),
                  decoration: BoxDecoration(
                    color: !isAllowed
                        ? AppColors.surfaceGray
                        : sel
                        ? AppColors.primary
                        : const Color(0xFFF7F8FA),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: !isAllowed
                          ? AppColors.border
                          : sel
                          ? AppColors.primary
                          : AppColors.border,
                      width: sel ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: r.sp(12),
                          fontWeight: FontWeight.w800,
                          color: !isAllowed
                              ? AppColors.textHint
                              : sel
                              ? Colors.white
                              : AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          if (allowedLengths != null) ...[
            SizedBox(height: r.h(6)),
            Text(
              '* ${loc.productAllowedLengthNote}: ${allowedLengths.join("·")}',
              style: TextStyle(fontSize: r.sp(10), color: AppColors.info),
            ),
          ],
        ],
      ),
    );
  }

  // 성별 선택 버튼 (모든 제품에 표시)
  Widget _inlineGenderBtn(String code, String label, String subLabel) {
    final r = Responsive.of(context);
    final isSel = _singletGender == code;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          _singletGender = code;
          // 성별 선택 시 하의길이 자동 선택 (싱글렛세트: 남=5부, 여=2.5부)
          _selectedBottomLength = code == context.loc.t('남', '남')
              ? '5부'
              : '2.5부';
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(vertical: subLabel.isEmpty ? 14 : 12),
          decoration: BoxDecoration(
            color: isSel ? AppColors.textPrimary : AppColors.background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSel ? AppColors.textPrimary : AppColors.border,
              width: isSel ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                code == context.loc.t('남', '남')
                    ? Icons.male_rounded
                    : Icons.female_rounded,
                size: 20,
                color: isSel ? Colors.white : AppColors.textSecondary,
              ),
              SizedBox(height: r.h(4)),
              Text(
                label,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w800,
                  color: isSel ? Colors.white : AppColors.textPrimary,
                ),
              ),
              if (subLabel.isNotEmpty) ...[
                SizedBox(height: r.h(2)),
                Text(
                  subLabel,
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: isSel
                        ? Colors.white.withValues(alpha: 0.8)
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // 사이즈 선택
  // ═══════════════════════════════════════

  // 싱글렛세트 전용: 단일 하의길이 버튼 (선택된 것만 표시)
  Widget _singletLengthOnlyBtn({required String label, required String desc}) {
    final r = Responsive.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: r.h(14), horizontal: r.w(20)),
      decoration: BoxDecoration(
        color: AppColors.textPrimary,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.textPrimary, width: 2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.straighten_rounded, color: Colors.white, size: 16),
          SizedBox(width: r.w(8)),
          Text(
            label,
            style: TextStyle(
              fontSize: r.sp(15),
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(width: r.w(6)),
          Text(
            desc,
            style: TextStyle(
              fontSize: r.sp(12),
              color: Colors.white.withValues(alpha: 0.75),
            ),
          ),
          const Spacer(),
          Container(
            padding: EdgeInsets.symmetric(horizontal: r.w(8), vertical: r.h(3)),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              loc.confirmLabel,
              style: TextStyle(
                color: Colors.white,
                fontSize: r.sp(10),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 원단 타입 선택 버튼 (일반원단 / 심리스) ──
  Widget _fabricTypeBtn(String type, String subLabel, IconData icon) {
    final r = Responsive.of(context);
    final sel = _selectedFabricType == type;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedFabricType = type),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(vertical: r.h(12), horizontal: r.w(10)),
          decoration: BoxDecoration(
            color: sel ? AppColors.primary : AppColors.background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: sel ? AppColors.primary : AppColors.border,
              width: sel ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: sel ? Colors.white : AppColors.textSecondary,
              ),
              SizedBox(height: r.h(6)),
              Text(
                type,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w800,
                  color: sel ? Colors.white : AppColors.primary,
                ),
              ),
              SizedBox(height: r.h(2)),
              Text(
                subLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: r.sp(10),
                  color: sel
                      ? Colors.white.withValues(alpha: 0.7)
                      : AppColors.textSecondary,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════
  // 구매 방식 선택 (인라인 섹션)
  // ═══════════════════════════════════════
  // ignore: unused_element
  Widget _buildPurchaseTypeSection(ProductModel product) {
    final r = Responsive.of(context);

    // ── 카테고리 판별 ──────────────────────────────────────────────
    // 싱글렛 A타입세트: 세트 카테고리 + subCategory/name에 싱글렛+A타입 포함
    final isSingletATypeSet =
        (product.category == context.loc.t('세트', '세트') &&
            product.subCategory.contains(
              context.loc.t('싱글렛_a타입세트', '싱글렛 A타입세트'),
            )) ||
        product.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트')) ||
        (product.category == context.loc.t('세트', '세트') &&
            product.name.contains(context.loc.t('싱글렛', '싱글렛')) &&
            product.name.contains(context.loc.t('a타입', 'A타입')));

    // 타이즈 / 하의 전체 (싱글렛세트 제외)
    final isTaiz =
        !isSingletATypeSet &&
        (product.category == context.loc.t('하의', '하의') ||
            product.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
            product.name.contains(context.loc.t('타이즈', '타이즈')));

    // 트레이닝세트: 세트 카테고리 + 트레이닝 포함
    final isTrainingSet =
        !isSingletATypeSet &&
        ((product.category == context.loc.t('세트', '세트') &&
                product.subCategory.contains(
                  context.loc.t('트레이닝세트', '트레이닝세트'),
                )) ||
            (product.category == context.loc.t('세트', '세트') &&
                product.name.contains(context.loc.t('트레이닝', '트레이닝'))));

    // 하의 길이 선택 표시 여부: 타이즈 or 싱글렛 A타입세트
    // ignore: unused_local_variable
    final showLengthPicker = isTaiz || isSingletATypeSet;
    // 9부 고정 표시 여부: 트레이닝세트
    final showFixedLength9 = isTrainingSet;

    // 타이즈/싱글렛세트: 하의 색상 선택 안내 표시 여부
    final isSingletTop =
        !_isSingletGroupProduct(product) && _showBottomColorBadge(product);

    // 싱글렛세트 여부: 상의+하의 세트라서 "하의 색상 선택"으로 표기
    final isSingletSet =
        product.category == '세트' ||
        product.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        product.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'));

    // 싱글렛세트 초기 길이 자동 설정 (남=5부, 여=2.5부)
    if (isSingletATypeSet) {
      final autoLength = _singletGender == '남' ? '5부' : '2.5부';
      if (_selectedBottomLength != context.loc.t('k_5부', '5부') &&
          _selectedBottomLength != '2.5부') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _selectedBottomLength = autoLength);
        });
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(8), r.w(16), r.h(6)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          SizedBox(height: r.h(10)),

          // ── 기성품 싱글렛(상의): 상의 색상 고정 안내 배너 (강조형) ──
          if (isSingletTop) ...[
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.info.withValues(alpha: 0.18),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  children: [
                    // 헤더
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(16),
                        vertical: r.h(11),
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF0D47A1), Color(0xFF1A6ED4)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          SizedBox(width: r.w(8)),
                          Expanded(
                            child: Text(
                              isSingletSet
                                  ? context.loc.t('하의 색상 선택 안내', '하의 색상 선택 안내')
                                  : '기성품 색상 안내',
                              style: TextStyle(
                                fontSize: r.sp(14),
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r.w(8),
                              vertical: r.h(3),
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              context.loc.t('기성품', '기성품'),
                              style: TextStyle(
                                fontSize: r.sp(11),
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 상의 색상 고정 행
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(16),
                        vertical: r.h(12),
                      ),
                      color: const Color(0xFFFFF3E0),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.all(r.w(6)),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.lock_rounded,
                              size: 16,
                              color: AppColors.accent,
                            ),
                          ),
                          SizedBox(width: r.w(10)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.loc.t(
                                    '상의_색상___변경_불가',
                                    '상의 색상 — 변경 불가',
                                  ),
                                  style: TextStyle(
                                    fontSize: r.sp(13),
                                    fontWeight: FontWeight.w900,
                                    color: const Color(0xFFBF360C),
                                  ),
                                ),
                                SizedBox(height: r.h(2)),
                                Text(
                                  context.loc.t(
                                    '디자인_색상_그대로_제작됩니_62921a',
                                    '디자인 색상 그대로 제작됩니다',
                                  ),
                                  style: TextStyle(
                                    fontSize: r.sp(11),
                                    color: const Color(
                                      0xFFBF360C,
                                    ).withValues(alpha: 0.8),
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r.w(9),
                              vertical: r.h(4),
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              context.loc.t('고정', '고정'),
                              style: TextStyle(
                                fontSize: r.sp(11),
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 구분선
                    const Divider(height: 1, color: AppColors.border),
                    // 하의 색상 선택 가능 행
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(16),
                        vertical: r.h(12),
                      ),
                      color: const Color(0xFFE8F5E9),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.all(r.w(6)),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: AppColors.success,
                            ),
                          ),
                          SizedBox(width: r.w(10)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.loc.t(
                                    '하의_색상___선택_가능',
                                    '하의 색상 — 선택 가능',
                                  ),
                                  style: TextStyle(
                                    fontSize: r.sp(13),
                                    fontWeight: FontWeight.w900,
                                    color: const Color(0xFF1B5E20),
                                  ),
                                ),
                                SizedBox(height: r.h(2)),
                                Text(
                                  isSingletSet
                                      ? context.loc.t(
                                          'k_19가지_색상_중_하의_색상을_선택하세요',
                                          '19가지 색상 중 하의 색상을 선택하세요',
                                        )
                                      : context.loc.t(
                                          '19가지_색상_중_자유롭게_선택하세요',
                                          '19가지 색상 중 자유롭게 선택하세요',
                                        ),
                                  style: TextStyle(
                                    fontSize: r.sp(11),
                                    color: const Color(
                                      0xFF1B5E20,
                                    ).withValues(alpha: 0.8),
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r.w(9),
                              vertical: r.h(4),
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              context.loc.t('선택', '선택'),
                              style: TextStyle(
                                fontSize: r.sp(11),
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 하단 안내
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(16),
                        vertical: r.h(9),
                      ),
                      color: AppColors.surfaceGray,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.touch_app_rounded,
                            size: 13,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: r.w(6)),
                          Expanded(
                            child: Text(
                              context.loc.t(
                                '하의_색상_선택은_장바구니_바로구매_버튼을_눌러_진행하세요',
                                '하의 색상 선택은 장바구니 / 바로구매 버튼을 눌러 진행하세요',
                              ),
                              style: TextStyle(
                                fontSize: r.sp(10.5),
                                color: AppColors.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: r.h(14)),
          ],

          // ── 싱글렛 A타입세트: 하의 기장 자동적용 안내 배너 ──
          if (isSingletATypeSet) ...[
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(14),
                vertical: r.h(10),
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primaryLight.withValues(alpha: 0.08),
                    AppColors.primary.withValues(alpha: 0.04),
                  ],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(r.w(6)),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.auto_fix_high_rounded,
                      size: 14,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.bottomAutoApplyTitle,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryLight,
                          ),
                        ),
                        SizedBox(height: r.h(2)),
                        Text(
                          loc.bottomAutoApplyDesc,
                          style: TextStyle(
                            fontSize: r.sp(11),
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: r.h(10)),
          ],

          // ── 트레이닝세트: 9부 고정 안내 배너 ──
          if (showFixedLength9) ...[
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(14),
                vertical: r.h(10),
              ),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(r.w(6)),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.straighten_rounded,
                      size: 14,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.bottomFixedTitle,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryLight,
                          ),
                        ),
                        SizedBox(height: r.h(2)),
                        Text(
                          loc.bottomFixedDesc,
                          style: TextStyle(
                            fontSize: r.sp(11),
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: r.h(10)),
          ],

          if (!_isSingletGroupProduct(product)) ...[
            Text(
              loc.purchaseType,
              style: TextStyle(
                fontSize: r.sp(13),
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: r.h(8)),
          ],

          // ── 기성품 원단 선택 버튼 (일반원단 / 심리스) ──
          if (!_isSingletGroupProduct(product)) ...[
            SizedBox(height: r.h(4)),
            const Divider(height: 1, color: AppColors.surfaceGray),
            SizedBox(height: r.h(10)),
            Text(
              context.loc.t('원단_선택', '원단 선택'),
              style: TextStyle(
                fontSize: r.sp(13),
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: r.h(8)),
            Row(
              children: [
                _fabricTypeBtn(
                  context.loc.t('일반원단', '일반원단'),
                  context.loc.t('기본_기능성_원단', '기본 기능성 원단'),
                  Icons.layers_outlined,
                ),
                SizedBox(width: r.w(8)),
                _fabricTypeBtn(
                  context.loc.t('심리스', '심리스'),
                  context.loc.t('봉제선_없는_심리스', '봉제선 없는 심리스'),
                  Icons.auto_awesome_outlined,
                ),
              ],
            ),
            SizedBox(height: r.h(10)),
          ],

          // ── 구매방식 버튼: 단체주문은 카테고리별 흐름으로 분기 ──
          if (_isGroupOrderProduct(product)) ...[
            GestureDetector(
              onTap: () => _openGroupOrderForm(product),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: r.h(12)),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primaryLight, AppColors.primary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.description_outlined,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(height: r.h(4)),
                    Text(
                      context.loc.t('단체주문하기', '단체주문하기'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      context.loc.t('주문서작성후쇼핑몰결제', '주문서 작성 후 쇼핑몰에서 결제'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: r.sp(10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            GestureDetector(
              onTap: () => _showBuyNowSheet(product),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: r.h(12)),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.shopping_bag_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(height: r.h(4)),
                    Text(
                      loc.readyMadeLabel,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      loc.buyNow,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: r.sp(10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // ── 성별 선택 (단체주문 전용 상품 제외) ──
          if (!_isSingletGroupProduct(product)) ...[
            SizedBox(height: r.h(12)),
            const Divider(height: 1, color: AppColors.surfaceGray),
            SizedBox(height: r.h(10)),
            Text(
              loc.gender,
              style: TextStyle(
                fontSize: r.sp(13),
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: r.h(8)),
            Row(
              children: [
                _inlineGenderBtn(
                  '남',
                  loc.male,
                  isSingletATypeSet ? loc.maleBottomSub : '',
                ),
                SizedBox(width: r.w(8)),
                _inlineGenderBtn(
                  '여',
                  loc.female,
                  isSingletATypeSet ? loc.femaleBottomSub : '',
                ),
              ],
            ),

            // ── 싱글렛 A타입세트: 성별에 따라 하의 길이 1개만 표시 ──
            if (isSingletATypeSet) ...[
              SizedBox(height: r.h(12)),
              const Divider(height: 1, color: AppColors.surfaceGray),
              SizedBox(height: r.h(10)),
              Text(
                loc.bottomLengthTitle,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              SizedBox(height: r.h(8)),
              if (_singletGender == context.loc.t('남', '남')) ...[
                _singletLengthOnlyBtn(
                  label: context.loc.t('5부', '5부'),
                  desc: '~55 cm',
                ),
              ] else ...[
                _singletLengthOnlyBtn(
                  label: context.loc.t('2_5부', '2.5부'),
                  desc: '~30 cm',
                ),
              ],
            ],

            // ── 타이즈: 하의 길이 선택 (전체 옵션) ──
            if (isTaiz) ...[
              SizedBox(height: r.h(12)),
              const Divider(height: 1, color: AppColors.surfaceGray),
              SizedBox(height: r.h(10)),
              Text(
                loc.bottomLengthTitle,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              SizedBox(height: r.h(8)),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: AppConstants.bottomLengths.map((l) {
                  final r = Responsive.of(context);

                  final label = l['label']!;
                  final desc = l['desc']!;
                  final sel = _selectedBottomLength == label;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedBottomLength = label),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(14),
                        vertical: r.h(10),
                      ),
                      decoration: BoxDecoration(
                        color: sel
                            ? AppColors.textPrimary
                            : AppColors.background,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: sel ? AppColors.textPrimary : AppColors.border,
                          width: sel ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: r.sp(13),
                              fontWeight: FontWeight.w800,
                              color: sel ? Colors.white : AppColors.primary,
                            ),
                          ),
                          SizedBox(height: r.h(2)),
                          Text(
                            desc,
                            style: TextStyle(
                              fontSize: r.sp(10),
                              color: sel
                                  ? Colors.white.withValues(alpha: 0.75)
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],

            // ── 트레이닝세트: 9부 고정 표시 칩 ──
            if (showFixedLength9) ...[
              SizedBox(height: r.h(12)),
              const Divider(height: 1, color: AppColors.surfaceGray),
              SizedBox(height: r.h(10)),
              Text(
                loc.bottomLengthTitle,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              SizedBox(height: r.h(8)),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(18),
                  vertical: r.h(10),
                ),
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.textPrimary, width: 2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      loc.productShorter9,
                      style: TextStyle(
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: r.h(2)),
                    Text(
                      loc.fixedLabel,
                      style: TextStyle(
                        fontSize: r.sp(10),
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ], // end if (!_isSingletGroupProduct(product))
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 관리자 전용: 섹션 이미지 업로드 위젯
  // ═══════════════════════════════════════════════════════════
  // 하의길이 참조 이미지 — 남자 / 여자 분리 업로드 섹션
  // ═══════════════════════════════════════════════════════════
  // ── 기본 하의길이 참조 이미지 (이미지 미등록 시 fallback) ──
  static const String _defaultMaleLengthImg =
      'https://firebasestorage.googleapis.com/v0/b/fit-mall.firebasestorage.app/o/section_images%2Flength_male_default.jpg?alt=media';
  // ignore: unused_field
  static const String _defaultFemaleLengthImg =
      'https://firebasestorage.googleapis.com/v0/b/fit-mall.firebasestorage.app/o/section_images%2Flength_female_default.jpg?alt=media';

  Widget _buildGenderLengthImageSection(bool isAdmin) {
    final r = Responsive.of(context);
    // 통합 키 's2_length' 하나로 관리 (남녀 구분 없음)
    final imgs = _sectionImages['s2_length'] ?? [];
    // 기존 남자키 데이터도 폴백으로 사용
    final legacyMale = _sectionImages['s2_length_male'] ?? [];

    // ── 실제 업로드된 이미지 여부 (default fallback 제외)
    final hasUploadedImgs = imgs.isNotEmpty || legacyMale.isNotEmpty;

    final effectiveImgs = imgs.isNotEmpty
        ? imgs
        : (legacyMale.isNotEmpty ? legacyMale : [_defaultMaleLengthImg]);

    // 일반 유저이고 업로드된 이미지가 없으면 섹션 전체 숨김
    if (!isAdmin && !hasUploadedImgs) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAdmin) ...[
          // 관리자: 단일 업로드 섹션
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: r.w(10),
              vertical: r.h(8),
            ),
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.photo_library_rounded,
                  size: 14,
                  color: AppColors.accentStrong,
                ),
                SizedBox(width: r.w(6)),
                Text(
                  loc.productLengthRefImg,
                  style: TextStyle(
                    fontSize: r.sp(12),
                    fontWeight: FontWeight.w800,
                    color: AppColors.accentStrong,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: r.h(10)),
          _buildAdminImageSection(
            's2_length',
            context.loc.t('하의길이_참조_이미지', '하의길이 참조 이미지'),
            isAdmin,
          ),
        ] else ...[
          // 일반 유저: 업로드된 이미지 표시
          _buildStaticImageList(effectiveImgs),
        ],
        // ── 하의길이 순서 및 성별 적용 범위 안내 (업로드된 이미지가 있을 때만)
        if (hasUploadedImgs)
          Container(
            margin: EdgeInsets.fromLTRB(r.w(16), r.h(12), r.w(16), r.h(0)),
            padding: EdgeInsets.fromLTRB(r.w(14), r.h(12), r.w(14), r.h(12)),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 길이 순서 안내
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.straighten_rounded,
                      size: 14,
                      color: AppColors.textSecondary,
                    ),
                    SizedBox(width: r.w(6)),
                    Text(
                      context.loc.t('왼쪽부터', '왼쪽부터'),
                      style: TextStyle(
                        fontSize: r.sp(11),
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final label in [
                            '9부',
                            '5부',
                            '4부',
                            '3부',
                            '2.5부',
                            '숏사각',
                          ])
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: r.w(7),
                                vertical: r.h(2),
                              ),
                              decoration: BoxDecoration(
                                color: label == context.loc.t('숏사각', '숏사각')
                                    ? const Color(0xFFFFF3E0)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: label == context.loc.t('숏사각', '숏사각')
                                      ? const Color(0xFFFF8F00)
                                      : AppColors.border,
                                ),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: r.sp(11),
                                  fontWeight: FontWeight.w600,
                                  color: label == context.loc.t('숏사각', '숏사각')
                                      ? AppColors.accent
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: r.h(10)),
                const Divider(height: 1, color: Color(0xFFE8E8E8)),
                SizedBox(height: r.h(10)),
                // 숏사각 주머니 불가 안내
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(7),
                        vertical: r.h(3),
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3E0),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: const Color(0xFFFF8F00).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        context.loc.t('숏사각', '숏사각'),
                        style: TextStyle(
                          fontSize: r.sp(11),
                          fontWeight: FontWeight.w800,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Text(
                        context.loc.t('주머니_추가_불가', '주머니 추가 불가'),
                        style: TextStyle(
                          fontSize: r.sp(12),
                          color: AppColors.accent,
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: r.h(10)),
                const Divider(height: 1, color: Color(0xFFE8E8E8)),
                SizedBox(height: r.h(10)),
                // 남성 적용 범위
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(7),
                        vertical: r.h(3),
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3F2FD),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        context.loc.t('남성', '남성'),
                        style: TextStyle(
                          fontSize: r.sp(11),
                          fontWeight: FontWeight.w800,
                          color: AppColors.info,
                        ),
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Text(
                        context.loc.t(
                          '9부_5부_4부_3부까지_적용_가능',
                          '9부 · 5부 · 4부 · 3부까지 적용 가능',
                        ),
                        style: TextStyle(
                          fontSize: r.sp(12),
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: r.h(8)),
                // 여성 적용 범위
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(7),
                        vertical: r.h(3),
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFCE4EC),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        context.loc.t('여성', '여성'),
                        style: TextStyle(
                          fontSize: r.sp(11),
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFC62828),
                        ),
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Text(
                        context.loc.t(
                          '9부_5부_4부_3부_2_5부_숏사각까지_적용_가능',
                          '9부 · 5부 · 4부 · 3부 · 2.5부 · 숏사각까지 적용 가능',
                        ),
                        style: TextStyle(
                          fontSize: r.sp(12),
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ── 정적 이미지 리스트 (fallback 포함) ──
  Widget _buildStaticImageList(List<String> imgs) {
    final r = Responsive.of(context);
    if (imgs.isEmpty) return const SizedBox.shrink();
    // 상세 이미지는 하나의 목록으로 유지해야 탭한 이미지의 인덱스를
    // 라이트박스에 전달할 수 있습니다. 기존에는 이미지마다 별도 위젯을
    // 만들면서 onTap 콜백이 빠져 확대 화면에 진입할 수 없었습니다.
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(6)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: _SectionImageSliderWidget(
          imgs: imgs,
          onTap: (index) => _openLightbox(imgs, index),
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildGenderImageHeader({
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
  }) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(10), vertical: r.h(7)),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          SizedBox(width: r.w(6)),
          Text(
            label,
            style: TextStyle(
              fontSize: r.sp(12),
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════

  /// 섹션 이미지 세로 목록 (비로그인/일반 사용자용)
  /// 등록된 이미지 전체를 저장 순서대로 페이지의 세로 흐름에 표시합니다.
  Widget _buildVerticalDesignImages(
    List<String> images,
    bool isAdmin,
    ProductModel product, {
    double displayScale = 0.72,
    double displayHeightScale = 1.08,
    double itemGap = 8,
  }) {
    final r = Responsive.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        // 일반 사용자는 상세 흐름을 빠르게 훑을 수 있도록 축소 표시하고,
        // 이미지를 탭했을 때만 라이트박스에서 원본 크기로 확대합니다.
        final displayWidth = isAdmin ? width : width * displayScale;
        final height = displayWidth * displayHeightScale;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < images.length; i++)
              GestureDetector(
                onTap: () => _showDesignLightbox(images, i),
                child: Stack(
                  children: [
                    Container(
                      width: displayWidth,
                      height: height,
                      margin: EdgeInsets.only(
                        bottom: i == images.length - 1 ? 0 : r.h(itemGap),
                      ),
                      color: Colors.white,
                      child: images[i].startsWith('data:image')
                          ? Image.memory(
                              base64Decode(images[i].split(',').last),
                              width: displayWidth,
                              height: height,
                              fit: BoxFit.contain,
                            )
                          : Image.network(
                              images[i],
                              width: displayWidth,
                              height: height,
                              fit: BoxFit.contain,
                              loadingBuilder: (_, child, progress) =>
                                  progress == null
                                  ? child
                                  : const Center(
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primaryLight,
                                      ),
                                    ),
                              errorBuilder: (_, error, stackTrace) =>
                                  const Center(
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      color: AppColors.border,
                                      size: 28,
                                    ),
                                  ),
                            ),
                    ),
                    Positioned(
                      right: r.w(8),
                      bottom: r.h(16),
                      child: Container(
                        padding: EdgeInsets.all(r.w(4)),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(
                          Icons.zoom_in_rounded,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),
                    if (isAdmin)
                      Positioned(
                        right: r.w(8),
                        top: r.h(8),
                        child: GestureDetector(
                          onTap: () async {
                            final deletedUrl = images[i];
                            final newList = List<String>.from(images)
                              ..removeAt(i);
                            setState(() {
                              if (newList.isEmpty) {
                                _sectionImages.remove('design');
                              } else {
                                _sectionImages['design'] = newList;
                              }
                            });
                            await context
                                .read<ProductProvider>()
                                .updateSectionImages(
                                  product.id,
                                  'design',
                                  newList,
                                );
                            if (deletedUrl.startsWith(
                                  'https://firebasestorage.googleapis.com',
                                ) ||
                                deletedUrl.startsWith(
                                  'https://storage.googleapis.com',
                                )) {
                              StorageService.deleteFile(deletedUrl);
                            }
                          },
                          child: Container(
                            padding: EdgeInsets.all(r.w(4)),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildSectionImageSlider(String sectionKey, {List<String>? images}) {
    final imgs = images ?? _sectionImages[sectionKey] ?? [];
    if (imgs.isEmpty) return const SizedBox.shrink();

    final r = Responsive.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final rawLayouts =
            widget.product.productSettings['sectionImageLayouts'];
        final rawRatio = rawLayouts is Map ? rawLayouts[sectionKey] : null;
        final ratio = rawRatio is num
            ? rawRatio.toDouble().clamp(0.45, 2.8).toDouble()
            : 1.08;
        final height = width * ratio;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < imgs.length; index++)
              GestureDetector(
                onTap: () => _openLightbox(imgs, index),
                child: Container(
                  width: double.infinity,
                  height: height,
                  color: Colors.white,
                  margin: EdgeInsets.only(
                    bottom: index == imgs.length - 1 ? 0 : r.h(8),
                  ),
                  child: imgs[index].startsWith('assets/')
                      ? Image.asset(
                          imgs[index],
                          width: width,
                          height: height,
                          fit: BoxFit.contain,
                        )
                      : NetImage(
                          imgs[index],
                          width: width,
                          height: height,
                          fit: BoxFit.contain,
                          backgroundColor: Colors.white,
                        ),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Map<String, String>> _sectionCardItems(String sectionKey) {
    final raw = widget.product.productSettings['sectionCardItems'];
    final sectionRaw = raw is Map ? raw[sectionKey] : null;
    if (sectionRaw is! List) return const [];
    return sectionRaw
        .whereType<Map>()
        .map(
          (item) => <String, String>{
            'imageUrl': item['imageUrl']?.toString() ?? '',
            'title': item['title']?.toString() ?? '',
            'description': item['description']?.toString() ?? '',
          },
        )
        .where(
          (item) =>
              item['imageUrl']!.isNotEmpty ||
              item['title']!.isNotEmpty ||
              item['description']!.isNotEmpty,
        )
        .toList();
  }

  Widget _buildSectionCardItems(List<Map<String, String>> items) {
    final r = Responsive.of(context);
    return Column(
      children: items.asMap().entries.map((entry) {
        final index = entry.key;
        final item = entry.value;
        final imageUrl = item['imageUrl'] ?? '';
        final itemTitle = item['title']?.trim() ?? '';
        final description = item['description']?.trim() ?? '';
        return Padding(
          padding: EdgeInsets.only(
            bottom: r.h(index == items.length - 1 ? 0 : 12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: r.w(78),
                height: r.w(78),
                padding: EdgeInsets.all(r.w(3)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: AppColors.accent, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Container(
                    color: const Color(0xFFF0F2F6),
                    child: imageUrl.isEmpty
                        ? Icon(
                            Icons.image_outlined,
                            color: AppColors.textHint,
                            size: r.sp(24),
                          )
                        : NetImage(
                            imageUrl,
                            width: r.w(72),
                            height: r.w(72),
                            fit: BoxFit.cover,
                            backgroundColor: const Color(0xFFF0F2F6),
                          ),
                  ),
                ),
              ),
              SizedBox(width: r.w(16)),
              Expanded(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(14),
                    vertical: r.h(13),
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE8EDF2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (itemTitle.isNotEmpty)
                        Text(
                          itemTitle,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: r.sp(14),
                            fontWeight: FontWeight.w800,
                            height: 1.35,
                            letterSpacing: -0.2,
                          ),
                        ),
                      if (itemTitle.isNotEmpty && description.isNotEmpty)
                        SizedBox(height: r.h(4)),
                      Text(
                        description.isEmpty
                            ? (itemTitle.isEmpty ? '구성 안내' : '')
                            : description,
                        style: TextStyle(
                          color: itemTitle.isNotEmpty
                              ? AppColors.textSecondary
                              : AppColors.textPrimary,
                          fontSize: r.sp(itemTitle.isNotEmpty ? 12 : 14),
                          fontWeight: FontWeight.w500,
                          height: 1.55,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  List<String> _sectionFabricWeights(String sectionKey) {
    final raw = widget.product.productSettings['sectionFabricWeights'];
    final sectionRaw = raw is Map ? raw[sectionKey] : null;
    if (sectionRaw is! List) return const [];
    return sectionRaw
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();
  }

  Widget _buildSectionFabricWeights(List<String> weights) {
    final r = Responsive.of(context);
    return Wrap(
      spacing: r.w(8),
      runSpacing: r.h(8),
      children: weights
          .map(
            (weight) => Container(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(13),
                vertical: r.h(9),
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                weight,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  List<Map<String, dynamic>> _sectionConstructionGroups(String sectionKey) {
    final raw = widget.product.productSettings['sectionConstructionGroups'];
    final sectionRaw = raw is Map ? raw[sectionKey] : null;
    if (sectionRaw is! List) return const [];
    return sectionRaw
        .whereType<Map>()
        .map(
          (group) => <String, dynamic>{
            'title': group['title']?.toString() ?? '',
            'items': (group['items'] is List ? group['items'] as List : [])
                .whereType<Map>()
                .map(
                  (item) => <String, String>{
                    'imageUrl': item['imageUrl']?.toString() ?? '',
                    'title': item['title']?.toString() ?? '',
                    'description': item['description']?.toString() ?? '',
                  },
                )
                .where(
                  (item) =>
                      item['imageUrl']!.isNotEmpty ||
                      item['title']!.trim().isNotEmpty ||
                      item['description']!.trim().isNotEmpty,
                )
                .toList(),
          },
        )
        .where((group) => (group['items'] as List).isNotEmpty)
        .toList();
  }

  Widget _buildSectionConstructionGroups(List<Map<String, dynamic>> groups) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: groups.asMap().entries.map((groupEntry) {
        final group = groupEntry.value;
        final title = group['title']?.toString().trim() ?? '';
        final englishTitle = title == '원단 무게'
            ? 'FABRIC WEIGHT'
            : title == '봉제 마감'
            ? 'SEWING FINISH'
            : '';
        final items = (group['items'] as List).cast<Map<String, String>>();
        return Padding(
          padding: EdgeInsets.only(
            bottom: r.h(groupEntry.key == groups.length - 1 ? 0 : 28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title.isNotEmpty) ...[
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: r.sp(22),
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                if (englishTitle.isNotEmpty) ...[
                  SizedBox(height: r.h(4)),
                  Text(
                    englishTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textHint,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
                SizedBox(height: r.h(14)),
              ],
              ...items.asMap().entries.map((itemEntry) {
                final item = itemEntry.value;
                final imageUrl = item['imageUrl'] ?? '';
                final itemTitle = item['title']?.trim() ?? '';
                final description = item['description']?.trim() ?? '';
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: r.h(itemEntry.key == items.length - 1 ? 0 : 12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: r.w(116),
                        height: r.w(116),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F7F8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.32),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.10),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: imageUrl.isEmpty
                            ? Icon(
                                Icons.image_outlined,
                                color: AppColors.textHint,
                                size: r.sp(28),
                              )
                            : NetImage(
                                imageUrl,
                                fit: BoxFit.cover,
                                backgroundColor: const Color(0xFFF3F7F8),
                              ),
                      ),
                      SizedBox(width: r.w(14)),
                      Expanded(
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: r.w(14),
                            vertical: r.h(12),
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FBFC),
                            border: const Border(
                              left: BorderSide(
                                color: AppColors.primary,
                                width: 3,
                              ),
                              top: BorderSide(color: Color(0xFFD7E2E6)),
                              right: BorderSide(color: Color(0xFFD7E2E6)),
                              bottom: BorderSide(color: Color(0xFFD7E2E6)),
                            ),
                            borderRadius: const BorderRadius.all(
                              Radius.circular(8),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (itemTitle.isNotEmpty)
                                Text(
                                  itemTitle,
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: r.sp(15),
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                  ),
                                ),
                              if (description.isNotEmpty) ...[
                                if (itemTitle.isNotEmpty)
                                  SizedBox(height: r.h(5)),
                                Text(
                                  description,
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: r.sp(11.5),
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
      }).toList(),
    );
  }

  /// 공통 라이트박스 오픈 (섹션 이미지용)
  void _openLightbox(List<String> imgs, int initialIndex) {
    showImageLightbox(context, imgs, initialIndex: initialIndex);
  }

  // ═══════════════════════════════════════════════════════════

  /// 관리자용 섹션 이미지 표시 + 업로드 버튼
  Widget _buildAdminImageSection(
    String sectionKey,
    String sectionLabel,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    final imgs = _sectionImages[sectionKey] ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 관리자 업로드 버튼
        if (isAdmin) _buildAdminUploadButton(sectionKey, sectionLabel, imgs),

        // 이미지 목록 (관리자: 드래그 순서변경 가능)
        if (imgs.isNotEmpty) ...[
          if (isAdmin) ...[
            // 관리자용 안내 텍스트
            Padding(
              padding: EdgeInsets.only(top: r.h(6), bottom: r.h(4)),
              child: Row(
                children: [
                  const Icon(
                    Icons.drag_indicator_rounded,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                  SizedBox(width: r.w(4)),
                  Text(
                    loc.dragToReorder,
                    style: TextStyle(
                      fontSize: r.sp(11),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            // ReorderableListView — 드래그 순서 변경
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                final newList = List<String>.from(imgs);
                final item = newList.removeAt(oldIndex);
                newList.insert(newIndex, item);
                // UI 즉시 반영 (먼저)
                setState(() => _sectionImages[sectionKey] = newList);
                // 백그라운드 저장 (나중에)
                context.read<ProductProvider>().updateSectionImages(
                  widget.product.id,
                  sectionKey,
                  newList,
                );
              },
              children: imgs.asMap().entries.map((e) {
                // ignore: unused_local_variable
                final r = Responsive.of(context);
                final i = e.key;
                final url = e.value;
                return _buildReorderableImageItem(
                  key: ValueKey('$sectionKey-$i-$url'),
                  url: url,
                  index: i,
                  sectionKey: sectionKey,
                  imgs: imgs,
                  isAdmin: isAdmin,
                  onTap: () => _openLightbox(imgs, i),
                );
              }).toList(),
            ),
          ] else ...[
            // 일반 사용자: 일반 표시 (탭 → 라이트박스)
            ...imgs.asMap().entries.map((e) {
              final i = e.key;
              final url = e.value;
              return _buildImageItem(
                url: url,
                onTap: () => _openLightbox(imgs, i),
              );
            }),
          ],
        ],
      ],
    );
  }

  // 드래그 가능한 이미지 아이템 (관리자)
  Widget _buildReorderableImageItem({
    required Key key,
    required String url,
    required int index,
    required String sectionKey,
    required List<String> imgs,
    required bool isAdmin,
    VoidCallback? onTap,
  }) {
    final r = Responsive.of(context);
    return Padding(
      key: key,
      padding: EdgeInsets.only(bottom: r.h(8)),
      child: Stack(
        children: [
          // 이미지
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 드래그 핸들
              Padding(
                padding: EdgeInsets.only(top: r.h(4), right: r.w(6)),
                child: ReorderableDragStartListener(
                  index: index,
                  child: const Icon(
                    Icons.drag_indicator_rounded,
                    size: 22,
                    color: AppColors.textHint,
                  ),
                ),
              ),
              // 이미지 본체 (탭 → 라이트박스)
              Expanded(
                child: GestureDetector(
                  onTap: onTap,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    // _SectionImageSliderWidget으로 높이 자동 측정 (height:null 버그 방지)
                    child: _SectionImageSliderWidget(imgs: [url]),
                  ),
                ),
              ),
            ],
          ),
          // 삭제 버튼 (관리자)
          if (isAdmin)
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: () async {
                  final deletedUrl = imgs[index];
                  final newList = List<String>.from(imgs)..removeAt(index);
                  // UI 즉시 반영 (먼저)
                  setState(() {
                    if (newList.isEmpty) {
                      _sectionImages.remove(sectionKey);
                    } else {
                      _sectionImages[sectionKey] = newList;
                    }
                  });
                  // 백그라운드 저장 (나중에)
                  context.read<ProductProvider>().updateSectionImages(
                    widget.product.id,
                    sectionKey,
                    newList,
                  );
                  // Firebase Storage URL이면 Storage에서도 삭제
                  if (deletedUrl.startsWith(
                        'https://firebasestorage.googleapis.com',
                      ) ||
                      deletedUrl.startsWith('https://storage.googleapis.com')) {
                    StorageService.deleteFile(deletedUrl);
                  }
                },
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // 일반 이미지 아이템 (비관리자, 탭 → 라이트박스)
  Widget _buildImageItem({required String url, VoidCallback? onTap}) {
    final r = Responsive.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(bottom: r.h(8)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          // _SectionImageSliderWidget으로 높이 자동 측정 (height:null 버그 방지)
          child: _SectionImageSliderWidget(imgs: [url]),
        ),
      ),
    );
  }

  Widget _buildAdminUploadButton(
    String sectionKey,
    String sectionLabel,
    List<String> existingImgs,
  ) {
    final r = Responsive.of(context);
    return GestureDetector(
      onTap: () => _pickAndUploadImages(sectionKey, sectionLabel, existingImgs),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: r.h(14)),
        margin: EdgeInsets.only(top: r.h(8)),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: 0.35),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.add_photo_alternate_outlined,
              size: 20,
              color: AppColors.primary,
            ),
            SizedBox(width: r.w(8)),
            Text(
              existingImgs.isEmpty
                  ? '[관리자] $sectionLabel 이미지 업로드'
                  : '[관리자] $sectionLabel 이미지 추가 (현재 ${existingImgs.length}장)',
              style: TextStyle(
                fontSize: r.sp(13),
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 파일 선택 → Base64 변환 → 자동 저장 ──
  Future<void> _pickAndUploadImages(
    String sectionKey,
    String sectionLabel,
    List<String> existingImgs,
  ) async {
    final r = Responsive.of(context);

    final picker = ImagePicker();

    // 1) 이미지 선택
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: r.w(20),
              height: 20,
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            SizedBox(width: r.w(12)),
            Text(loc.fileSelecting),
          ],
        ),
        duration: const Duration(seconds: 60),
        backgroundColor: AppColors.primary,
      ),
    );

    List<XFile> pickedFiles = [];
    try {
      pickedFiles = await picker.pickMultiImage(
        imageQuality: 85,
        maxWidth: 1200,
        maxHeight: 1200,
      );
    } catch (_) {}

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (pickedFiles.isEmpty) return;

    // 2) 업로드 중 스낵바
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: r.w(20),
              height: 20,
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            SizedBox(width: r.w(12)),
            Text('${pickedFiles.length}장 업로드 중... (잠시 기다려 주세요)'),
          ],
        ),
        duration: const Duration(seconds: 120),
        backgroundColor: AppColors.primary,
      ),
    );

    try {
      final r = Responsive.of(context);

      // 3) Firebase Storage 업로드 → 다운로드 URL 획득
      final productId = widget.product.id;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final newUrls = <String>[];

      for (int i = 0; i < pickedFiles.length; i++) {
        final file = pickedFiles[i];
        try {
          final bytes = await file.readAsBytes();
          final ext = file.name.toLowerCase().split('.').last;
          final fileName = '${ts}_$i.$ext';
          final url = await StorageService.uploadSectionImage(
            productId: productId,
            sectionKey: sectionKey,
            bytes: bytes,
            fileName: fileName,
          );
          if (url.isNotEmpty) newUrls.add(url);
        } catch (_) {
          /* 개별 파일 실패 시 스킵 */
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      if (newUrls.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.loc.t(
                '업로드 실패 Firebase Storage 저장에 실패했습니다',
                '업로드 실패: Firebase Storage 저장에 실패했습니다.',
              ),
            ),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      // 4) 기존 이미지(URL)에 새 URL 추가
      // _sectionImages에서 최신값 참조 (함수 호출 시점 스냅샷 대신 현재 상태 사용)
      final currentImgs = _sectionImages[sectionKey] ?? [];
      final finalUrls = [...currentImgs, ...newUrls];

      // 5) Firestore 저장 중 스낵바
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: r.w(20),
                height: 20,
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: r.w(12)),
              Text('$sectionLabel Firestore 저장 중...'),
            ],
          ),
          duration: const Duration(seconds: 30),
          backgroundColor: AppColors.primary,
        ),
      );

      // 6) Firestore 자동 저장
      final ok = await context.read<ProductProvider>().updateSectionImages(
        productId,
        sectionKey,
        finalUrls,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.loc.t(
                'Firestore_저장_실패_잠시_후_다시_시도해_주세요',
                'Firestore 저장 실패. 잠시 후 다시 시도해 주세요.',
              ),
            ),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      // 7) UI 즉시 반영
      setState(() => _sectionImages[sectionKey] = List<String>.from(finalUrls));

      // 8) 완료 스낵바
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Colors.white,
                size: 18,
              ),
              SizedBox(width: r.w(10)),
              Text('$sectionLabel 이미지 ${newUrls.length}장 저장 완료'),
            ],
          ),
          duration: const Duration(seconds: 2),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.loc.t('저장 실패 _', '저장 실패: $e')),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  // ── 선택된 이미지 미리보기 + 최종 저장 다이얼로그 (레거시 - 더 이상 사용 안함) ──
  // ignore: unused_element
  void _showPickedImagesPreview(
    String sectionKey,
    String sectionLabel,
    List<String> existingImgs,
    List<XFile> pickedFiles,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickedImagesSheet(
        productId: widget.product.id,
        sectionKey: sectionKey,
        sectionLabel: sectionLabel,
        existingImgs: existingImgs,
        pickedFiles: pickedFiles,
        onSave: (finalUrls) async {
          await context.read<ProductProvider>().updateSectionImages(
            widget.product.id,
            sectionKey,
            finalUrls,
          );
          if (!mounted) return;
          setState(() {
            if (finalUrls.isEmpty) {
              _sectionImages.remove(sectionKey);
            } else {
              _sectionImages[sectionKey] = finalUrls;
            }
          });
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$sectionLabel 이미지 ${finalUrls.length}장이 저장되었습니다'),
              backgroundColor: AppColors.primary,
            ),
          );
        },
        onDeleteAll: () async {
          await context.read<ProductProvider>().updateSectionImages(
            widget.product.id,
            sectionKey,
            [],
          );
          if (!mounted) return;
          setState(() => _sectionImages.remove(sectionKey));
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(loc.productSectionDeleted(sectionLabel)),
              backgroundColor: AppColors.warning,
            ),
          );
        },
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 섹션 0: 디자인 이미지 (관리자 업로드)
  // ═══════════════════════════════════════════════════════════
  // 디자인 이미지 셀린 (카테고리 위 인라인, 확대 가능)
  // ═══════════════════════════════════════════════════════════
  // 별도 섹션 렌더링은 비활성화했지만 기존 업로드 데이터 호환을 위해 유지합니다.
  // ignore: unused_element
  Widget _buildDesignImageSection(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final imgs = _sectionImages['design'] ?? [];
    // 레거시 design 키는 섹션관리 카탈로그에 등록된 경우에만 고객에게
    // 표시합니다. 섹션관리 밖의 기본 디자인 영역은 더 이상 노출하지 않습니다.
    if (!isAdmin &&
        (!_sectionCatalogLoaded ||
            !_activeSectionKeys.contains('design') ||
            imgs.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAdmin)
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), 0, r.w(16), r.h(6)),
            child: Text(
              '섹션 0',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: r.sp(11),
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
              ),
            ),
          ),
        // ── 헤더 행 (라벨 + AI 배지 + 관리자 업로드 버튼) ──
        Row(
          children: [
            Container(
              width: 3,
              height: 16,
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(width: r.w(8)),
            Text(
              context.loc.t('디자인_이미지', '디자인 이미지'),
              style: TextStyle(
                fontSize: r.sp(13),
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
                letterSpacing: -0.2,
              ),
            ),
            if (isAdmin) ...[
              SizedBox(width: r.w(8)),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(6),
                  vertical: r.h(2),
                ),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  context.loc.t('관리자', '관리자'),
                  style: TextStyle(
                    fontSize: r.sp(9),
                    color: AppColors.primaryLight,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              // 업로드 버튼
              GestureDetector(
                onTap: () => _pickAndUploadImages(
                  'design',
                  context.loc.t('디자인_이미지', '디자인 이미지'),
                  imgs,
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(10),
                    vertical: r.h(5),
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_photo_alternate_outlined,
                        color: Colors.white,
                        size: 14,
                      ),
                      SizedBox(width: r.w(4)),
                      Text(
                        imgs.isEmpty
                            ? context.loc.t('이미지_업로드', '이미지 업로드')
                            : '${context.loc.t('이미지_추가', '이미지 추가')} (${imgs.length}장)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: r.sp(11),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: r.h(10)),

        // ── 이미지가 있을 때: 등록 순서대로 세로 나열 ──
        if (imgs.isNotEmpty) _buildVerticalDesignImages(imgs, isAdmin, product),

        // ── 이미지 없을 때 관리자 안내 ──
        if (imgs.isEmpty && isAdmin)
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: r.h(16)),
            decoration: BoxDecoration(
              color: AppColors.primaryLight.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.primaryLight.withValues(alpha: 0.2),
                style: BorderStyle.solid,
              ),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.image_outlined,
                  size: 28,
                  color: Color(0xFF9E9E9E),
                ),
                SizedBox(height: r.h(6)),
                Text(
                  context.loc.t('디자인_이미지를_업로드하세요', '디자인 이미지를 업로드하세요'),
                  style: TextStyle(
                    fontSize: r.sp(12),
                    color: const Color(0xFF9E9E9E),
                  ),
                ),
              ],
            ),
          ),

        SizedBox(height: r.h(14)),
        const Divider(height: 1, color: AppColors.surfaceGray),
        SizedBox(height: r.h(14)),
      ],
    );
  }

  /// 디자인이미지 전용 라이트박스
  void _showDesignLightbox(List<String> imgs, int initialIndex) {
    showImageLightbox(context, imgs, initialIndex: initialIndex);
  }

  // ═══════════════════════════════════════════════════════════
  // 섹션 1: PERFORMANCE — 탑텐 스타일 모노크롬 특징 리스트
  // ═══════════════════════════════════════════════════════════
  // ── 골지 타이즈 소재 행 반환 (나일론 75% / 라이크라 25%) ──
  // ignore: unused_element
  List<String>? _getGoljiTaizFiberRow() {
    switch (loc.language) {
      case AppLanguage.english:
        return ['Golgi Tights (Bottom)', 'Nylon 75%', 'Lycra 25%'];
      case AppLanguage.japanese:
        return ['ゴルジタイツ (下)', 'ナイロン 75%', 'ライクラ 25%'];
      case AppLanguage.chinese:
        return ['罗纹紧身裤 (下衣)', '尼龙 75%', '莱卡 25%'];
      case AppLanguage.mongolian:
        return ['Голжи хачиг (Доод)', 'Нейлон 75%', 'Лайкра 25%'];
      default:
        return ['골지 타이즈 (하의)', '나일론 75%', context.loc.t('라이크라 25', '라이크라 25%')];
    }
  }

  // ── 싱글렛 상의 소재 행 반환 (폴리에스터 92% / 라이크라 8%) ──
  // ignore: unused_element
  List<String>? _getSingletTopFiberRow() {
    // 언어별로 싱글렛 상의 소재 행 반환
    switch (loc.language) {
      case AppLanguage.english:
        return ['Singlet (Top)', 'Polyester 92%', 'Lycra 8%'];
      case AppLanguage.japanese:
        return ['シングレット (上)', 'ポリエステル 92%', 'ライクラ 8%'];
      case AppLanguage.chinese:
        return ['背心 (上衣)', '聚酯纤维 92%', '莱卡 8%'];
      case AppLanguage.mongolian:
        return ['Сингэлет (Дээд)', 'Полиэстер 92%', 'Лайкра 8%'];
      default:
        return ['싱글렛 상의', '폴리에스터 92%', context.loc.t('라이크라 8', '라이크라 8%')];
    }
  }

  // ── 공통: 섹션 헤더 배너 (검정 배경 + 영문 대제목 + 한글 서브) ──
  Widget _sectionHeaderBanner({
    String? sectionKey,
    required String engTitle,
    required String engSub,
    required String korSub,
    // ignore: unused_element_parameter
    Color textColor = Colors.white,
  }) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(34), r.w(20), r.h(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1, color: AppColors.textPrimary),
          SizedBox(height: r.h(16)),
          Text(
            engSub,
            style: TextStyle(
              fontSize: r.sp(10),
              fontWeight: FontWeight.w900,
              color: AppColors.accent,
              letterSpacing: 1.35,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            engTitle,
            style: TextStyle(
              fontSize: r.sp(26),
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
              letterSpacing: -0.5,
              height: 1.1,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            (sectionKey != null &&
                    (_sectionDescriptions[sectionKey]?.isNotEmpty ?? false))
                ? _sectionDescriptions[sectionKey]!
                : korSub,
            style: TextStyle(
              fontSize: r.sp(11),
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w400,
              letterSpacing: 0.2,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 리미티드 싱글렛 전용 에디토리얼 상세페이지
  // 기성품 싱글렛 단품에만 적용하며, 단체주문 상품에는 표시하지 않습니다.
  // ═══════════════════════════════════════════════════════════
  // ignore: unused_element
  bool _isLimitedSinglet(ProductModel product) {
    // 200명 한정 전용 상세페이지는 더 이상 사용하지 않습니다.
    return false;
  }

  String _limitedSingletMaterial(ProductModel product) {
    return _materialTextForProduct(product);
  }

  /// 싱글렛·싱글렛세트 상세페이지에 타입과 색상 변경 안내를 표시합니다.
  // ignore: unused_element
  Widget _buildSingletTypeAndColorGuide() {
    final r = Responsive.of(context);
    final typeRows = [
      (loc.singletTypeA, loc.singletTypeADesc),
      (loc.singletTypeB, loc.singletTypeBDesc),
    ];
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(8), r.w(16), r.h(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SINGLET TYPE GUIDE',
            style: TextStyle(
              color: AppColors.textHint,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          SizedBox(height: r.h(6)),
          Text(
            '싱글렛 타입 안내',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(20),
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          SizedBox(height: r.h(12)),
          Row(
            children: typeRows
                .map(
                  (row) => Expanded(
                    child: Container(
                      margin: EdgeInsets.only(
                        right: row == typeRows.first ? r.w(8) : 0,
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(12),
                        vertical: r.h(14),
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.$1,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: r.sp(14),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: r.h(4)),
                          Text(
                            row.$2,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: r.sp(12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          SizedBox(height: r.h(18)),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              _singletColorChangeGuideAsset,
              width: double.infinity,
              fit: BoxFit.contain,
              semanticLabel: '싱글렛 색상 변경 및 HEX 색상코드 전달 안내',
            ),
          ),
        ],
      ),
    );
  }

  /// 모든 상품에 공통 적용하는 에디토리얼 상세페이지 래퍼입니다.
  /// 섹션관리와 고객 상세페이지가 항상 같은 제목·설명·이미지·순서를
  /// 사용하도록 관리자 콘텐츠 카탈로그를 단일 원본으로 사용합니다.
  Widget _buildEditorialProductDetail(ProductModel product, bool isAdmin) {
    // 상품 유형별 레거시 레이아웃은 모두 제거하고, 모든 상품이
    // 동일한 새 롱폼 순서를 사용합니다.
    return _buildFreshLongformDetail(product, isAdmin);
  }

  Widget _buildMobileQuickJumpButton() {
    return Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(24),
      elevation: 4,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () {
          showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  const ListTile(
                    title: Text(
                      '상세 빠른 이동',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  for (final entry in const [
                    ('사이즈표', 'size'),
                    ('세탁 안내', 'washing'),
                    ('배송·교환·환불 안내', 'shipping'),
                  ])
                    ListTile(
                      leading: const Icon(Icons.arrow_downward_rounded),
                      title: Text(entry.$1),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        final target =
                            _mobileDetailSectionKeys[entry.$2]?.currentContext;
                        if (target != null) {
                          Scrollable.ensureVisible(
                            target,
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                            alignment: 0.08,
                          );
                        }
                      },
                    ),
                ],
              ),
            ),
          );
        },
        child: const Padding(
          padding: EdgeInsets.all(13),
          child: Icon(
            Icons.format_list_bulleted_rounded,
            color: Colors.white,
            size: 21,
          ),
        ),
      ),
    );
  }

  Widget _mobileAnchor(String id, Widget child) {
    final key = _mobileDetailSectionKeys.putIfAbsent(id, GlobalKey.new);
    return KeyedSubtree(key: key, child: child);
  }

  /// 영상형 상품 상세페이지의 단일 원본 템플릿입니다.
  ///
  /// 상품별로 실제 등록된 이미지와 관리자 섹션 데이터만 표시하고,
  /// 색상 안내 섹션은 의도적으로 포함하지 않습니다. 사이즈표·세탁·후기
  /// 영역은 이 본문 아래의 공통 영역에서 한 번만 렌더링합니다.
  Widget _buildFreshLongformDetail(ProductModel product, bool isAdmin) {
    const uploadSections = <({String title, String key, List<String> aliases})>[
      (
        title: '디자인 이미지',
        key: 'design_image',
        aliases: ['design', 'singlet_hero', 'pattern_guide'],
      ),
      (title: '원단 종류', key: 'fabric_type', aliases: ['fabric_guide']),
      (
        title: '원단 무게 및 특징',
        key: 'fabric_weight',
        aliases: ['quick_spec_guide', 'fabric_guide'],
      ),
      (title: '봉제 특징', key: 'sewing', aliases: ['custom_process']),
      (title: '실 제품 사진', key: 'product_photo', aliases: ['product']),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < uploadSections.length; i++)
          _buildAdminControlledLongformSection(
            canonicalKey: uploadSections[i].key,
            title: uploadSections[i].title,
            aliases: uploadSections[i].aliases,
            sectionNumber: i + 1,
            isAdmin: isAdmin,
          ),
        _mobileAnchor(
          'size',
          _buildTitledOriginalDetailSection(
            '사이즈표',
            _buildSection6SizeChart(product, isAdmin),
            sectionNumber: 6,
          ),
        ),
        _mobileAnchor(
          'washing',
          _buildTitledOriginalDetailSection(
            '세탁 안내',
            _buildWashingTipSection(product),
            sectionNumber: 7,
          ),
        ),
        _buildTitledOriginalDetailSection(
          '판매자안내',
          _buildOriginalFixedDetailAsset(_fixedSingletDetailAssets[7]),
          sectionNumber: 8,
        ),
        _buildTitledOriginalDetailSection(
          '고객센터',
          _buildOriginalFixedDetailAsset(_fixedSingletDetailAssets[8]),
          sectionNumber: 9,
        ),
        _mobileAnchor(
          'shipping',
          _buildTitledOriginalDetailSection(
            '배송 교환 환불 안내',
            _buildShippingReturnNotice(product),
            sectionNumber: 10,
          ),
        ),
      ],
    );
  }

  Widget _buildTitledOriginalDetailSection(
    String title,
    Widget content, {
    required int sectionNumber,
  }) {
    final r = Responsive.of(context);
    return Container(
      color: const Color(0xFFF7F8F8),
      padding: EdgeInsets.fromLTRB(r.w(12), r.h(14), r.w(12), r.h(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildLongformSectionHeader(
            title: title,
            sectionNumber: sectionNumber,
          ),
          Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(r.w(12), r.h(10), r.w(12), r.h(12)),
            child: content,
          ),
        ],
      ),
    );
  }

  Widget _buildLongformSectionHeader({
    required String title,
    required int sectionNumber,
  }) {
    final r = Responsive.of(context);
    final headerTitleSize = r.isNarrowMobile ? 18.0 : 21.0;
    return Container(
      padding: EdgeInsets.fromLTRB(
        r.contentGutter,
        r.h(18),
        r.contentGutter,
        r.h(16),
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.accent, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            sectionNumber.toString().padLeft(2, '0'),
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(12),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
            ),
          ),
          SizedBox(width: r.w(12)),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: r.sp(headerTitleSize),
                fontWeight: FontWeight.w900,
                height: 1.2,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOriginalFixedDetailAsset(String asset) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        asset,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildAdminControlledLongformSection({
    required String canonicalKey,
    required String title,
    required List<String> aliases,
    required int sectionNumber,
    required bool isAdmin,
  }) {
    final storedKey = <String>[
      canonicalKey,
      ...aliases,
    ].firstWhere(_sectionImages.containsKey, orElse: () => canonicalKey);
    final images = _sectionImages[storedKey] ?? const <String>[];
    final r = Responsive.of(context);

    return Container(
      color: const Color(0xFFF7F8F8),
      padding: EdgeInsets.fromLTRB(r.w(12), r.h(14), r.w(12), r.h(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildLongformSectionHeader(
            title: title,
            sectionNumber: sectionNumber,
          ),
          Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(r.w(12), r.h(10), r.w(12), r.h(12)),
            child: isAdmin
                ? _buildAdminImageSection(storedKey, title, true)
                : images.isNotEmpty
                ? Padding(
                    padding: EdgeInsets.only(top: r.h(6)),
                    child: _buildSectionImageSlider(storedKey, images: images),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildFreshLongformIntro(ProductModel product) {
    final r = Responsive.of(context);
    final category = product.middleCategory.trim().isNotEmpty
        ? product.middleCategory.trim()
        : product.category.trim().isNotEmpty
        ? product.category.trim()
        : 'SPORTSWEAR';
    final description = product.description.trim().isNotEmpty
        ? product.description.trim()
        : '제품의 디자인, 소재, 사이즈와 구매 전 안내사항을 순서대로 확인해 주세요.';

    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(34), r.w(20), r.h(30)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'NEXTR / $category',
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
          SizedBox(height: r.h(12)),
          Text(
            'PRODUCT\nDETAIL',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(30),
              fontWeight: FontWeight.w900,
              height: 0.98,
              letterSpacing: -1.4,
            ),
          ),
          SizedBox(height: r.h(16)),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: r.h(14)),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(14),
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }

  /// RUNFLEX 참고 시안의 흐름을 모든 상품 상세페이지에 적용합니다.
  /// 실제 카피·가격·원단·사이즈·이미지는 관리자에서 상품별로 저장한
  /// 섹션 데이터만 사용하며, 저장되지 않은 상품은 기존 관리 섹션으로
  /// 폴백해 빈 템플릿이 고객에게 노출되지 않도록 합니다.
  Widget _buildRunflexDetail(ProductModel product, bool isAdmin) {
    if (!isAdmin && !_sectionCatalogLoaded) {
      return const SizedBox.shrink();
    }

    const runflexOrder = <String>[
      'singlet_hero',
      'pattern_guide',
      'fabric_guide',
      'custom_process',
      'quick_spec_guide',
      'size_guide',
      'washing_guide',
      'seller_notice',
      'customer_center',
      'reviews_questions',
      'delivery_notice',
    ];
    final registeredKeys = _sectionOrder
        .where((key) => key != 's6' && !runflexOrder.contains(key))
        .toList();
    final orderedKeys = <String>[...runflexOrder, ...registeredKeys];
    final visibleKeys = orderedKeys
        .where(
          (key) =>
              !_sectionCatalogConfigured ||
              _activeSectionKeys.contains(key) ||
              (_isGroupOrderGuideProduct(product) &&
                  (runflexOrder.contains(key) || key == 'singlet_hero')) ||
              (key == 'pattern_guide' && _isSeamlessProduct(product)),
        )
        .toList();
    final sections = <Widget>[];
    for (final key in visibleKeys) {
      final section = _buildManagedOnlySection(key, isAdmin);
      if (section != null) sections.add(section);
    }

    if (sections.isEmpty) {
      return _buildManagedOnlyEditorial(product, isAdmin);
    }

    final description = product.description.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_buildSportswearLeadHeader(product, description), ...sections],
    );
  }

  /// 기존 싱글렛 상세 레이아웃에 포함되지 않은 사용자 정의 섹션을 표시합니다.
  /// 기본 섹션은 기존 화면에서 이미 렌더링하므로 중복 표시하지 않습니다.
  // ignore: unused_element
  Widget _buildAdditionalRegisteredSections(bool isAdmin) {
    const legacySectionKeys = <String>{
      's1',
      's2',
      's2_seamless',
      's2_fiber',
      's2_fabric_extra',
      's2_length',
      's2_length_male',
      's2_length_female',
      's3',
      's4',
      's5',
      's6',
    };
    final sections = _sectionOrder
        .where((key) => !legacySectionKeys.contains(key))
        .where(
          (key) =>
              _activeSectionKeys.isEmpty || _activeSectionKeys.contains(key),
        )
        .map((key) => _buildManagedOnlySection(key, isAdmin))
        .whereType<Widget>()
        .toList();
    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  /// 상세페이지의 관리 대상 콘텐츠는 섹션관리에서 활성화되고 저장된
  /// 제목·설명·이미지만 표시합니다. 기존 기본 에디토리얼 문구와
  /// 상품 유형별 하드코딩 템플릿은 고객 화면에서 사용하지 않습니다.
  Widget _buildManagedOnlyEditorial(ProductModel product, bool isAdmin) {
    if (!isAdmin && !_sectionCatalogLoaded) {
      return const SizedBox.shrink();
    }
    final visibleKeys = _sectionOrder
        .where((key) => key != 's6') // 사이즈표는 별도 공통 영역에서 유지
        .where(
          (key) =>
              !_sectionCatalogConfigured ||
              _activeSectionKeys.contains(key) ||
              (_isGroupOrderGuideProduct(product) && key == 'singlet_hero') ||
              (key == 'pattern_guide' && _isSeamlessProduct(product)),
        )
        .toList();
    final sections = <Widget>[];
    for (final key in visibleKeys) {
      final section = _buildManagedOnlySection(key, isAdmin);
      if (section != null) sections.add(section);
    }

    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  Widget _buildSportswearLeadHeader(ProductModel product, String description) {
    final r = Responsive.of(context);
    final isSportswearGuide = _isGroupOrderGuideProduct(product);
    final categoryLabel = product.middleCategory.trim().isNotEmpty
        ? product.middleCategory.trim()
        : product.category.trim().isNotEmpty
        ? product.category.trim()
        : '상품';
    final leadDescription = description.isEmpty
        ? isSportswearGuide
              ? '싱글렛 패턴과 원단·봉제 마감을 확인하고\n단체주문 제작 사양을 선택해보세요.'
              : '상품의 디자인과 소재, 사이즈 및 구매 전 안내사항을 확인해보세요.'
        : description;
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(42), r.w(20), r.h(34)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'FABRIC & CONSTRUCTION · 05',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: r.sp(10),
                fontWeight: FontWeight.w900,
                letterSpacing: 2.0,
              ),
            ),
          ),
          SizedBox(height: r.h(7)),
          Center(
            child: Text(
              'NEXTR DETAIL PAGE',
              style: TextStyle(
                color: AppColors.textHint,
                fontSize: r.sp(9),
                fontWeight: FontWeight.w700,
                letterSpacing: 2.2,
              ),
            ),
          ),
          SizedBox(height: r.h(24)),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: r.sp(27),
                fontWeight: FontWeight.w900,
                height: 1.15,
                letterSpacing: -1.1,
              ),
              children: [
                TextSpan(text: isSportswearGuide ? '싱글렛 ' : '$categoryLabel '),
                TextSpan(
                  text: isSportswearGuide ? '제작사양안내' : '상품 상세안내',
                  style: const TextStyle(color: AppColors.accent),
                ),
              ],
            ),
          ),
          SizedBox(height: r.h(15)),
          Text(
            leadDescription,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(13),
              height: 1.7,
            ),
          ),
          if (isSportswearGuide) ...[
            SizedBox(height: r.h(24)),
            _buildSportswearMarketingChoices(),
            SizedBox(height: r.h(12)),
            Text(
              '구매 전 확인: 원단 무게·봉제 방식에 따라 질감, 비침, 착용감이 달라질 수 있습니다. 색상은 모니터 환경에 따라 실제와 다르게 보일 수 있습니다.',
              style: TextStyle(
                color: AppColors.textHint,
                fontSize: r.sp(11),
                height: 1.55,
              ),
            ),
          ],
          SizedBox(height: r.h(28)),
          const Divider(height: 1, color: AppColors.border),
        ],
      ),
    );
  }

  Widget _buildSportswearMarketingChoices() {
    final r = Responsive.of(context);
    const choices = <({String title, String detail})>[
      (title: '패턴', detail: 'A / B TYPE'),
      (title: '원단', detail: '80g / 90g'),
      (title: '봉제', detail: '심리스 / 일반'),
      (title: '사이즈', detail: '실측표'),
    ];
    return Row(
      children: choices
          .map(
            (choice) => Expanded(
              child: Container(
                margin: EdgeInsets.only(
                  right: choice == choices.last ? 0 : r.w(7),
                ),
                padding: EdgeInsets.only(top: r.h(9)),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.accent, width: 2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      choice.title,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: r.sp(12),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: r.h(3)),
                    Text(
                      choice.detail,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: r.sp(10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildSportswearSectionHeader(
    String title,
    String englishTitle, {
    String? description,
  }) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                  letterSpacing: -0.8,
                ),
              ),
            ),
            SizedBox(width: r.w(12)),
            Flexible(
              child: Text(
                englishTitle,
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: r.sp(10),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: r.h(14)),
        const Divider(height: 1, color: AppColors.border),
        if (description != null && description.trim().isNotEmpty) ...[
          SizedBox(height: r.h(13)),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(13),
              height: 1.65,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSportswearImage(String imageUrl, {double? height}) {
    final r = Responsive.of(context);
    final image = imageUrl.startsWith('assets/')
        ? Image.asset(
            imageUrl,
            width: double.infinity,
            height: height,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          )
        : NetImage(
            imageUrl,
            width: double.infinity,
            height: height,
            fit: BoxFit.contain,
            backgroundColor: Colors.white,
          );
    return GestureDetector(
      onTap: () => _openLightbox([imageUrl], 0),
      child: Container(
        constraints: BoxConstraints(minHeight: r.w(108)),
        color: Colors.white,
        child: image,
      ),
    );
  }

  Widget _buildSportswearImageGrid(List<String> images) {
    final r = Responsive.of(context);
    if (images.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = r.w(10);
        final itemWidth = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: r.h(10),
          children: images
              .map(
                (image) => SizedBox(
                  width: images.length == 1 ? constraints.maxWidth : itemWidth,
                  child: _buildSportswearImage(
                    image,
                    height: images.length == 1 ? r.w(260) : itemWidth * 1.08,
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildSportswearPatternGroups(List<String> images) {
    final r = Responsive.of(context);
    final groups = <String, List<String>>{
      'A TYPE': images.take(4).toList(),
      'B TYPE': images.skip(4).take(4).toList(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: groups.entries
          .where((entry) => entry.value.isNotEmpty)
          .map(
            (entry) => Padding(
              padding: EdgeInsets.only(bottom: r.h(18)),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(child: Divider(color: AppColors.border)),
                      Container(
                        margin: EdgeInsets.symmetric(horizontal: r.w(10)),
                        padding: EdgeInsets.symmetric(
                          horizontal: r.w(18),
                          vertical: r.h(6),
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          entry.key,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: r.sp(11),
                            fontWeight: FontWeight.w900,
                            letterSpacing: .8,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider(color: AppColors.border)),
                    ],
                  ),
                  SizedBox(height: r.h(10)),
                  _buildSportswearImageGrid(entry.value),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildSportswearInfoCards(List<Map<String, String>> items) {
    final r = Responsive.of(context);
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = r.w(12);
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: r.h(12),
          children: items.map((item) {
            final title = item['title']?.trim() ?? '';
            final description = item['description']?.trim() ?? '';
            final image = item['imageUrl']?.trim() ?? '';
            return SizedBox(
              width: items.length == 1 ? constraints.maxWidth : width,
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: AppColors.accent, width: 3),
                  ),
                  color: Color(0xFFF9FCFC),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (image.isNotEmpty)
                      _buildSportswearImage(image, height: width * .72),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        r.w(12),
                        r.h(11),
                        r.w(12),
                        r.h(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (title.isNotEmpty)
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: r.sp(16),
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          if (description.isNotEmpty) ...[
                            SizedBox(height: r.h(7)),
                            Text(
                              description,
                              style: TextStyle(
                                fontSize: r.sp(12),
                                color: AppColors.textSecondary,
                                height: 1.6,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildSportswearStyledSection({
    required String sectionKey,
    required String title,
    String? subtitle,
    required String description,
    required List<String> images,
    required List<Map<String, String>> cardItems,
    required List<String> fabricWeights,
    required List<Map<String, dynamic>> constructionGroups,
  }) {
    final r = Responsive.of(context);
    final isSportswearGuide = _isGroupOrderGuideProduct(widget.product);
    if (sectionKey == 'singlet_hero') {
      return Padding(
        padding: EdgeInsets.fromLTRB(r.w(20), r.h(10), r.w(20), r.h(28)),
        child: _buildSportswearSectionHeader(
          title,
          subtitle?.trim().isNotEmpty == true
              ? subtitle!.trim()
              : (isSportswearGuide
                    ? 'SINGLET / ROUND TEE / SLEEVELESS'
                    : 'PRODUCT DETAIL'),
          description: description,
        ),
      );
    }

    final englishTitle = isSportswearGuide
        ? switch (sectionKey) {
            'pattern_guide' => 'SINGLET PATTERN',
            'fabric_guide' => 'FABRIC WEIGHT',
            'custom_process' => 'SEWING FINISH',
            'color_guide' => 'COLOR GUIDE',
            _ => 'NEXTR DETAIL',
          }
        : 'NEXTR DETAIL';
    final resolvedSubtitle = _sectionSubtitles[sectionKey]?.trim();
    final defaultCards = isSportswearGuide && sectionKey == 'fabric_guide'
        ? <Map<String, String>>[
            {
              'title': '80g · 경량 원단',
              'description': '가볍고 산뜻한 착용감으로 빠른 움직임과 여름철 운동에 적합합니다.',
            },
            {
              'title': '90g · 밸런스 원단',
              'description': '가벼움과 안정적인 형태감을 균형 있게 갖춰 다양한 운동에 활용하기 좋습니다.',
            },
          ]
        : isSportswearGuide && sectionKey == 'custom_process'
        ? <Map<String, String>>[
            {
              'title': '심리스 봉제',
              'description':
                  '봉제선 없이 원단을 접어 안쪽에서 본딩 처리해 피부에 닿는 자극을 줄이고 깔끔하게 마감합니다.',
            },
            {
              'title': '일반 봉제',
              'description': '안정적인 봉제선으로 형태를 잡아주며 깔끔한 실루엣과 내구성을 갖췄습니다.',
            },
          ]
        : const <Map<String, String>>[];
    final cards = cardItems.isNotEmpty ? cardItems : defaultCards;
    final shownImages = images;

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(24), r.w(20), r.h(34)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSportswearSectionHeader(
            title,
            resolvedSubtitle?.isNotEmpty == true
                ? resolvedSubtitle!
                : englishTitle,
            description: description,
          ),
          SizedBox(height: r.h(18)),
          if (sectionKey == 'pattern_guide' && isSportswearGuide) ...[
            Center(
              child: Text(
                '남성·여성 공용 패턴을 비교해보세요.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: r.sp(13),
                ),
              ),
            ),
            SizedBox(height: r.h(16)),
          ],
          if (shownImages.isNotEmpty)
            sectionKey == 'pattern_guide'
                ? _buildSportswearPatternGroups(shownImages)
                : _buildSportswearImageGrid(shownImages),
          if (sectionKey == 'color_guide') ...[
            Text(
              '원하는 색상과 색상코드를 상담 시 함께 전달해 주세요.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(13),
                height: 1.6,
              ),
            ),
            SizedBox(height: r.h(14)),
            Wrap(
              spacing: r.w(8),
              runSpacing: r.h(8),
              children: widget.product.colors
                  .map(
                    (color) => Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(12),
                        vertical: r.h(9),
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF4F8F8),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: .35),
                        ),
                      ),
                      child: Text(
                        color,
                        style: TextStyle(
                          fontSize: r.sp(12),
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          if (cards.isNotEmpty) ...[
            SizedBox(height: r.h(18)),
            _buildSportswearInfoCards(cards),
          ],
          if (fabricWeights.isNotEmpty) ...[
            SizedBox(height: r.h(18)),
            Text(
              '원단 무게에 따라 질감과 착용감이 달라집니다.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(13),
                height: 1.6,
              ),
            ),
            SizedBox(height: r.h(10)),
            _buildSectionFabricWeights(fabricWeights),
          ],
          if (constructionGroups.isNotEmpty) ...[
            SizedBox(height: r.h(18)),
            _buildSectionConstructionGroups(constructionGroups),
          ],
        ],
      ),
    );
  }

  Widget? _buildManagedOnlySection(String sectionKey, bool isAdmin) {
    final storedImages = _sectionImages[sectionKey] ?? const <String>[];
    final hasExplicitImageList = _sectionImages.containsKey(sectionKey);
    final useSeamlessPatternFallback =
        !isAdmin &&
        sectionKey == 'pattern_guide' &&
        _isSeamlessProduct(widget.product);
    const fallbackImages = <String>[];
    final images = useSeamlessPatternFallback
        ? <String>[_seamlessPatternAsset, ...storedImages]
        : storedImages.isNotEmpty
        ? storedImages
        : hasExplicitImageList
        ? const <String>[]
        : fallbackImages;
    final cardItems = _sectionCardItems(sectionKey);
    final fabricWeights = _sectionFabricWeights(sectionKey);
    final constructionGroups = _sectionConstructionGroups(sectionKey);
    // 섹션 본문은 반드시 현재 상품에 저장된 내용만 사용합니다.
    // 전역 카탈로그 설명은 관리자 편집용 기본 문구일 뿐, 다른 상품의
    // 상세페이지에 콘텐츠로 상속되면 안 됩니다.
    final description =
        (_productSectionDescriptions[sectionKey] ??
                _sectionDescriptions[sectionKey] ??
                _sportswearFallbackDescription(widget.product, sectionKey))
            .trim();
    final isSportswearGuide = _isGroupOrderGuideProduct(widget.product);
    final title =
        (_sectionTitles[sectionKey] ??
                _sectionLabels[sectionKey] ??
                (isSportswearGuide
                    ? _sportswearSectionTitles[sectionKey]
                    : null) ??
                (sectionKey == 'pattern_guide'
                    ? '디자인 안내'
                    : sectionKey == 'sleeveless_layout'
                    ? '상품 구성 안내'
                    : sectionKey))
            .trim();
    final subtitle = _sectionSubtitles[sectionKey]?.trim();

    // 상품별 설명이나 이미지가 저장되지 않은 섹션은 고객 화면에
    // 기본 틀조차 만들지 않습니다. 관리자는 해당 섹션을 계속 편집할 수
    // 있도록 활성 섹션 카드를 확인할 수 있습니다.
    if (!isAdmin &&
        images.isEmpty &&
        description.isEmpty &&
        cardItems.isEmpty &&
        fabricWeights.isEmpty &&
        constructionGroups.isEmpty) {
      return null;
    }

    final r = Responsive.of(context);
    final orderIndex = _sectionOrder.indexOf(sectionKey);
    final sectionNumber =
        (_sectionNumbers[sectionKey] ?? (orderIndex >= 0 ? orderIndex + 1 : 1))
            .toString()
            .padLeft(2, '0');
    final sectionLabel =
        (_sectionLabels[sectionKey] ??
                (sectionKey == 'sleeveless_layout' ? '구성 안내' : title))
            .trim();
    final showSectionLabel =
        isAdmin || !RegExp(r'^섹션\s*[0-9]+[A-Za-z가-힣]*$').hasMatch(sectionLabel);

    if (!isAdmin &&
        (_isGroupOrderGuideProduct(widget.product) &&
                const {
                  'singlet_hero',
                  'pattern_guide',
                  'fabric_guide',
                  'custom_process',
                  'color_guide',
                }.contains(sectionKey) ||
            !_isGroupOrderGuideProduct(widget.product))) {
      return _buildSportswearStyledSection(
        sectionKey: sectionKey,
        title: title,
        subtitle: subtitle,
        description: description,
        images: storedImages.isNotEmpty
            ? storedImages
            : (_sportswearStructuredFallbackImages[sectionKey] ?? const []),
        cardItems: cardItems,
        fabricWeights: fabricWeights,
        constructionGroups: constructionGroups,
      );
    }

    // 참고 시안의 흐름을 모든 화면 크기에 동일하게 적용합니다.
    // 번호/라벨 → 제목/카피 → 상세 이미지 세로 나열 → 보충 설명 순서입니다.
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(28), r.w(16), r.h(30)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showSectionLabel)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (isAdmin) ...[
                  Text(
                    sectionNumber,
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: r.sp(24),
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                ],
                Expanded(
                  child: Text(
                    sectionLabel.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textHint,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          SizedBox(height: r.h(10)),
          Container(height: 1.5, width: r.w(34), color: AppColors.accent),
          SizedBox(height: r.h(12)),
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: r.sp(22),
              fontWeight: FontWeight.w800,
              height: 1.2,
              letterSpacing: -0.35,
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            SizedBox(height: r.h(5)),
            Text(
              subtitle,
              style: TextStyle(
                color: AppColors.accent,
                fontSize: r.sp(10),
                fontWeight: FontWeight.w800,
                letterSpacing: 1.35,
              ),
            ),
          ],
          if (description.isNotEmpty) ...[
            SizedBox(height: r.h(10)),
            Text(
              description,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: r.sp(13),
                fontWeight: FontWeight.w400,
                height: 1.7,
                letterSpacing: -0.05,
              ),
            ),
          ],
          if (cardItems.isNotEmpty) ...[
            SizedBox(height: r.h(18)),
            _buildSectionCardItems(cardItems),
          ],
          if (fabricWeights.isNotEmpty) ...[
            SizedBox(height: r.h(4)),
            Text(
              '원단 무게',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: r.sp(14),
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: r.h(9)),
            _buildSectionFabricWeights(fabricWeights),
          ],
          if (images.isNotEmpty) ...[
            SizedBox(height: r.h(18)),
            isAdmin
                ? _buildAdminImageSection(sectionKey, title, true)
                : _buildSectionImageSlider(sectionKey, images: images),
          ],
          if (constructionGroups.isNotEmpty) ...[
            SizedBox(height: r.h(28)),
            _buildSectionConstructionGroups(constructionGroups),
          ],
          if (images.isEmpty && description.isEmpty && isAdmin)
            Padding(
              padding: EdgeInsets.only(top: r.h(18)),
              child: Text(
                '이미지를 등록하면 이 위치에 상세 이미지가 세로로 표시됩니다.',
                style: TextStyle(color: AppColors.textHint, fontSize: r.sp(12)),
              ),
            ),
        ],
      ),
    );
  }

  /// 관리자가 저장한 상품별 섹션 카피가 있으면 공통 상세 문구보다 먼저
  /// 렌더링합니다. 기존 공통 템플릿을 함께 그리면 상품별 카피와 중복되거나
  /// 순서가 뒤섞이므로, 저장 카피가 있는 상품은 이 전용 경로를 사용합니다.
  Widget _buildStoredEditorialProductDetail(
    ProductModel product,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    final heroCopy = _generalEditorialCopy(product);
    final material = product.editorialMaterialText.trim().isNotEmpty
        ? product.editorialMaterialText.trim()
        : _materialTextForProduct(product, includeEditorial: false);
    final registeredMaterial = product.material.trim();
    final details = [
      if (_isLoukesIvoryDown(product)) ...[
        '브랜드: LOUKES (路克士)',
        '품명: 안티스태틱 무봉제 경량 다운 재킷',
        '품번: 2261313185',
        '색상: 아이보리 / 크림 화이트 (象牙白)',
      ],
      if (product.colors.isNotEmpty)
        '상품별 선택 가능 옵션: ${product.colors.join(' · ')}',
      if (registeredMaterial.isNotEmpty) '소재·혼용률: $registeredMaterial',
      if (product.manufacturer.trim().isNotEmpty)
        '제조사: ${product.manufacturer.trim()}',
      '제조국: ${AppConstants.productCountryOfOrigin}',
      '수입자: ${AppConstants.productImporter}',
      if (product.manufacturedAt.trim().isNotEmpty)
        '제조연월: ${product.manufacturedAt.trim()}',
    ];

    return Container(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(16), r.h(26), r.w(16), r.h(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 2,
                  width: r.w(28),
                  color: AppColors.accent,
                  margin: EdgeInsets.only(bottom: r.h(14)),
                ),
                Text(
                  heroCopy.label,
                  style: TextStyle(
                    color: AppColors.accent,
                    fontSize: r.sp(10),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.25,
                  ),
                ),
                SizedBox(height: r.h(10)),
                Text(
                  heroCopy.headline,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: r.sp(28),
                    fontWeight: FontWeight.w800,
                    height: 1.08,
                    letterSpacing: -1.0,
                  ),
                ),
                SizedBox(height: r.h(12)),
                Text(
                  heroCopy.accent,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: r.sp(12),
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.35,
                  ),
                ),
                SizedBox(height: r.h(14)),
                const Divider(height: 1, color: AppColors.border),
                SizedBox(height: r.h(14)),
                Text(
                  heroCopy.copy,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: r.sp(13),
                    height: 1.65,
                  ),
                ),
              ],
            ),
          ),
          _buildLimitedImageSlot(
            sectionKey: 's1',
            adminLabel: '에디토리얼 상세 · 활동 무드 이미지',
            isAdmin: isAdmin,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(20), r.h(30), r.w(20), r.h(34)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 2,
                  width: r.w(28),
                  color: AppColors.accent,
                  margin: EdgeInsets.only(bottom: r.h(14)),
                ),
                Text(
                  'PRODUCT STORY',
                  style: TextStyle(
                    color: AppColors.accent,
                    fontSize: r.sp(10),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.15,
                  ),
                ),
                SizedBox(height: r.h(12)),
                _buildEditorialMaterialSections(material, r),
                if (_isLoukesIvoryDown(product)) _buildLoukesProductGuide(r),
              ],
            ),
          ),
          _buildLimitedImageSlot(
            sectionKey: 's2_fiber',
            adminLabel: '에디토리얼 상세 · 원단 및 제작 디테일 이미지',
            isAdmin: isAdmin,
          ),
          _storedSectionDescription('s2'),
          if (details.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(r.w(20), r.h(28), r.w(20), r.h(36)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 2,
                    width: r.w(28),
                    color: AppColors.accent,
                    margin: EdgeInsets.only(bottom: r.h(14)),
                  ),
                  Text(
                    'DETAIL / SPEC',
                    style: TextStyle(
                      fontSize: r.sp(18),
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  SizedBox(height: r.h(14)),
                  ...details.map(_buildLimitedDetailLine),
                ],
              ),
            ),
          _buildLimitedImageSlot(
            sectionKey: 's4',
            adminLabel: '에디토리얼 상세 · 핏 및 스타일링 이미지',
            isAdmin: isAdmin,
          ),
          _buildManagedSectionSlot(
            sectionKey: 's3',
            adminLabel: '섹션 3 이미지',
            isAdmin: isAdmin,
          ),
          // 이미지가 없어도 관리자 섹션 설명은 표시
          _storedSectionDescription('s4'),
          _buildLimitedImageSlot(
            sectionKey: 's5',
            adminLabel: '에디토리얼 상세 · 브랜드 스토리 이미지',
            isAdmin: isAdmin,
          ),
          _storedSectionDescription('s5'),
          _buildManagedSectionSlot(
            sectionKey: 's6',
            adminLabel: '섹션 6 이미지',
            isAdmin: isAdmin,
          ),
        ],
      ),
    );
  }

  /// 기성품별 히어로 카피입니다. 상품명에 따라 개별 타이틀·서브 문구를 우선 적용합니다.
  String _categoryPath(ProductModel product) {
    final main = product.category.trim().isNotEmpty
        ? product.category.trim()
        : _inferredMainCategory(product);
    final middle = product.middleCategory.trim();
    final sub = product.subCategory.trim();
    return [
      main,
      if (middle.isNotEmpty && middle != '일반') middle,
      if (sub.isNotEmpty) sub,
    ].join(' > ');
  }

  String _inferredMainCategory(ProductModel product) {
    if (product.category.trim().isNotEmpty && product.category.trim() != '일반') {
      return product.category.trim();
    }
    final text = '${product.name} ${product.subCategory}'.toLowerCase();
    if (product.isGroupOnly || product.isGroup || text.contains('단체')) {
      return '단체주문';
    }
    if (text.contains('세트')) return '세트';
    if (text.contains('패딩') || text.contains('바람막이') || text.contains('아우터')) {
      return '아우터';
    }
    if (text.contains('모자') || text.contains('백팩') || text.contains('가방')) {
      return '악세사리';
    }
    if (text.contains('타이즈') ||
        text.contains('레깅스') ||
        text.contains('팬츠') ||
        text.contains('숏츠') ||
        text.contains('하의')) {
      return '하의';
    }
    return '상의';
  }

  bool _isLoukesIvoryDown(ProductModel product) {
    final text =
        '${product.id} ${product.name} ${product.productCode} '
                '${product.description}'
            .toLowerCase();
    return product.id == 'p_1790910132831' ||
        text.contains('2261313185') ||
        (text.contains('아이보리') &&
            (text.contains('스탠드 칼라') || text.contains('경량 다운')));
  }

  ({
    String sectionLabel,
    String leadCopy,
    String sizeHeadline,
    String sizeAdvice,
  })
  _categoryProfile(ProductModel product) {
    final main = _inferredMainCategory(product);
    final middle = '${product.middleCategory} ${product.subCategory}'
        .toLowerCase();
    if (main == '단체주문' || product.isGroupOnly || product.isGroup) {
      return (
        sectionLabel: 'TEAM ORDER / CUSTOM MADE',
        leadCopy: '팀 단위 제작을 위한 상품입니다. 주문 수량·제작 일정·옵션을 상담으로 먼저 확인해 주세요.',
        sizeHeadline: '팀의 기준에 맞춰\n사이즈를 확인하세요.',
        sizeAdvice: '참여 인원의 실측을 취합한 후 사이즈표와 비교해 단체 주문을 진행해 주세요.',
      );
    }
    if (main == '하의' || middle.contains('타이즈') || middle.contains('레깅스')) {
      return (
        sectionLabel: 'BOTTOMS / FIT GUIDE',
        leadCopy: '허리와 다리 움직임을 편안하게 잡아주는 하의입니다. 운동 강도와 원하는 기장에 맞춰 선택하세요.',
        sizeHeadline: '허리와 기장을\n함께 확인하세요.',
        sizeAdvice: '허리둘레·힙·총장 또는 인심을 평소 잘 맞는 하의와 비교해 주세요.',
      );
    }
    if (main == '세트') {
      return (
        sectionLabel: 'SET / COORDINATED FIT',
        leadCopy:
            '상의와 하의를 한 번에 맞춰 입을 수 있는 세트 구성입니다. 활동 목적에 맞는 균형 잡힌 실루엣을 제안합니다.',
        sizeHeadline: '상의와 하의\n사이즈를 각각 확인하세요.',
        sizeAdvice: '세트 상품은 상의와 하의 실측을 각각 비교해 가장 편안한 조합을 선택해 주세요.',
      );
    }
    if (main == '아우터') {
      return (
        sectionLabel: 'OUTER / LAYERING GUIDE',
        leadCopy: '운동 전후와 일상 레이어링을 고려한 아우터입니다. 이너 착용 여유와 보온감을 함께 확인하세요.',
        sizeHeadline: '이너 여유까지\n고려해 선택하세요.',
        sizeAdvice: '평소 착용하는 이너 위에 입었을 때의 어깨·가슴·총장을 비교해 주세요.',
      );
    }
    if (main == '악세사리') {
      return (
        sectionLabel: 'ACCESSORIES / DAILY USE',
        leadCopy: '운동과 일상에 자연스럽게 더하는 액세서리입니다. 사용 목적과 수납·착용감을 중심으로 확인하세요.',
        sizeHeadline: '사용 목적에 맞는\n규격을 확인하세요.',
        sizeAdvice: '착용 위치, 깊이, 수납 크기 등 상품별 안내와 실측을 확인해 주세요.',
      );
    }
    if (main == '스킨슈트') {
      return (
        sectionLabel: 'SKIN SUIT / PERFORMANCE FIT',
        leadCopy: '몸의 움직임을 따라 밀착되는 퍼포먼스 웨어입니다. 신축성과 압박감, 활동 범위를 함께 확인하세요.',
        sizeHeadline: '밀착감과\n신축성을 확인하세요.',
        sizeAdvice: '신체 치수와 상품 실측을 비교해 원하는 밀착 정도에 맞는 사이즈를 선택해 주세요.',
      );
    }
    return (
      sectionLabel: 'TOPS / PERFORMANCE FIT',
      leadCopy: '상체 움직임을 편안하게 받쳐주는 스포츠 상의입니다. 활동 목적과 원하는 핏에 맞춰 선택하세요.',
      sizeHeadline: '어깨와 가슴 실측을\n정확하게 확인하세요.',
      sizeAdvice: '평소 잘 맞는 상의의 어깨·가슴 단면·총장을 상품별 실측과 비교해 주세요.',
    );
  }

  ({String label, String headline, String accent, String copy})
  _generalEditorialCopy(ProductModel product) {
    final name = product.name;

    if (_isLoukesIvoryDown(product)) {
      return (
        label: 'LOUKES / LIGHTWEIGHT DOWN',
        headline: '안티스태틱 무봉제\n경량 다운 재킷',
        accent: 'IVORY · REGULAR FIT · DESIGNED FOR MOTION.',
        copy:
            '오른쪽 가슴의 스포츠 트랙 와펜과 왼쪽 소매의 대한민국 국기 및 TEAM KOREA 패치가 스포티한 유니폼 감성을 완성합니다. 겨울철 야외 훈련·골프·등산부터 일상까지 가볍고 따뜻하게 착용하기 좋은 아이보리 경량 패딩입니다.',
      );
    }

    if (_isSingletGroupProduct(product)) {
      return (
        label: 'TEAM ORDER / CUSTOM MADE',
        headline: 'MADE FOR\nTHE TEAM.',
        accent: 'DESIGNED TOGETHER.',
        copy: '팀의 기준과 움직임에 맞춰 완성하는 커스텀 스포츠웨어입니다. 필요한 수량과 사양을 상담해 주세요.',
      );
    }

    // 관리자 일괄 스크립트로 저장된 상품별 카피가 있으면 최우선 사용합니다.
    if (product.editorialTitle.trim().isNotEmpty &&
        product.editorialSubtitle.trim().isNotEmpty) {
      return (
        label: product.editorialLabel.trim().isNotEmpty
            ? product.editorialLabel
            : 'NEXTR SPORTSWEAR',
        headline: product.editorialTitle,
        accent: product.editorialAccent.trim().isNotEmpty
            ? product.editorialAccent
            : 'DESIGNED FOR MOTION.',
        copy: product.editorialSubtitle,
      );
    }

    // 여성 2.5부 골지 쇼츠
    if (name.contains('2.5부 숏')) {
      if (name.contains('틸블루')) {
        return (
          label: "WOMEN'S 2.5 RIB SHORTS / TEAL",
          headline: 'LIGHT STEP.\nCLEAR MIND.',
          accent: 'TEAL EDITION.',
          copy: '짧고 가볍게 움직이는 날을 위한 2.5부 골지 쇼츠. 산뜻한 틸블루 컬러로 러닝 룩에 리듬을 더합니다.',
        );
      }
      return (
        label: "WOMEN'S 2.5 RIB SHORTS / BLACK",
        headline: 'MOVE.\nNO DISTRACTIONS.',
        accent: 'BLACK EDITION.',
        copy: '짧고 가볍게 움직이는 날을 위한 2.5부 골지 쇼츠. 어떤 러닝 룩에도 자연스럽게 이어지는 블랙 컬러입니다.',
      );
    }

    // 스트링 일체형 매쉬 밴드 쇼츠
    if (name.contains('스트링 일체형')) {
      if (name.contains('오렌지')) {
        return (
          label: 'MESH BAND SHORTS / ORANGE',
          headline: 'BRIGHT PACE.\nBOLD MOVE.',
          accent: 'ORANGE EDITION.',
          copy: '일체형 스트링과 매쉬 밴드 디테일로 완성한 쇼츠. 선명한 오렌지 포인트로 움직임에 에너지를 더합니다.',
        );
      }
      if (name.contains('그린')) {
        return (
          label: 'MESH BAND SHORTS / GREEN',
          headline: 'FRESH PACE.\nFULL FOCUS.',
          accent: 'GREEN EDITION.',
          copy: '일체형 스트링과 매쉬 밴드 디테일로 완성한 쇼츠. 산뜻한 그린 톤으로 깔끔한 러닝 룩을 제안합니다.',
        );
      }
      if (name.contains('블루')) {
        return (
          label: 'MESH BAND SHORTS / BLUE',
          headline: 'COOL TONE.\nSTRONG MOVE.',
          accent: 'BLUE EDITION.',
          copy: '일체형 스트링과 매쉬 밴드 디테일로 완성한 쇼츠. 시원한 블루 톤으로 또렷한 움직임을 완성합니다.',
        );
      }
      if (name.contains('화이트')) {
        return (
          label: 'MESH BAND SHORTS / WHITE',
          headline: 'CLEAN LINES.\nCLEAR PACE.',
          accent: 'WHITE EDITION.',
          copy: '일체형 스트링과 매쉬 밴드 디테일로 완성한 쇼츠. 밝고 정돈된 화이트 컬러가 경쾌한 룩을 만듭니다.',
        );
      }
      return (
        label: 'MESH BAND SHORTS / BLACK',
        headline: 'CARRY LESS.\nMOVE MORE.',
        accent: 'BLACK EDITION.',
        copy: '일체형 스트링과 매쉬 밴드 디테일로 완성한 쇼츠. 부담 없이 매일 꺼내 입기 좋은 블랙 컬러입니다.',
      );
    }

    // 자가드 승화전사 밴드 쇼츠
    if (name.contains('자가드 승화전사')) {
      if (name.contains('오렌지')) {
        return (
          label: 'JACQUARD BAND SHORTS / ORANGE',
          headline: 'ENERGY\nIN MOTION.',
          accent: 'ORANGE EDITION.',
          copy: '자가드 승화전사 밴드 디테일로 마무리한 쇼츠. 오렌지 컬러가 러닝 룩에 강한 리듬을 더합니다.',
        );
      }
      if (name.contains('그린')) {
        return (
          label: 'JACQUARD BAND SHORTS / GREEN',
          headline: 'STAY SHARP.\nKEEP MOVING.',
          accent: 'GREEN EDITION.',
          copy: '자가드 승화전사 밴드 디테일로 마무리한 쇼츠. 정돈된 그린 컬러가 안정적인 룩을 완성합니다.',
        );
      }
      if (name.contains('블루')) {
        return (
          label: 'JACQUARD BAND SHORTS / BLUE',
          headline: 'FLOW\nIN MOTION.',
          accent: 'BLUE EDITION.',
          copy: '자가드 승화전사 밴드 디테일로 마무리한 쇼츠. 깊이감 있는 블루 컬러로 러닝 룩을 완성합니다.',
        );
      }
      if (name.contains('화이트')) {
        return (
          label: 'JACQUARD BAND SHORTS / WHITE',
          headline: 'LIGHT LOOK.\nALL DAY MOVE.',
          accent: 'WHITE EDITION.',
          copy: '자가드 승화전사 밴드 디테일로 마무리한 쇼츠. 가볍고 선명한 화이트 톤으로 일상과 운동을 잇습니다.',
        );
      }
      return (
        label: 'JACQUARD BAND SHORTS / BLACK',
        headline: 'STAY READY.\nSTAY MOVING.',
        accent: 'BLACK EDITION.',
        copy: '자가드 승화전사 밴드 디테일로 마무리한 쇼츠. 기본에 충실한 블랙 컬러로 다양한 움직임에 어울립니다.',
      );
    }

    final profile = _categoryProfile(product);
    if (product.category == '세트') {
      return (
        label: 'PERFORMANCE RUNNING SET',
        headline: 'ONE SET.\nONE PURPOSE.',
        accent: 'DESIGNED FOR MOTION.',
        copy: '함께 움직이기 위한 균형 잡힌 구성. 트레이닝부터 러닝까지 자연스럽게 이어집니다.',
      );
    }
    if (product.category == '하의') {
      return (
        label: 'PERFORMANCE RUNNING BOTTOM',
        headline: 'MOVE WITH\nPURPOSE.',
        accent: 'DESIGNED FOR MOTION.',
        copy: '움직임을 방해하지 않는 설계와 편안한 착용감을 바탕으로, 당신의 페이스에 집중할 수 있도록 만들었습니다.',
      );
    }
    return (
      label: profile.sectionLabel,
      headline: profile.sectionLabel.split(' / ').first,
      accent: 'DESIGNED FOR MOTION.',
      copy: profile.leadCopy,
    );
  }

  /// 상품별 에디토리얼 본문을 동일한 섹션 스타일로 렌더링합니다.
  /// 각 단락의 첫 줄은 강조 제목, 나머지는 동일한 본문 스타일로 표시합니다.
  Widget _buildLoukesProductGuide(Responsive r) {
    const points = [
      ('01', 'PREMIUM WHITE DUCKDOWN', '화이트 덕다운 90% 충전으로 가볍고 따뜻한 보온성을 제공합니다.'),
      ('02', 'ANTISTATIC', '대전방지 가공으로 겨울철 정전기와 먼지·머리카락 달라붙음을 줄였습니다.'),
      (
        '03',
        'SEAMLESS CONSTRUCTION',
        '이중 무봉제 압착 공법으로 바늘구멍과 다운 누출을 줄이고 방풍성을 높였습니다.',
      ),
      ('04', '12% SPAN', '폴리우레탄 12% 혼방 원단으로 아웃도어 활동 시 편안한 신축성을 제공합니다.'),
      (
        '05',
        'HIDDEN ZIP & INNER POCKET',
        '히든 지퍼 포켓과 넉넉한 이너 오픈 포켓으로 소지품 수납성을 높였습니다.',
      ),
    ];
    return Padding(
      padding: EdgeInsets.only(top: r.h(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PRODUCT POINT',
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.15,
            ),
          ),
          SizedBox(height: r.h(12)),
          ...points.map(
            (point) => Padding(
              padding: EdgeInsets.only(bottom: r.h(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    point.$1,
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          point.$2,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: r.h(4)),
                        Text(
                          point.$3,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: r.sp(11),
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: r.h(22)),
          Text(
            'LAUNDRY GUIDE',
            style: TextStyle(
              color: AppColors.accent,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.15,
            ),
          ),
          SizedBox(height: r.h(10)),
          Text(
            '드라이클리닝은 피하고 30℃ 이하 찬물 단독 손세탁을 권장합니다. 세탁기 사용 시 지퍼를 끝까지 채우고 세탁망·울코스로 단독 세탁해 주세요. 표백제와 강력 효소 세제는 사용하지 마세요. 건조기는 사용하지 말고 그늘진 평평한 곳에서 자연 건조한 뒤 가볍게 두드려 다운의 볼륨을 회복해 주세요.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: r.sp(12),
              height: 1.65,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialMaterialSections(String material, Responsive r) {
    final blocks = material
        .split(RegExp(r'\n\s*\n'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) SizedBox(height: r.h(20)),
          Builder(
            builder: (context) {
              final lines = blocks[i].split('\n');
              final heading = lines.first.trim();
              final body = lines.skip(1).join('\n').trim();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    heading,
                    style: TextStyle(
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                      height: 1.25,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (body.isNotEmpty) ...[
                    SizedBox(height: r.h(7)),
                    Text(
                      body,
                      style: TextStyle(
                        fontSize: r.sp(14),
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                        height: 1.65,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  // ignore: unused_element
  Widget _buildGeneralEditorialProductDetail(
    ProductModel product,
    bool isAdmin,
  ) {
    if (product.editorialMaterialText.trim().isNotEmpty) {
      return _buildStoredEditorialProductDetail(product, isAdmin);
    }
    final r = Responsive.of(context);
    final material = _materialTextForProduct(product);
    final heroCopy = _generalEditorialCopy(product);
    final productType = heroCopy.label;
    final isGroupOrder = _isSingletGroupProduct(product);
    final registeredMaterial = product.material.trim();
    final details = [
      if (isGroupOrder) '팀의 필요 수량과 원하는 사양에 맞춰 상담 가능한 단체주문 상품',
      if (!isGroupOrder) '운동과 일상에서 편안하게 활용할 수 있는 NEXTR 스포츠웨어',
      if (product.colors.isNotEmpty)
        '상품별 선택 가능 옵션: ${product.colors.join(' · ')}',
      if (registeredMaterial.isNotEmpty) '소재·혼용률: $registeredMaterial',
      if (product.manufacturer.trim().isNotEmpty)
        '제조사: ${product.manufacturer.trim()}',
      '제조국: ${AppConstants.productCountryOfOrigin}',
      '수입자: ${AppConstants.productImporter}',
      if (product.manufacturedAt.trim().isNotEmpty)
        '제조연월: ${product.manufacturedAt.trim()}',
      if (isGroupOrder) '주문 전 제작 일정과 옵션을 상담을 통해 확인해 주세요.',
      if (!isGroupOrder) '사이즈 조견표와 상품 옵션을 함께 확인해 주세요.',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 01. 상품 정체성: 색면 대신 타이포그래피와 여백으로 집중을 만듭니다.
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(54), r.w(24), r.h(48)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                productType,
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: r.sp(10),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.45,
                ),
              ),
              SizedBox(height: r.h(17)),
              Text(
                heroCopy.headline,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(36),
                  fontWeight: FontWeight.w900,
                  height: 0.94,
                  letterSpacing: -1.8,
                ),
              ),
              SizedBox(height: r.h(24)),
              Text(
                heroCopy.accent,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(12),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.75,
                ),
              ),
              SizedBox(height: r.h(14)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(14)),
              Text(
                heroCopy.copy,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: r.sp(13),
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's1',
          adminLabel: '에디토리얼 상세 · 활동 무드 이미지',
          isAdmin: isAdmin,
        ),

        // 02. 브랜드 선언
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(62), r.w(24), r.h(64)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MADE TO\nKEEP MOVING.',
                style: TextStyle(
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  height: 1.04,
                  letterSpacing: -1.15,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(20)),
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(18)),
              Text(
                '좋은 스포츠웨어는 움직임을 돕되, 움직임을 대신하지 않습니다. NEXTR은 오래 입고 오래 움직일 수 있는 균형을 고민합니다.',
                style: TextStyle(
                  fontSize: r.sp(15),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's2_fiber',
          adminLabel: '에디토리얼 상세 · 원단 및 제작 디테일 이미지',
          isAdmin: isAdmin,
        ),

        _storedSectionDescription('s2'),

        // 03. 소재와 제작 정보
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(48), r.w(24), r.h(50)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isAdmin)
                Text(
                  isGroupOrder
                      ? '01 / CUSTOM OPTIONS'
                      : '01 / MATERIAL & DETAIL',
                  style: TextStyle(
                    fontSize: r.sp(11),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.15,
                    color: AppColors.accent,
                  ),
                ),
              SizedBox(height: r.h(13)),
              Text(
                isGroupOrder
                    ? 'YOUR TEAM.\nYOUR DESIGN.'
                    : 'FORM, FUNCTION,\nAND MOVEMENT.',
                style: TextStyle(
                  fontSize: r.sp(26),
                  fontWeight: FontWeight.w900,
                  height: 1.03,
                  letterSpacing: -1.0,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(17)),
              Text(
                isGroupOrder
                    ? '수량, 색상, 디자인 등 팀에 필요한 주문 조건을 상담으로 확인할 수 있습니다.'
                    : '상품마다 다른 원단과 디테일을 적용해, 활용 목적에 맞는 편안한 착용감을 제안합니다.',
                style: TextStyle(
                  fontSize: r.sp(14),
                  color: AppColors.textSecondary,
                  height: 1.7,
                ),
              ),
              SizedBox(height: r.h(22)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(13)),
              _buildEditorialMaterialSections(material, r),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's4',
          adminLabel: '에디토리얼 상세 · 핏 및 스타일링 이미지',
          isAdmin: isAdmin,
        ),
        _buildManagedSectionSlot(
          sectionKey: 's3',
          adminLabel: '섹션 3 이미지',
          isAdmin: isAdmin,
        ),

        _storedSectionDescription('s4'),

        // 04. 핏 메시지
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(44), r.w(24), r.h(48)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(17)),
              Text(
                isGroupOrder
                    ? 'ONE TEAM, ONE IDENTITY.'
                    : 'ONE PIECE, YOUR PACE.',
                style: TextStyle(
                  fontSize: r.sp(23),
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(10)),
              Text(
                isGroupOrder
                    ? '함께 달리는 팀의 정체성을 더 분명하게 보여줄 수 있도록.'
                    : '운동을 위한 한 장. 그리고 당신의 일상에 자연스럽게 더해질 한 장.',
                style: TextStyle(
                  fontSize: r.sp(13),
                  color: AppColors.textSecondary,
                  height: 1.65,
                ),
              ),
            ],
          ),
        ),

        // 05. 상세 사양
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(52), r.w(24), r.h(52)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DETAIL / SPEC',
                style: TextStyle(
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.8,
                ),
              ),
              SizedBox(height: r.h(28)),
              ...details.map(_buildLimitedDetailLine),
              SizedBox(height: r.h(18)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(14)),
              Text(
                'NEXTR SPORTSWEAR\n$productType',
                style: TextStyle(
                  fontSize: r.sp(13),
                  color: AppColors.textSecondary,
                  height: 1.8,
                ),
              ),
            ],
          ),
        ),

        // 06. 주문 안내
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(16), r.w(24), r.h(54)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(20)),
              Text(
                isGroupOrder ? 'ORDER GUIDE' : 'PURCHASE GUIDE',
                style: TextStyle(
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w900,
                  color: AppColors.accent,
                  letterSpacing: 1.35,
                ),
              ),
              SizedBox(height: r.h(18)),
              if (isGroupOrder) ...[
                _buildLimitedPolicyLine('01', '상담을 통해 수량과 제작 사양을 확인합니다.'),
                _buildLimitedPolicyLine(
                  '02',
                  '디자인 및 생산 일정은 주문 조건에 따라 달라질 수 있습니다.',
                ),
                _buildLimitedPolicyLine('03', '확정된 제작 조건은 결제 전 다시 안내합니다.'),
              ] else ...[
                _buildLimitedPolicyLine('01', '구매 전 상품 옵션과 사이즈 정보를 확인해 주세요.'),
                _buildLimitedPolicyLine('02', '재고는 주문 상황에 따라 달라질 수 있습니다.'),
                _buildLimitedPolicyLine('03', '상품별 교환·반품 기준을 명확하게 안내합니다.'),
              ],
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's5',
          adminLabel: '에디토리얼 상세 · 브랜드 스토리 이미지',
          isAdmin: isAdmin,
        ),
        _storedSectionDescription('s5'),
        _buildManagedSectionSlot(
          sectionKey: 's6',
          adminLabel: '섹션 6 이미지',
          isAdmin: isAdmin,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(54), r.w(24), r.h(58)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NEXTR\nSPORTSWEAR',
                style: TextStyle(
                  fontSize: r.sp(26),
                  fontWeight: FontWeight.w900,
                  height: 1.03,
                  letterSpacing: -1.1,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(18)),
              Text(
                'NEXTR은 움직임을 멈추지 않는 사람들을 위한 스포츠웨어를 제안합니다. 목적과 취향에 맞는 한 장이 더 나은 움직임으로 이어진다고 믿습니다.',
                style: TextStyle(
                  fontSize: r.sp(14),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),
        _buildLimitedNoticeSection(r),
      ],
    );
  }

  // ignore: unused_element
  Widget _buildLimitedSingletEditorial(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final material = _limitedSingletMaterial(product);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 01. 한정 수량 선언: 색면이 아닌 숫자와 여백으로 한정성을 전달합니다.
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(58), r.w(24), r.h(52)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LIMITED RUNNING COLLECTION',
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: r.sp(10),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
              SizedBox(height: r.h(18)),
              Text(
                'ONLY\n200',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(56),
                  fontWeight: FontWeight.w900,
                  height: 0.78,
                  letterSpacing: -3.2,
                ),
              ),
              SizedBox(height: r.h(27)),
              Text(
                '200 PIECES. 200 RUNNERS.',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: r.sp(12),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                ),
              ),
              SizedBox(height: r.h(14)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(14)),
              Text(
                '이 디자인은 단 200명만 구매할 수 있습니다. 모두를 위한 대량 생산 대신, 자신만의 페이스로 달리는 200명의 러너를 위해 만듭니다.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: r.sp(13),
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's1',
          adminLabel: '리미티드 싱글렛 · 러닝 무드 이미지',
          isAdmin: isAdmin,
        ),

        // 02. 브랜드 선언
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(64), r.w(24), r.h(64)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NOT MASS-MADE.\nMADE MEANINGFUL.',
                style: TextStyle(
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  height: 1.04,
                  letterSpacing: -1.15,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(22)),
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(18)),
              Text(
                '더 많이 만들기보다, 선택한 200명에게 오래 남을 디자인을 만듭니다. 달리는 방식은 모두 다릅니다. 입는 디자인도 그래야 하니까.',
                style: TextStyle(
                  fontSize: r.sp(15),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's2_seamless',
          adminLabel: '리미티드 싱글렛 · 심리스 디테일 이미지',
          isAdmin: isAdmin,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(48), r.w(24), r.h(50)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isAdmin)
                Text(
                  '01 / SEAMLESS DESIGN',
                  style: TextStyle(
                    fontSize: r.sp(11),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.15,
                    color: AppColors.accent,
                  ),
                ),
              SizedBox(height: r.h(13)),
              Text(
                'SEAMLESS,\nBY DESIGN.',
                style: TextStyle(
                  fontSize: r.sp(26),
                  fontWeight: FontWeight.w900,
                  height: 1.03,
                  letterSpacing: -1.0,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(16)),
              Text(
                '불필요한 선은 덜고, 움직임을 위한 매끄러운 실루엣을 완성했습니다.',
                style: TextStyle(
                  fontSize: r.sp(14),
                  color: AppColors.textSecondary,
                  height: 1.7,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's2_fiber',
          adminLabel: '리미티드 싱글렛 · 원단 질감 이미지',
          isAdmin: isAdmin,
        ),
        // 04. 소재 정보
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(56), r.w(24), r.h(58)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MATERIAL',
                style: TextStyle(
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                  color: AppColors.accent,
                ),
              ),
              SizedBox(height: r.h(12)),
              Text(
                'POLYESTER 92%\nLYCRA 8%',
                style: TextStyle(
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  height: 1.03,
                  letterSpacing: -1.2,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(18)),
              Text(
                '가볍게 입고 오래 움직일 수 있도록, 폴리에스터의 경쾌함에 라이크라의 유연함을 더했습니다. 몸의 움직임에 자연스럽게 대응하는 소재 구성입니다.',
                style: TextStyle(
                  fontSize: r.sp(14),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
              SizedBox(height: r.h(22)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(12)),
              Text(
                material,
                style: TextStyle(
                  fontSize: r.sp(12),
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's4',
          adminLabel: '리미티드 싱글렛 · 핏 및 스타일링 이미지',
          isAdmin: isAdmin,
        ),
        _storedSectionDescription('s4'),
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(44), r.w(24), r.h(50)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(18)),
              Text(
                'ONE PIECE, YOUR PACE.',
                style: TextStyle(
                  fontSize: r.sp(23),
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(10)),
              Text(
                '러닝을 위한 한 장. 그리고 당신의 일상에 자연스럽게 더해질 한 장.',
                style: TextStyle(
                  fontSize: r.sp(13),
                  color: AppColors.textSecondary,
                  height: 1.65,
                ),
              ),
            ],
          ),
        ),

        // 05. 상세 사양
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(56), r.w(24), r.h(54)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DETAIL / FABRIC',
                style: TextStyle(
                  fontSize: r.sp(24),
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.8,
                ),
              ),
              SizedBox(height: r.h(30)),
              _buildLimitedDetailLine('디자인당 200장 한정으로 제작되는 리미티드 싱글렛'),
              _buildLimitedDetailLine('단 200명의 러너를 위한 리미티드 컬렉션'),
              _buildLimitedDetailLine('매끄러운 실루엣을 완성하는 심리스 디자인'),
              _buildLimitedDetailLine('폴리에스터 92%와 라이크라 8%의 소재 구성'),
              SizedBox(height: r.h(24)),
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(14)),
              Text(
                'Polyester 92% · Lycra 8%\nSeamless Design\nLimited to 200 Pieces per Design\nMade for 200 Runners',
                style: TextStyle(
                  fontSize: r.sp(13),
                  color: AppColors.textSecondary,
                  height: 1.8,
                ),
              ),
            ],
          ),
        ),

        // 06. 발매 원칙
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(14), r.w(24), r.h(54)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 1, color: AppColors.textPrimary),
              SizedBox(height: r.h(20)),
              Text(
                'LIMITED RELEASE POLICY',
                style: TextStyle(
                  fontSize: r.sp(10),
                  fontWeight: FontWeight.w900,
                  color: AppColors.accent,
                  letterSpacing: 1.35,
                ),
              ),
              SizedBox(height: r.h(18)),
              _buildLimitedPolicyLine('01', '디자인당 200장 발매'),
              _buildLimitedPolicyLine('02', '운영 변경 시 상품 페이지와 공지로 안내'),
              _buildLimitedPolicyLine('03', '상품별 교환·반품 기준을 명확하게 고지'),
            ],
          ),
        ),

        _buildLimitedImageSlot(
          sectionKey: 's5',
          adminLabel: '리미티드 싱글렛 · 브랜드 스토리 이미지',
          isAdmin: isAdmin,
        ),
        _storedSectionDescription('s5'),
        Padding(
          padding: EdgeInsets.fromLTRB(r.w(24), r.h(54), r.w(24), r.h(58)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NEXTR LIMITED\nRUNNING COLLECTION',
                style: TextStyle(
                  fontSize: r.sp(26),
                  fontWeight: FontWeight.w900,
                  height: 1.03,
                  letterSpacing: -1.1,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: r.h(18)),
              Text(
                'NEXTR은 더 많은 수량보다, 더 분명한 기준을 선택합니다. 한 디자인은 단 200장. 자신만의 기준과 취향으로 달리는 러너를 위해 만듭니다.',
                style: TextStyle(
                  fontSize: r.sp(14),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
            ],
          ),
        ),
        _buildLimitedNoticeSection(r),
      ],
    );
  }

  String _canonicalSectionKey(String sectionKey) {
    if (sectionKey.startsWith('s2_')) return 's2';
    return sectionKey;
  }

  Widget _buildManagedSectionSlot({
    required String sectionKey,
    required String adminLabel,
    required bool isAdmin,
  }) {
    return _buildLimitedImageSlot(
      sectionKey: sectionKey,
      adminLabel: adminLabel,
      isAdmin: isAdmin,
    );
  }

  Widget _buildLimitedImageSlot({
    required String sectionKey,
    required String adminLabel,
    required bool isAdmin,
  }) {
    final images =
        _sectionImages[sectionKey] ??
        _sectionImages[_canonicalSectionKey(sectionKey)] ??
        const <String>[];
    if (!isAdmin && images.isEmpty) return const SizedBox.shrink();
    final r = Responsive.of(context);
    final sectionNumber = _adminSectionNumber(sectionKey);
    return Padding(
      padding: EdgeInsets.only(top: isAdmin ? r.h(14) : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isAdmin)
            Padding(
              padding: EdgeInsets.fromLTRB(r.w(16), 0, r.w(16), r.h(6)),
              child: Text(
                sectionNumber,
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                ),
              ),
            ),
          isAdmin
              ? Padding(
                  padding: EdgeInsets.symmetric(horizontal: r.w(16)),
                  child: _buildAdminImageSection(
                    sectionKey,
                    adminLabel,
                    isAdmin,
                  ),
                )
              : _buildSectionImageSlider(sectionKey),
        ],
      ),
    );
  }

  String _adminSectionNumber(String sectionKey) {
    final savedLabel = _sectionLabels[sectionKey];
    if (savedLabel != null && savedLabel.isNotEmpty) return savedLabel;
    const legacyLabels = <String, String>{
      's1': '섹션 1',
      's2': '섹션 2',
      's2_seamless': '섹션 2A',
      's2_fiber': '섹션 2B',
      's3': '섹션 3',
      's4': '섹션 4',
      's5': '섹션 5',
      's6': '섹션 6',
    };
    final legacyLabel = legacyLabels[sectionKey];
    if (legacyLabel != null) return legacyLabel;
    final index = _sectionOrder.indexOf(sectionKey);
    return index >= 0 ? '섹션 ${index + 1}' : '섹션';
  }

  Widget _buildLimitedDetailLine(String text) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(14)),
      child: Text(
        '- $text',
        style: TextStyle(
          fontSize: r.sp(16),
          color: AppColors.textSecondary,
          height: 1.55,
        ),
      ),
    );
  }

  Widget _buildLimitedPolicyLine(String number, String text) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: r.w(30),
            child: Text(
              number,
              style: TextStyle(
                fontSize: r.sp(11),
                fontWeight: FontWeight.w900,
                color: AppColors.accent,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: r.sp(13),
                color: AppColors.textSecondary,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLimitedNoticeSection(Responsive r) {
    final notices = [
      (
        'EXCHANGE / RETURN',
        '단순 변심에 따른 교환·반품은 상품을 공급받은 날부터 7일 이내에 접수해 주세요. 착용·세탁·수선·오염 또는 택과 구성품의 분실·훼손 등으로 상품 가치가 저하된 경우에는 제한될 수 있습니다.',
      ),
      (
        'REFUND',
        '오배송 또는 표시·광고 내용과 다르거나 하자가 확인된 경우에는 고객센터로 사진과 함께 접수해 주세요. 반품 상품이 도착하여 상태 확인을 마친 뒤 결제수단에 따라 환불이 진행됩니다.',
      ),
      (
        'PLEASE NOTE',
        '제품 색상은 촬영 환경과 화면 설정에 따라 실제와 다르게 보일 수 있습니다. 사이즈는 체형과 선호 핏에 따라 차이가 있을 수 있으므로, 조견표와 실측 정보를 함께 확인해 주세요. 세탁 방법은 제품 케어라벨을 우선으로 확인해 주세요.',
      ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(24), r.h(50), r.w(24), r.h(58)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: notices.asMap().entries.map((entry) {
          final isLast = entry.key == notices.length - 1;
          final notice = entry.value;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                notice.$1,
                style: TextStyle(
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  letterSpacing: 1.1,
                ),
              ),
              SizedBox(height: r.h(10)),
              Text(
                notice.$2,
                style: TextStyle(
                  fontSize: r.sp(12.5),
                  color: AppColors.textSecondary,
                  height: 1.72,
                ),
              ),
              if (!isLast) ...[
                SizedBox(height: r.h(24)),
                const Divider(height: 1, color: AppColors.border),
                SizedBox(height: r.h(24)),
              ],
            ],
          );
        }).toList(),
      ),
    );
  }

  // ignore: unused_element
  Widget _buildSection1Banner(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    // ignore: unused_local_variable
    final features = [
      {'tag': 'ULTRA LIGHT', 'title': loc.feat1Title, 'desc': loc.feat1Desc},
      {'tag': 'SEAMLESS', 'title': loc.feat2Title, 'desc': loc.feat2Desc},
      {'tag': 'ELITE WEAR', 'title': loc.feat4Title, 'desc': loc.feat4Desc},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 섹션1 헤더 배너
        _sectionHeaderBanner(
          sectionKey: 's1',
          engTitle: 'PERFORMANCE',
          engSub: 'SECTION 01',
          korSub: context.loc.t(
            '고성능_스포츠_소재와_기술이_만든_n최상위_퍼포먼스_웨어',
            '고성능 스포츠 소재와 기술이 만든\n최상위 퍼포먼스 웨어',
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.border),
        // ── 섹션1 어드민 이미지 (관리자: 업로드 UI / 일반: 가로 슬라이더)
        if (isAdmin || (_sectionImages['s1'] ?? []).isNotEmpty)
          Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(
              r.w(0),
              isAdmin ? 12 : 0,
              r.w(0),
              r.h(0),
            ),
            child: isAdmin
                ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: r.w(16)),
                    child: _buildAdminImageSection(
                      's1',
                      context.loc.t('섹션1_메인_배너', '섹션1 메인 배너'),
                      isAdmin,
                    ),
                  )
                : _buildSectionImageSlider('s1'),
          ),
        // ── 특징 리스트 제거됨 (ULTRA LIGHT / SEAMLESS / ELITE WEAR)
      ],
    );
  }

  Widget _storedSectionDescription(String sectionKey) {
    final canonicalKey = _canonicalSectionKey(sectionKey);
    final productDescription =
        _productSectionDescriptions[sectionKey] ??
        _productSectionDescriptions[canonicalKey];
    final description = productDescription?.trim() ?? '';
    if (description.isEmpty) return const SizedBox.shrink();
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(24), r.h(8), r.w(24), r.h(22)),
      child: Text(
        description,
        style: TextStyle(
          fontSize: r.sp(12.5),
          color: AppColors.textSecondary,
          height: 1.65,
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 섹션 2: MATERIAL — 탑텐 스타일 소재/기술
  // ═══════════════════════════════════════════════════════════
  // ignore: unused_element
  Widget _buildSection2Material(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final techRows = [
      {'label': 'SEAMLESS', 'desc': loc.feat2Title, 'sub': loc.feat2Desc},
      {'label': 'FAST DRY', 'desc': loc.techDryTitle, 'sub': loc.techDryDesc},
      {
        'label': 'MOISTURE',
        'desc': loc.techAbsorbTitle,
        'sub': loc.techAbsorbDesc,
      },
    ];

    final generalImgs = _sectionImages['s2_general'] ?? [];
    final seamlessImgs = _sectionImages['s2_seamless'] ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 섹션2 헤더 배너
        _sectionHeaderBanner(
          sectionKey: 's2',
          engTitle: 'MATERIAL',
          engSub: 'SECTION 02',
          korSub: context.loc.t(
            '고급_원단과_기능성_소재로_완성한_n쾌적하고_지속_가능한_착용감',
            '고급 원단과 기능성 소재로 완성한\n쾌적하고 지속 가능한 착용감',
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.border),

        // ── 일반봉제 / 심리스 이미지 섹션 ──────────────────────────
        // 하의 카테고리일 때는 숨김
        // 관리자: 두 슬롯 각각 업로드 버튼 표시
        // 일반 사용자: 이미지가 하나라도 있으면 탭 UI로 표시
        if (product.category != context.loc.t('하의', '하의')) ...[
          if (isAdmin)
            _buildSection2FabricAdmin(generalImgs, seamlessImgs, isAdmin)
          else if (generalImgs.isNotEmpty || seamlessImgs.isNotEmpty)
            _buildSection2FabricTabs(generalImgs, seamlessImgs),

          // ── 일반봉제/심리스 이미지 아래 추가 이미지 (관리자: 업로드 UI / 일반: 가로 슬라이더)
          if (isAdmin || (_sectionImages['s2_fabric_extra'] ?? []).isNotEmpty)
            Container(
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(
                r.w(0),
                isAdmin ? 12 : 0,
                r.w(0),
                r.h(0),
              ),
              child: isAdmin
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: r.w(16)),
                      child: _buildAdminImageSection(
                        's2_fabric_extra',
                        context.loc.t('원단_추가_이미지', '원단 추가 이미지'),
                        isAdmin,
                      ),
                    )
                  : _buildSectionImageSlider('s2_fabric_extra'),
            ),
        ],

        // ── 기술 특징 리스트 (SEAMLESS / FAST DRY / MOISTURE)
        // 하의 카테고리: SEAMLESS 숨김, FAST DRY / MOISTURE 표시
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(r.w(20), r.h(8), r.w(20), r.h(0)),
          child: Column(
            children: techRows
                .where(
                  (t) =>
                      product.category != context.loc.t('하의', '하의') ||
                      t['label'] != 'SEAMLESS',
                )
                .toList()
                .asMap()
                .entries
                .map((entry) {
                  final r = Responsive.of(context);

                  final i = entry.key;
                  final t = entry.value;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (i > 0)
                        const Divider(height: 1, color: Color(0xFFE8E8E8)),
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: r.h(18)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '0${i + 1}',
                                style: TextStyle(
                                  fontSize: r.sp(11),
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.border,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            SizedBox(width: r.w(12)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: r.w(7),
                                      vertical: r.h(3),
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    child: Text(
                                      t['label']!,
                                      style: TextStyle(
                                        fontSize: r.sp(9),
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textSecondary,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: r.h(8)),
                                  Text(
                                    t['desc']!,
                                    style: TextStyle(
                                      fontSize: r.sp(14),
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                      height: 1.3,
                                    ),
                                  ),
                                  SizedBox(height: r.h(5)),
                                  Text(
                                    t['sub']!,
                                    style: TextStyle(
                                      fontSize: r.sp(12),
                                      color: const Color(0xFF777777),
                                      height: 1.6,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                })
                .toList(),
          ),
        ),

        // ── 하의길이 참조 이미지 (하의/싱글렛세트만)
        if (_isBottomOrSingletSetProduct(product)) ...[
          _buildGenderLengthImageSection(isAdmin),
        ],

        // ── 소재혼용율 위 이미지 (관리자: 업로드 UI / 일반: 가로 슬라이더)
        if (isAdmin || (_sectionImages['s2_fiber'] ?? []).isNotEmpty)
          isAdmin
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    r.w(16),
                    r.h(0),
                    r.w(16),
                    r.h(0),
                  ),
                  child: _buildAdminImageSection(
                    's2_fiber',
                    context.loc.t('소재혼용율_이미지', '소재혼용율 이미지'),
                    isAdmin,
                  ),
                )
              : _buildSectionImageSlider('s2_fiber'),
      ],
    );
  }

  // ── 섹션2 관리자: 일반봉제 / 심리스 업로드 버튼 (세로 2칸) ──
  Widget _buildSection2FabricAdmin(
    List<String> generalImgs,
    List<String> seamlessImgs,
    bool isAdmin,
  ) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(12), r.w(16), r.h(0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 일반봉제 슬롯
          _buildFabricAdminSlot(
            key: 's2_general',
            label: context.loc.t('일반봉제', '일반봉제'),
            icon: Icons.straighten_rounded,
            color: AppColors.info,
            bgColor: const Color(0xFFE3F2FD),
            imgs: generalImgs,
            isAdmin: isAdmin,
          ),
          SizedBox(height: r.h(16)),
          // 심리스 슬롯
          _buildFabricAdminSlot(
            key: 's2_seamless',
            label: context.loc.t('심리스', '심리스'),
            icon: Icons.blur_circular_rounded,
            color: AppColors.primary,
            bgColor: AppColors.accentSoft,
            imgs: seamlessImgs,
            isAdmin: isAdmin,
          ),
        ],
      ),
    );
  }

  // ── 관리자 패브릭 슬롯 (헤더 뱃지 + 업로드 버튼 + 이미지 목록) ──
  Widget _buildFabricAdminSlot({
    required String key,
    required String label,
    required IconData icon,
    required Color color,
    required Color bgColor,
    required List<String> imgs,
    required bool isAdmin,
  }) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 슬롯 헤더 뱃지
        Container(
          padding: EdgeInsets.symmetric(horizontal: r.w(10), vertical: r.h(7)),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              SizedBox(width: r.w(6)),
              Text(
                label,
                style: TextStyle(
                  fontSize: r.sp(12),
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              SizedBox(width: r.w(6)),
              Text(
                '이미지 ${imgs.length}장',
                style: TextStyle(
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w500,
                  color: color.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: r.h(8)),
        // 업로드 버튼 + 이미지 목록
        _buildAdminImageSection(key, '$label 이미지', isAdmin),
      ],
    );
  }

  // ── 섹션2 일반 사용자: 일반봉제 / 심리스 탭 전환 UI ──
  Widget _buildSection2FabricTabs(
    List<String> generalImgs,
    List<String> seamlessImgs,
  ) {
    return _Section2FabricTabsWidget(
      generalImgs: generalImgs,
      seamlessImgs: seamlessImgs,
      onTapGeneral: (imgs, i) => _openLightbox(imgs, i),
      onTapSeamless: (imgs, i) => _openLightbox(imgs, i),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 포켓시스템 표시 여부: 하의 카테고리 중 타이즈·5부·2.5부만 표시
  // (숏츠·단체주문 상의·세트 등 나머지는 숨김)
  // ═══════════════════════════════════════════════════════════
  // ignore: unused_element
  bool _showPocketSection(ProductModel product) {
    final cat = product.category;
    final sub = product.subCategory;
    final name = product.name;
    // 단체주문은 항상 표시
    if (_isSingletGroupProduct(product)) return true;
    // 하의 카테고리이면서 타이즈·5부·2.5부 포함 시만 표시
    if (cat == context.loc.t('하의', '하의')) {
      return sub.contains(context.loc.t('타이즈', '타이즈')) ||
          name.contains(context.loc.t('타이즈', '타이즈')) ||
          sub.contains(context.loc.t('k_5부', '5부')) ||
          name.contains(context.loc.t('k_5부', '5부')) ||
          sub.contains(context.loc.t('k_25부', '2.5부')) ||
          name.contains(context.loc.t('k_25부', '2.5부'));
    }
    // 상의·세트 등 나머지는 숨김
    return false;
  }

  // ═══════════════════════════════════════════════════════════
  // 섹션 3: POCKET SYSTEM — 탑텐 스타일 기능 리스트
  // ═══════════════════════════════════════════════════════════
  // ignore: unused_element
  Widget _buildSection3Pocket(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final pockets = [
      {
        'tag': 'BACK POCKET',
        'title': loc.pocketTile1Title,
        'desc': loc.pocketTile1Desc,
      },
      {
        'tag': 'PHONE FIT',
        'title': loc.pocketTile3Title,
        'desc': loc.pocketTile3Desc,
      },
      {
        'tag': 'WATER RESIST',
        'title': loc.pocketTile4Title,
        'desc': loc.pocketTile4Desc,
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 섹션3 헤더 배너
        _sectionHeaderBanner(
          sectionKey: 's3',
          engTitle: 'POCKET\nSYSTEM',
          engSub: 'SECTION 03',
          korSub: context.loc.t(
            '실용적인_수납_설계와_방수_기능으로_n운동_중에도_완벽한_편의성',
            '실용적인 수납 설계와 방수 기능으로\n운동 중에도 완벽한 편의성',
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.border),
        // 관리자 섹션 설명은 이미지 유무와 관계없이 표시하고,
        // 이미지는 등록된 경우에만 아래에서 함께 표시합니다.
        _storedSectionDescription('s3'),
        // ── 섹션3 어드민 이미지 (관리자: 업로드 UI / 일반: 가로 슬라이더)
        if (isAdmin || (_sectionImages['s3'] ?? []).isNotEmpty)
          isAdmin
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    r.w(16),
                    r.h(12),
                    r.w(16),
                    r.h(0),
                  ),
                  child: _buildAdminImageSection(
                    's3',
                    context.loc.t('섹션3_포켓_특성', '섹션3 포켓 특성'),
                    isAdmin,
                  ),
                )
              : _buildSectionImageSlider('s3'),

        // ── 포켓 기능 리스트
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(r.w(20), r.h(8), r.w(20), r.h(32)),
          child: Column(
            children: pockets.asMap().entries.map((entry) {
              final r = Responsive.of(context);

              final i = entry.key;
              final p = entry.value;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i > 0)
                    const Divider(height: 1, color: AppColors.surfaceGray),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: r.h(18)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '0${i + 1}',
                            style: TextStyle(
                              fontSize: r.sp(11),
                              fontWeight: FontWeight.w900,
                              color: AppColors.border,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(12)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: r.w(7),
                                  vertical: r.h(3),
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(color: AppColors.primary),
                                ),
                                child: Text(
                                  p['tag']!,
                                  style: TextStyle(
                                    fontSize: r.sp(9),
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                              SizedBox(height: r.h(8)),
                              Text(
                                p['title']!,
                                style: TextStyle(
                                  fontSize: r.sp(15),
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                  height: 1.3,
                                ),
                              ),
                              SizedBox(height: r.h(5)),
                              Text(
                                p['desc']!,
                                style: TextStyle(
                                  fontSize: r.sp(12),
                                  color: const Color(0xFF777777),
                                  height: 1.6,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ※ _buildPocketFeatureTile 제거됨 (탑텐 스타일 인라인으로 교체)

  // ─── 제거됨: 섹션4 COLOR LINE (색상 선택 영역에 통합) ───
  // ─── 제거됨: 섹션5 (미사용 번호) ───
  // ignore: unused_element
  Widget _buildSection5GoljiColors(ProductModel product, bool isAdmin) {
    return const SizedBox.shrink();
  }

  // ═══════════════════════════════════════════════════════════
  // 섹션 4: SIZE CHART (성인 / 주니어 탭) — 실 표시 번호 04
  // ═══════════════════════════════════════════════════════════
  Widget _buildSection6SizeChart(ProductModel product, [bool isAdmin = false]) {
    final r = Responsive.of(context);
    if (_isPaddingSizeChartProduct(product)) {
      return _buildPaddingSizeChart(product, isAdmin);
    }
    final isSportswearGuide = _isGroupOrderGuideProduct(product);
    final adultHeaders = isSportswearGuide
        ? ['사이즈', '가슴둘레', '허리둘레', '엉덩이둘레', '권장 키']
        : [
            'SIZE',
            'HEIGHT\n(cm)',
            'WEIGHT\n(kg)',
            'CHEST\n(cm)',
            'WAIST\n(inch)',
          ];
    final adultRows = isSportswearGuide
        ? const [
            ['S', '84~88', '64~68', '88~92', '160~165'],
            ['M', '88~92', '68~72', '92~96', '165~170'],
            ['L', '92~96', '72~76', '96~100', '170~175'],
            ['XL', '96~100', '76~80', '100~104', '175~180'],
            ['XXL', '100~104', '80~84', '104~108', '180~185'],
            ['XXXL', '104~108', '84~88', '108~112', '185+'],
          ]
        : const [
            ['XS(85)', '154~159', '44~51', '85', '26~28'],
            ['S(90)', '160~165', '52~60', '90', '28~30'],
            ['M(95)', '166~172', '61~71', '95', '30~32'],
            ['L(100)', '172~177', '72~78', '100', '32~34'],
            ['XL(105)', '177~182', '79~85', '105', '34~36'],
            ['2XL(110)', '182~187', '86~91', '110', '36~38'],
            ['3XL(115)', '187~191', '91~96', '115', '38~40'],
          ];
    final juniorHeaders = isSportswearGuide
        ? ['사이즈', '가슴둘레', '허리둘레', '엉덩이둘레', '권장 키']
        : ['SIZE', 'HEIGHT\n(cm)', 'WEIGHT\n(kg)', 'AGE'];
    final juniorRows = isSportswearGuide
        ? const [
            ['XXS', '68~72', '52~56', '72~76', '120~130'],
            ['XS', '72~76', '56~60', '76~80', '130~140'],
            ['S', '76~80', '60~64', '80~84', '140~150'],
            ['M', '80~84', '64~68', '84~88', '150~155'],
            ['L', '84~88', '68~72', '88~92', '155~165'],
          ]
        : const [
            ['J-S(60)', '112~117', '19~21', '6~7'],
            ['J-M(65)', '118~122', '22~24', '7~8'],
            ['J-L(70)', '123~133', '25~28', '8~9'],
            ['J-XL(75)', '130~139', '26~34', '10~11'],
            ['J-2XL(80)', '140~153', '35~43', '-'],
          ];

    final notices = [
      loc.sizeChartDesc1,
      loc.sizeChartDesc2,
      context.loc.t(
        '제품_이미지와_색상은_모니터의_상태에_따라_다소_다르게_보일_수_있습니다',
        '제품 이미지와 색상은 모니터의 상태에 따라 다소 다르게 보일 수 있습니다.',
      ),
      context.loc.t(
        '측정_위치에_따라_1_2cm_정도의_오차가_발생할_수_있습니다',
        '측정 위치에 따라 1~2cm 정도의 오차가 발생할 수 있습니다.',
      ),
      context.loc.t(
        '제품_생산_시기_및_생산지에_따라서_동일_상품_간_컬러_및_혼_98c440',
        '제품 생산 시기 및 생산지에 따라서 동일 상품 간 컬러 및 혼용률 차이가 발생할 수 있습니다.',
      ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(56), r.w(20), r.h(50)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isAdmin || (_sectionImages['s6'] ?? []).isNotEmpty) ...[
            _buildAdminImageSection(
              's6',
              context.loc.t('섹션6_사이즈_차트', '섹션6 사이즈 차트'),
              isAdmin,
            ),
            SizedBox(height: r.h(20)),
          ],
          _storedSectionDescription('s6'),
          const Divider(height: 1, color: AppColors.textPrimary),
          SizedBox(height: r.h(18)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'SIZE\nCHART',
                style: TextStyle(
                  fontSize: r.sp(32),
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  height: 1.0,
                  letterSpacing: -0.5,
                ),
              ),
              const Spacer(),
              Text(
                'NEXTR\n${context.loc.t('투핏_사이즈_조건표_기준', 'NEXTR 사이즈 조건표 기준')}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: r.sp(10),
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.3,
                  height: 1.5,
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(24)),
          _SizeChartTabs(
            adultHeaders: adultHeaders,
            adultRows: adultRows,
            juniorHeaders: juniorHeaders,
            juniorRows: juniorRows,
            loc: loc,
          ),
          SizedBox(height: r.h(30)),
          ...notices.asMap().entries.map(
            (entry) => Padding(
              padding: EdgeInsets.only(bottom: r.h(9)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (entry.key + 1).toString().padLeft(2, '0'),
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(width: r.w(9)),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: r.sp(11),
                        color: AppColors.textSecondary,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _isPaddingSizeChartProduct(ProductModel product) {
    final searchable = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase();
    return searchable.contains('패딩') ||
        searchable.contains('padding') ||
        searchable.contains('puffer');
  }

  bool _isQuiltingHoodPaddingProduct(ProductModel product) {
    return _isQuiltingHoodPaddingProductModel(product);
  }

  bool _isDownVestSizeChartProduct(ProductModel product) {
    final searchable = [
      product.name,
      product.category,
      product.middleCategory,
      product.subCategory,
    ].join(' ').toLowerCase();
    return searchable.contains('다운 베스트') ||
        searchable.contains('다운베스트') ||
        searchable.contains('down vest') ||
        searchable.contains('downvest') ||
        searchable.contains('조끼패딩') ||
        searchable.contains('패딩조끼') ||
        searchable.contains('padded vest') ||
        searchable.contains('puffer vest') ||
        searchable.contains('vest') ||
        searchable.contains('은이온') ||
        searchable.contains('축열');
  }

  Widget _buildPaddingSizeChart(ProductModel product, bool isAdmin) {
    final r = Responsive.of(context);
    final isQuiltingHoodPadding = _isQuiltingHoodPaddingProduct(product);
    final isDownVest = _isDownVestSizeChartProduct(product);
    final isLoukes = _isLoukesIvoryDown(product);
    final headers = isQuiltingHoodPadding || isDownVest
        ? [
            isQuiltingHoodPadding ? '쇼핑몰 등록 옵션' : '표기 사이즈',
            '가슴단면\n(cm)',
            '총장\n(cm)',
            '어깨너비\n(cm)',
            isQuiltingHoodPadding ? '오리털 충전량' : '공식 다운 충전량',
            '추천 사이즈',
          ]
        : [
            '표기 사이즈\n(신장)',
            '가슴단면\n(cm)',
            '총장\n(cm)',
            '어깨너비\n(cm)',
            '소매길이\n(cm)',
            '추천 사이즈',
          ];
    final rows = isQuiltingHoodPadding
        ? <List<String>>[
            ['S (165)', '❌ 미출시', '❌ 미출시', '❌ 미출시', '❌ 생산 없음', '옵션 제외 필수'],
            ['M (170)', '54.5', '68', '45', '55g', '여성 66~77 / 남성 90~95'],
            ['L (175)', '56.5', '70', '46.5', '60g', '남성 정 95 ~ 슬림 100'],
            ['XL (180) 📍촬영제품', '59', '72', '48', '65g', '남성 100 (정사이즈)'],
            ['2XL (185)', '61.5', '74', '49.5', '70g', '남성 105'],
            ['3XL (190)', '64', '76', '51', '75g', '남성 110'],
            ['4XL (195)', '66.5', '78', '52.5', '80g', '남성 115 이상'],
          ]
        : isDownVest
        ? <List<String>>[
            ['M', '56', '69', '44.5', '55g', '여성 77 / 남성 90 ~ 95'],
            ['L', '58', '71', '46', '60g', '남성 95 ~ 정 100'],
            ['XL 📍촬영제품', '60.5', '73', '47.5', '65g', '남성 100(여유) ~ 정 105'],
            ['2XL', '63', '75', '49', '70g', '남성 105 (여유핏)'],
            ['3XL', '65.5', '77', '50.5', '75g', '남성 110'],
            ['4XL', '68', '79', '52', '80g', '남성 115 이상'],
          ]
        : isLoukes
        ? <List<String>>[
            ['S (165)', '52', '66', '43', '60', '여성 55'],
            ['M (170)', '54', '68', '44.5', '61.5', '여성 66 / 남성 90'],
            ['L (175)', '56', '70', '46', '63', '남성 95'],
            ['XL (180) 📍', '58.5', '72', '47.5', '64.5', '남성 100 (정사이즈)'],
            ['2XL (185)', '61', '74', '49', '66', '남성 105'],
            ['3XL (190)', '63.5', '76', '50.5', '67', '남성 110'],
          ]
        : <List<String>>[
            ['S (165)', '56', '102', '45', '60', '여성 55 ~ 66 (루즈핏)'],
            ['M (170)', '58', '105', '47', '62', '여성 77 / 남성 95'],
            ['L (175)', '60', '108', '49', '64', '남성 100'],
            ['XL (180) 📍', '63', '112', '51', '65', '남성 105 (여유핏)'],
            ['2XL (185)', '66', '115', '53', '66', '남성 110 (XXL)'],
            ['3XL (190)', '69', '118', '55', '67', '남성 115 이상'],
          ];
    final notices = [
      if (isQuiltingHoodPadding)
        'S 사이즈는 미출시·생산되지 않아 쇼핑몰 등록 옵션에서 제외해야 합니다. 구매 가능한 옵션은 M~4XL입니다.',
      if (isQuiltingHoodPadding)
        '단위: cm · 가슴은 단면 기준입니다. XL(180)은 촬영 제품이며, 실측은 측정 방법에 따라 오차가 발생할 수 있습니다.',
      if (isDownVest && !isQuiltingHoodPadding)
        '단위: cm · 가슴은 단면 기준입니다. 다양한 이너 위에 여유롭게 걸치는 레귤러 여유핏으로, 맨투맨·후드티·플리스 위에도 편하게 입을 수 있도록 품과 암홀에 여유를 더했습니다.',
      if (isDownVest && !isQuiltingHoodPadding)
        '사이즈 선택 TIP: 평소 남성 100~105를 착용한다면 XL을 추천합니다. 가슴단면 60.5cm로 가을 상의나 플리스 위에 레이어드하기 좋은 사이즈입니다.',
      if (!isDownVest && !isQuiltingHoodPadding && isLoukes)
        '정사이즈 Regular Fit 기준입니다. 두꺼운 맨투맨을 레이어드하면 한 사이즈 업을 권장합니다.',
      if (!isDownVest && !isQuiltingHoodPadding && !isLoukes)
        '실측 치수는 원단 특성 및 측정 방식에 따라 1~3cm가량 오차가 발생할 수 있습니다.',
      if (!isDownVest && !isQuiltingHoodPadding && isLoukes)
        '측정 방법이나 재생산 공정에 따라 1~2cm의 실측 오차가 있을 수 있습니다.',
      if (isDownVest) '실측 치수는 원단 특성 및 측정 방식에 따라 1~3cm가량 오차가 발생할 수 있습니다.',
      '가슴둘레 단면은 옷을 평평하게 바닥에 펴놓고 양쪽 겨드랑이 밑점 사이를 잰 수치입니다. 전체 둘레를 원하시면 단면 값에 x2를 하시면 됩니다.',
      context.loc.t(
        '제품_이미지와_색상은_모니터의_상태에_따라_다소_다르게_보일_수_있습니다',
        '제품 이미지와 색상은 모니터의 상태에 따라 다르게 보일 수 있습니다.',
      ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(42), r.w(20), r.h(38)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isAdmin || (_sectionImages['s6'] ?? []).isNotEmpty) ...[
            _buildAdminImageSection(
              's6',
              context.loc.t('섹션6_사이즈_차트', '섹션6 사이즈 차트'),
              isAdmin,
            ),
            SizedBox(height: r.h(20)),
          ],
          _storedSectionDescription('s6'),
          const Divider(height: 1, color: AppColors.textPrimary),
          SizedBox(height: r.h(18)),
          Text(
            'SIZE\nCHART',
            style: TextStyle(
              fontSize: r.sp(32),
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
              height: 1.0,
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: r.h(8)),
          Text(
            isQuiltingHoodPadding
                ? 'M~4XL 성인 사이즈 기준 · S 미출시'
                : isDownVest
                ? '다양한 이너 위에 여유롭게 걸치는 핏'
                : '패딩·롱패딩 공통 성인 사이즈 기준',
            style: TextStyle(
              fontSize: r.sp(11),
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (isDownVest && !isQuiltingHoodPadding) ...[
            SizedBox(height: r.h(10)),
            Text(
              '맨투맨·후드티·플리스 위에도 편하게 입을 수 있도록 품과 암홀에 여유를 더한 레귤러 여유핏입니다.\n단위: cm · 가슴은 단면 기준',
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textSecondary,
                height: 1.6,
              ),
            ),
          ],
          SizedBox(height: r.h(18)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: r.w(720),
              child: _SizeChartTabs(
                adultHeaders: headers,
                adultRows: rows,
                juniorHeaders: const [],
                juniorRows: const [],
                showJunior: false,
                loc: loc,
              ),
            ),
          ),
          SizedBox(height: r.h(22)),
          ...notices.asMap().entries.map(
            (entry) => Padding(
              padding: EdgeInsets.only(bottom: r.h(9)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (entry.key + 1).toString().padLeft(2, '0'),
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: r.sp(10),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(width: r.w(9)),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: r.sp(11),
                        color: AppColors.textSecondary,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 사이즈 테이블 공통 빌더 (골지 질감 다크 테마)
  // ignore: unused_element
  Widget _buildSizeTable(List<String> headers, List<List<String>> rows) {
    return _buildRibSizeTable(headers, rows);
  }

  Widget _buildRibSizeTable(List<String> headers, List<List<String>> rows) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Column(
        children: [
          // 헤더 행
          _RibTableHeader(headers: headers),
          // 데이터 행
          ...rows.asMap().entries.map(
            (e) => _RibTableRow(
              values: e.value,
              isEven: e.key.isEven,
              isLast: e.key == rows.length - 1,
              isSizeCol: true,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 판매처·배송·교환·반품·고객센터 NOTICE
  // 상품 필수정보(제조연월·제조사·제조국·수입자·원산지)는 노출하지 않고,
  // 구매 전 필요한 판매처 및 주문 후 안내만 표시합니다.
  // ═══════════════════════════════════════════════════════════
  // ignore: unused_element
  Widget _buildShippingReturnNotice(ProductModel product) {
    final r = Responsive.of(context);
    final isGroup = _isGroupOrderProduct(product);
    final isSportswear = _isGroupOrderGuideProduct(product);
    final preparation = isGroup
        ? '주문 확정 후 제작·검수, 14~21일 소요'
        : '재고에 따라 2일에서 7일 소요';

    Widget row(String label, String value) => Padding(
      padding: EdgeInsets.symmetric(vertical: r.h(6)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: r.w(92),
            child: Text(
              label,
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textPrimary,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );

    Widget card(String title, List<Widget> children) => Container(
      margin: EdgeInsets.only(bottom: r.h(12)),
      padding: EdgeInsets.fromLTRB(r.w(14), r.h(14), r.w(14), r.h(12)),
      decoration: BoxDecoration(
        color: isSportswear ? Colors.white : const Color(0xFFF7F7F7),
        border: isSportswear
            ? const Border(bottom: BorderSide(color: AppColors.border))
            : null,
        borderRadius: isSportswear ? null : BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: r.sp(16),
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: r.h(8)),
          ...children,
        ],
      ),
    );

    return Container(
      color: isSportswear ? Colors.white : const Color(0xFFF7F7F7),
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(22), r.w(16), r.h(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'NOTICE',
            style: TextStyle(
              fontSize: r.sp(11),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
              color: AppColors.accent,
            ),
          ),
          SizedBox(height: r.h(6)),
          Text(
            '판매처 및 이용 안내',
            style: TextStyle(
              fontSize: r.sp(23),
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: r.h(16)),
          card('판매처 정보', [
            row('상호', AppConstants.companyName),
            row('대표자', AppConstants.ceoName),
            row('사업자등록번호', AppConstants.businessRegNumber),
            row('통신판매업 신고번호', AppConstants.ecommerceRegNumber),
            row('사업장 주소', AppConstants.companyAddress),
            row('고객센터', AppConstants.customerServicePhone),
            row('이메일', AppConstants.customerServiceEmail),
          ]),
          card('배송 안내', [
            row('상품 준비', preparation),
            row(
              '배송비',
              product.isFreeShipping
                  ? '무료배송'
                  : '${_fmt(AppConstants.standardShippingFee)}원 (${_fmt(AppConstants.freeShippingThreshold)}원 이상 구매 시 무료)',
            ),
            row('배송 지연', '주문량·연휴·재고 상황에 따라 출고가 지연되거나 품절될 수 있습니다.'),
            row('도서·산간', '지역에 따라 추가 운임이 발생할 수 있습니다.'),
          ]),
          card('교환·환불·반품 안내', [
            row(
              '신청 기간',
              isGroup
                  ? '단체 맞춤제작은 단순 변심·사이즈 변경·개인 사유로 교환·반품 불가 (의류 자체 불량·오제작·오배송·배송 중 파손은 예외)'
                  : '상품 수령 후 7일 이내, 상품 훼손·사용 전 신청',
            ),
            row('반품 주소', '${AppConstants.companyAddress} (접수 전 고객센터 확인)'),
            row(
              '왕복 배송비',
              '${_fmt(AppConstants.standardShippingFee * 2)}원 (단순 변심 기준)',
            ),
            row('포장 방법', '상품과 구성품을 훼손 없이 원래 포장 상태에 가깝게 재포장해 주세요.'),
            row('주의사항', '사용 흔적, 세탁, 향수·화장품 오염, 구성품 누락 시 교환·반품이 제한될 수 있습니다.'),
          ]),
          card('고객센터', [
            row('전화', AppConstants.customerServicePhone),
            row('상담시간', AppConstants.customerServiceHours),
            row('이메일', AppConstants.customerServiceEmail),
          ]),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _buildQnaSection(ProductModel product) {
    final r = Responsive.of(context);
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(28), r.w(20), r.h(34)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Q&A',
            style: TextStyle(
              fontSize: r.sp(11),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              color: AppColors.accent,
            ),
          ),
          SizedBox(height: r.h(10)),
          Text(
            '상품 문의',
            style: TextStyle(
              fontSize: r.sp(22),
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: r.h(10)),
          Text(
            '${product.name}의 사이즈, 소재, 배송 일정 등 궁금한 점을 상담해 주세요.',
            style: TextStyle(
              fontSize: r.sp(13),
              height: 1.6,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: r.h(18)),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _openInternalProductChat(product),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('쇼핑몰 채팅상담'),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 리뷰 섹션
  // ═══════════════════════════════════════════════════════════
  Widget _buildReviewSection(ProductModel product) {
    return Consumer<ReviewProvider>(
      builder: (_, reviewProv, __) {
        final r = Responsive.of(context);
        final reviews = reviewProv.getProductReviews(product.id);
        final avg = reviewProv.getProductRating(product.id);

        return Padding(
          padding: EdgeInsets.fromLTRB(r.w(20), r.h(36), r.w(20), r.h(28)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 1, color: AppColors.border),
              SizedBox(height: r.h(20)),
              Text(
                'REVIEW / ${reviews.length}',
                style: TextStyle(
                  fontSize: r.sp(11),
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                  letterSpacing: 1.25,
                ),
              ),
              SizedBox(height: r.h(10)),
              Text(
                loc.productReviewLabel,
                style: TextStyle(
                  fontSize: r.sp(22),
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
              if (avg > 0) ...[
                SizedBox(height: r.h(14)),
                Row(
                  children: [
                    Text(
                      avg.toStringAsFixed(1),
                      style: TextStyle(
                        fontSize: r.sp(40),
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(width: r.w(12)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: List.generate(
                            5,
                            (i) => Icon(
                              Icons.star_rounded,
                              size: 20,
                              color: i < avg.floor()
                                  ? AppColors.accent
                                  : AppColors.border,
                            ),
                          ),
                        ),
                        SizedBox(height: r.h(4)),
                        Text(
                          '${reviews.length}개 리뷰',
                          style: TextStyle(
                            fontSize: r.sp(12),
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
              SizedBox(height: r.h(18)),
              TextButton(
                onPressed: () {
                  final allReviews = context
                      .read<ReviewProvider>()
                      .getProductReviews(product.id);
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) =>
                        _AllReviewsSheet(product: product, reviews: allReviews),
                  );
                },
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: AppColors.textPrimary,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.loc.moreReviews,
                      style: TextStyle(
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_forward_rounded, size: 16),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 예시 리뷰 제거됨 - 실제 회원 리뷰만 표시

  // ignore: unused_element
  Widget _reviewChip(String text) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(8), vertical: r.h(3)),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: r.sp(10), color: AppColors.textSecondary),
      ),
    );
  }

  // ─── 같은 디자인·다른 색상 추천 ────────────────────────────────
  Widget _buildSameDesignColorRecommendations(ProductModel product) {
    final code = product.productCode.trim();
    if (code.isEmpty) return const SizedBox.shrink();
    final siblings = context
        .read<ProductProvider>()
        .products
        .where(
          (p) =>
              p.id != product.id &&
              p.isActive &&
              p.productCode.trim() == code &&
              p.colors.join('|') != product.colors.join('|'),
        )
        .take(8)
        .toList();
    if (siblings.isEmpty) return const SizedBox.shrink();
    final r = Responsive.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(r.w(16), r.h(22), r.w(16), r.h(10)),
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.loc.t('같은_디자인_다른_색상', '같은 디자인, 다른 색상'),
            style: TextStyle(
              fontSize: r.sp(17),
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: r.h(5)),
          Text(
            context.loc.t('구매하기_아래_추천', '구매하기 아래에서 다른 색상도 확인해 보세요.'),
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: r.h(12)),
          SizedBox(
            height: r.isMobile ? 190 : 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: siblings.length,
              separatorBuilder: (_, __) => SizedBox(width: r.w(10)),
              itemBuilder: (_, index) {
                final sibling = siblings[index];
                final colorLabel = sibling.colors.isEmpty
                    ? ''
                    : sibling.colors.join(' · ');
                return SizedBox(
                  width: r.isMobile ? 128 : 150,
                  child: GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProductDetailScreen(product: sibling),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 4 / 5,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: sibling.images.isNotEmpty
                                ? NetImage(
                                    sibling.images.first,
                                    fit: BoxFit.cover,
                                    alignment: Alignment.topCenter,
                                  )
                                : Container(
                                    color: AppColors.surface,
                                    child: const Icon(
                                      Icons.image_outlined,
                                      color: AppColors.textHint,
                                    ),
                                  ),
                          ),
                        ),
                        SizedBox(height: r.h(7)),
                        Text(
                          colorLabel.isEmpty ? sibling.name : colorLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(height: r.h(3)),
                        Text(
                          '${_fmt(sibling.price)}원',
                          style: TextStyle(
                            fontSize: r.sp(12),
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 하단 바 (탑텐 스타일)
  // ═══════════════════════════════════════════════════════════
  Widget _buildBottomBar(ProductModel product) {
    final r = Responsive.of(context);
    final buyNowLabel = context.loc.t('바로구매', '바로구매');
    final compactTextStyle = TextStyle(
      fontWeight: FontWeight.w500,
      fontSize: r.sp(14),
      letterSpacing: -0.1,
    );

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            r.isMobile ? r.contentGutter : r.w(16),
            r.isNarrowMobile ? 8.0 : r.h(10),
            r.isMobile ? r.contentGutter : r.w(16),
            r.isNarrowMobile ? 8.0 : r.h(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isGroupOrderProduct(product))
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
                    icon: const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 18,
                    ),
                    label: Text(
                      '판매자에게 문의하기',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: r.sp(15),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(
                        color: AppColors.border,
                        width: 0.8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => _openGroupOrderForm(product),
                  ),
                )
              else if (product.isSoldOut)
                Consumer<UserProvider>(
                  builder: (_, up, __) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.loc.t('현재_품절된_상품입니다', '현재 품절된 상품입니다'),
                        style: TextStyle(
                          fontSize: r.sp(12),
                          color: AppColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: r.h(5)),
                      TextButton.icon(
                        onPressed: () => _showRestockAlert(product, up),
                        icon: const Icon(
                          Icons.notifications_active_rounded,
                          size: 16,
                        ),
                        label: Text(
                          context.loc.t('재입고_알림_신청', '재입고 알림 신청'),
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: r.sp(14),
                          ),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Consumer<UserProvider>(
                      builder: (_, up, __) {
                        final isWish = up.isInWishlist(product.id);
                        return IconButton(
                          tooltip: context.loc.t('찜하기', '찜하기'),
                          onPressed: () {
                            if (up.isLoggedIn) {
                              up.toggleWishlist(product.id);
                              if (!isWish) {
                                AnalyticsService.logAddToWishlist(
                                  itemId: product.id,
                                  itemName: product.name,
                                  price: product.price,
                                );
                              }
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(loc.loginRequired)),
                              );
                            }
                          },
                          icon: Icon(
                            isWish
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isWish
                                ? AppColors.error
                                : AppColors.textPrimary,
                          ),
                        );
                      },
                    ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () => _addToCart(product),
                        icon: const Icon(Icons.shopping_bag_outlined, size: 17),
                        label: Text(
                          context.loc.t('장바구니', '장바구니'),
                          style: compactTextStyle,
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    Container(width: 1, height: 18, color: AppColors.border),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () => _showBuyNowSheet(product),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                        label: Text(buyNowLabel, style: compactTextStyle),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── 포켓 인포 박스 ───────────────────────────────────────────
  // ignore: unused_element
  Widget _pocketInfoBox(String label, String value) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.all(r.w(12)),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white70,
              fontSize: r.sp(10),
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: r.h(5)),
          Text(
            value,
            style: TextStyle(
              color: Colors.white,
              fontSize: r.sp(12),
              fontWeight: FontWeight.w800,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  // ─── 기장 설명 텍스트 ─────────────────────────────────────────
  // ignore: unused_element
  String _getLengthDesc(String label) {
    switch (label) {
      case '9부':
        return context.loc.t(
          '발목_바로_위까지_오는_풀_레깅스_스타일',
          '발목 바로 위까지 오는 풀 레깅스 스타일',
        );
      case '5부':
        return context.loc.t('무릎_약간_위_가장_범용적인_기장', '무릎 약간 위, 가장 범용적인 기장');
      case '4부':
        return context.loc.t('무릎_바로_위_활동적인_스타일', '무릎 바로 위, 활동적인 스타일');
      case '3부':
        return context.loc.t('허벅지_중간_경쾌한_움직임', '허벅지 중간, 경쾌한 움직임');
      case '2.5부':
        return context.loc.t('허벅지_상단_스피드_특화', '허벅지 상단, 스피드 특화');
      case '숏쇼츠':
        return context.loc.t(
          'k_25부보다_짧은_초단_디자인_스피드_경기용',
          '2.5부보다 짧은 초단 디자인, 스피드 경기용',
        );
      default:
        return '';
    }
  }

  // ─── 주문 유형 선택 모달 ────────────────────────────────────────
  /// 단체주문 버튼 표시 여부.
  /// 등록된 단체주문 상품만 표시합니다.
  bool _showGroupOrderBtn(ProductModel p) {
    return p.isGroupOnly || p.isGroup || widget.groupOrderContext;
  }

  // ignore: unused_element
  void _showOrderModal(ProductModel product) {
    final r = Responsive.of(context);

    final isSingletProduct = product.name.contains('싱글렛');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: EdgeInsets.fromLTRB(
            r.w(20),
            r.h(20),
            r.w(20),
            MediaQuery.of(context).padding.bottom + 24,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                SizedBox(height: r.h(20)),
                Text(
                  loc.purchaseTypeTitle,
                  style: TextStyle(
                    fontSize: r.sp(18),
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(height: r.h(6)),
                Text(
                  loc.purchaseTypeSubtitle,
                  style: TextStyle(
                    fontSize: r.sp(13),
                    color: AppColors.textSecondary,
                  ),
                ),

                // ── 싱글렛 전용: 성별·타입 선택 ──
                if (isSingletProduct) ...[
                  SizedBox(height: r.h(20)),
                  Container(
                    padding: EdgeInsets.all(r.w(16)),
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.accessibility_new_rounded,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: r.w(6)),
                            Text(
                              loc.singletOptionLabel,
                              style: TextStyle(
                                fontSize: r.sp(14),
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: r.h(14)),
                        // 성별 선택
                        Text(
                          context.watch<LanguageProvider>().loc.gender,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        SizedBox(height: r.h(8)),
                        Row(
                          children: ['남성', context.loc.t('여성', '여성')].map((g) {
                            final r = Responsive.of(context);

                            final isSelected =
                                _singletGender == (g == '남성' ? '남' : '여');
                            return Expanded(
                              child: GestureDetector(
                                onTap: () => setSheetState(() {
                                  setState(
                                    () => _singletGender =
                                        g == context.loc.t('남성', '남성')
                                        ? '남'
                                        : '여',
                                  );
                                }),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  margin: EdgeInsets.only(right: r.w(8)),
                                  padding: EdgeInsets.symmetric(
                                    vertical: r.h(10),
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColors.primary
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? AppColors.primary
                                          : AppColors.border,
                                      width: isSelected ? 2 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        g == context.loc.t('남성', '남성')
                                            ? Icons.male_rounded
                                            : Icons.female_rounded,
                                        size: 16,
                                        color: isSelected
                                            ? Colors.white
                                            : AppColors.textSecondary,
                                      ),
                                      SizedBox(width: r.w(6)),
                                      Text(
                                        g,
                                        style: TextStyle(
                                          fontSize: r.sp(13),
                                          fontWeight: FontWeight.w700,
                                          color: isSelected
                                              ? Colors.white
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        SizedBox(height: r.h(14)),
                        // 타입 선택
                        Text(
                          loc.styleTypeLabel,
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        SizedBox(height: r.h(8)),
                        // A타입(레이서백) 카드 제거 → B타입(스쿱넥)만 표시
                        Row(
                          children:
                              [
                                {
                                  'type': 'B',
                                  'label': loc.singletTypeB,
                                  'desc': loc.singletTypeBDesc,
                                },
                              ].map((t) {
                                final r = Responsive.of(context);

                                final isSelected = _singletType == t['type'];
                                return Expanded(
                                  child: GestureDetector(
                                    onTap: () => setSheetState(() {
                                      setState(() => _singletType = t['type']!);
                                    }),
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 150,
                                      ),
                                      margin: EdgeInsets.only(right: r.w(8)),
                                      padding: EdgeInsets.symmetric(
                                        vertical: r.h(10),
                                        horizontal: r.w(12),
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppColors.primary
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isSelected
                                              ? AppColors.primary
                                              : AppColors.border,
                                          width: isSelected ? 2 : 1,
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            t['label']!,
                                            style: TextStyle(
                                              fontSize: r.sp(13),
                                              fontWeight: FontWeight.w800,
                                              color: isSelected
                                                  ? Colors.white
                                                  : AppColors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            t['desc']!,
                                            style: TextStyle(
                                              fontSize: r.sp(11),
                                              fontWeight: FontWeight.w500,
                                              color: isSelected
                                                  ? Colors.white70
                                                  : AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],

                SizedBox(height: r.h(20)),
                _orderTypeBtn(
                  emoji: '🛍️',
                  title: loc.orderTypeReadyMadeTitle,
                  description: loc.orderTypeReadyMadeDesc,
                  tags: [
                    loc.orderTypeReadyMadeTag1,
                    loc.orderTypeReadyMadeTag2,
                  ],
                  color: AppColors.primary,
                  onTap: () {
                    Navigator.pop(context);
                    _directProceedToCheckout(product);
                  },
                ),
                // 단체주문 버튼: 라운드티, 싱글렛세트, 싱글렛, 타이즈 카테고리만 표시
                if (_showGroupOrderBtn(product)) ...[
                  SizedBox(height: r.h(12)),
                  // 기성품 + 단체전용 모두 선택된 경우 → 두 버튼 따로 표시
                  if (product.isReadyMade &&
                      _isSingletGroupProduct(product)) ...[
                    _orderTypeBtn(
                      emoji: '📦',
                      title: '판매자에게 문의하기',
                      description: context.loc.t(
                        '기성_디자인_그대로_단체_수량으로_주문',
                        '기성 디자인 그대로 단체 수량으로 주문',
                      ),
                      tags: ['기성품', context.loc.t('빠른납기', '빠른납기')],
                      color: AppColors.primary,
                      onTap: () {
                        Navigator.pop(context);
                        _openGroupOrderForm(product);
                      },
                    ),
                    SizedBox(height: r.h(10)),
                    _orderTypeBtn(
                      emoji: '👥',
                      title: '판매자에게 문의하기',
                      description: loc.orderTypeGroupCustomDesc,
                      tags: [
                        loc.orderTypeGroupCustomTag1,
                        loc.orderTypeGroupCustomTag2,
                      ],
                      color: AppColors.error,
                      onTap: () {
                        Navigator.pop(context);
                        _openGroupOrderForm(product);
                      },
                    ),
                  ] else
                    _orderTypeBtn(
                      emoji: product.isReadyMade ? '📦' : '📝',
                      title: '단체주문하기',
                      description: '주문서를 작성하고 쇼핑몰에서 결제합니다.',
                      tags: product.isReadyMade
                          ? ['기성품', context.loc.t('빠른납기', '빠른납기')]
                          : [
                              loc.orderTypeGroupCustomTag1,
                              loc.orderTypeGroupCustomTag2,
                            ],
                      color: product.isReadyMade
                          ? AppColors.primary
                          : AppColors.error,
                      onTap: () {
                        Navigator.pop(context);
                        _openGroupOrderForm(product);
                      },
                    ),
                ],
                SizedBox(height: r.h(8)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _orderTypeBtn({
    required String emoji,
    required String title,
    required String description,
    required List<String> tags,
    required Color color,
    required VoidCallback onTap,
  }) {
    final r = Responsive.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(r.w(16)),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Text(emoji, style: TextStyle(fontSize: r.sp(28))),
            SizedBox(width: r.w(14)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: r.sp(15),
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  SizedBox(height: r.h(3)),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: r.sp(12),
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: r.h(6)),
                  Wrap(
                    spacing: 6,
                    children: tags
                        .map(
                          (t) => Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r.w(8),
                              vertical: r.h(2),
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              t,
                              style: TextStyle(
                                fontSize: r.sp(11),
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: color),
          ],
        ),
      ),
    );
  }

  // ─── 기성품 직접 결제 진행 ─────────────────────────────────────
  void _directProceedToCheckout(ProductModel product) {
    _showBuyNowSheet(product);
  }

  // ─── 재입고 알림 신청 ───────────────────────────────────────────
  void _showRestockAlert(ProductModel product, UserProvider up) async {
    if (!up.isLoggedIn) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.loginRequired)));
      return;
    }
    final user = up.user!;
    final email = user.email.isNotEmpty ? user.email : '';

    // Firestore에 재입고 알림 등록
    try {
      final r = Responsive.of(context);

      final db = FirebaseFirestore.instance;
      final docId = '${product.id}_${user.id}';
      final alertRef = db.collection('restock_alerts').doc(docId);
      final existing = await alertRef.get();
      final existingData = existing.data();
      // 아직 발송되지 않은 신청을 다시 저장하면서 대기 상태를 초기화하지 않습니다.
      // 사용자가 반복 클릭해도 신청 1건만 유지되어 중복 알림을 방지합니다.
      final alreadyWaiting =
          existing.exists &&
          existingData != null &&
          existingData['notified'] != true &&
          existingData['isNotified'] != true;
      if (!alreadyWaiting) {
        await alertRef.set({
          'productId': product.id,
          'productName': product.name,
          'userId': user.id,
          'userName': user.name,
          'userEmail': email,
          'requestedAt': FieldValue.serverTimestamp(),
          'platform': kIsWeb ? 'web' : 'android',
          // 발송 서비스가 조회하는 필드명과 일치시킵니다.
          'notified': false,
          'isNotified': false,
        }, SetOptions(merge: true));
      }
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: AppColors.info,
                size: 22,
              ),
              SizedBox(width: r.w(8)),
              Text(
                context.loc.t('재입고_알림_신청_완료', '재입고 알림 신청 완료'),
                style: TextStyle(
                  fontSize: r.sp(16),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: TextStyle(
                  fontSize: r.sp(14),
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              SizedBox(height: r.h(8)),
              Text(
                '재입고 시 ${email.isNotEmpty ? email : context.loc.t('등록된_연락처', '등록된 연락처')}로 알림을 보내드립니다.',
                style: TextStyle(
                  fontSize: r.sp(13),
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.info,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.loc.t('확인', '확인')),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.loc.t('신청 실패 _', '신청 실패: $e')),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  // ─── 기성품 옵션 선택 + 다중담기 시트 (장바구니/바로구매 공통) ───
  void _showBuyNowSheet(ProductModel product) {
    if (_isGroupOrderProduct(product)) {
      _openGroupOrderForm(product);
      return;
    }
    // 바로구매는 로그인 필수
    final user = context.read<UserProvider>().user;
    if (user == null) {
      final l = context.read<LanguageProvider>().loc;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.loginRequired),
          backgroundColor: AppColors.error,
          action: SnackBarAction(
            label: l.login,
            textColor: Colors.white,
            onPressed: () => Navigator.pushNamed(context, '/login'),
          ),
        ),
      );
      return;
    }
    _showReadyMadeOptionSheet(product, isBuyNow: true);
  }

  // ignore: unused_element
  void _showBottomLengthSheet(ProductModel product) {
    _showReadyMadeOptionSheet(product, isBuyNow: false);
  }

  void _addToCart(ProductModel product) {
    _showReadyMadeOptionSheet(product, isBuyNow: false);
  }

  void _showReadyMadeOptionSheet(
    ProductModel product, {
    required bool isBuyNow,
  }) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.84,
          child: _ReadyMadeOptionSheet(
            product: product,
            isBuyNow: isBuyNow,
            calcExtraForColor: (color) => _calcExtraForColor(product, color),
            hideColorExtraPrice:
                product.isReadyMade &&
                (product.category.contains('상의') ||
                    product.subCategory.contains('싱글렛') ||
                    product.name.contains('싱글렛')) &&
                !product.subCategory.contains('세트') &&
                !product.name.contains('세트'),
            onCartUpdated: () {
              if (mounted) setState(() {});
            },
          ),
        ),
      ),
    );
  }

  // 현재 선택된 색상의 추가금액 계산
  double _calcExtraForColor(ProductModel product, String color) {
    final isSingletReadyMade =
        product.isReadyMade &&
        (product.category.contains('상의') ||
            product.subCategory.contains('싱글렛') ||
            product.name.contains('싱글렛')) &&
        !product.subCategory.contains('세트') &&
        !product.name.contains('세트');
    if (isSingletReadyMade) return 0.0;
    final configured = product.colorPrices[color];
    if (configured != null) return configured;
    // 기성품은 관리자에서 색상별 추가요금을 명시한 경우에만 부과합니다.
    // 색상별 추가금은 관리자 설정이 있을 때만 적용한다. 설정이 없으면
    // 상품 유형과 색상에 관계없이 기본값은 0원이다.
    return 0.0;
  }

  // 실제 장바구니 추가 처리
  // ignore: unused_element
  void _doAddToCart(
    ProductModel product,
    String size,
    String color,
    String? bottomLength,
    int qty,
  ) {
    final r = Responsive.of(context);

    // ignore: unused_local_variable
    final extra = _calcExtraForColor(product, color);
    context.read<CartProvider>().addItem(
      product,
      size,
      color,
      quantity: qty,
      extraPrice: extra,
    );
    AnalyticsService.logAddToCart(
      itemId: product.id,
      itemName: product.name,
      price: product.price + extra,
      quantity: qty,
      category: product.category,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 18,
            ),
            SizedBox(width: r.w(8)),
            Expanded(
              child: Text(
                loc.addedToCartMsg(bottomLength),
                style: TextStyle(fontSize: r.sp(13)),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        action: SnackBarAction(
          label: loc.viewCartLabel,
          textColor: AppColors.accent,
          onPressed: () => Navigator.pushNamed(context, '/cart'),
        ),
      ),
    );
  }

  // ─── 공통 섹션 헤더 ───
  // ── 탑텐 스타일 섹션 헤더: 얇은 상단 라인 + 영문 대제목 + 한글 서브 ──
  // _sectionHeader: 검정 포인트 라인만 표시 (텍스트 제거)
  // ignore: unused_element
  Widget _sectionHeader(String num, String title, String sub) =>
      Container(width: 28, height: 2, color: AppColors.primary);

  // ─── 사이즈 가이드 ───
  // ignore: unused_element
  void _showSizeGuide() {
    final r = Responsive.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: MediaQuery.of(context).size.height * 0.7,
        padding: EdgeInsets.all(r.w(20)),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: r.h(16)),
            Text(
              context.watch<LanguageProvider>().loc.sizeGuideTitle,
              style: TextStyle(fontSize: r.sp(17), fontWeight: FontWeight.w800),
            ),
            SizedBox(height: r.h(16)),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                child: _buildSection6SizeChart(widget.product),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 첨부된 NEXTR 사이즈 측정표를 사용할 상품군입니다.
  /// 싱글렛 상의와 2.5부·5부 하의 상세페이지에만 적용하고,
  /// 그 외 상품은 기존 앱 내 사이즈표를 유지합니다.
  // ignore: unused_element
  bool _usesAttachedSingletSizeGuide(ProductModel p) {
    final label = '${p.category} ${p.middleCategory} ${p.subCategory} ${p.name}'
        .toLowerCase()
        .replaceAll(' ', '');
    final bottomLength = p.bottomLength.toLowerCase().replaceAll(' ', '');
    final isGroupSingletSet =
        p.isGroupOnly &&
        (p.category == '단체주문' || label.contains('단체주문')) &&
        (label.contains('싱글렛') || label.contains('singlet'));
    return isGroupSingletSet ||
        label.contains('싱글렛') ||
        label.contains('singlet') ||
        label.contains('2.5부') ||
        label.contains('2분의5부') ||
        label.contains('5부') ||
        bottomLength.contains('2.5부') ||
        bottomLength.contains('5부');
  }

  // ignore: unused_element
  Widget _buildAttachedSingletSizeGuide() {
    final r = Responsive.of(context);
    return Semantics(
      label: '싱글렛 2.5부 5부 사이즈 측정표',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          color: Colors.white,
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: r.w(2)),
          child: Image.asset(
            'assets/images/nextr_size_guide_singlet_2_5_5.png',
            width: double.infinity,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          ),
        ),
      ),
    );
  }

  /// 하의길이 비교 섹션 표시 여부: 하의 카테고리 또는 싱글렛세트만 표시
  bool _isBottomOrSingletSetProduct(ProductModel p) {
    final isSingletSet =
        (p.category == context.loc.t('세트', '세트') &&
            (p.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
                p.subCategory.contains(
                  context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
                ))) ||
        p.category.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        p.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        p.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트')) ||
        (p.category == context.loc.t('세트', '세트') &&
            p.name.contains(context.loc.t('싱글렛', '싱글렛')));

    final isBottom =
        p.category == context.loc.t('하의', '하의') ||
        p.subCategory == context.loc.t('타이즈', '타이즈') ||
        p.name.contains(context.loc.t('타이즈', '타이즈')) ||
        p.subCategory.contains(context.loc.t('레깅스', '레깅스')) ||
        p.subCategory.contains(context.loc.t('팬츠', '팬츠')) ||
        p.subCategory.contains(context.loc.t('숏츠', '숏츠')) ||
        p.subCategory.contains(context.loc.t('숏츠', '숏츠')) ||
        p.subCategory.contains(context.loc.t('트레이닝', '트레이닝'));

    return isSingletSet || isBottom;
  }
}

// ══════════════════════════════════════════════════════════════
// 측정 방법 행 (const 위젯)
// ══════════════════════════════════════════════════════════════
// ignore: unused_element
class _MeasureRow extends StatelessWidget {
  final String label;
  final String desc;
  const _MeasureRow({required this.label, required this.desc});

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: r.h(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Text(
              label,
              style: TextStyle(
                fontSize: r.sp(12),
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              desc,
              style: TextStyle(
                fontSize: r.sp(12),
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
// 관리자 이미지 선택 시트 (파일 선택 → 미리보기 → 저장)
// ══════════════════════════════════════════════════════════════
class _PickedImagesSheet extends StatefulWidget {
  final String productId; // Firebase Storage 업로드용 상품 ID
  final String sectionKey;
  final String sectionLabel;
  final List<String> existingImgs;
  final List<XFile> pickedFiles;
  final void Function(List<String>) onSave;
  final VoidCallback onDeleteAll;

  const _PickedImagesSheet({
    required this.productId,
    required this.sectionKey,
    required this.sectionLabel,
    required this.existingImgs,
    required this.pickedFiles,
    required this.onSave,
    required this.onDeleteAll,
  });

  @override
  State<_PickedImagesSheet> createState() => _PickedImagesSheetState();
}

class _PickedImagesSheetState extends State<_PickedImagesSheet> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // ignore: unused_element
  AppLanguage get _lang => context.watch<LanguageProvider>().language;
  // 최종 이미지 목록: 기존 이미지 + 새로 선택한 Base64 이미지
  late List<String> _allImages;
  // 새로 선택된 파일들 (Base64 변환 전)
  late List<XFile> _pendingFiles;
  bool _isConverting = false;
  bool _isUploadingSave = false; // 저장 버튼 클릭 후 Storage 업로드 중
  // 변환된 Base64 목록
  final List<String> _convertedBase64 = [];

  @override
  void initState() {
    super.initState();
    // 기존 이미지를 먼저 로드
    _allImages = List<String>.from(widget.existingImgs);
    _pendingFiles = List<XFile>.from(widget.pickedFiles);
    // 새로 선택한 파일들을 자동 변환 시작
    _convertPendingFiles();
  }

  Future<void> _convertPendingFiles() async {
    if (_pendingFiles.isEmpty) return;
    setState(() => _isConverting = true);

    for (final file in _pendingFiles) {
      try {
        final bytes = await file.readAsBytes();
        final ext = file.name.toLowerCase();
        final mime = ext.endsWith('.png')
            ? 'image/png'
            : ext.endsWith('.gif')
            ? 'image/gif'
            : ext.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
        final b64 = 'data:$mime;base64,${base64Encode(bytes)}';
        _convertedBase64.add(b64);
        if (mounted) setState(() {});
      } catch (_) {
        // 변환 실패 시 스킵
      }
    }

    if (mounted) {
      setState(() {
        _allImages.addAll(_convertedBase64);
        _pendingFiles.clear();
        _isConverting = false;
      });
    }
  }

  // 더 추가 선택
  Future<void> _addMoreImages() async {
    final picker = ImagePicker();
    final more = await picker.pickMultiImage(
      imageQuality: 85,
      maxWidth: 1200,
      maxHeight: 1200,
    );
    if (more.isEmpty || !mounted) return;
    setState(() {
      _pendingFiles = more;
      _isConverting = true;
    });
    await _convertPendingFiles();
  }

  // ── 저장: base64 data URI → Firebase Storage 업로드 후 onSave 호출
  Future<void> _saveWithUpload() async {
    if (_isConverting || _isUploadingSave) return;

    // base64가 포함된 항목 확인
    final hasBase64 = _allImages.any((u) => u.startsWith('data:'));
    if (!hasBase64) {
      // base64 없으면 바로 저장
      Navigator.pop(context);
      widget.onSave(List<String>.from(_allImages));
      return;
    }

    // base64를 Storage에 업로드
    setState(() => _isUploadingSave = true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final resultImages = <String>[];

    for (int i = 0; i < _allImages.length; i++) {
      final url = _allImages[i];
      if (!url.startsWith('data:')) {
        // 이미 Storage URL이면 그대로 유지
        resultImages.add(url);
        continue;
      }
      // base64 → bytes 변환 후 Storage 업로드
      try {
        final commaIdx = url.indexOf(',');
        if (commaIdx < 0) continue;
        final bytes = base64Decode(url.substring(commaIdx + 1));
        // mime type 추출 (data:image/jpeg;base64,...)
        final mimeMatch = RegExp(r'data:image/(\w+);').firstMatch(url);
        final ext = mimeMatch?.group(1) ?? 'jpg';
        final fileName = '${ts}_$i.$ext';
        final uploadedUrl = await StorageService.uploadSectionImage(
          productId: widget.productId,
          sectionKey: widget.sectionKey,
          bytes: bytes,
          fileName: fileName,
        );
        if (uploadedUrl.isNotEmpty) {
          resultImages.add(uploadedUrl);
        }
        // uploadedUrl이 비어있으면 해당 이미지 제외 (업로드 실패)
      } catch (_) {
        // 업로드 실패 시 해당 이미지 제외
      }
    }

    if (!mounted) return;
    setState(() => _isUploadingSave = false);
    Navigator.pop(context);
    widget.onSave(resultImages);
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // ── 헤더 ──
          Padding(
            padding: EdgeInsets.fromLTRB(r.w(20), r.h(16), r.w(20), r.h(0)),
            child: Column(
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                SizedBox(height: r.h(16)),
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(r.w(8)),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.admin_panel_settings_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                    ),
                    SizedBox(width: r.w(10)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.imageUploadLabel,
                            style: TextStyle(
                              fontSize: r.sp(16),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            widget.sectionLabel,
                            style: TextStyle(
                              fontSize: r.sp(12),
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 이미지 수 배지
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(10),
                        vertical: r.h(4),
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_allImages.length}장',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: r.sp(12),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          SizedBox(height: r.h(12)),

          // ── 변환 중 진행 표시 ──
          if (_isConverting)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(20),
                vertical: r.h(8),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: r.w(10)),
                  Text(
                    '이미지 변환 중... (${_convertedBase64.length}/${_pendingFiles.length + _convertedBase64.length})',
                    style: TextStyle(
                      fontSize: r.sp(12),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

          // ── 이미지 그리드 ──
          Expanded(
            child: _allImages.isEmpty && !_isConverting
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.image_not_supported_outlined,
                          size: 48,
                          color: Colors.grey.withValues(alpha: 0.4),
                        ),
                        SizedBox(height: r.h(12)),
                        Text(
                          context.watch<LanguageProvider>().loc.noImageSelected,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: r.sp(14),
                          ),
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: r.w(12)),
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 6,
                            mainAxisSpacing: 6,
                            childAspectRatio: 1.0,
                          ),
                      itemCount: _allImages.length,
                      itemBuilder: (_, i) {
                        final r = Responsive.of(context);

                        final url = _allImages[i];
                        return Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: url.startsWith('data:image')
                                  ? Image.memory(
                                      base64Decode(url.split(',').last),
                                      width: double.infinity,
                                      height: double.infinity,
                                      fit: BoxFit.cover,
                                    )
                                  : NetImage(
                                      url,
                                      width: double.infinity,
                                      height: double.infinity,
                                      fit: BoxFit.cover,
                                    ),
                            ),
                            // 순서 번호
                            Positioned(
                              top: 4,
                              left: 4,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Center(
                                  child: Text(
                                    '${i + 1}',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: r.sp(11),
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // 삭제 버튼
                            Positioned(
                              top: 4,
                              right: 4,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _allImages.removeAt(i));
                                },
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: AppColors.error.withValues(
                                      alpha: 0.85,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          ),

          // ── 하단 버튼 영역 ──
          Padding(
            padding: EdgeInsets.fromLTRB(
              r.w(16),
              r.h(8),
              r.w(16),
              MediaQuery.of(context).padding.bottom + 12,
            ),
            child: Column(
              children: [
                // 이미지 추가 버튼
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 18,
                    ),
                    label: Text(
                      context.watch<LanguageProvider>().loc.addMoreImages,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(
                        color: AppColors.primary,
                        width: 1.5,
                      ),
                      padding: EdgeInsets.symmetric(vertical: r.h(12)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _isConverting ? null : _addMoreImages,
                  ),
                ),
                SizedBox(height: r.h(8)),
                Row(
                  children: [
                    // 전체 삭제
                    if (widget.existingImgs.isNotEmpty)
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: Text(loc.deleteAllLabel),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            side: const BorderSide(color: AppColors.error),
                            padding: EdgeInsets.symmetric(vertical: r.h(12)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onDeleteAll();
                          },
                        ),
                      ),
                    if (widget.existingImgs.isNotEmpty) SizedBox(width: r.w(8)),
                    // 저장
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        icon: _isUploadingSave
                            ? SizedBox(
                                width: r.w(16),
                                height: 16,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          _isUploadingSave
                              ? context.loc.t(
                                  'storage_업로드_중',
                                  'Storage 업로드 중...',
                                )
                              : _allImages.isEmpty
                              ? context.loc.t('저장 이미지 없음', '저장 (이미지 없음)')
                              : '${_allImages.length}장 저장하기',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              (_allImages.isEmpty && !_isUploadingSave)
                              ? Colors.grey
                              : AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: r.h(12)),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: (_isConverting || _isUploadingSave)
                            ? null
                            : () => _saveWithUpload(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 기성품 구매 2단계 시트 (STEP1: 하의길이 → STEP2: 사이즈·컬러·수량)
// ══════════════════════════════════════════════════════════════
class _ReadyMadePurchaseSheet extends StatefulWidget {
  final ProductModel product;
  final void Function(String length, String size, String color, int qty)
  onConfirm;
  final String? initialSize;
  final String? initialColor;

  const _ReadyMadePurchaseSheet({
    required this.product,
    required this.onConfirm,
    // ignore: unused_element_parameter
    this.initialSize,
    // ignore: unused_element_parameter
    this.initialColor,
  });

  @override
  State<_ReadyMadePurchaseSheet> createState() =>
      _ReadyMadePurchaseSheetState();
}

class _ReadyMadePurchaseSheetState extends State<_ReadyMadePurchaseSheet> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  // step 0 = 성별선택(싱글렛A세트만) / step 1 = 사이즈·컬러·수량
  int _step = 0;
  String? _gender; // 싱글렛A세트 성별
  String? _autoLength; // 성별로 확정된 하의길이 (싱글렛A세트)
  String? _selectedSize;
  String? _selectedColor;
  String _selectedWeight = AppConstants.defaultFabricWeight;
  int _quantity = 1;

  // ── 싱글렛 A타입 세트만 성별선택 스텝 ──
  bool get _isSingletASet =>
      (widget.product.category == context.loc.t('세트', '세트') &&
          (widget.product.subCategory.contains(
                context.loc.t('싱글렛세트', '싱글렛세트'),
              ) ||
              widget.product.subCategory.contains(
                context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
              ))) ||
      widget.product.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
      widget.product.subCategory.contains(
        context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
      ) ||
      (widget.product.category == context.loc.t('세트', '세트') &&
          widget.product.name.contains(context.loc.t('싱글렛', '싱글렛')));

  String _lengthForGender(String g) => g == '남' ? '5부' : '2.5부';

  @override
  void initState() {
    super.initState();
    _selectedSize = widget.initialSize;
    _selectedColor = widget.initialColor;
    // 싱글렛A세트가 아니면 성별 스텝 건너뜀
    if (!_isSingletASet) {
      _step = 1;
    }
  }

  bool get _canConfirm => _selectedSize != null && _selectedColor != null;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        r.w(20),
        r.h(20),
        r.w(20),
        MediaQuery.of(context).padding.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: _step == 0 ? _buildGenderStep() : _buildOptionStep(),
    );
  }

  // ━━━ STEP 0 : 성별 선택 (싱글렛 A타입 세트 전용) ━━━
  Widget _buildGenderStep() {
    final r = Responsive.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        SizedBox(height: r.h(20)),
        Text(
          context.loc.t('성별_선택', '성별 선택'),
          style: TextStyle(
            fontSize: r.sp(16),
            fontWeight: FontWeight.w900,
            color: AppColors.primary,
          ),
        ),
        SizedBox(height: r.h(10)),
        Container(
          padding: EdgeInsets.symmetric(horizontal: r.w(14), vertical: r.h(10)),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: const Color(0xFFFFCC02).withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: Color(0xFF7A5000),
              ),
              SizedBox(width: r.w(6)),
              Expanded(
                child: Text(
                  context.loc.t(
                    '남성_하의_5부_자동_적용_n여성_하의_2_5부_자동_적용',
                    '남성 → 하의 5부 자동 적용\n여성 → 하의 2.5부 자동 적용',
                  ),
                  style: TextStyle(
                    fontSize: r.sp(12),
                    color: const Color(0xFF7A5000),
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: r.h(16)),
        Row(
          children: [
            _gBtn('남', context.loc.t('하의 5부', '하의 5부')),
            SizedBox(width: r.w(12)),
            _gBtn('여', context.loc.t('하의 25부', '하의 2.5부')),
          ],
        ),
        SizedBox(height: r.h(20)),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _gender == null
                ? null
                : () {
                    setState(() {
                      _autoLength = _lengthForGender(_gender!);
                      _step = 1;
                    });
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              disabledBackgroundColor: AppColors.border,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: Text(
              _gender == null
                  ? context.loc.t('성별을 선택해주세요', '성별을 선택해주세요')
                  : '다음  ·  하의 ${_lengthForGender(_gender!)} 확정',
              style: TextStyle(
                fontSize: r.sp(15),
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _gBtn(String gender, String sub) {
    final r = Responsive.of(context);
    final sel = _gender == gender;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _gender = gender),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(vertical: r.h(18)),
          decoration: BoxDecoration(
            color: sel ? AppColors.primary : AppColors.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: sel ? AppColors.primary : AppColors.border,
              width: sel ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                gender == context.loc.t('남', '남')
                    ? Icons.male_rounded
                    : Icons.female_rounded,
                size: 32,
                color: sel ? Colors.white : AppColors.textSecondary,
              ),
              SizedBox(height: r.h(6)),
              Text(
                gender == context.loc.t('남', '남') ? '남성' : '여성',
                style: TextStyle(
                  fontSize: r.sp(16),
                  fontWeight: FontWeight.w800,
                  color: sel ? Colors.white : AppColors.primary,
                ),
              ),
              SizedBox(height: r.h(4)),
              Text(
                sub,
                style: TextStyle(
                  fontSize: r.sp(11),
                  color: sel ? Colors.white70 : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ━━━ STEP 1 : 사이즈 → 색상 → 무게 → 수량 ━━━
  Widget _buildOptionStep() {
    final r = Responsive.of(context);
    // 사이즈 목록: 상품에 사이즈가 있으면 그대로, 없으면 기본 성인 사이즈
    final rawSizes = widget.product.sizes;
    final isJunior = rawSizes.any((s) => RegExp(r'^\d{3}$').hasMatch(s));
    final allSizes = rawSizes.isNotEmpty
        ? rawSizes
        : (isJunior ? AppConstants.juniorSizes : AppConstants.adultSizes);
    final availableSizes = _isQuiltingHoodPaddingProductModel(widget.product)
        ? allSizes.where((s) => !_isUnavailableQuiltingHoodSize(s)).toList()
        : allSizes;

    // 성인/주니어 분리
    final adultSizes = availableSizes
        .where((s) => !_isJuniorSizeLabel(s))
        .toList();
    final juniorSizes = availableSizes
        .where((s) => _isJuniorSizeLabel(s))
        .toList();
    final hasBoth = adultSizes.isNotEmpty && juniorSizes.isNotEmpty;

    final isBottom =
        _isSingletASet ||
        widget.product.category == context.loc.t('하의', '하의') ||
        widget.product.subCategory == context.loc.t('타이즈', '타이즈') ||
        widget.product.name.contains(context.loc.t('타이즈', '타이즈'));

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 드래그 핸들 + 헤더
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          SizedBox(height: r.h(14)),
          Row(
            children: [
              if (_isSingletASet) ...[
                GestureDetector(
                  onTap: () => setState(() => _step = 0),
                  child: const Icon(Icons.chevron_left_rounded, size: 24),
                ),
                SizedBox(width: r.w(4)),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isSingletASet
                          ? context.loc.t(
                              '사이즈 · 색상 선택  _  남  남성  여성 · 하의 _',
                              '사이즈 · 색상 선택  (${_gender == "남" ? "남성" : "여성"} · 하의 ${_autoLength ?? ""})',
                            )
                          : context.loc.t('사이즈_색상_수량_선택', '사이즈 · 색상 · 수량 선택'),
                      style: TextStyle(
                        fontSize: r.sp(15),
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(12)),

          // 안내 배지
          Container(
            padding: EdgeInsets.all(r.w(10)),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.success.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 14,
                  color: AppColors.success,
                ),
                SizedBox(width: r.w(5)),
                Expanded(
                  child: Text(
                    context.loc.t(
                      '기성품_재고에_따라_2일에서_7일_소요',
                      '기성품 · 재고에 따라 2일에서 7일 소요',
                    ),
                    style: TextStyle(
                      fontSize: r.sp(12),
                      fontWeight: FontWeight.w700,
                      color: AppColors.success,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: r.h(16)),

          // ── 사이즈 ──
          Text(
            context.loc.t('사이즈', '사이즈'),
            style: TextStyle(fontSize: r.sp(13), fontWeight: FontWeight.w700),
          ),
          SizedBox(height: r.h(8)),
          if (hasBoth) ...[
            // 성인 그룹
            Row(
              children: [
                const Icon(
                  Icons.person_outline_rounded,
                  size: 13,
                  color: AppColors.primary,
                ),
                SizedBox(width: r.w(4)),
                Text(
                  context.loc.t('성인', '성인'),
                  style: TextStyle(
                    fontSize: r.sp(11),
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(width: r.w(6)),
                Expanded(
                  child: Container(height: 1, color: const Color(0x331A1A2E)),
                ),
              ],
            ),
            SizedBox(height: r.h(6)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: adultSizes.map((s) {
                final r = Responsive.of(context);

                final sel = _selectedSize == s;
                return GestureDetector(
                  onTap: () => setState(() => _selectedSize = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.symmetric(
                      horizontal: r.w(16),
                      vertical: r.h(8),
                    ),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: sel ? AppColors.primary : AppColors.border,
                      ),
                    ),
                    child: Text(
                      s,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : AppColors.primary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: r.h(10)),
            // 주니어 그룹
            Row(
              children: [
                const Icon(
                  Icons.child_care_rounded,
                  size: 13,
                  color: AppColors.info,
                ),
                SizedBox(width: r.w(4)),
                Text(
                  context.loc.t('주니어', '주니어'),
                  style: TextStyle(
                    fontSize: r.sp(11),
                    fontWeight: FontWeight.w700,
                    color: AppColors.info,
                  ),
                ),
                SizedBox(width: r.w(6)),
                Expanded(
                  child: Container(height: 1, color: const Color(0x331565C0)),
                ),
              ],
            ),
            SizedBox(height: r.h(6)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: juniorSizes.map((s) {
                final r = Responsive.of(context);

                final sel = _selectedSize == s;
                return GestureDetector(
                  onTap: () => setState(() => _selectedSize = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.symmetric(
                      horizontal: r.w(16),
                      vertical: r.h(8),
                    ),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.info : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: sel ? AppColors.info : AppColors.border,
                      ),
                    ),
                    child: Text(
                      s,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : AppColors.primary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: availableSizes.map((s) {
                final r = Responsive.of(context);

                final sel = _selectedSize == s;
                return GestureDetector(
                  onTap: () => setState(() => _selectedSize = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.symmetric(
                      horizontal: r.w(16),
                      vertical: r.h(8),
                    ),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: sel ? AppColors.primary : AppColors.border,
                      ),
                    ),
                    child: Text(
                      s,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : AppColors.primary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          SizedBox(height: r.h(16)),

          // ── 색상 ──
          _ColorSelectionWidget(
            isBottomCategory: isBottom,
            isTightsCategory:
                '${widget.product.category} ${widget.product.subCategory}'
                    .contains('타이즈'),
            productColors: widget.product.colors,
            colorHexes: widget.product.colorHexes,
            colorPrices: widget.product.colorPrices,
            selectedColor: _selectedColor,
            onColorChanged: (c) => setState(() => _selectedColor = c),
          ),
          SizedBox(height: r.h(16)),

          // ── 무게 ──
          Text(
            context.loc.t('원단_무게', '원단 무게'),
            style: TextStyle(fontSize: r.sp(13), fontWeight: FontWeight.w700),
          ),
          SizedBox(height: r.h(8)),
          Row(
            children: AppConstants.fabricWeights.map((w) {
              final r = Responsive.of(context);

              final sel = _selectedWeight == w;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedWeight = w),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    margin: EdgeInsets.only(
                      right: w == AppConstants.fabricWeights.first ? 8 : 0,
                    ),
                    padding: EdgeInsets.symmetric(vertical: r.h(12)),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.primary : AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: sel ? AppColors.primary : AppColors.border,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          w,
                          style: TextStyle(
                            fontSize: r.sp(16),
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : AppColors.primary,
                          ),
                        ),
                        SizedBox(height: r.h(2)),
                        Text(
                          w == '80g'
                              ? context.loc.t('가볍고 시원함', '가볍고 시원함')
                              : '두툼하고 탄탄함',
                          style: TextStyle(
                            fontSize: r.sp(10),
                            color: sel
                                ? Colors.white70
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          SizedBox(height: r.h(16)),

          // ── 수량 ──
          Row(
            children: [
              Text(
                context.loc.t('수량', '수량'),
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _quantity > 1
                    ? () => setState(() => _quantity--)
                    : null,
              ),
              Text(
                '$_quantity',
                style: TextStyle(
                  fontSize: r.sp(16),
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => setState(() => _quantity++),
              ),
            ],
          ),
          SizedBox(height: r.h(16)),

          // ── 확인 버튼 ──
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _canConfirm
                  ? () => widget.onConfirm(
                      _autoLength ?? '-',
                      _selectedSize!,
                      _selectedColor!,
                      _quantity,
                    )
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                disabledBackgroundColor: AppColors.border,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              child: Text(
                _canConfirm ? context.loc.t('확인', '확인') : '사이즈와 색상을 선택해주세요',
                style: TextStyle(
                  fontSize: r.sp(15),
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 빠른 사이즈 선택 시트 (바로 구매 - 컬러 선택 없음)
// ══════════════════════════════════════════════════════════════
// ignore: unused_element
class _QuickSizeSelectSheet extends StatefulWidget {
  final ProductModel product;
  final void Function(String size, int qty) onConfirm;
  final bool isBuyNow;

  const _QuickSizeSelectSheet({
    required this.product,
    required this.onConfirm,
    // ignore: unused_element
    // ignore: unused_element_parameter
    this.isBuyNow = false,
  });

  @override
  State<_QuickSizeSelectSheet> createState() => _QuickSizeSelectSheetState();
}

class _QuickSizeSelectSheetState extends State<_QuickSizeSelectSheet> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // ignore: unused_element
  AppLanguage get _lang => context.watch<LanguageProvider>().language;
  String? _selectedSize;
  int _quantity = 1;

  String _fmt(int v) {
    final s = v.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    final sizes = _isQuiltingHoodPaddingProductModel(widget.product)
        ? widget.product.sizes
              .where((s) => !_isUnavailableQuiltingHoodSize(s))
              .toList()
        : widget.product.sizes;

    return Container(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(20), r.w(20), bottom + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 드래그 핸들
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: EdgeInsets.only(bottom: r.h(20)),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // 타이틀
          Row(
            children: [
              Text(
                loc.sizeSelectTitle,
                style: TextStyle(
                  fontSize: r.sp(18),
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(10),
                  vertical: r.h(4),
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.product.localizedName(_lang),
                  style: TextStyle(
                    fontSize: r.sp(11),
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(6)),
          Text(
            widget.isBuyNow
                ? context.loc.t(
                    '사이즈를 선택하고 바로 결제로 이동합니다',
                    '사이즈를 선택하고 바로 결제로 이동합니다',
                  )
                : context.loc.t('사이즈를_선택하고_장바구니에_담습니다', '사이즈를 선택하고 장바구니에 담습니다'),
            style: TextStyle(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: r.h(18)),

          // 사이즈 선택 그리드 (성인/주니어 구분)
          Builder(
            builder: (context) {
              final adultSizes = sizes
                  .where((s) => !_isJuniorSizeLabel(s))
                  .toList();
              final juniorSizes = sizes
                  .where((s) => _isJuniorSizeLabel(s))
                  .toList();
              final hasBoth = adultSizes.isNotEmpty && juniorSizes.isNotEmpty;

              Widget chipWrap(List<String> list, Color activeColor) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: list.map((s) {
                  final r = Responsive.of(context);

                  final sel = _selectedSize == s;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedSize = s),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 130),
                      width: 64,
                      height: 48,
                      decoration: BoxDecoration(
                        color: sel ? activeColor : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: sel ? activeColor : AppColors.border,
                          width: sel ? 2 : 1,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          s,
                          style: TextStyle(
                            fontSize: r.sp(14),
                            fontWeight: FontWeight.w700,
                            color: sel ? Colors.white : AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );

              if (hasBoth) {
                final r = Responsive.of(context);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          size: 13,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: r.w(4)),
                        Text(
                          context.loc.t('성인', '성인'),
                          style: TextStyle(
                            fontSize: r.sp(11),
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(width: r.w(6)),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: const Color(0x221A1A2E),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(6)),
                    chipWrap(adultSizes, AppColors.primary),
                    SizedBox(height: r.h(12)),
                    Row(
                      children: [
                        const Icon(
                          Icons.child_care_rounded,
                          size: 13,
                          color: AppColors.info,
                        ),
                        SizedBox(width: r.w(4)),
                        Text(
                          context.loc.t('주니어', '주니어'),
                          style: TextStyle(
                            fontSize: r.sp(11),
                            fontWeight: FontWeight.w700,
                            color: AppColors.info,
                          ),
                        ),
                        SizedBox(width: r.w(6)),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: const Color(0x221565C0),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(6)),
                    chipWrap(juniorSizes, AppColors.info),
                  ],
                );
              }
              return chipWrap(sizes, AppColors.primary);
            },
          ),
          SizedBox(height: r.h(20)),

          // 수량 선택
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                loc.quantitySelectTitle,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      if (_quantity > 1) setState(() => _quantity--);
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.remove_rounded, size: 16),
                    ),
                  ),
                  Container(
                    width: 44,
                    alignment: Alignment.center,
                    child: Text(
                      '$_quantity',
                      style: TextStyle(
                        fontSize: r.sp(16),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _quantity++),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.add_rounded, size: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: r.h(16)),

          // 금액 요약
          if (_selectedSize != null)
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(16),
                vertical: r.h(12),
              ),
              margin: EdgeInsets.only(bottom: r.h(14)),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F8FA),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${widget.product.localizedName(_lang)} · $_selectedSize',
                    style: TextStyle(
                      fontSize: r.sp(12),
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '${_fmt((widget.product.price * _quantity).toInt())}원',
                    style: TextStyle(
                      fontSize: r.sp(16),
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),

          // 결제하기 버튼
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedSize != null
                    ? AppColors.primary
                    : AppColors.border,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(vertical: r.h(16)),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _selectedSize == null
                  ? null
                  : () => widget.onConfirm(_selectedSize!, _quantity),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    widget.isBuyNow
                        ? Icons.payment_rounded
                        : Icons.shopping_bag_outlined,
                    size: 18,
                  ),
                  SizedBox(width: r.w(8)),
                  Text(
                    _selectedSize == null
                        ? context.loc.t('사이즈를 선택해주세요', '사이즈를 선택해주세요')
                        : (widget.isBuyNow
                              ? context.loc.t('바로 결제하기', '바로 결제하기')
                              : context.loc.t('장바구니에 담기', '장바구니에 담기')),
                    style: TextStyle(
                      fontSize: r.sp(15),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 기성품 옵션선택 + 다중담기 시트 (장바구니/바로구매 공통)
// ══════════════════════════════════════════════════════════════
class _ReadyMadeOptionSheet extends StatefulWidget {
  final ProductModel product;
  final bool isBuyNow;
  final double Function(String color) calcExtraForColor;
  final VoidCallback onCartUpdated;
  final bool hideColorExtraPrice;

  const _ReadyMadeOptionSheet({
    required this.product,
    required this.isBuyNow,
    required this.calcExtraForColor,
    required this.onCartUpdated,
    this.hideColorExtraPrice = false,
  });

  @override
  State<_ReadyMadeOptionSheet> createState() => _ReadyMadeOptionSheetState();
}

class _ReadyMadeOptionSheetState extends State<_ReadyMadeOptionSheet> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  // ─────────────────────────────────────────────
  // 현재 선택 중인 옵션
  // ─────────────────────────────────────────────
  String? _gender; //// context.loc.t('남', '남') / context.loc.t('여', '여')
  String? _length; // 하의 기장
  String? _topSize; // 상의 사이즈 (세트 상품)
  String? _bottomSize; // 하의 사이즈 (세트 상품)
  String? _size; // 단품 사이즈
  String? _color; // 하의/단품 색상
  int _qty = 1;

  // ── 기성품 하의 전용: 주머니 제거 옵션 ──
  bool _removePocket = false; // true = 주머니 제거 (-10,000원)

  // 장바구니에 담을 옵션 목록
  final List<Map<String, dynamic>> _items = [];

  // 관리자 상품등록에서 저장한 공통 옵션 선택값
  final Map<String, dynamic> _configuredOptionValues = {};
  final Map<String, TextEditingController> _configuredTextControllers = {};

  // ─────────────────────────────────────────────
  // 상품 타입 판별 getter
  // ─────────────────────────────────────────────

  /// 싱글렛 A타입 세트: 성별 선택 → 하의기장 고정(남=5부, 여=2.5부, 변경불가)
  bool get _isSingletATypeSet =>
      (widget.product.category == context.loc.t('세트', '세트') &&
          (widget.product.subCategory.contains(
                context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
              ) ||
              widget.product.subCategory.contains(
                context.loc.t('싱글렛세트', '싱글렛세트'),
              ))) ||
      widget.product.subCategory.contains(
        context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트'),
      ) ||
      widget.product.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
      (widget.product.category == context.loc.t('세트', '세트') &&
          widget.product.name.contains(context.loc.t('싱글렛_a타입', '싱글렛 A타입')));

  /// 타이즈 카테고리: 하의길이 모두 선택 가능
  bool get _isTaiz =>
      widget.product.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
      widget.product.name.contains(context.loc.t('타이즈', '타이즈'));

  bool get _isTightsShorts =>
      _isTaiz &&
      ((_length ?? '').contains(context.loc.t('숏쇼츠', '숏쇼츠')) ||
          '${widget.product.subCategory} ${widget.product.name}'.contains(
            context.loc.t('숏쇼츠', '숏쇼츠'),
          ));
  bool get _hideTightsPocketOption {
    final length = _length ?? '';
    return _isTaiz &&
        (length.contains('2.5부') ||
            length.contains('5부') ||
            length.contains(context.loc.t('숏쇼츠', '숏쇼츠')));
  }

  /// 세트 상품 여부 (상의/하의 사이즈 각각 선택)
  bool get _isSetProduct =>
      widget.product.category == context.loc.t('세트', '세트') ||
      widget.product.subCategory.contains(context.loc.t('세트', '세트')) ||
      widget.product.name.contains(context.loc.t('세트', '세트'));

  /// 기성품 싱글렛 (상의 색상 고정, 하의만 색상 선택 가능)
  // ignore: unused_element
  bool get _isSingletReadyMade =>
      (widget.product.category == context.loc.t('상의', '상의') ||
          widget.product.subCategory.contains(context.loc.t('싱글렛', '싱글렛'))) &&
      !_isSetProduct;

  /// 하의류: 색상 선택 시 하의 색상 탭 먼저
  // ignore: unused_element
  bool get _isBottomItem =>
      widget.product.category == context.loc.t('하의', '하의') ||
      widget.product.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
      widget.product.subCategory.contains(context.loc.t('레깅스', '레깅스')) ||
      widget.product.subCategory.contains(context.loc.t('팬츠', '팬츠')) ||
      widget.product.subCategory.contains(context.loc.t('숏츠', '숏츠')) ||
      widget.product.subCategory.contains(context.loc.t('숏츠', '숏츠')) ||
      widget.product.name.contains(context.loc.t('타이즈', '타이즈'));

  /// 하의길이 선택이 필요한지: 타이즈이거나 싱글렛 A타입 세트
  bool get _needsLength => _isTaiz || _isSingletATypeSet;

  /// 성별 선택이 필요한지: 싱글렛 A타입 세트만
  bool get _needsGender => _isSingletATypeSet;

  /// 해당 사이즈 품절 여부: soldOutSizes 또는 sizeStocks == 0
  bool _isSizeOutOfStock(String s) {
    if (widget.product.soldOutSizes.contains(s)) return true;
    final stocks = widget.product.sizeStocks;
    if (stocks.isNotEmpty && (stocks[s] ?? 1) <= 0) return true;
    return false;
  }

  /// 기성품 하의 여부: 기성품 + (하의 카테고리 또는 반바지/트레이닝바지/타이즈 서브카테고리)
  bool get _isReadyMadeBottom =>
      widget.product.isReadyMade &&
      (widget.product.category == context.loc.t('하의', '하의') ||
          widget.product.subCategory.contains(context.loc.t('숏츠', '숏츠')) ||
          widget.product.subCategory.contains(
            context.loc.t('트레이닝바지', '트레이닝바지'),
          ) ||
          widget.product.subCategory.contains(context.loc.t('타이즈', '타이즈')));

  // ─────────────────────────────────────────────
  // 사이즈 목록
  // ─────────────────────────────────────────────

  /// 주니어 사이즈인지 판별 → top-level 함수 위임
  bool _isJuniorSize(String s) => _isJuniorSizeLabel(s);

  /// 전체 사이즈 목록 (성인+주니어 혼합 가능)
  List<String> get _allSizes {
    final raw = widget.product.sizes;
    if (raw.isNotEmpty) return raw;
    final isJunior =
        widget.product.name.contains('주니어') ||
        widget.product.name.contains('Jr') ||
        widget.product.subCategory.contains(context.loc.t('주니어', '주니어'));
    return isJunior ? AppConstants.juniorSizes : AppConstants.adultSizes;
  }

  /// 성인 사이즈만 (J- 접두어 또는 숫자 아닌 것)
  List<String> get _adultSizes =>
      _allSizes.where((s) => !_isJuniorSize(s)).toList();

  /// 주니어 사이즈만 (J- 접두어 또는 숫자)
  List<String> get _juniorSizes =>
      _allSizes.where((s) => _isJuniorSize(s)).toList();

  /// 성인/주니어 혼합 여부
  bool get _hasBothGroups => _adultSizes.isNotEmpty && _juniorSizes.isNotEmpty;

  /// 하위 호환: 단일 그룹일 때 기본 사이즈 목록
  List<String> get _defaultSizes => _allSizes;

  // ─────────────────────────────────────────────
  // 헬퍼
  // ─────────────────────────────────────────────
  String _autoLength(String gender) => gender == '남' ? '5부' : '2.5부';

  /// 현재 선택 가능 여부
  bool get _canAddItem {
    // 상품에 등록된 색상이 있으면 모든 기성품에서 색상을 선택해야 합니다.
    // 기존에는 싱글렛 A타입 세트·타이즈에만 색상 조건이 적용되어
    // 일반 상의와 단체주문 섹션 상품의 색상 선택이 누락되었습니다.
    final needsColor = widget.product.colors.isNotEmpty;

    // 세트 상품: 상의+하의 사이즈 모두 선택
    if (_isSetProduct) {
      final sizeOk = _topSize != null && _bottomSize != null;
      final colorOk = needsColor ? _color != null : true;
      final lengthOk = _needsLength ? _length != null : true;
      return sizeOk && colorOk && lengthOk && _configuredOptionsValid;
    }
    // 단품
    final sizeOk = _size != null;
    final colorOk = needsColor ? _color != null : true;
    final lengthOk = _needsLength ? _length != null : true;
    return sizeOk && colorOk && lengthOk && _configuredOptionsValid;
  }

  List<Map<String, dynamic>> get _configuredOptions {
    final settings = widget.product.productSettings;
    final options = <Map<String, dynamic>>[];
    final regular = settings['options'] is List
        ? settings['options'] as List
        : const [];
    final additional = settings['additionalPurchase'] is List
        ? settings['additionalPurchase'] as List
        : const [];
    for (final entry in [
      ...regular.map((raw) => (raw, false)),
      ...additional.map((raw) => (raw, true)),
    ]) {
      final raw = entry.$1;
      if (raw is Map && raw['name']?.toString().trim().isNotEmpty == true) {
        options.add({
          ...Map<String, dynamic>.from(raw),
          'additionalPurchase': entry.$2,
        });
      }
    }
    return options;
  }

  bool get _configuredOptionsValid => _configuredOptions.every((option) {
    if (option['required'] != true) return true;
    final value = _configuredOptionValues[option['name'].toString()];
    return value != null && value.toString().trim().isNotEmpty;
  });

  double _configuredOptionsExtraPrice() {
    var total = 0.0;
    for (final option in _configuredOptions) {
      final name = option['name'].toString();
      final value = _configuredOptionValues[name];
      if (value == null || value.toString().trim().isEmpty) continue;
      final selected = value is Map ? value['label'] ?? value['value'] : value;
      final selectedMap = (option['values'] is List)
          ? (option['values'] as List).whereType<Map>().cast<Map>().firstWhere(
              (entry) =>
                  (entry['label'] ?? entry['value']).toString() ==
                  selected.toString(),
              orElse: () => <String, dynamic>{},
            )
          : <String, dynamic>{};
      total += ((selectedMap['extraPrice'] ?? option['extraPrice'] ?? 0) as num)
          .toDouble();
    }
    return total;
  }

  Map<String, dynamic> _configuredOptionsPayload() {
    return {
      for (final option in _configuredOptions)
        if (_configuredOptionValues[option['name'].toString()] != null)
          option['name'].toString(): {
            'value': _configuredOptionValues[option['name'].toString()],
            'extraPrice': _configuredOptionExtraPriceFor(option),
            'additionalPurchase':
                (widget.product.productSettings['additionalPurchase'] is List &&
                (widget.product.productSettings['additionalPurchase'] as List)
                    .any((raw) => raw is Map && raw['name'] == option['name'])),
          },
    };
  }

  double _configuredOptionExtraPriceFor(Map<String, dynamic> option) {
    final value = _configuredOptionValues[option['name'].toString()];
    if (value == null || value.toString().trim().isEmpty) return 0;
    final selected = value is Map ? value['label'] ?? value['value'] : value;
    final values = option['values'];
    if (values is List) {
      for (final raw in values) {
        if (raw is Map &&
            (raw['label'] ?? raw['value']).toString() == selected.toString()) {
          return ((raw['extraPrice'] ?? option['extraPrice'] ?? 0) as num)
              .toDouble();
        }
      }
    }
    return ((option['extraPrice'] ?? 0) as num).toDouble();
  }

  @override
  void initState() {
    super.initState();
    for (final option in _configuredOptions) {
      if (option['type']?.toString() == 'text') {
        _configuredTextControllers[option['name'].toString()] =
            TextEditingController();
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _configuredTextControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _buildConfiguredOptions(Responsive r) {
    if (_configuredOptions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final option in _configuredOptions) ...[
          _sectionTitle(
            '${option['additionalPurchase'] == true ? '추가구매 · ' : ''}${option['name']}${option['required'] == true ? ' *' : ''}',
            required: false,
          ),
          SizedBox(height: r.h(8)),
          _buildConfiguredOption(option, r),
          SizedBox(height: r.h(16)),
        ],
      ],
    );
  }

  Widget _buildConfiguredOption(Map<String, dynamic> option, Responsive r) {
    final name = option['name'].toString();
    final type = option['type']?.toString() ?? 'select';
    final values = option['values'] is List
        ? (option['values'] as List)
              .map((value) {
                if (value is Map) return value['label'] ?? value['value'] ?? '';
                return value.toString();
              })
              .where((value) => value.toString().isNotEmpty)
              .toList()
        : <dynamic>[];
    if (type == 'text') {
      return TextField(
        controller: _configuredTextControllers[name],
        onChanged: (value) =>
            setState(() => _configuredOptionValues[name] = value),
        decoration: InputDecoration(
          hintText: '내용을 입력해 주세요',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          isDense: true,
        ),
      );
    }
    final chips = values.map((value) {
      final label = value.toString();
      final selected = _configuredOptionValues[name]?.toString() == label;
      return GestureDetector(
        onTap: () => setState(() => _configuredOptionValues[name] = label),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: r.w(13), vertical: r.h(10)),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppColors.primary,
              fontWeight: FontWeight.w700,
              fontSize: r.sp(12),
            ),
          ),
        ),
      );
    }).toList();
    final imageUrl = option['imageUrl']?.toString() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (type == 'image' && imageUrl.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              imageUrl,
              height: 84,
              width: 84,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(spacing: 8, runSpacing: 8, children: chips),
      ],
    );
  }

  int _totalQty() => _items.fold(0, (s, e) => s + (e['qty'] as int));
  int _totalPrice() => _items.fold(0, (s, e) {
    final base = (widget.product.price as num).toInt();
    final extra = (e['extra'] as num).toInt();
    return s + (base + extra) * (e['qty'] as int);
  });

  String _fmt(int v) {
    final s = v.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  void _addCurrentOption() {
    if (!_canAddItem) return;
    final needsColor = widget.product.colors.isNotEmpty;
    final colorValue = needsColor ? (_color ?? '-') : '-';
    final colorExtra = needsColor ? widget.calcExtraForColor(colorValue) : 0.0;
    // 기성품 하의: 주머니 제거 선택 시 -10,000원
    final pocketDiscount =
        _isReadyMadeBottom && !_hideTightsPocketOption && _removePocket
        ? -10000.0
        : 0.0;
    setState(() {
      final sizeLabel = _isSetProduct
          ? context.loc.t('상의 _  하의 _', '상의 $_topSize / 하의 $_bottomSize')
          : _size!;
      _items.add({
        'size': sizeLabel,
        'topSize': _topSize,
        'bottomSize': _bottomSize,
        'singleSize': _size,
        'color': colorValue,
        'qty': _qty,
        'length': _length ?? '-',
        'gender': _gender ?? '-',
        'extra': colorExtra + pocketDiscount + _configuredOptionsExtraPrice(),
        'removePocket':
            _isReadyMadeBottom && !_hideTightsPocketOption && _removePocket,
      });
      // 옵션 초기화 (새 옵션 선택)
      _topSize = null;
      _bottomSize = null;
      _size = null;
      _color = null;
      _qty = 1;
      // 성별/기장/주머니옵션은 유지
    });
  }

  void _removeItem(int index) => setState(() => _items.removeAt(index));

  void _addCurrentAndProceed({required bool buyNow}) {
    if (_items.isEmpty) {
      if (!_canAddItem) {
        if (!_configuredOptionsValid) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('필수 상품 옵션을 선택해 주세요.')));
        }
        return;
      }
      _addCurrentOption();
    }
    if (buyNow) {
      _proceedToBuyNow();
    } else {
      _proceedToCart();
    }
  }

  Future<void> _showCartRecommendationDialog(
    BuildContext host,
    ProductModel addedProduct,
  ) async {
    final provider = host.read<ProductProvider>();
    final source = provider.products.where(
      (p) => p.id != addedProduct.id && p.isActive && !p.isSoldOut,
    );
    final isGroup = addedProduct.isGroup || addedProduct.isGroupOnly;
    final text =
        '${addedProduct.category} ${addedProduct.subCategory} ${addedProduct.name}';
    final isFunctional = text.contains('기능성') || text.contains('퍼포먼스');
    final candidates = source
        .where((p) {
          if (isGroup) return p.isGroup || p.isGroupOnly;
          if (isFunctional) {
            final value = '${p.category} ${p.subCategory} ${p.name}';
            return value.contains('기능성') || value.contains('퍼포먼스');
          }
          return p.category == addedProduct.category;
        })
        .take(8)
        .toList();
    final action = await showDialog<String>(
      context: host,
      useRootNavigator: true,
      barrierDismissible: true,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '장바구니에 담았어요',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isGroup
                        ? '단체주문 가능 상품을 추천해 드려요.'
                        : isFunctional
                        ? '기능성 상품을 추천해 드려요.'
                        : '함께 보면 좋은 상품을 추천해 드려요.',
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                if (candidates.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 210,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: candidates.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, index) {
                        final item = candidates[index];
                        return SizedBox(
                          width: 118,
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(dialogContext);
                              Navigator.push(
                                host,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ProductDetailScreen(product: item),
                                ),
                              );
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AspectRatio(
                                  aspectRatio: 4 / 5,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: item.images.isNotEmpty
                                        ? NetImage(
                                            item.images.first,
                                            fit: BoxFit.cover,
                                          )
                                        : Container(color: AppColors.surface),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${item.price.toStringAsFixed(0)}원',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text('추천 상품을 준비 중입니다.'),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(dialogContext, 'continue'),
                        child: const Text('쇼핑 계속하기'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(dialogContext, 'cart'),
                        child: const Text('장바구니 이동'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == 'cart' && host.mounted) Navigator.pushNamed(host, '/cart');
  }

  void _proceedToCart() {
    // ignore: unused_local_variable
    final r = Responsive.of(context);

    final cart = context.read<CartProvider>();
    // ignore: unused_local_variable
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    for (final item in _items) {
      cart.addItem(
        widget.product,
        item['size'] as String,
        item['color'] as String,
        quantity: item['qty'] as int,
        extraPrice: (item['extra'] as num).toDouble(),
        customOptions: _cartOptions(item),
      );
    }
    widget.onCartUpdated();
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator.mounted) {
        _showCartRecommendationDialog(navigator.context, widget.product);
      }
    });
  }

  void _proceedToBuyNow() {
    final cart = context.read<CartProvider>();
    for (final item in _items) {
      cart.addItem(
        widget.product,
        item['size'] as String,
        item['color'] as String,
        quantity: item['qty'] as int,
        extraPrice: (item['extra'] as num).toDouble(),
        customOptions: _cartOptions(item),
      );
    }
    widget.onCartUpdated();
    Navigator.pop(context);
    Navigator.pushNamed(context, '/checkout');
  }

  Map<String, dynamic>? _cartOptions(Map<String, dynamic> item) {
    final options = <String, dynamic>{
      if (item['topSize'] != null) 'topSize': item['topSize'],
      if (item['bottomSize'] != null) 'bottomSize': item['bottomSize'],
      if (item['singleSize'] != null) 'singleSize': item['singleSize'],
      if (item['length'] != null && item['length'] != '-')
        'length': item['length'],
      if (item['gender'] != null && item['gender'] != '-')
        'gender': item['gender'],
      if (item['removePocket'] == true) 'removePocket': true,
      if (_configuredOptionsPayload().isNotEmpty)
        'productOptions': _configuredOptionsPayload(),
    };
    return options.isEmpty ? null : options;
  }

  // ─────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    final lengths = AppConstants.bottomLengths
        .map((m) => m['label'] as String)
        .where((s) => s.isNotEmpty)
        .toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // ── 핸들 + 헤더 ──
            Padding(
              padding: EdgeInsets.fromLTRB(r.w(20), r.h(12), r.w(20), r.h(0)),
              child: Column(
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SizedBox(height: r.h(14)),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.isBuyNow
                                  ? context.loc.t('바로구매 옵션 선택', '바로구매 옵션 선택')
                                  : '장바구니 옵션 선택',
                              style: TextStyle(
                                fontSize: r.sp(17),
                                fontWeight: FontWeight.w900,
                                color: AppColors.primary,
                              ),
                            ),
                            SizedBox(height: r.h(2)),
                            Text(
                              context.loc.t(
                                '옵션을_선택하고_추가하면_한_번에_담을_수_있어요',
                                '옵션을 선택하고 추가하면 한 번에 담을 수 있어요',
                              ),
                              style: TextStyle(
                                fontSize: r.sp(12),
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: const Icon(
                          Icons.close,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Divider(height: 20, color: AppColors.surfaceGray),

            // ── 스크롤 영역 ──
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: EdgeInsets.fromLTRB(
                  r.w(20),
                  r.h(0),
                  r.w(20),
                  r.h(100),
                ),
                children: [
                  // ── 기성품 주문 배송 안내 ──
                  Container(
                    margin: EdgeInsets.only(bottom: r.h(16)),
                    padding: EdgeInsets.all(r.w(11)),
                    decoration: BoxDecoration(
                      color: AppColors.info.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.info.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.local_shipping_outlined,
                          size: r.sp(17),
                          color: AppColors.info,
                        ),
                        SizedBox(width: r.w(7)),
                        Expanded(
                          child: Text(
                            context.loc.t(
                              '기성품_배송_안내_재고_2일_7일_추가사이즈_2_3주',
                              '배송 안내\n기성품은 재고에 따라 결제 완료 후 영업일 2~7일 소요됩니다. S·M·L·XL 외 사이즈는 주문 후 제작·입고로 약 2~3주 소요될 수 있습니다.',
                            ),
                            style: TextStyle(
                              fontSize: r.sp(11.5),
                              height: 1.45,
                              color: AppColors.info,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // ══════════════════════════════
                  // [1] 싱글렛 A타입 세트: 성별 선택 → 기장 고정
                  // ══════════════════════════════
                  if (_needsGender) ...[
                    _sectionTitle(
                      context.loc.t('성별_선택', '성별 선택'),
                      required: true,
                    ),
                    SizedBox(height: r.h(8)),
                    // 안내 배지
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: r.w(10),
                        vertical: r.h(7),
                      ),
                      margin: EdgeInsets.only(bottom: r.h(10)),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF8E1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 13,
                            color: Color(0xFF7A5000),
                          ),
                          SizedBox(width: r.w(5)),
                          Text(
                            context.loc.t(
                              '남성_5부_자동선택_여성_2_5부_자동선택',
                              '남성 → 5부 자동선택  •  여성 → 2.5부 자동선택',
                            ),
                            style: TextStyle(
                              fontSize: r.sp(11),
                              color: const Color(0xFF7A5000),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: ['남', context.loc.t('여', '여')].map((g) {
                        final r = Responsive.of(context);

                        final isSel = _gender == g;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _gender = g;
                              _length = _autoLength(g); // 고정
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 130),
                              margin: EdgeInsets.only(
                                right: g == context.loc.t('남', '남') ? 8 : 0,
                              ),
                              padding: EdgeInsets.symmetric(vertical: r.h(14)),
                              decoration: BoxDecoration(
                                color: isSel
                                    ? AppColors.primary
                                    : AppColors.background,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSel
                                      ? AppColors.primary
                                      : AppColors.border,
                                  width: isSel ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    g == context.loc.t('남', '남')
                                        ? Icons.male_rounded
                                        : Icons.female_rounded,
                                    size: 26,
                                    color: isSel
                                        ? Colors.white
                                        : AppColors.textSecondary,
                                  ),
                                  SizedBox(height: r.h(4)),
                                  Text(
                                    g == context.loc.t('남', '남') ? '남성' : '여성',
                                    style: TextStyle(
                                      fontSize: r.sp(14),
                                      fontWeight: FontWeight.w700,
                                      color: isSel
                                          ? Colors.white
                                          : AppColors.primary,
                                    ),
                                  ),
                                  SizedBox(height: r.h(4)),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: r.w(8),
                                      vertical: r.h(2),
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSel
                                          ? Colors.white.withValues(alpha: 0.2)
                                          : AppColors.primary.withValues(
                                              alpha: 0.07,
                                            ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${_autoLength(g)} 자동선택',
                                      style: TextStyle(
                                        fontSize: r.sp(10),
                                        color: isSel
                                            ? Colors.white
                                            : AppColors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    SizedBox(height: r.h(12)),
                    // 기장 고정 표시 (변경 불가)
                    if (_gender != null) ...[
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: r.w(14),
                          vertical: r.h(10),
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(
                              0xFF4CAF50,
                            ).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 15,
                              color: AppColors.success,
                            ),
                            SizedBox(width: r.w(6)),
                            Text(
                              '하의 기장: ${_length!} (고정 · 변경 불가)',
                              style: TextStyle(
                                fontSize: r.sp(13),
                                fontWeight: FontWeight.w700,
                                color: AppColors.success,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: r.h(16)),
                    ],
                  ],

                  // ══════════════════════════════
                  // [2] 타이즈: 하의길이 모두 선택 가능 (성별 선택 없음)
                  // ══════════════════════════════
                  if (_isTaiz && !_needsGender) ...[
                    _sectionTitle(
                      context.loc.t('하의_기장_선택', '하의 기장 선택'),
                      required: true,
                    ),
                    SizedBox(height: r.h(8)),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: lengths.map((len) {
                        final r = Responsive.of(context);

                        final isSel = _length == len;
                        return GestureDetector(
                          onTap: () => setState(() {
                            _length = len;
                            if (_isTightsShorts) _removePocket = false;
                          }),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r.w(16),
                              vertical: r.h(10),
                            ),
                            decoration: BoxDecoration(
                              color: isSel ? AppColors.primary : Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSel
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                            ),
                            child: Text(
                              len,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isSel ? Colors.white : AppColors.primary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    SizedBox(height: r.h(16)),
                  ],

                  // ══════════════════════════════
                  // [3] 사이즈 선택
                  //   - 세트 상품: 상의/하의 각각
                  //   - 단품: 공통 사이즈
                  // ══════════════════════════════
                  if (_isSetProduct) ...[
                    // 상의 사이즈
                    _sectionTitle(
                      context.loc.t('상의_사이즈', '상의 사이즈'),
                      required: true,
                    ),
                    SizedBox(height: r.h(8)),
                    if (_hasBothGroups) ...[
                      _sizeSectionLabel(
                        context.loc.t('성인', '성인'),
                        Icons.person_outline_rounded,
                        AppColors.primary,
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _adultSizes.map((s) {
                          final isSel = _topSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.primary,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _topSize = s),
                          );
                        }).toList(),
                      ),
                      SizedBox(height: r.h(10)),
                      _sizeSectionLabel(
                        context.loc.t('주니어', '주니어'),
                        Icons.child_care_rounded,
                        AppColors.info,
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _juniorSizes.map((s) {
                          final isSel = _topSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.info,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _topSize = s),
                          );
                        }).toList(),
                      ),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _defaultSizes.map((s) {
                          final isSel = _topSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.primary,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _topSize = s),
                          );
                        }).toList(),
                      ),
                    ],
                    SizedBox(height: r.h(16)),
                    // 하의 사이즈
                    _sectionTitle(
                      context.loc.t('하의_사이즈', '하의 사이즈'),
                      required: true,
                    ),
                    SizedBox(height: r.h(8)),
                    if (_hasBothGroups) ...[
                      _sizeSectionLabel(
                        context.loc.t('성인', '성인'),
                        Icons.person_outline_rounded,
                        const Color(0xFF5C6BC0),
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _adultSizes.map((s) {
                          final isSel = _bottomSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: const Color(0xFF5C6BC0),
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _bottomSize = s),
                          );
                        }).toList(),
                      ),
                      SizedBox(height: r.h(10)),
                      _sizeSectionLabel(
                        context.loc.t('주니어', '주니어'),
                        Icons.child_care_rounded,
                        AppColors.info,
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _juniorSizes.map((s) {
                          final isSel = _bottomSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.info,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _bottomSize = s),
                          );
                        }).toList(),
                      ),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _defaultSizes.map((s) {
                          final isSel = _bottomSize == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: const Color(0xFF5C6BC0),
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _bottomSize = s),
                          );
                        }).toList(),
                      ),
                    ],
                    SizedBox(height: r.h(16)),
                  ] else ...[
                    // 단품 사이즈 — 성인/주니어 구분 표시
                    _sectionTitle(context.loc.t('사이즈', '사이즈'), required: true),
                    SizedBox(height: r.h(8)),

                    // ── 성인/주니어 혼합 상품: 그룹 구분 표시 ──
                    if (_hasBothGroups) ...[
                      // 성인 그룹 라벨
                      _sizeSectionLabel(
                        context.loc.t('성인', '성인'),
                        Icons.person_outline_rounded,
                        AppColors.primary,
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _adultSizes.map((s) {
                          final isSel = _size == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.primary,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _size = s),
                          );
                        }).toList(),
                      ),
                      SizedBox(height: r.h(14)),
                      // 주니어 그룹 라벨
                      _sizeSectionLabel(
                        context.loc.t('주니어', '주니어'),
                        Icons.child_care_rounded,
                        AppColors.info,
                      ),
                      SizedBox(height: r.h(6)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _juniorSizes.map((s) {
                          final isSel = _size == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.info,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _size = s),
                          );
                        }).toList(),
                      ),
                    ] else ...[
                      // 단일 그룹: 기존 방식 유지
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _defaultSizes.map((s) {
                          final isSel = _size == s;
                          return _sizeChip(
                            label: s,
                            isSelected: isSel,
                            activeColor: AppColors.primary,
                            isSoldOut: _isSizeOutOfStock(s),
                            onTap: () => setState(() => _size = s),
                          );
                        }).toList(),
                      ),
                    ],
                    SizedBox(height: r.h(16)),
                  ],

                  if (_isReadyMadeBottom && !_hideTightsPocketOption) ...[
                    _sectionTitle(
                      context.loc.t('주머니_옵션', '주머니 옵션'),
                      required: false,
                    ),
                    SizedBox(height: r.h(8)),
                    Container(
                      padding: EdgeInsets.all(r.w(12)),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: r.w(6)),
                          Expanded(
                            child: Text(
                              context.loc.t(
                                '기본_옵션_주머니_포함_n주머니_제거_선택_시_10_000원_할인됩니다',
                                '기본 옵션: 주머니 포함\n주머니 제거 선택 시 10,000원 할인됩니다.',
                              ),
                              style: TextStyle(
                                fontSize: r.sp(11),
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: r.h(10)),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _removePocket = false),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 130),
                              padding: EdgeInsets.symmetric(vertical: r.h(12)),
                              decoration: BoxDecoration(
                                color: !_removePocket
                                    ? AppColors.primary
                                    : AppColors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: !_removePocket
                                      ? AppColors.primary
                                      : AppColors.border,
                                  width: !_removePocket ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.shopping_bag_outlined,
                                    size: 20,
                                    color: !_removePocket
                                        ? Colors.white
                                        : AppColors.textSecondary,
                                  ),
                                  SizedBox(height: r.h(4)),
                                  Text(
                                    context.loc.t('주머니_포함', '주머니 포함'),
                                    style: TextStyle(
                                      fontSize: r.sp(12),
                                      fontWeight: FontWeight.w700,
                                      color: !_removePocket
                                          ? Colors.white
                                          : AppColors.primary,
                                    ),
                                  ),
                                  Text(
                                    context.loc.t('기본_옵션', '기본 옵션'),
                                    style: TextStyle(
                                      fontSize: r.sp(10),
                                      color: !_removePocket
                                          ? Colors.white70
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(10)),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _removePocket = true),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 130),
                              padding: EdgeInsets.symmetric(vertical: r.h(12)),
                              decoration: BoxDecoration(
                                color: _removePocket
                                    ? AppColors.primary
                                    : AppColors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _removePocket
                                      ? AppColors.primary
                                      : AppColors.border,
                                  width: _removePocket ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.remove_shopping_cart_outlined,
                                    size: 20,
                                    color: _removePocket
                                        ? Colors.white
                                        : AppColors.textSecondary,
                                  ),
                                  SizedBox(height: r.h(4)),
                                  Text(
                                    context.loc.t('주머니_제거', '주머니 제거'),
                                    style: TextStyle(
                                      fontSize: r.sp(12),
                                      fontWeight: FontWeight.w700,
                                      color: _removePocket
                                          ? Colors.white
                                          : AppColors.primary,
                                    ),
                                  ),
                                  Text(
                                    '-₩10,000',
                                    style: TextStyle(
                                      fontSize: r.sp(10),
                                      fontWeight: FontWeight.w800,
                                      color: _removePocket
                                          ? AppColors.accent
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(16)),
                  ],

                  // ══════════════════════════════
                  // [4] 색상 선택
                  //   - 상품등록에 저장된 모든 색상을 기성품 옵션에서 표시
                  //   - 색상이 등록된 상품은 장바구니·바로구매 전에 선택 필수
                  // ══════════════════════════════
                  if (widget.product.colors.isNotEmpty) ...[
                    _sectionTitle(
                      context.loc.t(
                        _isBottomItem ? '하의_색상' : '상품_색상',
                        _isBottomItem ? '하의 색상' : '상품 색상',
                      ),
                      required: true,
                    ),
                    SizedBox(height: r.h(6)),
                    _ColorSelectionWidget(
                      isBottomCategory: _isBottomItem,
                      isTightsCategory:
                          '${widget.product.category} ${widget.product.subCategory}'
                              .contains('타이즈'),
                      productColors: widget.product.colors,
                      colorHexes: widget.product.colorHexes,
                      colorPrices: widget.product.colorPrices,
                      hideExtraPrice: widget.hideColorExtraPrice,
                      selectedColor: _color,
                      onColorChanged: (c) => setState(() => _color = c),
                    ),
                    SizedBox(height: r.h(16)),
                  ],

                  // ══════════════════════════════
                  // [5] 관리자 상품등록 옵션·추가구매 옵션
                  // ══════════════════════════════
                  _buildConfiguredOptions(r),

                  // ══════════════════════════════
                  // [6] 수량
                  // ══════════════════════════════
                  Row(
                    children: [
                      _sectionTitle(context.loc.t('수량', '수량'), required: false),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: _qty > 1
                                  ? () => setState(() => _qty--)
                                  : null,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(8),
                              ),
                              child: Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.remove,
                                  size: 16,
                                  color: _qty > 1
                                      ? AppColors.primary
                                      : AppColors.border,
                                ),
                              ),
                            ),
                            Container(
                              width: 40,
                              height: 36,
                              alignment: Alignment.center,
                              child: Text(
                                '$_qty',
                                style: TextStyle(
                                  fontSize: r.sp(15),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => setState(() => _qty++),
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(8),
                              ),
                              child: Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.add,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: r.h(16)),

                  // ══════════════════════════════
                  // [6] 옵션 추가 버튼
                  // ══════════════════════════════
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _canAddItem ? _addCurrentOption : null,
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: Text(
                        _canAddItem ? _buildAddBtnLabel() : _buildAddBtnHint(),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: _canAddItem
                              ? AppColors.primary
                              : AppColors.border,
                          width: 1.5,
                        ),
                        foregroundColor: _canAddItem
                            ? AppColors.primary
                            : AppColors.textHint,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),

                  // ══════════════════════════════
                  // [7] 선택된 옵션 목록
                  // ══════════════════════════════
                  if (_items.isNotEmpty) ...[
                    SizedBox(height: r.h(20)),
                    Row(
                      children: [
                        const Icon(
                          Icons.shopping_bag_outlined,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: r.w(6)),
                        Text(
                          '선택된 옵션 ${_items.length}가지',
                          style: TextStyle(
                            fontSize: r.sp(13),
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '총 ${_totalQty()}개 · ${_fmt(_totalPrice())}원',
                          style: TextStyle(
                            fontSize: r.sp(12),
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(10)),
                    ..._items.asMap().entries.map((e) {
                      final r = Responsive.of(context);

                      final idx = e.key;
                      final item = e.value;
                      final base = (widget.product.price as num).toInt();
                      final extra = (item['extra'] as num).toInt();
                      final itemTotal = (base + extra) * (item['qty'] as int);
                      return Container(
                        margin: EdgeInsets.only(bottom: r.h(8)),
                        padding: EdgeInsets.all(r.w(12)),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8F9FB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      _optionChip(
                                        item['size'] as String,
                                        AppColors.primary,
                                      ),
                                      if ((item['color'] as String) != '-')
                                        _optionChip(
                                          item['color'] as String,
                                          AppColors.success,
                                        ),
                                      if ((item['length'] as String) != '-')
                                        _optionChip(
                                          item['length'] as String,
                                          AppColors.info,
                                        ),
                                      if (item['removePocket'] == true)
                                        _optionChip(
                                          context.loc.t('주머니_제거', '주머니 제거'),
                                          AppColors.primary,
                                        ),
                                    ],
                                  ),
                                  SizedBox(height: r.h(8)),
                                  Row(
                                    children: [
                                      // ── 수량 +/- 인라인 컨트롤 ──
                                      Container(
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: AppColors.border,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            InkWell(
                                              onTap: (item['qty'] as int) > 1
                                                  ? () => setState(
                                                      () => _items[idx]['qty'] =
                                                          (item['qty'] as int) -
                                                          1,
                                                    )
                                                  : null,
                                              borderRadius:
                                                  const BorderRadius.horizontal(
                                                    left: Radius.circular(6),
                                                  ),
                                              child: Container(
                                                width: 28,
                                                height: 28,
                                                alignment: Alignment.center,
                                                child: Icon(
                                                  Icons.remove,
                                                  size: 13,
                                                  color:
                                                      (item['qty'] as int) > 1
                                                      ? AppColors.primary
                                                      : AppColors.border,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              width: 32,
                                              height: 28,
                                              alignment: Alignment.center,
                                              child: Text(
                                                '${item['qty']}',
                                                style: TextStyle(
                                                  fontSize: r.sp(13),
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                            InkWell(
                                              onTap: () => setState(
                                                () => _items[idx]['qty'] =
                                                    (item['qty'] as int) + 1,
                                              ),
                                              borderRadius:
                                                  const BorderRadius.horizontal(
                                                    right: Radius.circular(6),
                                                  ),
                                              child: Container(
                                                width: 28,
                                                height: 28,
                                                alignment: Alignment.center,
                                                child: const Icon(
                                                  Icons.add,
                                                  size: 13,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (item['removePocket'] == true) ...[
                                        SizedBox(width: r.w(8)),
                                        Text(
                                          context.loc.t(
                                            '주머니_제거__10_000원',
                                            '주머니 제거 -10,000원',
                                          ),
                                          style: TextStyle(
                                            fontSize: r.sp(11),
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${_fmt(itemTotal)}원',
                                  style: TextStyle(
                                    fontSize: r.sp(13),
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                                ),
                                SizedBox(height: r.h(4)),
                                GestureDetector(
                                  onTap: () => _removeItem(idx),
                                  child: const Icon(
                                    Icons.close,
                                    size: 16,
                                    color: AppColors.textHint,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),

            // ── 하단 버튼 ──
            Container(
              padding: EdgeInsets.fromLTRB(
                r.w(20),
                r.h(12),
                r.w(20),
                MediaQuery.of(context).padding.bottom + 16,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: _items.isEmpty
                  ? SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _canAddItem
                            ? () =>
                                  _addCurrentAndProceed(buyNow: widget.isBuyNow)
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.border,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          _canAddItem
                              ? (widget.isBuyNow
                                    ? context.loc.t('바로구매', '바로구매')
                                    : context.loc.t('장바구니_담기', '장바구니 담기'))
                              : context.loc.t(
                                  '사이즈와_색상을_선택해주세요',
                                  '사이즈와 색상을 선택해주세요',
                                ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        if (!widget.isBuyNow) ...[
                          Expanded(
                            child: SizedBox(
                              height: 52,
                              child: OutlinedButton(
                                onPressed: _proceedToCart,
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: AppColors.primary,
                                    width: 1.5,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: Text(
                                  '장바구니 담기\n(${_totalQty()}개)',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                    fontSize: r.sp(13),
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: r.w(10)),
                        ],
                        Expanded(
                          flex: widget.isBuyNow ? 1 : 2,
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _proceedToBuyNow,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                widget.isBuyNow
                                    ? context.loc.t(
                                        '바로구매 __totalPrice원',
                                        '바로구매 (${_fmt(_totalPrice())}원)',
                                      )
                                    : context.loc.t('바로구매', '바로구매'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: r.sp(14),
                                  color: Colors.white,
                                ),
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

  // ─────────────────────────────────────────────
  // 추가 버튼 라벨/힌트 빌더
  // ─────────────────────────────────────────────
  String _buildAddBtnLabel() {
    final parts = <String>[];
    if (_isSetProduct) {
      if (_topSize != null) parts.add(context.loc.t('상의 _', '상의 $_topSize'));
      if (_bottomSize != null) {
        parts.add(context.loc.t('하의 _', '하의 $_bottomSize'));
      }
    } else if (_size != null) {
      parts.add(_size!);
    }
    if (_color != null) parts.add(_color!);
    if (_length != null && _length != '-') parts.add(_length!);
    parts.add('$_qty개');
    return '이 옵션 추가 · ${parts.join(' · ')}';
  }

  String _buildAddBtnHint() {
    if (_isSetProduct) {
      if (_topSize == null) {
        return context.loc.t('상의 사이즈를 선택해주세요', '상의 사이즈를 선택해주세요');
      }
      if (_bottomSize == null) {
        return context.loc.t('하의 사이즈를 선택해주세요', '하의 사이즈를 선택해주세요');
      }
    } else if (_size == null) {
      return context.loc.t('사이즈를 선택해주세요', '사이즈를 선택해주세요');
    }
    // 색상 선택은 싱글렛 A타입 세트 / 타이즈만 필요
    if ((_isSingletATypeSet || _isTaiz) && _color == null) {
      return context.loc.t('하의 색상을 선택해주세요', '하의 색상을 선택해주세요');
    }
    if (_needsLength && _length == null) {
      return context.loc.t('하의 기장을 선택해주세요', '하의 기장을 선택해주세요');
    }
    return context.loc.t('옵션을 선택해주세요', '옵션을 선택해주세요');
  }

  // ─────────────────────────────────────────────
  // UI 헬퍼
  // ─────────────────────────────────────────────
  Widget _sectionTitle(String title, {bool required = false}) {
    final r = Responsive.of(context);
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(fontSize: r.sp(13), fontWeight: FontWeight.w700),
        ),
        if (required) ...[
          SizedBox(width: r.w(4)),
          Text(
            '*',
            style: TextStyle(
              color: AppColors.error,
              fontSize: r.sp(13),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ],
    );
  }

  /// 성인/주니어 그룹 구분 라벨 (아이콘 + 텍스트)
  Widget _sizeSectionLabel(String label, IconData icon, Color color) {
    final r = Responsive.of(context);
    return Row(
      children: [
        Icon(icon, size: 13, color: color),
        SizedBox(width: r.w(4)),
        Text(
          label,
          style: TextStyle(
            fontSize: r.sp(11),
            fontWeight: FontWeight.w700,
            color: color,
            letterSpacing: 0.3,
          ),
        ),
        SizedBox(width: r.w(6)),
        Expanded(
          child: Container(height: 1, color: color.withValues(alpha: 0.2)),
        ),
      ],
    );
  }

  /// 사이즈 선택 칩 (공통 스타일)
  Widget _sizeChip({
    required String label,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback onTap,
    bool isSoldOut = false,
  }) {
    final r = Responsive.of(context);
    return GestureDetector(
      onTap: isSoldOut ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: EdgeInsets.symmetric(
          horizontal: 18,
          vertical: isSoldOut ? 6 : 10,
        ),
        decoration: BoxDecoration(
          color: isSoldOut
              ? AppColors.surfaceGray
              : isSelected
              ? activeColor
              : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSoldOut
                ? AppColors.border
                : isSelected
                ? activeColor
                : AppColors.border,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isSoldOut
                    ? AppColors.textHint
                    : isSelected
                    ? Colors.white
                    : AppColors.primary,
                decoration: isSoldOut ? TextDecoration.lineThrough : null,
                decorationColor: AppColors.textSecondary,
                decorationThickness: 2,
              ),
            ),
            if (isSoldOut) ...[
              SizedBox(height: r.h(2)),
              Text(
                context.loc.t('품절', '품절'),
                style: TextStyle(
                  fontSize: r.sp(8),
                  fontWeight: FontWeight.w700,
                  color: AppColors.error,
                  height: 1,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _optionChip(String label, Color color) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(8), vertical: r.h(3)),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: r.sp(11),
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 사이즈 + 컬러 선택 시트 (바로 구매)
// ══════════════════════════════════════════════════════════════
class _QuickSizeColorSelectSheet extends StatefulWidget {
  final ProductModel product;
  final String? initialSize;
  final String? initialColor;
  final void Function(String size, String color, int qty) onConfirm;

  const _QuickSizeColorSelectSheet({
    required this.product,
    // ignore: unused_element_parameter
    this.initialSize,
    // ignore: unused_element_parameter
    this.initialColor,
    required this.onConfirm,
  });

  @override
  State<_QuickSizeColorSelectSheet> createState() =>
      _QuickSizeColorSelectSheetState();
}

class _QuickSizeColorSelectSheetState
    extends State<_QuickSizeColorSelectSheet> {
  String? _selectedSize;
  String? _selectedColor;
  int _quantity = 1;

  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // ignore: unused_element
  AppLanguage get _lang => context.watch<LanguageProvider>().language;

  // 색상 추가금액
  double get _extraPrice {
    final color = _selectedColor;
    if (color == null) return 0.0;
    final configured = widget.product.colorPrices[color];
    if (configured != null) return configured;
    return 0.0;
  }

  @override
  void initState() {
    super.initState();
    _selectedSize = widget.initialSize;
    _selectedColor =
        widget.initialColor ??
        (widget.product.colors.isNotEmpty ? widget.product.colors.first : null);
  }

  String _fmt(int v) {
    final s = v.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  bool get _canConfirm => _selectedSize != null && _selectedColor != null;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    final loc = context.watch<LanguageProvider>().loc;
    final bottom = MediaQuery.of(context).padding.bottom;
    final sizes = _isQuiltingHoodPaddingProductModel(widget.product)
        ? widget.product.sizes
              .where((s) => !_isUnavailableQuiltingHoodSize(s))
              .toList()
        : widget.product.sizes;
    // 골지 텍스처: 싱글렛세트 또는 타이즈(하의) 상품에만 적용
    final p = widget.product;
    final isSingletSetHere =
        (p.category == context.loc.t('세트', '세트') &&
            (p.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
                p.subCategory.contains(
                  context.loc.t('싱글렛_a타입세트', '싱글렛 A타입세트'),
                ))) ||
        p.category.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        p.subCategory.contains(context.loc.t('싱글렛세트', '싱글렛세트')) ||
        p.subCategory.contains(context.loc.t('싱글렛 A타입세트', '싱글렛 A타입세트')) ||
        (p.category == context.loc.t('세트', '세트') &&
            p.name.contains(context.loc.t('싱글렛', '싱글렛')));
    final isBottom =
        isSingletSetHere ||
        p.category == context.loc.t('하의', '하의') ||
        p.subCategory == context.loc.t('타이즈', '타이즈') ||
        p.name.contains(context.loc.t('타이즈', '타이즈'));

    return Container(
      padding: EdgeInsets.fromLTRB(r.w(20), r.h(20), r.w(20), bottom + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: EdgeInsets.only(bottom: r.h(20)),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Text(
                  loc.optionSelectTitle,
                  style: TextStyle(
                    fontSize: r.sp(18),
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: r.w(10),
                    vertical: r.h(4),
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    widget.product.localizedName(_lang),
                    style: TextStyle(
                      fontSize: r.sp(11),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: r.h(6)),
            Text(
              loc.buyNowCheckoutDesc,
              style: TextStyle(
                fontSize: r.sp(12),
                color: AppColors.textSecondary,
              ),
            ),
            SizedBox(height: r.h(20)),
            Text(
              loc.sizeLabel,
              style: TextStyle(fontSize: r.sp(13), fontWeight: FontWeight.w700),
            ),
            SizedBox(height: r.h(10)),
            Builder(
              builder: (context) {
                final adultSizes = sizes
                    .where((s) => !_isJuniorSizeLabel(s))
                    .toList();
                final juniorSizes = sizes
                    .where((s) => _isJuniorSizeLabel(s))
                    .toList();
                final hasBoth = adultSizes.isNotEmpty && juniorSizes.isNotEmpty;

                Widget chipWrap(List<String> list, Color activeColor) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: list.map((s) {
                    final r = Responsive.of(context);

                    final sel = _selectedSize == s;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedSize = s),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 130),
                        width: 64,
                        height: 48,
                        decoration: BoxDecoration(
                          color: sel ? activeColor : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: sel ? activeColor : AppColors.border,
                            width: sel ? 2 : 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            s,
                            style: TextStyle(
                              fontSize: r.sp(14),
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );

                if (hasBoth) {
                  final r = Responsive.of(context);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            size: 13,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: r.w(4)),
                          Text(
                            context.loc.t('성인', '성인'),
                            style: TextStyle(
                              fontSize: r.sp(11),
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          SizedBox(width: r.w(6)),
                          Expanded(
                            child: Container(
                              height: 1,
                              color: const Color(0x221A1A2E),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: r.h(6)),
                      chipWrap(adultSizes, AppColors.primary),
                      SizedBox(height: r.h(12)),
                      Row(
                        children: [
                          const Icon(
                            Icons.child_care_rounded,
                            size: 13,
                            color: AppColors.info,
                          ),
                          SizedBox(width: r.w(4)),
                          Text(
                            context.loc.t('주니어', '주니어'),
                            style: TextStyle(
                              fontSize: r.sp(11),
                              fontWeight: FontWeight.w700,
                              color: AppColors.info,
                            ),
                          ),
                          SizedBox(width: r.w(6)),
                          Expanded(
                            child: Container(
                              height: 1,
                              color: const Color(0x221565C0),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: r.h(6)),
                      chipWrap(juniorSizes, AppColors.info),
                    ],
                  );
                }
                return chipWrap(sizes, AppColors.primary);
              },
            ),
            SizedBox(height: r.h(20)),
            // 컬러 섹션 (하의: 19가지 + 팔레트, 기타: 검정/남색)
            _ColorSelectionWidget(
              isBottomCategory: isBottom,
              isTightsCategory:
                  '${widget.product.category} ${widget.product.subCategory}'
                      .contains('타이즈'),
              productColors: widget.product.colors,
              colorHexes: widget.product.colorHexes,
              colorPrices: widget.product.colorPrices,
              selectedColor: _selectedColor,
              onColorChanged: (c) => setState(() => _selectedColor = c),
            ),
            SizedBox(height: r.h(20)),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  loc.quantityLabel,
                  style: TextStyle(
                    fontSize: r.sp(13),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (_quantity > 1) setState(() => _quantity--);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.remove_rounded, size: 16),
                      ),
                    ),
                    Container(
                      width: 44,
                      alignment: Alignment.center,
                      child: Text(
                        '$_quantity',
                        style: TextStyle(
                          fontSize: r.sp(16),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _quantity++),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.add_rounded, size: 16),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: r.h(16)),
            if (_canConfirm)
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(16),
                  vertical: r.h(12),
                ),
                margin: EdgeInsets.only(bottom: r.h(14)),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F8FA),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.product.localizedName(_lang)} · $_selectedSize · $_selectedColor',
                        style: TextStyle(
                          fontSize: r.sp(12),
                          color: AppColors.textSecondary,
                        ),
                        softWrap: true,
                      ),
                    ),
                    Text(
                      '${_fmt(((widget.product.price + _extraPrice) * _quantity).toInt())}원',
                      style: TextStyle(
                        fontSize: r.sp(16),
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _canConfirm
                      ? AppColors.primary
                      : AppColors.border,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: r.h(16)),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _canConfirm
                    ? () => widget.onConfirm(
                        _selectedSize!,
                        _selectedColor!,
                        _quantity,
                      )
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.payment_rounded, size: 18),
                    SizedBox(width: r.w(8)),
                    Text(
                      _canConfirm
                          ? context.loc.t('바로 결제하기', '바로 결제하기')
                          : '사이즈와 컬러를 선택해주세요',
                      style: TextStyle(
                        fontSize: r.sp(15),
                        fontWeight: FontWeight.w800,
                      ),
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
}

// ══════════════════════════════════════════════════════════════
// 색상 선택 위젯 (하의: 19가지 InlineColorChart + 팔레트/직접입력, 기타: 검정/남색)
// - 하의(category == '하의'): 19가지 표준 색상 + 팔레트에서 색상코드 직접입력
//   - 블랙(K), 틸블루(BB): 추가비용 없음
//   - 그 외 색상(PP 포함): +20,000원 추가비용 안내
// - 기타 카테고리: 기본 검정/남색만 표시
// ══════════════════════════════════════════════════════════════
class _ColorSelectionWidget extends StatefulWidget {
  final bool isBottomCategory;
  final bool isTightsCategory;
  final List<String> productColors;
  final Map<String, int> colorHexes;
  final Map<String, double> colorPrices;
  final bool hideExtraPrice;
  final String? selectedColor;
  final void Function(String color) onColorChanged;

  const _ColorSelectionWidget({
    required this.isBottomCategory,
    required this.isTightsCategory,
    required this.productColors,
    required this.colorHexes,
    required this.colorPrices,
    this.hideExtraPrice = false,
    required this.selectedColor,
    required this.onColorChanged,
  });

  @override
  State<_ColorSelectionWidget> createState() => _ColorSelectionWidgetState();
}

class _ColorSelectionWidgetState extends State<_ColorSelectionWidget> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    // 기성품 옵션에서는 해당 상품에 실제 등록된 색상만 표시합니다.
    // 상품별 colorHexes가 있으면 관리자 커스텀 색상도 그대로 사용합니다.
    const palette = AppColorPalette.registeredColors;
    final registeredByName = <String, Map<String, dynamic>>{
      for (final c in palette) c['name'] as String: c,
    };
    final optionNames = widget.productColors.isNotEmpty
        ? widget.productColors
        : <String>['블랙', '네이비'];
    final optionPalette = optionNames.map((name) {
      final existing = registeredByName[name];
      final hex = widget.colorHexes[name] ?? (existing?['hex'] as int?);
      final code = existing?['code'] as String? ?? name;
      return <String, dynamic>{
        'name': name,
        'hex': hex ?? 0xFF777777,
        'code': code,
        'price': widget.colorPrices[name] ?? 0.0,
      };
    }).toList();
    final isTights = widget.isTightsCategory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 헤더 ──
        Row(
          children: [
            Text(
              loc.colorLabel2,
              style: TextStyle(fontSize: r.sp(13), fontWeight: FontWeight.w700),
            ),
            if (isTights) ...[
              SizedBox(width: r.w(8)),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(8),
                  vertical: r.h(3),
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: const Color(0xFFFFB74D),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  loc.productColorExtraNote,
                  style: TextStyle(
                    fontSize: r.sp(10),
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: r.h(10)),

        // ── 선택된 색상 표시 ──
        if (widget.selectedColor != null) ...[
          Builder(
            builder: (_) {
              final r = Responsive.of(context);

              final col = widget.selectedColor!;
              final found = optionPalette.firstWhere(
                (c) => c['name'] == col,
                orElse: () => <String, dynamic>{},
              );
              if (found.isEmpty) return const SizedBox.shrink();
              final configuredPrice =
                  (found['price'] as num?)?.toDouble() ?? 0.0;
              final selHex = found['hex'] as int;
              final selColor = Color(selHex);
              return Padding(
                padding: EdgeInsets.only(bottom: r.h(8)),
                child: Row(
                  children: [
                    Text(
                      loc.selectedLabel,
                      style: TextStyle(
                        fontSize: r.sp(12),
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(width: r.w(6)),
                    RibColorSwatch(
                      color: selColor,
                      size: 20,
                      isSelected: true,
                      accentColor: AppColors.primary,
                      isLight: selColor.computeLuminance() > 0.5,
                      borderRadius: 4,
                      showRib: widget.isTightsCategory,
                    ),
                    SizedBox(width: r.w(6)),
                    Text(
                      widget.hideExtraPrice ? '원디자인 색상과 동일' : col,
                      style: TextStyle(
                        fontSize: r.sp(13),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(width: r.w(6)),
                    if (!widget.hideExtraPrice && configuredPrice > 0)
                      Text(
                        '+${configuredPrice.toInt()}원',
                        style: TextStyle(
                          fontSize: r.sp(11),
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFCC0000),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],

        // ── 색상 팔레트 그리드 (상세 페이지와 동일) ──
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: optionPalette.map((c) {
            final r = Responsive.of(context);

            final name = c['name'] as String;
            final hex = c['hex'] as int;
            final code = c['code'] as String;
            final sel = widget.selectedColor == name;
            final configuredPrice = (c['price'] as num?)?.toDouble() ?? 0.0;
            final isFree = configuredPrice <= 0;
            return GestureDetector(
              onTap: () => widget.onColorChanged(name),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RibColorSwatch(
                    color: Color(hex),
                    size: 40,
                    isSelected: sel,
                    accentColor: AppColors.primary,
                    isLight: Color(hex).computeLuminance() > 0.5,
                    showRib: widget.isTightsCategory,
                    // 선택 상태는 테두리와 그림자로만 구분하고 체크표시는 표시하지 않습니다.
                  ),
                  SizedBox(height: r.h(3)),
                  Text(
                    code,
                    style: TextStyle(
                      fontSize: r.sp(9),
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w400,
                      color: sel ? AppColors.primary : AppColors.textSecondary,
                    ),
                  ),
                  if (!widget.hideExtraPrice && !isFree)
                    Text(
                      configuredPrice > 0
                          ? '+${configuredPrice.toInt()}원'
                          : '+₩',
                      style: TextStyle(
                        fontSize: r.sp(8),
                        color: const Color(0xFFCC0000),
                      ),
                    ),
                ],
              ),
            );
          }).toList(),
        ),
        SizedBox(height: r.h(4)),
        if (isTights && !widget.hideExtraPrice)
          Text(
            loc.productColorExtraFull,
            style: TextStyle(
              fontSize: r.sp(10),
              color: AppColors.textSecondary,
            ),
          ),
        SizedBox(height: r.h(12)),
      ],
    );
  }
}

bool _isQuiltingHoodPaddingProductModel(ProductModel product) {
  final searchable = [
    product.name,
    product.category,
    product.middleCategory,
    product.subCategory,
  ].join(' ').toLowerCase();
  final isQuilting =
      searchable.contains('퀼팅') || searchable.contains('quilting');
  final isHood = searchable.contains('후드') || searchable.contains('hood');
  final isPadding =
      searchable.contains('패딩') ||
      searchable.contains('padding') ||
      searchable.contains('puffer');
  return isQuilting && isHood && isPadding;
}

bool _isUnavailableQuiltingHoodSize(String size) {
  return RegExp(r'^S(?:\s|\(|$)', caseSensitive: false).hasMatch(size.trim());
}

// ══════════════════════════════════════════════════════════════
// 사이즈 차트 탭 (성인/주니어) - StatefulWidget으로 분리하여 스크롤 충돌 방지
// ══════════════════════════════════════════════════════════════
class _SizeChartTabs extends StatefulWidget {
  final List<String> adultHeaders;
  final List<List<String>> adultRows;
  final List<String> juniorHeaders;
  final List<List<String>> juniorRows;
  final bool showJunior;
  final dynamic loc;

  const _SizeChartTabs({
    required this.adultHeaders,
    required this.adultRows,
    required this.juniorHeaders,
    required this.juniorRows,
    this.showJunior = true,
    required this.loc,
  });

  @override
  State<_SizeChartTabs> createState() => _SizeChartTabsState();
}

class _SizeChartTabsState extends State<_SizeChartTabs> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _tabBtn(0, 'ADULT', context.loc.t('성인', '성인')),
            if (widget.showJunior) ...[
              SizedBox(width: r.w(22)),
              _tabBtn(1, 'JUNIOR', context.loc.t('주니어', '주니어')),
            ],
          ],
        ),
        SizedBox(height: r.h(16)),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: _tab == 0
              ? _buildTable(
                  widget.adultHeaders,
                  widget.adultRows,
                  key: const ValueKey('adult'),
                )
              : _buildTable(
                  widget.juniorHeaders,
                  widget.juniorRows,
                  key: const ValueKey('junior'),
                ),
        ),
      ],
    );
  }

  Widget _tabBtn(int idx, String label, String sublabel) {
    final r = Responsive.of(context);
    final selected = _tab == idx;
    return GestureDetector(
      onTap: () => setState(() => _tab = idx),
      child: Container(
        padding: EdgeInsets.only(bottom: r.h(6)),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.textPrimary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: r.sp(12),
                fontWeight: FontWeight.w900,
                color: selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
                letterSpacing: 1.1,
              ),
            ),
            SizedBox(width: r.w(5)),
            Text(
              sublabel,
              style: TextStyle(
                fontSize: r.sp(10),
                color: selected ? AppColors.textPrimary : AppColors.textHint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTable(
    List<String> headers,
    List<List<String>> rows, {
    Key? key,
  }) {
    return Column(
      key: key,
      children: [
        _RibTableHeader(headers: headers),
        ...rows.asMap().entries.map(
          (entry) => _RibTableRow(
            values: entry.value,
            isEven: entry.key.isEven,
            isLast: entry.key == rows.length - 1,
            isSizeCol: true,
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════
// 전체 리뷰 목록 바텀시트
// ═══════════════════════════════════════════════════════════
class _AllReviewsSheet extends StatefulWidget {
  final ProductModel product;
  final List<ReviewModel> reviews;
  const _AllReviewsSheet({required this.product, required this.reviews});
  @override
  State<_AllReviewsSheet> createState() => _AllReviewsSheetState();
}

class _AllReviewsSheetState extends State<_AllReviewsSheet> {
  String _sort = 'latest'; // latest, highest, lowest
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  // ignore: unused_element
  List<ReviewModel> get _sorted {
    final list = List<ReviewModel>.from(widget.reviews);
    list.sort((a, b) {
      if (a.isBest != b.isBest) return a.isBest ? -1 : 1;
      if (_sort == 'highest') return b.rating.compareTo(a.rating);
      if (_sort == 'lowest') return a.rating.compareTo(b.rating);
      return b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  void _showWriteReviewDialog({ReviewModel? existing}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _WriteReviewSheet(
        product: widget.product,
        existing: existing,
        onSubmitted: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Future<void> _deleteReview(ReviewModel r) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.loc.t('리뷰 삭제', '리뷰 삭제')),
        content: Text(context.loc.t('이 리뷰를 삭제하시겠습니까', '이 리뷰를 삭제하시겠습니까?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.loc.t('취소', '취소')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(context.loc.t('삭제', '삭제')),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await context.read<ReviewProvider>().deleteReview(r.id, r.productId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('리뷰가 삭제되었습니다', '리뷰가 삭제되었습니다')),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = context.watch<UserProvider>().user?.id;
    return Consumer<ReviewProvider>(
      builder: (_, reviewProv, __) {
        final r = Responsive.of(context);

        final reviews = List<ReviewModel>.from(
          reviewProv.getProductReviews(widget.product.id).isNotEmpty
              ? reviewProv.getProductReviews(widget.product.id)
              : widget.reviews,
        );
        if (_sort == 'highest') {
          reviews.sort((a, b) => b.rating.compareTo(a.rating));
        }
        if (_sort == 'lowest') {
          reviews.sort((a, b) => a.rating.compareTo(b.rating));
        }
        final avg = reviews.isEmpty
            ? 0.0
            : reviews.map((r) => r.rating).reduce((a, b) => a + b) /
                  reviews.length;
        final myReview = currentUid != null
            ? reviews.where((r) => r.userId == currentUid).firstOrNull
            : null;

        return Container(
          height: MediaQuery.of(context).size.height * 0.88,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              // 헤더
              Padding(
                padding: EdgeInsets.fromLTRB(r.w(20), r.h(16), r.w(20), r.h(0)),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '리뷰 ${reviews.length}개',
                          style: TextStyle(
                            fontSize: r.sp(18),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Row(
                          children: [
                            ...List.generate(
                              5,
                              (i) => Icon(
                                Icons.star_rounded,
                                size: 16,
                                color: i < avg.round()
                                    ? AppColors.accent
                                    : AppColors.border,
                              ),
                            ),
                            SizedBox(width: r.w(6)),
                            Text(
                              avg.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: r.sp(14),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(),
              // 정렬 버튼 + 리뷰 작성 버튼
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: r.w(16),
                  vertical: r.h(8),
                ),
                child: Row(
                  children: [
                    _sortBtn(context.loc.t('최신순', '최신순'), 'latest'),
                    SizedBox(width: r.w(8)),
                    _sortBtn(context.loc.t('평점_높은순', '평점 높은순'), 'highest'),
                    SizedBox(width: r.w(8)),
                    _sortBtn(context.loc.t('평점_낮은순', '평점 낮은순'), 'lowest'),
                    const Spacer(),
                    if (currentUid != null)
                      GestureDetector(
                        onTap: () => _showWriteReviewDialog(existing: myReview),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: r.w(12),
                            vertical: r.h(6),
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.textPrimary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                myReview != null
                                    ? Icons.edit
                                    : Icons.rate_review,
                                size: 14,
                                color: Colors.white,
                              ),
                              SizedBox(width: r.w(4)),
                              Text(
                                myReview != null
                                    ? context.loc.t('내 리뷰 수정', '내 리뷰 수정')
                                    : '리뷰 작성',
                                style: TextStyle(
                                  fontSize: r.sp(12),
                                  fontWeight: FontWeight.w400,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // 리뷰 목록
              Expanded(
                child: reviews.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.rate_review_outlined,
                              size: 48,
                              color: AppColors.border,
                            ),
                            SizedBox(height: r.h(12)),
                            Text(
                              loc.noReviewYet,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (currentUid != null) ...[
                              SizedBox(height: r.h(16)),
                              ElevatedButton.icon(
                                onPressed: () => _showWriteReviewDialog(),
                                icon: const Icon(Icons.rate_review, size: 16),
                                label: Text(
                                  context.loc.t(
                                    '첫 번째 리뷰를 작성해보세요',
                                    '첫 번째 리뷰를 작성해보세요',
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.textPrimary,
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: r.w(20),
                                    vertical: r.h(10),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.symmetric(horizontal: r.w(16)),
                        itemCount: reviews.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final rev = reviews[i];
                          final isMyReview =
                              currentUid != null && rev.userId == currentUid;
                          return Padding(
                            padding: EdgeInsets.symmetric(vertical: r.h(14)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 16,
                                      backgroundColor: isMyReview
                                          ? const Color(0xFF6C63FF)
                                          : AppColors.primary,
                                      child: Text(
                                        rev.userName.isNotEmpty
                                            ? rev.userName[0].toUpperCase()
                                            : 'U',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: r.sp(12),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: r.w(10)),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              rev.userName,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: r.sp(13),
                                              ),
                                            ),
                                            if (rev.isBest) ...[
                                              SizedBox(width: r.w(6)),
                                              Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: r.w(6),
                                                  vertical: r.h(2),
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.accent
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'BEST',
                                                  style: TextStyle(
                                                    fontSize: r.sp(10),
                                                    color: AppColors.accent,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            if (isMyReview) ...[
                                              SizedBox(width: r.w(6)),
                                              Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: r.w(6),
                                                  vertical: r.h(2),
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.surfaceGray,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  context.loc.t('내_리뷰', '내 리뷰'),
                                                  style: TextStyle(
                                                    fontSize: r.sp(10),
                                                    color:
                                                        AppColors.textPrimary,
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Row(
                                          children: List.generate(
                                            5,
                                            (j) => Icon(
                                              Icons.star_rounded,
                                              size: 13,
                                              color: j < rev.rating
                                                  ? AppColors.accent
                                                  : AppColors.border,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${rev.createdAt.year}.${rev.createdAt.month.toString().padLeft(2, '0')}.${rev.createdAt.day.toString().padLeft(2, '0')}',
                                      style: TextStyle(
                                        fontSize: r.sp(11),
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    if (isMyReview) ...[
                                      SizedBox(width: r.w(4)),
                                      PopupMenuButton<String>(
                                        icon: const Icon(
                                          Icons.more_vert,
                                          size: 18,
                                          color: AppColors.textSecondary,
                                        ),
                                        onSelected: (v) {
                                          if (v == 'edit') {
                                            _showWriteReviewDialog(
                                              existing: rev,
                                            );
                                          }
                                          if (v == 'delete') _deleteReview(rev);
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem(
                                            value: 'edit',
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.edit,
                                                  size: 16,
                                                ),
                                                SizedBox(width: r.w(8)),
                                                Text(context.loc.t('수정', '수정')),
                                              ],
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.delete,
                                                  size: 16,
                                                  color: AppColors.error,
                                                ),
                                                SizedBox(width: r.w(8)),
                                                Text(
                                                  context.loc.t('삭제', '삭제'),
                                                  style: const TextStyle(
                                                    color: AppColors.error,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                                SizedBox(height: r.h(8)),
                                if (rev.size.isNotEmpty || rev.color.isNotEmpty)
                                  Row(
                                    children: [
                                      if (rev.size.isNotEmpty)
                                        _chip(
                                          context.loc.t(
                                            '사이즈 _',
                                            '사이즈: ${rev.size}',
                                          ),
                                        ),
                                      if (rev.color.isNotEmpty) ...[
                                        SizedBox(width: r.w(6)),
                                        _chip(
                                          context.loc.t(
                                            '색상 _',
                                            '색상: ${rev.color}',
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                SizedBox(height: r.h(6)),
                                Text(
                                  rev.content,
                                  style: TextStyle(
                                    fontSize: r.sp(13),
                                    height: 1.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                if (rev.adminReply.isNotEmpty) ...[
                                  SizedBox(height: r.h(10)),
                                  Container(
                                    width: double.infinity,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: r.w(12),
                                      vertical: r.h(10),
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'NEXTR 답변',
                                          style: TextStyle(
                                            fontSize: r.sp(11),
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.info,
                                          ),
                                        ),
                                        SizedBox(height: r.h(4)),
                                        Text(
                                          rev.adminReply,
                                          style: TextStyle(
                                            fontSize: r.sp(12),
                                            height: 1.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (rev.images.isNotEmpty) ...[
                                  SizedBox(height: r.h(8)),
                                  SizedBox(
                                    height: 60,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: rev.images.length,
                                      separatorBuilder: (_, __) =>
                                          SizedBox(width: r.w(6)),
                                      itemBuilder: (_, j) => ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: NetImage(
                                          rev.images[j],
                                          width: 60,
                                          height: 60,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sortBtn(String label, String value) {
    final r = Responsive.of(context);
    final sel = _sort == value;
    return GestureDetector(
      onTap: () => setState(() => _sort = value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(6)),
        decoration: BoxDecoration(
          color: sel ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: sel ? AppColors.primary : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: r.sp(12),
            fontWeight: FontWeight.w600,
            color: sel ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _chip(String text) {
    final r = Responsive.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(8), vertical: r.h(3)),
      decoration: BoxDecoration(
        color: AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: r.sp(11), color: AppColors.textSecondary),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// 리뷰 작성/수정 시트
// ═══════════════════════════════════════════════════════════
class _WriteReviewSheet extends StatefulWidget {
  final ProductModel product;
  final ReviewModel? existing;
  final VoidCallback? onSubmitted;
  final String? initialSize;
  final String? initialColor;
  const _WriteReviewSheet({
    required this.product,
    this.existing,
    this.onSubmitted,
    this.initialSize,
    this.initialColor,
  });
  @override
  State<_WriteReviewSheet> createState() => _WriteReviewSheetState();
}

class _WriteReviewSheetState extends State<_WriteReviewSheet> {
  double _rating = 5.0;
  final _contentCtrl = TextEditingController();
  final _sizeCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) {
      _rating = widget.existing!.rating;
      _contentCtrl.text = widget.existing!.content;
      _sizeCtrl.text = widget.existing!.size;
      _colorCtrl.text = widget.existing!.color;
    } else {
      // 주문내역에서 전달된 사이즈/색상 자동 입력
      if (widget.initialSize != null) _sizeCtrl.text = widget.initialSize!;
      if (widget.initialColor != null) _colorCtrl.text = widget.initialColor!;
    }
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    _sizeCtrl.dispose();
    _colorCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_contentCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.loc.t('리뷰 내용을 입력해주세요', '리뷰 내용을 입력해주세요')),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    final user = context.read<UserProvider>().user;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.loc.t('로그인이 필요합니다', '로그인이 필요합니다')),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final reviewProv = context.read<ReviewProvider>();
      if (widget.existing != null) {
        // 수정
        final updated = ReviewModel(
          id: widget.existing!.id,
          userId: widget.existing!.userId,
          userName: widget.existing!.userName,
          productId: widget.existing!.productId,
          rating: _rating,
          content: _contentCtrl.text.trim(),
          images: widget.existing!.images,
          size: _sizeCtrl.text.trim(),
          color: _colorCtrl.text.trim(),
          createdAt: widget.existing!.createdAt,
        );
        await reviewProv.updateReview(updated);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.loc.t('리뷰가 수정되었습니다', '리뷰가 수정되었습니다 ✓')),
              backgroundColor: const Color(0xFF4CAF50),
            ),
          );
        }
      } else {
        // 신규
        final review = ReviewModel(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          userId: user.id,
          userName: user.name.isNotEmpty
              ? user.name
              : user.email.split('@').first,
          productId: widget.product.id,
          rating: _rating,
          content: _contentCtrl.text.trim(),
          images: [],
          size: _sizeCtrl.text.trim(),
          color: _colorCtrl.text.trim(),
          createdAt: DateTime.now(),
        );
        await reviewProv.addReview(review);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.loc.t('리뷰가 등록되었습니다', '리뷰가 등록되었습니다 ✓')),
              backgroundColor: const Color(0xFF4CAF50),
            ),
          );
        }
      }
      widget.onSubmitted?.call();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.loc.t('오류가 발생했습니다 _', '오류가 발생했습니다: $e')),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 핸들 + 헤더
            Container(
              padding: EdgeInsets.fromLTRB(r.w(20), r.h(16), r.w(20), r.h(0)),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(height: r.h(12)),
                  Row(
                    children: [
                      Text(
                        widget.existing != null
                            ? context.loc.t('리뷰 수정', '리뷰 수정')
                            : '리뷰 작성',
                        style: TextStyle(
                          fontSize: r.sp(18),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 내용
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(r.w(20)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 상품명
                    Text(
                      widget.product.name,
                      style: TextStyle(
                        fontSize: r.sp(14),
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: r.h(20)),
                    // 별점
                    Text(
                      context.loc.t('별점', '별점'),
                      style: TextStyle(
                        fontSize: r.sp(14),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: r.h(8)),
                    Row(
                      children: [
                        ...List.generate(
                          5,
                          (i) => GestureDetector(
                            onTap: () =>
                                setState(() => _rating = (i + 1).toDouble()),
                            child: Padding(
                              padding: EdgeInsets.only(right: r.w(4)),
                              child: Icon(
                                Icons.star_rounded,
                                size: 36,
                                color: i < _rating
                                    ? AppColors.accent
                                    : AppColors.border,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: r.w(8)),
                        Text(
                          '${_rating.toInt()}점',
                          style: TextStyle(
                            fontSize: r.sp(16),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(20)),
                    // 리뷰 내용
                    Text(
                      context.loc.t('리뷰_내용', '리뷰 내용'),
                      style: TextStyle(
                        fontSize: r.sp(14),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: r.h(8)),
                    TextField(
                      controller: _contentCtrl,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: context.loc.t(
                          '상품에_대한_솔직한_후기를__1c42fc',
                          '상품에 대한 솔직한 후기를 남겨주세요 (최소 10자)',
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: AppColors.textPrimary,
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: r.h(16)),
                    // 사이즈 / 색상 (선택)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.loc.t('구매_사이즈__선택', '구매 사이즈 (선택)'),
                                style: TextStyle(
                                  fontSize: r.sp(13),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: r.h(6)),
                              TextField(
                                controller: _sizeCtrl,
                                decoration: InputDecoration(
                                  hintText: 'ex) M, 55',
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: r.w(12)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.loc.t('구매_색상__선택', '구매 색상 (선택)'),
                                style: TextStyle(
                                  fontSize: r.sp(13),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: r.h(6)),
                              TextField(
                                controller: _colorCtrl,
                                decoration: InputDecoration(
                                  hintText: context.loc.t(
                                    'ex__블랙__화이트',
                                    'ex) 블랙, 화이트',
                                  ),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: r.h(24)),
                    // 제출 버튼
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.textPrimary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        child: _isSubmitting
                            ? SizedBox(
                                width: r.w(20),
                                height: 20,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                widget.existing != null
                                    ? context.loc.t('리뷰 수정 완료', '리뷰 수정 완료')
                                    : '리뷰 등록',
                                style: TextStyle(
                                  fontSize: r.sp(16),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                      ),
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
}

// ═══════════════════════════════════════════════════════════
// 골지(Rib) 질감 사이즈 테이블 위젯들
// ═══════════════════════════════════════════════════════════

/// 골지 패턴을 CustomPainter로 그리는 위젯
// ignore: unused_element
class _RibPatternPainter extends CustomPainter {
  final Color lineColor;
  final double spacing;
  final double lineWidth;

  const _RibPatternPainter({
    required this.lineColor,
    // ignore: unused_element_parameter
    this.spacing = 6.0,
    // ignore: unused_element_parameter
    this.lineWidth = 0.6,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = lineWidth
      ..style = PaintingStyle.stroke;
    for (double y = 0; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RibPatternPainter old) =>
      old.lineColor != lineColor || old.spacing != spacing;
}

/// 테이블 헤더 행 – 짙은 배경 + 골지 라인
class _RibTableHeader extends StatelessWidget {
  final List<String> headers;
  const _RibTableHeader({required this.headers});

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.textPrimary),
          bottom: BorderSide(color: AppColors.textPrimary),
        ),
      ),
      child: Row(
        children: headers.asMap().entries.map((entry) {
          return Expanded(
            child: Container(
              padding: EdgeInsets.symmetric(
                vertical: r.h(12),
                horizontal: r.w(3),
              ),
              decoration: BoxDecoration(
                border: Border(
                  right: entry.key < headers.length - 1
                      ? const BorderSide(color: AppColors.border)
                      : BorderSide.none,
                ),
              ),
              child: Text(
                entry.value,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: r.sp(9.5),
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  letterSpacing: 0.45,
                  height: 1.3,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// 테이블 데이터 행 – 교차 배경 + 골지 라인
class _RibTableRow extends StatelessWidget {
  final List<String> values;
  final bool isEven;
  final bool isLast;
  final bool isSizeCol;

  const _RibTableRow({
    required this.values,
    required this.isEven,
    required this.isLast,
    this.isSizeCol = true,
  });

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: isLast
              ? BorderSide.none
              : const BorderSide(color: AppColors.border),
        ),
      ),
      child: Row(
        children: values.asMap().entries.map((entry) {
          final isSize = entry.key == 0 && isSizeCol;
          return Expanded(
            child: Container(
              padding: EdgeInsets.symmetric(
                vertical: r.h(11),
                horizontal: r.w(3),
              ),
              decoration: BoxDecoration(
                border: Border(
                  right: entry.key < values.length - 1
                      ? const BorderSide(color: AppColors.border)
                      : BorderSide.none,
                ),
              ),
              child: Text(
                entry.value,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: r.sp(isSize ? 10 : 11),
                  fontWeight: isSize ? FontWeight.w900 : FontWeight.w500,
                  color: AppColors.textPrimary,
                  letterSpacing: isSize ? 0.25 : 0,
                  height: 1.2,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// 섹션5 골지 텍스처 사각 스와치 - RibColorSwatch 래퍼
// ══════════════════════════════════════════════════════════════
// ignore: unused_element
class _GoljiSwatch extends StatelessWidget {
  final Color color;
  final double size;
  final bool isLight;

  const _GoljiSwatch({
    required this.color,
    required this.size,
    required this.isLight,
  });

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final r = Responsive.of(context);
    return RibColorSwatch(
      color: color,
      size: size,
      isLight: isLight,
      showRib: true,
    );
  }
}

// ══════════════════════════════════════════════════════════════
// ══════════════════════════════════════════════════════════════
// 탑텐 탭바 Sticky Header Delegate
// ══════════════════════════════════════════════════════════════
class _ToptenTabBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget tabBar;
  const _ToptenTabBarDelegate(this.tabBar);

  @override
  double get minExtent => 46.0;
  @override
  double get maxExtent => 46.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return tabBar;
  }

  @override
  bool shouldRebuild(_ToptenTabBarDelegate oldDelegate) => true;
}

// ══════════════════════════════════════════════════════════════
// 섹션 이미지 세로 나열 위젯
// ══════════════════════════════════════════════════════════════
class _SectionImageSliderWidget extends StatelessWidget {
  final List<String> imgs;
  final void Function(int index)? onTap; // 탭 → 라이트박스 콜백
  const _SectionImageSliderWidget({required this.imgs, this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < imgs.length; i++) ...[
          GestureDetector(
            onTap: () => onTap?.call(i),
            child: Container(
              color: const Color(0xFFF9F9F9),
              margin: EdgeInsets.only(
                bottom: i == imgs.length - 1 ? 0 : r.h(10),
              ),
              child: Stack(
                children: [
                  NetImage(
                    imgs[i],
                    width: double.infinity,
                    // 원본 비율을 유지해 긴 상세 이미지를 잘리지 않게 표시합니다.
                    fit: BoxFit.fitWidth,
                  ),
                  if (onTap != null)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.zoom_in_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '확대해서 보기',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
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
          ),
        ],
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 섹션2 일반봉제 / 심리스 탭 전환 위젯 (일반 사용자용)
// ══════════════════════════════════════════════════════════════
class _Section2FabricTabsWidget extends StatefulWidget {
  final List<String> generalImgs;
  final List<String> seamlessImgs;
  final void Function(List<String> imgs, int index) onTapGeneral;
  final void Function(List<String> imgs, int index) onTapSeamless;

  const _Section2FabricTabsWidget({
    required this.generalImgs,
    required this.seamlessImgs,
    required this.onTapGeneral,
    required this.onTapSeamless,
  });

  @override
  State<_Section2FabricTabsWidget> createState() =>
      _Section2FabricTabsWidgetState();
}

class _Section2FabricTabsWidgetState extends State<_Section2FabricTabsWidget> {
  // 0 = 일반봉제, 1 = 심리스
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    // 일반봉제 이미지가 없고 심리스만 있으면 심리스 탭 먼저 표시
    if (widget.generalImgs.isEmpty && widget.seamlessImgs.isNotEmpty) {
      _selectedTab = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final r = Responsive.of(context);
    final hasGeneral = widget.generalImgs.isNotEmpty;
    final hasSeamless = widget.seamlessImgs.isNotEmpty;

    // 두 탭 모두 이미지 없으면 숨김
    if (!hasGeneral && !hasSeamless) return const SizedBox.shrink();

    // 한 쪽만 있으면 탭 없이 해당 이미지만 표시
    if (hasGeneral && !hasSeamless) {
      return _buildImageBody(widget.generalImgs, widget.onTapGeneral);
    }
    if (!hasGeneral && hasSeamless) {
      return _buildImageBody(widget.seamlessImgs, widget.onTapSeamless);
    }

    // 양쪽 모두 있을 때 → 탭 UI
    final currentImgs = _selectedTab == 0
        ? widget.generalImgs
        : widget.seamlessImgs;
    final currentOnTap = _selectedTab == 0
        ? widget.onTapGeneral
        : widget.onTapSeamless;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 탭 바 ──────────────────────────────────────────────
        Container(
          color: Colors.white,
          child: Row(
            children: [
              _FabricTab(
                label: context.loc.t('일반봉제', '일반봉제'),
                icon: Icons.straighten_rounded,
                isSelected: _selectedTab == 0,
                activeColor: AppColors.info,
                onTap: () => setState(() => _selectedTab = 0),
              ),
              _FabricTab(
                label: context.loc.t('심리스', '심리스'),
                icon: Icons.blur_circular_rounded,
                isSelected: _selectedTab == 1,
                activeColor: AppColors.primary,
                onTap: () => setState(() => _selectedTab = 1),
              ),
            ],
          ),
        ),
        // ── 탭 하단 구분선 ──
        Container(height: 1, color: AppColors.border),
        // ── 이미지 본체 ─────────────────────────────────────────
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, anim) =>
              FadeTransition(opacity: anim, child: child),
          child: KeyedSubtree(
            key: ValueKey(_selectedTab),
            child: _buildImageBody(currentImgs, currentOnTap),
          ),
        ),
      ],
    );
  }

  Widget _buildImageBody(
    List<String> imgs,
    void Function(List<String>, int) onTap,
  ) {
    if (imgs.isEmpty) {
      final r = Responsive.of(context);

      return Container(
        height: 120,
        color: const Color(0xFFF9F9F9),
        child: Center(
          child: Text(
            context.loc.t('등록된_이미지가_없습니다', '등록된 이미지가 없습니다.'),
            style: TextStyle(fontSize: r.sp(13), color: AppColors.textHint),
          ),
        ),
      );
    }

    // 1장 이상 모두 슬라이더로 통일 (height:null NetImage 버그 방지)
    return _SectionImageSliderWidget(imgs: imgs, onTap: (i) => onTap(imgs, i));
  }
}

// ── 개별 탭 버튼 위젯 ───────────────────────────────────────────
class _FabricTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final Color activeColor;
  final VoidCallback onTap;

  const _FabricTab({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final r = Responsive.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(vertical: r.h(13)),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: 0.06)
                : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: isSelected ? activeColor : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? activeColor : AppColors.textHint,
              ),
              SizedBox(width: r.w(6)),
              Text(
                label,
                style: TextStyle(
                  fontSize: r.sp(13),
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: isSelected ? activeColor : AppColors.textSecondary,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 외부에서 리뷰 작성 시트를 열기 위한 public 함수
/// 마이페이지 주문내역 등에서 재활용
void showWriteReviewSheet(
  BuildContext context,
  ProductModel product, {
  VoidCallback? onSubmitted,
  String? initialSize,
  String? initialColor,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _WriteReviewSheet(
      product: product,
      onSubmitted: onSubmitted,
      initialSize: initialSize,
      initialColor: initialColor,
    ),
  );
}

class _GroupOrderGuideSheet extends StatefulWidget {
  final ProductModel product;

  const _GroupOrderGuideSheet({required this.product});

  @override
  State<_GroupOrderGuideSheet> createState() => _GroupOrderGuideSheetState();
}

class _GroupOrderGuideSheetState extends State<_GroupOrderGuideSheet> {
  final _formKey = GlobalKey<FormState>();
  final _quantityController = TextEditingController(text: '5');

  String get _categoryLabel {
    final text =
        '${widget.product.name} ${widget.product.category} '
                '${widget.product.middleCategory} ${widget.product.subCategory}'
            .toLowerCase();
    if (text.contains('바람막이') ||
        text.contains('아우터') ||
        text.contains('패딩') ||
        text.contains('자켓')) {
      return '아우터';
    }
    if (text.contains('유니폼') || text.contains('트레이닝') || text.contains('세트')) {
      return '유니폼 세트';
    }
    return '싱글렛·기타 단체주문';
  }

  bool get _isOuter => _categoryLabel == '아우터';

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '단체주문 상담 안내',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  widget.product.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  _categoryLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '진행 방법',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  '① 수량 선택 → ② 카카오채널 상담 연결 → ③ 아래 항목을 확인하고 엑셀 주문서 작성 → ④ 작성한 엑셀 파일과 로고·디자인 파일을 카카오채널에 첨부해 주세요.',
                  style: TextStyle(fontSize: 13, height: 1.55),
                ),
                const SizedBox(height: 12),
                const Text(
                  '엑셀 주문서 작성 항목',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                const Text(
                  '주문번호(엑셀 자동생성), 팀명, 담당자명, 연락처, 이메일, 배송지, 주문자별 사이즈, 색상·디자인 요구사항, 로고 파일 정보를 작성합니다.',
                  style: TextStyle(fontSize: 13, height: 1.5),
                ),
                const SizedBox(height: 12),
                const Text(
                  '꼭 확인해 주세요',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                Text(
                  [
                    '• 희망 납기일은 주문서에 입력하지 않습니다.',
                    '• 디자인 확정 후 제작 기간은 약 2~3주입니다.',
                    '• 등판 개인 이름·번호 마킹은 10장 이상부터 가능합니다.',
                    '• 사이즈표에 없는 사이즈는 평소 착용 사이즈와 키·몸무게를 주문서에 작성해 주세요.',
                    if (_isOuter)
                      '• 아우터는 5장 이상 구매 시 실리콘 전사 규격 가로 10cm × 세로 5cm가 가능합니다.',
                  ].join('\n'),
                  style: const TextStyle(fontSize: 13, height: 1.6),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _quantityController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '주문 수량 *',
                    suffixText: '장',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final quantity = int.tryParse(value?.trim() ?? '');
                    if (quantity == null || quantity < 5) {
                      return '단체주문은 5장 이상부터 가능합니다.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () {
                    if (!_formKey.currentState!.validate()) return;
                    Navigator.pop(
                      context,
                      int.parse(_quantityController.text.trim()),
                    );
                  },
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('카카오채널 연결 및 주문서 받기'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SleevelessPatternPainter extends CustomPainter {
  final bool fitted;
  final bool back;

  const _SleevelessPatternPainter({required this.fitted, required this.back});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF37474F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;
    final center = size.width / 2;
    final top = size.height * .08;
    final shoulder = fitted ? size.width * .27 : size.width * .24;
    final side = fitted ? size.width * .33 : size.width * .37;
    final hem = size.height * .92;
    final path = Path()
      ..moveTo(center - shoulder, top + 8)
      ..lineTo(center - size.width * .12, top)
      ..quadraticBezierTo(
        center,
        top + (back ? 13 : 7),
        center + size.width * .12,
        top,
      )
      ..lineTo(center + shoulder, top + 8)
      ..quadraticBezierTo(
        center + side,
        top + size.height * .22,
        center + side * .86,
        top + size.height * .42,
      )
      ..lineTo(center + side * .82, hem - size.height * .04)
      ..quadraticBezierTo(
        center,
        hem + (fitted ? 5 : 0),
        center - side * .82,
        hem - size.height * .04,
      )
      ..lineTo(center - side * .86, top + size.height * .42)
      ..quadraticBezierTo(
        center - side,
        top + size.height * .22,
        center - shoulder,
        top + 8,
      )
      ..close();
    canvas.drawPath(path, paint);
    canvas.drawLine(
      Offset(center - side * .82, hem - size.height * .04),
      Offset(center + side * .82, hem - size.height * .04),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SleevelessPatternPainter oldDelegate) =>
      oldDelegate.fitted != fitted || oldDelegate.back != back;
}

class _RoundTeePatternPainter extends CustomPainter {
  final bool back;
  const _RoundTeePatternPainter({required this.back});

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..color = const Color(0xFF37474F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;
    final center = size.width / 2;
    final top = size.height * .08;
    final body = size.width * .28;
    final sleeve = size.width * .18;
    final hem = size.height * .92;
    final path = Path()
      ..moveTo(center - body * .45, top)
      ..quadraticBezierTo(
        center,
        top + (back ? 12 : 7),
        center + body * .45,
        top,
      )
      ..lineTo(center + body * .70, top + 8)
      ..lineTo(center + body + sleeve, top + size.height * .17)
      ..lineTo(center + body * .80, top + size.height * .23)
      ..lineTo(center + body * .75, hem)
      ..lineTo(center - body * .75, hem)
      ..lineTo(center - body * .80, top + size.height * .23)
      ..lineTo(center - body - sleeve, top + size.height * .17)
      ..lineTo(center - body * .70, top + 8)
      ..close();
    canvas.drawPath(path, outline);
    canvas.drawLine(
      Offset(center - body * .75, hem - 4),
      Offset(center + body * .75, hem - 4),
      outline,
    );
  }

  @override
  bool shouldRepaint(covariant _RoundTeePatternPainter oldDelegate) =>
      oldDelegate.back != back;
}

class _NativeDiagramCard extends StatelessWidget {
  final String title;
  final CustomPainter painter;

  const _NativeDiagramCard({required this.title, required this.painter});

  @override
  Widget build(BuildContext context) => Container(
    width: 180,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FBFC),
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 70, child: CustomPaint(painter: painter)),
        const SizedBox(height: 6),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
      ],
    ),
  );
}

class _SeamFinishPainter extends CustomPainter {
  final bool seamless;
  const _SeamFinishPainter({required this.seamless});

  @override
  void paint(Canvas canvas, Size size) {
    final fabric = Paint()..color = const Color(0xFFE9EDF0);
    final dark = Paint()..color = const Color(0xFF263238);
    canvas.drawRect(Offset.zero & size, fabric);
    final y = size.height * .58;
    canvas.drawRect(Rect.fromLTWH(0, y, size.width, size.height - y), dark);
    final seam = Paint()
      ..color = seamless ? const Color(0xFF4C9AA8) : Colors.white
      ..strokeWidth = seamless ? 3 : 1.5;
    if (seamless) {
      canvas.drawLine(
        Offset(size.width * .08, y),
        Offset(size.width * .92, y),
        seam,
      );
    } else {
      for (double x = size.width * .08; x < size.width * .92; x += 7) {
        canvas.drawLine(Offset(x, y - 3), Offset(x + 4, y + 3), seam);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SeamFinishPainter oldDelegate) =>
      oldDelegate.seamless != seamless;
}

class _FabricSwatchPainter extends CustomPainter {
  final bool light;
  const _FabricSwatchPainter({required this.light});

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()
      ..color = light ? const Color(0xFFE9EEF0) : const Color(0xFFD6DADB);
    canvas.drawRect(Offset.zero & size, base);
    final dot = Paint()
      ..color = light ? const Color(0xFFB9C5C8) : const Color(0xFF9BA7AA);
    for (double y = 6; y < size.height; y += 8) {
      for (double x = 5; x < size.width; x += 9) {
        canvas.drawCircle(
          Offset(x + ((y / 8).round() % 2) * 3, y),
          light ? 1.3 : .8,
          dot,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FabricSwatchPainter oldDelegate) =>
      oldDelegate.light != light;
}

class _SleevelessColorChangePainter extends CustomPainter {
  final bool roundTee;
  const _SleevelessColorChangePainter({required this.roundTee});

  @override
  void paint(Canvas canvas, Size size) {
    final left = Rect.fromLTWH(8, 22, size.width * .32, size.height * .62);
    final right = Rect.fromLTWH(
      size.width * .60,
      22,
      size.width * .32,
      size.height * .62,
    );
    _drawGarment(canvas, left, const Color(0xFF171717), Colors.white);
    _drawGarment(
      canvas,
      right,
      const Color(0xFFDA762A),
      const Color(0xFFC4AA30),
    );
    final arrow = Paint()
      ..color = const Color(0xFF4C9AA8)
      ..strokeWidth = 3;
    canvas.drawLine(
      Offset(size.width * .43, size.height * .51),
      Offset(size.width * .57, size.height * .51),
      arrow,
    );
    canvas.drawLine(
      Offset(size.width * .53, size.height * .45),
      Offset(size.width * .57, size.height * .51),
      arrow,
    );
    canvas.drawLine(
      Offset(size.width * .53, size.height * .57),
      Offset(size.width * .57, size.height * .51),
      arrow,
    );
  }

  void _drawGarment(Canvas canvas, Rect rect, Color body, Color logo) {
    final fill = Paint()..color = body;
    final outline = Paint()
      ..color = const Color(0xFF263238)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final sleeve = roundTee ? rect.width * .18 : 0;
    final path = Path()
      ..moveTo(rect.left + rect.width * .28 - sleeve, rect.top + sleeve * .35)
      ..lineTo(
        rect.left + rect.width * .20 - sleeve,
        rect.top + rect.height * .18,
      )
      ..lineTo(rect.left + rect.width * .42, rect.top + rect.height * .08)
      ..lineTo(rect.left + rect.width * .58, rect.top + rect.height * .08)
      ..lineTo(
        rect.left + rect.width * .80 + sleeve,
        rect.top + rect.height * .18,
      )
      ..lineTo(rect.left + rect.width * .72 + sleeve, rect.top + sleeve * .35)
      ..lineTo(rect.right, rect.top + rect.height * .23)
      ..lineTo(rect.right - rect.width * .08, rect.bottom)
      ..lineTo(rect.left + rect.width * .08, rect.bottom)
      ..lineTo(rect.left, rect.top + rect.height * .23)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, outline);
    final mark = Paint()
      ..color = logo
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(rect.center.dx - 8, rect.top + rect.height * .34),
      Offset(rect.center.dx + 8, rect.top + rect.height * .34),
      mark,
    );
  }

  @override
  bool shouldRepaint(covariant _SleevelessColorChangePainter oldDelegate) =>
      oldDelegate.roundTee != roundTee;
}

class _SleevelessMeasurementPainter extends CustomPainter {
  final bool roundTee;
  const _SleevelessMeasurementPainter({required this.roundTee});

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..color = const Color(0xFF455A64)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final measure = Paint()
      ..color = const Color(0xFF4C9AA8)
      ..strokeWidth = 1.2;
    final rect = Rect.fromLTWH(28, 20, size.width * .28, size.height * .72);
    final sleeve = roundTee ? rect.width * .18 : 0;
    final path = Path()
      ..moveTo(rect.left + rect.width * .25, rect.top)
      ..lineTo(rect.left + rect.width * .75, rect.top)
      ..lineTo(rect.right + sleeve, rect.top + rect.height * .2)
      ..lineTo(rect.right, rect.top + rect.height * .2)
      ..lineTo(rect.right - 5, rect.bottom)
      ..lineTo(rect.left + 5, rect.bottom)
      ..lineTo(rect.left, rect.top + rect.height * .2)
      ..close();
    canvas.drawPath(path, outline);
    canvas.drawLine(
      Offset(rect.left, rect.top + rect.height * .35),
      Offset(rect.right, rect.top + rect.height * .35),
      measure,
    );
    canvas.drawLine(
      Offset(rect.left, rect.top + rect.height * .55),
      Offset(rect.right, rect.top + rect.height * .55),
      measure,
    );
    canvas.drawLine(
      Offset(rect.left, rect.bottom),
      Offset(rect.right, rect.bottom),
      measure,
    );
    final labels = ['가슴둘레', '허리둘레', '엉덩이둘레'];
    for (var i = 0; i < labels.length; i++) {
      final y = 46.0 + i * 38;
      canvas.drawLine(
        Offset(size.width * .52, y),
        Offset(size.width * .76, y),
        measure,
      );
      _drawText(canvas, labels[i], Offset(size.width * .78, y - 7));
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 10, color: Color(0xFF455A64)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _SleevelessMeasurementPainter oldDelegate) =>
      oldDelegate.roundTee != roundTee;
}
