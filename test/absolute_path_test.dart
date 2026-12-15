import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A test that reads or writes a fixed absolute path only works on the one
/// machine that owns that folder. This guard exists because one did: the
/// redaction proof wrote to /downloads, passed on the machine that has that
/// folder, and failed the CI job, which skipped the emulator run and cost the
/// device frames for that commit.
///
/// A fixed absolute path is allowed only under the VISUAL_QA switch, which is
/// what makes the screenshot and proof files opt-in. Two shapes count as a
/// guard: a block opened by a VISUAL_QA condition, and an early
/// `if (!...VISUAL_QA...) return;` at the top of a function. A flag read once
/// from the switch and then tested by name counts too.
///
/// What this cannot see, so nobody trusts it further than it goes:
///   * a path built at the call site, `File('$base/x')` or `File(a + '/x')`;
///   * `File.fromUri(Uri.file('/x'))`;
///   * a guard spelled in a way the rule does not know, such as a flag
///     declared without const or final, or a condition wrapped over two lines.
/// The last one produces a false alarm rather than a silent pass, which is the
/// direction to fail in. The first two would pass unnoticed; neither appears in
/// this test tree today.
final _absolute = RegExp(r"""(?:File|Directory)\(\s*'/[^']*'""");

/// A fixed absolute path kept in a variable and opened later:
/// `final p = '/downloads/x'; File(p);`.
final _literalAssignment = RegExp(r"""(\w+)\s*=\s*'/[^']+'""");
final _pathFromName = RegExp(r"""(?:File|Directory)\(\s*(\w+)\s*[,)]""");

/// A named flag read from the visual switch, as in
/// `const writePreviews = bool.fromEnvironment('VISUAL_QA');`.
final _flagDecl = RegExp(
  r'''(?:const|final)\s+(\w+)\s*=\s*(?:bool\.)?fromEnvironment\(\s*['"]VISUAL_QA''',
);

const _guard = 'VISUAL_QA';

/// Lines that name a fixed absolute path without a guard above them.
List<String> unguardedAbsolutePaths(List<String> lines) {
  final flags = <String>{};
  final absoluteNames = <String>{};
  for (final line in lines) {
    final declared = _flagDecl.firstMatch(line);
    if (declared != null) flags.add(declared.group(1)!);
    final assigned = _literalAssignment.firstMatch(line);
    if (assigned != null) absoluteNames.add(assigned.group(1)!);
  }
  final offenders = <String>[];
  // Each open guard: the indent of the line that opened it, and whether it
  // covers the same indent (an early return covers its own block's lines) or
  // only deeper lines (a block covers its body).
  final guards = <({int indent, bool sameIndent})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty) continue;
    final indent = line.length - trimmed.length;
    guards.removeWhere(
      (g) => g.sameIndent ? indent < g.indent : indent <= g.indent,
    );
    final isComment = trimmed.startsWith('//');
    final namesSwitch = trimmed.contains(_guard) || flags.any(trimmed.contains);
    if (!isComment && namesSwitch && trimmed.contains('if (')) {
      guards.add((indent: indent, sameIndent: trimmed.contains('return;')));
      continue;
    }
    final viaName = _pathFromName.firstMatch(trimmed)?.group(1);
    final touchesAbsolute =
        _absolute.hasMatch(trimmed) ||
        (viaName != null && absoluteNames.contains(viaName));
    if (guards.isEmpty && touchesAbsolute) {
      offenders.add('line ${i + 1}: $trimmed');
    }
  }
  return offenders;
}

void main() {
  test('no test touches a fixed absolute path outside the visual switch', () {
    final offenders = <String>[];
    for (final entity in Directory('test').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // This file's own planted examples are absolute paths as text, handed to
      // the checker below; nothing here ever opens one.
      if (entity.path.endsWith('absolute_path_test.dart')) continue;
      for (final line in unguardedAbsolutePaths(entity.readAsLinesSync())) {
        offenders.add('${entity.path} $line');
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('every real capture fails the check once its guard is removed', () {
    // The planted examples prove the rule. This proves the rule is what lets
    // the real captures through: strip the guard out of the file that owns a
    // capture, and the check has to start complaining about that file.
    final captures = Directory('test')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.endsWith('absolute_path_test.dart'))
        .where((f) => f.readAsStringSync().contains('/downloads'))
        .toList();
    expect(captures, isNotEmpty, reason: 'no file owns a capture any more');
    for (final file in captures) {
      final stripped = file
          .readAsLinesSync()
          .where(
            (l) => !l.contains('VISUAL_QA') && !l.contains('writePreviews'),
          )
          .toList();
      expect(
        unguardedAbsolutePaths(stripped),
        isNotEmpty,
        reason:
            'with its guard removed, ${file.path} still passed the check, '
            'so the guard was not what allowed that path',
      );
    }
  });

  test('the guard catches a fixed path and passes a switched one', () {
    expect(
      unguardedAbsolutePaths([
        'void main() {',
        '  test("x", () {',
        "    File('/downloads/proof.pdf').writeAsBytesSync(bytes);",
        '  });',
        '}',
      ]),
      hasLength(1),
    );
    // A block guard covers its body.
    expect(
      unguardedAbsolutePaths([
        'void main() {',
        "  if (const bool.fromEnvironment('VISUAL_QA')) {",
        "    File('/downloads/proof.pdf').writeAsBytesSync(bytes);",
        '  }',
        '}',
      ]),
      isEmpty,
    );
    // An early return covers the rest of its block.
    expect(
      unguardedAbsolutePaths([
        'Future<void> shot() async {',
        "  if (!const bool.fromEnvironment('VISUAL_QA')) return;",
        "  File('/downloads/shot.png').writeAsBytesSync(bytes);",
        '}',
      ]),
      isEmpty,
    );
    // A fixed path kept in a variable is still a fixed path.
    expect(
      unguardedAbsolutePaths([
        'void main() {',
        "  final proof = '/downloads/proof.pdf';",
        '  File(proof).writeAsBytesSync(bytes);',
        '}',
      ]),
      hasLength(1),
    );
    expect(
      unguardedAbsolutePaths([
        "  final proof = '/downloads/proof.pdf';",
        "  if (const bool.fromEnvironment('VISUAL_QA')) {",
        '    File(proof).writeAsBytesSync(bytes);',
        '  }',
      ]),
      isEmpty,
    );
    // A literal that is returned rather than opened is not a file handle.
    expect(
      unguardedAbsolutePaths([
        "String save() => '/test/saved.pdf';",
        "final isPdf = pdf.contains('/Font');",
      ]),
      isEmpty,
    );
    // A named flag from the switch guards a return-early block too.
    expect(
      unguardedAbsolutePaths([
        "const writePreviews = bool.fromEnvironment('VISUAL_QA');",
        'Future<void> shot() async {',
        '  if (!writePreviews) return;',
        "  File('/downloads/shot.png').writeAsBytesSync(bytes);",
        '}',
        'void main() {',
        "  File('/downloads/loose.png').writeAsBytesSync(bytes);",
        '}',
      ]),
      hasLength(1),
    );
    // A guard that has closed does not cover a later line at its own indent.
    expect(
      unguardedAbsolutePaths([
        'void main() {',
        "  if (const bool.fromEnvironment('VISUAL_QA')) {",
        "    File('/downloads/a.png').writeAsBytesSync(bytes);",
        '  }',
        "  File('/downloads/b.pdf').writeAsBytesSync(bytes);",
        '}',
      ]),
      hasLength(1),
    );
  });
}
