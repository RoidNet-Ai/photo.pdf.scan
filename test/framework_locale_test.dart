// The framework draws its own strings: a date picker's Cancel and OK, a back button's tooltip, a
// dialog's dismiss label. An app can declare Arabic, carry a full Arabic string table and still
// show English there, because the delegate that supplies them resolves to the framework's default.
// A test that only reads the app's own tables cannot see it.
//
// Two things are asserted, and the second is the one that catches a delegate that is present but
// still English: the resolved locale equals the app's, and at least one framework string actually
// differs between two declared languages.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/draft.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

class _FixedLanguage extends AppLanguage {
  _FixedLanguage(this.code);
  final String code;

  @override
  String build() => code;
}

Future<void> _pumpWith(WidgetTester t, String code) async {
  final tmp = Directory.systemTemp.createTempSync('scan_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      cacheProvider.overrideWithValue(() async => tmp),
      languageProvider.overrideWith(() => _FixedLanguage(code)),
    ],
  );
  addTearDown(container.dispose);
  t.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await t.pumpWidget(
    UncontrolledProviderScope(
      key: ValueKey(code),
      container: container,
      child: const ScannerApp(),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the framework speaks the app language too', (t) async {
    await _pumpWith(t, 'en');
    final declared = t
        .widget<MaterialApp>(find.byType(MaterialApp))
        .supportedLocales
        .map((l) => l.languageCode)
        .toList();
    expect(
      declared,
      isNotEmpty,
      reason: 'the app declares no supported locale, so there is nothing to hold it to',
    );

    final okLabels = <String, String>{};
    for (final code in declared) {
      await _pumpWith(t, code);
      final context = t.element(find.byType(Navigator).first);
      final resolved = Localizations.localeOf(context).languageCode;
      expect(
        resolved,
        code,
        reason:
            'inside a $code app the framework resolved its own strings to $resolved: '
            'a delegate is missing or is falling back',
      );
      okLabels[code] = MaterialLocalizations.of(context).okButtonLabel;
    }

    if (declared.length > 1) {
      expect(
        okLabels.values.toSet().length,
        greaterThan(1),
        reason:
            'every declared language returned the same framework label, so the delegate is '
            'present and resolving to one language: $okLabels',
      );
    }
  });
}
