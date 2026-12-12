import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Loads every font the app draws with. MaterialIcons is required: a render
/// without it shows empty squares, which must fail loudly instead of shipping.
Future<void> loadAppFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = root == null
      ? null
      : File(
          '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
  if (icons == null || !icons.existsSync()) {
    fail(
      'MaterialIcons is missing (FLUTTER_ROOT=$root). A screenshot rendered '
      'now would show empty squares.',
    );
  }
  for (final (family, file) in [
    ('Almarai', File('assets/fonts/Almarai-Regular.ttf')),
    ('Almarai', File('assets/fonts/Almarai-Bold.ttf')),
    ('Almarai', File('assets/fonts/Almarai-ExtraBold.ttf')),
    ('NotoLatin', File('assets/fonts/NotoSans-Regular.ttf')),
    ('NotoLatin', File('assets/fonts/NotoSans-Bold.ttf')),
    ('MaterialIcons', icons),
  ]) {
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
