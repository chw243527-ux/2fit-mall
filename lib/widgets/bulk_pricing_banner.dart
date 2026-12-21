import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../utils/theme.dart';

/// 고객용 카탈로그에서 표시할 단체 수량 가격 카테고리입니다.
enum BulkPricingCategory { singletSleeveless, roundTee }

BulkPricingCategory? bulkPricingCategoryForLabel(String value) {
  final label = value.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (label.contains('싱글렛') ||
      label.contains('나시') ||
      label.contains('슬리브리스') ||
      label.contains('singlet') ||
      label.contains('sleeveless')) {
    return BulkPricingCategory.singletSleeveless;
  }
  if (label.contains('라운드티') ||
      label.contains('라운드넥') ||
      label.contains('라운드t') ||
      label.contains('roundtee') ||
      label.contains('roundneck') ||
      label.contains('roundt-shirt') ||
      label.contains('roundtshirt') ||
      label.contains('roundneckt-shirt') ||
      label.contains('roundnecktshirt')) {
    return BulkPricingCategory.roundTee;
  }
  return null;
}

BulkPricingCategory? bulkPricingCategoryForProduct(ProductModel product) {
  return bulkPricingCategoryForLabel(
    '${product.name} ${product.category} ${product.middleCategory} ${product.subCategory}',
  );
}

/// 상품 카탈로그와 상세페이지에서 공통으로 사용하는 수량별 가격 안내입니다.
class BulkPricingBanner extends StatelessWidget {
  final bool showSingletSleeveless;
  final bool showRoundTee;
  final bool showPreparing;
  final bool compact;

  const BulkPricingBanner({
    super.key,
    this.showSingletSleeveless = false,
    this.showRoundTee = false,
    this.showPreparing = false,
    this.compact = false,
  });

  bool get _hasPricing =>
      showSingletSleeveless || showRoundTee || showPreparing;

  @override
  Widget build(BuildContext context) {
    if (!_hasPricing) return const SizedBox.shrink();
    final cards = <Widget>[];
    if (showSingletSleeveless) {
      cards.add(
        const _PricingCard(
          title: '싱글렛 / 나시(슬리브리스)',
          rows: [
            ('5장 이상', '42,000원'),
            ('10장 이상', '40,000원'),
            ('20장 이상', '38,000원'),
          ],
          accent: Color(0xFF397F8D),
        ),
      );
    }
    if (showRoundTee) {
      cards.add(
        const _PricingCard(
          title: '라운드티',
          rows: [('5장', '27,000원'), ('10장', '25,000원'), ('20장', '22,000원')],
          accent: AppColors.primary,
        ),
      );
    }
    if (showPreparing) {
      cards.add(
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 14 : 18,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: const Border(
              left: BorderSide(color: AppColors.textHint, width: 4),
            ),
          ),
          child: Text(
            '제품 준비중입니다.',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 12 : 18),
      padding: EdgeInsets.all(compact ? 12 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F8F8),
        borderRadius: BorderRadius.circular(compact ? 10 : 14),
        border: Border.all(color: const Color(0xFFDCE8E8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            showPreparing && !showSingletSleeveless && !showRoundTee
                ? '상품 안내'
                : '수량별 단체 가격',
            style: TextStyle(
              color: AppColors.primary,
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            showPreparing && !showSingletSleeveless && !showRoundTee
                ? '가격 안내를 준비하고 있습니다.'
                : '5장 이상 주문 시 적용되는 장당 금액입니다.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: compact ? 10 : 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final horizontal =
                  cards.length == 2 && constraints.maxWidth >= 560;
              if (horizontal) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 10),
                    Expanded(child: cards[1]),
                  ],
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    cards[i],
                    if (i < cards.length - 1) const SizedBox(height: 10),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PricingCard extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final Color accent;

  const _PricingCard({
    required this.title,
    required this.rows,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border(left: BorderSide(color: accent, width: 4)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const Text(
                '장당',
                style: TextStyle(
                  color: AppColors.textHint,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.$1,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    row.$2,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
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
