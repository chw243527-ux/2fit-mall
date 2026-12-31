import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../../services/notification_service.dart';
import '../../utils/theme.dart';

class AdminNotificationCenter extends StatefulWidget {
  const AdminNotificationCenter({super.key});

  @override
  State<AdminNotificationCenter> createState() =>
      _AdminNotificationCenterState();
}

class _AdminNotificationCenterState extends State<AdminNotificationCenter> {
  static const _baseUrl = 'https://us-central1-fit-mall.cloudfunctions.net';

  final List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  String? _error;
  DateTime? _lastLoadedAt;
  String? _testingBrowser;

  @override
  void initState() {
    super.initState();
    _loadDeadLetters();
  }

  Future<String> _token() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('관리자 로그인이 확인되지 않습니다.');
    }
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('관리자 인증 토큰을 갱신할 수 없습니다.');
    }
    return token;
  }

  Future<void> _loadDeadLetters() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await http.get(
        Uri.parse(
          '$_baseUrl/listDeadLetterBankTransferNotifications?limit=100',
        ),
        headers: {'Authorization': 'Bearer ${await _token()}'},
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('조회에 실패했습니다. (${response.statusCode})');
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final rawItems = decoded['items'];
      final nextItems = rawItems is List
          ? rawItems
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(nextItems);
        _lastLoadedAt = DateTime.now();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _replay(Map<String, dynamic> item) async {
    final orderId = item['orderId']?.toString() ?? '';
    if (orderId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
      scrollable: true,
        title: const Text('알림 Replay 확인'),
        content: Text(
          '주문번호 $orderId의 만료 무통장입금 알림을 다시 발송합니다.\n\n'
          'Replay는 실제 구매자 알림톡·이메일을 발송할 수 있습니다. 계속하시겠습니까?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Replay 실행'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/replayDeadLetterBankTransferNotification'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${await _token()}',
        },
        body: jsonEncode({'orderId': orderId}),
      );
      if (!mounted) return;
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '$orderId 알림 Replay를 실행했습니다.'
                : 'Replay에 실패했습니다. (${response.statusCode})',
          ),
          backgroundColor: ok ? AppColors.success : AppColors.error,
        ),
      );
      if (ok) await _loadDeadLetters();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Replay를 실행할 수 없습니다: $error'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _testBrowserNotification() async {
    if (_testingBrowser != null) return;
    setState(() => _testingBrowser = 'testing');
    try {
      final granted = await AdminWebNotifier.requestPermission();
      if (granted) {
        await AdminWebNotifier.notifyChatInquiry(
          userName: '관리자 테스트',
          message: '브라우저 알림 연결 테스트입니다. 실제 구매자에게 발송되지 않습니다.',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            granted ? '브라우저 테스트 알림을 전송했습니다.' : '브라우저 알림 권한이 허용되지 않았습니다.',
          ),
          backgroundColor: granted ? AppColors.success : AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _testingBrowser = null);
    }
  }

  String _formatTime(dynamic value) {
    if (value == null) return '시간 없음';
    if (value is String) return value.replaceFirst('T', ' ').split('.').first;
    if (value is Map && value['_seconds'] is num) {
      final date = DateTime.fromMillisecondsSinceEpoch(
        (value['_seconds'] as num).toInt() * 1000,
      ).toLocal();
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')} '
          '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final failedCount = _items.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('알림 운영센터'),
        actions: [
          IconButton(
            tooltip: '새로고침',
            onPressed: _loading ? null : _loadDeadLetters,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadDeadLetters,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '알림 진단',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('브라우저 권한: ${AdminWebNotifier.permissionStatus}'),
                    Text('Dead Letter: $failedCount건'),
                    if (_lastLoadedAt != null)
                      Text('마지막 조회: ${_formatTime(_lastLoadedAt)}'),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _testingBrowser == null
                          ? _testBrowserNotification
                          : null,
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: Text(
                        _testingBrowser == null
                            ? '브라우저 테스트 알림 보내기'
                            : '브라우저 알림 테스트 중...',
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '테스트 알림은 관리자 브라우저에만 표시되며 구매자에게 전송되지 않습니다.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Dead Letter 목록',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '$failedCount건',
                  style: const TextStyle(color: AppColors.error),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading && _items.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null && _items.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('조회 오류: $_error'),
                ),
              )
            else if (_items.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('현재 Dead Letter 알림이 없습니다.')),
                ),
              )
            else
              ..._items.map(
                (item) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(item['orderId']?.toString() ?? '주문번호 없음'),
                    subtitle: Text(
                      '시도 ${item['attempts'] ?? 0}회 · '
                      '${_formatTime(item['updatedAt'])}\n'
                      '${item['deadLetterReason'] ?? '사유 없음'}',
                    ),
                    isThreeLine: true,
                    trailing: FilledButton.tonal(
                      onPressed: () => _replay(item),
                      child: const Text('Replay'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
