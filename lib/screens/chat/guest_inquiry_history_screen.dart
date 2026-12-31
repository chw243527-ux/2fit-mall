import 'package:material_ui/material_ui.dart';

import '../../services/guest_inquiry_storage.dart';
import '../../utils/theme.dart';

class GuestInquiryHistoryScreen extends StatefulWidget {
  const GuestInquiryHistoryScreen({super.key});

  @override
  State<GuestInquiryHistoryScreen> createState() =>
      _GuestInquiryHistoryScreenState();
}

class _GuestInquiryHistoryScreenState extends State<GuestInquiryHistoryScreen> {
  List<GuestInquiryRecord> _records = const [];
  bool _loading = true;
  String _password = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _unlock();
  }

  Future<void> _showPasswordHelp(BuildContext dialogContext) async {
    final reset = await showDialog<bool>(
      context: dialogContext,
      builder: (helpContext) => AlertDialog(
      scrollable: true,
        title: const Text('비밀번호를 잊으셨나요?'),
        content: const Text(
          '비회원 문의 정보와 조회 비밀번호는 이 기기에만 안전하게 저장됩니다.\n\n'
          '보안을 위해 비밀번호를 복구하거나 인증번호를 다시 발급할 수 없습니다. '
          '재설정하려면 저장된 문의 내역을 모두 삭제해야 합니다.',
          style: TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(helpContext, false),
            child: const Text('돌아가기'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(helpContext, true),
            child: const Text('내역 삭제 후 재설정'),
          ),
        ],
      ),
    );
    if (reset != true) return;
    await GuestInquiryStorage.clear();
    if (dialogContext.mounted) Navigator.pop(dialogContext);
  }

  Future<String?> _requestPassword() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var obscure = true;
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (_, setDialogState) => AlertDialog(
      scrollable: true,
            title: const Text('문의 내역 잠금 해제'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '문의할 때 설정한 비밀번호를 입력해 주세요.\n이 기기에 저장된 문의 내역만 조회됩니다.',
                    style: TextStyle(fontSize: 13, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: controller,
                    autofocus: true,
                    obscureText: obscure,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: '조회 비밀번호',
                      hintText: '문의할 때 입력한 비밀번호',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: obscure ? '비밀번호 보기' : '비밀번호 숨기기',
                        onPressed: () =>
                            setDialogState(() => obscure = !obscure),
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) => value == null || value.length < 4
                        ? '비밀번호를 4자 이상 입력해 주세요.'
                        : null,
                    onFieldSubmitted: (_) {
                      if (formKey.currentState!.validate()) {
                        Navigator.pop(dialogContext, controller.text);
                      }
                    },
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => _showPasswordHelp(dialogContext),
                      child: const Text('비밀번호를 잊으셨나요?'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.pop(dialogContext, controller.text);
                  }
                },
                child: const Text('조회하기'),
              ),
            ],
          ),
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _unlock() async {
    final password = await _requestPassword();
    if (!mounted) return;
    if (password == null) {
      Navigator.pop(context);
      return;
    }
    await _loadForPassword(password);
  }

  Future<void> _loadForPassword(String password) async {
    setState(() => _loading = true);
    final records = await GuestInquiryStorage.loadForPassword(password);
    if (!mounted) return;
    setState(() {
      _records = records;
      _loading = false;
      _password = password;
      _errorMessage = records.isEmpty
          ? '일치하는 문의 내역이 없습니다. 비밀번호를 확인해 주세요.'
          : null;
    });
  }

  Future<void> _retryPassword() async {
    final password = await _requestPassword();
    if (!mounted || password == null) return;
    await _loadForPassword(password);
  }

  Future<void> _load() async {
    final records = await GuestInquiryStorage.loadForPassword(_password);
    if (!mounted) return;
    setState(() {
      _records = records;
      _errorMessage = records.isEmpty ? '일치하는 문의 내역이 없습니다.' : null;
    });
  }

  Future<void> _delete(GuestInquiryRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
      scrollable: true,
        title: const Text('문의 내역 삭제'),
        content: const Text('이 문의 내역을 삭제할까요? 삭제한 내역은 복구할 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제하기'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await GuestInquiryStorage.remove(record.id);
    await _load();
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
      scrollable: true,
        title: const Text('문의 내역 전체 삭제'),
        content: const Text(
          '이 기기에 저장된 비회원 문의 내역을 모두 삭제할까요?\n삭제한 내역은 복구할 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('전체 삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await GuestInquiryStorage.clear();
    await _load();
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${local.year}.${two(local.month)}.${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('비회원 문의 내역'),
        actions: [
          if (_records.isNotEmpty)
            IconButton(
              onPressed: _clearAll,
              tooltip: '문의 내역 전체 삭제',
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _records.isEmpty
          ? _buildEmptyState()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                itemCount: _records.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, index) => _buildRecordCard(_records[index]),
              ),
            ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 52,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 14),
            Text(
              _errorMessage ?? '저장된 비회원 문의 내역이 없습니다.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              '문의할 때 설정한 비밀번호와 일치하는 내역만\n이 기기에서 확인할 수 있습니다.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _retryPassword,
              icon: const Icon(Icons.lock_open_outlined),
              label: const Text('비밀번호 다시 입력'),
            ),
            TextButton(
              onPressed: () => _showPasswordHelp(context),
              child: const Text('비밀번호를 잊으셨나요?'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordCard(GuestInquiryRecord record) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.schedule_rounded, size: 17),
                const SizedBox(width: 6),
                Text(
                  _formatDate(record.createdAt),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => _delete(record),
                  tooltip: '이 문의 삭제',
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                ),
              ],
            ),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Text(
              record.message.isEmpty ? '일반 판매자 문의' : record.message,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _InfoChip(label: record.name, icon: Icons.person_outline),
                _InfoChip(label: record.phone, icon: Icons.phone_outlined),
                if (record.email.isNotEmpty)
                  _InfoChip(label: record.email, icon: Icons.email_outlined),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final String label;
  final IconData icon;

  const _InfoChip({required this.label, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
