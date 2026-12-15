import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A test may only read files the repository carries.
///
/// The render harness used to load MaterialIcons from the Flutter cache at
/// $FLUTTER_ROOT/bin/cache. That is green on any machine with the SDK and a
/// missing-file failure on a runner without it, and it says nothing about what
/// we ship. This holds the rule for every test file, not just that one.
void main() {
  test('every font a test loads comes from this repository', () {
    final dartFiles =
        Directory('test')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(
      dartFiles.length,
      greaterThanOrEqualTo(20),
      reason:
          'the scan found ${dartFiles.length} test files, which is too few '
          'to be the whole suite, so a pass here would mean nothing',
    );

    // This file names the needles it looks for, so it cannot be its own subject.
    const outside = ['FLUTTER_ROOT', 'bin/cache'];
    final offenders = <String>[
      for (final f in dartFiles)
        if (!f.path.endsWith('font_source_test.dart'))
          for (final needle in outside)
            if (f.readAsStringSync().contains(needle)) '${f.path}: $needle',
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'these read outside the repository, so they pass locally and fail '
          'on a runner:\n${offenders.join('\n')}',
    );

    final icons = File('assets/fonts/MaterialIcons-Regular.otf');
    expect(
      icons.existsSync(),
      isTrue,
      reason: 'the icon font has to be in the repo, not the SDK cache',
    );
    expect(
      icons.lengthSync(),
      greaterThan(100000),
      reason:
          'a real icon font is over a megabyte; a smaller file is a stub '
          'that loads and draws nothing',
    );
  });
}
