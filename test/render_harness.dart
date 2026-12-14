import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Loads every font the app draws with, from files in this repository.
///
/// Nothing here may be read from outside the repo. An earlier version loaded
/// MaterialIcons out of the Flutter SDK's own cache: green on a machine that had
/// the SDK, and a missing-file failure on a runner that did not, before a single
/// screen was pumped. A local green proves nothing about a file the repo does
/// not carry.
Future<void> loadAppFonts() async {
  for (final (family, path) in [
    ('Almarai', 'assets/fonts/Almarai-Regular.ttf'),
    ('Almarai', 'assets/fonts/Almarai-Bold.ttf'),
    ('Almarai', 'assets/fonts/Almarai-ExtraBold.ttf'),
    ('NotoLatin', 'assets/fonts/NotoSans-Regular.ttf'),
    ('NotoLatin', 'assets/fonts/NotoSans-Bold.ttf'),
    ('MaterialIcons', 'assets/fonts/MaterialIcons-Regular.otf'),
  ]) {
    final file = File(path);
    if (!file.existsSync()) {
      fail(
        '$path is missing. A render now would show empty squares, and a test '
        'may only load fonts that are in the repository.',
      );
    }
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

/// Fails when icons render as the font's .notdef box, which is what an
/// unloaded icon font produces: every icon becomes the same hollow square.
Future<void> expectIconsDrawn(WidgetTester t, List<IconData> icons) async {
  final masks = <String>{};
  for (final icon in icons) {
    final key = ValueKey('icon-probe-${icon.codePoint}');
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xFFFFFFFF),
              padding: const EdgeInsets.all(8),
              child: Icon(icon, size: 64, color: const Color(0xFF000000)),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final image = await t.runAsync(() async {
      final render = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
      return render.toImage(pixelRatio: 1);
    });
    final data = await t.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    image!.dispose();
    final bytes = data!.buffer.asUint8List();
    final mask = StringBuffer();
    var ink = 0;
    for (var i = 0; i < bytes.length; i += 4) {
      final dark = bytes[i] < 128;
      if (dark) ink++;
      mask.write(dark ? '1' : '0');
    }
    final coverage = ink / (bytes.length ~/ 4);
    expect(
      coverage,
      greaterThan(0.02),
      reason: 'Icon ${icon.codePoint} drew almost nothing.',
    );
    expect(
      coverage,
      lessThan(0.9),
      reason: 'Icon ${icon.codePoint} covered the whole box.',
    );
    masks.add(mask.toString());
  }
  expect(
    masks.length,
    icons.length,
    reason: 'Two icons rendered identically: the icon font is not resolving.',
  );
}
