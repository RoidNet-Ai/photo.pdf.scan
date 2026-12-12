import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/iap_config.dart';
import 'package:photo_pdf_scan/pro.dart';

void main() {
  test('the paywall needs a real SKU, price and localized benefits', () {
    final good = StoreOffer(
      id: IAPConfig.productId,
      price: '12',
      benefits: const [StoreBenefit(en: 'Benefit', ar: 'ميزة')],
      openPurchase: () async {},
    );
    final empty = StoreOffer(
      id: IAPConfig.productId,
      price: '12',
      benefits: const [],
      openPurchase: () async {},
    );
    final wrong = StoreOffer(
      id: 'other',
      price: '12',
      benefits: good.benefits,
      openPurchase: () async {},
    );
    final noPrice = StoreOffer(
      id: IAPConfig.productId,
      price: '',
      benefits: good.benefits,
      openPurchase: () async {},
    );
    expect(purchasableOffer(null), isNull);
    expect(purchasableOffer([]), isNull);
    expect(purchasableOffer([empty, wrong, noPrice]), isNull);
    expect(purchasableOffer([empty, good]), good);
  });
  test('Arabic app strings contain no Latin words', () {
    final map =
        jsonDecode(File('lib/l10n/app_ar.arb').readAsStringSync())
            as Map<String, dynamic>;
    for (final item in map.entries.where((e) => !e.key.startsWith('@'))) {
      final text = (item.value as String).replaceAll(RegExp(r'\{[^}]*\}'), '');
      expect(RegExp(r'[A-Za-z]').hasMatch(text), isFalse, reason: item.key);
    }
  });
}
