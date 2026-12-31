import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/nextr_payment_link_service.dart';
import '../../utils/theme.dart';

class AdminGroupOrderInquiryTab extends StatefulWidget {
  const AdminGroupOrderInquiryTab({super.key});

  @override
  State<AdminGroupOrderInquiryTab> createState() =>
      _AdminGroupOrderInquiryTabState();
}

class _AdminGroupOrderInquiryTabState extends State<AdminGroupOrderInquiryTab> {
  String _query = '';
  String _status = 'all';
  bool _busy = false;

  Stream<QuerySnapshot<Map<String, dynamic>>> get _stream => FirebaseFirestore
      .instance
      .collection('group_order_inquiries')
      .orderBy('createdAt', descending: true)
      .limit(100)
      .snapshots();

  String _statusLabel(String status) => switch (status) {
    'submitted' => '접수 완료',
    'reviewing' => '확인 중',
    'revision_requested' => '보완 요청',
    'consultation_complete' => '상담완료',
    'payment_pending' => '결제 대기',
    'paid' => '결제 완료',
    'design_review' => '디자인 수정중',
    'cancelled' => '취소',
    _ => status.isEmpty ? '접수 완료' : status,
  };

  Color _statusColor(String status) => switch (status) {
    'paid' => AppColors.success,
    'payment_pending' => AppColors.primary,
    'consultation_complete' => AppColors.primary,
    'design_review' => AppColors.warning,
    'revision_requested' => AppColors.warning,
    'cancelled' => AppColors.error,
    _ => AppColors.info,
  };

  String _money(dynamic value) => '${(value as num? ?? 0).toInt()}'
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

