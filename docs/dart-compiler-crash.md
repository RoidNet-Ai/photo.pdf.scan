# The Dart compiler dies when `flutter test` runs the whole suite in parallel

Seen on 21 December 2026 while auditing Arabic strings. Nothing was changed to
work around it; this is the record so it can be fixed once.

## What happens

`flutter test` on this repo does not finish. One of the test files never loads and
the run reports:

    Error: The Dart compiler exited unexpectedly.
    package:flutter_tools/src/base/common.dart 36:3            throwToolExit
    package:flutter_tools/src/compile.dart 1016:15             DefaultResidentCompiler._compile.<fn>
    ... _BufferingStreamSubscription._sendDone ...

It is a crash of the compile step, not a failing test: no assertion in the file
ever runs.

## What was run

- `flutter test -j 4`  -> crash while loading `test/editor_test.dart`
- `flutter test -j 4` again -> crash while loading `test/flow_test.dart`
- `flutter test -j 2` on the suite in three batches -> 50, 5 and 61 tests, all
  passing

Same shape in two other apps of this fleet on the same machine:
`collage.arabic` crashed loading `test/reuse_test.dart` at `-j 8` and passed all
85 tests at `-j 4`; `photo.pdf.scan` crashed loading `test/editor_test.dart` and
`test/flow_test.dart` at `-j 4` and passed in three batches at two to four
workers.

## What that means

It is memory, not code: several `flutter test` workers each start a frontend
server, and on a small machine the OS kills one mid-compile. The file named in the
error is whichever worker lost the race, so the name is not a clue about the code.

Workaround used here, for the record only: run the suite in batches at `-j 4` or
`-j 2`, or one file at a time. A machine with more memory, or `flutter test`
pinned to fewer workers in CI, would not see it at all.
