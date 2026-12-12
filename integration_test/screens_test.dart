import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_pdf_scan/main.dart';

/// Runs on a real Android emulator and captures what the app actually draws.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('walk the scan flow and capture the real screens', (t) async {
    await binding.convertFlutterSurfaceToImage();
    t.binding.platformDispatcher.localeTestValue = const Locale('ar');
    addTearDown(t.binding.platformDispatcher.clearLocaleTestValue);

    await t.pumpWidget(const ProviderScope(child: ScannerApp()));
    await t.pumpAndSettle();
    await binding.takeScreenshot('scanner-home-ar');

    await t.tap(find.text('ابدأ إنشاء الملف'));
    await t.pumpAndSettle();
    await binding.takeScreenshot('scanner-source-ar');

    await t.tap(find.text('أدلة تجهيز الأوراق ونماذج للتجربة'));
    await t.pumpAndSettle();
    await t.tap(find.text('السعودية · تجديد الإقامة'));
    await t.pumpAndSettle();
    await binding.takeScreenshot('scanner-guide-ar');

    await t.tap(find.text('جرّب هذه الصفحات التوضيحية'));
    await t.pumpAndSettle(const Duration(seconds: 2));
    await binding.takeScreenshot('scanner-pages-ar');

    await t.tap(find.text('التالي'));
    await t.pumpAndSettle();
    await binding.takeScreenshot('scanner-cap-ar');

    await t.enterText(find.byType(TextField), '٠٫٨');
    await t.tap(find.text('إنشاء معاينة'));
    await t.pumpAndSettle(const Duration(seconds: 20));
    await binding.takeScreenshot('scanner-preview-ar');
    final shown = t.widget<PreviewPage>(find.byType(PreviewPage));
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
    await binding.takeScreenshot('scanner-export-ar');
  });
}