  String _date(dynamic value) {
    DateTime? date;
    if (value is Timestamp) date = value.toDate();
    if (value is DateTime) date = value;
    if (date == null) return '-';
    return '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _filtered(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final query = _query.trim().toLowerCase();
    return snapshot.docs.where((doc) {
      final d = doc.data();
      final status = '${d['status'] ?? 'submitted'}';
      if (_status != 'all' && status != _status) return false;
      if (query.isEmpty) return true;
      final product = (d['product'] as Map?)?.cast<String, dynamic>() ?? {};
      final haystack = [
        d['orderNumber'],
        d['teamName'],
        d['managerName'],
        d['phone'],
        product['name'],
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.background,
    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        final docs = snapshot.hasData ? _filtered(snapshot.data!) : const [];
        return Column(
          children: [
            _toolbar(docs.length),
            Expanded(
              child:
                  snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : docs.isEmpty
                  ? const Center(child: Text('조건에 맞는 상담 주문서가 없습니다.'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _card(docs[i]),
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _toolbar(int count) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '단체주문 상담서',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              '$count건',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  hintText: '주문번호·팀명·담당자·상품 검색',
                  prefixIcon: Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 130,
              child: DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '상태',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('전체')),
                  DropdownMenuItem(value: 'submitted', child: Text('접수 완료')),
                  DropdownMenuItem(value: 'reviewing', child: Text('확인 중')),
                  DropdownMenuItem(
                    value: 'consultation_complete',
                    child: Text('상담완료'),
                  ),
                  DropdownMenuItem(
                    value: 'payment_pending',
                    child: Text('결제 대기'),
                  ),
                  DropdownMenuItem(value: 'paid', child: Text('결제 완료')),
                ],
                onChanged: (value) => setState(() => _status = value ?? 'all'),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _card(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final product = (d['product'] as Map?)?.cast<String, dynamic>() ?? {};
    final status = '${d['status'] ?? 'submitted'}';
    final color = _statusColor(status);
    return InkWell(
      onTap: () => _showDetail(doc),
      borderRadius: BorderRadius.circular(12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${d['teamName'] ?? '팀명 미입력'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  _badge(_statusLabel(status), color),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                '${d['orderNumber'] ?? doc.id} · ${_date(d['createdAt'])}',
                style: const TextStyle(fontSize: 11, color: AppColors.textHint),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _meta(Icons.checkroom_outlined, '${product['name'] ?? '-'}'),
                  _meta(Icons.groups_outlined, '${d['quantity'] ?? 0}장'),
                  _meta(Icons.person_outline, '${d['managerName'] ?? '-'}'),
                  _meta(
                    Icons.payments_outlined,
                    d['pricing']?['finalAmount'] == null
                        ? '금액 미정'
                        : '₩${_money(d['pricing']['finalAmount'])}',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '주문서 확인 및 결제링크 생성  ›',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );

  Widget _meta(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: AppColors.textSecondary),
      const SizedBox(width: 4),
      Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    ],
  );

  Future<void> _showDetail(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final d = doc.data();
    final product = (d['product'] as Map?)?.cast<String, dynamic>() ?? {};
    final options = (d['options'] as Map?)?.cast<String, dynamic>() ?? {};
    final shipping = (d['shipping'] as Map?)?.cast<String, dynamic>() ?? {};
    final members = (d['members'] as List?) ?? const [];
    final pricing = (d['pricing'] as Map?)?.cast<String, dynamic>() ?? {};
    final amount = TextEditingController(
      text: pricing['finalAmount'] == null ? '' : '${pricing['finalAmount']}',
    );
    final memo = TextEditingController(text: '${d['memo'] ?? ''}');
    final tracking = TextEditingController(
      text: '${d['trackingNumber'] ?? ''}',
    );
    String selectedStatus = '${d['status'] ?? 'submitted'}';
    String? generatedUrl = d['paymentLinkUrl'] as String?;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
      scrollable: true,
          title: Text('${d['orderNumber'] ?? '단체주문 상담서'}'),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _line('팀명', '${d['teamName'] ?? '-'}'),
                  _line('상품', '${product['name'] ?? '-'}'),
                  _line('수량', '${d['quantity'] ?? '-'}장'),
                  _line(
                    '담당자',
                    '${d['managerName'] ?? '-'} / ${d['phone'] ?? '-'}',
                  ),
                  _line(
                    '색상',
                    '${options['colorName'] ?? '-'} ${options['colorHex'] ?? ''}',
                  ),
                  _line('하의 길이', '${options['bottomLength'] ?? '-'}'),
                  _line(
                    '배송지',
                    '${shipping['address1'] ?? '상담 시 확인'} ${shipping['address2'] ?? ''}',
                  ),
                  const Divider(height: 24),
                  const Text(
                    '주문자별 사이즈',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  ...members.map((raw) {
                    final member = (raw as Map).cast<String, dynamic>();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${member['index'] ?? ''}. ${member['name'] ?? '-'} · ${member['gender'] ?? '-'} · ${member['topSize'] ?? member['bottomSize'] ?? '-'}',
                      ),
                    );
                  }),
                  if ((d['design'] as Map?)?['request'] != null)
                    _line('디자인 요구사항', '${(d['design'] as Map)['request']}'),
                  const SizedBox(height: 14),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '최종 결제금액',
                      suffixText: '원',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: memo,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: '결제 안내 메모',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue:
                        const [
                          'submitted',
                          'reviewing',
                          'revision_requested',
                          'consultation_complete',
                          'payment_pending',
                          'paid',
                          'design_review',
                          'processing',
                          'shipped',
                          'delivered',
                          'cancelled',
                        ].contains(selectedStatus)
                        ? selectedStatus
                        : 'submitted',
                    decoration: const InputDecoration(
                      labelText: '주문상태',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'submitted',
                        child: Text('접수 완료'),
                      ),
                      DropdownMenuItem(value: 'reviewing', child: Text('확인 중')),
                      DropdownMenuItem(
                        value: 'revision_requested',
                        child: Text('보완 요청'),
                      ),
                      DropdownMenuItem(
                        value: 'consultation_complete',
                        child: Text('상담완료'),
                      ),
                      DropdownMenuItem(
                        value: 'payment_pending',
                        child: Text('결제 대기'),
                      ),
                      DropdownMenuItem(value: 'paid', child: Text('결제 완료')),
                      DropdownMenuItem(
                        value: 'design_review',
                        child: Text('디자인 수정중'),
                      ),
                      DropdownMenuItem(
                        value: 'processing',
                        child: Text('제작·준비 중'),
                      ),
                      DropdownMenuItem(value: 'shipped', child: Text('배송 중')),
                      DropdownMenuItem(
                        value: 'delivered',
                        child: Text('배송 완료'),
                      ),
                      DropdownMenuItem(value: 'cancelled', child: Text('취소')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => selectedStatus = value);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tracking,
                    decoration: const InputDecoration(
                      labelText: '운송장번호',
                      hintText: '배송 시작 시 입력하면 구매자가 배송조회에 사용할 수 있습니다.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (generatedUrl != null) ...[
                    const SizedBox(height: 12),
                    SelectableText(
                      generatedUrl!,
                      style: const TextStyle(color: AppColors.primary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('닫기'),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      setDialogState(() {});
                      try {
                        if (selectedStatus == 'consultation_complete' &&
                            generatedUrl == null) {
                          final value = int.tryParse(
                            amount.text.replaceAll(',', '').trim(),
                          );
                          if (value == null || value < 100) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    '상담완료로 변경하려면 최종 결제금액을 입력해 주세요.',
                                  ),
                                ),
                              );
                            }
                            return;
                          }
                          await _createAndSendLink(
                            doc,
                            value,
                            memo.text.trim(),
                            (url) {
                              generatedUrl = url;
                              // 결제링크가 발급된 순간부터 상담완료가 아니라
                              // 구매자의 결제를 기다리는 상태로 표시합니다.
                              selectedStatus = 'payment_pending';
                              setDialogState(() {});
                            },
                          );
                          if (generatedUrl == null) return;
                        }
                        await doc.reference.update({
                          'status': selectedStatus,
                          'trackingNumber': tracking.text.trim(),
                          'updatedAt': FieldValue.serverTimestamp(),
                        });
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('주문상태와 운송장번호를 저장했습니다.'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text('저장 실패: $e')));
                        }
                      }
                    },
              icon: const Icon(Icons.save_outlined),
              label: const Text('상태·배송 저장'),
            ),
            if (generatedUrl != null)
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: generatedUrl!));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('결제링크를 복사했습니다.')),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('링크 복사'),
              ),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final value = int.tryParse(
                        amount.text.replaceAll(',', '').trim(),
                      );
                      if (value == null || value < 100) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('최종 결제금액을 입력해 주세요.')),
                        );
                        return;
                      }
                      setDialogState(() {});
                      await _createAndSendLink(doc, value, memo.text.trim(), (
                        url,
                      ) {
                        generatedUrl = url;
                        setDialogState(() {});
                      });
                    },
              icon: const Icon(Icons.link_rounded),
              label: Text(generatedUrl == null ? '결제링크 생성' : '새 결제링크 생성'),
            ),
            if (generatedUrl != null)
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: generatedUrl!));
                  final uri = Uri.parse('https://pf.kakao.com/_MQxjXX/chat');
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.send_rounded),
                label: const Text('카카오채널 열기'),
              ),
          ],
        ),
      ),
    );
    amount.dispose();
    memo.dispose();
    tracking.dispose();
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '-' : value,
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ],
    ),
  );

  Future<void> _createAndSendLink(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    int amount,
    String memo,
    void Function(String url) onCreated,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = doc.data();
      final product = (d['product'] as Map?)?.cast<String, dynamic>() ?? {};
      final shipping = (d['shipping'] as Map?)?.cast<String, dynamic>() ?? {};
      final address =
          '${shipping['address1'] ?? '상담 시 확인'} ${shipping['address2'] ?? ''}'
              .trim();
      final result = await NextrPaymentLinkService.create(
        productId: '${product['id'] ?? ''}',
        quantity: (d['quantity'] as num?)?.toInt() ?? 0,
        customerName: '${d['managerName'] ?? d['teamName'] ?? ''}',
        customerPhone: '${d['phone'] ?? ''}',
        deliveryAddress: address.isEmpty ? '상담 시 확인' : address,
        memo: '[상담 주문번호 ${d['orderNumber'] ?? doc.id}] $memo',
        finalAmount: amount,
        inquiryId: doc.id,
        groupOrderNumber: '${d['orderNumber'] ?? ''}',
      );
      final url = result['url'] as String?;
      if (url == null || url.isEmpty) throw Exception('결제링크가 생성되지 않았습니다.');
      await doc.reference.update({
        'status': 'payment_pending',
        'paymentLinkId': result['linkId'],
        'paymentLinkUrl': url,
        'pricing.finalAmount': amount,
        'pricing.paymentLinkToken': result['linkId'],
        'paymentLinkCreatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await Clipboard.setData(ClipboardData(text: url));
      onCreated(url);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('결제링크를 생성하고 복사했습니다. 카카오채널에서 전달해 주세요.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
