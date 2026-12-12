import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

import 'l10n_guard.dart';

/// Guards the rule that Arabic UI never shows Latin digits. Scanned document
/// content is not part of this file, so nothing here is whitelisted.
void main() {
  final arabic =
      jsonDecode(File('lib/l10n/app_ar.arb').readAsStringSync())
          as Map<String, dynamic>;
  final latin = RegExp(r'[0-9]');

  test('no Arabic UI string contains a Latin digit', () {
    final offenders = <String>[];
    for (final entry in arabic.entries) {
      if (entry.key.startsWith('@')) continue;
      final value = entry.value;
      if (value is String && latin.hasMatch(userVisibleText(value))) {
        offenders.add(entry.key);
      }
    }
    expect(offenders, isEmpty, reason: 'Latin digits in: $offenders');
    final latinDot = RegExp('[٠-٩]\\.[٠-٩]');
    final dots = arabic.entries
        .where((e) => !e.key.startsWith('@') && e.value is String)
        .where((e) => latinDot.hasMatch(e.value as String))
        .map((e) => e.key)
        .toList();
    expect(dots, isEmpty, reason: 'Latin decimal marks in: $dots');
  });

  testWidgets('Arabic getters render Arabic-Indic digits and ٫', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final l = AppLocalizations.of(context)!;
    final texts = [
      l.step(context.num(2)),
      l.page(context.num(1)),
      l.page(context.num(12)),
      l.pageCount(context.num(3)),
      l.mb(context.num(5)),
      l.ofCap(context.amount(0.8), context.num(25)),
    ];
    for (final text in texts) {
      expect(latin.hasMatch(text), isFalse, reason: text);
      expect(RegExp('[٠-٩]').hasMatch(text), isTrue, reason: text);
    }
    expect(l.step(context.num(2)), contains('٢'));
    expect(l.page(context.num(12)), contains('١٢'));
    expect(l.badCap, contains('٠٫١'));
    expect(l.badCap, isNot(contains('0.1')));
    expect(l.pageLimit, contains('٣٠'));
    expect(context.amount(0.8), contains('٫'));
    expect(l.ofCap(context.amount(1.25), context.num(25)), contains('١٫٢٥'));
  });
}
