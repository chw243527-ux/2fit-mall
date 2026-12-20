import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../services/order_excel_service.dart';
import '../utils/theme.dart';

class GroupOrderFilePreviewScreen extends StatelessWidget {
  final String orderNumber;
  final String productName;
  final String productCategory;
  final String teamName;
  final String managerName;
  final String phone;
  final String email;
  final String color;
  final String bottomLength;
  final String fabricType;
  final String fabricWeight;
  final String memo;
  final List<Map<String, dynamic>> members;
  final List<String> designUrls;
  final int unitPrice;
  final int optionExtra;

  const GroupOrderFilePreviewScreen({
    super.key,
    required this.orderNumber,
    required this.productName,
    required this.productCategory,
    required this.teamName,
    required this.managerName,
    required this.phone,
    required this.email,
    required this.color,
    required this.bottomLength,
    required this.fabricType,
    required this.fabricWeight,
    required this.memo,
    required this.members,
    required this.designUrls,
    required this.unitPrice,
    required this.optionExtra,
  });

  Future<Uint8List> _buildPdf(PdfPageFormat format) {
    return OrderExcelService.generateInquiryPdf(
      orderNumber: orderNumber,
      productName: productName,
      productCategory: productCategory,
      teamName: teamName,
      managerName: managerName,
      phone: phone,
      email: email,
      color: color,
      bottomLength: bottomLength,
      fabricType: fabricType,
      fabricWeight: fabricWeight,
      memo: memo,
      members: members,
      unitPrice: unitPrice,
      optionExtra: optionExtra,
      shippingFee: 0,
      discountAmount: 0,
      designUrls: designUrls,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('주문서 파일 미리보기'),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'PDF 출력'),
              Tab(text: '엑셀 레이아웃'),
            ],
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
          ),
        ),
        body: TabBarView(
          children: [
            PdfPreview(
              build: _buildPdf,
              canChangePageFormat: false,
              canChangeOrientation: false,
              allowPrinting: false,
              allowSharing: false,
              maxPageWidth: 860,
              padding: const EdgeInsets.all(12),
              pdfPreviewPageDecoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
            ),
            _ExcelLayoutPreview(
              orderNumber: orderNumber,
              productName: productName,
              productCategory: productCategory,
              teamName: teamName,
              managerName: managerName,
              phone: phone,
              email: email,
              color: color,
              bottomLength: bottomLength,
              fabricType: fabricType,
              fabricWeight: fabricWeight,
              memo: memo,
              memberCount: members.length,
              unitPrice: unitPrice,
              optionExtra: optionExtra,
              designCount: designUrls.length,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExcelLayoutPreview extends StatelessWidget {
  final String orderNumber;
  final String productName;
  final String productCategory;
  final String teamName;
  final String managerName;
  final String phone;
  final String email;
  final String color;
  final String bottomLength;
  final String fabricType;
  final String fabricWeight;
  final String memo;
  final int memberCount;
  final int unitPrice;
  final int optionExtra;
  final int designCount;

  const _ExcelLayoutPreview({
    required this.orderNumber,
    required this.productName,
    required this.productCategory,
    required this.teamName,
    required this.managerName,
    required this.phone,
    required this.email,
    required this.color,
    required this.bottomLength,
    required this.fabricType,
    required this.fabricWeight,
    required this.memo,
    required this.memberCount,
    required this.unitPrice,
    required this.optionExtra,
    required this.designCount,
  });

  String _won(int value) {
    final raw = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && (raw.length - i) % 3 == 0) buffer.write(',');
      buffer.write(raw[i]);
    }
    return '$buffer원';
  }

  @override
  Widget build(BuildContext context) {
    final quantity = memberCount;
    final extraTotal = optionExtra * quantity;
    final subtotal = unitPrice * quantity + extraTotal;
    return Container(
      color: const Color(0xFFF1F3F6),
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Center(
          child: Container(
            width: 780,
            color: Colors.white,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'NEXTR 단체주문 주문서',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text('엑셀 주문정보 시트 레이아웃 미리보기'),
                const SizedBox(height: 16),
                _section('주문 정보', [
                  _row('주문번호', orderNumber),
                  _row('상품명', productName),
                  _row('카테고리', productCategory),
                  _row('팀명', teamName),
                  _row('담당자', managerName),
                  _row('연락처', phone),
                  _row('이메일', email),
                ]),
                _section('상품 옵션', [
                  _row('색상', color.isEmpty ? '미표시' : color),
                  _row('하의 길이', bottomLength.isEmpty ? '-' : bottomLength),
                  _row('원단', fabricType),
                  _row('원단 중량', fabricWeight),
                ]),
                _section('금액 정보', [
                  _row('기본 단가', '${_won(unitPrice)} × $quantity명'),
                  _row(
                    '추가요금',
                    '${_won(optionExtra)} × $quantity명 = ${_won(extraTotal)}',
                  ),
                  _row('상품 합계', _won(subtotal), strong: true),
                  _row('할인금액', '0원'),
                  _row('배송비', '0원'),
                  _row('총 결제금액', _won(subtotal), strong: true),
                ]),
                _section('팀원별 사이즈', [
                  _row('입력 인원', '$memberCount명'),
                  _row('열 구성', '번호 · 이름 · 성별 · 상의/하의 사이즈 · 키 · 몸무게 · 허리 · 허벅지'),
                ]),
                _section('디자인 참고 전달 안내', [
                  _row('이미지', '앞면·뒷면 모두 첨부 ($designCount장)'),
                  _row('색상코드', '원하는 색상은 참고 이미지에 #RRGGBB 표시 후 카카오채널 발송'),
                  _row('저작권 안내', '참고 이미지의 색상·디자인과 완전히 동일하게 제작할 수 없음'),
                ]),
                _section('메모', [_row('디자인 요구사항', memo.isEmpty ? '-' : memo)]),
                const SizedBox(height: 8),
                const Text(
                  '실제 엑셀 파일에서는 주문정보 시트와 팀원별사이즈명단 시트로 나뉘어 저장됩니다.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        color: Colors.white,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            color: const Color(0xFFF0F2F6),
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool strong = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border, width: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: strong ? FontWeight.w900 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
