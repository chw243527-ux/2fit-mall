// banner_service.dart — Firestore /banners 컬렉션 CRUD
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/models.dart';

class BannerService {
  static final _col = FirebaseFirestore.instance.collection('banners');

  // ── 실시간 스트림 (active + 기간 조건 만족) ──────────────────
  // active=true이고, 현재 시각이 startDate~endDate 범위 내인 배너만 반환
  static Stream<List<BannerModel>> watchActiveBanners() {
    return _col.where('active', isEqualTo: true).snapshots().map((snap) {
      // ignore: unused_local_variable
      final now = DateTime.now();
      final list = snap.docs
          .map((d) => BannerModel.fromFirestore(d.data(), d.id))
          .where((b) => b.isInSchedule) // 기간 필터
          .toList();
      list.sort((a, b) => a.order.compareTo(b.order));
      return list;
    });
  }

  // ── 전체 스트림 (관리자용) ────────────────────────────────
  // NOTE: orderBy는 단일 필드 정렬이어도 복합 where와 함께 쓰면 인덱스 필요
  //       → 전체 가져와서 클라이언트 정렬로 대체
  static Stream<List<BannerModel>> watchAllBanners() {
    return _col.snapshots().map((snap) {
      final list = snap.docs
          .map((d) => BannerModel.fromFirestore(d.data(), d.id))
          .toList();
      // 클라이언트 측 order 정렬
      list.sort((a, b) => a.order.compareTo(b.order));
      return list;
    });
  }

