import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/draft.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/upgrade/pro_store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'render_harness.dart';

const boundary = ValueKey('capture');
Future<void> shot(WidgetTester t, String name) async {
  if (!const bool.fromEnvironment('VISUAL_QA')) return;
  final render = t.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
  final image = await render.toImage(pixelRatio: 1.55);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('/downloads/$name').writeAsBytesSync(png!.buffer.asUint8List());
  image.dispose();
}

Future<void> until(WidgetTester t, Finder finder) async {
  for (var i = 0; i < 180; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 35)),
    );
    await t.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) {
      await t.pumpAndSettle();
      return;
    }
  }
  fail('Did not reach $finder');
}

void main() {
  // The walk covers the whole app, which is what a buyer sees.
  ProStore.instance.debugSetPro(true);
  // A tap that misses is a test that proves nothing.
  WidgetController.hitTestWarningShouldBeFatal = true;
  setUpAll(loadAppFonts);

  testWidgets(
    'real Arabic sample flow: reorder, cap, PDF preview, confirm and clear draft',
    (t) async {
      final tmp = Directory.systemTemp.createTempSync('scanner-flow');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.binding.platformDispatcher.localeTestValue = const Locale('ar');
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.binding.platformDispatcher.clearLocaleTestValue);
      final container = ProviderContainer(
        overrides: [cacheProvider.overrideWithValue(() async => tmp)],
      );
      addTearDown(container.dispose);
      t.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const RepaintBoundary(key: boundary, child: ScannerApp()),
        ),
      );
      await t.pumpAndSettle();
      final privacyLine = find.text('على جهازك فقط. لا رفع للملفات ولا حساب.');
      expect(privacyLine, findsOneWidget);
      expect(Directionality.of(t.element(privacyLine)), TextDirection.rtl);
      expect(
        Theme.of(t.element(find.byType(Scaffold).first))
            .textTheme
            .headlineMedium
            ?.fontFamily,
        'Almarai',
      );
      expect(find.text('أدلة تجهيز الأوراق ونماذج للتجربة'), findsNothing);
      expect(find.text('اختيار الصور'), findsNothing);
      // The home has one primary card; the library is a secondary control.
      // Counting every InkWell would make this pass or fail on how a button is
      // built rather than on what the screen offers.
      expect(
        find.ancestor(
          of: find.text('ابدأ إنشاء الملف'),
          matching: find.byType(InkWell),
        ),
        findsOneWidget,
      );
      await t.runAsync(() => shot(t, 'scanner-home-ar.png'));
      await t.tap(find.text('ابدأ إنشاء الملف'));
      await t.pumpAndSettle();
      await t.tap(find.text('أدلة تجهيز الأوراق ونماذج للتجربة'));
      final guide = find.text('السعودية · تجديد الإقامة');
      await until(t, guide);
      // A list that scrolls has to be walked to its end: a guide below the fold
      // is never built, so finding the first one proves nothing about the rest.
      final lastGuide = find.text('ملف استلام أو تسليم المسكن');
      await t.scrollUntilVisible(
        lastGuide,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(lastGuide, findsOneWidget);
      await t.scrollUntilVisible(
        guide,
        -240,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(guide);
      await t.pumpAndSettle();
      final trySample = find.text('جرّب هذه الصفحات التوضيحية');
      await t.runAsync(() async {
        await t.tap(trySample);
      });
      await until(t, find.text('رتّب الصفحات'));
      final order = [...container.read(draftProvider)];
      expect(order, hasLength(3));
      await t.tap(find.byTooltip('نقل لأسفل').first);
      await t.pumpAndSettle();
      expect(container.read(draftProvider), [order[1], order[0], order[2]]);
      await t.tap(find.byTooltip('خيارات الصفحة').first);
      await t.pumpAndSettle();
      await t.tap(find.text('تعديل').last);
      for (var i = 0; i < 60; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
        if (find.text('تدوير').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      expect(find.text('تدوير'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.runAsync(() async {
        await t.tap(find.text('تدوير'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      for (var i = 0; i < 40; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
        final done = find.ancestor(
          of: find.text('تم'),
          matching: find.byType(FilledButton),
        );
        if (done.evaluate().isNotEmpty &&
            t.widget<FilledButton>(done).onPressed != null) {
          break;
        }
      }
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() => shot(t, 'scanner-editor-ar.png'));
      await t.runAsync(() async {
        await t.tap(find.text('تم'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      // Coming back from the editor is an encode on an isolate, then a pop.
      // A fixed 1.2s of pumping was enough here and not on the runner.
      await until(t, find.text('رتّب الصفحات'));
      expect(find.text('رتّب الصفحات'), findsOneWidget);
      expect(container.read(draftProvider), hasLength(3));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await t.pumpAndSettle();
      await t.runAsync(() => shot(t, 'scanner-order-ar.png'));

      // The red clear control must stand on its own rather than read as the
      // last line of the hint above it: its gap is twice the hint's own gap
      // from the list. Measured, because "it looked fine" is how it read wrong.
      final hintRect = t.getRect(find.byKey(const Key('pages-hint')));
      final clearRect = t.getRect(find.byKey(const Key('pages-clear-draft')));
      final gapAbove =
          hintRect.top - t.getRect(find.byType(ListTile).last).bottom;
      final gapBelow = clearRect.top - hintRect.bottom;
      expect(
        gapBelow,
        greaterThanOrEqualTo(2 * gapAbove),
        reason:
            'the destructive control needs twice the hint gap to read as a '
            'control and not as the hint last line; measured $gapBelow against '
            '$gapAbove',
      );
      expect(
        gapBelow,
        greaterThanOrEqualTo(12),
        reason: 'a gap under 12 logical pixels still reads as one block',
      );
      // A short page must not leave a dead band between its content and the
      // action bar: the bar follows the content instead of sinking to the
      // bottom of the screen.
      final barGap = t.getRect(find.text('إضافة صفحات')).top - clearRect.bottom;
      expect(
        barGap,
        lessThan(60),
        reason:
            'the action bar must sit under the content, and the gap '
            'measured $barGap',
      );

      // The page row looks tappable, so it must do something: show the page at
      // full size, where the small print can actually be judged.
      await t.tap(find.text('الصفحة 2'));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('إغلاق'), findsOneWidget);
      // The dismiss control belongs on the same side as the reader's back
      // arrow: the leading edge, which is the right in Arabic.
      expect(
        t.getRect(find.byTooltip('إغلاق')).center.dx,
        greaterThan(t.view.physicalSize.width / t.view.devicePixelRatio / 2),
      );
      // Let the full page decode, or the frame shows an empty screen and
      // proves nothing.
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
      // The page opens whole. Telling someone to drag a page that already
      // fits would be a lie, so the note stays away until they zoom in.
      final panNote = find.text('اسحب لرؤية بقية الصفحة.');
      expect(panNote, findsNothing);
      await t.runAsync(() => shot(t, 'scanner-page-viewer-ar.png'));

      final centre = t.getCenter(find.byType(InteractiveViewer));
      final a = await t.startGesture(centre - const Offset(40, 0));
      final b = await t.startGesture(centre + const Offset(40, 0));
      await a.moveBy(const Offset(-140, 0));
      await b.moveBy(const Offset(140, 0));
      await t.pump();
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      expect(
        panNote,
        findsOneWidget,
        reason: 'once the page is bigger than the screen, say the rest is a drag away',
      );
      // The note must sit on a surface of its own: over a dark photograph of
      // a receipt, text printed on the page itself would vanish.
      final strip = t.widget<Container>(
        find.ancestor(of: panNote, matching: find.byType(Container)).first,
      );
      expect(strip.color, isNotNull, reason: 'the note needs a surface');
      expect(
        strip.color!.a,
        1.0,
        reason: 'a see-through strip lets the page through',
      );
      await t.runAsync(() => shot(t, 'scanner-page-viewer-zoomed-ar.png'));
      await t.tap(find.byTooltip('إغلاق'));
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      // Read-only thumbnail strip on the home screen should reflect the real draft.
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('عدد الصفحات: 3'), findsOneWidget);
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      await t.runAsync(() => shot(t, 'scanner-home-draft-ar.png'));
      await t.tap(find.text('ابدأ إنشاء الملف'));
      await t.pumpAndSettle();
      await t.tap(find.text('رتّب الصفحات'));
      await t.pumpAndSettle();

      await t.tap(find.text('التالي'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '2',
        reason: 'the cap field starts on an Arabic-Indic digit',
      );
      // The four size chips must read 1, 2, 5, 10 in the direction the language
      // reads, however many fit on a row. A picture caught this being doubted;
      // only a test keeps it. Checked at a narrow width, where they wrap, and at
      // the phone's own width, where three fit on the first row.
      Future<void> expectReadingOrder() async {
        final chips = [
          for (final label in [
            '1 ميغابايت',
            '2 ميغابايت',
            '5 ميغابايت',
            '10 ميغابايت',
          ])
            t.getRect(find.text(label)),
        ];
        for (var i = 0; i < chips.length - 1; i++) {
          final a = chips[i];
          final b = chips[i + 1];
          if ((a.center.dy - b.center.dy).abs() < 6) {
            expect(
              a.center.dx,
              greaterThan(b.center.dx),
              reason:
                  'in Arabic the next chip sits to the left of the previous',
            );
          } else {
            expect(
              b.center.dy,
              greaterThan(a.center.dy),
              reason: 'a wrapped chip belongs on a later row',
            );
          }
        }
      }

      await expectReadingOrder();
      await t.binding.setSurfaceSize(const Size(411, 891));
      await t.pumpAndSettle();
      await expectReadingOrder();
      await t.binding.setSurfaceSize(null);
      await t.pumpAndSettle();
      await t.runAsync(() => shot(t, 'scanner-cap-ar.png'));
      await t.enterText(find.byType(TextField), '0.01');
      await t.tap(find.text('إنشاء معاينة'));
      await t.pumpAndSettle();
      // Built from the constants, not spelled out here: the sentence has to
      // carry whatever PdfSettings says the range is.
      expect(
        find.textContaining('من \u20660.1\u2069 إلى \u206625\u2069 ميغابايت'),
        findsOneWidget,
      );
      await t.enterText(find.byType(TextField), '٠٫٨');
      await t.runAsync(() async {
        await t.tap(find.text('إنشاء معاينة'));
      });
      await until(t, find.text('راجع النتيجة'));
      final preview = t.widget<PreviewPage>(find.byType(PreviewPage));
      expect(preview.value.result.bytes.length, lessThanOrEqualTo(800000));
      expect(preview.value.result.pages, hasLength(3));
      final export = find.text('حفظ أو مشاركة');
      expect(
        t
            .widget<FilledButton>(
              find.ancestor(of: export, matching: find.byType(FilledButton)),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.byType(CheckboxListTile));
      await t.pumpAndSettle();
      await t.runAsync(() => shot(t, 'scanner-preview-ar.png'));
      await t.tap(export);
      await t.pumpAndSettle();
      await t.runAsync(() => shot(t, 'scanner-export-ar.png'));
      expect(find.text('حفظ ملف بي دي إف'), findsOneWidget);
      expect(find.text('مشاركة ملف بي دي إف'), findsOneWidget);
      const dialog = MethodChannel('flutter_file_dialog');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(dialog, (call) async {
        expect(call.method, 'saveFile');
        return '/test/saved.pdf';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(dialog, null));
      final pro = find.text('اكتشف المزايا الكاملة');
      expect(pro, findsNothing);
      await t.runAsync(() async {
        await t.tap(find.text('حفظ ملف بي دي إف'));
      });
      await until(t, find.text('حُفظ ملف بي دي إف.'));
      expect(pro, findsNothing);
      expect(find.text('حفظ ملف بي دي إف'), findsOneWidget);
      await t.tap(find.text('إنشاء ملف آخر'));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(find.text('مسح الصفحات'));
      });
      await until(t, privacyLine);
      expect(container.read(draftProvider), isEmpty);
      expect(tmp.listSync(), isEmpty);
      expect(t.takeException(), isNull);
    },
  );
}
