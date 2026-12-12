import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'render_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the icon font resolves, so screenshots show real icons', (
    t,
  ) async {
    await expectIconsDrawn(t, [
      Icons.document_scanner_outlined,
      Icons.picture_as_pdf_outlined,
      Icons.edit_outlined,
      Icons.rotate_90_degrees_cw_outlined,
    ]);
  });
}
