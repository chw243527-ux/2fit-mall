import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../utils/theme.dart';

class AdminPermissionCatalog {
  static const labels = <String>[
    '운영 대시보드',
    '주문관리',
    '디자인요청',
    '배송관리',
    '채팅상담',
    '재고관리',
    '상품관리',
    '교환/반품',
    '리뷰관리',
    '배너관리',
    '직원관리',
    '회원관리',
    '공지관리',
    '매출통계',
    '카테고리관리',
    '섹션관리',
    '쿠폰관리',
    '색상관리',
    '단체주문관리',
    '정산·매입관리',
    '환불 내역',
    'NEXTR 결제 링크',
    '감사 로그',
    '분석 대시보드',
  ];

  static const roles = <String>[
    '총괄 관리자',
    '매장 관리자',
    '운영 매니저',
    'CS 담당',
    '콘텐츠 담당',
    '재고 담당',
  ];

  static const allTabs = <int>{
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
  };

  static const defaults = <String, Set<int>>{
    '총괄 관리자': allTabs,
    '매장 관리자': {0, 1, 2, 3, 4, 6, 7, 8, 10, 11, 12, 18, 19, 20, 21, 22, 23},
    '운영 매니저': {0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 18, 20, 21, 23},
    'CS 담당': {0, 1, 4, 7, 8, 11, 12, 20, 21},
    '콘텐츠 담당': {0, 6, 9, 14, 15, 16, 17, 23},
    '재고 담당': {0, 3, 5, 6, 7},
  };

  static Future<Set<int>> loadForRole(String role) async {
    final fallback = defaults[role] ?? allTabs;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('admin_role_permissions')
          .doc(role)
          .get();
      final raw = snap.data()?['allowedTabs'];
      if (raw is List) {
        return raw
            .map((value) => int.tryParse('$value'))
            .whereType<int>()
            .where((i) => i >= 0 && i < labels.length)
            .toSet();
      }
    } catch (_) {}
    return Set<int>.from(fallback);
  }

  static Future<Set<int>> loadForCurrentUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return <int>{};
    try {
      final token = await user.getIdTokenResult();
      if (token.claims?['adminRole'] == '총괄 관리자' ||
          user.email?.toLowerCase() == 'chw243527@gmail.com') {
        return Set<int>.from(allTabs);
      }
      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final role =
          (profile.data()?['staffRole'] as String?) ??
          (token.claims?['adminRole'] as String?) ??
          '총괄 관리자';
      return await loadForRole(role);
    } catch (_) {
      return Set<int>.from(allTabs);
    }
  }
}

class AdminRolePermissionsDialog extends StatefulWidget {
  const AdminRolePermissionsDialog({super.key});

  @override
  State<AdminRolePermissionsDialog> createState() =>
      _AdminRolePermissionsDialogState();
}

class _AdminRolePermissionsDialogState
    extends State<AdminRolePermissionsDialog> {
  String _role = AdminPermissionCatalog.roles.first;
  Set<int> _allowed = Set<int>.from(AdminPermissionCatalog.allTabs);
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load(_role);
  }

  Future<void> _load(String role) async {
    setState(() => _loading = true);
    final allowed = await AdminPermissionCatalog.loadForRole(role);
    if (!mounted) return;
    setState(() {
      _role = role;
      _allowed = allowed;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('admin_role_permissions')
          .doc(_role)
          .set({
            'role': _role,
            'allowedTabs': _allowed.toList()..sort(),
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
          });
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$_role 메뉴 권한을 저장했습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('권한 저장에 실패했습니다: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('역할별 메뉴 접근 권한'),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '선택한 역할의 관리자 메뉴 보기 권한을 설정합니다. 저장 후 해당 역할로 로그인한 계정에 적용됩니다.',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: _role,
                      decoration: const InputDecoration(
                        labelText: '역할',
                        border: OutlineInputBorder(),
                      ),
                      items: AdminPermissionCatalog.roles
                          .map(
                            (role) => DropdownMenuItem(
                              value: role,
                              child: Text(role),
                            ),
                          )
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value != null) _load(value);
                            },
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 4,
                      runSpacing: 0,
                      children: [
                        for (
                          var i = 0;
                          i < AdminPermissionCatalog.labels.length;
                          i++
                        )
                          SizedBox(
                            width: 260,
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                AdminPermissionCatalog.labels[i],
                                style: const TextStyle(fontSize: 13),
                              ),
                              value: _allowed.contains(i),
                              onChanged: _role == '총괄 관리자'
                                  ? null
                                  : (value) => setState(
                                      () => value == true
                                          ? _allowed.add(i)
                                          : _allowed.remove(i),
                                    ),
                            ),
                          ),
                      ],
                    ),
                    if (_role == '총괄 관리자')
                      const Text(
                        '총괄 관리자는 항상 모든 메뉴에 접근할 수 있습니다.',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        ElevatedButton(
          onPressed: _loading || _saving ? null : _save,
          child: Text(_saving ? '저장 중...' : '저장'),
        ),
      ],
    );
  }
}
