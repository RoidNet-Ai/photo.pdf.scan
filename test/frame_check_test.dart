import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs tools/check_frames.sh against throwaway frame directories.
///
/// A screenshot that never left the splash screen looks like evidence and is
/// not, so the capture step is held to two things: no app frame is small enough
/// to be a flat launch screen, and the phone's own frames are not all identical
/// to the launch frame. The script only stats and hashes files, so the stubs
/// here can be arbitrary bytes of a given length.
class _Case {
  const _Case(
    this.name,
    this.appSizes,
    this.displaySums,
    this.exitCode,
    this.needles,
  );
  final String name;
  final List<int> appSizes;
  final List<int> displaySums;
  final int exitCode;
  final List<String> needles;
}

void main() {
  test('a splash frame fails the check, a real capture passes it', () {
    const floor = 1000;
    const cases = [
      _Case('a real capture', [2000, 3000], [1, 2, 3], 0, [
        'app frames checked: 2',
        'whole-display frames checked: 3, 2 differ',
      ]),
      _Case('one flat frame', [2000, 400], [1, 2, 3], 1, [
        'under the 1000 floor',
      ]),
      _Case('stuck on the splash', [2000], [7, 7, 7], 1, [
        'never left the splash',
      ]),
      _Case('no app frames', [], [1, 2], 1, ['no app frames']),
      _Case('one display frame', [2000], [1], 1, [
        'nothing can show the screen changed',
      ]),
    ];

    for (final c in cases) {
      final dir = Directory.systemTemp.createTempSync('frames');
      addTearDown(() => dir.deleteSync(recursive: true));
      final app = Directory('${dir.path}/screenshots')..createSync();
      final display = Directory('${dir.path}/screenshots-display')
        ..createSync();
      for (var i = 0; i < c.appSizes.length; i++) {
        File('${app.path}/shot-$i.png')
            .writeAsBytesSync(List.filled(c.appSizes[i], 65 + i));
      }
      for (var i = 0; i < c.displaySums.length; i++) {
        File('${display.path}/display-${i + 1}.png')
            .writeAsBytesSync(List.filled(1500, c.displaySums[i]));
      }
      final result = Process.runSync(
        'bash',
        ['tools/check_frames.sh', app.path, display.path],
        environment: {'FRAME_FLOOR_BYTES': '$floor'},
      );
      final output = '${result.stdout}${result.stderr}';
      expect(result.exitCode, c.exitCode, reason: '${c.name}: $output');
      for (final needle in c.needles) {
        expect(output, contains(needle), reason: c.name);
      }
    }
  });

  test('the workflow runs the frame check', () {
    final workflow = File('.github/workflows/ci.yml').readAsStringSync();
    expect(
      workflow,
      contains('bash tools/check_frames.sh'),
      reason: 'the check has to run on the frames the capture produced',
    );
    expect(File('tools/check_frames.sh').existsSync(), isTrue);
  });
}
