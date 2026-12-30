import 'package:flutter/material.dart';

import '../../utils/navigation_helper.dart';
import '../../utils/theme.dart';
import 'group_order_only_screen.dart';

class CustomGuideScreen extends StatelessWidget {
  const CustomGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('단체주문하기'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _hero(context),
              const SizedBox(height: 24),
              _sectionTitle('단체주문하기', '상품을 선택하고 단체주문서를 작성하는 방법'),
              const SizedBox(height: 12),
              _step(
                1,
                '단체주문 상품 선택',
                '등록된 단체주문 상품을 선택합니다. 단체 주문은 최소 5장부터 가능하며 상품 상세의 단체주문하기 버튼을 이용합니다.',
              ),
              _step(
                2,
                '단체주문서 작성',
                '상품 상세에서 단체주문서를 작성합니다. 팀명·문구·수량·사이즈와 필요한 디자인 참고자료를 준비하고, 기본 사이즈가 없으면 키·몸무게와 줄이고 싶은 기장을 함께 전달합니다.',
              ),
              _step(
                3,
                '카테고리별 주문 진행',
                '주문서에 필요한 내용을 입력한 뒤 상담을 진행합니다. 최종 제작 내용과 금액을 확인한 후 결제를 진행합니다.',
              ),
              _step(
                4,
                '싱글렛·라운드티 주문서 전달',
                '카카오채널 상담 시 앞면·뒷면 참고자료, 그림, 원하는 HEX 색상코드, 팀명·문구, 구성원별 사이즈·수량을 함께 전송합니다. 판매자가 주문 내용과 금액을 확인합니다.',
              ),
              _step(
                5,
                '상담완료 및 결제',
                '상담이 완료되면 최종 제작 내용과 금액을 확인하고 결제를 진행합니다. 디자인 수정은 최대 2회까지 가능하며, 디자인 수정이 시작되면 취소할 수 없습니다.',
              ),
              _step(
                6,
                '결제 확인 및 디자인 수정중',
                '결제 후 판매자가 최종 디자인과 수량을 확인하고 제작을 진행합니다. 디자인 검토가 시작되면 주문 취소가 불가합니다.',
              ),
              _step(
                7,
                '디자인 검토 및 수정',
                '카카오채널에서 수정 요청 내용을 전달해 주세요. 디자인 수정은 최대 2회까지 가능하며, 최종 디자인이 확정되면 제작을 시작합니다.',
              ),
              _step(
                8,
                '상품 제작',
                '디자인 확정 후 일반적으로 약 2~3주가 소요됩니다. 원단·색상, 사이즈·수량, 로고·팀명 위치, 인쇄·자수·전사 상태, 봉제와 포장 수량을 확인합니다.',
              ),
              _step(
                9,
                '배송 준비 및 구매확정',
                '제작 완료 후 검수·포장하여 발송합니다. 주문 상태는 제작·준비 중 → 배송 중 → 배송 완료로 변경되며, 운송장 번호가 등록되면 마이페이지에서 배송 조회가 가능합니다. 상품 수령 후 구매 확정을 진행합니다.',
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, 0),
                child: Text(
                  '※ 색상 변경은 무료이며, 심리스 등 별도 유료 옵션만 최종 금액에 반영됩니다. 디자인 수정은 최대 2회까지 가능합니다.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _flowSummaryCard(),
              const SizedBox(height: 14),
              _quantityPolicyCard(),
              const SizedBox(height: 20),
              _groupOrderButton(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Image.asset(
        'assets/images/banner_custom_fit_no_text.webp',
        width: double.infinity,
        height: 210,
        fit: BoxFit.cover,
      ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _quantityPolicyCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.16)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '수량별 제작 범위',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
          ),
          SizedBox(height: 9),
          Text(
            '• 5장 이상: 팀명 또는 로고를 정면·후면에 적용',
            style: TextStyle(fontSize: 12, height: 1.5),
          ),
          Text(
            '• 10장 이상: 팀원 개인 이름·번호 추가 가능',
            style: TextStyle(fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _groupOrderButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const GroupOrderOnlyScreen()),
        ),
        icon: const Icon(Icons.checkroom_rounded, size: 19),
        label: const Text(
          '단체주문하기',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _step(int number, String title, String description) {
    final icon = switch (number) {
      1 => Icons.shopping_cart_outlined,
      2 => Icons.forum_outlined,
      3 => Icons.check_circle_outline_rounded,
      4 => Icons.edit_note_rounded,
      5 => Icons.design_services_outlined,
      6 => Icons.precision_manufacturing_outlined,
      7 => Icons.rate_review_outlined,
      8 => Icons.factory_outlined,
      9 => Icons.local_shipping_outlined,
      _ => Icons.info_outline_rounded,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.primary,
                child: Text(
                  '$number',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Icon(icon, size: 19, color: AppColors.primary),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.45,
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

  Widget _flowSummaryCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '전체 제작 흐름',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: 8),
          Text(
            '상품 선택 → 주문서 작성 → 상담 및 금액 확정 → 결제 → 디자인 수정중 → 디자인 수정 최대 2회 → 디자인 확정 → 제작 2~3주 → 검수 및 발송 → 배송 완료 → 구매확정',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              height: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
