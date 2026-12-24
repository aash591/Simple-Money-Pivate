import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/brand_icons.dart';
import 'package:simple_money/domain/merchant_lookup.dart';

void main() {
  test('indexed icon aliases preserve the ordered catalog lookup', () {
    String? legacy(String name, bool services) {
      for (final brand in brandIcons) {
        if (services && (brand.isBank || brand.isPayment)) continue;
        if (name == brand.key || name == normalizedMerchant(brand.title)) {
          return 'brand:${brand.key}';
        }
      }
      return null;
    }

    final aliases = {
      for (final brand in brandIcons) brand.key,
      for (final brand in brandIcons) normalizedMerchant(brand.title),
      'unknownperson',
      '',
    };
    for (final services in [false, true]) {
      for (final name in aliases) {
        expect(
          exactMerchantIcon(name, servicesOnly: services),
          legacy(name, services),
        );
      }
    }
  });
}
