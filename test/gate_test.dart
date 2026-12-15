import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/free_tier.dart';
import 'package:photo_pdf_scan/upgrade/pro_store.dart';

/// Fail-closed gating: a build that cannot take a payment keeps the paid
/// tier locked and the free tier open. The old shape
/// (`gating = configured && !pro`) unlocked everything when RevenueCat
/// failed or its key was missing.
void main() {
  setUp(() => ProStore.instance.debugReset());
  tearDown(() => ProStore.instance.debugReset());

  test('no store key: paid stays locked, free stays open', () {
    expect(ProStore.instance.configured, isFalse);
    expect(ProStore.instance.pro, isFalse);
    expect(ProStore.instance.gating, isTrue);
    expect(FreeTier.isGuideFree(0), isTrue);
    expect(FreeTier.isGuideFree(1), isTrue);
    expect(FreeTier.isGuideFree(2), isFalse);
  });

  test('a cached/live Pro entitlement is the only thing that opens paid', () {
    ProStore.instance.debugReset(pro: true);
    expect(ProStore.instance.gating, isFalse);
    ProStore.instance.debugSetPro(false);
    expect(ProStore.instance.gating, isTrue);
  });

  test('the guides are the six in the shipped file, two of them free', () {
    final guides = jsonDecode(
      File('assets/guides.json').readAsStringSync(),
    ) as List<dynamic>;
    expect(guides, hasLength(FreeTier.totalGuideCount));
    expect(guides.map((g) => (g as Map<String, dynamic>)['id']).toSet(), {
      'iqama',
      'school',
      'visa',
      'employer',
      'expense',
      'rental',
    });
    expect(FreeTier.freeGuideCount, 2);
  });
}
