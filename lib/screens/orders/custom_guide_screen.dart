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
                _sectionTitle('단체주문하기', '상품을 선택하고 내 디자인을 미리 확인한 뒤 상담하는 방법'),
                const SizedBox(height: 12),
                _step(
                  1,
                  '단체주문 상품 선택',
                  '싱글렛·타이즈·라운드티·슬리브리스·나시·바람막이 중 원하는 상품을 선택합니다. 상품 상세에서 구매자 디자인 스튜디오를 엽니다.',
                ),
                _step(
                  2,
                  '카카오채널·전화 상담',
                  '앞면·뒷면 PNG/JPG/JPEG/WEBP 파일을 첨부하고 의류 색상·HEX 색상코드·팀명·문구를 미리 확인합니다. 수량·옵션은 상담 후 확정합니다.',
                ),
                _step(
                  3,
                  '팀·구성원 정보 전달',
                  '카카오채널 연결 후 팀명, 담당자 연락처, 구성원별 사이즈와 수량을 전달합니다. 기본 사이즈가 없으면 키·몸무게와 조절할 기장(cm)도 함께 전달합니다.',
                ),
                _step(
                  4,
                  '디자인·사이즈 상담',
                  '미리보기에서 디자인 파일을 공유하거나 상담 문구를 복사해 카카오채널로 전달합니다. 디자인 수정은 최대 2회까지 가능합니다.',
                ),
                _step(
                  5,
                  '최종 제작 내용 확인 후 결제',
                  '상담이 끝나면 디자인, 색상, 사이즈, 기장, 수량, 제작 일정과 금액을 최종 확인한 뒤 결제를 진행합니다.',
                ),
                _step(
                  6,
                  '디자인 수정 정책',
                  '디자인 수정은 2회까지 가능합니다. 디자인 수정이 시작되면 주문을 취소할 수 없습니다.',
                ),
                _step(
                  7,
                  '제작·검수',
                  '최종 제작 내용이 확정되면 제작을 시작하고, 제작 완료 후 수량·사이즈·디자인·봉제 상태를 검수합니다.',
                ),
                _step(
                  8,
                  '배송·수령 확인',
                  '검수와 포장이 완료되면 배송하며, 상품 수령 후 수량·사이즈·디자인을 확인해 주세요.',
                ),
                _step(
                  9,
                  '문의 및 변경 요청',
                  '상담 중 추가 요청이나 변경사항은 카카오채널 또는 전화로 전달해 주세요. 최종 제작 내용 확인 전까지 세부 제작 상담이 가능합니다.',
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 0),
                  child: Text(
                    '※ 쇼핑몰에서 주문 수량·옵션 선택과 주문서 미리보기·다운로드를 진행하지 않습니다. 상담 완료 후 최종 제작 내용을 확인하고 결제합니다. 디자인 수정은 2회까지 가능하며, 수정 시작 후 취소할 수 없습니다.',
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
            '등록된 디자인 또는 내 파일로 미리보고 싶다면',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 7),
          const Text(
            '단체주문 상품 상세에서 등록 디자인을 확인하거나 구매자가 직접 앞면·뒷면 디자인 파일을 첨부해 미리볼 수 있습니다. 상담 후 최종 제작 내용을 확인하고 결제합니다.',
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
              label: const Text('단체주문 상품에서 디자인 미리보기'),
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
            '상품 선택 → 카카오채널·전화 상담 → 팀·구성원 정보 전달 → 디자인·사이즈·기장·색상 확인 → 최종 제작 내용 확인 → 결제 → 디자인 수정 최대 2회 → 제작·검수 → 배송·수령 확인',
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
