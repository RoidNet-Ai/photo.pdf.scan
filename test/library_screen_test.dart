import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/library.dart';
import 'package:photo_pdf_scan/main.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

import 'render_harness.dart';

void main() {
  // The row's line is measured here, so it has to be drawn in the font the app
  // ships: the test font puts every glyph in a box of the same width.
  setUpAll(loadAppFonts);

  late Directory tmp;
  late ProviderContainer container;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('scanner-library-screen');
    container = ProviderContainer(
      overrides: [libraryDirProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  });

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          theme: buildTheme(Brightness.light, arabic: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LibraryPage(),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
  }

  /// Real file I/O has to run inside runAsync, or the fake clock in a widget
  /// test never lets the copy finish.
  Future<SavedDocument> keep(WidgetTester t) async {
    late SavedDocument doc;
    await t.runAsync(() async {
      final source = File('${tmp.path}/source.pdf');
      await source.writeAsBytes(List<int>.filled(1234567, 4));
      doc = await container
          .read(libraryProvider.notifier)
          .keep(
            source: source,
            name: 'ملف الإقامة.pdf',
            pages: 3,
            bytes: 1234567,
          );
    });
    return doc;
  }

  testWidgets('an empty library says so instead of showing a blank list', (
    t,
  ) async {
    await open(t);
    expect(find.textContaining('لا مستندات محفوظة بعد'), findsOneWidget);
  });

  testWidgets('a kept document is a row with its pages and size in Arabic', (
    t,
  ) async {
    await keep(t);
    await open(t);
    expect(find.text('ملف الإقامة.pdf'), findsOneWidget);
    // Pages and size come from the same formatters the rest of the app uses,
    // so the row cannot drift into Latin digits.
    expect(find.textContaining('3 صفحات'), findsOneWidget);
    expect(find.textContaining('1.2'), findsOneWidget);
    // The decimal mark is the Arabic one, and the separators are bullets so no
    // dot between two numbers can be read as a decimal point.
    final meta = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .firstWhere((v) => v.contains('كيلوبايت') || v.contains('ميغابايت'));
    expect(meta.contains('.'), isFalse, reason: 'Latin full stop in "$meta"');
    expect(meta, contains('•'));
    expect(find.textContaining('لا مستندات محفوظة بعد'), findsNothing);
  });

  testWidgets('one page is صفحة واحدة, not 1 صفحة', (t) async {
    // The singular is the case nobody looks at, and Arabic does not put a
    // numeral on it.
    await t.runAsync(() async {
      final source = File('${tmp.path}/one.pdf');
      await source.writeAsBytes(List<int>.filled(400000, 2));
      await container
          .read(libraryProvider.notifier)
          .keep(
            source: source,
            name: 'صفحة-واحدة.pdf',
            pages: 1,
            bytes: 400000,
          );
    });
    await open(t);
    expect(find.textContaining('صفحة واحدة'), findsOneWidget);
    expect(find.textContaining('1 صفحة'), findsNothing);
    // A whole number of kilobytes carries no decimal, and no Latin stop.
    final meta = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .firstWhere((v) => v.contains('كيلوبايت'));
    expect(meta.contains('.'), isFalse, reason: 'Latin full stop in "$meta"');
    expect(meta.contains('.0'), isFalse, reason: 'trailing zero in "$meta"');
  });

  testWidgets('a row can be renamed, and the new name is what the list shows', (
    t,
  ) async {
    await keep(t);
    await open(t);
    await t.tap(find.byTooltip('خيارات المستند'));
    await t.pumpAndSettle();
    await t.tap(find.text('إعادة تسمية'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'عقد-الإيجار.pdf');
    await t.tap(find.widgetWithText(FilledButton, 'حفظ الاسم'));
    await t.pumpAndSettle();
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.text('عقد-الإيجار.pdf').evaluate().isNotEmpty) break;
    }
    expect(find.text('عقد-الإيجار.pdf'), findsOneWidget);
    expect(find.text('ملف الإقامة.pdf'), findsNothing);
  });

  testWidgets('an empty name is refused instead of saving a nameless file', (
    t,
  ) async {
    await keep(t);
    await open(t);
    await t.tap(find.byTooltip('خيارات المستند'));
    await t.pumpAndSettle();
    await t.tap(find.text('إعادة تسمية'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '   ');
    await t.tap(find.widgetWithText(FilledButton, 'حفظ الاسم'));
    await t.pumpAndSettle();
    expect(find.text('ملف الإقامة.pdf'), findsOneWidget);
  });

  testWidgets('deleting a row asks first, then removes the file', (t) async {
    final doc = await keep(t);
    await open(t);
    await t.tap(find.byTooltip('خيارات المستند'));
    await t.pumpAndSettle();
    await t.tap(find.text('حذف هذه النسخة').last);
    await t.pumpAndSettle();
    // The question names what is deleted and what is not.
    expect(find.textContaining('تُحذف النسخة داخل التطبيق'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'حذف هذه النسخة'));
    await t.pumpAndSettle();
    // Deleting is real file I/O, so wait for the row to go rather than assuming
    // the frame after the tap is the one after the delete.
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.text('ملف الإقامة.pdf').evaluate().isEmpty) break;
    }
    expect(find.text('ملف الإقامة.pdf'), findsNothing);
    expect(find.textContaining('لا مستندات محفوظة بعد'), findsOneWidget);
    expect(File(doc.path).existsSync(), isFalse);
  });

  testWidgets(
    'a row says when the document was made, and its line fits a phone width',
    (t) async {
      // A row you have to open to know what the document is costs a tap for
      // every document, so the line carries the date. It is one line with an
      // ellipsis, which means a line too wide for the phone cuts the date off
      // silently: nothing on screen says the row lost a fact.
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final doc = await keep(t);
      await open(t);
      const digits =
          '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669';
      String ar(int n) =>
          n.toString().split('').map((c) => digits[int.parse(c)]).join();
      final stamp =
          '${ar(doc.savedAt.day)}/${ar(doc.savedAt.month)}/'
          '${ar(doc.savedAt.year)}';
      expect(find.textContaining(stamp), findsOneWidget);
      final line = t.renderObject<RenderParagraph>(
        find.descendant(
          of: find.textContaining(stamp),
          matching: find.byType(RichText),
        ),
      );
      expect(
        line.didExceedMaxLines,
        isFalse,
        reason: 'the row cut the date off the end of its line',
      );
    },
  );

  testWidgets('the same line fits in English, where the date is Latin digits', (
    t,
  ) async {
    // The line is measured in one locale and cut in another if nobody looks:
    // "13/12/2026" is shorter than the Arabic form but the words around it are
    // longer, so the width is measured here too rather than assumed.
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    late SavedDocument doc;
    await t.runAsync(() async {
      final source = File('${tmp.path}/source.pdf');
      await source.writeAsBytes(List<int>.filled(1234567, 4));
      doc = await container
          .read(libraryProvider.notifier)
          .keep(
            source: source,
            name: 'iqama-2026.pdf',
            pages: 12,
            bytes: 3488112,
          );
    });
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          // The app's English theme takes the platform font, which a widget
          // test does not have: measuring in the test font measures boxes. The
          // app ships NotoLatin as its fallback, so that is what this line is
          // measured in.
          theme: buildTheme(Brightness.light).copyWith(
            textTheme: buildTheme(Brightness.light).textTheme
                .apply(fontFamily: 'NotoLatin'),
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LibraryPage(),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (find.text('iqama-2026.pdf').evaluate().isNotEmpty) break;
    }
    final stamp = '${doc.savedAt.day}/${doc.savedAt.month}/${doc.savedAt.year}';
    expect(find.textContaining(stamp), findsOneWidget);
    final line = t.renderObject<RenderParagraph>(
      find.descendant(
        of: find.textContaining(stamp),
        matching: find.byType(RichText),
      ),
    );
    expect(
      line.didExceedMaxLines,
      isFalse,
      reason: 'the English row cut the date off the end of its line',
    );
  });

  testWidgets('a document can be found by the day it was made', (t) async {
    // A kept file is named scan-<date>-<time>-<pages>p.pdf, so a search on the
    // name alone finds almost nothing. The date is what a person remembers, and
    // it is matched in whichever digits they type.
    final records = <Map<String, Object?>>[];
    for (final (id, name, madeAt) in [
      ('1', 'december.pdf', '2026-12-13T09:00:00'),
      ('2', 'november.pdf', '2026-11-02T09:00:00'),
      ('3', 'october.pdf', '2026-10-05T09:00:00'),
    ]) {
      final path = '${tmp.path}/$id-$name';
      File(path).writeAsBytesSync(List<int>.filled(400000, 3));
      records.add({
        'id': id,
        'name': name,
        'path': path,
        'pages': 2,
        'bytes': 400000,
        'savedAt': madeAt,
      });
    }
    File('${tmp.path}/index.json').writeAsStringSync(jsonEncode(records));
    await open(t);
    expect(find.byType(TextField), findsOneWidget);
    // Arabic-Indic digits, the form the row shows.
    await t.enterText(find.byType(TextField), '٢/١١/٢٠٢٦');
    await t.pump();
    expect(find.text('november.pdf'), findsOneWidget);
    expect(find.text('december.pdf'), findsNothing);
    expect(find.text('october.pdf'), findsNothing);
    // Latin digits, the form a keyboard produces by default.
    await t.enterText(find.byType(TextField), '5/10/2026');
    await t.pump();
    expect(find.text('october.pdf'), findsOneWidget);
    expect(find.text('november.pdf'), findsNothing);
    // A day nothing was made on says so rather than showing an empty list.
    await t.enterText(find.byType(TextField), '1/1/2020');
    await t.pump();
    expect(find.textContaining('لا مستند بهذا الاسم'), findsOneWidget);
  });
}
