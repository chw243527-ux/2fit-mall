import 'package:material_ui/material_ui.dart';
import 'net_image.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../providers/providers.dart';
import '../screens/products/product_detail_screen.dart';

import '../utils/theme.dart';
import '../utils/constants.dart';
// ignore: unused_import
import '../utils/app_localizations.dart';

/// 모든 상품 카드가 공유하는 이미지 종횡비입니다.
/// 가로 4 : 세로 5로 홈의 기성품·단체주문·신상품 영역을 통일합니다.
const double kProductCardImageAspectRatio = 4 / 5;

/// 공유 상품 카드 — 홈화면 단체주문 카드와 동일한 스타일
/// · 이미지 4:5 비율 / BoxFit.cover (이미지 꽉 채움)
/// · 좌상단: NEW / SALE / GROUP 배지
/// · 우상단: 할인율 배지 (있을 때만)
/// · 하단: [단체주문 상품 뱃지] → 상품명 → 가격
class ProductCard extends StatelessWidget {
  final ProductModel product;

  /// true = 카드 너비가 외부(ListView)에서 결정됨 (가로 스크롤용)
  /// false = GridView 셀 크기에 맞게 채움 (기본)
  final bool isHorizontal;

  /// false로 넘기면 _buildInfo()의 "단체주문 상품" 텍스트 배지를 숨김
  /// (홈화면 단체주문 상품 섹션 카드에서 중복 표시 방지)
  final bool showGroupBadge;

  /// 화면별 이동이 필요할 때 사용합니다. 없으면 일반 상품 상세로 이동합니다.
  final VoidCallback? onTap;

  /// 단체주문 상품 목록에서 진입한 상세 화면인지 여부입니다.
  /// 이 경우 상품의 일반 장바구니·구매하기 대신 단체주문하기를 표시합니다.
  final bool groupOrderContext;

  const ProductCard({
    super.key,
    required this.product,
    this.isHorizontal = false,
    this.showGroupBadge = true,
    this.onTap,
    this.groupOrderContext = false,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: GestureDetector(
        onTap:
            onTap ??
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ProductDetailScreen(
                  product: product,
                  groupOrderContext: groupOrderContext,
                ),
              ),
            ),
        child: Material(
          // Material.clipBehavior 는 Flutter에서 clip을 100% 보장
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(0),
          clipBehavior: Clip.none,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [_buildImage(context), _buildInfo(context)],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 이미지 영역 ──────────────────────────────────────────
  Widget _buildImage(BuildContext context) {
    final discount =
        product.originalPrice != null && product.originalPrice! > product.price
        ? ((1 - product.price / product.originalPrice!) * 100).round()
        : 0;

    // 배지 색상 결정
    Color badgeBg;
    String badgeText;
    if (product.isGroupOnly) {
      badgeBg = AppColors.textPrimary;
      badgeText = 'GROUP';
    } else if (product.isNewActive) {
      badgeBg = AppColors.textPrimary;
      badgeText = 'NEW';
    } else if (product.isSale && discount > 0) {
      badgeBg = AppColors.textPrimary;
      badgeText = 'SALE';
    } else {
      badgeBg = Colors.transparent;
      badgeText = '';
    }

    return AspectRatio(
      aspectRatio: kProductCardImageAspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ── 상품 이미지 영역만 얇은 박스로 표시 ──
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF0F0EC),
                border: Border.all(color: AppColors.border, width: 0.8),
                borderRadius: BorderRadius.circular(2),
              ),
              clipBehavior: Clip.antiAlias,
              child: product.images.isNotEmpty
                  ? NetImage(
                      product.images.first,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                    )
                  : _placeholder(),
            ),
          ),

