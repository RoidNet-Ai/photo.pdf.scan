import 'dart:convert';

import 'package:image/image.dart' as im;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The practice pages are both the product's sample set and the fixture the
/// device walk photographs. Their footers used to carry per-image ids that
/// repeated: a three page set read 02, 01, 01, which looks broken to anyone
/// scanning the pages and makes a device frame useless as proof of which page is
/// on screen.
///
/// tools/relabel_samples.py stamps each page with its position in its guide, in
/// the order guides.json lists them, and writes the label it stamped into
/// assets/samples/labels.json. That manifest is what this reads: the labels are
/// unique and count up from 01 inside every set, every page the guides list has
/// one, and the count matches the pages on disk. It cannot read the pixels, so a
/// label written into the image some other way would not be caught here; what it
/// catches is the order drifting from the guides, which is the mistake that
/// produced 02, 01, 01.
void main() {
  test('every practice page carries its own number, counting up in its set', () {
    final guides =
        jsonDecode(File('assets/guides.json').readAsStringSync()) as List;
    final labels = jsonDecode(
      File('assets/samples/labels.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final onDisk = Directory('assets/samples')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.jpg'))
        .length;
    final seen = <String>{};
    var checked = 0;
    for (final guide in guides) {
      final id = (guide as Map)['id'] as String;
      final pages = guide['pages'] as List;
      final numbers = <int>[];
      for (final page in pages) {
        final path = (page as Map)['path'] as String;
        expect(
          File(path).existsSync(),
          isTrue,
          reason: '$id lists $path, which is missing',
        );
        expect(seen.add(path), isTrue, reason: '$path is listed by two guides');
        final label = labels[path] as String?;
        expect(label, isNotNull, reason: '$path has no stamped label');
        final number = int.tryParse(label!);
        expect(
          number,
          isNotNull,
          reason: '$path carries "$label", which is not a number',
        );
        numbers.add(number!);
        checked++;
      }
      // Counting up from one, no gaps and no repeats: 02, 01, 01 fails here.
      expect(
        numbers,
        [for (var i = 1; i <= numbers.length; i++) i],
        reason:
            '$id carries $numbers, which is not 1 to ${numbers.length} in order',
      );
    }
    expect(
      labels.length,
      checked,
      reason:
          'the manifest labels ${labels.length} pages, the guides list $checked',
    );
    expect(
      checked,
      onDisk,
      reason: 'the guides list $checked pages but assets/samples holds $onDisk',
    );
  });

  test('the card border runs unbroken through the footer band', () {
    // Stamping a label into a photographed page is a chance to cut the card's
    // own border in the corner, which is what the first attempt did: the label
    // started on the border line and the blanking took a slice of it. Reading
    // the text would need OCR; holding that a line is unbroken does not.
    final guides =
        jsonDecode(File('assets/guides.json').readAsStringSync()) as List;
    final onDisk = Directory('assets/samples')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.jpg'))
        .length;
    var checked = 0;
    for (final guide in guides) {
      for (final page in (guide as Map)['pages'] as List) {
        final path = (page as Map)['path'] as String;
        final image = im.decodeJpg(File(path).readAsBytesSync())!;
        final width = image.width, height = image.height;
        var borderX = 0;
        var darkest = 1 << 30;
        final probeY = (height * 0.83).round();
        for (var x = 0; x < (width * 0.12).round(); x++) {
          final p = image.getPixel(x, probeY);
          final sum = p.r.toInt() + p.g.toInt() + p.b.toInt();
          if (sum < darkest) {
            darkest = sum;
            borderX = x;
          }
        }
        for (
          var y = (height * 0.80).round();
          y < (height * 0.95).round();
          y++
        ) {
          var ink = 1 << 30;
          for (var x = borderX - 2; x <= borderX + 2; x++) {
            if (x < 0 || x >= width) continue;
            final p = image.getPixel(x, y);
            final sum = p.r.toInt() + p.g.toInt() + p.b.toInt();
            if (sum < ink) ink = sum;
          }
          expect(
            ink,
            lessThan(690),
            reason: '$path has a gap in its border at y=$y, x=$borderX',
          );
        }
        checked++;
      }
    }
    expect(
      checked,
      onDisk,
      reason: 'the guides list $checked pages but assets/samples holds $onDisk',
    );
  });
}
