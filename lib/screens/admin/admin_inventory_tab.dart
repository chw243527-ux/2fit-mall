// ignore_for_file: use_build_context_synchronously
import 'dart:js_interop'
    if (dart.library.io) '../../utils/js_interop_stub.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:barcode_widget/barcode_widget.dart';

import '../../models/models.dart';
import '../../services/inventory_service.dart';
import '../../services/barcode_print_service.dart';
import '../../services/product_service.dart';
import '../../utils/app_localizations.dart';

import '../../utils/theme.dart';

// ════════════════════════════════════════════════════════════
//  관리자 재고관리 탭
// ════════════════════════════════════════════════════════════
class AdminInventoryTab extends StatefulWidget {
  final String adminId;
  const AdminInventoryTab({super.key, required this.adminId});

  @override
  State<AdminInventoryTab> createState() => _AdminInventoryTabState();
}

class _AdminInventoryTabState extends State<AdminInventoryTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tc;

  static const _tabs = ['재고 현황', '입고', '출고', '재고 조정', '바코드 출력', '교환/반품', '이력'];

  @override
  void initState() {
    super.initState();
    _tc = TabController(length: _tabs.length, vsync: this);
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ── 탭 바
        Container(
          color: Colors.white,
          child: TabBar(
            controller: _tc,
            isScrollable: true,
            labelColor: AppColors.primary,
            unselectedLabelColor: Colors.grey,
            indicatorColor: AppColors.primary,
            tabs: _tabs.map((t) => Tab(text: t)).toList(),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            controller: _tc,
            children: [
              _InventoryDashboard(adminId: widget.adminId),
              _IncomingTab(adminId: widget.adminId),
              _OutgoingTab(adminId: widget.adminId),
              _AdjustTab(adminId: widget.adminId),
              _BarcodeTab(adminId: widget.adminId),
              _ExchangeReturnTab(adminId: widget.adminId),
              _LogTab(adminId: widget.adminId),
            ],
          ),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════
//  공통 위젯
// ════════════════════════════════════════════════════════════

class _SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const _SectionTitle(this.text, {this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Row(
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

/// 상품 검색 드롭다운
class _ProductPicker extends StatefulWidget {
  final void Function(InventoryModel?) onPicked;
  final String? initialProductId;
  // ignore: unused_element_parameter
  const _ProductPicker({required this.onPicked, this.initialProductId});
  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  List<InventoryModel> _all = [];
  InventoryModel? _selected;
  bool _loading = true;
  final _searchCtrl = TextEditingController();
  List<InventoryModel> _filtered = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await InventoryService.fetchAll();
    if (!mounted) return;
    setState(() {
      _all = list;
      _filtered = list;
      _loading = false;
      if (widget.initialProductId != null) {
        _selected = list.firstWhere(
          (e) => e.productId == widget.initialProductId,
          orElse: () => list.first,
        );
      }
    });
  }

  void _filter(String q) {
    final lower = q.toLowerCase();
    setState(() {
      _filtered = _all
          .where(
            (e) =>
                e.productName.toLowerCase().contains(lower) ||
                e.productCode.contains(lower),
          )
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          context.loc.t(
            '등록된 상품 재고가 없습니다 상품관리에서 상품을 먼저 등록해 주세요',
            '등록된 상품 재고가 없습니다.\n상품관리에서 상품을 먼저 등록해 주세요.',
          ),
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _filter,
            decoration: InputDecoration(
              hintText: context.loc.t('상품명 또는 코드로 검색', '상품명 또는 코드로 검색'),
              prefixIcon: const Icon(Icons.search, size: 18),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _filtered.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final inv = _filtered[i];
              final sel = _selected?.productId == inv.productId;
              return ChoiceChip(
                label: Text(
                  inv.productName,
                  style: TextStyle(
                    fontSize: 12,
                    color: sel ? Colors.white : Colors.black87,
                  ),
                ),
                selected: sel,
                selectedColor: AppColors.primary,
                onSelected: (_) {
                  setState(() => _selected = inv);
                  widget.onPicked(inv);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 사이즈·색상 선택 Row
class _SizeColorRow extends StatelessWidget {
  final InventoryModel? inventory;
  final String? selectedSize;
  final String? selectedColor;
  final void Function(String) onSizeChanged;
  final void Function(String) onColorChanged;
  const _SizeColorRow({
    required this.inventory,
    required this.selectedSize,
    required this.selectedColor,
    required this.onSizeChanged,
    required this.onColorChanged,
  });
  @override
  Widget build(BuildContext context) {
    if (inventory == null) return const SizedBox();
    final sizes = inventory!.stock.keys.toList();
    final colors = inventory!.stock[selectedSize]?.keys.toList() ?? [];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          // 사이즈
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.loc.t('사이즈', '사이즈'),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: selectedSize,
                hint: Text(context.loc.t('선택', '선택')),
                isDense: true,
                items: sizes
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) onSizeChanged(v);
                },
              ),
            ],
          ),
          // 색상
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.loc.t('색상', '색상'),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: selectedColor,
                hint: Text(context.loc.t('선택', '선택')),
                isDense: true,
                items: colors
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) onColorChanged(v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
//  1. 재고 현황 대시보드
// ════════════════════════════════════════════════════════════
class _InventoryDashboard extends StatefulWidget {
  final String adminId;
  const _InventoryDashboard({required this.adminId});
  @override
  State<_InventoryDashboard> createState() => _InventoryDashboardState();
}

class _InventoryDashboardState extends State<_InventoryDashboard> {
  List<InventoryModel> _list = [];
  bool _loading = true;
  bool _syncing = false;
  String _search = '';
  bool _isFallback = false; // true = stockData 없어서 products 기본값으로 표시 중

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    // products 컬렉션에서 직접 읽기 (inventory 컬렉션 불필요)
    final list = await InventoryService.fetchAll();
    // stockData가 하나도 없으면 폴백 안내 표시
    final fallback = list.isNotEmpty && list.every((e) => e.totalStock == 0);
    if (!mounted) return;
    setState(() {
      _list = list;
      _loading = false;
      _isFallback = fallback;
    });
  }

  /// 상품관리 → 재고관리 동기화
  /// - inventory 쓰기 가능 시: Firestore에 저장 후 표시
  /// - permission-denied 시: products 기반 데이터로 즉시 표시 (로컬 뷰)
  /// 상품관리 → 재고관리 동기화
  /// products.stockData 필드에 직접 쓰기 (inventory 컬렉션 불필요)
  Future<void> _syncFromProducts() async {
    setState(() => _syncing = true);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              context.loc.t('상품 동기화 중 잠시 기다려 주세요', '상품 동기화 중... 잠시 기다려 주세요'),
            ),
          ],
        ),
        backgroundColor: AppColors.primary,
        duration: const Duration(seconds: 30),
      ),
    );

    try {
      final products = await ProductService.getAllProductsForAdmin();
      if (!mounted) return;

      // products.stockData 필드에 직접 쓰기
      await InventoryService.syncAllProducts(products);

      // 동기화 후 즉시 화면 갱신
      final displayList = await InventoryService.fetchAll();
      final noCodeCount = products.where((p) => p.productCode.isEmpty).length;

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      setState(() {
        _list = displayList;
        _isFallback = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '✅ 상품 ${products.length}개 재고 동기화 완료',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                '  • 상품등록 재고수량 → 재고관리 적용',
                style: TextStyle(fontSize: 12),
              ),
              if (noCodeCount > 0)
                Text(
                  '  • 바코드 자동 생성: $noCodeCount개',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
          backgroundColor: AppColors.success,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.loc.t('동기화 실패 _', '동기화 실패: $e')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  List<InventoryModel> get _filtered {
    if (_search.isEmpty) return _list;
    final q = _search.toLowerCase();
    return _list
        .where(
          (e) =>
              e.productName.toLowerCase().contains(q) ||
              e.productCode.contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: Column(
        children: [
          // ── Firestore Rules 미배포 안내 배너 ──
          if (_isFallback)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: const Color(0xFFFFF3E0),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.loc.t(
                        '재고수량이 모두 0입니다  상품동기화 버튼을 눌러 초기화해 주세요',
                        '재고수량이 모두 0입니다 — "상품동기화" 버튼을 눌러 초기화해 주세요.',
                      ),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _syncFromProducts,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(40, 24),
                    ),
                    child: Text(
                      context.loc.t('동기화', '동기화'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _SectionTitle(
            context.loc.t('전체 재고 현황', '전체 재고 현황'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 상품관리 동기화 버튼
                _syncing
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton.icon(
                        onPressed: _syncFromProducts,
                        icon: const Icon(Icons.sync, size: 16),
                        label: Text(
                          context.loc.t('상품동기화', '상품동기화'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
              ],
            ),
          ),
          // 요약 카드
          if (!_loading) _summaryRow(),
          // 검색
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                hintText: context.loc.t('상품명  코드 검색', '상품명 / 코드 검색'),
                prefixIcon: const Icon(Icons.search, size: 18),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filtered.isEmpty
                ? _emptyView()
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _filtered.length,
                    itemBuilder: (_, i) => _productCard(_filtered[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _emptyView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inventory_2_outlined,
            size: 64,
            color: Colors.grey.shade300,
          ),
          const SizedBox(height: 16),
          Text(
            context.loc.t('재고 데이터가 없습니다', '재고 데이터가 없습니다'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.loc.t(
              '상품관리에서 등록된 상품을 재고DB에 동기화해 주세요',
              '상품관리에서 등록된 상품을\n재고DB에 동기화해 주세요.',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _syncing ? null : _syncFromProducts,
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.sync),
            label: Text(
              _syncing
                  ? context.loc.t('동기화 중', '동기화 중...')
                  : context.loc.t('상품관리에서 동기화', '상품관리에서 동기화'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _summaryRow() {
    final total = _list.length;
    final lowStock = _list.where((e) => e.needsReorder).length;
    final outOfStock = _list.where((e) => e.totalStock == 0).length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          _chip(
            context.loc.t('전체 상품', '전체 상품'),
            total.toString(),
            AppColors.info,
          ),
          const SizedBox(width: 8),
          _chip(
            context.loc.t('부족 재고', '부족 재고'),
            lowStock.toString(),
            AppColors.warning,
          ),
          const SizedBox(width: 8),
          _chip(
            context.loc.t('재고 없음', '재고 없음'),
            outOfStock.toString(),
            AppColors.error,
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String value, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
    ),
  );

  Widget _productCard(InventoryModel inv) {
    final isLow = inv.needsReorder;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: isLow
            ? const BorderSide(color: AppColors.warning, width: 1.5)
            : BorderSide.none,
      ),
      child: ExpansionTile(
        // ── 대표 이미지 썸네일
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: inv.imageUrl.isNotEmpty
              ? Image.network(
                  inv.imageUrl,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _stockCircle(inv, isLow),
                )
              : _stockCircle(inv, isLow),
        ),
        title: Text(
          inv.productName,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Row(
          children: [
            Text(
              context.loc.t('코드 _', '코드: ${inv.productCode}'),
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: isLow
                    ? AppColors.warning.withValues(alpha: 0.10)
                    : AppColors.primary.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                context.loc.t('재고 _', '재고 ${inv.totalStock}'),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: isLow ? AppColors.warning : AppColors.primary,
                ),
              ),
            ),
            if (isLow) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.warning,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  context.loc.t('부족', '부족'),
                  style: const TextStyle(color: Colors.white, fontSize: 10),
                ),
              ),
            ],
          ],
        ),
        // ── 바코드 출력 버튼 (trailing)
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: context.loc.t('바코드 출력', '바코드 출력'),
              icon: const Icon(
                Icons.qr_code_2_rounded,
                color: AppColors.primary,
                size: 22,
              ),
              onPressed: () => _showBarcodeSheet(inv),
            ),
            const Icon(Icons.expand_more, color: Colors.grey),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _stockTable(inv),
          ),
        ],
      ),
    );
  }

  // 이미지 없을 때 대체 재고 수 서클
  Widget _stockCircle(InventoryModel inv, bool isLow) => CircleAvatar(
    radius: 24,
    backgroundColor: isLow
        ? AppColors.warning.withValues(alpha: 0.10)
        : AppColors.primary.withValues(alpha: 0.05),
    child: Text(
      inv.totalStock.toString(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        color: isLow ? AppColors.warning : AppColors.primary,
      ),
    ),
  );

  // ── 바코드 출력 바텀시트
  void _showBarcodeSheet(InventoryModel inv) {
    final sizes = inv.stock.keys.toList();
    final allColors = <String>{};
    for (final cm in inv.stock.values) {
      allColors.addAll(cm.keys);
    }
    final colors = allColors.toList();

    final selSizes = Set<String>.from(sizes);
    final selColors = Set<String>.from(colors);
    int copies = 1;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, sc) => Column(
            children: [
              // 핸들
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // 헤더
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    if (inv.imageUrl.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          inv.imageUrl,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const SizedBox(width: 48, height: 48),
                        ),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.productName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            context.loc.t('코드 _', '코드: ${inv.productCode}'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: sc,
                  padding: const EdgeInsets.all(16),
                  children: [
                    // 사이즈 선택
                    Text(
                      context.loc.t('사이즈', '사이즈'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: sizes.map((s) {
                        final sel = selSizes.contains(s);
                        return FilterChip(
                          label: Text(s),
                          selected: sel,
                          selectedColor: AppColors.primary.withValues(
                            alpha: 0.2,
                          ),
                          checkmarkColor: AppColors.primary,
                          onSelected: (v) => setModal(
                            () => v ? selSizes.add(s) : selSizes.remove(s),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    // 색상 선택
                    Text(
                      context.loc.t('색상', '색상'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: colors.map((c) {
                        final sel = selColors.contains(c);
                        return FilterChip(
                          label: Text(c),
                          selected: sel,
                          selectedColor: AppColors.primary.withValues(
                            alpha: 0.2,
                          ),
                          checkmarkColor: AppColors.primary,
                          onSelected: (v) => setModal(
                            () => v ? selColors.add(c) : selColors.remove(c),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    // 출력 매수
                    Row(
                      children: [
                        Text(
                          context.loc.t('라벨 매수', '라벨 매수'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 16),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => setModal(() {
                            if (copies > 1) copies--;
                          }),
                        ),
                        Text(
                          '$copies 매',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => setModal(() {
                            if (copies < 20) copies++;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 출력 버튼
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: (selSizes.isEmpty || selColors.isEmpty)
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                BarcodePrintService.printLabels(
                                  inventory: inv,
                                  sizes: selSizes.toList(),
                                  colors: selColors.toList(),
                                  copies: copies,
                                );
                              },
                        icon: const Icon(Icons.print_rounded),
                        label: Text(
                          context.loc.t('바코드 라벨 _ 출력', '바코드 라벨 $copies매 출력'),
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
    );
  }

  Future<void> _showBulkStockDialog(InventoryModel inv) async {
    final ctrl = TextEditingController();
    final quantity = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
      scrollable: true,
        title: Text('${inv.productName} 전체 수량 일괄 적용'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '사이즈·색상별 적용 수량',
            suffixText: '개',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(ctrl.text.trim());
              if (value == null || value < 0) return;
              Navigator.pop(ctx, value);
            },
            child: const Text('적용'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (quantity == null || !mounted) return;
    try {
      await InventoryService.setAllStock(
        productId: inv.productId,
        quantity: quantity,
        adminId: widget.adminId,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${inv.productName} 재고를 $quantity개로 일괄 적용했습니다.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('재고 일괄 적용에 실패했습니다. 다시 시도해 주세요.')),
      );
    }
  }

  Widget _stockTable(InventoryModel inv) {
    final sizes = inv.stock.keys.toList();
    if (sizes.isEmpty) {
      return Text(
        context.loc.t('사이즈 정보 없음', '사이즈 정보 없음'),
        style: const TextStyle(color: Colors.grey),
      );
    }

    // 모든 색상 수집
    final allColors = <String>{};
    for (final cm in inv.stock.values) {
      allColors.addAll(cm.keys);
    }
    final colors = allColors.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: () => _showBulkStockDialog(inv),
            icon: const Icon(Icons.done_all, size: 16),
            label: const Text('전체 조합 일괄 적용'),
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 32,
            dataRowMinHeight: 28,
            dataRowMaxHeight: 36,
            columnSpacing: 20,
            columns: [
              DataColumn(
                label: Text(
                  context.loc.t('사이즈', '사이즈'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              ...colors.map(
                (c) => DataColumn(
                  label: Text(c, style: const TextStyle(fontSize: 12)),
                ),
              ),
              DataColumn(
                label: Text(
                  context.loc.t('합계', '합계'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            rows: sizes.map((size) {
              final total = inv.stockForSize(size);
              return DataRow(
                cells: [
                  DataCell(
                    Text(
                      size,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ...colors.map((c) {
                    final qty = inv.stockForSizeColor(size, c);
                    return DataCell(
                      Text(
                        qty.toString(),
                        style: TextStyle(
                          fontSize: 12,
                          color: qty == 0
                              ? AppColors.error
                              : (qty <= inv.reorderPoint
                                    ? AppColors.warning
                                    : Colors.black87),
                        ),
                      ),
                    );
                  }),
                  DataCell(
                    Text(
                      total.toString(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: total == 0 ? AppColors.error : AppColors.primary,
                      ),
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
}

// ════════════════════════════════════════════════════════════
//  공통 입출고 폼 (입고/출고/조정 공용)
// ════════════════════════════════════════════════════════════
class _StockFormTab extends StatefulWidget {
  final InventoryLogType type;
  final String adminId;
  const _StockFormTab({required this.type, required this.adminId});
  @override
  State<_StockFormTab> createState() => _StockFormTabState();
}

class _StockFormTabState extends State<_StockFormTab> {
  InventoryModel? _inv;
  String? _size;
  String? _color;
  final _qtyCtrl = TextEditingController(text: '1');
  final _memoCtrl = TextEditingController();
  final _scanCtrl = TextEditingController();
  bool _saving = false;
  int? _currentStock;
  final _scanFocus = FocusNode();

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _memoCtrl.dispose();
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  void _onPickInv(InventoryModel? inv) {
    setState(() {
      _inv = inv;
      _size = inv?.stock.keys.firstOrNull;
      _color = (_size != null) ? inv?.stock[_size]?.keys.firstOrNull : null;
      _updateCurrentStock();
    });
  }

  void _updateCurrentStock() {
    if (_inv != null && _size != null && _color != null) {
      setState(() => _currentStock = _inv!.stockForSizeColor(_size!, _color!));
    } else {
      setState(() => _currentStock = null);
    }
  }

  /// USB 바코드 리더기 스캔 처리
  Future<void> _onScan(String barcode) async {
    _scanCtrl.clear();
    final inv = await InventoryService.fetchByBarcode(barcode.trim());
    if (!mounted) return;
    if (inv == null) {
      await _showBarcodeNotFoundDialog(context, barcode.trim());
      return;
    }
    setState(() {
      _inv = inv;
      _size = inv.stock.keys.firstOrNull;
      _color = (_size != null) ? inv.stock[_size]?.keys.firstOrNull : null;
      _updateCurrentStock();
    });
    _snack('${inv.productName} 스캔됨');
  }

  Future<void> _submit() async {
    if (_inv == null || _size == null || _color == null) {
      _snack(
        context.loc.t('상품·사이즈·색상을 선택하세요', '상품·사이즈·색상을 선택하세요'),
        error: true,
      );
      return;
    }
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) {
      _snack(context.loc.t('수량을 올바르게 입력하세요', '수량을 올바르게 입력하세요'), error: true);
      return;
    }

    setState(() => _saving = true);
    try {
      switch (widget.type) {
        case InventoryLogType.incoming:
          await InventoryService.incoming(
            productId: _inv!.productId,
            size: _size!,
            color: _color!,
            quantity: qty,
            memo: _memoCtrl.text.trim(),
            adminId: widget.adminId,
          );
        case InventoryLogType.outgoing:
          await InventoryService.outgoing(
            productId: _inv!.productId,
            size: _size!,
            color: _color!,
            quantity: qty,
            memo: _memoCtrl.text.trim(),
            adminId: widget.adminId,
          );
        case InventoryLogType.adjustment:
          await InventoryService.adjust(
            productId: _inv!.productId,
            size: _size!,
            color: _color!,
            newQty: qty,
            memo: _memoCtrl.text.trim(),
            adminId: widget.adminId,
          );
        default:
          break;
      }
      // 재고 새로고침
      final refreshed = await InventoryService.fetchOne(_inv!.productId);
      if (mounted) {
        setState(() {
          _inv = refreshed ?? _inv;
          _updateCurrentStock();
          _saving = false;
        });
        _snack('${widget.type.label} 완료!');
      }
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _snack(context.loc.t('오류 _', '재고 처리에 실패했습니다.'), error: true);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdjust = widget.type == InventoryLogType.adjustment;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(widget.type.label),

          // ── 바코드 스캔 (USB 리더기 입력 + 카메라 스캔)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                const Icon(Icons.qr_code_scanner, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _scanCtrl,
                    focusNode: _scanFocus,
                    decoration: InputDecoration(
                      hintText: context.loc.t(
                        '바코드 번호 입력 후 Enter',
                        '바코드 번호 입력 후 Enter',
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 12,
                      ),
                    ),
                    onSubmitted: _onScan,
                  ),
                ),
                const SizedBox(width: 8),
                // 카메라 스캔 버튼
                Tooltip(
                  message: context.loc.t('카메라로 스캔', '카메라로 스캔'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => showBarcodeScannerDialog(context, _onScan),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Icon(
                        Icons.camera_alt_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    context.loc.t('또는 직접 선택', '또는 직접 선택'),
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ),

          // ── 상품 선택
          _ProductPicker(onPicked: _onPickInv),
          const SizedBox(height: 4),

          // ── 사이즈 / 색상
          _SizeColorRow(
            inventory: _inv,
            selectedSize: _size,
            selectedColor: _color,
            onSizeChanged: (v) {
              setState(() {
                _size = v;
                _color = _inv?.stock[v]?.keys.firstOrNull;
                _updateCurrentStock();
              });
            },
            onColorChanged: (v) {
              setState(() {
                _color = v;
                _updateCurrentStock();
              });
            },
          ),

          // ── 현재 재고 표시
          if (_currentStock != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  border: Border.all(color: Colors.grey.shade200),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.inventory_2, size: 16, color: Colors.grey),
                    const SizedBox(width: 6),
                    Text(
                      context.loc.t('현재 재고', '현재 재고: '),
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    Text(
                      _currentStock.toString(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(' 개', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
            ),

          // ── 수량 입력
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: isAdjust
                    ? context.loc.t('조정 후 수량', '조정 후 수량')
                    : '${widget.type.label} 수량',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                suffixText: context.loc.t('개', '개'),
              ),
            ),
          ),

          // ── 메모
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _memoCtrl,
              decoration: InputDecoration(
                labelText: context.loc.t('메모 선택', '메모 (선택)'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              maxLines: 2,
            ),
          ),

          // ── 저장 버튼
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.type == InventoryLogType.outgoing
                      ? AppColors.error.withValues(alpha: 0.82)
                      : AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        widget.type == InventoryLogType.incoming
                            ? Icons.add_box
                            : widget.type == InventoryLogType.outgoing
                            ? Icons.remove_circle
                            : Icons.tune,
                      ),
                label: Text(
                  _saving
                      ? context.loc.t('처리 중', '처리 중...')
                      : '${widget.type.label} 저장',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
//  2. 입고 탭
// ════════════════════════════════════════════════════════════
class _IncomingTab extends StatelessWidget {
  final String adminId;
  const _IncomingTab({required this.adminId});
  @override
  Widget build(BuildContext context) =>
      _StockFormTab(type: InventoryLogType.incoming, adminId: adminId);
}

// ════════════════════════════════════════════════════════════
//  3. 출고 탭
// ════════════════════════════════════════════════════════════
class _OutgoingTab extends StatelessWidget {
  final String adminId;
  const _OutgoingTab({required this.adminId});
  @override
  Widget build(BuildContext context) =>
      _StockFormTab(type: InventoryLogType.outgoing, adminId: adminId);
}

// ════════════════════════════════════════════════════════════
//  4. 재고 조정 탭
// ════════════════════════════════════════════════════════════
class _AdjustTab extends StatelessWidget {
  final String adminId;
  const _AdjustTab({required this.adminId});
  @override
  Widget build(BuildContext context) =>
      _StockFormTab(type: InventoryLogType.adjustment, adminId: adminId);
}

// ════════════════════════════════════════════════════════════
//  5. 바코드 출력 탭
// ════════════════════════════════════════════════════════════
class _BarcodeTab extends StatefulWidget {
  final String adminId;
  const _BarcodeTab({required this.adminId});
  @override
  State<_BarcodeTab> createState() => _BarcodeTabState();
}

class _BarcodeTabState extends State<_BarcodeTab> {
  InventoryModel? _inv;
  final Set<String> _selSizes = {};
  final Set<String> _selColors = {};
  int _copies = 1;

  void _onPick(InventoryModel? inv) {
    setState(() {
      _inv = inv;
      _selSizes.clear();
      _selColors.clear();
      if (inv != null) {
        _selSizes.addAll(inv.stock.keys);
        final all = <String>{};
        for (final cm in inv.stock.values) {
          all.addAll(cm.keys);
        }
        _selColors.addAll(all);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final allColors = <String>{};
    if (_inv != null) {
      for (final cm in _inv!.stock.values) {
        allColors.addAll(cm.keys);
      }
    }
    final sizes = _inv?.stock.keys.toList() ?? [];
    final colors = allColors.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.loc.t('바코드 출력', '바코드 출력'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),

          // ── 상품 선택
          _ProductPicker(onPicked: _onPick),
          const SizedBox(height: 12),

          if (_inv != null) ...[
            // ── 사이즈 선택
            Text(
              context.loc.t('사이즈 선택', '사이즈 선택'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: sizes.map((s) {
                final sel = _selSizes.contains(s);
                return FilterChip(
                  label: Text(s),
                  selected: sel,
                  selectedColor: AppColors.primary.withValues(alpha: 0.2),
                  checkmarkColor: AppColors.primary,
                  onSelected: (v) => setState(
                    () => v ? _selSizes.add(s) : _selSizes.remove(s),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),

            // ── 색상 선택
            Text(
              context.loc.t('색상 선택', '색상 선택'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: colors.map((c) {
                final sel = _selColors.contains(c);
                return FilterChip(
                  label: Text(c),
                  selected: sel,
                  selectedColor: AppColors.primary.withValues(alpha: 0.2),
                  checkmarkColor: AppColors.primary,
                  onSelected: (v) => setState(
                    () => v ? _selColors.add(c) : _selColors.remove(c),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),

            // ── 출력 매수
            Row(
              children: [
                Text(
                  context.loc.t('라벨 매수', '라벨 매수'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 16),
                IconButton(
                  onPressed: () => setState(() {
                    if (_copies > 1) _copies--;
                  }),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '$_copies 매',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() {
                    if (_copies < 20) _copies++;
                  }),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // ── 미리보기
            if (_selSizes.isNotEmpty && _selColors.isNotEmpty) ...[
              Text(
                context.loc.t('미리보기', '미리보기'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 160,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final size in _selSizes)
                      for (final color in _selColors)
                        _barcodePreviewCard(_inv!, size, color),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ── 출력 버튼
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: (_selSizes.isEmpty || _selColors.isEmpty)
                    ? null
                    : () => BarcodePrintService.printLabels(
                        inventory: _inv!,
                        sizes: _selSizes.toList(),
                        colors: _selColors.toList(),
                        copies: _copies,
                      ),
                icon: const Icon(Icons.print),
                label: Text(
                  context.loc.t('바코드 라벨 _ 출력', '바코드 라벨 $_copies매 출력'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _barcodePreviewCard(InventoryModel inv, String size, String color) {
    final items = BarcodePrintService.generateBarcodes(inv);
    final item = items.firstWhere(
      (e) => e.size == size && e.color == color,
      orElse: () => BarcodeItem(
        productId: inv.productId,
        productName: inv.productName,
        size: size,
        color: color,
        barcode: '00000000',
      ),
    );

    return Container(
      width: 160,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            inv.productName,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _badgeText(size),
              const SizedBox(width: 4),
              _badgeText(color),
            ],
          ),
          const SizedBox(height: 6),
          BarcodeWidget(
            barcode: Barcode.code128(),
            data: item.barcode,
            width: 130,
            height: 50,
            drawText: false,
            errorBuilder: (_, __) => const SizedBox(height: 50),
          ),
          const SizedBox(height: 2),
          Text(
            item.barcode,
            style: const TextStyle(fontSize: 8, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _badgeText(String t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: Colors.grey.shade100,
      border: Border.all(color: Colors.grey.shade300),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(t, style: const TextStyle(fontSize: 9)),
  );
}

// ════════════════════════════════════════════════════════════
//  6. 이력 탭
// ════════════════════════════════════════════════════════════
class _LogTab extends StatefulWidget {
  final String adminId;
  const _LogTab({required this.adminId});
  @override
  State<_LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<_LogTab> {
  List<InventoryLog> _logs = [];
  bool _loading = true;
  String _search = '';
  InventoryLogType? _typeFilter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final logs = await InventoryService.fetchLogs(limit: 200);
    if (!mounted) return;
    setState(() {
      _logs = logs;
      _loading = false;
    });
  }

  List<InventoryLog> get _filtered {
    var list = _logs;
    if (_typeFilter != null) {
      list = list.where((e) => e.type == _typeFilter).toList();
    }
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      list = list
          .where(
            (e) =>
                e.productName.toLowerCase().contains(q) ||
                e.productCode.contains(q) ||
                e.size.toLowerCase().contains(q) ||
                e.color.toLowerCase().contains(q),
          )
          .toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _SectionTitle(
          context.loc.t('입출고 이력', '입출고 이력'),
          trailing: IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ),
        // 필터
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: InputDecoration(
                    hintText: context.loc.t('상품명  코드 검색', '상품명 / 코드 검색'),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<InventoryLogType?>(
                value: _typeFilter,
                hint: Text(
                  context.loc.t('전체', '전체'),
                  style: const TextStyle(fontSize: 12),
                ),
                isDense: true,
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.loc.t('전체', '전체')),
                  ),
                  ...InventoryLogType.values.map(
                    (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                  ),
                ],
                onChanged: (v) => setState(() => _typeFilter = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _filtered.isEmpty
              ? Center(child: Text(context.loc.t('이력이 없습니다', '이력이 없습니다')))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _filtered.length,
                  itemBuilder: (_, i) => _logTile(_filtered[i]),
                ),
        ),
      ],
    );
  }

  Widget _logTile(InventoryLog log) {
    final color = switch (log.type) {
      InventoryLogType.incoming => AppColors.success,
      InventoryLogType.outgoing => AppColors.error,
      InventoryLogType.adjustment => AppColors.info,
      InventoryLogType.reorder => AppColors.warning,
    };
    final icon = switch (log.type) {
      InventoryLogType.incoming => Icons.add_box,
      InventoryLogType.outgoing => Icons.remove_circle,
      InventoryLogType.adjustment => Icons.tune,
      InventoryLogType.reorder => Icons.local_shipping,
    };
    final dt = log.createdAt;
    final dtStr =
        '${dt.year}-${_p(dt.month)}-${_p(dt.day)} ${_p(dt.hour)}:${_p(dt.minute)}';

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.1),
          child: Icon(icon, color: color, size: 18),
        ),
        title: Row(
          children: [
            Text(
              log.productName,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                log.type.label,
                style: TextStyle(
                  fontSize: 10,
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${log.size} / ${log.color}  |  ${log.beforeQty} → ${log.afterQty} (${log.type == InventoryLogType.outgoing ? '-' : '+'}${log.quantity})',
              style: const TextStyle(fontSize: 11),
            ),
            if (log.memo.isNotEmpty)
              Text(
                context.loc.t('메모 _', '메모: ${log.memo}'),
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
          ],
        ),
        trailing: Text(
          dtStr,
          style: const TextStyle(fontSize: 10, color: Colors.grey),
        ),
      ),
    );
  }

  String _p(int v) => v.toString().padLeft(2, '0');
}

// ════════════════════════════════════════════════════════════
//  교환/반품 바코드 처리 탭
// ════════════════════════════════════════════════════════════
class _ExchangeReturnTab extends StatefulWidget {
  final String adminId;
  const _ExchangeReturnTab({required this.adminId});
  @override
  State<_ExchangeReturnTab> createState() => _ExchangeReturnTabState();
}

class _ExchangeReturnTabState extends State<_ExchangeReturnTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tc;
  @override
  void initState() {
    super.initState();
    _tc = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TabBar(
        controller: _tc,
        labelColor: AppColors.error.withValues(alpha: 0.82),
        unselectedLabelColor: Colors.grey,
        indicatorColor: AppColors.error.withValues(alpha: 0.82),
        tabs: const [
          Tab(text: '반품 처리'),
          Tab(text: '교환 처리'),
        ],
      ),
      const Divider(height: 1),
      Expanded(
        child: TabBarView(
          controller: _tc,
          children: [
            _ExchangeReturnForm(
              type: _ErType.returnItem,
              adminId: widget.adminId,
            ),
            _ExchangeReturnForm(
              type: _ErType.exchange,
              adminId: widget.adminId,
            ),
          ],
        ),
      ),
    ],
  );
}

enum _ErType { returnItem, exchange }

class _ExchangeReturnForm extends StatefulWidget {
  final _ErType type;
  final String adminId;
  const _ExchangeReturnForm({required this.type, required this.adminId});
  @override
  State<_ExchangeReturnForm> createState() => _ExchangeReturnFormState();
}

class _ExchangeReturnFormState extends State<_ExchangeReturnForm> {
  final _scanCtrl = TextEditingController();
  final _memoCtrl = TextEditingController();
  final _scanFocus = FocusNode();
  InventoryModel? _inv;
  String? _size;
  String? _color;
  // 교환일 때 교환할 사이즈/색상
  String? _newSize;
  String? _newColor;
  bool _processing = false;

  @override
  void dispose() {
    _scanCtrl.dispose();
    _memoCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  Future<void> _onScan(String barcode) async {
    _scanCtrl.clear();
    final inv = await InventoryService.fetchByBarcode(barcode.trim());
    if (!mounted) return;
    if (inv == null) {
      await _showBarcodeNotFoundDialog(context, barcode.trim());
      return;
    }
    setState(() {
      _inv = inv;
      _size = inv.stock.keys.firstOrNull;
      _color = (_size != null) ? inv.stock[_size]?.keys.firstOrNull : null;
      _newSize = _size;
      _newColor = _color;
    });
    _snack('${inv.productName} 스캔됨');
  }

  Future<void> _process() async {
    if (_inv == null || _size == null || _color == null) {
      _snack(
        context.loc.t('상품·사이즈·색상을 선택하세요', '상품·사이즈·색상을 선택하세요'),
        error: true,
      );
      return;
    }
    if (widget.type == _ErType.exchange &&
        (_newSize == null || _newColor == null)) {
      _snack(
        context.loc.t('교환 후 사이즈·색상을 선택하세요', '교환 후 사이즈·색상을 선택하세요'),
        error: true,
      );
      return;
    }
    setState(() => _processing = true);
    try {
      final memo = _memoCtrl.text.trim();
      if (widget.type == _ErType.returnItem) {
        // 반품 → 출고된 재고를 다시 입고
        await InventoryService.incoming(
          productId: _inv!.productId,
          size: _size!,
          color: _color!,
          quantity: 1,
          memo: '반품 처리${memo.isNotEmpty ? ': $memo' : ''}',
          adminId: widget.adminId,
        );
        _snack(context.loc.t('반품 처리 완료  재고 1 반영', '반품 처리 완료 — 재고 +1 반영'));
      } else {
        // 교환 → 구 사이즈 입고 + 신 사이즈 출고
        await InventoryService.incoming(
          productId: _inv!.productId,
          size: _size!,
          color: _color!,
          quantity: 1,
          memo: '교환 반납($_size/$_color)${memo.isNotEmpty ? ': $memo' : ''}',
          adminId: widget.adminId,
        );
        await InventoryService.outgoing(
          productId: _inv!.productId,
          size: _newSize!,
          color: _newColor!,
          quantity: 1,
          memo:
              '교환 출고($_newSize/$_newColor)${memo.isNotEmpty ? ': $memo' : ''}',
          adminId: widget.adminId,
        );
        _snack(
          context.loc.t(
            '교환 처리 완료  __  __',
            '교환 처리 완료 — $_size/$_color → $_newSize/$_newColor',
          ),
        );
      }
      // 재고 갱신
      final refreshed = await InventoryService.fetchOne(_inv!.productId);
      if (mounted) {
        setState(() {
          _inv = refreshed ?? _inv;
          _processing = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _processing = false);
      _snack(context.loc.t('오류 _', '일괄 재고 처리에 실패했습니다.'), error: true);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isExchange = widget.type == _ErType.exchange;
    final sizes = _inv?.stock.keys.toList() ?? [];
    final colors =
        (_size != null ? _inv?.stock[_size]?.keys.toList() : null) ?? [];
    final newColors =
        (_newSize != null ? _inv?.stock[_newSize]?.keys.toList() : null) ?? [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 안내
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isExchange
                  ? AppColors.info.withValues(alpha: 0.05)
                  : AppColors.warning.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isExchange
                    ? AppColors.info.withValues(alpha: 0.20)
                    : AppColors.warning.withValues(alpha: 0.20),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isExchange ? Icons.swap_horiz : Icons.assignment_return,
                  color: isExchange ? AppColors.info : AppColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isExchange
                        ? context.loc.t(
                            '교환 반납 상품을 입고 처리하고 교환 상품을 출고 처리합니다',
                            '교환: 반납 상품을 입고 처리하고\n교환 상품을 출고 처리합니다.',
                          )
                        : context.loc.t(
                            '반품 반납 상품을 입고 처리합니다 재고가 자동으로 1 반영됩니다',
                            '반품: 반납 상품을 입고 처리합니다.\n재고가 자동으로 +1 반영됩니다.',
                          ),
                    style: TextStyle(
                      fontSize: 12,
                      color: isExchange
                          ? AppColors.info.withValues(alpha: 0.90)
                          : AppColors.warning.withValues(alpha: 0.90),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ── 바코드 스캔
          Row(
            children: [
              const Icon(Icons.qr_code_scanner, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _scanCtrl,
                  focusNode: _scanFocus,
                  decoration: InputDecoration(
                    hintText: context.loc.t(
                      '바코드 번호 입력 후 Enter',
                      '바코드 번호 입력 후 Enter',
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 12,
                    ),
                  ),
                  onSubmitted: _onScan,
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: context.loc.t('카메라로 스캔', '카메라로 스캔'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => showBarcodeScannerDialog(context, _onScan),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    context.loc.t('또는 직접 선택', '또는 직접 선택'),
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ),

          // ── 상품 선택
          _ProductPicker(
            onPicked: (inv) => setState(() {
              _inv = inv;
              _size = inv?.stock.keys.firstOrNull;
              _color = (_size != null)
                  ? inv?.stock[_size]?.keys.firstOrNull
                  : null;
              _newSize = _size;
              _newColor = _color;
            }),
          ),

          if (_inv != null) ...[
            const SizedBox(height: 12),
            // ── 반납 상품 사이즈/색상 (항상)
            Text(
              isExchange
                  ? context.loc.t('반납 상품 입고될 사이즈색상', '반납 상품 (입고될 사이즈/색상)')
                  : context.loc.t('반품 상품 사이즈색상', '반품 상품 사이즈/색상'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              children: [
                _dropdownRow(
                  context.loc.t('사이즈', '사이즈'),
                  sizes,
                  _size,
                  (v) => setState(() {
                    _size = v;
                    _color = _inv?.stock[v]?.keys.firstOrNull;
                  }),
                ),
                _dropdownRow(
                  context.loc.t('색상', '색상'),
                  colors,
                  _color,
                  (v) => setState(() => _color = v),
                ),
              ],
            ),

            // ── 재고 현황 표시
            if (_size != null && _color != null)
              _stockBadge(_inv!.stockForSizeColor(_size!, _color!)),

            // ── 교환: 교환 후 사이즈/색상
            if (isExchange) ...[
              const SizedBox(height: 12),
              Text(
                context.loc.t('교환 상품 출고될 사이즈색상', '교환 상품 (출고될 사이즈/색상)'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.info,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 16,
                children: [
                  _dropdownRow(
                    context.loc.t('사이즈', '사이즈'),
                    sizes,
                    _newSize,
                    (v) => setState(() {
                      _newSize = v;
                      _newColor = _inv?.stock[v]?.keys.firstOrNull;
                    }),
                  ),
                  _dropdownRow(
                    context.loc.t('색상', '색상'),
                    newColors,
                    _newColor,
                    (v) => setState(() => _newColor = v),
                  ),
                ],
              ),
              if (_newSize != null && _newColor != null)
                _stockBadge(
                  _inv!.stockForSizeColor(_newSize!, _newColor!),
                  label: '교환 후 재고',
                ),
            ],

            const SizedBox(height: 12),
            // ── 메모
            TextField(
              controller: _memoCtrl,
              decoration: InputDecoration(
                labelText: context.loc.t('메모 주문번호 고객명 등', '메모 (주문번호, 고객명 등)'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 16),

            // ── 처리 버튼
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isExchange
                      ? AppColors.info.withValues(alpha: 0.82)
                      : AppColors.warning.withValues(alpha: 0.82),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _processing ? null : _process,
                icon: _processing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        isExchange ? Icons.swap_horiz : Icons.assignment_return,
                      ),
                label: Text(
                  _processing
                      ? context.loc.t('처리 중', '처리 중...')
                      : isExchange
                      ? context.loc.t('교환 처리', '교환 처리')
                      : context.loc.t('반품 처리', '반품 처리'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dropdownRow(
    String label,
    List<String> items,
    String? value,
    void Function(String) onChange,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(fontSize: 13)),
      const SizedBox(width: 8),
      DropdownButton<String>(
        value: value,
        hint: Text(context.loc.t('선택', '선택')),
        isDense: true,
        items: items
            .map((s) => DropdownMenuItem(value: s, child: Text(s)))
            .toList(),
        onChanged: (v) {
          if (v != null) onChange(v);
        },
      ),
    ],
  );

  Widget _stockBadge(int qty, {String label = '현재 재고'}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: qty == 0
            ? AppColors.error.withValues(alpha: 0.05)
            : Colors.grey.shade50,
        border: Border.all(
          color: qty == 0
              ? AppColors.error.withValues(alpha: 0.20)
              : Colors.grey.shade200,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inventory_2,
            size: 14,
            color: qty == 0 ? AppColors.error : Colors.grey,
          ),
          const SizedBox(width: 6),
          Text(
            '$label: $qty 개',
            style: TextStyle(
              fontSize: 12,
              color: qty == 0 ? AppColors.error : Colors.black87,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (qty == 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.error,
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                context.loc.t('품절', '품절'),
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

// ════════════════════════════════════════════════════════════
//  카메라 바코드 스캔 다이얼로그 (ZXing-js — JS 직접 video 관리)
// ════════════════════════════════════════════════════════════

/// JS 함수 바인딩 — video 태그 포함 모든 것을 JS가 직접 처리
@JS('startBarcodeScanner')
external void _jsStart(JSFunction onResult, JSFunction onError);

@JS('stopBarcodeScanner')
external void _jsStop();

@JS('showCameraPreview')
external void _jsShowPreview(num x, num y, num w, num h);

@JS('hideCameraPreview')
// ignore: unused_element
external void _jsHidePreview();

class _BarcodeScannerDialog extends StatefulWidget {
  final void Function(String barcode) onScanned;
  const _BarcodeScannerDialog({required this.onScanned});
  @override
  State<_BarcodeScannerDialog> createState() => _BarcodeScannerDialogState();
}

class _BarcodeScannerDialogState extends State<_BarcodeScannerDialog> {
  bool _scanning = false;
  String? _errorMsg;

  // Dialog 내 카메라 영역의 GlobalKey → 실제 화면 좌표 계산
  final _cameraKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startScanner());
  }

  void _startScanner() {
    if (!mounted) return;
    if (!kIsWeb) {
      setState(() {
        _scanning = false;
        _errorMsg = '카메라 스캔은 웹에서만 지원됩니다.';
      });
      return;
    }
    setState(() {
      _scanning = true;
      _errorMsg = null;
    });

    final onResult = (JSString raw) {
      final barcode = raw.toDart;
      if (barcode.isEmpty || !mounted) return;
      _jsStop();
      Navigator.pop(context);
      widget.onScanned(barcode);
    }.toJS;

    final onError = (JSString raw) {
      final err = raw.toDart;
      if (!mounted) return;
      final parts = err.split('|');
      final code = parts[0];
      String msg;
      switch (code) {
        case 'permission_denied':
          msg = '카메라 권한이 거부되었습니다.\n브라우저 주소창 🔒 → 카메라 허용 후\n다시 시도해주세요.';
          break;
        case 'camera_busy':
          msg = '카메라를 사용할 수 없습니다.\n다른 앱이 카메라를 사용 중일 수 있습니다.';
          break;
        case 'no_camera':
          msg = '카메라를 찾을 수 없습니다.\n카메라가 연결되어 있는지 확인해주세요.';
          break;
        default:
          msg = '카메라 오류가 발생했습니다.\n잠시 후 다시 시도해주세요.';
      }
      setState(() {
        _scanning = false;
        _errorMsg = msg;
      });
    }.toJS;

    _jsStart(onResult, onError);

    // Dialog 열림 애니메이션(300ms) 완료 후 좌표 계산 → JS 오버레이 표시
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted) _positionPreview();
    });
  }

  void _positionPreview() {
    if (!kIsWeb || !mounted || _errorMsg != null) return;
    final ctx = _cameraKey.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset.zero);
    final size = box.size;
    _jsShowPreview(pos.dx, pos.dy, size.width, size.height);
  }

  @override
  void dispose() {
    if (kIsWeb) _jsStop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── 헤더 ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
            child: Row(
              children: [
                const Icon(Icons.qr_code_scanner, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.loc.t('바코드 스캔', '바코드 스캔'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _jsStop();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _errorMsg == null
                  ? context.loc.t('카메라를 바코드에 가까이 대주세요', '카메라를 바코드에 가까이 대주세요')
                  : '',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const SizedBox(height: 8),

          // ── 카메라 영역 ────────────────────────────────────────
          // JS <video>가 이 영역 좌표에 오버레이됨
          Container(
            key: _cameraKey,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            height: 260,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Colors.black87,
            ),
            clipBehavior: Clip.hardEdge,
            child: _errorMsg != null
                ? _buildErrorView(_errorMsg!)
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      // 로딩 표시 (카메라 뜨기 전)
                      if (_scanning)
                        const CircularProgressIndicator(color: Colors.white54),
                      // 스캔 가이드 오버레이 (항상 표시)
                      if (_scanning)
                        Container(
                          width: 220,
                          height: 120,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: AppColors.primary,
                              width: 2.5,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ],
                  ),
          ),

          // ── 하단 안내 ─────────────────────────────────────────
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 13, color: Colors.grey),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'USB 바코드 리더기는 아래 입력란에서 바로 사용 가능합니다',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.videocam_off_outlined,
              color: Colors.white54,
              size: 48,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _startScanner,
              icon: const Icon(Icons.refresh, color: Colors.white70),
              label: Text(
                context.loc.t('다시 시도', '다시 시도'),
                style: const TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
//  미등록 바코드 안내 다이얼로그
// ════════════════════════════════════════════════════════════

/// 스캔된 바코드가 등록된 상품과 일치하지 않을 때 보여주는 안내 다이얼로그
Future<void> _showBarcodeNotFoundDialog(BuildContext context, String barcode) {
  return showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.barcode_reader,
              color: Color(0xFFF57C00),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            '상품 바코드가 아닙니다',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          // 스캔된 코드 표시 박스
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFCC02)),
            ),
            child: Row(
              children: [
                const Icon(Icons.qr_code, size: 16, color: Color(0xFFF57C00)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    barcode,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'monospace',
                      letterSpacing: 1.0,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // 안내 문구
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceGray,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '이런 경우일 수 있어요',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _bulletText('멤버십 카드 · 신용카드 바코드'),
                _bulletText('택배 운송장 바코드'),
                _bulletText('NEXTR에 등록되지 않은 상품'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'NEXTR 상품 바코드를 스캔하거나\n상품 코드를 직접 입력해 주세요.',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF777777),
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          style: TextButton.styleFrom(
            foregroundColor: Colors.grey[700],
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
          child: const Text('닫기', style: TextStyle(fontSize: 14)),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.pop(ctx),
          icon: const Icon(Icons.camera_alt_outlined, size: 16),
          label: const Text(
            '다시 스캔',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ],
    ),
  );
}

/// 불릿 안내 항목 위젯
Widget _bulletText(String text) => Padding(
  padding: const EdgeInsets.only(top: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '• ',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ),
    ],
  ),
);

/// 카메라 스캔 다이얼로그 열기
Future<void> showBarcodeScannerDialog(
  BuildContext context,
  void Function(String) onScanned,
) {
  if (!kIsWeb) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.loc.t('카메라 스캔은 웹 브라우저에서만 지원됩니다', '카메라 스캔은 웹 브라우저에서만 지원됩니다.'),
        ),
      ),
    );
    return Future.value();
  }
  return showDialog(
    context: context,
    barrierDismissible: true,
    builder: (_) => _BarcodeScannerDialog(onScanned: onScanned),
  ).then((_) {
    // 다이얼로그 닫힐 때 반드시 정리
    _jsStop();
  });
}
