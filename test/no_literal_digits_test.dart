import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The digit guard in digits_test reads the string table. This one reads the
/// widget code, because a number written straight into a widget never passes
/// through the table. That gap is how a Latin "2" reached the size field: it
/// was a literal on the page, not a string in the table.
const _rules = <String, String>{
  'a text or label written with a digit':
      r"""(Text\(\s*['"][^'"]*[0-9]|labelText:\s*['"][^'"]*[0-9]|hintText:\s*['"][^'"]*[0-9]|tooltip:\s*['"][^'"]*[0-9]|suffixText:\s*['"][^'"]*[0-9])""",
  'a field starting on a digit':
      r"""TextEditingController\([^)]*text:\s*['"][^'"]*[0-9]""",
  'a field written with a digit': r"""\.text\s*=\s*['"][^'"]*[0-9]""",
  'a text built by interpolation': r"""Text\(\s*['"][^'"]*\$""",
  'a field written by interpolation': r"""\.text\s*=\s*['"][^'"]*\$""",
  'a count interpolated into a localised string':
      r"""\bl\.[a-zA-Z]+\s*\(\s*['"][^'"]*\$""",
};

void main() {
  test('no widget code puts a number on screen without the formatter', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // The generated string tables own the words, including their numerals.
      if (entity.path.contains('/l10n/')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final rule in _rules.entries) {
          if (RegExp(rule.value).hasMatch(lines[i])) {
            offenders.add(
              '${entity.path}:${i + 1} (${rule.key}): ${lines[i].trim()}',
            );
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the rules catch the shapes that have reached the screen before', () {
    const bad = [
      r"final cap = TextEditingController(text: '2');",
      r"cap.text = '$n';",
      r"child: Text('5 MB'),",
      r"labelText: '0.8',",
      r"child: Text('$n MB'),",
      r"Text(l.pageCount('${paths.length} pages')),",
    ];
    for (final line in bad) {
      final caught = _rules.values.any((p) => RegExp(p).hasMatch(line));
      expect(caught, isTrue, reason: 'not caught: $line');
    }
    const good = [
      r'child: Text(context.num(n)),',
      r'final cap = TextEditingController();',
      r'child: Text(l.mb(context.num(n))),',
      r'labelText: l.capLabel,',
      r'Text(l.pageCount(context.num(paths.length))),',
    ];
    for (final line in good) {
      final caught = _rules.values.any((p) => RegExp(p).hasMatch(line));
      expect(caught, isFalse, reason: 'wrongly caught: $line');
    }
  });
}
