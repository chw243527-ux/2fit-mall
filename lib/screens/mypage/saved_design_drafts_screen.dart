import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/product_service.dart';
import '../../utils/navigation_helper.dart';
import '../../utils/theme.dart';
import '../orders/buyer_design_studio_screen.dart';

class SavedDesignDraftsScreen extends StatefulWidget {
  const SavedDesignDraftsScreen({super.key});

  @override
  State<SavedDesignDraftsScreen> createState() =>
      _SavedDesignDraftsScreenState();
}

class _SavedDesignDraftsScreenState extends State<SavedDesignDraftsScreen> {
  static const _boxName = 'buyer_design_drafts';
  static const _keyPrefix = 'buyer_design_draft_';

  bool _loading = true;
  bool _requestInFlight = false;
  List<_SavedDesignDraft> _drafts = const [];

  @override
  void initState() {
    super.initState();
    _loadDrafts();
  }

  Future<void> _loadDrafts() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    if (!mounted) {
      _requestInFlight = false;
      return;
    }
    setState(() => _loading = true);
    try {
      final box = await Hive.openBox(_boxName);
      final drafts = <_SavedDesignDraft>[];
      for (final key in box.keys) {
        final keyText = key.toString();
        if (!keyText.startsWith(_keyPrefix)) continue;
        final productId = keyText.substring(_keyPrefix.length);
        final raw = box.get(key);
        if (raw is! Map) continue;
        final data = Map<String, dynamic>.from(raw);
        ProductModel? product;
        try {
          product = await ProductService.getProductById(productId);
        } catch (_) {
          // 상품 하나의 조회 실패가 전체 초안 목록을 막지 않도록 합니다.
        }
        drafts.add(
          _SavedDesignDraft(
            productId: productId,
            product: product,
            data: data,
          ),
        );
      }
      drafts.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      if (!mounted) return;
      setState(() {
        _drafts = drafts;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _drafts = const [];
        _loading = false;
      });
      _showMessage('저장된 디자인 초안을 불러오지 못했습니다.');
    } finally {
      _requestInFlight = false;
    }
  }

  Future<void> _deleteDraft(_SavedDesignDraft draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('디자인 초안 삭제'),
        content: Text(
          '${draft.product?.name ?? '이 상품'}의 저장된 디자인을 삭제할까요?\n삭제 후에는 복구할 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final box = await Hive.openBox(_boxName);
      await box.delete('$_keyPrefix${draft.productId}');
      await _loadDrafts();
      if (mounted) _showMessage('디자인 초안을 삭제했습니다.');
    } catch (_) {
      if (mounted) _showMessage('디자인 초안을 삭제하지 못했습니다.');
    }
  }

  Future<void> _resumeDraft(_SavedDesignDraft draft) async {
    final product = draft.product;
    if (product == null) {
      _showMessage('상품 정보를 찾을 수 없어 초안을 열 수 없습니다.');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BuyerDesignStudioScreen(product: product),
      ),
    );
    if (mounted) _loadDrafts();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('저장된 디자인'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
          actions: [
            IconButton(
              tooltip: '새로고침',
              onPressed: _loadDrafts,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _drafts.isEmpty
            ? _buildEmptyState()
            : RefreshIndicator(
                onRefresh: _loadDrafts,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  itemCount: _drafts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, index) => _buildDraftCard(_drafts[index]),
                ),
              ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.design_services_outlined,
              size: 58,
              color: AppColors.textSecondary.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 14),
            const Text(
              '저장된 디자인이 없습니다.',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            const Text(
              '상품 상세의 내 디자인 미리보기에서 디자인을 완성한 뒤 저장해 보세요.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraftCard(_SavedDesignDraft draft) {
    final previewBytes = _bytesFromDraft(
      draft.data['frontBytes'] ?? draft.data['frontLogoBytes'],
    );
    final hex = draft.data['hex']?.toString() ?? '#17324D';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 78,
                height: 92,
                decoration: BoxDecoration(
                  color: _parseColor(hex).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: _buildThumbnail(draft, previewBytes, hex),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.product?.name ?? '상품 정보를 불러올 수 없음',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '색상 $hex',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '저장일 ${_formatDate(draft.savedAt)}',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    if ((draft.data['teamText']?.toString() ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          '팀명·문구: ${draft.data['teamText']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _statusChip(
                          '앞면 디자인',
                          _hasBytes(draft.data['frontBytes']),
                        ),
                        _statusChip(
                          '뒷면 디자인',
                          _hasBytes(draft.data['backBytes']),
                        ),
                        _statusChip(
                          '로고',
                          _hasBytes(draft.data['frontLogoBytes']) ||
                              _hasBytes(draft.data['backLogoBytes']),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _deleteDraft(draft),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('삭제'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: draft.product == null
                      ? null
                      : () => _resumeDraft(draft),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('이어서 편집'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThumbnail(
    _SavedDesignDraft draft,
    Uint8List? previewBytes,
    String hex,
  ) {
    if (previewBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.memory(
          previewBytes,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _emptyThumbnail(hex),
        ),
      );
    }
    final imageUrl = draft.product?.images.isNotEmpty == true
        ? draft.product!.images.first
        : null;
    if (imageUrl != null && imageUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.network(
          imageUrl,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _emptyThumbnail(hex),
        ),
      );
    }
    return _emptyThumbnail(hex);
  }

  Widget _emptyThumbnail(String hex) => Icon(
    Icons.checkroom_rounded,
    size: 38,
    color: _parseColor(hex).withValues(alpha: 0.7),
  );

  bool _hasBytes(Object? value) => _bytesFromDraft(value) != null;

  Widget _statusChip(String label, bool active) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: active
          ? AppColors.primary.withValues(alpha: 0.1)
          : AppColors.background,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      active ? '✓ $label' : label,
      style: TextStyle(
        fontSize: 10,
        color: active ? AppColors.primary : AppColors.textSecondary,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Uint8List? _bytesFromDraft(Object? value) {
    if (value is Uint8List) return value;
    if (value is List) return Uint8List.fromList(value.cast<int>());
    return null;
  }

  Color _parseColor(String value) {
    final normalized = value.replaceFirst('#', '');
    final parsed = int.tryParse(normalized, radix: 16);
    return parsed == null
        ? const Color(0xFF17324D)
        : Color(0xFF000000 | parsed);
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    return '${local.year}.${local.month.toString().padLeft(2, '0')}.${local.day.toString().padLeft(2, '0')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class _SavedDesignDraft {
  final String productId;
  final ProductModel? product;
  final Map<String, dynamic> data;

  const _SavedDesignDraft({
    required this.productId,
    required this.product,
    required this.data,
  });

  DateTime get savedAt {
    final raw = data['savedAt']?.toString();
    return DateTime.tryParse(raw ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }
}
