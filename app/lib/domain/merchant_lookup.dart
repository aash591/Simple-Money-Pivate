import 'brand_icons.dart';

final _notIdentifier = RegExp(r'[^a-z0-9]');

String normalizedMerchant(String value) =>
    value.toLowerCase().replaceAll(_notIdentifier, '');

// The generated catalog never changes during a process. Pre-index its exact
// aliases once rather than normalizing hundreds of names for every row.
Map<String, String> _index({required bool servicesOnly}) {
  final result = <String, String>{};
  for (final brand in brandIcons) {
    if (servicesOnly && (brand.isBank || brand.isPayment)) continue;
    final key = 'brand:${brand.key}';
    // Preserve the previous first-in-catalog precedence on collisions.
    result.putIfAbsent(brand.key, () => key);
    result.putIfAbsent(normalizedMerchant(brand.title), () => key);
  }
  return result;
}

final _all = _index(servicesOnly: false);
final _services = _index(servicesOnly: true);

String? exactMerchantIcon(String normalized, {bool servicesOnly = false}) =>
    (servicesOnly ? _services : _all)[normalized];
