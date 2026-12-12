import 'package:flutter_test/flutter_test.dart';
import 'package:twofit_mall/models/models.dart';
import 'package:twofit_mall/providers/providers.dart';

ProductModel _product({
  required String id,
  required String name,
  required String category,
  String middleCategory = '',
  String subCategory = '',
}) {
  return ProductModel(
    id: id,
    name: name,
    category: category,
    middleCategory: middleCategory,
    subCategory: subCategory,
    price: 10000,
    description: '',
    images: const [],
    sizes: const ['M'],
    colors: const [],
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  test('싱글렛 A는 대분류가 달라도 상품명·소분류 기준으로 포함한다', () {
    final athletics = _product(
      id: 'a-athletics',
      name: '싱글렛 A타입 육상 유니폼',
      category: '육상',
      subCategory: '싱글렛 A타입세트',
    );
    final group = _product(
      id: 'a-group',
      name: '단체 싱글렛 A 세트',
      category: '단체주문',
      middleCategory: '단체 유니폼',
    );

    expect(
      ProductProvider.matchesCatalogCategory(athletics, '싱글렛 A타입'),
      isTrue,
    );
    expect(ProductProvider.matchesCatalogCategory(group, '싱글렛 A타입'), isTrue);
  });

  test('일반 카테고리는 다른 대분류 상품을 섞지 않는다', () {
    final running = _product(
      id: 'running',
      name: '싱글렛 A타입 육상 유니폼',
      category: '육상',
    );
    final tights = _product(id: 'tights', name: '퍼포먼스 타이즈', category: '타이즈');

    expect(ProductProvider.matchesCatalogCategory(running, '타이즈'), isFalse);
    expect(ProductProvider.matchesCatalogCategory(tights, '타이즈'), isTrue);
  });

  test('싱글렛 A 이외 카테고리도 중분류 기준으로 대분류를 넘겨 찾는다', () {
    final runningTights = _product(
      id: 'running-tights',
      name: '레이스 타이즈',
      category: '육상',
      middleCategory: '타이즈',
    );

    expect(
      ProductProvider.matchesCatalogCategory(runningTights, '타이즈'),
      isTrue,
    );
  });
}
