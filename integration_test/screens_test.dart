import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_pdf_scan/draft.dart';
import 'package:photo_pdf_scan/library.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/ui_shared.dart';
import 'package:photo_pdf_scan/pdf_engine.dart';
import 'package:photo_pdf_scan/upgrade/pro_store.dart';

import 'wait.dart';

/// Runs on a real Android emulator and captures what the app actually draws.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // convertFlutterSurfaceToImage keeps the previous frame on the surface until
  // the next one is painted, so a shot taken straight after pumpAndSettle shows
  // the screen we just left. Pump again before every grab.
  Future<void> capture(WidgetTester t, String name) async {
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await binding.takeScreenshot(name);
  }

  testWidgets('walk the scan flow and capture the real screens', (t) async {
    await binding.convertFlutterSurfaceToImage();
    t.binding.platformDispatcher.localeTestValue = const Locale('ar');
    addTearDown(t.binding.platformDispatcher.clearLocaleTestValue);

    // The app gates the guides behind the paid tier now, so a walk that starts
    // without Pro lands on the paywall and never reaches a guide page. This walk
    // photographs the path a paying user walks: every guide open, no paywall in
    // any frame. The free path is a different walk, not a footnote to this one.
    ProStore.instance.debugSetPro(true);
    addTearDown(ProStore.instance.debugReset);
    await t.pumpWidget(const ProviderScope(child: ScannerApp()));
    await t.pumpAndSettle();
    await capture(t, 'scanner-home-ar');

    await t.tap(find.text('ابدأ إنشاء الملف'));
    await until(t, find.text('أدلة تجهيز الأوراق ونماذج للتجربة'));
    await capture(t, 'scanner-source-ar');

    await t.tap(find.text('أدلة تجهيز الأوراق ونماذج للتجربة'));
    await t.pumpAndSettle();
    await t.tap(find.text('السعودية · تجديد الإقامة'));
    await t.pumpAndSettle();
    await capture(t, 'scanner-guide-ar');

    // The sample pages are written to the device before the order screen can
    // show them, so this crosses a platform channel: wait for the screen.
    await t.tap(find.text('جرّب هذه الصفحات التوضيحية'));
    await until(t, find.byType(OrderPage), timeout: const Duration(seconds: 40));
    await capture(t, 'scanner-pages-ar');

    // Make one page look different from the others, then move it. Three
    // identical thumbnails would let a broken reorder produce a frame that is
    // indistinguishable from a working one; a rotated page cannot.
    final orderBefore = List<String>.of(
      ProviderScope.containerOf(
        t.element(find.byType(OrderPage)),
      ).read(draftProvider),
    );
    expect(orderBefore, hasLength(3));
    await t.tap(find.byIcon(Icons.more_vert).first);
    await t.pumpAndSettle();
    await t.tap(find.text('تعديل'));
    await t.pumpAndSettle(const Duration(seconds: 2));
    await capture(t, 'scanner-editor-ar');
    // The tools now carry their names, and the one that improves the picture
    // is the point of a scanner. Prove it is on the screen and does something.
    expect(find.text('تحسين'), findsOneWidget);
    expect(find.text('تدوير'), findsOneWidget);
    expect(find.text('تراجع'), findsOneWidget);
    await t.tap(find.text('تحسين'));
    await t.pumpAndSettle(const Duration(seconds: 4));
    await capture(t, 'scanner-editor-enhanced-ar');

    // A tap on the page hides the whole line under the finger: the drawing
    // tool's replacement for redacting a line, with no drawing at all.
    await t.tapAt(t.getCenter(find.byType(Image).first));
    await t.pumpAndSettle();
    await capture(t, 'scanner-editor-hidden-line-ar');

    await t.tap(find.text('قصّ إلى الصفحة'));
    await t.pumpAndSettle(const Duration(seconds: 4));
    await capture(t, 'scanner-editor-cropped-ar');
    await t.tap(find.text('تدوير'));
    await t.pumpAndSettle(const Duration(seconds: 2));
    await t.tap(find.text('تم'));
    await t.pumpAndSettle(const Duration(seconds: 3));
    await capture(t, 'scanner-pages-rotated-ar');

    await t.tap(find.byIcon(Icons.arrow_downward).first);
    await t.pumpAndSettle(const Duration(seconds: 1));
    final orderAfter = List<String>.of(
      ProviderScope.containerOf(
        t.element(find.byType(OrderPage)),
      ).read(draftProvider),
    );
    expect(
      orderAfter,
      [orderBefore[1], orderBefore[0], orderBefore[2]],
      reason: 'moving page one down must swap the first two pages',
    );
    await capture(t, 'scanner-pages-reordered-ar');

    // The page row looks tappable, so it opens the page at full size.
    // Page three, not two: page two is the rotated one, and a sideways frame
    // cannot show whether the viewer fits an ordinary page.
    await t.tap(find.text('الصفحة 3'));
    await t.pumpAndSettle(const Duration(seconds: 2));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await capture(t, 'scanner-page-viewer-ar');
    await t.tap(find.byTooltip('إغلاق'));
    await t.pumpAndSettle();

    await t.tap(find.text('التالي'));
    await until(t, find.byType(TextField));
    await capture(t, 'scanner-cap-ar');

    await t.enterText(find.byType(TextField), '٠٫٨');
    await t.tap(find.text('إنشاء معاينة'));
    await t.pumpAndSettle(const Duration(seconds: 20));
    await capture(t, 'scanner-preview-ar');
    final shown = t.widget<PreviewPage>(find.byType(PreviewPage));
    debugPrint(
      'PREVIEW bytes=${shown.value.result.bytes.length} '
      'cap=${shown.value.cap} mb=${shown.value.result.bytes.length / PdfSettings.mbBytes}',
    );
    expect(
      shown.value.result.bytes.length,
      lessThanOrEqualTo((shown.value.cap * 1000 * 1000).round()),
      reason:
          'preview is ${shown.value.result.bytes.length} bytes for a '
          '${shown.value.cap} MB cap',
    );

    await t.tap(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ أو مشاركة'));
    await t.pumpAndSettle();
    await capture(t, 'scanner-export-ar');

    // The export is what fills the library, so keep this file the way an export
    // does and then photograph the list: a frame of the empty state would prove
    // nothing about the rows.
    final exportContext = t.element(find.byType(ExportPage));
    final container = ProviderScope.containerOf(exportContext);
    final name = pdfFileName(
      DateTime.now(),
      shown.value.result.pages.length,
    );
    final cached = await container
        .read(draftProvider.notifier)
        .cacheExport(name, shown.value.result.bytes);
    await container
        .read(libraryProvider.notifier)
        .keep(
          source: File(cached),
          name: name,
          pages: shown.value.result.pages.length,
          bytes: shown.value.result.bytes.length,
        );
    GoRouter.of(exportContext).go('/library');
    await t.pumpAndSettle(const Duration(seconds: 2));
    expect(find.byType(LibraryPage), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    await capture(t, 'scanner-library-ar');

    // The search box only exists once there is something to search, which is
    // more than two documents: a person with one file does not need a box above
    // it. Two more copies are kept so the box appears, then one name fragment
    // narrows the list to a single row and the frame shows that it did.
    for (final extra in ['إقامة-2025.pdf', 'عقد-إيجار.pdf']) {
      await container
          .read(libraryProvider.notifier)
          .keep(
            source: File(cached),
            name: extra,
            pages: shown.value.result.pages.length,
            bytes: shown.value.result.bytes.length,
          );
    }
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await t.enterText(find.byType(TextField), 'عقد');
    await t.pumpAndSettle();
    expect(find.text('عقد-إيجار.pdf'), findsOneWidget);
    expect(find.text(name), findsNothing);
    await capture(t, 'scanner-library-search-ar');

    // Opening a kept document rasterises the page through pdfx. This is the one
    // frame that proves the native path works on a device; a widget test can
    // only prove the logic around it.
    // Opening a saved file rasterises it natively, which is the slowest step in
    // the app: wait for the viewer rather than for a settle.
    await t.tap(find.byIcon(Icons.picture_as_pdf_outlined).first);
    await until(t, find.byType(DocumentViewPage), timeout: const Duration(seconds: 60));
    expect(find.byType(DocumentViewPage), findsOneWidget);
    // The counter is written once pdfx has opened the file and reported its
    // pages, which is a platform call, so the frame that shows the viewer is
    // not the frame that shows the counter. Settling proves nothing here: the
    // walk has to wait for the text it asserts on.
    await until(t, find.textContaining('من 3'));
    await capture(t, 'scanner-document-viewer-ar');

    // The counter is the way to a page you are not next to. A widget test holds
    // the logic of that; only a device frame holds the gesture, so the walk taps
    // the counter, photographs the picker, picks the second page and waits for
    // the counter to say so.
    final viewerContext = t.element(find.byType(DocumentViewPage));
    final l = AppLocalizations.of(viewerContext)!;
    final firstPage = l.pageOf(viewerContext.num(1), viewerContext.num(3));
    final secondPage = l.pageOf(viewerContext.num(2), viewerContext.num(3));
    await t.tap(find.text(firstPage));
    await until(t, find.text(l.jumpToPage));
    await capture(t, 'scanner-page-picker-ar');
    await t.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text(secondPage),
      ),
    );
    await until(t, find.text(secondPage));
    await capture(t, 'scanner-page-two-ar');
  });
}
