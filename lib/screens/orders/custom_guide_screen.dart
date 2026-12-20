import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../utils/navigation_helper.dart';
import '../../utils/theme.dart';
import 'group_order_only_screen.dart';

class CustomGuideScreen extends StatelessWidget {
  final bool showDesignGallery;

  const CustomGuideScreen({super.key, this.showDesignGallery = false});

  @override
  Widget build(BuildContext context) {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(showDesignGallery ? 'OUR TEAMS' : '단체주문하기'),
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
              if (!showDesignGallery) ...[
                _sectionTitle('단체주문하기', '상품을 선택하고 카테고리별 주문서를 작성하는 방법'),
                const SizedBox(height: 12),
                _step(
                  1,
                  '단체주문 상품 선택',
                  '등록된 단체주문 상품을 선택합니다. 단체 주문은 최소 5장부터 가능합니다. 싱글렛·라운드티는 판매자 상담 후 결제하고, 그 외 카테고리는 쇼핑몰에서 주문서 작성 후 바로 결제합니다.',
                ),
                _step(
                  2,
                  '단체주문서 작성',
                  '등록 상품은 상품을 선택한 뒤, 등록되지 않은 상품은 사이드바의 단체주문하기에서 작성합니다. 최소 5장 이상 수량을 선택한 후 팀명, 담당자 이름·연락처, 상품별 수량, 색상·색상코드, 사이즈별 수량, 성별, 사이즈표 외 사이즈, 키·몸무게, 로고·디자인 요구사항, 배송지와 기타 요청사항을 입력합니다.',
                ),
                _step(
                  3,
                  '카테고리별 주문 진행',
                  '싱글렛·라운드티는 주문서 작성 후 파일을 다운로드해 카카오채널로 전달합니다. 그 외 카테고리는 쇼핑몰에서 주문서를 작성한 뒤 바로 결제합니다.',
                ),
                _step(
                  4,
                  '싱글렛·라운드티 주문서 전달',
                  '주문서를 주문날짜와 팀명 기준의 파일명으로 저장한 후, 필요한 로고·디자인 파일과 함께 카카오채널로 전송합니다. 판매자가 주문 내용과 금액을 확인합니다.',
                ),
                _step(
                  5,
                  '상담완료 및 결제',
                  '싱글렛·라운드티는 관리자가 상담 완료로 변경하면 결제 링크가 생성됩니다. 구매자는 카카오채널로 받은 링크 또는 마이페이지의 카드 결제하기 버튼으로 토스 결제를 진행합니다. 연락처가 회원 정보와 일치하면 결제 전 주문이 마이페이지에 표시됩니다.',
                ),
                _step(
                  6,
                  '결제 확인 및 디자인 수정중',
                  '결제가 완료되면 결제 상태는 결제 완료로 기록됩니다. 싱글렛·라운드티는 관리자가 결제를 확인한 후 주문 상태와 상담 상태를 디자인 수정 중으로 직접 변경합니다. 이때부터 디자인 검토가 시작되어 주문 취소가 불가합니다.',
                ),
                _step(
                  7,
                  '디자인 검토 및 수정',
                  '마이페이지에서 디자인 수정을 누르면 카카오채널로 연결됩니다. 카카오채널에서 수정 요청 내용을 전달해 주세요. 디자인 수정은 최대 2회까지 가능하며, 최종 디자인이 확정되면 제작을 시작합니다.',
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
                const SizedBox(height: 14),
                _registeredDesignOrderCard(context),
                const SizedBox(height: 20),
                _groupOrderButton(context),
              ] else ...[
                _sectionTitle('OUR TEAMS', '우리 쇼핑몰에서 구매한 팀들의 실제 착용 사진'),
                const SizedBox(height: 12),
                const Text(
                  'NEXTR와 함께한 팀들의 사진을 소개합니다. 단체주문 상담은 상품 상세페이지의 판매자에게 문의하기를 이용해 주세요.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                _teamGallery(),
              ],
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

  Widget _registeredDesignOrderCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '등록된 디자인으로 주문하고 싶다면',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 7),
          const Text(
            '등록 상품을 선택해도 일반 단체주문과 동일한 카테고리별 주문서를 작성합니다. 싱글렛·라운드티는 파일을 다운로드하고, 그 외 상품은 쇼핑몰에서 바로 결제합니다.',
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const GroupOrderOnlyScreen()),
              ),
              icon: const Icon(Icons.checkroom_rounded, size: 17),
              label: const Text('등록 디자인 단체주문 상품 보기'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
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

  Widget _teamGallery() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('team_gallery').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('팀 사진을 불러오지 못했습니다.');
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final docs = [...snapshot.data!.docs]
          ..sort(
            (a, b) => (b.data()['sortOrder'] as num? ?? 0).compareTo(
              a.data()['sortOrder'] as num? ?? 0,
            ),
          );
        if (docs.isEmpty) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text(
              '등록된 구매 팀 사진을 준비 중입니다.\n우리 팀 사진 등록은 쇼핑몰 내부 상담을 통해 문의해 주세요.',
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: AppColors.textSecondary,
              ),
            ),
          );
        }
        return Column(children: docs.map(_teamGalleryCard).toList());
      },
    );
  }

  Widget _teamGalleryCard(DocumentSnapshot<Map<String, dynamic>> doc) {
    final item = doc.data() ?? const <String, dynamic>{};
    final imageUrl = item['imageUrl']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Image.network(
            imageUrl,
            width: double.infinity,
            height: 190,
            fit: BoxFit.cover,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title']?.toString() ?? 'NEXTR 구매 팀',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item['caption']?.toString() ?? 'NEXTR와 함께한 팀의 실제 착용 사진입니다.',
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
}
