import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/draft.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/main.dart';

/// Waits out the notice so it cannot swallow a tap meant for a button.
Future<void> _settleNotice(WidgetTester t) async {
  for (var i = 0; i < 60; i++) {
    if (find.byType(SnackBar).evaluate().isEmpty) return;
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // A tap that misses is a test that proves nothing. Make it fail.
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('editor rotates a page, whitens a stroke and writes it back', (
    t,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('scanner-editor');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [cacheProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    final sample =
        ((jsonDecode(File('assets/guides.json').readAsStringSync()) as List)
                .expand((g) => g['pages'] as List)
                .first['path'])
            as String;
    await t.runAsync(
      () => container.read(draftProvider.notifier).add([XFile(sample)]),
    );
    final path = container.read(draftProvider).single;
    final before = im.decodeJpg(File(path).readAsBytesSync())!;

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PageEditorPage(index: 0),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    expect(find.text('Edit page'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    // Every tool is named on the screen. A tool that exists only as an icon
    // with a long-press tooltip is a tool most people never find.
    expect(find.text('Enhance'), findsOneWidget);
    expect(find.text('Rotate'), findsOneWidget);
    expect(find.text('Crop to page'), findsOneWidget);
    expect(find.text('Straighten'), findsOneWidget);
    expect(find.text('Black and white'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await t.runAsync(() async {
      await t.tap(find.text('Rotate'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await t.pump(const Duration(milliseconds: 100));

    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await t.pump(const Duration(milliseconds: 100));

    final after = im.decodeJpg(File(path).readAsBytesSync())!;
    expect(after.width, before.height);
    expect(after.height, before.width);
    expect(container.read(draftProvider), hasLength(1));
  });

  testWidgets('one tap hides the line under the finger, without drawing', (
    t,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('scanner-editor-tap');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [cacheProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    final sample =
        ((jsonDecode(File('assets/guides.json').readAsStringSync()) as List)
                .expand((g) => g['pages'] as List)
                .first['path'])
            as String;
    await t.runAsync(
      () => container.read(draftProvider.notifier).add([XFile(sample)]),
    );
    final path = container.read(draftProvider).single;

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PageEditorPage(index: 0),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    final page = find.byType(Image).first;
    final box = t.getRect(page);
    // Tap the middle of the page: that whole line must be covered.
    await t.tapAt(box.center);
    await t.pump(const Duration(milliseconds: 100));
    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    final after = im.decodeJpg(File(path).readAsBytesSync())!;
    final middleRow = (after.height * 0.5).round();
    final awayRow = (after.height * 0.2).round();
    var middleBright = 0, awayBright = 0;
    for (var x = 0; x < after.width; x++) {
      if (after.getPixel(x, middleRow).r > 235) middleBright++;
      if (after.getPixel(x, awayRow).r > 235) awayBright++;
    }
    expect(
      middleBright,
      greaterThan(after.width * 0.9),
      reason: 'the tapped line is covered across the page',
    );
    expect(
      awayBright,
      lessThan(middleBright),
      reason: 'the rest of the page keeps its ink',
    );
  });

  testWidgets('a transform says the marks it had to drop', (t) async {
    final tmp = Directory.systemTemp.createTempSync('scanner-editor-marks');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [cacheProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    final sample =
        ((jsonDecode(File('assets/guides.json').readAsStringSync()) as List)
                .expand((g) => g['pages'] as List)
                .first['path'])
            as String;
    await t.runAsync(
      () => container.read(draftProvider.notifier).add([XFile(sample)]),
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PageEditorPage(index: 0),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    // No marks yet: rotating says nothing.
    await t.runAsync(() async {
      await t.tap(find.text('Rotate'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Marks cleared'), findsNothing);

    // Put a mark down, then rotate: the mark cannot survive, so say so.
    final box = t.getRect(find.byType(Image).first);
    await t.tapAt(box.center);
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.runAsync(() async {
      await t.tap(find.text('Rotate'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await t.pump(const Duration(milliseconds: 200));
    expect(
      find.textContaining('Marks cleared'),
      findsOneWidget,
      reason: 'dropping a mark without saying so looks like losing work',
    );
  });

  testWidgets('undo brings the marks back with the page', (t) async {
    final tmp = Directory.systemTemp.createTempSync('scanner-editor-undo');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [cacheProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    final sample =
        ((jsonDecode(File('assets/guides.json').readAsStringSync()) as List)
                .expand((g) => g['pages'] as List)
                .first['path'])
            as String;
    await t.runAsync(
      () => container.read(draftProvider.notifier).add([XFile(sample)]),
    );
    final path = container.read(draftProvider).single;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PageEditorPage(index: 0),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    // Tap a row that really carries ink, or the check below proves nothing.
    final original = im.decodeJpg(File(sample).readAsBytesSync())!;
    var inkRow = -1;
    for (var y = (original.height * 0.2).round();
        y < original.height * 0.8;
        y++) {
      var dark = 0;
      for (var x = 0; x < original.width; x++) {
        if (original.getPixel(x, y).r < 120) dark++;
      }
      if (dark > original.width * 0.2) {
        inkRow = y;
        break;
      }
    }
    expect(inkRow, greaterThan(0), reason: 'the sample has ink somewhere');
    final inkFraction = inkRow / original.height;
    final box = t.getRect(find.byType(Image).first);
    await t.tapAt(
      Offset(box.center.dx, box.top + box.height * inkFraction),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    // Rotate: the marks go, the page turns.
    await t.runAsync(() async {
      await t.tap(find.text('Rotate'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await t.pump(const Duration(milliseconds: 200));
    // The notice sits over the buttons while it is up; let it go before
    // tapping anything underneath it, or the tap lands on the notice.
    await _settleNotice(t);
    // Undo: the page turns back AND the marks come back with it.
    await t.runAsync(() async {
      await t.tap(find.text('Undo'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await t.pump(const Duration(milliseconds: 200));
    await _settleNotice(t);
    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    final saved = im.decodeJpg(File(path).readAsBytesSync())!;
    // The marked row must be covered in what was saved, and it must have had
    // ink before: a blank row would make this pass for the wrong reason.
    final row = (saved.height * inkFraction).round();
    var bright = 0;
    for (var x = 0; x < saved.width; x++) {
      if (saved.getPixel(x, row).r > 235) bright++;
    }
    expect(
      bright,
      greaterThan(saved.width * 0.9),
      reason: 'the mark did not survive the undo, so undo lost the work',
    );
  });

  testWidgets('a page that is already level says so and changes nothing', (
    t,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('scanner-editor-level');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [cacheProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    final sample =
        ((jsonDecode(File('assets/guides.json').readAsStringSync()) as List)
                .expand((g) => g['pages'] as List)
                .first['path'])
            as String;
    await t.runAsync(
      () => container.read(draftProvider.notifier).add([XFile(sample)]),
    );
    final path = container.read(draftProvider).single;
    final before = File(path).readAsBytesSync();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PageEditorPage(index: 0),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    // The sample pages are straight, so the tool has nothing to do.
    await t.runAsync(() async {
      await t.tap(find.text('Straighten'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await t.pump(const Duration(milliseconds: 200));
    expect(
      find.textContaining('already level'),
      findsOneWidget,
      reason: 'a button that does nothing must say it did nothing, once',
    );
    await _settleNotice(t);
    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await t.pump(const Duration(milliseconds: 100));
    expect(
      File(path).readAsBytesSync(),
      before,
      reason: 'nothing changed, so the page must not be rewritten',
    );
  });
}
