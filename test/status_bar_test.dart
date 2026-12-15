import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:photo_pdf_scan/ui_shared.dart';

void main() {
  test('status bar icons follow the app surface in both themes', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final theme = buildTheme(brightness);
      final surface = theme.colorScheme.surface;
      final style = theme.appBarTheme.systemOverlayStyle;
      expect(
        style,
        isNotNull,
        reason: 'the app bar must state its overlay style',
      );
      final expectDarkIcons = surface.computeLuminance() > 0.5;
      expect(
        style!.statusBarIconBrightness,
        expectDarkIcons ? Brightness.dark : Brightness.light,
        reason: 'icons must contrast with the surface they sit on',
      );
      expect(style.statusBarColor, surface);
      expect(style.systemNavigationBarColor, surface);
      expect(
        style.systemNavigationBarIconBrightness,
        expectDarkIcons ? Brightness.dark : Brightness.light,
      );
      // iOS reports the bar's own brightness, which is the opposite of the icons.
      expect(
        style.statusBarBrightness,
        expectDarkIcons ? Brightness.light : Brightness.dark,
      );
    }
  });

  test(
    'a cream or white surface gets dark icons, a dark one gets light icons',
    () {
      final onCream = overlayStyleFor(const Color(0xFFF8F1E4));
      expect(onCream.statusBarIconBrightness, Brightness.dark);
      final onNight = overlayStyleFor(const Color(0xFF101418));
      expect(onNight.statusBarIconBrightness, Brightness.light);
    },
  );
}
