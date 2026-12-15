import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Controls that draw an icon or a menu affordance and therefore need a name
/// of their own. A check that only knows IconButton( says nothing about a
/// PopupMenuButton, and the reader cannot tell the difference between a
/// control that is named and a control that was never looked at.
final _namedControl = RegExp(
  r'\b(IconButton|PopupMenuButton|FloatingActionButton|DropdownButton|'
  r'MenuAnchor|CupertinoButton)(?:\.\w+)?(?:<[^>]*>)?\(',
);

/// Finds controls that a screen reader cannot name.
///
/// An icon button with no tooltip and no semantics label is silent: a screen
/// reader announces nothing, so the control may as well not exist for anyone
/// who cannot see it. The same goes for a tap target whose only content is an
/// icon. Both are cheap to write and invisible in a screenshot, which is why
/// they need a test rather than an eye.
List<String> unnamedControls(String source, {String where = ''}) {
  final problems = <String>[];
  for (final match in _namedControl.allMatches(source)) {
    final block = _arguments(source, match.end - 1);
    if (!block.contains('tooltip:') &&
        !block.contains('semanticsLabel:') &&
        !block.contains('label:')) {
      problems.add(
        '$where:${_line(source, match.start)} ${match.group(1)} with no name',
      );
    }
  }
  for (final match in RegExp(
    r'(?:InkWell|GestureDetector)\(',
  ).allMatches(source)) {
    final block = _arguments(source, match.end - 1);
    if (!block.contains('onTap:')) continue;
    if (!block.contains('Icon(')) continue;
    if (block.contains('Text(') ||
        block.contains('Semantics(') ||
        block.contains('tooltip')) {
      continue;
    }
    problems.add(
      '$where:${_line(source, match.start)} icon-only tap target with no name',
    );
  }
  return problems;
}

/// The text between a call's parentheses, counting nesting so a nested call
/// does not end the block early.
String _arguments(String source, int openParen) {
  var depth = 0;
  for (var i = openParen; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')') {
      depth--;
      if (depth == 0) return source.substring(openParen, i + 1);
    }
  }
  return source.substring(openParen);
}

int _line(String source, int index) =>
    '\n'.allMatches(source.substring(0, index)).length + 1;

void main() {
  test('every icon control in the app can be named by a screen reader', () {
    final problems = <String>[];
    var iconButtons = 0;
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final source = file.readAsStringSync();
      iconButtons += _namedControl.allMatches(source).length;
      problems.addAll(unnamedControls(source, where: file.path));
    }
    expect(iconButtons, greaterThan(0), reason: 'the scan found no buttons');
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('the check catches an unnamed button when one is there', () {
    const silent = '''
IconButton(
  onPressed: () {},
  icon: const Icon(Icons.close),
)
''';
    expect(unnamedControls(silent), hasLength(1));

    const named = '''
IconButton(
  tooltip: 'إغلاق',
  onPressed: () {},
  icon: const Icon(Icons.close),
)
''';
    expect(unnamedControls(named), isEmpty);

    // A regex that only knows IconButton( would report zero about a menu
    // button it never looked at.
    const silentMenu = '''
PopupMenuButton<String>(
  onSelected: (v) {},
  itemBuilder: (c) => const <PopupMenuEntry<String>>[],
)
''';
    expect(unnamedControls(silentMenu), hasLength(1));

    const namedMenu = '''
PopupMenuButton<String>(
  tooltip: 'خيارات',
  onSelected: (v) {},
  itemBuilder: (c) => const <PopupMenuEntry<String>>[],
)
''';
    expect(unnamedControls(namedMenu), isEmpty);

    const silentTap = '''
InkWell(
  onTap: () {},
  child: const Icon(Icons.add),
)
''';
    expect(unnamedControls(silentTap), hasLength(1));

    const namedTap = '''
InkWell(
  onTap: () {},
  child: Row(children: [const Icon(Icons.add), Text('إضافة')]),
)
''';
    expect(unnamedControls(namedTap), isEmpty);
  });
}
