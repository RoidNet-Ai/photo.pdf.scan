import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Every character the app ships has to be drawn by a face the app carries.
///
/// The app names Almarai for Arabic and NotoLatin for English, with the other as
/// the fallback. A character in neither face renders as a hollow box on the
/// device and as nothing at all in a capture, so this reads the cmap table of
/// every shipped face and fails on any character in the shipped strings that no
/// face carries.
class _Font {
  _Font(this.path) {
    _read(File(path).readAsBytesSync());
  }

  final String path;
  final Set<int> codePoints = <int>{};

  int _u16(ByteData d, int o) => d.getUint16(o, Endian.big);
  int _u32(ByteData d, int o) => d.getUint32(o, Endian.big);

  void _read(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    final tables = <String, int>{};
    final count = _u16(d, 4);
    for (var i = 0; i < count; i++) {
      final rec = 12 + i * 16;
      final tag = String.fromCharCodes(bytes.sublist(rec, rec + 4));
      tables[tag] = _u32(d, rec + 8);
    }
    final cmap = tables['cmap'];
    expect(cmap, isNotNull, reason: '$path has no cmap table');
    final subtables = _u16(d, cmap! + 2);
    for (var i = 0; i < subtables; i++) {
      final rec = cmap + 4 + i * 8;
      final sub = cmap + _u32(d, rec + 4);
      switch (_u16(d, sub)) {
        case 4:
          // A segment's range is not the same as coverage: a code inside
          // start..end can still map to glyph 0, which is the empty box this
          // test exists to catch. So the glyph index is resolved the way the
          // format says, and a code only counts when that index is not 0.
          final segX2 = _u16(d, sub + 6);
          final segs = segX2 ~/ 2;
          final endBase = sub + 14;
          final startBase = endBase + segX2 + 2;
          final deltaBase = startBase + segX2;
          final rangeBase = deltaBase + segX2;
          for (var s = 0; s < segs; s++) {
            final start = _u16(d, startBase + s * 2);
            final end = _u16(d, endBase + s * 2);
            if (start == 0xFFFF) continue;
            final delta = d.getInt16(deltaBase + s * 2, Endian.big);
            final rangeOffset = _u16(d, rangeBase + s * 2);
            for (var c = start; c <= end; c++) {
              var glyph = rangeOffset == 0
                  ? (c + delta) & 0xFFFF
                  : _u16(d, rangeBase + s * 2 + rangeOffset + (c - start) * 2);
              if (rangeOffset != 0 && glyph != 0) {
                glyph = (glyph + delta) & 0xFFFF;
              }
              if (glyph != 0) codePoints.add(c);
            }
          }
        case 12:
          final groups = _u32(d, sub + 12);
          for (var g = 0; g < groups; g++) {
            final go = sub + 16 + g * 12;
            final start = _u32(d, go);
            final end = _u32(d, go + 4);
            for (var c = start; c <= end; c++) {
              codePoints.add(c);
            }
          }
      }
    }
    expect(codePoints, isNotEmpty, reason: '$path has an empty cmap');
  }
}

void main() {
  test('every shipped character is carried by a face the app ships', () {
    const faces = [
      'assets/fonts/Almarai-Regular.ttf',
      'assets/fonts/Almarai-Bold.ttf',
      'assets/fonts/Almarai-ExtraBold.ttf',
      'assets/fonts/NotoSans-Regular.ttf',
      'assets/fonts/NotoSans-Bold.ttf',
    ];
    final covered = <int>{};
    for (final face in faces) {
      covered.addAll(_Font(face).codePoints);
    }

    // The shipped strings are the ARB files; the l10n gate already holds that
    // the app draws nothing else.
    final arbs =
        Directory('lib/l10n')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.arb'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(
      arbs,
      isNotEmpty,
      reason: 'no ARB files found, so nothing was checked',
    );

    var strings = 0;
    var characters = 0;
    final missing = <String>[];
    for (final arb in arbs) {
      final map = jsonDecode(arb.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in map.entries) {
        if (entry.key.startsWith('@')) continue;
        final value = entry.value as String;
        strings++;
        characters += value.length;
        for (final rune in value.runes) {
          // A line break or a tab is layout, not a glyph: no font maps it, and
          // a multi-paragraph string is not a missing character.
          if (rune < 0x20 || rune == 0x7F) continue;
          if (!covered.contains(rune)) {
            missing.add(
              'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')} '
              '(${String.fromCharCode(rune)}) in ${arb.path} "${entry.key}"',
            );
          }
        }
      }
    }

    expect(
      strings,
      greaterThan(100),
      reason:
          'only $strings strings were read, which is too few to be the '
          'shipped copy, so a pass here would mean nothing',
    );
    expect(
      missing.toSet(),
      isEmpty,
      reason:
          'these characters are in the shipped strings and in no face the '
          'app carries, so they draw as hollow boxes:\n${missing.toSet().join('\n')}',
    );
    expect(
      characters,
      greaterThan(1000),
      reason: 'checked $strings strings and $characters characters',
    );
  });
}
