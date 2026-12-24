import 'merchant_lookup.dart';
import 'category.dart';
import 'service_icon.dart';
import 'transaction.dart';

/// Resolve existing transactions at display time, without overwriting choices.
String? transactionIcon(MoneyTransaction transaction, Category? category) {
  if (transaction.icon != null) return transaction.icon;
  final title = (transaction.title ?? '').toLowerCase();
  final normalized = normalizedMerchant(title);
  final categoryName = category?.name.toLowerCase().trim();

  // These aliases distinguish services whose SMS names differ from the catalog.
  final service = serviceIcon(title);
  if (service != null) return service;
  if (categoryName == 'public transport' ||
      categoryName == 'train' ||
      categoryName == 'bus' ||
      categoryName == 'cab') {
    if (normalized.contains('irctc')) return 'brand:irctc';
    if (normalized.startsWith('indianrail')) return 'train';
    if (normalized.contains('ksrtc') || normalized.startsWith('keralastat')) {
      return 'brand:ksrtc';
    }
  }
  // Exact matching avoids mistaking a person or intermediary for a merchant.
  if (normalized.isNotEmpty) {
    final brand = exactMerchantIcon(normalized);
    if (brand != null) return brand;
  }
  if (categoryName == 'fuel' &&
      (category?.icon == null || category?.icon == 'car_battery')) {
    return 'fuel';
  }
  if (category == null || categoryName == 'transfers') return 'bank_transfer';
  return category.icon;
}
