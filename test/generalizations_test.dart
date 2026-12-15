import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/app_config.dart';
import 'package:photo_pdf_scan/iap_config.dart';

/// Guards for Muhammad's fleet generalizations (2026-12-15).
void main() {
  String libSource() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .map((f) => f.readAsStringSync())
      .join('\n');

  test('in-app contact is WhatsApp only, number never displayed', () {
    expect(AppConfig.whatsappUri.host, 'wa.me');
    expect(AppConfig.whatsappUri.path, startsWith('/963'));
    final src = libSource();
    // No second (Turkish) number inside the app, no tel: link, and the
    // settings tile shows a WhatsApp label, not a number.
    expect(src.contains('905510185488'), isFalse);
    expect(src.contains("'tel'"), isFalse);
    expect(src.contains('whatsappSupport'), isTrue);
  });

  test('discount products exist beside the main plans', () {
    expect(IAPConfig.discountProductIds, [
      'pro_yearly_discount',
      'pro_lifetime_discount',
    ]);
    expect(IAPConfig.allProductIds.length, 6);
    expect(IAPConfig.isSubscription(IAPConfig.yearlyDiscount), isTrue);
    expect(IAPConfig.isSubscription(IAPConfig.lifetimeDiscount), isFalse);
  });

  test('all five ad formats are wired and shown', () {
    final src = libSource();
    for (final marker in [
      'BannerAd(',
      'InterstitialAd.load',
      'RewardedAd.load',
      'NativeAd(',
      'AppOpenAd.load',
      'adLabel',
      '_HomeRewardedCard',
      'maybeShowOnResume',
    ]) {
      expect(src.contains(marker), isTrue, reason: marker);
    }
    // Banner above the bottom bar: the ad bar is built before NavigationBar.
    final main = File('lib/main.dart').readAsStringSync();
    expect(
      main.indexOf('_AdBarUnlessPro()'),
      lessThan(main.indexOf('NavigationBar(')),
    );
  });

  test('closing the first paywall shows the discount offer', () {
    final pro = File('lib/pro.dart').readAsStringSync();
    expect(pro.contains('isDiscount'), isTrue);
    expect(pro.contains('discountOffers'), isTrue);
    expect(pro.contains('popUntil'), isTrue);
  });
}
