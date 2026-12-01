import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// 결제 전 단체주문 상담서를 서버에 제출하는 서비스입니다.
class GroupOrderInquiryService {
  static const _baseUrl = 'https://us-central1-fit-mall.cloudfunctions.net';

  static Future<Map<String, dynamic>> submit({
    required Map<String, dynamic> inquiry,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('단체주문서를 제출하려면 로그인이 필요합니다.');
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('인증이 만료되었습니다. 다시 로그인해 주세요.');
    }

    final response = await http
        .post(
          Uri.parse('$_baseUrl/submitGroupOrderInquiry'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(inquiry),
        )
        .timeout(const Duration(seconds: 30));

    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body);
    final data = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data['error'] as String? ?? '단체주문서 제출에 실패했습니다.');
    }
    return data;
  }
}
