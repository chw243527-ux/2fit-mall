import 'package:flutter_test/flutter_test.dart';
import 'package:twofit_mall/models/models.dart';
import 'package:twofit_mall/services/cart_persistence_codec.dart';

ProductModel _product() => ProductModel(
  id: 'group-shirt-001',
  name: '단체 라운드티',
  category: '라운드티',
  price: 68000,
  originalPrice: 68000,
  description: '회귀 테스트 상품',
  images: const ['https://example.com/group-shirt.png'],
  sizes: const ['M', 'L'],
  colors: const ['Black'],
  isNew: false,
  isSale: false,
  isFreeShipping: true,
  rating: 0,
  reviewCount: 0,
  stockCount: 100,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  test('결제 실패 후 재진입에 필요한 장바구니 상태를 보존한다', () {
    final original = CartItem(
      id: 'cart-group-001',
      product: _product(),
      selectedSize: 'L',
      selectedColor: 'Black',
      quantity: 5,
      extraPrice: 8000,
      customOptions: {
        'orderType': 'group',
        'fabric': '심리스',
        'fabricWeight': '200g',
        'managerName': '홍길동',
        'phone': '010-1234-5678',
        'email': 'buyer@example.com',
        'address': '서울시 강남구 테헤란로 1',
        'addressDetail': '101호',
        'members': [
          {'name': '김철수', 'number': '10'},
          {'name': '이영희', 'number': '11'},
        ],
      },
    );

    final restored = cartItemFromJson(encodeCartItem(original));

    expect(restored.id, original.id);
    expect(restored.product.id, original.product.id);
    expect(restored.selectedSize, 'L');
    expect(restored.selectedColor, 'Black');
    expect(restored.quantity, 5);
    expect(restored.extraPrice, 8000);
    expect(restored.customOptions?['orderType'], 'group');
    expect(restored.customOptions?['managerName'], '홍길동');
    expect(restored.customOptions?['addressDetail'], '101호');
    expect(restored.customOptions?['members'], isA<List<dynamic>>());
    expect(
      (restored.customOptions?['members'] as List<dynamic>).length,
      2,
    );
  });

  test('일반 결제 실패 재시도 시 장바구니를 비우지 않을 수 있는 상태를 확인한다', () {
    final item = CartItem(
      id: 'cart-ready-001',
      product: _product(),
      selectedSize: 'M',
      selectedColor: 'Black',
      quantity: 1,
    );
    final restored = cartItemFromJson(encodeCartItem(item));

    // 결제 성공 전에는 clearCart가 호출되지 않으므로 재시도에 필요한
    // 상품·옵션 정보가 직렬화 경계를 통과해 그대로 남아 있어야 합니다.
    expect(restored.quantity, 1);
    expect(restored.product.name, '단체 라운드티');
  });
}
