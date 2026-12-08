import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// 개인 데이터 로컬 저장 범위.
///
/// 로그인 상태에서는 Firebase UID를 사용해 계정별로 분리하고,
/// 비로그인 상태에서는 설치별 식별자를 사용해 같은 기기 안에서만 공유합니다.
class PersonalStorageScope {
  static const _deviceScopeKey = 'nextr_device_personal_scope_v1';
  static const _uuid = Uuid();
  static String? _cachedDeviceScope;
  static Future<String>? _deviceScopeFuture;

  static Future<String> current() async {
    final uid = FirebaseAuth.instance.currentUser?.uid.trim();
    if (uid != null && uid.isNotEmpty) return 'user_$uid';

    final cached = _cachedDeviceScope;
    if (cached != null && cached.isNotEmpty) return 'device_$cached';

    final inFlight = _deviceScopeFuture;
    if (inFlight != null) return 'device_${await inFlight}';

    final future = _loadOrCreateDeviceScope();
    _deviceScopeFuture = future;
    try {
      return 'device_${await future}';
    } finally {
      if (identical(_deviceScopeFuture, future)) {
        _deviceScopeFuture = null;
      }
    }
  }

  static Future<String> key(String baseKey) async {
    return '${baseKey}_${await current()}';
  }

  static Future<String> _loadOrCreateDeviceScope() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_deviceScopeKey)?.trim();
    if (saved != null && saved.isNotEmpty) {
      _cachedDeviceScope = saved;
      return saved;
    }
    final created = _uuid.v4();
    _cachedDeviceScope = created;
    await prefs.setString(_deviceScopeKey, created);
    return created;
  }
}
