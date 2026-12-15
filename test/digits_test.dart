import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/pdf_engine.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

import 'l10n_guard.dart';

/// Guards the rule that Arabic UI never shows Latin digits. Scanned document
/// content is not part of this file, so nothing here is whitelisted.
void main() {
  final arabic = jsonDecode(
    File('lib/l10n/app_ar.arb').readAsStringSync(),
  ) as Map<String, dynamic>;
  final latin = RegExp(r'[0-9]');

  test('no Arabic UI string contains a Latin digit', () {
    final offenders = <String>[];
    expect(
      arabic.entries,
      isNotEmpty,
      reason: 'the subject of this test must not be empty, or it passes over nothing',
    );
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
      l.step(context.num(2), context.num(onboardingSteps)),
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
    expect(l.step(context.num(2), context.num(onboardingSteps)), contains('٢'));
    expect(l.page(context.num(12)), contains('١٢'));
    expect(
      l.badCap(
        context.amount(PdfSettings.minMb),
        context.amount(PdfSettings.maxMb),
      ),
      contains('٠٫١'),
    );
    expect(
      l.badCap(
        context.amount(PdfSettings.minMb),
        context.amount(PdfSettings.maxMb),
      ),
      isNot(contains('0.1')),
    );
    expect(
      l.pageLimit(
        context.num(PdfSettings.maxPages),
        l.unitPages(PdfSettings.maxPages),
      ),
      contains('٣٠'),
    );

    // The page noun changes with the count: one, two, three to ten, and eleven
    // and up each take a different form. A fixed noun is wrong at most values
    // even when every digit is right.
    expect(l.unitPages(0), 'صفحات');
    expect(l.unitPages(1), 'صفحة');
    expect(l.unitPages(2), 'صفحتان');
    expect(l.unitPages(3), 'صفحات');
    expect(l.unitPages(11), 'صفحة');
    expect(l.unitPages(100), 'صفحة');
    // A remainder is not the number itself: 101 is not one and 102 is not the
    // dual, but 103 takes the few form because its last two digits do.
    expect(l.unitPages(101), 'صفحة');
    expect(l.unitPages(102), 'صفحة');
    expect(l.unitPages(103), 'صفحات');
    expect(l.unitPages(111), 'صفحة');
    expect(context.amount(0.8), contains('٫'));
    expect(l.ofCap(context.amount(1.25), context.num(25)), contains('١٫٢٥'));
  });

  test('no Arabic sentence from an asset carries a Latin digit', () {
    // Content that comes from a JSON file never passes through the digit
    // formatter, so the only place to catch it is the file itself. This is the
    // shape of a defect found in another app: a number in an asset, rendered
    // raw, in the middle of an Arabic sentence.
    final arabicLetters = RegExp(r'[\u0600-\u06FF]');
    final offenders = <String>[];
    for (final path in ['assets/guides.json']) {
      final strings = <String>[];
      void walk(Object? node) {
        if (node is String) {
          strings.add(node);
        } else if (node is List) {
          expect(
            node,
            isNotEmpty,
            reason: 'the subject of this test must not be empty, or it passes over nothing',
          );
          for (final item in node) {
            walk(item);
          }
        } else if (node is Map) {
          for (final entry in node.entries) {
            walk(entry.value);
          }
        }
      }

      walk(jsonDecode(File(path).readAsStringSync()));
      for (final value in strings) {
        if (arabicLetters.hasMatch(value) && latin.hasMatch(value)) {
          offenders.add('$path: $value');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Latin digits in Arabic content: $offenders',
    );
  });

  test('the asset check catches a Latin digit when one is planted', () {
    final arabicLetters = RegExp(r'[\u0600-\u06FF]');
    expect(arabicLetters.hasMatch('صفحة 2 من 4'), isTrue);
    expect(latin.hasMatch('صفحة 2 من 4'), isTrue);
    expect(latin.hasMatch('assets/samples/iqama-1.jpg'), isTrue);
    expect(arabicLetters.hasMatch('assets/samples/iqama-1.jpg'), isFalse);
  });
}
