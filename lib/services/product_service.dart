// ignore_for_file: curly_braces_in_flow_control_structures
// product_service.dart — Firestore 기반 상품 서비스 (로컬 캐시 병행)
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'category_service.dart';
import 'fcm_service.dart';

class ProductService {
  static bool _isPubliclyVisible(ProductModel product) =>
      product.isActive &&
      CategoryService.isCategoryPathVisible(
        product.category,
        product.middleCategory,
        product.subCategory,
      );

  // ─────────────────────────────────────────────────────────────
  // 로컬 더미 상품 데이터
  // ─────────────────────────────────────────────────────────────
  static final List<ProductModel> _products = [
    ProductModel(
      id: 'p001',
      name: 'NEXTR 라운드넥 티셔츠',
      category: '상의',
      price: 35000,
      originalPrice: 45000,
      description: '고품질 나일론/스판덱스 소재의 라운드넥 티셔츠. 4-way 스트레치로 최상의 활동성.',
      images: [
        'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?w=600',
        'https://images.unsplash.com/photo-1583743814966-8936f5b7be1a?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'White', 'Navy', 'Gray'],
      isNew: true,
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 50,
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      nameTranslations: {
        'en': 'NEXTR Round Neck T-Shirt',
        'ja': 'NEXTR ラウンドネックTシャツ',
        'zh': 'NEXTR 圆领T恤',
        'mn': 'NEXTR Тойрог захтай цамц',
      },
      descriptionTranslations: {
        'en':
            'Round neck T-shirt made from high-quality nylon/spandex fabric. 4-way stretch for maximum mobility.',
        'ja': '高品質ナイロン/スパンデックス素材のラウンドネックTシャツ。4ウェイストレッチで最高の動きやすさ。',
        'zh': '采用高品质尼龙/氨纶面料的圆领T恤。4向弹力设计，提供最佳活动性。',
        'mn':
            'Өндөр чанарын нейлон/спандекс даавуугаар хийсэн тойрог захтай цамц. 4 чиглэлтэй сунах чадвартай, хөдөлгөөний чөлөө хамгийн дээд.',
      },
    ),
    ProductModel(
      id: 'p002',
      name: 'NEXTR 크롭 탑',
      category: '상의',
      price: 28000,
      description: '슬림핏 크롭 탑. 러닝, 요가, 헬스 등 다양한 운동에 최적.',
      images: [
        'https://images.unsplash.com/photo-1571945153237-4929e783af4a?w=600',
        'https://images.unsplash.com/photo-1506629082955-511b1aa562c8?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'White', 'Pink', 'Navy'],
      isNew: true,
      isFreeShipping: false,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 35,
      createdAt: DateTime.now().subtract(const Duration(days: 5)),
      nameTranslations: {
        'en': 'NEXTR Crop Top',
        'ja': 'NEXTR クロップトップ',
        'zh': 'NEXTR 运动短上衣',
        'mn': 'NEXTR Кроп топ',
      },
      descriptionTranslations: {
        'en':
            'Slim-fit crop top. Perfect for running, yoga, fitness and various activities.',
        'ja': 'スリムフィットクロップトップ。ランニング、ヨガ、フィットネスなど様々な運動に最適。',
        'zh': '修身短款上衣。非常适合跑步、瑜伽、健身等各种运动。',
        'mn':
            'Нарийн тохиромжтой кроп топ. Гүйлт, йога, фитнесс болон бусад дасгалд тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p003',
      name: 'NEXTR 후드 집업',
      category: '상의',
      price: 65000,
      originalPrice: 80000,
      description: '따뜻한 후드 집업. 운동 전후 착용에 최적화된 디자인.',
      images: [
        'https://images.unsplash.com/photo-1556821840-3a63f15732ce?w=600',
        'https://images.unsplash.com/photo-1542291026-7eec264c27ff?w=600',
      ],
      sizes: ['S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Gray', 'Navy'],
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 20,
      createdAt: DateTime.now().subtract(const Duration(days: 10)),
      nameTranslations: {
        'en': 'NEXTR Hoodie Zip-Up',
        'ja': 'NEXTR フードジップアップ',
        'zh': 'NEXTR 连帽拉链衫',
        'mn': 'NEXTR Худдтай зипп хувцас',
      },
      descriptionTranslations: {
        'en':
            'Warm hoodie zip-up. Design optimized for before and after workout.',
        'ja': '温かいフードジップアップ。運動前後の着用に最適化されたデザイン。',
        'zh': '温暖的连帽拉链衫。专为运动前后穿着而优化设计。',
        'mn':
            'Дулаан худдтай зипп хувцас. Дасгалын өмнө болон дараа өмсөхөд тохируулан дизайнлагдсан.',
      },
    ),
    ProductModel(
      id: 'p004',
      name: 'NEXTR 긴소매 티셔츠',
      category: '상의',
      price: 42000,
      description: '자외선 차단 기능이 있는 긴소매 스포츠 티셔츠.',
      images: [
        'https://images.unsplash.com/photo-1618354691373-d851c5c3a990?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'White', 'Blue', 'Red'],
      rating: 0.0,
      reviewCount: 0,
      stockCount: 60,
      createdAt: DateTime.now().subtract(const Duration(days: 15)),
      nameTranslations: {
        'en': 'NEXTR Long Sleeve T-Shirt',
        'ja': 'NEXTR 長袖Tシャツ',
        'zh': 'NEXTR 长袖T恤',
        'mn': 'NEXTR Урт ханцуйт цамц',
      },
      descriptionTranslations: {
        'en': 'Long sleeve sports T-shirt with UV protection.',
        'ja': '紫外線カット機能付き長袖スポーツTシャツ。',
        'zh': '具有紫外线防护功能的长袖运动T恤。',
        'mn': 'Хэт ягаан туяанаас хамгаалах урт ханцуйт спортын цамц.',
      },
    ),
    ProductModel(
      id: 'p005',
      name: 'NEXTR 싱글렛 A타입',
      category: '상의',
      price: 22000,
      description: '통기성 극대화 싱글렛. 마라톤, 트라이애슬론에 최적.',
      images: [
        'https://images.unsplash.com/photo-1534438327276-14e5300c3a48?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'White', 'Red', 'Blue'],
      isNew: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 80,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      nameTranslations: {
        'en': 'NEXTR Singlet Type-A',
        'ja': 'NEXTR シングレット Aタイプ',
        'zh': 'NEXTR 背心A型',
        'mn': 'NEXTR Сингулет А загвар',
      },
      descriptionTranslations: {
        'en':
            'Maximum breathability singlet. Ideal for marathons and triathlons.',
        'ja': '通気性を最大化したシングレット。マラソン・トライアスロンに最適。',
        'zh': '透气性最大化背心。适合马拉松、铁人三项。',
        'mn':
            'Агаар нэвтрэх чадварыг дээд зэргээр нэмэгдүүлсэн. Марафон, триатлонд тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p006',
      name: 'NEXTR 카라 티셔츠',
      category: '상의',
      price: 38000,
      description: '세련된 카라 디자인의 스포츠 티셔츠. 골프, 테니스에 추천.',
      images: [
        'https://images.unsplash.com/photo-1503341455253-b2e723bb3dbb?w=600',
      ],
      sizes: ['S', 'M', 'L', 'XL', 'XXL'],
      colors: ['White', 'Black', 'Navy', 'Gray'],
      rating: 0.0,
      reviewCount: 0,
      stockCount: 45,
      createdAt: DateTime.now().subtract(const Duration(days: 20)),
      nameTranslations: {
        'en': 'NEXTR Polo Shirt',
        'ja': 'NEXTR ポロシャツ',
        'zh': 'NEXTR POLO衫',
        'mn': 'NEXTR Захтай цамц',
      },
      descriptionTranslations: {
        'en':
            'Stylish collar design sports shirt. Recommended for golf and tennis.',
        'ja': 'スタイリッシュなカラーデザインのスポーツシャツ。ゴルフ・テニスにおすすめ。',
        'zh': '时尚领型设计运动衬衫。推荐用于高尔夫和网球。',
        'mn': 'Загварлаг захтай спортын цамц. Гольф, теннист тохиромжтой.',
      },
    ),
    // ── 하의 ──────────────────────────────────────────────────
    ProductModel(
      id: 'p007',
      name: 'NEXTR 트레이닝 팬츠',
      category: '하의',
      price: 52000,
      description: '편안한 착용감의 트레이닝 팬츠. 실내외 운동 모두 적합.',
      images: [
        'https://images.unsplash.com/photo-1547496502-affa22d38842?w=600',
        'https://images.unsplash.com/photo-1584464491033-06628f3a6b7b?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Gray', 'Navy'],
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 40,
      createdAt: DateTime.now().subtract(const Duration(days: 8)),
      nameTranslations: {
        'en': 'NEXTR Training Pants',
        'ja': 'NEXTR トレーニングパンツ',
        'zh': 'NEXTR 训练裤',
        'mn': 'NEXTR Дасгалын өмд',
      },
      descriptionTranslations: {
        'en':
            'Comfortable training pants. Suitable for both indoor and outdoor sports.',
        'ja': '快適な着心地のトレーニングパンツ。室内外どちらの運動にも適しています。',
        'zh': '穿着舒适的训练裤。适合室内外运动。',
        'mn': 'Тав тухтай дасгалын өмд. Дотор, гадаа хоёулаа тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p008',
      name: 'NEXTR 반바지',
      category: '하의',
      price: 32000,
      description: '가볍고 시원한 스포츠 반바지. 러닝, 축구에 최적화.',
      images: [
        'https://images.unsplash.com/photo-1591195853828-11db59a44f43?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'White', 'Navy', 'Red'],
      isNew: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 55,
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      nameTranslations: {
        'en': 'NEXTR Shorts',
        'ja': 'NEXTR ショートパンツ',
        'zh': 'NEXTR 短裤',
        'mn': 'NEXTR Шорт',
      },
      descriptionTranslations: {
        'en':
            'Lightweight and cool sports shorts. Optimized for running and football.',
        'ja': '軽くて涼しいスポーツショートパンツ。ランニング・サッカーに最適。',
        'zh': '轻盈凉爽的运动短裤。专为跑步和足球优化。',
        'mn': 'Хөнгөн, сэрүүн спортын шорт. Гүйлт, хөлбөмбөгт оновчтой.',
      },
    ),
    ProductModel(
      id: 'p009',
      name: 'NEXTR 롱 레깅스',
      category: '하의',
      price: 45000,
      description: '발목까지 오는 풀 레깅스. 압박감과 신축성의 완벽한 밸런스.',
      images: [
        'https://images.unsplash.com/photo-1506629082955-511b1aa562c8?w=600',
        'https://images.unsplash.com/photo-1518459031867-a89b944bffe4?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'Navy', 'Gray', 'Purple'],
      isNew: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 70,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      nameTranslations: {
        'en': 'NEXTR Long Leggings',
        'ja': 'NEXTR ロングレギンス',
        'zh': 'NEXTR 长款紧身裤',
        'mn': 'NEXTR Урт легинс',
      },
      descriptionTranslations: {
        'en':
            'Full-length ankle leggings. Perfect balance of compression and elasticity.',
        'ja': '足首までのフルレギンス。圧迫感と伸縮性の完璧なバランス。',
        'zh': '全长及踝紧身裤。压缩感与弹性的完美平衡。',
        'mn':
            'Бүтэн урт шагайны легинс. Даралт ба уян хатан чанарын төгс тэнцвэр.',
      },
    ),
    ProductModel(
      id: 'p010',
      name: 'NEXTR 숏 레깅스',
      category: '하의',
      price: 38000,
      description: '무릎 위까지 오는 숏 레깅스. 자전거, 트레일 러닝에 최적.',
      images: [
        'https://images.unsplash.com/photo-1548690312-e3b507d8c110?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'Navy', 'Pink'],
      rating: 0.0,
      reviewCount: 0,
      stockCount: 48,
      createdAt: DateTime.now().subtract(const Duration(days: 12)),
      nameTranslations: {
        'en': 'NEXTR Short Leggings',
        'ja': 'NEXTR ショートレギンス',
        'zh': 'NEXTR 短款紧身裤',
        'mn': 'NEXTR Богино легинс',
      },
      descriptionTranslations: {
        'en':
            'Short leggings above the knee. Ideal for cycling and trail running.',
        'ja': '膝上までのショートレギンス。自転車・トレイルランニングに最適。',
        'zh': '膝上短紧身裤。适合骑行和越野跑。',
        'mn':
            'Өвдөгний дээр хүрэх богино легинс. Дугуй унах, уулын гүйлтэд тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p011',
      name: 'NEXTR 사이클 숏츠',
      category: '하의',
      price: 55000,
      description: '패딩이 내장된 사이클링 전용 숏츠. 장거리 라이딩에 최적.',
      images: [
        'https://images.unsplash.com/photo-1571003123894-1f0594d2b5d9?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Navy'],
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 30,
      createdAt: DateTime.now().subtract(const Duration(days: 18)),
      nameTranslations: {
        'en': 'NEXTR Cycling Shorts',
        'ja': 'NEXTR サイクルショーツ',
        'zh': 'NEXTR 骑行短裤',
        'mn': 'NEXTR Дугуй унах шорт',
      },
      descriptionTranslations: {
        'en':
            'Cycling shorts with built-in padding. Optimized for long-distance riding.',
        'ja': 'パッド内蔵サイクリング専用ショーツ。長距離ライディングに最適。',
        'zh': '内置垫片骑行专用短裤。适合长途骑行。',
        'mn': 'Дотор доторлогоотой дугуй унах шорт. Урт замын унаанд оновчтой.',
      },
    ),
    // ── 세트 ──────────────────────────────────────────────────
    ProductModel(
      id: 'p012',
      name: 'NEXTR 크롭탑+숏레깅스 세트',
      category: '세트',
      price: 58000,
      originalPrice: 70000,
      description: '크롭탑과 숏 레깅스의 매칭 세트. 요가, 필라테스 최적.',
      images: [
        'https://images.unsplash.com/photo-1518459031867-a89b944bffe4?w=600',
        'https://images.unsplash.com/photo-1506629082955-511b1aa562c8?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'Navy', 'Pink'],
      isNew: true,
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 35,
      createdAt: DateTime.now().subtract(const Duration(days: 4)),
      nameTranslations: {
        'en': 'NEXTR Crop Top + Short Leggings Set',
        'ja': 'NEXTR クロップトップ＋ショートレギンスセット',
        'zh': 'NEXTR 短款上衣+短紧身裤套装',
        'mn': 'NEXTR Богиносгосон топ + богино легинс иж бүрдэл',
      },
      descriptionTranslations: {
        'en':
            'Matching set of crop top and short leggings. Ideal for yoga and Pilates.',
        'ja': 'クロップトップとショートレギンスのマッチングセット。ヨガ・ピラティスに最適。',
        'zh': '短款上衣和短紧身裤的配套套装。适合瑜伽和普拉提。',
        'mn':
            'Богиносгосон топ болон богино легинсийн иж бүрдэл. Йога, Пилатест тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p013',
      name: 'NEXTR 티셔츠+롱레깅스 세트',
      category: '세트',
      price: 72000,
      originalPrice: 85000,
      description: '라운드넥 티셔츠와 롱 레깅스 매칭 세트.',
      images: [
        'https://images.unsplash.com/photo-1571945153237-4929e783af4a?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL'],
      colors: ['Black', 'Gray', 'Navy'],
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 25,
      createdAt: DateTime.now().subtract(const Duration(days: 7)),
      nameTranslations: {
        'en': 'NEXTR T-Shirt + Long Leggings Set',
        'ja': 'NEXTR Tシャツ＋ロングレギンスセット',
        'zh': 'NEXTR T恤+长紧身裤套装',
        'mn': 'NEXTR Цамц + урт легинс иж бүрдэл',
      },
      descriptionTranslations: {
        'en': 'Matching set of round neck T-shirt and long leggings.',
        'ja': 'ラウンドネックTシャツとロングレギンスのマッチングセット。',
        'zh': '圆领T恤和长紧身裤的配套套装。',
        'mn': 'Тойрог захтай цамц болон урт легинсийн иж бүрдэл.',
      },
    ),
    ProductModel(
      id: 'p014',
      name: 'NEXTR 후드+트레이닝 세트',
      category: '세트',
      price: 110000,
      originalPrice: 130000,
      description: '후드 집업과 트레이닝 팬츠 풀세트.',
      images: [
        'https://images.unsplash.com/photo-1556821840-3a63f15732ce?w=600',
      ],
      sizes: ['S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Gray', 'Navy'],
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 15,
      createdAt: DateTime.now().subtract(const Duration(days: 14)),
      nameTranslations: {
        'en': 'NEXTR Hoodie + Training Set',
        'ja': 'NEXTR フード＋トレーニングセット',
        'zh': 'NEXTR 连帽衫+训练套装',
        'mn': 'NEXTR Малгайтай + дасгалын иж бүрдэл',
      },
      descriptionTranslations: {
        'en': 'Full set of hoodie zip-up and training pants.',
        'ja': 'フードジップアップとトレーニングパンツのフルセット。',
        'zh': '连帽拉链上衣和训练裤的完整套装。',
        'mn': 'Зипэн малгайтай болон дасгалын өмдний бүрэн иж бүрдэл.',
      },
    ),
    // ── 아우터 ─────────────────────────────────────────────────
    ProductModel(
      id: 'p015',
      name: 'NEXTR 바람막이 자켓',
      category: '아우터',
      price: 89000,
      description: '방풍·방수 기능의 경량 바람막이. 러닝, 하이킹에 최적.',
      images: [
        'https://images.unsplash.com/photo-1542291026-7eec264c27ff?w=600',
      ],
      sizes: ['S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Navy', 'Red'],
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 20,
      createdAt: DateTime.now().subtract(const Duration(days: 9)),
      nameTranslations: {
        'en': 'NEXTR Windbreaker Jacket',
        'ja': 'NEXTR ウィンドブレーカー',
        'zh': 'NEXTR 防风夹克',
        'mn': 'NEXTR Салхи тэсвэрлэх куртка',
      },
      descriptionTranslations: {
        'en':
            'Lightweight windbreaker with windproof and waterproof features. Ideal for running and hiking.',
        'ja': '防風・防水機能の軽量ウィンドブレーカー。ランニング・ハイキングに最適。',
        'zh': '具有防风防水功能的轻量防风夹克。适合跑步和徒步。',
        'mn':
            'Салхи ба усны тэсвэртэй хөнгөн куртка. Гүйлт, явган аялалд тохиромжтой.',
      },
    ),
    ProductModel(
      id: 'p016',
      name: 'NEXTR 다운 패딩',
      category: '아우터',
      price: 145000,
      originalPrice: 180000,
      description: '가볍고 따뜻한 다운 패딩. 겨울 아웃도어 스포츠용.',
      images: [
        'https://images.unsplash.com/photo-1559181567-c3190100191d?w=600',
      ],
      sizes: ['S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Navy', 'Gray'],
      isSale: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 12,
      createdAt: DateTime.now().subtract(const Duration(days: 25)),
      nameTranslations: {
        'en': 'NEXTR Down Jacket',
        'ja': 'NEXTR ダウンジャケット',
        'zh': 'NEXTR 羽绒服',
        'mn': 'NEXTR Пухан цув',
      },
      descriptionTranslations: {
        'en': 'Lightweight and warm down jacket. For winter outdoor sports.',
        'ja': '軽くて暖かいダウンジャケット。冬のアウトドアスポーツ用。',
        'zh': '轻便保暖羽绒服。适合冬季户外运动。',
        'mn': 'Хөнгөн, дулаан пухан цув. Өвлийн гадаа спортод зориулсан.',
      },
    ),
    // ── 액세서리 ───────────────────────────────────────────────
    ProductModel(
      id: 'p017',
      name: 'NEXTR 스포츠 백팩',
      category: '액세서리',
      price: 68000,
      description: '20L 용량의 스포츠 전용 백팩. 노트북 수납 가능.',
      images: [
        'https://images.unsplash.com/photo-1553062407-98eeb64c6a62?w=600',
      ],
      sizes: ['FREE'],
      colors: ['Black', 'Gray', 'Navy'],
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 30,
      createdAt: DateTime.now().subtract(const Duration(days: 6)),
      nameTranslations: {
        'en': 'NEXTR Sports Backpack',
        'ja': 'NEXTR スポーツバックパック',
        'zh': 'NEXTR 运动背包',
        'mn': 'NEXTR Спортын нуруувч',
      },
      descriptionTranslations: {
        'en': '20L capacity sports backpack. Laptop compatible.',
        'ja': '20L容量のスポーツ専用バックパック。ノートPC収納可能。',
        'zh': '20L容量运动专用背包。可放置笔记本电脑。',
        'mn': '20Л багтаамжтай спортын нуруувч. Зөөврийн компьютер хийж болно.',
      },
    ),
    ProductModel(
      id: 'p018',
      name: 'NEXTR 스포츠 양말 (3켤레)',
      category: '액세서리',
      price: 15000,
      description: '땀 흡수·속건성 스포츠 양말 3켤레 세트.',
      images: [
        'https://images.unsplash.com/photo-1586350977771-b3b0abd50c82?w=600',
      ],
      sizes: ['M(250~265)', 'L(270~285)'],
      colors: ['White', 'Black', 'Gray'],
      isNew: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 100,
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      nameTranslations: {
        'en': 'NEXTR Sports Socks (3 pairs)',
        'ja': 'NEXTR スポーツソックス（3足）',
        'zh': 'NEXTR 运动袜（3双）',
        'mn': 'NEXTR Спортын оймс (3 хос)',
      },
      descriptionTranslations: {
        'en': 'Sweat-absorbing quick-dry sports socks set of 3 pairs.',
        'ja': '汗吸収・速乾スポーツソックス3足セット。',
        'zh': '吸汗速干运动袜3双套装。',
        'mn': 'Хөлс шингээх, хурдан хатдаг спортын оймс 3 хос иж бүрдэл.',
      },
    ),
    ProductModel(
      id: 'p019',
      name: 'NEXTR 헤어밴드',
      category: '액세서리',
      price: 8000,
      description: '넌슬립 코팅 스포츠 헤어밴드. 러닝, 테니스 전용.',
      images: [
        'https://images.unsplash.com/photo-1576871337622-98d48d1cf531?w=600',
      ],
      sizes: ['FREE'],
      colors: ['Black', 'White', 'Pink', 'Navy'],
      rating: 0.0,
      reviewCount: 0,
      stockCount: 150,
      createdAt: DateTime.now().subtract(const Duration(days: 11)),
      nameTranslations: {
        'en': 'NEXTR Sports Headband',
        'ja': 'NEXTR スポーツヘアバンド',
        'zh': 'NEXTR 运动发带',
        'mn': 'NEXTR Спортын үс оогуур',
      },
      descriptionTranslations: {
        'en':
            'Non-slip coated sports headband. Dedicated for running and tennis.',
        'ja': 'ノンスリップコーティングスポーツヘアバンド。ランニング・テニス専用。',
        'zh': '防滑涂层运动发带。专为跑步和网球设计。',
        'mn':
            'Гулгахгүй бүрлэгтэй спортын үс оогуур. Гүйлт, теннист зориулсан.',
      },
    ),
    ProductModel(
      id: 'p020',
      name: 'NEXTR 물병 750ml',
      category: '액세서리',
      price: 22000,
      description: '트라이탄 소재 친환경 물병. BPA FREE.',
      images: [
        'https://images.unsplash.com/photo-1602143407151-7111542de6e8?w=600',
      ],
      sizes: ['750ml'],
      colors: ['Black', 'White', 'Blue'],
      isNew: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 80,
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      nameTranslations: {
        'en': 'NEXTR Water Bottle 750ml',
        'ja': 'NEXTR ウォーターボトル 750ml',
        'zh': 'NEXTR 水壶 750ml',
        'mn': 'NEXTR Усны лонх 750мл',
      },
      descriptionTranslations: {
        'en': 'Eco-friendly Tritan water bottle. BPA FREE.',
        'ja': 'トライタン素材のエコフレンドリーウォーターボトル。BPA FREE。',
        'zh': '三酚素材环保水壶。无BPA。',
        'mn': 'Трайтан материалын экологийн цэвэр усны лонх. BPA агуулаагүй.',
      },
    ),
    // ── 단체주문 전용 상품 (싱글렛 A타입세트 + 하의 타이즈만) ──────────
    ProductModel(
      id: 'group_singlet_set',
      name: 'NEXTR 싱글렛 A타입 세트 (단체)',
      category: '단체주문',
      subCategory: '싱글렛 A타입세트',
      price: 58000,
      originalPrice: 75000,
      description: '싱글렛 A타입 + 하의 세트. 마라톤·트라이애슬론 팀 단체 제작 전용. 5명 이상 주문 가능.',
      images: [
        'https://images.unsplash.com/photo-1534438327276-14e5300c3a48?w=600',
        'https://images.unsplash.com/photo-1571019613454-1cb2f99b2d8b?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Navy', 'Red', 'White', 'Purple', 'Sky Blue'],
      material: '82% Polyester, 18% Spandex',
      isNew: true,
      isSale: true,
      isGroupOnly: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 500,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      nameTranslations: {
        'en': 'NEXTR Singlet Type-A Set (Group)',
        'ja': 'NEXTR シングレット Aタイプセット（団体）',
        'zh': 'NEXTR 背心A型套装（团体）',
        'mn': 'NEXTR Сингулет А загвар иж бүрдэл (Бүлэг)',
      },
      descriptionTranslations: {
        'en':
            'Singlet Type-A + Bottom Set. Exclusively for marathon/triathlon team group orders. Minimum 5 people.',
        'ja': 'シングレット Aタイプ＋ボトムセット。マラソン・トライアスロンチームの団体製作専用。5名以上から注文可能。',
        'zh': '背心A型+下装套装。专为马拉松·铁人三项团体定制。最少5人起订。',
        'mn':
            'Сингулет А загвар + Доод хэсгийн иж бүрдэл. Марафон·триатлоны баг бүлгийн захиалга. 5-аас дээш хүн захиалах боломжтой.',
      },
    ),
    ProductModel(
      id: 'group_tights',
      name: 'NEXTR 타이즈 (단체)',
      category: '단체주문',
      subCategory: '타이즈',
      price: 45000,
      originalPrice: 58000,
      description: '고탄성 4-way 스트레치 타이즈. 압박감과 신축성의 완벽한 밸런스. 단체 제작 전용.',
      images: [
        'https://images.unsplash.com/photo-1506629082955-511b1aa562c8?w=600',
        'https://images.unsplash.com/photo-1518459031867-a89b944bffe4?w=600',
      ],
      sizes: ['XS', 'S', 'M', 'L', 'XL', 'XXL'],
      colors: ['Black', 'Navy', 'Red', 'White', 'Purple', 'Gray'],
      material: '80% Nylon, 20% Spandex',
      isNew: false,
      isSale: true,
      isGroupOnly: true,
      isFreeShipping: true,
      rating: 0.0,
      reviewCount: 0,
      stockCount: 500,
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      nameTranslations: {
        'en': 'NEXTR Tights (Group)',
        'ja': 'NEXTR タイツ（団体）',
        'zh': 'NEXTR 紧身裤（团体）',
        'mn': 'NEXTR Таайтс (Бүлэг)',
      },
      descriptionTranslations: {
        'en':
            'High-elasticity 4-way stretch tights. Perfect balance of compression and elasticity. For group orders only.',
        'ja': '高弾性4ウェイストレッチタイツ。圧迫感と伸縮性の完璧なバランス。団体製作専用。',
        'zh': '高弹4向拉伸紧身裤。压缩感与弹性的完美平衡。仅限团体定制。',
        'mn':
            'Өндөр уян хатан 4 чиглэлтэй стретч таайтс. Даралт ба уян хатан чанарын төгс тэнцвэр. Зөвхөн бүлгийн захиалгад.',
      },
    ),
  ];

  // ── Firestore ──────────────────────────────────────────────
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  // ── 캐시 ──────────────────────────────────────────────────────
  static List<ProductModel> _cache = [];
  static bool _loaded = false;
  static const String _prefKey = 'products_v6'; // v6: Firestore 신규 상품 반영 강제 갱신

  static void _ensureCache() {
    if (_cache.isEmpty) _cache = List.from(_products);
  }

  static void updateCache(List<ProductModel> products) {
    _cache = products;
  }

  // ── Firestore에서 상품 로드 ────────────────────────────────────
  static Future<void> _loadFromFirestore() async {
    try {
      final snapshot = await _db
          .collection('products')
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(const Duration(seconds: 10));

      // Firestore 결과가 0개여도 "데이터 없음"으로 처리(더미 사용 X)
      final firestoreProducts = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] ??= doc.id; // doc.id 명시적 추가 (문서 내 id 필드 없을 경우 대비)
        // Firestore Timestamp → String 변환
        if (data['createdAt'] is Timestamp) {
          data['createdAt'] = (data['createdAt'] as Timestamp)
              .toDate()
              .toIso8601String();
        }
        return ProductModel.fromJson(data);
      }).toList();

      _products.clear();
      _products.addAll(firestoreProducts);
      _cache = List.from(_products);
      _loaded = true;
      if (kDebugMode) {
        debugPrint('✅ Firestore 상품 ${firestoreProducts.length}개 로드');
      }

      // 로컬 캐시에도 저장 (오프라인 대비)
      await _persistToLocal();
      return;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      // 웹과 앱이 서로 다른 로컬 상품을 노출하지 않도록 원격 실패 시
      // 상품 목록을 비우고 화면에서 오류/재시도 상태를 처리한다.
      _products.clear();
      _cache.clear();
      _loaded = true;
    }
  }

  // ── 로컬 캐시 저장 ────────────────────────────────────────────
  static Future<void> _persistToLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = _products.map((p) => jsonEncode(p.toJson())).toList();
      await prefs.setStringList(_prefKey, jsonList);
    } catch (_) {}
  }

  // ── 로컬 캐시 로드 (오프라인 폴백) ───────────────────────────
  static Future<void> _loadFromLocal() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefKey);
      if (saved != null && saved.isNotEmpty) {
        final loaded = saved
            .map(
              (s) =>
                  ProductModel.fromJson(jsonDecode(s) as Map<String, dynamic>),
            )
            .toList();
        _products.clear();
        _products.addAll(loaded);
        _cache = List.from(_products);
        if (kDebugMode) debugPrint('📦 로컬 캐시에서 ${loaded.length}개 상품 로드');
        return;
      }
    } catch (_) {}
    // 원격 상품을 읽지 못한 경우 내장 더미 상품을 사용하지 않는다.
    _products.clear();
    _cache.clear();
    if (kDebugMode) debugPrint('⚠️ 원격 상품 없음: 내장 더미 상품은 노출하지 않음');
  }

  // ── 레거시 호환 (기존 코드에서 _persist 호출 시) ──────────────
  static Future<void> _persist() async => _persistToLocal();

  // ── 조회 ──────────────────────────────────────────────────────

  /// Firestore에서 무조건 새로 읽어옴 (_loaded 플래그 초기화 후 재로드)
  static Future<void> forceReloadFromFirestore() async {
    _loaded = false;
    await _loadFromFirestore();
  }

  static Future<List<ProductModel>> getAllProducts() async {
    if (!_loaded) await _loadFromFirestore();
    return _products.where(_isPubliclyVisible).toList();
  }

  /// 관리자 전용: isActive 필터 없이 모든 상품 반환
  static Future<List<ProductModel>> getAllProductsForAdmin() async {
    await _loadFromFirestoreAll();
    await _backfillMissingProductCodes();
    return List.from(_allProducts);
  }

  /// 상품 ID에서 재현 가능한 8자리 상품번호를 생성합니다.
  /// Dart의 String.hashCode는 실행 환경에 따라 달라질 수 있으므로 사용하지 않습니다.
  static String generateProductCode(String productId, {Set<String>? reserved}) {
    var hash = 2166136261;
    for (final unit in productId.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    var number = 10000000 + (hash % 90000000);
    final used = reserved ?? <String>{};
    var code = number.toString();
    while (used.contains(code)) {
      number = number >= 99999999 ? 10000000 : number + 1;
      code = number.toString();
    }
    return code;
  }

  /// 기존 상품 중 상품번호가 비어 있는 문서에만 번호를 채웁니다.
  /// 이미 사용 중인 번호는 보존하고, 신규 번호는 중복되지 않게 배정합니다.
  static Future<int> _backfillMissingProductCodes() async {
    final used = <String>{
      for (final product in _allProducts)
        if (product.productCode.trim().isNotEmpty) product.productCode.trim(),
    };
    final missing = _allProducts
        .where((product) => product.productCode.trim().isEmpty)
        .toList();
    if (missing.isEmpty) return 0;

    final batch = _db.batch();
    final generated = <String, String>{};
    for (final product in missing) {
      final code = generateProductCode(product.id, reserved: used);
      used.add(code);
      generated[product.id] = code;
      batch.update(_db.collection('products').doc(product.id), {
        'productCode': code,
      });
    }
    await batch.commit();

    for (var i = 0; i < _allProducts.length; i++) {
      final product = _allProducts[i];
      final code = generated[product.id];
      if (code == null) continue;
      _allProducts[i] = product.copyWith(productCode: code);
      final activeIndex = _products.indexWhere((p) => p.id == product.id);
      if (activeIndex >= 0) {
        _products[activeIndex] = _products[activeIndex].copyWith(
          productCode: code,
        );
      }
    }
    _cache = List.from(_products);
    await _persistToLocal();
    if (kDebugMode) debugPrint('✅ 누락 상품번호 ${generated.length}개 자동 보정 완료');
    return generated.length;
  }

  static final List<ProductModel> _allProducts = [];

  static Future<void> _loadFromFirestoreAll() async {
    try {
      final snapshot = await _db
          .collection('products')
          .get()
          .timeout(const Duration(seconds: 12));

      // 상품이 0개여도 정상 처리 (모두 삭제된 경우)
      final all = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] ??= doc.id; // doc.id 명시적 추가 (문서 내 id 필드 없을 경우 대비)
        if (data['createdAt'] is Timestamp) {
          data['createdAt'] = (data['createdAt'] as Timestamp)
              .toDate()
              .toIso8601String();
        }
        return ProductModel.fromJson(data);
      }).toList();

      // 관리자 상품관리에서는 최근 등록 상품이 먼저 보이도록 정렬합니다.
      // Firestore의 기본 문서 순서는 등록 순서를 보장하지 않으므로 명시적으로 정렬합니다.
      all.sort((a, b) {
        final byCreatedAt = b.createdAt.compareTo(a.createdAt);
        return byCreatedAt != 0 ? byCreatedAt : b.id.compareTo(a.id);
      });

      _allProducts.clear();
      _allProducts.addAll(all);
      // 활성 상품은 일반 캐시도 갱신
      final active = all.where((p) => p.isActive).toList();
      _products.clear();
      _products.addAll(active);
      _cache = List.from(active);
      _loaded = true;
      if (kDebugMode)
        debugPrint('✅ 관리자 전체 상품 ${all.length}개 로드 (활성: ${active.length})');
      await _persistToLocal();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      if (!_loaded) await _loadFromLocal();
      _allProducts.clear();
      _allProducts.addAll(_products);
    }
  }

  static Future<List<ProductModel>> getProductsByCategory(
    String category,
  ) async {
    if (!_loaded) await _loadFromFirestore();
    if (category == '전체') return _products.where(_isPubliclyVisible).toList();
    if (category == '신상품') {
      return _products
          .where((p) => _isPubliclyVisible(p) && p.isNewActive)
          .toList();
    }
    if (category == '세일') {
      return _products.where((p) => _isPubliclyVisible(p) && p.isSale).toList();
    }
    // 단체주문 탭: 단체전용 또는 일반 단체 노출 상품 반환
    if (category == '단체주문') {
      return getGroupOnlyProducts();
    }
    return _products
        .where((p) => _isPubliclyVisible(p) && p.category == category)
        .toList();
  }

  /// 홈 단체주문 영역용 활성 상품 조회 (단체전용 또는 일반 단체)
  static Future<List<ProductModel>> getGroupOnlyProducts() async {
    try {
      // isGroupOnly와 isGroup을 OR로 조회하면 Firestore 인덱스·쿼리 호환성이
      // 환경마다 달라질 수 있어 활성 상품을 한 번 읽고 클라이언트에서 필터링한다.
      final snapshot = await _db
          .collection('products')
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(const Duration(seconds: 10));

      final list = snapshot.docs
          .map((doc) {
            final data = doc.data();
            data['id'] ??= doc.id;
            if (data['createdAt'] is Timestamp) {
              data['createdAt'] = (data['createdAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            return ProductModel.fromJson(data);
          })
          .where(
            (product) =>
                _isPubliclyVisible(product) &&
                (product.isGroupOnly || product.isGroup),
          )
          .toList();

      if (kDebugMode) {
        debugPrint('✅ 홈 단체주문 상품 ${list.length}개 로드');
      }
      return list;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      // 폴백: 캐시에서 필터링
      _ensureCache();
      return _cache
          .where((p) => _isPubliclyVisible(p) && (p.isGroupOnly || p.isGroup))
          .toList();
    }
  }

  /// 별도 단체주문 페이지용 활성 상품 조회.
  static Future<List<ProductModel>> getBulkOrderProducts({
    required bool Function(ProductModel product) predicate,
  }) async {
    try {
      final snapshot = await _db
          .collection('products')
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(const Duration(seconds: 10));
      return snapshot.docs
          .map((doc) {
            final data = Map<String, dynamic>.from(doc.data());
            data['id'] ??= doc.id;
            if (data['createdAt'] is Timestamp) {
              data['createdAt'] = (data['createdAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            return ProductModel.fromJson(data);
          })
          .where((product) => _isPubliclyVisible(product) && predicate(product))
          .toList();
    } catch (_) {
      _ensureCache();
      return _cache
          .where((product) => _isPubliclyVisible(product) && predicate(product))
          .toList();
    }
  }

  static Future<ProductModel?> getProductById(String id) async {
    if (!_loaded) await _loadFromFirestore();
    // 1) 캐시에서 먼저 탐색
    try {
      final product = _products.firstWhere((p) => p.id == id);
      return _isPubliclyVisible(product) ? product : null;
    } catch (_) {}
    // 2) Firestore 직접 조회
    try {
      final doc = await _db.collection('products').doc(id).get();
      if (doc.exists) {
        final data = doc.data()!;
        data['id'] ??= doc.id; // doc.id 명시적 추가
        if (data['createdAt'] is Timestamp) {
          data['createdAt'] = (data['createdAt'] as Timestamp)
              .toDate()
              .toIso8601String();
        }
        final product = ProductModel.fromJson(data);
        return _isPubliclyVisible(product) ? product : null;
      }
    } catch (_) {}
    return null;
  }

  /// Firestore에서 최신 데이터를 직접 조회 (캐시 우선순위 없음)
  /// 관리자 이미지 업로드 후 일반 사용자가 최신 sectionImages를 볼 때 사용
  static Future<ProductModel?> getProductByIdFresh(String id) async {
    try {
      final doc = await _db
          .collection('products')
          .doc(id)
          .get(const GetOptions(source: Source.server));
      if (doc.exists) {
        final data = doc.data()!;
        // Firestore 문서 data()에는 doc.id가 포함되지 않으므로 명시적 추가
        data['id'] ??= doc.id;
        if (data['createdAt'] is Timestamp) {
          data['createdAt'] = (data['createdAt'] as Timestamp)
              .toDate()
              .toIso8601String();
        }
        final fresh = ProductModel.fromJson(data);
        // 인메모리 캐시 및 로컬 SharedPreferences 갱신
        final idx = _products.indexWhere((p) => p.id == id);
        if (idx >= 0) {
          _products[idx] = fresh;
          _cache = List.from(_products);
          _persistToLocal(); // 로컬 캐시에도 즉시 반영
        }
        return _isPubliclyVisible(fresh) ? fresh : null;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    return null;
  }

  static Future<List<ProductModel>> searchProducts(String query) async {
    if (query.isEmpty) return getAllProducts();
    final q = query.toLowerCase();
    return _products
        .where(
          (p) =>
              _isPubliclyVisible(p) &&
              (p.name.toLowerCase().contains(q) ||
                  p.category.toLowerCase().contains(q) ||
                  p.description.toLowerCase().contains(q)),
        )
        .toList();
  }

  static Future<List<ProductModel>> getNewArrivals() async {
    return _products
        .where((p) => _isPubliclyVisible(p) && p.isNewActive)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static Future<List<ProductModel>> getSaleProducts() async {
    return _products.where((p) => _isPubliclyVisible(p) && p.isSale).toList();
  }

  static Future<List<ProductModel>> getPopularProducts() async {
    final sorted = List<ProductModel>.from(_products.where(_isPubliclyVisible))
      ..sort((a, b) => b.reviewCount.compareTo(a.reviewCount));
    return sorted.take(8).toList();
  }

  // ── 실시간 스트림 ───────────────────────────────────────────────

  /// Firestore products 컬렉션을 실시간으로 구독한다.
  /// 상품 추가·수정·삭제 및 활성 상태 변경이 발생하면 새 목록을 방출한다.
  static Stream<List<ProductModel>> productsStream() {
    return _db
        .collection('products')
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) {
                final data = Map<String, dynamic>.from(doc.data());
                data['id'] ??= doc.id;
                if (data['createdAt'] is Timestamp) {
                  data['createdAt'] = (data['createdAt'] as Timestamp)
                      .toDate()
                      .toIso8601String();
                }
                return ProductModel.fromJson(data);
              })
              .where(_isPubliclyVisible)
              .toList(),
        );
  }

  /// 카테고리 필터가 적용된 실시간 상품 스트림.
  static Stream<List<ProductModel>> categoryStream(String category) {
    return productsStream().map((products) {
      if (category == '전체') return products;
      if (category == '신상품') {
        return products.where((p) => p.isNewActive).toList();
      }
      if (category == '세일') {
        return products.where((p) => p.isSale).toList();
      }
      if (category == '단체주문') {
        return products.where((p) => p.isGroupOnly).toList();
      }
      return products.where((p) => p.category == category).toList();
    });
  }

  // ── 관리자 CRUD ───────────────────────────────────────────────

  static Future<void> addProduct(ProductModel product) async {
    if (!_loaded) await _loadFromFirestore();
    // 상품등록에서 입력한 재고·색상·단체주문 옵션을 누락하지 않고 그대로 보존합니다.
    // 활성 상품과 초기 재고 기본값만 안전하게 보정합니다.
    final code = product.productCode.trim().isNotEmpty
        ? product.productCode.trim()
        : generateProductCode(
            product.id,
            reserved: {
              for (final existing in _allProducts)
                if (existing.productCode.trim().isNotEmpty)
                  existing.productCode.trim(),
            },
          );
    final safeProduct = product.copyWith(
      isActive: true,
      stockCount: product.stockCount > 0 ? product.stockCount : 100,
      productCode: code,
    );
    _products.add(safeProduct);
    _allProducts.add(safeProduct); // 관리자 목록에도 즉시 반영
    _cache = List.from(_products);
    await _persistToLocal();
    // Firestore에도 저장
    try {
      await _db
          .collection('products')
          .doc(safeProduct.id)
          .set(safeProduct.toJson());
      if (kDebugMode)
        debugPrint(
          '✅ Firestore 상품 등록 완료: ${safeProduct.id} (isActive=true, stockCount=${safeProduct.stockCount})',
        );
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  static Future<bool> updateProduct(ProductModel updated) async {
    if (!_loaded) await _loadFromFirestore();
    final code = updated.productCode.trim().isNotEmpty
        ? updated.productCode.trim()
        : generateProductCode(updated.id);
    updated = updated.copyWith(productCode: code);
    final idx = _products.indexWhere((p) => p.id == updated.id);
    // ── sectionImages 보존: 업데이트 데이터에 sectionImages가 비어있으면
    //    캐시에 있는 기존 sectionImages를 그대로 사용 (덮어쓰기 방지)
    final existing = idx >= 0 ? _products[idx] : null;
    final mergedSectionImages = updated.sectionImages.isNotEmpty
        ? updated.sectionImages
        : (existing?.sectionImages ?? const {});
    final safeUpdated = mergedSectionImages == updated.sectionImages
        ? updated
        : updated.copyWithSectionImages(mergedSectionImages);
    if (idx >= 0) _products[idx] = safeUpdated;
    // _allProducts도 동기화
    final allIdx = _allProducts.indexWhere((p) => p.id == safeUpdated.id);
    if (allIdx >= 0) {
      _allProducts[allIdx] = safeUpdated;
    } else {
      _allProducts.add(safeUpdated);
    }
    // _products에도 없고 _allProducts에도 없는 완전 미등록 상품이면 캐시에 추가 후 계속 저장
    if (idx < 0 && allIdx < 0) {
      _allProducts.add(safeUpdated);
    }
    _cache = List.from(_products);
    await _persistToLocal();
    // Firestore 업데이트
    // sectionImages가 비어있으면 Firestore 기존 필드를 보존 (merge + sectionImages 제외)
    try {
      final json = safeUpdated.toJson();
      if (safeUpdated.sectionImages.isEmpty) {
        // sectionImages 키 제거 후 merge → Firestore 기존 sectionImages 유지
        json.remove('sectionImages');
      }
      await _db
          .collection('products')
          .doc(safeUpdated.id)
          .set(json, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    return true;
  }

  static Future<bool> deleteProduct(String productId) async {
    if (!_loaded) await _loadFromFirestore();
    // 메모리 캐시에서 즉시 제거
    _products.removeWhere((p) => p.id == productId);
    _allProducts.removeWhere((p) => p.id == productId);
    _cache = List.from(_products);
    await _persistToLocal();
    // Firestore 완전 삭제 (hard delete)
    try {
      await _db.collection('products').doc(productId).delete();
      if (kDebugMode) debugPrint('✅ Firestore 상품 완전 삭제: $productId');
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
    return true;
  }

  static Future<bool> updateStock(String productId, int newStock) async {
    if (!_loaded) await _loadFromFirestore();
    final idx = _products.indexWhere((p) => p.id == productId);
    if (idx < 0) return false;
    final p = _products[idx];
    final previousStock = p.stockCount;
    // 전체 ProductModel을 다시 생성하지 않고 copyWith를 사용해 sizeStocks,
    // stockData, 색상 옵션 등 기존 상품등록 데이터를 유실하지 않습니다.
    _products[idx] = p.copyWith(stockCount: newStock);
    _cache = List.from(_products);
    await _persist();
    // Firestore 재고 업데이트
    try {
      await _db.collection('products').doc(productId).set({
        'stockCount': newStock,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    if (previousStock <= 0 && newStock > 0) {
      await FcmService.sendRestockNotification(
        productId: productId,
        productName: p.name,
      );
    }
    return true;
  }

  /// 사이즈별 재고 업데이트 (Firestore에 sizeStocks + stockCount 동시 저장)
  static Future<bool> updateStockWithSizes(
    String productId,
    int newStock,
    Map<String, int> sizeStocks,
  ) async {
    try {
      final idx = _products.indexWhere((p) => p.id == productId);
      final current = idx >= 0 ? _products[idx] : null;
      final previousTotal = current?.stockCount ?? 0;
      final wasSoldOut = current?.isSoldOut ?? previousTotal <= 0;

      // 사이즈별 재고가 없는 상품은 전체 재고만 갱신합니다.
      // sizeStocks가 비어 있는데 current.sizes를 기준으로 0을 생성하면
      // 일반 상품의 재고 구조를 잘못된 사이즈별 0 재고로 덮어씁니다.
      if (sizeStocks.isEmpty) {
        await _db.collection('products').doc(productId).set({
          'stockCount': newStock,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (idx >= 0) {
          _products[idx] = current!.copyWith(stockCount: newStock);
          _cache = List.from(_products);
          await _persist();
        }
        if (wasSoldOut && newStock > 0) {
          await FcmService.sendRestockNotification(
            productId: productId,
            productName: current?.name ?? productId,
          );
        }
        return true;
      }

      final sizes = current?.sizes.isNotEmpty == true
          ? current!.sizes
          : sizeStocks.keys.toList();
      final colors = current?.colors.isNotEmpty == true
          ? current!.colors
          : <String>['기본'];

      // 사이즈별 총량을 색상×사이즈 재고로 변환합니다.
      // 기존 색상별 분배 비율은 유지하고, 기존 데이터가 없으면 색상별 균등 분배합니다.
      final stockData = <String, Map<String, int>>{};
      final soldOutSizes = <String>[];
      for (final size in sizes) {
        final target = sizeStocks[size] ?? 0;
        if (target <= 0) soldOutSizes.add(size);
        final previous = current?.stockData[size] ?? const <String, int>{};
        final previousTotal = previous.values.fold<int>(
          0,
          (total, qty) => total + qty,
        );
        final perColor = <String, int>{};
        if (colors.isEmpty) continue;
        if (previousTotal > 0) {
          var allocated = 0;
          for (var i = 0; i < colors.length; i++) {
            final color = colors[i];
            final value = i == colors.length - 1
                ? target - allocated
                : ((target * (previous[color] ?? 0)) / previousTotal).floor();
            perColor[color] = value < 0 ? 0 : value;
            allocated += perColor[color]!;
          }
        } else {
          final base = target ~/ colors.length;
          final remainder = target % colors.length;
          for (var i = 0; i < colors.length; i++) {
            perColor[colors[i]] = base + (i < remainder ? 1 : 0);
          }
        }
        stockData[size] = perColor;
      }

      await _db.collection('products').doc(productId).update({
        'stockCount': newStock,
        'sizeStocks': sizeStocks,
        'stockData': stockData,
        'soldOutSizes': soldOutSizes,
        'updatedAt': DateTime.now().toIso8601String(),
      });

      // 로컬 캐시도 동일한 세 필드로 즉시 갱신합니다.
      if (idx >= 0) {
        final p = _products[idx];
        _products[idx] = p.copyWith(
          stockCount: newStock,
          soldOutSizes: soldOutSizes,
          sizeStocks: sizeStocks,
          stockData: stockData,
        );
        _cache = List.from(_products);
        await _persist();
      }
      // 상품등록/재고 수정 다이얼로그 경로에서도 품절 해제 시 동일한 재입고 알림을 보냅니다.
      final hasAvailableSize = sizeStocks.isNotEmpty
          ? sizeStocks.values.any((stock) => stock > 0)
          : newStock > 0;
      if (wasSoldOut && hasAvailableSize) {
        final productName = current?.name ?? productId;
        await FcmService.sendRestockNotification(
          productId: productId,
          productName: productName,
        );
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  static Future<bool> updateSectionImages(
    String productId,
    String sectionKey,
    List<String> urls,
  ) async {
    try {
      // 섹션관리 탭은 관리자 전용 상품 목록에서 상품을 선택할 수 있으므로
      // 일반 상품 캐시(_products)에 없다는 이유로 저장을 중단하면 안 됩니다.
      // Firestore 최신 값을 먼저 읽어 다른 섹션 이미지도 덮어쓰지 않습니다.
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;

      final newMap = <String, List<String>>{};
      final raw = snapshot.data()?['sectionImages'];
      if (raw is Map) {
        for (final entry in raw.entries) {
          final value = entry.value;
          if (value is List) {
            newMap[entry.key.toString()] = value
                .map((item) => item.toString())
                .toList();
          }
        }
      }
      if (urls.isEmpty) {
        newMap.remove(sectionKey);
      } else {
        newMap[sectionKey] = List<String>.from(urls);
      }

      await ref.update({'sectionImages': newMap});

      // 캐시에 상품이 있으면 즉시 갱신하고, 없으면 다음 Firestore 로드가 기준이 됩니다.
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        _products[idx] = _products[idx].copyWithSectionImages(newMap);
        _cache = List.from(_products);
        await _persist();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  static Future<bool> updateSectionDescription(
    String productId,
    String sectionKey,
    String description,
  ) async {
    try {
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;
      final data = snapshot.data() ?? <String, dynamic>{};
      final descriptions = <String, String>{};
      final raw = data['sectionDescriptions'];
      if (raw is Map) {
        for (final entry in raw.entries) {
          descriptions[entry.key.toString()] = entry.value?.toString() ?? '';
        }
      }
      final value = description.trim();
      if (value.isEmpty) {
        descriptions.remove(sectionKey);
      } else {
        descriptions[sectionKey] = value;
      }
      await ref.update({'sectionDescriptions': descriptions});
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        _products[idx] = _products[idx].copyWith(
          sectionDescriptions: descriptions,
        );
        _cache = List.from(_products);
        await _persist();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  /// 섹션의 원형 이미지·설명 항목 목록을 저장합니다.
  /// 기존 상품 설정은 유지하고 sectionCardItems만 병합합니다.
  static Future<bool> updateSectionCardItems(
    String productId,
    String sectionKey,
    List<Map<String, dynamic>> items,
  ) async {
    try {
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;
      final data = snapshot.data() ?? <String, dynamic>{};
      final settings = <String, dynamic>{};
      final rawSettings = data['productSettings'];
      if (rawSettings is Map) {
        settings.addAll(Map<String, dynamic>.from(rawSettings));
      }
      final cardItems = <String, dynamic>{};
      final rawCardItems = settings['sectionCardItems'];
      if (rawCardItems is Map) {
        cardItems.addAll(Map<String, dynamic>.from(rawCardItems));
      }
      if (items.isEmpty) {
        cardItems.remove(sectionKey);
      } else {
        cardItems[sectionKey] = items
            .map(
              (item) => <String, dynamic>{
                'imageUrl': item['imageUrl']?.toString() ?? '',
                'title': item['title']?.toString() ?? '',
                'description': item['description']?.toString() ?? '',
              },
            )
            .toList();
      }
      settings['sectionCardItems'] = cardItems;
      await ref.update({'productSettings': settings});

      void updateCachedProduct(List<ProductModel> products) {
        final index = products.indexWhere((p) => p.id == productId);
        if (index < 0) return;
        products[index] = products[index].copyWith(productSettings: settings);
      }

      updateCachedProduct(_products);
      _cache = List.from(_products);
      await _persist();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  static Future<bool> updateSectionFabricWeights(
    String productId,
    String sectionKey,
    List<String> weights,
  ) async {
    try {
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;
      final data = snapshot.data() ?? <String, dynamic>{};
      final settings = <String, dynamic>{};
      final rawSettings = data['productSettings'];
      if (rawSettings is Map) {
        settings.addAll(Map<String, dynamic>.from(rawSettings));
      }
      final allWeights = <String, dynamic>{};
      final rawWeights = settings['sectionFabricWeights'];
      if (rawWeights is Map) {
        allWeights.addAll(Map<String, dynamic>.from(rawWeights));
      }
      final cleaned = weights
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();
      if (cleaned.isEmpty) {
        allWeights.remove(sectionKey);
      } else {
        allWeights[sectionKey] = cleaned;
      }
      settings['sectionFabricWeights'] = allWeights;
      await ref.update({'productSettings': settings});
      final index = _products.indexWhere((p) => p.id == productId);
      if (index >= 0) {
        _products[index] = _products[index].copyWith(productSettings: settings);
        _cache = List.from(_products);
        await _persist();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  /// 섹션 이미지 표시 칸의 높이 비율을 상품별로 저장합니다.
  static Future<bool> updateSectionImageLayout(
    String productId,
    String sectionKey,
    double heightRatio,
  ) async {
    try {
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;
      final data = snapshot.data() ?? <String, dynamic>{};
      final settings = <String, dynamic>{};
      final rawSettings = data['productSettings'];
      if (rawSettings is Map) {
        settings.addAll(Map<String, dynamic>.from(rawSettings));
      }
      final layouts = <String, dynamic>{};
      final rawLayouts = settings['sectionImageLayouts'];
      if (rawLayouts is Map) {
        layouts.addAll(Map<String, dynamic>.from(rawLayouts));
      }
      final normalized = heightRatio.clamp(0.45, 2.8).toDouble();
      if ((normalized - 1.08).abs() < 0.01) {
        layouts.remove(sectionKey);
      } else {
        layouts[sectionKey] = normalized;
      }
      settings['sectionImageLayouts'] = layouts;
      await ref.update({'productSettings': settings});
      final index = _products.indexWhere((p) => p.id == productId);
      if (index >= 0) {
        _products[index] = _products[index].copyWith(productSettings: settings);
        _cache = List.from(_products);
        await _persist();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  /// 섹션별 원단·봉제 마감 그룹(제목, 이미지, 항목명, 설명)을 저장합니다.
  static Future<bool> updateSectionConstructionGroups(
    String productId,
    String sectionKey,
    List<Map<String, dynamic>> groups,
  ) async {
    try {
      final ref = _db.collection('products').doc(productId);
      final snapshot = await ref.get();
      if (!snapshot.exists) return false;
      final data = snapshot.data() ?? <String, dynamic>{};
      final settings = <String, dynamic>{};
      final rawSettings = data['productSettings'];
      if (rawSettings is Map) {
        settings.addAll(Map<String, dynamic>.from(rawSettings));
      }
      final allGroups = <String, dynamic>{};
      final rawGroups = settings['sectionConstructionGroups'];
      if (rawGroups is Map) {
        allGroups.addAll(Map<String, dynamic>.from(rawGroups));
      }
      final cleaned = groups
          .map(
            (group) => <String, dynamic>{
              'title': group['title']?.toString().trim() ?? '',
              'items': (group['items'] is List ? group['items'] as List : [])
                  .whereType<Map>()
                  .map(
                    (item) => <String, dynamic>{
                      'imageUrl': item['imageUrl']?.toString() ?? '',
                      'title': item['title']?.toString() ?? '',
                      'description': item['description']?.toString() ?? '',
                    },
                  )
                  .where(
                    (item) =>
                        item['imageUrl'].toString().isNotEmpty ||
                        item['title'].toString().trim().isNotEmpty ||
                        item['description'].toString().trim().isNotEmpty,
                  )
                  .toList(),
            },
          )
          .where(
            (group) =>
                group['title'].toString().trim().isNotEmpty ||
                (group['items'] as List).isNotEmpty,
          )
          .toList();
      if (cleaned.isEmpty) {
        allGroups.remove(sectionKey);
      } else {
        allGroups[sectionKey] = cleaned;
      }
      settings['sectionConstructionGroups'] = allGroups;
      await ref.update({'productSettings': settings});
      final index = _products.indexWhere((p) => p.id == productId);
      if (index >= 0) {
        _products[index] = _products[index].copyWith(productSettings: settings);
        _cache = List.from(_products);
        await _persist();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return false;
    }
  }

  static Future<bool> updateMainImages(
    String productId,
    List<String> urls,
  ) async {
    final idx = _products.indexWhere((p) => p.id == productId);
    if (idx < 0) return false;
    final p = _products[idx];
    _products[idx] = ProductModel(
      id: p.id,
      name: p.name,
      category: p.category,
      subCategory: p.subCategory,
      price: p.price,
      originalPrice: p.originalPrice,
      description: p.description,
      images: urls,
      sizes: p.sizes,
      colors: p.colors,
      colorHexes: p.colorHexes,
      material: p.material,
      isNew: p.isNew,
      newExpiresAt: p.newExpiresAt,
      isSale: p.isSale,
      isFreeShipping: p.isFreeShipping,
      isGroupOnly: p.isGroupOnly,
      isGroup: p.isGroup,
      isActive: p.isActive,
      rating: p.rating,
      reviewCount: p.reviewCount,
      stockCount: p.stockCount,
      createdAt: p.createdAt,
      productCode: p.productCode,
      sectionImages: p.sectionImages,
      sectionDescriptions: p.sectionDescriptions,
      nameTranslations: p.nameTranslations,
      descriptionTranslations: p.descriptionTranslations,
    );
    _cache = List.from(_products);
    await _persist();
    // Firestore 메인 이미지 업데이트
    try {
      await _db.collection('products').doc(productId).update({'images': urls});
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
    return true;
  }

  // ── 동기 접근 (캐시 기반) ──────────────────────────────────────

  static List<ProductModel> getAllProductsSync() {
    _ensureCache();
    return _cache.where(_isPubliclyVisible).toList();
  }

  /// Firestore 로드 결과를 담은 캐시만 반환한다.
  /// 원격 상품이 없을 때 내장 더미 상품을 섞지 않아 웹·앱 목록을 일치시킨다.
  static List<ProductModel> getAllProductsGuaranteed() {
    _ensureCache();
    return _cache.where(_isPubliclyVisible).toList();
  }

  static List<ProductModel> getProductsByCategorySync(String category) {
    _ensureCache();
    if (category == '전체') return _cache.where(_isPubliclyVisible).toList();
    if (category == '신상품') {
      return _cache
          .where((p) => _isPubliclyVisible(p) && p.isNewActive)
          .toList();
    }
    if (category == '세일') {
      return _cache.where((p) => _isPubliclyVisible(p) && p.isSale).toList();
    }
    // 단체주문 탭: 단체전용 또는 일반 단체 상품 반환
    if (category == '단체주문') {
      return _cache
          .where((p) => _isPubliclyVisible(p) && (p.isGroupOnly || p.isGroup))
          .toList();
    }
    return _cache
        .where((p) => _isPubliclyVisible(p) && p.category == category)
        .toList();
  }

  static ProductModel? getProductByIdSync(String id) {
    _ensureCache();
    try {
      final product = _cache.firstWhere((p) => p.id == id);
      return _isPubliclyVisible(product) ? product : null;
    } catch (_) {
      return null;
    }
  }

  /// 번역 필드만 Firestore에 업데이트 (가볍게)
  static Future<void> updateTranslations({
    required String productId,
    Map<String, String>? nameTranslations,
    Map<String, String>? descriptionTranslations,
  }) async {
    try {
      final data = <String, dynamic>{};
      if (nameTranslations != null && nameTranslations.isNotEmpty) {
        data['nameTranslations'] = nameTranslations;
      }
      if (descriptionTranslations != null &&
          descriptionTranslations.isNotEmpty) {
        data['descriptionTranslations'] = descriptionTranslations;
      }
      if (data.isEmpty) return;

      await _db
          .collection('products')
          .doc(productId)
          .set(data, SetOptions(merge: true));
      // 로컬 캐시도 업데이트
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        final p = _products[idx];
        _products[idx] = p.copyWithTranslations(
          nameTranslations: nameTranslations ?? p.nameTranslations,
          descriptionTranslations:
              descriptionTranslations ?? p.descriptionTranslations,
        );
        _cache = List.from(_products);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }
}
