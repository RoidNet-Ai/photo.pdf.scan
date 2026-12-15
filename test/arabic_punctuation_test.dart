import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Two punctuation mistakes that read as carelessness in Arabic UI, both
/// checked over the whole string table and the content files:
/// a sentence that ends on the Arabic comma, and the Arabic decimal mark used
/// as punctuation between clauses instead of between digits.
const arabicComma = '\u060c';
const arabicDecimal = '\u066b';

List<String> _arabicStrings(String path) {
  final data =
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return [
    for (final entry in data.entries)
      if (!entry.key.startsWith('@') && entry.value is String)
        entry.value as String,
  ];
}

/// Every value in a JSON content file, however deeply nested.
List<String> _jsonStrings(Object? node) => switch (node) {
  String value => [value],
  List<Object?> list => [for (final item in list) ..._jsonStrings(item)],
  Map<String, Object?> map => [
    for (final entry in map.entries) ...[
      ..._jsonStrings(entry.key),
      ..._jsonStrings(entry.value),
    ],
  ],
  _ => const [],
};

List<String> problemsIn(Iterable<String> strings) {
  final problems = <String>[];
  for (final value in strings) {
    if (value.trimRight().endsWith(arabicComma) ||
        value.contains('$arabicComma}')) {
      problems.add('ends a sentence on the Arabic comma: $value');
    }
    for (var i = 0; i < value.length; i++) {
      if (value[i] != arabicDecimal) continue;
      final before = i == 0 ? '' : value[i - 1];
      final after = i == value.length - 1 ? '' : value[i + 1];
      bool digit(String c) =>
          c.isNotEmpty && '0123456789٠١٢٣٤٥٦٧٨٩'.contains(c);
      if (!digit(before) || !digit(after)) {
        problems.add('decimal mark used as punctuation: $value');
      }
    }
  }
  return problems;
}

void main() {
  test('the Arabic strings use the comma and the decimal mark correctly', () {
    final strings = <String>[
      ..._arabicStrings('lib/l10n/app_ar.arb'),
      ..._jsonStrings(
        jsonDecode(File('assets/guides.json').readAsStringSync()),
      ),
    ];
    expect(strings, isNotEmpty);
    expect(problemsIn(strings), isEmpty);
  });

  test('the check catches both mistakes when they are there', () {
    expect(
      problemsIn(['اقتراحنا الآن،']),
      isNotEmpty,
      reason: 'a trailing Arabic comma must be caught',
    );
    expect(
      problemsIn(['حفظ، مشاركة']),
      isEmpty,
      reason: 'a comma between clauses is fine',
    );
    expect(problemsIn(['{n, plural, few{صفحات،}}']), isNotEmpty);
    expect(problemsIn(['٠٫٨']), isEmpty, reason: 'a real decimal is fine');
    expect(
      problemsIn(['١٠٫ الحفظ']),
      isNotEmpty,
      reason: 'a decimal mark between a number and a word is punctuation',
    );
  });
}
