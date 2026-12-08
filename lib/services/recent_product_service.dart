import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'personal_storage_scope.dart';

/// 최근 본 상품 운영 설정.
///
/// maxItems는 1~20개, expiryDays는 0이면 만료 없음입니다.
class RecentProductSettings {
  final int maxItems;
  final int expiryDays;

  const RecentProductSettings({this.maxItems = 10, this.expiryDays = 0});

  RecentProductSettings normalized() => RecentProductSettings(
    maxItems: maxItems.clamp(1, 20).toInt(),
    expiryDays: expiryDays.clamp(0, 365).toInt(),
  );

  factory RecentProductSettings.fromMap(Map<String, dynamic>? data) {
    return RecentProductSettings(
      maxItems: (data?['maxItems'] as num?)?.toInt() ?? 10,
      expiryDays: (data?['expiryDays'] as num?)?.toInt() ?? 0,
    ).normalized();
  }

  Map<String, dynamic> toMap() => {
    'maxItems': maxItems,
    'expiryDays': expiryDays,
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

/// 최근 본 상품 로컬 기록 서비스.
///
/// 로그인 여부와 무관하게 동작하며 상품 자체는 기기에 저장합니다.
/// 노출 개수·만료 기간은 관리자가 Firestore에서 조정할 수 있습니다.
class RecentProductService {
  static const _storageKey = 'nextr_recent_products_v2';
  static const _settingsCacheKey = 'nextr_recent_product_settings_v1';
  static const _settingsPath = 'app_settings/recent_product_settings';
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static Future<RecentProductSettings> loadSettings({
    bool refreshRemote = true,
  }) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (refreshRemote) {
        try {
          final snapshot = await _db
              .doc(_settingsPath)
              .get(const GetOptions(source: Source.server));
          if (snapshot.exists) {
            final settings = RecentProductSettings.fromMap(snapshot.data());
            await prefs.setString(
              _settingsCacheKey,
              jsonEncode({
                'maxItems': settings.maxItems,
                'expiryDays': settings.expiryDays,
              }),
            );
            return settings;
          }
        } catch (_) {
          // 네트워크·Firestore 오류가 있어도 아래 로컬 캐시를 사용합니다.
        }
      }
      final cached = prefs.getString(_settingsCacheKey);
      if (cached != null) {
        final decoded = jsonDecode(cached);
        if (decoded is Map) {
          return RecentProductSettings.fromMap(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      // 공개 설정을 읽지 못해도 기본값으로 계속 동작합니다.
    }
    return const RecentProductSettings();
  }

  static Future<bool> saveSettings(RecentProductSettings settings) async {
    try {
      final normalized = settings.normalized();
      await _db
          .doc(_settingsPath)
          .set(normalized.toMap(), SetOptions(merge: true));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _settingsCacheKey,
        jsonEncode({
          'maxItems': normalized.maxItems,
          'expiryDays': normalized.expiryDays,
        }),
      );
      revision.value++;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> record(ProductModel product) async {
    if (product.id.trim().isEmpty || !product.isActive) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final storageKey = await PersonalStorageScope.key(_storageKey);
      // 홈 진입 시 원격 설정을 동기화하고, 상세페이지에서는 캐시를 사용해
      // 상품을 볼 때마다 Firestore를 다시 조회하지 않습니다.
      final settings = await loadSettings(refreshRemote: false);
      final current = await _read(prefs, settings, storageKey);
      current.removeWhere((item) => item.product.id == product.id);
      current.insert(0, _RecentProduct(product, DateTime.now()));
      final limited = current
          .take(settings.maxItems)
          .map((item) => jsonEncode(item.toMap()))
          .toList();
      await prefs.setStringList(storageKey, limited);
      revision.value++;
    } catch (_) {
      // 최근 본 상품은 부가 기능이므로 저장 실패가 상품 상세 이용을 막지 않도록 합니다.
    }
  }

  static Future<List<ProductModel>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storageKey = await PersonalStorageScope.key(_storageKey);
      final settings = await loadSettings();
      final entries = await _read(prefs, settings, storageKey);
      final limited = entries.take(settings.maxItems).toList();
      if (limited.length != entries.length) {
        await prefs.setStringList(
          storageKey,
          limited.map((item) => jsonEncode(item.toMap())).toList(),
        );
      }
      return limited.map((item) => item.product).toList();
    } catch (_) {
      return <ProductModel>[];
    }
  }

  static Future<List<_RecentProduct>> _read(
    SharedPreferences prefs,
    RecentProductSettings settings,
    String storageKey,
  ) async {
    final raw = prefs.getStringList(storageKey) ?? const <String>[];
    final result = <_RecentProduct>[];
    final cutoff = settings.expiryDays > 0
        ? DateTime.now().subtract(Duration(days: settings.expiryDays))
        : null;

    for (final encoded in raw) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is! Map) continue;
        final map = Map<String, dynamic>.from(decoded);
        // v1 구버전은 상품 맵 자체를 저장했으므로 계속 읽을 수 있습니다.
        final productData = map['product'] is Map
            ? Map<String, dynamic>.from(map['product'] as Map)
            : map;
        final product = ProductModel.fromJson(productData);
        final viewedAt = map['viewedAt'] is String
            ? DateTime.tryParse(map['viewedAt'] as String)
            : null;
        // 구버전 데이터에는 조회 시각이 없으므로, 만료 정책이 켜진 뒤에는
        // 오래된 것으로 간주하여 새 정책이 확실히 적용되도록 제외합니다.
        if (!product.isActive ||
            (cutoff != null &&
                (viewedAt == null || viewedAt.isBefore(cutoff)))) {
          continue;
        }
        if (result.every((item) => item.product.id != product.id)) {
          result.add(_RecentProduct(product, viewedAt));
        }
      } catch (_) {
        // 손상된 한 항목 때문에 나머지 최근 본 상품을 버리지 않습니다.
      }
    }
    return result;
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(await PersonalStorageScope.key(_storageKey));
      revision.value++;
    } catch (_) {}
  }
}

class _RecentProduct {
  final ProductModel product;
  final DateTime? viewedAt;

  const _RecentProduct(this.product, this.viewedAt);

  Map<String, dynamic> toMap() => {
    'product': product.toJson(),
    'viewedAt': (viewedAt ?? DateTime.now()).toIso8601String(),
  };
}
