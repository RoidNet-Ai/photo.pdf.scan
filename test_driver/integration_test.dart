import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Writes every screenshot the device takes into screenshots/ so the workflow
/// can upload them as an artifact.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final file = File('screenshots/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes);
      return true;
    },
  );
}
