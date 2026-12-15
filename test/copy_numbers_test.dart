import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/pdf_engine.dart';

/// Every number the copy states comes from the constant that defines it, and
/// nothing in either language spells one out in its own digits. A limit that
/// drifts is a limit a user hits, and they read it as the app lying.
void main() {
  const arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  String arabicOf(String digits) =>
      digits.split('').map((d) => d == '.' ? '٫' : arabic[int.parse(d)]).join();

  late AppLocalizations ar;
  late AppLocalizations en;

  setUp(() async {
    Future<AppLocalizations> load(Locale locale) async {
      final delegate = AppLocalizations.delegate;
      final load = await delegate.load(locale);
      return load;
    }

    ar = await load(const Locale('ar'));
    en = await load(const Locale('en'));
  });

  Map<String, dynamic> arb(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  test('the page limit is read from PdfSettings.maxPages', () {
    final a = arb('lib/l10n/app_ar.arb');
    final e = arb('lib/l10n/app_en.arb');
    for (final key in ['pageLimit', 'badCap', 'step']) {
      expect(e[key], contains('{'), reason: '$key must take a placeholder');
      expect(a[key], contains('{'), reason: '$key must take a placeholder');
    }
    // Neither language prints the limit as a literal of its own.
    for (final value in [
      e['pageLimit'],
      a['pageLimit'],
      e['step'],
      a['step'],
    ]) {
      expect(
        value,
        isNot(contains('${PdfSettings.maxPages}')),
        reason: '$value',
      );
      expect(
        value,
        isNot(contains(arabicOf('${PdfSettings.maxPages}'))),
        reason: '$value',
      );
    }
    // The rendered sentence carries the constant's number.
    expect(
      ar.pageLimit(
        arabicOf('${PdfSettings.maxPages}'),
        ar.unitPages(PdfSettings.maxPages),
      ),
      contains(arabicOf('${PdfSettings.maxPages}')),
    );
    expect(
      en.pageLimit(
        '${PdfSettings.maxPages}',
        en.unitPages(PdfSettings.maxPages),
      ),
      contains('${PdfSettings.maxPages}'),
    );
  });

  test('the size range is read from minMb and maxMb', () {
    final a = arb('lib/l10n/app_ar.arb');
    final e = arb('lib/l10n/app_en.arb');
    final minText = PdfSettings.minMb.toString().replaceFirst(
      RegExp(r'\.0$'),
      '',
    );
    final maxText = PdfSettings.maxMb
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    for (final value in [e['badCap'], a['badCap']]) {
      expect(value, isNot(contains(minText)), reason: '$value');
      expect(value, isNot(contains(maxText)), reason: '$value');
      expect(value, isNot(contains(arabicOf(minText))), reason: '$value');
    }
    // Rendered in Arabic, the range keeps the Arabic decimal mark.
    final arabicRange = ar.badCap(arabicOf(minText), arabicOf(maxText));
    expect(arabicRange, contains('٫'));
    expect(RegExp('[0-9]').hasMatch(arabicRange), isFalse, reason: arabicRange);
  });

  test('the step eyebrow is numbered out of the step constant', () {
    // Four steps exist, and the copy says "of {total}" for each of them.
    expect(onboardingSteps, 4);
    for (var i = 1; i <= onboardingSteps; i++) {
      final line = en.step('$i', '$onboardingSteps');
      expect(line, contains('$i OF $onboardingSteps'), reason: line);
      final arabicLine = ar.step(arabicOf('$i'), arabicOf('$onboardingSteps'));
      expect(
        arabicLine,
        contains(arabicOf('$onboardingSteps')),
        reason: arabicLine,
      );
      expect(RegExp('[0-9]').hasMatch(arabicLine), isFalse, reason: arabicLine);
    }
  });
}
