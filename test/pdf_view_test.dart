import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as im;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/library.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/pdf_view.dart';

/// A rasteriser that counts what it was asked for. The real one is a native
/// plugin, so the viewer's own logic is what these tests hold: which page is
/// shown, which pages are kept, and what happens when a page will not render.
class FakeSource implements PdfPageSource {
  FakeSource(this.count, {this.failOn = const {}});
  final int count;
  final Set<int> failOn;
  final rendered = <int>[];

  /// A real one-pixel PNG: the viewer decodes what it is given, so a fake that
  /// returns made-up bytes tests the error path by accident.
  static final Uint8List _png = Uint8List.fromList(
    im.encodePng(im.Image(width: 2, height: 2)),
  );

  @override
  Future<int> pageCount(File file) async => count;

  @override
  Future<Uint8List> renderPage(File file, int page) async {
    rendered.add(page);
    if (failOn.contains(page)) throw StateError('page $page');
    return _png;
  }
}

void main() {
  // The fake source never opens the file, but the reader is handed a real path
  // inside a temp folder: a fixed absolute path in a test is exactly what the
  // guard in absolute_path_test exists to stop.
  late Directory tmp;
  late File sample;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pdf-view');
    sample = File('${tmp.path}/doc.pdf')..writeAsBytesSync([1]);
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  });

  test('the adapter asks pdfx for a one-based page', () {
    // The first device run showed the viewer with a page count and no page:
    // pdfx numbers pages from one and the adapter passed zero.
    expect(pdfxPageNumber(0), 1);
    expect(pdfxPageNumber(2), 3);
  });

  test('only the page on screen and its neighbours are kept', () async {
    final source = FakeSource(10);
    final reader = PdfReaderState(
      source: source,
      file: sample,
    );
    await reader.load();
    await reader.show(0);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(reader.cache.holds(0), isTrue);
    expect(reader.cache.holds(1), isTrue);
    expect(reader.cache.holds(2), isFalse);

    await reader.show(5);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    // The far pages are gone: a twenty-page document must not hold twenty
    // bitmaps.
    expect(reader.cache.holds(0), isFalse);
    expect(reader.cache.holds(1), isFalse);
    expect(reader.cache.holds(4), isTrue);
    expect(reader.cache.holds(5), isTrue);
    expect(reader.cache.holds(6), isTrue);
    expect(reader.cache.pages.length, lessThanOrEqualTo(3));
  });

  test('a page already rendered is not rendered again', () async {
    final source = FakeSource(5);
    final reader = PdfReaderState(source: source, file: sample);
    await reader.load();
    await reader.show(2);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final first = source.rendered.length;
    await reader.show(2);
    expect(source.rendered.length, first, reason: 'the cache was ignored');
  });

  test('a page number past the end lands on the last page', () async {
    final source = FakeSource(3);
    final reader = PdfReaderState(source: source, file: sample);
    await reader.load();
    await reader.show(99);
    expect(reader.page, 2);
  });

  testWidgets('the viewer shows a page, counts them, and turns', (t) async {
    final tmp = Directory.systemTemp.createTempSync('viewer');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final file = File('${tmp.path}/doc.pdf')..writeAsBytesSync([1, 2, 3]);
    final doc = SavedDocument(
      id: '1',
      name: 'إقامة.pdf',
      path: file.path,
      pages: 3,
      bytes: 3,
      savedAt: DateTime.now(),
    );
    final source = FakeSource(3);
    await t.pumpWidget(
      ProviderScope(
        overrides: [pdfSourceProvider.overrideWithValue(source)],
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DocumentViewPage(doc: doc),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.byType(Image).evaluate().isNotEmpty) break;
    }
    expect(find.text('إقامة.pdf'), findsOneWidget);
    // The counter is in Arabic digits and names the page it is showing.
    expect(find.text('الصفحة ١ من ٣'), findsOneWidget);
    await t.tap(find.byTooltip('التالي'));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.text('الصفحة ٢ من ٣').evaluate().isNotEmpty) break;
    }
    expect(find.text('الصفحة ٢ من ٣'), findsOneWidget);
  });

  testWidgets('a page that will not render says so instead of showing blank', (
    t,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('viewer-fail');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final file = File('${tmp.path}/doc.pdf')..writeAsBytesSync([1]);
    final doc = SavedDocument(
      id: '1',
      name: 'bad.pdf',
      path: file.path,
      pages: 1,
      bytes: 1,
      savedAt: DateTime.now(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          pdfSourceProvider.overrideWithValue(FakeSource(1, failOn: {0})),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DocumentViewPage(doc: doc),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.textContaining('تعذر').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('تعذر'), findsOneWidget);
  });

  testWidgets('a long document can be crossed in one tap, from the counter', (
    t,
  ) async {
    // Twelve pages used to be twelve taps on the next arrow. The counter is
    // the control that reaches a page you are not next to, and the list marks
    // the page you are on so it is not a guess.
    final tmp = Directory.systemTemp.createTempSync('viewer-jump');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final file = File('${tmp.path}/doc.pdf')..writeAsBytesSync([1, 2, 3]);
    final doc = SavedDocument(
      id: '1',
      name: 'عقد.pdf',
      path: file.path,
      pages: 12,
      bytes: 3,
      savedAt: DateTime.now(),
    );
    final source = FakeSource(12);
    await t.pumpWidget(
      ProviderScope(
        overrides: [pdfSourceProvider.overrideWithValue(source)],
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DocumentViewPage(doc: doc),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.text('الصفحة ١ من ١٢').evaluate().isNotEmpty) break;
    }
    await t.tap(find.text('الصفحة ١ من ١٢'));
    await t.pumpAndSettle();
    expect(find.text('انتقل إلى صفحة'), findsOneWidget);
    // The page you are on is the selected row.
    final selected = t
        .widgetList<ListTile>(find.byType(ListTile))
        .where((tile) => tile.selected)
        .length;
    expect(selected, 1);
    // The list scrolls: page seven is below the fold in a dialog, and a row
    // that is not built cannot be tapped. The tile is named inside the dialog,
    // because the counter behind it can carry the same words.
    final tile = find.descendant(
      of: find.byType(SimpleDialog),
      matching: find.text('الصفحة ٧ من ١٢'),
    );
    await t.scrollUntilVisible(
      tile,
      90,
      scrollable: find.byType(Scrollable).last,
      maxScrolls: 30,
    );
    await t.pumpAndSettle();
    await t.tap(tile);
    // Closing a dialog and rasterising a page are both async, so the loop waits
    // for the page to be asked for rather than assuming the next frame.
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (source.rendered.contains(6) &&
          find.byType(SimpleDialog).evaluate().isEmpty) {
        break;
      }
    }
    await t.pumpAndSettle();
    // The picker closes and the seventh page is the one on screen.
    expect(find.byType(SimpleDialog), findsNothing);
    expect(source.rendered, contains(6));
  });
}
