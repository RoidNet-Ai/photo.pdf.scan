import 'package:flutter_test/flutter_test.dart';

/// Waits for the screen a tap was supposed to reach, then returns.
///
/// [pumpAndSettle] returns as soon as no frame is pending, which is not the same
/// as "the action finished": a tap that writes through a platform channel (a
/// saved session, a stored file, a preferences write) is still in flight when no
/// frame is scheduled, so an expectation placed straight after a settle races
/// the navigation it is waiting for. That race passes on a fast emulator and
/// fails on a slow one, which makes a green run mean nothing.
///
/// Fails with the finder in the message, so the failure names the screen that
/// never arrived instead of the assertion that happened to run next.
Future<void> until(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 200),
}) async {
  final deadline = tester.binding.clock.now().add(timeout);
  while (tester.binding.clock.now().isBefore(deadline)) {
    await tester.pump(step);
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('never appeared within ${timeout.inSeconds}s: $finder');
}
