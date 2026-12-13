/// Waiting helpers for device walks.
///
/// Two traps, each one a device run to learn the hard way:
/// - [pumpAndSettle] returns when no frame is pending, not when the action
///   finished, so an expectation after a tap that writes through a platform
///   channel races the navigation. Wait for the screen with [until].
/// - A finder that must resolve to exactly one element cannot express "wait
///   until anything matches": it throws instead of staying empty, and `.first`
///   throws on nothing rather than returning empty. Scroll with
///   [scrollUntilFound], which takes a plain finder.
/// - A wait whose text is typed into the walk is a wait that drifts: a renamed
///   label, a reordered card and a flow that ends on its own screen each cost a
///   device run to discover. Read the words from the app's string table
///   (AppLocalizations, or the same function the screen uses to build the
///   sentence) so a copy change cannot break the walk, and a screen with no
///   table entry fails at compile time rather than twenty seconds into a run.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Waits for the screen a tap was supposed to reach, then returns.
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
/// Takes a plain finder, so several rows carrying the same line and no row yet
/// in view are both ordinary cases.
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
