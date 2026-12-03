import 'package:flutter/material.dart';
import '../../widgets/net_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import 'dart:math';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/app_localizations.dart';
import '../../utils/constants.dart';
import '../../widgets/color_picker_widget.dart';
import '../../widgets/pc_layout.dart';
import '../../utils/navigation_helper.dart';
import '../../utils/web_utils.dart'
    if (dart.library.html) '../../utils/web_utils_html.dart';

import '../../utils/theme.dart';
import '../../services/group_order_inquiry_service.dart';
import '../../services/order_excel_service.dart';

// ══════════════════════════════════════════════════════════════
// 단체 커스텀 오더 화면
// - 상품 상세에서 상품을 선택한 후 진입
// - 색상 선택, 하의 길이 선택, 인원별 사이즈 입력 (하의 없을 시 실측)
// ══════════════════════════════════════════════════════════════
class GroupCustomOrderScreen extends StatefulWidget {
  final ProductModel product;
  final bool sellerInquiry;
  final bool includeDesignImages;

  const GroupCustomOrderScreen({
    super.key,
    required this.product,
    this.sellerInquiry = true,
    this.includeDesignImages = true,
  });

  @override
  State<GroupCustomOrderScreen> createState() => _GroupCustomOrderScreenState();
}

class _GroupCustomOrderScreenState extends State<GroupCustomOrderScreen> {
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;
  // ── 색상 ──
  String?
  _selectedColor; //// 색상 이름 (예: context.loc.t('k_블랙', 'K (블랙)') 또는 context.loc.t('커스텀_ff3366', '커스텀 (#FF3366)'))
  Color? _selectedColorValue; // 실제 Color 값

  // ── 하의 길이 ──
  String? _selectedBottomLength;

  // ── 인원 목록 ──
  final List<_PersonEntry> _persons = [];

  // ── 팀 정보 ──
  late final String _orderNumber;
  final _teamNameCtrl = TextEditingController();
  final _managerNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _memoCtrl = TextEditingController();

  // ── 원단/무게 ──
  String _fabricType = AppConstants.fabricTypes.first;
  String _fabricWeight = AppConstants.defaultFabricWeight;

  // 스크롤
  final _scrollCtrl = ScrollController();
  bool _isSubmitting = false;

  // 하의 길이 필요 여부
  bool get _needsBottomLength {
    final p = widget.product;
    return p.category == context.loc.t('하의', '하의') ||
        p.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
        p.name.contains(context.loc.t('타이즈', '타이즈')) ||
        p.subCategory.contains(context.loc.t('세트', '세트')) ||
        p.category == context.loc.t('세트', '세트');
  }

  bool get _isBottomProduct {
    final p = widget.product;
    return p.category == context.loc.t('하의', '하의') ||
        p.subCategory.contains(context.loc.t('타이즈', '타이즈')) ||
        p.name.contains(context.loc.t('타이즈', '타이즈'));
  }

  bool get _isSingletProduct {
    final label =
        '${widget.product.name} ${widget.product.category} '
                '${widget.product.middleCategory} ${widget.product.subCategory}'
            .toLowerCase()
            .replaceAll(' ', '');
    return label.contains('싱글렛') || label.contains('singlet');
  }

