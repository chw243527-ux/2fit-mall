import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GuestInquiryRecord {
  final String id;
  final DateTime createdAt;
  final String name;
  final String phone;
  final String email;
  final String message;
  final String passwordHash;

  const GuestInquiryRecord({
    required this.id,
    required this.createdAt,
    required this.name,
    required this.phone,
    required this.email,
    required this.message,
    required this.passwordHash,
  });

  factory GuestInquiryRecord.fromJson(Map<String, dynamic> json) {
    return GuestInquiryRecord(
      id: json['id']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      passwordHash: json['passwordHash']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'name': name,
    'phone': phone,
    'email': email,
    'message': message,
    'passwordHash': passwordHash,
  };
}

class GuestInquiryStorage {
  const GuestInquiryStorage._();

  static const _historyKey = 'guest_inquiry_history_v1';
  static const _legacyHistoryKey = _historyKey;
  static const _secureOptions = AndroidOptions(
    encryptedSharedPreferences: true,
  );
  static const _secureStorage = FlutterSecureStorage();

  static Future<String?> _readRaw() async {
    try {
      final secureRaw = await _secureStorage.read(
        key: _historyKey,
        aOptions: _secureOptions,
      );
      if (secureRaw != null && secureRaw.isNotEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_legacyHistoryKey);
        } catch (_) {}
        return secureRaw;
      }
    } catch (_) {}

    // 기존 SharedPreferences 저장값을 한 번만 읽어 보안 저장소로 이전합니다.
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyRaw = prefs.getString(_legacyHistoryKey);
      if (legacyRaw != null && legacyRaw.isNotEmpty) {
        try {
          await _secureStorage.write(
            key: _historyKey,
            value: legacyRaw,
            aOptions: _secureOptions,
          );
          await prefs.remove(_legacyHistoryKey);
        } catch (_) {}
      }
      return legacyRaw;
    } catch (_) {
      return null;
    }
  }

  static Future<List<GuestInquiryRecord>> load() async {
    try {
      final raw = await _readRaw();
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (item) =>
                GuestInquiryRecord.fromJson(Map<String, dynamic>.from(item)),
          )
          .where((item) => item.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String hashPassword(String password) =>
      sha256.convert(utf8.encode(password)).toString();

  static Future<List<GuestInquiryRecord>> loadForPassword(
    String password,
  ) async {
    final hash = hashPassword(password);
    final records = await load();
    return records.where((record) => record.passwordHash == hash).toList();
  }

  static Future<void> add({
    required String name,
    required String phone,
    required String email,
    required String message,
    required String password,
  }) async {
    final records = await load();
    final record = GuestInquiryRecord(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      name: name,
      phone: phone,
      email: email,
      message: message,
      passwordHash: hashPassword(password),
    );
    records.insert(0, record);
    await _save(records.take(50).toList());
  }

  static Future<void> remove(String id) async {
    final records = await load();
    await _save(records.where((item) => item.id != id).toList());
  }

  static Future<void> clear() async {
    try {
      await _secureStorage.delete(key: _historyKey, aOptions: _secureOptions);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyHistoryKey);
    } catch (_) {}
  }

  static Future<void> _save(List<GuestInquiryRecord> records) async {
    final encoded = jsonEncode(records.map((item) => item.toJson()).toList());
    try {
      await _secureStorage.write(
        key: _historyKey,
        value: encoded,
        aOptions: _secureOptions,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyHistoryKey);
    } catch (_) {
      // 보안 저장소를 사용할 수 없는 플랫폼에서는 기존 저장소로 동작을 유지합니다.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_legacyHistoryKey, encoded);
    }
  }
}