          // ── 좌상단 배지 (GROUP / NEW / SALE) ──
          if (badgeText.isNotEmpty)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  badgeText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),

          // ── 우상단 할인율 ──
          if (discount > 0)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '-$discount%',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),

          // ── 무료배송 (우하단) ──
          if (product.isFreeShipping)
            Positioned(
              bottom: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: const BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.only(topLeft: Radius.circular(6)),
                ),
                child: const Text(
                  'FREE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 7,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),

          // ── 품절 오버레이 ──
          if (product.isSoldOut)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                ),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'SOLD OUT',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _placeholder() {
    return const Center(
      child: Icon(
        Icons.image_not_supported_rounded,
        color: AppColors.textSecondary,
        size: 28,
      ),
    );
  }

  // ── 상품 정보 영역 ──────────────────────────────────────
  Widget _buildInfo(BuildContext context) {
    final lang = context.watch<LanguageProvider>().language;
    final loc = context.watch<LanguageProvider>().loc;

    final hasDiscount =
        product.originalPrice != null && product.originalPrice! > product.price;
    final discount = hasDiscount
        ? ((1 - product.price / product.originalPrice!) * 100).round()
        : 0;

    final hasGroupOrder = product.isGroupOnly || product.isGroup;

    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── 단체주문 상품 / 기성품 뱃지 (showGroupBadge=false 이면 숨김) ──
          if ((hasGroupOrder || product.isReadyMade) && showGroupBadge) ...[
            Row(
              children: [
                if (hasGroupOrder)
                  Container(
                    margin: const EdgeInsets.only(right: 3, bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      product.isGroupOnly
                          ? context.loc.t('단체주문_상품', '단체주문 상품')
                          : context.loc.t('단체주문', '단체주문'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                if (product.isReadyMade)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      context.loc.t('기성품', '기성품'),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 8,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
              ],
            ),
          ],

          // ── 상품명: 모바일에서도 2줄 안에 정돈하고 가격 영역과 겹치지 않게 함 ──
          SizedBox(
            height: 11 * 1.35 * 2 + 4,
            child: Text(
              // Firestore 번역 데이터 우선, 없으면 loc.t()로 런타임 번역 등록
              product.localizedName(lang) != product.name
                  ? product.localizedName(lang)
                  : loc.t('product_name_${product.id}', product.name),
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
                letterSpacing: -0.25,
                height: 1.35,
              ),
            ),
          ),

          // ── 등록 색상 요약 ──
          if (product.colors.isNotEmpty) ...[
            _buildColorSummary(),
            const SizedBox(height: 5),
          ],

          // ── 가격 ──
          if (hasDiscount) ...[
            // 정가 (취소선)
            Text(
              '${_fmt(product.originalPrice!)}${loc.productWonUnit}',
              style: const TextStyle(
                fontSize: 10,
                color: AppColors.textHint,
                decoration: TextDecoration.lineThrough,
                decorationColor: AppColors.textHint,
              ),
            ),
            const SizedBox(height: 1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _fmt(product.price),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(width: 2),
                Text(
                  loc.productWonUnit,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    '$discount%',
                    style: const TextStyle(
                      fontSize: 8,
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            // 정가만
            Text(
              '${_fmt(product.price)}${loc.productWonUnit}',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
          ],

          // ── 별점 ──
          if (product.rating > 0 && product.reviewCount > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(
                  Icons.star_rounded,
                  size: 10,
                  color: Color(0xFFFFB300),
                ),
                const SizedBox(width: 2),
                Text(
                  '${product.rating} (${product.reviewCount})',
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildColorSummary() {
    final visibleColors = product.colors.take(5).toList();
    final extraCount = product.colors.length - visibleColors.length;
    return Semantics(
      label: '등록 색상: ${product.colors.join(', ')}',
      child: Row(
        children: [
          ...visibleColors.map(
            (name) => Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: _colorForName(name),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _isLightColor(name)
                        ? AppColors.border
                        : Colors.transparent,
                    width: 0.8,
                  ),
                ),
              ),
            ),
          ),
          if (extraCount > 0)
            Text(
              '+$extraCount',
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              visibleColors.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _colorForName(String name) {
    final storedHex = product.colorHexes[name];
    if (storedHex != null) return Color(storedHex);
    final normalized = name.trim().toLowerCase();
    Map<String, dynamic>? match;
    for (final entry in AppConstants.twoFitColors) {
      final local = (entry['name'] as String?)?.trim().toLowerCase();
      final english = (entry['nameEn'] as String?)?.trim().toLowerCase();
      if (local == normalized || english == normalized) {
        match = entry;
        break;
      }
    }
    if (match != null && match['hex'] is int) return Color(match['hex'] as int);

    // 기존 데이터의 영문/괄호 표기와 사용자 입력 색상도 최대한 복원합니다.
    final compact = normalized.replaceAll(RegExp(r'[ ()_-]'), '');
    final alias = <String, Color>{
      'black': const Color(0xFF3A3A3A),
      'navy': const Color(0xFF2A3668),
      'white': const Color(0xFFF2F2F2),
      'gray': const Color(0xFF9E9E9E),
      'grey': const Color(0xFF9E9E9E),
      'red': const Color(0xFFE03430),
      'blue': const Color(0xFF3A6ACD),
      'ivory': const Color(0xFFD2CEC3),
    };
    return alias[compact] ?? AppColors.surfaceGray;
  }

  bool _isLightColor(String name) {
    final color = _colorForName(name);
    return color.computeLuminance() > 0.72;
  }

  String _fmt(double price) {
    return price
        .toStringAsFixed(0)
        .replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
  }
}