  /// 단체주문서에서 색상 선택을 노출하는 상품은 타이즈 2.5부·5부로
  /// 제한합니다. 싱글렛·라운드티를 포함한 그 외 상품에는 색상 입력을
  /// 표시하거나 주문 데이터에 저장하지 않습니다.
  bool get _showsColorSelection {
    final label =
        '${widget.product.name} ${widget.product.category} '
                '${widget.product.middleCategory} ${widget.product.subCategory}'
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), '');
    final isTights = label.contains('타이즈') || label.contains('tights');
    final isTwoPointFiveBu = label.contains('2.5부') || label.contains('2_5부');
    final isFiveBu = label.contains('5부');
    return isTights && (isTwoPointFiveBu || isFiveBu);
  }

  bool get _isSeamless => _fabricType == '심리스 (무봉제)';

  double get _fabricExtra => _isSeamless
      ? (_isSingletProduct
                ? 6000
                : (AppConstants.fabricTypePrices[_fabricType] ?? 0))
            .toDouble()
      : 0.0;

  @override
  void initState() {
    super.initState();
    _orderNumber = _createOrderNumber();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 언어 변경 시 번역 트리거
      context.read<LanguageProvider>().triggerTranslation();
    });
    // 팔레트의 첫 번째 색상(K 블랙)으로 기본값 설정
    if (_showsColorSelection) {
      final first = AppColorPalette.registeredColors.first;
      _selectedColor = first['name'] as String;
      _selectedColorValue = Color(first['hex'] as int);
    }
    if (_needsBottomLength) {
      _selectedBottomLength = AppConstants.bottomLengths.first['label'];
    }
    for (var i = 0; i < AppConstants.groupMinimumQuantity; i++) {
      _addPerson();
    }
  }

  String _createOrderNumber() {
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    final suffix = List.generate(
      6,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    return 'GO-$date-$suffix';
  }

  @override
  void dispose() {
    for (final p in _persons) {
      p.dispose();
    }
    _teamNameCtrl.dispose();
    _managerNameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _memoCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _addPerson() {
    setState(() {
      _persons.add(_PersonEntry(index: _persons.length + 1));
    });
  }

  void _removePerson(int idx) {
    if (_persons.length <= AppConstants.groupMinimumQuantity) return;
    setState(() {
      _persons[idx].dispose();
      _persons.removeAt(idx);
      for (int i = 0; i < _persons.length; i++) {
        _persons[i].index = i + 1;
      }
    });
  }

  // ── 유효성 검사 ──
  bool _validate() {
    if (_persons.length < AppConstants.groupMinimumQuantity) {
      _showSnack('단체주문은 5장 이상부터 가능합니다.');
      return false;
    }
    if (_showsColorSelection && _selectedColor == null) {
      _showSnack(loc.selectColorHint);
      return false;
    }
    if (_needsBottomLength && _selectedBottomLength == null) {
      _showSnack(loc.bottomLengthSelectHint);
      return false;
    }
    if (_teamNameCtrl.text.trim().isEmpty) {
      _showSnack(loc.teamNameRequired);
      return false;
    }
    if (_phoneCtrl.text.trim().isEmpty) {
      _showSnack(loc.phoneRequired);
      return false;
    }
    // 10명 이상이면 이름 필수
    if (_persons.length >= 10) {
      final unnamed = _persons
          .where((p) => p.nameCtrl.text.trim().isEmpty)
          .toList();
      if (unnamed.isNotEmpty) {
        _showSnack(loc.customTenPersonNameRequiredSnackFull(unnamed.length));
        return false;
      }
    }
    return true;
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.primary),
    );
  }

  Future<void> _submit() async {
    if (!_validate() || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final members = _persons
          .map(
            (p) => {
              'index': p.index,
              'name': p.nameCtrl.text.trim(),
              'gender': p.gender,
              'topSize': p.topSizeCtrl.text.trim(),
              'bottomSize': p.bottomSizeCtrl.text.trim(),
              'heightCm': p.heightCtrl.text.trim(),
              'weightKg': p.weightCtrl.text.trim(),
              'waistCm': p.waistCtrl.text.trim(),
              'thighCm': p.thighCtrl.text.trim(),
            },
          )
          .toList();
      final colorHex = !_showsColorSelection || _selectedColorValue == null
          ? null
          : _colorToHex(_selectedColorValue!);
      // 단체주문은 어떤 색상을 선택해도 색상 변경 추가금이 없습니다.
      const colorExtra = 0.0;
      final fabricExtra = _fabricExtra;
      final options = {
        'colorName': _showsColorSelection ? _selectedColor : null,
        'colorHex': colorHex,
        'bottomLength': _selectedBottomLength,
        'fabricType': _fabricType,
        'fabricWeight': _fabricWeight,
        'fabricExtra': fabricExtra,
        'seamless': _isSeamless,
      };

      if (!widget.sellerInquiry) {
        final customOptions = <String, dynamic>{
          'orderType': 'group',
          'teamName': _teamNameCtrl.text.trim(),
          'manager': _managerNameCtrl.text.trim(),
          'managerName': _managerNameCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'email': _emailCtrl.text.trim(),
          'persons': members,
          'members': members,
          'totalCount': _persons.length,
          'fabricType': _fabricType,
          'fabric': _fabricType,
          'fabricWeight': _fabricWeight,
          'fabricExtra': fabricExtra,
          'seamless': _isSeamless,
          'mainColor': _showsColorSelection ? _selectedColor : null,
          'colorHex': colorHex,
          'options': options,
          'bottomLength': _selectedBottomLength,
          'memo': _memoCtrl.text.trim(),
          'productCategory': widget.product.category,
          'middleCategory': widget.product.middleCategory,
          'subCategory': widget.product.subCategory,
          'designImages': widget.includeDesignImages
              ? widget.product.sectionImages['design'] ?? []
              : [],
        };
        context.read<CartProvider>().addItem(
          widget.product,
          '단체주문',
          _showsColorSelection ? (_selectedColor ?? '') : '',
          quantity: _persons.length,
          extraPrice: colorExtra + fabricExtra,
          customOptions: customOptions,
        );
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        Navigator.pushNamed(context, '/checkout');
        return;
      }

      final result = await GroupOrderInquiryService.submit(
        inquiry: {
          'orderNumber': _orderNumber,
          'product': {
            'id': widget.product.id,
            'name': widget.product.name,
            'productCode': widget.product.productCode,
            'category': widget.product.category,
            'middleCategory': widget.product.middleCategory,
            'subCategory': widget.product.subCategory,
          },
          'quantity': _persons.length,
          'tier': _persons.length >= 10 ? '10_plus' : '5_plus',
          'teamName': _teamNameCtrl.text.trim(),
          'managerName': _managerNameCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'email': _emailCtrl.text.trim(),
          'options': options,
          'members': members,
          'design': {
            'selectedDesignImages': widget.includeDesignImages
                ? widget.product.sectionImages['design'] ?? []
                : [],
          },
          'memo': _memoCtrl.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final orderNumber = result['orderNumber'] as String? ?? _orderNumber;
      final fileName = await _exportInquiryOrderPdf(
        orderNumber: orderNumber,
        members: members,
      );
      await Clipboard.setData(ClipboardData(text: orderNumber));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          title: const Text('주문서 다운로드 준비 완료'),
          content: SelectableText(
            '주문번호: $orderNumber\n\n'
            '${fileName == null ? 'PDF 주문서 생성 또는 공유가 취소되었거나 차단되었습니다. 입력 내용을 기준으로 카카오채널에 문의해 주세요.' : 'PDF 주문서 파일: $fileName\n'}'
            'PDF 주문서 파일과 주문번호를 카카오채널로 전송해 주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('확인'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = !isPcWeb(context);
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.primaryLight,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
          title: Text(
            loc.groupOrderFormTitle2,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          centerTitle: true,
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollCtrl,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isMobile ? double.infinity : 760,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // ── 선택된 상품 카드 ──
                          _buildSelectedProductCard(),
                          const SizedBox(height: 16),

                          // ── 디자인 이미지 ──
                          if (widget.includeDesignImages)
                            _buildDesignImageSection(),

                          // ── 색상 선택: 타이즈 2.5부·5부만 표시 ──
                          if (_showsColorSelection) ...[
                            _buildSectionCard(
                              title: loc.colorSelect2,
                              child: _buildColorSection(),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // ── 원단 / 무게 ──
                          _buildSectionCard(
                            title: loc.fabricWeight,
                            child: _buildFabricSection(),
                          ),
                          const SizedBox(height: 16),

                          // ── 하의 길이 선택 ──
                          if (_needsBottomLength) ...[
                            _buildSectionCard(
                              title: loc.bottomLengthSelect,
                              subtitle: loc.bottomLengthNote,
                              child: _buildBottomLengthSection(),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // ── 인원별 사이즈 입력 ──
                          _buildSectionCard(
                            title: loc.personSizeInput,
                            subtitle: loc.personSizeInputNote,
                            child: _buildPersonListSection(),
                          ),
                          const SizedBox(height: 16),

                          // ── 팀 기본 정보 ──
                          _buildSectionCard(
                            title: loc.teamInfoSection,
                            subtitle: widget.sellerInquiry
                                ? null
                                : '배송지는 결제 단계에서 입력합니다.',
                            child: _buildTeamInfoSection(),
                          ),
                          const SizedBox(height: 16),

                          // ── 메모 ──
                          _buildSectionCard(
                            title: loc.memoSection,
                            child: _buildMemoSection(),
                          ),
                          const SizedBox(height: 80),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // ── 하단 제출 바 ──
            _buildSubmitBar(),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 선택 상품 카드
  // ══════════════════════════════════════════════════════════════
  Widget _buildSelectedProductCard() {
    final p = widget.product;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          // 이미지
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: p.images.isNotEmpty
                ? NetImage(
                    p.images.first,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                  )
                : Container(
                    width: 80,
                    height: 80,
                    color: AppColors.surfaceGray,
                    child: const Icon(
                      Icons.checkroom_rounded,
                      color: AppColors.border,
                      size: 32,
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 태그
                Row(
                  children: [
                    _tag(loc.groupCustomTag, AppColors.primary),
                    const SizedBox(width: 6),
                    if (p.subCategory.isNotEmpty)
                      _tag(p.subCategory, AppColors.info),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  p.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmt(p.price.toInt())}${loc.wonUnit}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                if (p.material.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      p.material,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: c.withValues(alpha: 0.3)),
    ),
    child: Text(
      t,
      style: TextStyle(fontSize: 10, color: c, fontWeight: FontWeight.w700),
    ),
  );

  // ══════════════════════════════════════════════════════════════
  // 섹션 카드 래퍼
  // ══════════════════════════════════════════════════════════════
  Widget _buildSectionCard({
    required String title,
    String? subtitle,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 색상 선택
  // ══════════════════════════════════════════════════════════════

  // Color → '#RRGGBB'
  String _colorToHex(Color c) {
    final r = (c.r * 255).round();
    final g = (c.g * 255).round();
    final b = (c.b * 255).round();
    return '#${r.toRadixString(16).padLeft(2, '0').toUpperCase()}'
        '${g.toRadixString(16).padLeft(2, '0').toUpperCase()}'
        '${b.toRadixString(16).padLeft(2, '0').toUpperCase()}';
  }

  Future<String?> _exportInquiryOrderPdf({
    required String orderNumber,
    required List<Map<String, dynamic>> members,
  }) async {
    try {
      final date = DateTime.now();
      final dateText =
          '${date.year}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
      final safeTeamName = _teamNameCtrl.text.trim().replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      final fileName =
          '단체주문서_${dateText}_${safeTeamName.isEmpty ? '팀명미입력' : safeTeamName}.pdf';
      final designUrls =
          (widget.includeDesignImages
                  ? widget.product.sectionImages['design'] ?? []
                  : <String>[])
              .map((url) => url.trim())
              .where((url) => url.isNotEmpty)
              .toSet()
              .toList();
      final bytes = await OrderExcelService.generateInquiryPdf(
        orderNumber: orderNumber,
        productName: widget.product.name,
        productCategory: widget.product.category,
        teamName: _teamNameCtrl.text.trim(),
        managerName: _managerNameCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        color: _showsColorSelection && _selectedColorValue != null
            ? '${_selectedColor ?? ''} ${_colorToHex(_selectedColorValue!)}'
            : '',
        bottomLength: _selectedBottomLength ?? '',
        fabricType: _fabricType,
        fabricWeight: _fabricWeight,
        memo: _memoCtrl.text.trim(),
        members: members,
        designUrls: designUrls,
      );
      const mimeType = 'application/pdf';
      if (kIsWeb) {
        if (!downloadFileWeb(bytes, fileName, mimeType)) {
          throw StateError('web-download-blocked');
        }
      } else if (Platform.isAndroid || Platform.isIOS) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        final shareResult = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mimeType, name: fileName)],
            text: '단체주문서 $orderNumber를 카카오채널 상담에 첨부해 주세요.',
          ),
        );
        if (shareResult.status == ShareResultStatus.dismissed) {
          throw StateError('share-cancelled');
        }
      } else {
        final dir =
            await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
      }
      return fileName;
    } catch (error) {
      debugPrint('단체주문 PDF 다운로드 실패: $error');
      return null;
    }
  }

  Future<String?> _exportInquiryOrderSheet({
    required String orderNumber,
    required List<Map<String, dynamic>> members,
  }) async {
    try {
      final excel = Excel.createExcel();
      final sheet = excel['단체주문서'];
      final headerStyle = CellStyle(
        bold: true,
        backgroundColorHex: ExcelColor.fromHexString('#1A1A2E'),
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
      );
      final date = DateTime.now();
      final dateText =
          '${date.year}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
      final safeTeamName = _teamNameCtrl.text.trim().replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      final fileName =
          '단체주문서_${dateText}_${safeTeamName.isEmpty ? '팀명미입력' : safeTeamName}.xlsx';
      final designUrls =
          (widget.includeDesignImages
                  ? widget.product.sectionImages['design'] ?? []
                  : <String>[])
              .map((url) => url.trim())
              .where((url) => url.isNotEmpty)
              .toSet()
              .toList();
      final rows = <List<String>>[
        ['주문번호', orderNumber],
        ['상품명', widget.product.name],
        ['상품 카테고리', widget.product.category],
        ['팀명', _teamNameCtrl.text.trim()],
        ['담당자', _managerNameCtrl.text.trim()],
        ['연락처', _phoneCtrl.text.trim()],
        ['이메일', _emailCtrl.text.trim()],
        ['총수량', '${members.length}'],
        if (_showsColorSelection)
          [
            '색상',
            '${_selectedColor ?? ''} ${_colorToHex(_selectedColorValue!)}',
          ],
        ['하의 길이', _selectedBottomLength ?? ''],
        ['원단', _fabricType],
        ['원단 중량', _fabricWeight],
        ['메모', _memoCtrl.text.trim()],
      ];
      final designImageRows = <int>[];
      for (final row in rows) {
        final rowIndex = sheet.maxRows;
        for (var i = 0; i < row.length; i++) {
          final cell = sheet.cell(
            CellIndex.indexByColumnRow(columnIndex: i, rowIndex: rowIndex),
          );
          cell.value = TextCellValue(row[i]);
          if (row == rows.last) cell.cellStyle = headerStyle;
        }
      }

      // 상세페이지 등록 디자인의 URL은 텍스트로 남기고, 별도 영역에 원본
      // 이미지를 삽입한다. 이미지 다운로드 실패 시에도 URL과 주문 내용은 유지된다.
      for (var i = 0; i < designUrls.length; i++) {
        final urlRowIndex = sheet.maxRows;
        final urlRow = ['디자인 이미지 ${i + 1} URL', designUrls[i]];
        for (var column = 0; column < urlRow.length; column++) {
          sheet
              .cell(
                CellIndex.indexByColumnRow(
                  columnIndex: column,
                  rowIndex: urlRowIndex,
                ),
              )
              .value = TextCellValue(
            urlRow[column],
          );
        }

        final imageRowIndex = sheet.maxRows;
        final labelCell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: imageRowIndex),
        );
        labelCell.value = TextCellValue('디자인 이미지 ${i + 1}');
        labelCell.cellStyle = headerStyle;
        sheet.merge(
          CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: imageRowIndex),
          CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: imageRowIndex),
        );
        sheet.setRowHeight(imageRowIndex, 210);
        designImageRows.add(imageRowIndex + 1);
      }

      final memberHeaderRowIndex = sheet.maxRows;
      const memberHeaders = [
        '번호',
        '이름',
        '성별',
        '상의 사이즈',
        '하의 사이즈',
        '키(cm)',
        '몸무게(kg)',
        '허리(cm)',
        '허벅지(cm)',
        '개인 메모',
      ];
      for (var i = 0; i < memberHeaders.length; i++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(
            columnIndex: i,
            rowIndex: memberHeaderRowIndex,
          ),
        );
        cell.value = TextCellValue(memberHeaders[i]);
        cell.cellStyle = headerStyle;
      }
      for (final member in members) {
        final rowIndex = sheet.maxRows;
        final values = [
          '${member['index'] ?? ''}',
          '${member['name'] ?? ''}',
          '${member['gender'] ?? ''}',
          '${member['topSize'] ?? ''}',
          '${member['bottomSize'] ?? ''}',
          '${member['heightCm'] ?? ''}',
          '${member['weightKg'] ?? ''}',
          '${member['waistCm'] ?? ''}',
          '${member['thighCm'] ?? ''}',
          '${member['memo'] ?? ''}',
        ];
        for (var i = 0; i < values.length; i++) {
          sheet
              .cell(
                CellIndex.indexByColumnRow(columnIndex: i, rowIndex: rowIndex),
              )
              .value = TextCellValue(
            values[i],
          );
        }
      }
      final bytes = excel.encode();
      if (bytes == null) throw Exception('주문서 파일을 만들 수 없습니다.');
      final embeddedBytes = designUrls.isEmpty
          ? Uint8List.fromList(bytes)
          : await OrderExcelService.embedImageUrlsIntoXlsx(
              Uint8List.fromList(bytes),
              sheetName: '단체주문서',
              imageUrls: designUrls,
              rows: designImageRows,
              columns: List<int>.filled(designImageRows.length, 1),
            );
      const mimeType =
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      if (kIsWeb) {
        // 모든 웹 브라우저에서 data URL이 아닌 Blob 다운로드를 사용합니다.
        if (!downloadFileWeb(embeddedBytes, fileName, mimeType)) {
          throw StateError('web-download-blocked');
        }
      } else if (Platform.isAndroid || Platform.isIOS) {
        // 모바일은 임시 파일을 시스템 공유 시트로 전달합니다. 사용자는
        // 파일 앱/카카오톡/메일 등 원하는 곳에 바로 저장·전송할 수 있습니다.
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(embeddedBytes, flush: true);
        final shareResult = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mimeType, name: fileName)],
            text: '단체주문서 $orderNumber를 카카오채널 상담에 첨부해 주세요.',
          ),
        );
        if (shareResult.status == ShareResultStatus.dismissed) {
          throw StateError('share-cancelled');
        }
      } else {
        // Windows·macOS·Linux에서는 공유 시트가 없는 환경도 있으므로
        // 다운로드 폴더에 직접 저장합니다. 폴더를 얻지 못하면 문서 폴더를 사용합니다.
        final dir =
            await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(embeddedBytes, flush: true);
      }
      return fileName;
    } catch (error) {
      debugPrint('단체주문서 다운로드 실패: $error');
      return null;
    }
  }

  // 색상 선택 모달 바텀시트 열기
  void _openColorPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ColorPickerWidget(
        selectedColorName: _selectedColor,
        selectedColor: _selectedColorValue,
        onColorSelected: (name, color) {
          setState(() {
            _selectedColor = name;
            _selectedColorValue = color;
          });
          // ColorPickerWidget 내부에서 Navigator.pop을 이미 호출하므로 여기서 중복 호출 금지
        },
      ),
    );
  }

  Widget _buildColorSection() {
    final hasColor = _selectedColor != null && _selectedColorValue != null;
    final hexStr = hasColor ? _colorToHex(_selectedColorValue!) : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 선택된 색상 미리보기 + 변경 버튼 ──
        GestureDetector(
          onTap: _openColorPicker,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: hasColor
                  ? _selectedColorValue!.withValues(alpha: 0.07)
                  : AppColors.surfaceGray,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasColor
                    ? _selectedColorValue!.withValues(alpha: 0.5)
                    : AppColors.border,
                width: hasColor ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                // 색상 원
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: hasColor ? _selectedColorValue : AppColors.border,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.border, width: 1),
                    boxShadow: hasColor
                        ? [
                            BoxShadow(
                              color: _selectedColorValue!.withValues(
                                alpha: 0.4,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: !hasColor
                      ? const Icon(
                          Icons.palette_outlined,
                          size: 20,
                          color: AppColors.textHint,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasColor
                            ? _selectedColor!
                            : context.loc.t('색상을_선택하세요', '색상을 선택하세요'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: hasColor
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                      if (hasColor) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              hexStr,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: hexStr));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('$hexStr 복사됨'),
                                    duration: const Duration(seconds: 1),
                                    backgroundColor: AppColors.primary,
                                  ),
                                );
                              },
                              child: const Icon(
                                Icons.copy_rounded,
                                size: 13,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.loc.t('색상변경_추가비용_없음', '색상 변경 (추가비용 없음)'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.palette_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        context.loc.t('색상_선택', '색상 선택'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // ── 골지 19색 빠른 선택 그리드 ──
        Text(
          context.loc.t('골지_기본_19색', '골지 기본 19색'),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 8,
          children: AppColorPalette.registeredColors.map((c) {
            final name = c['name'] as String;
            final hex = c['hex'] as int;
            final code = c['code'] as String;
            final sel = _selectedColor == name;
            return GestureDetector(
              onTap: () => setState(() {
                _selectedColor = name;
                _selectedColorValue = Color(hex);
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: sel ? Color(hex) : AppColors.surfaceGray,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: sel ? Color(hex) : AppColors.border,
                    width: sel ? 2 : 1,
                  ),
                  boxShadow: sel
                      ? [
                          BoxShadow(
                            color: Color(hex).withValues(alpha: 0.4),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.5),
                          width: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      code,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: sel
                            ? (Color(hex).computeLuminance() > 0.5
                                  ? AppColors.textPrimary
                                  : Colors.white)
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 10),
        // ── 전체 색상 / HEX 직접 입력은 모달에서 ──
        GestureDetector(
          onTap: _openColorPicker,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.accentLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.color_lens_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  context.loc.t(
                    '더_많은_색상_보기_HEX_코드_입력',
                    '더 많은 색상 보기 · HEX 코드 직접 입력',
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 6),
        Text(
          loc.productColorExtraFull,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 원단 / 무게
  // ══════════════════════════════════════════════════════════════
  Widget _buildFabricSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.customFabricType,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: AppConstants.fabricTypes.map((f) {
            final sel = _fabricType == f;
            final extra = f == '심리스 (무봉제)'
                ? (_isSingletProduct
                      ? 6000
                      : (AppConstants.fabricTypePrices[f] ?? 0))
                : 0;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _fabricType = f),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 12,
                  ),
                  decoration: BoxDecoration(
                    color: sel ? AppColors.accentLight : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sel ? AppColors.primary : AppColors.border,
                      width: sel ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        f,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: sel
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                      ),
                      if (extra > 0)
                        Text(
                          '+${_fmt(extra)}${loc.wonUnit}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        Text(
          loc.customFabricWeightLabel,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: AppConstants.fabricWeights.map((w) {
            final sel = _fabricWeight == w;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _fabricWeight = w),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: sel ? AppColors.accentLight : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sel ? AppColors.primary : AppColors.border,
                      width: sel ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: sel ? AppColors.primary : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 하의 길이 선택
  // ══════════════════════════════════════════════════════════════
  Widget _buildBottomLengthSection() {
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: AppConstants.bottomLengths.map((bl) {
            final label = bl['label']!;
            final desc = bl['desc']!;
            final sel = _selectedBottomLength == label;
            return GestureDetector(
              onTap: () => setState(() => _selectedBottomLength = label),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: sel ? AppColors.primary : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: sel ? AppColors.primary : AppColors.border,
                    width: sel ? 2 : 1,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: sel ? Colors.white : AppColors.primary,
                      ),
                    ),
                    Text(
                      desc,
                      style: TextStyle(
                        fontSize: 10,
                        color: sel ? Colors.white70 : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.accentLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  loc.lengthApplyAllDesc,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.primary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 인원별 사이즈 입력
  // ══════════════════════════════════════════════════════════════
  Widget _buildPersonListSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 하의 길이 안내 배너 (하의 상품일 경우)
        if (_needsBottomLength) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF388E3C).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppColors.success,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.customBottomLengthInfo,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.success,
                      fontWeight: FontWeight.w600,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 인원 수 요약
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                loc.totalPersonCountN(_persons.length),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _addPerson,
              icon: const Icon(
                Icons.person_add_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              label: Text(
                loc.customAddPerson,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 10명 이상 이름 필수 안내
        if (_persons.length >= 10) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFFFF9800).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.customTenPersonNameRequired,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // 사이즈 표 안내
        if (_isBottomProduct) ...[
          _buildSizeReferenceTable(),
          const SizedBox(height: 12),
        ],

        // 인원 카드 목록
        ...List.generate(
          _persons.length,
          (i) => _PersonRowWidget(
            key: ValueKey('person_$i'),
            entry: _persons[i],
            onRemove: _persons.length > AppConstants.groupMinimumQuantity
                ? () => _removePerson(i)
                : null,
            isBottomProduct: _isBottomProduct,
            nameRequired: _persons.length >= 10,
            totalCount: _persons.length,
          ),
        ),

        const SizedBox(height: 10),
        // 인원 추가 버튼 (하단)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _addPerson,
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              size: 18,
              color: AppColors.primary,
            ),
            label: Text(
              loc.customAddPersonBtn,
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  // 하의 사이즈 참고표
  Widget _buildSizeReferenceTable() {
    final headers = [
      loc.customSizeTableHeader,
      loc.customSizeTableWaist,
      loc.customSizeTableHip,
      loc.customSizeTableThigh,
    ];
    const rows = [
      ['XS', '60~64', '82~86', '47~50'],
      ['S', '64~68', '86~90', '50~53'],
      ['M', '68~72', '90~94', '53~56'],
      ['L', '72~76', '94~98', '56~59'],
      ['XL', '76~80', '98~102', '59~62'],
      ['XXL', '80~86', '102~108', '62~66'],
    ];
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.vertical(top: Radius.circular(7)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: headers
                  .map(
                    (h) => Expanded(
                      child: Text(
                        h,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          ...rows.asMap().entries.map((e) {
            final even = e.key % 2 == 0;
            return Container(
              color: even ? Colors.white : const Color(0xFFFAFAFA),
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: e.value
                    .map(
                      (cell) => Expanded(
                        child: Text(
                          cell,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            );
          }),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(7)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 12,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    loc.customNoSizeMeasureHint,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 팀 정보
  // ══════════════════════════════════════════════════════════════
  Widget _buildTeamInfoSection() {
    return Column(
      children: [
        _buildOrderNumberField(),
        const SizedBox(height: 10),
        _inputField(
          loc.teamNameFieldLabel,
          _teamNameCtrl,
          hint: context.loc.t('예_서울마라톤클럽', '예: 서울마라톤클럽'),
        ),
        const SizedBox(height: 10),
        _inputField(
          loc.managerNameFieldLabel,
          _managerNameCtrl,
          hint: context.loc.t('예_홍길동', '예: 홍길동'),
        ),
        const SizedBox(height: 10),
        _inputField(
          loc.phoneFieldLabel,
          _phoneCtrl,
          hint: '010-0000-0000',
          type: TextInputType.phone,
        ),
        const SizedBox(height: 10),
        _inputField(
          loc.emailQuotationLabel,
          _emailCtrl,
          hint: 'example@email.com',
          type: TextInputType.emailAddress,
        ),
      ],
    );
  }

  Widget _buildOrderNumberField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '주문번호',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        InputDecorator(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.tag_rounded, size: 18),
            suffixIcon: IconButton(
              tooltip: '주문번호 복사',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _orderNumber));
                if (mounted) _showSnack('주문번호가 복사되었습니다.');
              },
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            filled: true,
            fillColor: AppColors.surfaceGray,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 14,
            ),
          ),
          child: Text(
            _orderNumber,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '주문서 작성과 동시에 자동으로 발급되며 수정할 수 없습니다.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _buildMemoSection() {
    return TextField(
      controller: _memoCtrl,
      maxLines: 4,
      decoration: InputDecoration(
        hintText: loc.customOrderMemoHint,
        hintStyle: const TextStyle(fontSize: 12, color: AppColors.textHint),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        filled: true,
        fillColor: AppColors.background,
      ),
    );
  }

  Widget _inputField(
    String label,
    TextEditingController ctrl, {
    String? hint,
    TextInputType type = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          keyboardType: type,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13, color: AppColors.textHint),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
          ),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════
  // 하단 제출 바
  // ══════════════════════════════════════════════════════════════
  Widget _buildSubmitBar() {
    final total = _persons.length;
    final unitPrice = widget.product.price.toInt();
    // 색상 변경은 무료이며 원단·심리스 등 유료 옵션만 추가합니다.
    final optionExtra = _fabricExtra;
    final subtotal = (unitPrice + optionExtra) * total;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x15000000),
            blurRadius: 12,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _priceSummaryRow('기본 단가', '${_fmt(unitPrice)}${loc.wonUnit}'),
            const SizedBox(height: 4),
            _priceSummaryRow(
              '추가요금',
              '${_fmt(optionExtra.round())}${loc.wonUnit} × $total명 = ${_fmt((optionExtra * total).round())}${loc.wonUnit}',
              valueColor: optionExtra > 0
                  ? AppColors.accent
                  : AppColors.textSecondary,
            ),
            const SizedBox(height: 4),
            _priceSummaryRow('주문 인원', '$total명'),
            const Divider(height: 18),
            _priceSummaryRow(
              '전체 금액',
              '${_fmt(subtotal.round())}${loc.wonUnit}',
              emphasize: true,
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              child: Text(
                _isSubmitting
                    ? '주문서 제출 중...'
                    : widget.sellerInquiry
                    ? '주문서 다운로드하기'
                    : '주문서 작성 후 결제하기',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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

  // ══════════════════════════════════════════════════════════════
  // 디자인 이미지 섹션 (확대 가능)
  // ══════════════════════════════════════════════════════════════
  Widget _buildDesignImageSection() {
    final imgs = widget.product.sectionImages['design'] ?? [];
    if (imgs.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionCard(
          title: context.loc.t('디자인_이미지', '디자인 이미지'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.loc.t(
                  '상품_디자인_참고_이미지입니다',
                  '상품 디자인 참고 이미지입니다. 이미지를 탭하면 확대됩니다.',
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 110,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: imgs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    return GestureDetector(
                      onTap: () => _showDesignLightbox(imgs, i),
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: NetImage(
                              imgs[i],
                              width: 110,
                              height: 110,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            right: 5,
                            bottom: 5,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Icon(
                                Icons.zoom_in_rounded,
                                color: Colors.white,
                                size: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _priceSummaryRow(
    String label,
    String value, {
    Color valueColor = AppColors.textSecondary,
    bool emphasize = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: emphasize ? 14 : 12,
            fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
            color: emphasize ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasize ? 17 : 12,
            fontWeight: emphasize ? FontWeight.w900 : FontWeight.w600,
            color: emphasize ? AppColors.primary : valueColor,
          ),
        ),
      ],
    );
  }

  void _showDesignLightbox(List<String> imgs, int initialIndex) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.95),
      builder: (_) =>
          _DesignLightboxDialog(images: imgs, initialIndex: initialIndex),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 인원 데이터 모델
// ══════════════════════════════════════════════════════════════
class _PersonEntry {
  int index;
  String gender; //// '남' | '여'
  bool useBodyMeasure;
  final TextEditingController nameCtrl = TextEditingController();
  final TextEditingController topSizeCtrl =
      TextEditingController(); // 상의 사이즈 직접입력
  final TextEditingController bottomSizeCtrl =
      TextEditingController(); // 하의 사이즈 직접입력
  final TextEditingController heightCtrl = TextEditingController();
  final TextEditingController weightCtrl = TextEditingController();
  final TextEditingController waistCtrl = TextEditingController();
  final TextEditingController thighCtrl = TextEditingController();

  _PersonEntry({required this.index}) : gender = '남', useBodyMeasure = false;

  void dispose() {
    nameCtrl.dispose();
    topSizeCtrl.dispose();
    bottomSizeCtrl.dispose();
    heightCtrl.dispose();
    weightCtrl.dispose();
    waistCtrl.dispose();
    thighCtrl.dispose();
  }
}

// ══════════════════════════════════════════════════════════════
// 인원 행 위젯 (상세 입력)
// ══════════════════════════════════════════════════════════════
class _PersonRowWidget extends StatefulWidget {
  final _PersonEntry entry;
  final VoidCallback? onRemove;
  final bool isBottomProduct;
  final bool nameRequired; // 10명 이상이면 true
  final int totalCount; // 전체 인원 수

  const _PersonRowWidget({
    super.key,
    required this.entry,
    this.onRemove,
    required this.isBottomProduct,
    this.nameRequired = false,
    this.totalCount = 1,
  });

  @override
  State<_PersonRowWidget> createState() => _PersonRowWidgetState();
}

class _PersonRowWidgetState extends State<_PersonRowWidget> {
  // 실측 입력 확장 여부
  bool _showMeasure = false;
  AppLocalizations get loc => context.watch<LanguageProvider>().loc;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final isMale = e.gender == loc.genderMale;
    final accent = isMale ? AppColors.info : const Color(0xFFAD1457);
    final bgLight = isMale ? const Color(0xFFF0F4FF) : const Color(0xFFFFF0F5);
    final headerBg = isMale ? AppColors.info : const Color(0xFFAD1457);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ━━━ 헤더 바 ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: headerBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(13),
              ),
            ),
            child: Row(
              children: [
                // 번호 뱃지
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${e.index}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // 이름 필드: 10명 이상이면 필수 활성화, 미만이면 비활성(회색)
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      TextField(
                        controller: e.nameCtrl,
                        enabled: widget.nameRequired, // 10명 이상일 때만 활성화
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          color: widget.nameRequired
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.4),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: widget.nameRequired
                              ? loc.customNameRequiredHint
                              : context.loc.t('10명_이상_시_입력', '10명 이상 시 입력'),
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(
                              alpha: widget.nameRequired ? 0.6 : 0.35,
                            ),
                            fontSize: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.35),
                            ),
                          ),
                          disabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.15),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Colors.white,
                              width: 1.5,
                            ),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: widget.nameRequired
                              ? Colors.white.withValues(alpha: 0.15)
                              : Colors.white.withValues(alpha: 0.06),
                        ),
                      ),
                      // 10명 미만일 때 잠금 아이콘 표시
                      if (!widget.nameRequired)
                        Positioned(
                          right: 8,
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.4),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                // 성별 토글
                _genderToggle(e),
                if (widget.onRemove != null) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: widget.onRemove,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ━━━ 바디 ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 섹션 1: 사이즈 직접 입력 (상의/하의 나란히) ──
                _sectionLabel(
                  Icons.straighten_rounded,
                  loc.customSizeSectionLabel,
                  accent,
                ),
                const SizedBox(height: 6),

                // 주니어 사이즈 안내 배너
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFFFCC02).withValues(alpha: 0.7),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: Color(0xFF7A5000),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            context.loc.t('사이즈_입력_안내', '사이즈 입력 안내'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF7A5000),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        context.loc.t(
                          '성인_사이즈_목록',
                          '• 성인: S, M, L, XL, 2XL, 3XL',
                        ),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7A5000),
                          height: 1.5,
                        ),
                      ),
                      Text(
                        context.loc.t(
                          '주니어_사이즈_목록',
                          '• 주니어: J-S, J-M, J-L, J-XL (앞에 J- 를 붙여주세요)',
                        ),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7A5000),
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),

                if (widget.isBottomProduct) ...[
                  // 하의 상품: 하의 사이즈만
                  _sizeTextField(
                    label: loc.groupFormBottomSizeLabel,
                    ctrl: e.bottomSizeCtrl,
                    hint: context.loc.t('사이즈_예시_M_L_JM', '예) M, L, J-M'),
                    accent: accent,
                  ),
                ] else ...[
                  // 상의/세트: 상의 + 하의 한 줄 나란히
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _sizeTextField(
                          label: loc.groupFormTopSizeLabel,
                          ctrl: e.topSizeCtrl,
                          hint: context.loc.t('사이즈_예시_M_JM', '예) M, J-M'),
                          accent: accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _sizeTextField(
                          label: loc.groupFormBottomSizeLabel,
                          ctrl: e.bottomSizeCtrl,
                          hint: '예) L, J-L',
                          accent: accent,
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),
                Divider(height: 1, color: accent.withValues(alpha: 0.12)),
                const SizedBox(height: 12),

                // ── 섹션 2: 실측 치수 (사이즈표에 없을 경우만) ──
                GestureDetector(
                  onTap: () => setState(() => _showMeasure = !_showMeasure),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _showMeasure
                          ? accent.withValues(alpha: 0.08)
                          : bgLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _showMeasure
                            ? accent.withValues(alpha: 0.4)
                            : accent.withValues(alpha: 0.15),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.accessibility_new_rounded,
                          size: 16,
                          color: _showMeasure
                              ? accent
                              : accent.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                loc.customMeasureInputTitle,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: _showMeasure
                                      ? accent
                                      : AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                loc.customMeasureInputDesc,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _showMeasure
                                      ? accent.withValues(alpha: 0.7)
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          _showMeasure
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 20,
                          color: accent.withValues(alpha: 0.6),
                        ),
                      ],
                    ),
                  ),
                ),

                if (_showMeasure) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: bgLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: accent.withValues(alpha: 0.15)),
                    ),
                    child: Column(
                      children: [
                        // 키 / 몸무게
                        Row(
                          children: [
                            Expanded(
                              child: _measureField(
                                loc.customHeightLabel,
                                e.heightCtrl,
                                'cm',
                                Icons.height_rounded,
                                accent,
                                bgLight,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _measureField(
                                loc.customWeightLabel,
                                e.weightCtrl,
                                'kg',
                                Icons.monitor_weight_outlined,
                                accent,
                                bgLight,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // 허리 / 허벅지 (가슴·엉덩이 제외)
                        Row(
                          children: [
                            Expanded(
                              child: _measureField(
                                loc.waistLabel,
                                e.waistCtrl,
                                'cm',
                                Icons.straighten_rounded,
                                accent,
                                bgLight,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _measureField(
                                loc.customThighLabel,
                                e.thighCtrl,
                                'cm',
                                Icons.accessibility_new_rounded,
                                accent,
                                bgLight,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                Divider(height: 1, color: accent.withValues(alpha: 0.12)),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── 성별 토글 ──
  Widget _genderToggle(_PersonEntry e) {
    // 내부 데이터 값은 '남'/'여' 고정 (언어 독립적)
    final genderValues = [loc.genderMale, loc.genderFemale];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: genderValues.map((g) {
        final sel = e.gender == g;
        final isMale = g == loc.genderMale;
        final color = isMale ? AppColors.info : const Color(0xFFAD1457);
        return GestureDetector(
          onTap: () => setState(() => e.gender = g),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: sel ? Colors.white : Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isMale ? loc.customMaleLabel : loc.customFemaleLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: sel ? color : Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  // ── 섹션 라벨 ──
  Widget _sectionLabel(IconData icon, String text, Color color) {
    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  // ── 사이즈 직접 입력 필드 ──
  Widget _sizeTextField({
    required String label,
    required TextEditingController ctrl,
    required String hint,
    required Color accent,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          onChanged: (_) => setState(() {}),
          textCapitalization: TextCapitalization.characters,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ctrl.text.isNotEmpty ? accent : AppColors.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
              fontSize: 12,
              color: AppColors.textHint,
              fontWeight: FontWeight.w400,
            ),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 9,
            ),
            filled: true,
            fillColor: ctrl.text.isNotEmpty
                ? accent.withValues(alpha: 0.06)
                : AppColors.background,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(
                color: ctrl.text.isNotEmpty
                    ? accent.withValues(alpha: 0.5)
                    : AppColors.border,
                width: ctrl.text.isNotEmpty ? 1.5 : 1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: accent, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  // ── 실측 필드 ──
  Widget _measureField(
    String label,
    TextEditingController ctrl,
    String unit,
    IconData icon,
    Color accent,
    Color bgColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 12, color: accent.withValues(alpha: 0.7)),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: '-',
            hintStyle: const TextStyle(fontSize: 13, color: AppColors.border),
            suffixText: unit,
            suffixStyle: TextStyle(
              fontSize: 11,
              color: accent.withValues(alpha: 0.6),
              fontWeight: FontWeight.w600,
            ),
            filled: true,
            fillColor: bgColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: accent.withValues(alpha: 0.2)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: accent.withValues(alpha: 0.2)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: accent, width: 1.5),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            isDense: true,
          ),
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 디자인 이미지 라이트박스 다이얼로그
// ══════════════════════════════════════════════════════════════
class _DesignLightboxDialog extends StatefulWidget {
  final List<String> images;
  final int initialIndex;
  const _DesignLightboxDialog({
    required this.images,
    required this.initialIndex,
  });
  @override
  State<_DesignLightboxDialog> createState() => _DesignLightboxDialogState();
}

class _DesignLightboxDialogState extends State<_DesignLightboxDialog> {
  late int _current;
  late PageController _ctrl;

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex;
    _ctrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            PageView.builder(
              controller: _ctrl,
              itemCount: widget.images.length,
              onPageChanged: (i) => setState(() => _current = i),
              itemBuilder: (_, i) => Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 5.0,
                  child: NetImage(widget.images[i], fit: BoxFit.contain),
                ),
              ),
            ),
            // 닫기 버튼
            Positioned(
              top: 48,
              right: 16,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, color: Colors.white, size: 22),
                ),
              ),
            ),
            // 인덱스 표시
            if (widget.images.length > 1)
              Positioned(
                bottom: 32,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(widget.images.length, (i) {
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: _current == i ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _current == i ? Colors.white : Colors.white38,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
