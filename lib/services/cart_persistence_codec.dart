import 'dart:convert';

import '../models/models.dart';

Map<String, dynamic> cartItemToJson(CartItem item) => {
  'id': item.id,
  'product': item.product.toJson(),
  'size': item.selectedSize,
  'color': item.selectedColor,
  'quantity': item.quantity,
  'extraPrice': item.extraPrice,
  'customOptions': item.customOptions,
};

CartItem cartItemFromJson(String encoded) {
  final data = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
  final productData = Map<String, dynamic>.from(data['product'] as Map);
  return CartItem(
    id:
        data['id']?.toString() ??
        '${productData['id']}_${DateTime.now().microsecondsSinceEpoch}',
    product: ProductModel.fromJson(productData),
    selectedSize: data['size']?.toString() ?? '',
    selectedColor: data['color']?.toString() ?? '',
    quantity: (data['quantity'] as num?)?.toInt() ?? 1,
    extraPrice: (data['extraPrice'] as num?)?.toDouble() ?? 0,
    customOptions: data['customOptions'] is Map
        ? Map<String, dynamic>.from(data['customOptions'] as Map)
        : null,
  );
}

String encodeCartItem(CartItem item) => jsonEncode(cartItemToJson(item));
