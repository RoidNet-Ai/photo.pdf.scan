import 'package:flutter/widgets.dart';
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

/// Scrolls a list until [finder] matches something, then returns.
///
/// [WidgetController.dragUntilVisible] cannot be used for this: it wants a
/// finder that resolves to exactly one element, so `.first` throws "No element"
/// on the very first pass before the target has been scrolled into view, and a
/// plain finder throws "Too many elements" when several rows carry the same
/// line. This scrolls on a plain finder, so both cases are ordinary.
Future<void> scrollUntilFound(
  WidgetTester tester,
  Finder finder, {
  required Offset step,
  int maxScrolls = 40,
  Duration settle = const Duration(milliseconds: 350),
}) async {
  for (var i = 0; i < maxScrolls; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.drag(find.byType(Scrollable).first, step);
    await tester.pump(settle);
    await tester.pumpAndSettle();
  }
  fail('never scrolled into view: $finder');
}
