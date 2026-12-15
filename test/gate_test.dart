import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/upgrade/pro_store.dart';

/// The six paperwork guides are the paid tier, and a build that cannot take a
/// payment must lock nothing.
void main() {
  test('a build with no store key locks nothing', () {
    expect(ProStore.instance.configured, isFalse);
    expect(ProStore.instance.gating, isFalse);
  });

  test('the paid guides are the six in the shipped file', () {
    final guides = jsonDecode(
      File('assets/guides.json').readAsStringSync(),
    ) as List<dynamic>;
    expect(guides, hasLength(6));
    expect(guides.map((g) => (g as Map<String, dynamic>)['id']).toSet(), {
      'iqama',
      'school',
      'visa',
      'employer',
      'expense',
      'rental',
    });
  });
}
