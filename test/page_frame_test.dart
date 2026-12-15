import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/l10n/app_localizations.dart';
import 'package:photo_pdf_scan/ui_shared.dart';

void main() {
  testWidgets('the action bar follows short content instead of sinking', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FocusPage(
          title: 'عنوان',
          description: 'وصف قصير',
          icon: Icons.article_outlined,
          actions: [
            FilledButton(onPressed: () {}, child: const Text('التالي')),
          ],
          children: const [Text('سطر واحد فقط')],
        ),
      ),
    );
    await t.pumpAndSettle();

    final lastChild = t.getRect(find.text('سطر واحد فقط'));
    final bar = t.getRect(find.text('التالي'));
    final gap = bar.top - lastChild.bottom;
    expect(
      gap,
      lessThan(60),
      reason:
          'a short page must not leave a dead band between its content and '
          'its action bar; the gap measured $gap',
    );
  });
}
