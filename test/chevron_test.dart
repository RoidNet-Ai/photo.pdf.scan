import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:photo_pdf_scan/ui_shared.dart';

void main() {
  testWidgets('a forward chevron points the way the language reads', (t) async {
    for (final (direction, icon) in [
      (TextDirection.rtl, Icons.chevron_left),
      (TextDirection.ltr, Icons.chevron_right),
    ]) {
      await t.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Builder(builder: forwardChevron),
          ),
        ),
      );
      expect(find.byIcon(icon), findsOneWidget, reason: '$direction');
    }
  });
}
