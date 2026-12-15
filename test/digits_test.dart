import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/pdf_engine.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

/// Fleet rule (Muhammad, 2026-12-15): Latin digits (0-9) in every app and
/// language, including Arabic UI, screenshots and store assets. Never
/// Arabic-Indic digits, and no locale NumberFormat may convert them.
void main() {
  final arabicIndic = RegExp(r'[\u0660-\u0669\u06F0-\u06F9]');

  test('no Arabic UI string contains an Arabic-Indic digit', () {
    final arabic = jsonDecode(
      File('lib/l10n/app_ar.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(arabic.entries, isNotEmpty);
    final offenders = <String>[];
    for (final entry in arabic.entries) {
      if (entry.key.startsWith('@')) continue;
      final value = entry.value;
      if (value is String && arabicIndic.hasMatch(value)) {
        offenders.add(entry.key);
      }
    }
    expect(offenders, isEmpty, reason: 'Arabic-Indic digits in: $offenders');
  });

  test('store metadata carries Latin digits only', () {
    final offenders = <String>[];
    for (final dir in [
      Directory('fastlane/metadata/android/ar'),
      Directory('fastlane/metadata/ios/ar-SA'),
    ]) {
      for (final file in dir.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.txt')) continue;
        if (arabicIndic.hasMatch(file.readAsStringSync())) {
          offenders.add(file.path);
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Arabic-Indic digits in: $offenders');
  });

  test('no NumberFormat in lib can convert digits by locale', () {
    final offenders = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      if (file.readAsStringSync().contains('NumberFormat')) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty, reason: 'NumberFormat used in: $offenders');
  });

  testWidgets('Arabic getters render Latin digits', (t) async {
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
      l.step(context.num(2), context.num(onboardingSteps)),
      l.page(context.num(12)),
      l.pageCount(context.num(3)),
      l.ofCap(context.amount(0.8), context.num(25)),
      l.badCap(
        context.amount(PdfSettings.minMb),
        context.amount(PdfSettings.maxMb),
      ),
    ];
    for (final text in texts) {
      expect(arabicIndic.hasMatch(text), isFalse, reason: text);
      expect(RegExp(r'[0-9]').hasMatch(text), isTrue, reason: text);
    }
    expect(context.num(12), '12');
    expect(context.amount(1.25), '1.25');
    // Page noun forms still follow the count.
    expect(l.unitPages(1), 'صفحة');
    expect(l.unitPages(2), 'صفحتان');
    expect(l.unitPages(3), 'صفحات');
    expect(l.unitPages(11), 'صفحة');
  });
}
