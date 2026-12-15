// A pushed page and a dialog both take their direction from above the Navigator, not from the
// screen that opens them. Set at the app root, every route and every dialog inherits it. Set on a
// screen, everything that screen opens falls back to the MaterialApp default, which is left to
// right: an Arabic page and six Arabic dialogs shipped laid out LTR that way in a sibling app whose
// home screen was correctly RTL.
//
// The guard reads the app's own supportedLocales and holds it to them, so a product decision about
// which languages ship cannot leave this test asserting a language the app no longer has. It
// asserts nothing per page on purpose: when the root sets the direction, a per-page direction test
// cannot fail, and a test that cannot fail is not a guard.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:photo_pdf_scan/draft.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

/// Right-to-left languages, as a set rather than a single case: the expected direction is derived
/// from the locale, so it never has to be edited when the app's language list changes.
const _rtl = {'ar', 'fa', 'he', 'ur'};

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
  testWidgets(
    'the root resolves every locale it declares to that locale\'s direction',
    (t) async {
      await _pumpWith(t, 'en');
      final declared = t
          .widget<MaterialApp>(find.byType(MaterialApp))
          .supportedLocales
          .map((l) => l.languageCode)
          .toSet();
      expect(
        declared,
        isNotEmpty,
        reason: 'the app declares no supported locale, so there is nothing to hold it to',
      );

      for (final code in declared) {
        await _pumpWith(t, code);
        final direction = Directionality.of(
          t.element(find.byType(Navigator).first),
        );
        expect(
          direction,
          _rtl.contains(code) ? TextDirection.rtl : TextDirection.ltr,
          reason:
              'locale $code must reach the Navigator: a pushed route and a dialog both read '
              'their direction from there, not from the screen that opens them',
        );
      }
    },
  );
}
