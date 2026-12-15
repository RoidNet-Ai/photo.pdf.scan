import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs tools/walk_emulator.sh against a stub `flutter`, so the retry the
/// workflow depends on is checked here instead of being discovered on a
/// dispatched run. On 2026-12-13 two emulator jobs died on a 429 from the
/// artifact mirror before the build started; the retry exists for that and
/// must not quietly cover anything else.
const _stub = r'''#!/usr/bin/env bash
n=$(cat "$STUB_DIR/count" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$STUB_DIR/count"
case "$SCENARIO" in
  throttle-then-pass)
    if [ "$n" -eq 1 ]; then
      echo "Could not GET 'https://repo.maven.apache.org/maven2/x.pom'. Received status code 429 from server: Too Many Requests"
      exit 1
    fi
    echo "00:12 +5: All tests passed!"; exit 0 ;;
  throttle-twice)
    echo "Received status code 429 from server: Too Many Requests"; exit 1 ;;
  walk-fails)
    echo "00:09 +5 -1: Some tests failed."; exit 1 ;;
  build-fails)
    echo "Execution failed for task ':app:compileDebugKotlin'."; exit 1 ;;
  no-tests)
    exit 0 ;;
esac
''';

class _Run {
  _Run(this.scenario, this.exitCode, this.attempts, this.output);
  final String scenario;
  final int exitCode;
  final int attempts;
  final String output;
}

void main() {
  test('the walk is retried for a refused mirror and for nothing else', () {
    final tmp = Directory.systemTemp.createTempSync('walk-retry');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final stub = File('${tmp.path}/flutter')..writeAsStringSync(_stub);
    Process.runSync('chmod', ['+x', stub.path]);

    _Run run(String scenario) {
      final count = File('${tmp.path}/count')..writeAsStringSync('0');
      final log = File('${tmp.path}/walk.log');
      final result = Process.runSync(
        'bash',
        ['tools/walk_emulator.sh'],
        environment: {
          'PATH': '${tmp.path}:${Platform.environment['PATH']}',
          'SCENARIO': scenario,
          'STUB_DIR': tmp.path,
          'WALK_LOG': log.path,
          'WALK_RETRY_BACKOFF': '0',
        },
      );
      return _Run(
        scenario,
        result.exitCode,
        int.parse(count.readAsStringSync().trim()),
        '${result.stdout}${result.stderr}',
      );
    }

    final runs = [
      run('throttle-then-pass'),
      run('throttle-twice'),
      run('walk-fails'),
      run('build-fails'),
      run('no-tests'),
    ];

    expect(runs, hasLength(5), reason: 'the five cases below are all of them');
    for (final r in runs) {
      switch (r.scenario) {
        case 'throttle-then-pass':
          expect(
            r.exitCode,
            0,
            reason: 'a refused mirror then a good build passes',
          );
          expect(r.attempts, 2, reason: 'the retry actually happened');
        case 'throttle-twice':
          expect(r.exitCode, isNot(0), reason: 'two refusals still fail');
          expect(r.attempts, 2, reason: 'and it stops after two, not more');
        case 'walk-fails':
          expect(r.exitCode, isNot(0));
          expect(r.attempts, 1, reason: 'a real walk failure is not retried');
          expect(r.output, contains('not retrying'));
        case 'build-fails':
          expect(r.exitCode, isNot(0));
          expect(
            r.attempts,
            1,
            reason: 'a non-throttle build failure is not retried',
          );
        case 'no-tests':
          expect(
            r.exitCode,
            isNot(0),
            reason: 'a walk that produced no result cannot pass quietly',
          );
          expect(r.attempts, 1);
          expect(r.output, contains('no test result'));
      }
    }
  });

  test('the workflow runs the walk through the script', () {
    final workflow = File('.github/workflows/ci.yml').readAsStringSync();
    expect(
      workflow,
      contains('bash tools/walk_emulator.sh'),
      reason: 'the retry has to live in the script, not be duplicated inline',
    );
    expect(File('tools/walk_emulator.sh').existsSync(), isTrue);
    final steps = RegExp(r'- name: Walk the app').allMatches(workflow).length;
    expect(steps, 1, reason: 'one walk step, so there is one place to change');
  });
}
