# Release readiness

What a green CI job proves here, and what it does not. The distinction is the
point: a green job means the branches below marked proven actually ran. It does
not mean every branch of every guard has ever executed.

## Proven by a real run

- The android job: `flutter analyze` clean and 90 tests passing
  (run 49225489014).
- The emulator job: the walk ran on a booted device and passed, and the frames
  were captured from it.
- The frame check passing on a genuine capture (run 49225489014):
  "app frames checked: 19, every one at or over 40960 bytes", and
  "whole-display frames checked: 87, 85 differ from the launch frame,
  2 identical to it".
- The Gradle cache saving at the end of a job, and restoring from its key on a
  later run: "Cache restored from key: gradle-Linux-949fc7fa..." (run
  49225489014).
- The icon-name guard and the font-source guard run as part of the suite.

## Only covered by a unit test, never run for real

- The walk's retry after a refused artifact mirror (a 429 from
  repo.maven.apache.org). The walk has passed on its first attempt in every
  dispatched run, so the retry has only ever executed against a stub, in
  test/walk_retry_test.dart.
- The walk's other branch: it ran and failed its own tests, so it is not
  retried.
- The frame check's four failure branches: a flat frame under the size floor,
  frames stuck on the splash screen, no app frames at all, and a single
  whole-display frame.
- The frame-check step's `if: always()` path, that is, what it does when the
  walk itself failed and left partial frames.
- The failure branches of the font-source guard and the icon-name guard. Both
  were watched failing locally; neither has failed on a runner.
- The glyph-coverage guard's failure branch. It was watched failing by
  planting a character no shipped face carries (U+4E00, in an English
  string), and it named the file and the key.
- The glyph-coverage guard itself and the English face change (NotoLatin
  named as the family rather than left to the device): the suite is
  91 tests now, and it has run only locally, not on a runner.

## Not proven by anything visual

- The English icon name. No frame we capture shows the launcher, so the name
  under the icon rests on the Android and iOS resource files and on
  test/app_name_test.dart holding them to the same words, not on a screenshot.