  // ── 단건 조회 ────────────────────────────────────────────
  static Future<BannerModel?> getBanner(String id) async {
    try {
      final doc = await _col.doc(id).get();
      if (!doc.exists) return null;
      return BannerModel.fromFirestore(
        doc.data() as Map<String, dynamic>,
        doc.id,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return null;
    }
  }

  // ── 추가 ─────────────────────────────────────────────────
  static Future<String?> addBanner(BannerModel banner) async {
    try {
      final ref = await _col.add(banner.toFirestore());
      return ref.id;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return null;
    }
  }

  // ── 수정 (부분 업데이트) ──────────────────────────────────
  static Future<bool> updateBanner(
    String id,
    Map<String, dynamic> fields,
  ) async {
    try {
      await _col.doc(id).update(fields);
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  // ── 전체 교체 ─────────────────────────────────────────────
  static Future<bool> setBanner(BannerModel banner) async {
    try {
      await _col.doc(banner.id).set(banner.toFirestore());
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  // ── 삭제 ─────────────────────────────────────────────────
  static Future<bool> deleteBanner(String id) async {
    try {
      await _col.doc(id).delete();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  // ── 순서 일괄 업데이트 ────────────────────────────────────
  static Future<void> reorderBanners(List<BannerModel> banners) async {
    final batch = FirebaseFirestore.instance.batch();
    for (int i = 0; i < banners.length; i++) {
      batch.update(_col.doc(banners[i].id), {'order': i});
    }
    await batch.commit();
  }

  // ── 초기 데이터 시드 (DB 비어있을 때 1회 실행) ───────────
  static Future<void> seedDefaultBanners() async {
    try {
      final snap = await _col.limit(1).get();
      if (snap.docs.isNotEmpty) return; // 이미 데이터 있음

      final defaults = [
        const BannerModel(
          id: 'banner_1',
          order: 0,
          title: '2025 S/S 신상품',
          tag: 'NEW ARRIVALS',
          titleKo: '새로운 시즌이\n시작됩니다',
          titleEn: 'NEW SEASON\nSTARTS',
          ctaKo: '신상품 보러가기',
          ctaEn: 'VIEW NEW ARRIVALS',
          imageUrl:
              'https://www.genspark.ai/api/files/s/0A333RJO?cache_control=3600',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
          accentColor: 0xFFE53935,
          btnAction: 0,
        ),
        const BannerModel(
          id: 'banner_2',
          order: 1,
          title: '베스트셀러',
          tag: 'BEST SELLER',
          titleKo: '가장 많이\n선택받은 NEXTR',
          titleEn: 'MOST\nLOVED NEXTR',
          ctaKo: '베스트 상품 보기',
          ctaEn: 'SHOP BEST',
          imageUrl:
              'https://www.genspark.ai/api/files/s/wc91nP9e?cache_control=3600',
          accentColor: 0xFFFF6B35,
          btnAction: 1,
        ),
        const BannerModel(
          id: 'banner_3',
          order: 2,
          title: '단체주문 전문',
          tag: 'GROUP ORDER',
          titleKo: '팀 유니폼\n맞춤 제작 전문',
          titleEn: 'CUSTOM\nTEAM UNIFORM',
          ctaKo: '단체주문 알아보기',
          ctaEn: 'GROUP ORDER',
          imageUrl:
              'https://www.genspark.ai/api/files/s/8ed64BLu?cache_control=3600',
          accentColor: 0xFF1565C0,
          btnAction: 2,
        ),
      ];

      final batch = FirebaseFirestore.instance.batch();
      for (final b in defaults) {
        batch.set(_col.doc(b.id), b.toFirestore());
      }
      await batch.commit();
      if (kDebugMode) debugPrint('BannerService: 기본 배너 3개 시드 완료');
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  /// 코드에만 존재하던 겨울 대표 배너를 관리자 관리 대상에 편입합니다.
  /// 문서가 이미 있으면 관리자에서 수정·숨김 처리한 값을 유지합니다.
  static Future<void> ensureWinterMainBanner() async {
    try {
      final ref = _col.doc('winter_puffer_main');
      final snap = await ref.get();
      if (snap.exists) return;
      final existing = await _col.get();
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in existing.docs) {
        final current = (doc.data()['order'] as num?)?.toInt() ?? 99;
        batch.update(_col.doc(doc.id), {'order': current + 1});
      }
      batch.set(
        ref,
        const BannerModel(
          id: 'winter_puffer_main',
          order: 0,
          title: '겨울 신상품 화이트 패딩',
          tag: 'WINTER NEW ARRIVALS',
          titleKo: '겨울 신상품\n화이트 패딩',
          titleEn: 'WINTER NEW\nARRIVALS',
          ctaKo: '기획전 보러가기',
          ctaEn: 'VIEW COLLECTION',
          imageUrl: 'assets/images/winter/winter_new_arrivals_banner.jpg',
          accentColor: 0xFF263238,
          btnAction: 5,
        ).toFirestore(),
      );
      await batch.commit();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  /// 코드에만 존재하던 컬렉션·단체주문 배너를 관리자 관리 대상으로 편입합니다.
  /// 이미 문서가 있으면 active/order 등 관리자가 바꾼 값을 유지합니다.
  static Future<void> ensureManagedCollectionBanners() async {
    const defaults = <BannerModel>[
      BannerModel(
        id: 'singlet_collection_2026',
        order: 1,
        title: '2FIT 싱글렛 컬렉션',
        tag: 'PERFORMANCE / NEW SEASON',
        titleKo: '컬러와 그래픽으로 완성한\n싱글렛',
        titleEn: '2FIT SINGLET\nCOLLECTION',
        ctaKo: '싱글렛 제품 보기',
        ctaEn: 'VIEW SINGLET COLLECTION',
        imageUrl: 'assets/images/banners/2fit_singlet_current_style_pc.png',
        mobileImageUrl:
            'assets/images/banners/2fit_singlet_current_style_mobile_actual.png',
        accentColor: 0xFF111827,
        btnAction: 5,
      ),
      BannerModel(
        id: 'tank_collection_2026',
        order: 2,
        title: '2FIT 슬리브리스 컬렉션',
        tag: 'PERFORMANCE SLEEVELESS COLLECTION',
        titleKo: '가볍게 움직이고\n선명하게 완성하는 슬리브리스',
        titleEn: 'MOVE LIGHT\nPERFORM BRIGHT',
        ctaKo: '슬리브리스 제품 보기',
        ctaEn: 'VIEW SLEEVELESS COLLECTION',
        imageUrl: 'assets/images/banners/tank_collection_pc.webp',
        mobileImageUrl: 'assets/images/banners/tank_collection_mobile.webp',
        accentColor: 0xFF173B46,
        btnAction: 7,
      ),
      BannerModel(
        id: 'elite_order_guide',
        order: 999,
        title: '엘리트 단체주문 안내',
        tag: 'ELITE GROUP ORDER',
        titleKo: '팀을 위한 단체주문\n이렇게 진행하세요',
        titleEn: 'ELITE GROUP ORDER\nHOW IT WORKS',
        ctaKo: '주문 방법 보기',
        ctaEn: 'VIEW ORDER GUIDE',
        imageUrl: 'assets/images/banners/group_order_guide_pc.webp',
        mobileImageUrl:
            'assets/images/banners/group_order_guide_mobile.webp',
        accentColor: 0xFF111827,
        btnAction: 4,
      ),
    ];

    try {
      final batch = FirebaseFirestore.instance.batch();
      var added = false;
      for (final banner in defaults) {
        final ref = _col.doc(banner.id);
        final snap = await ref.get();
        if (snap.exists) {
          // 기존 코드 전용 단체주문 배너가 문서로 이미 만들어진 경우에만
          // 비어 있는 미디어를 새 운영 asset으로 채웁니다. active/order와
          // 관리자가 수정한 문구는 그대로 보존합니다.
          if (banner.id == 'elite_order_guide' &&
              (snap.data()?['imageUrl'] as String? ?? '').trim().isEmpty) {
            batch.update(ref, {
              'imageUrl': banner.imageUrl,
              'mobileImageUrl': banner.mobileImageUrl,
            });
            added = true;
          }
          continue;
        }
        batch.set(ref, banner.toFirestore());
        added = true;
      }
      if (added) await batch.commit();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }
}
