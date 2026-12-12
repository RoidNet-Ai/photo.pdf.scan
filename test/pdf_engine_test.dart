import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:photo_pdf_scan/pdf_engine.dart';

void main() {
  final sample = 'assets/samples';
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('scanner-test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('limit accepts Arabic numerals and rejects anything outside range', () {
    expect(parseLimit('١٫٥'), 1.5);
    expect(parseLimit('۲,۵'), 2.5);
    expect(parseLimit('0.1'), 0.1);
    expect(parseLimit('.25'), 0.25);
    expect(parseLimit('25'), 25);
    for (final invalid in [
      '0',
      '25.01',
      '0.0001',
      '-1',
      'NaN',
      '2e1',
      '3x',
      '',
    ]) {
      expect(parseLimit(invalid), isNull);
    }
  });

  test(
    'PDF and preview contain the identical ordered JPEGs and stay under the byte cap',
    () async {
      final result = await makeCappedPdf(
        ScanInput([
          '$sample/visa-2.jpg',
          '$sample/iqama-1.jpg',
          '$sample/school-1.jpg',
        ], 800000),
      );
      expect(result.bytes.length, lessThanOrEqualTo(800000));
      expect(result.pages, hasLength(3));
      final pdf = latin1.decode(result.bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/Count 3'));
      for (final p in result.pages) {
        expect(pdf, contains(latin1.decode(p)));
      }
      final reversed = await makeCappedPdf(
        ScanInput([
          '$sample/school-1.jpg',
          '$sample/iqama-1.jpg',
          '$sample/visa-2.jpg',
        ], 800000),
      );
      expect(reversed.pages, equals(result.pages.reversed.toList()));
      if (const bool.fromEnvironment('VISUAL_QA')) {
        File('/downloads/scanner-sample.pdf').writeAsBytesSync(result.bytes);
      }
    },
  );

  test(
    'photo-heavy source fits a strict measurable cap or is explicitly rejected',
    () async {
      final random = Random(47);
      final rgb = im.Image(width: 1600, height: 1800, numChannels: 3);
      for (final p in rgb) {
        p.r = random.nextInt(256);
        p.g = random.nextInt(256);
        p.b = random.nextInt(256);
      }
      final path = File('${tmp.path}/noise.jpg')
        ..writeAsBytesSync(im.encodeJpg(rgb, quality: 92));
      final high = await makeCappedPdf(ScanInput([path.path], 8000000));
      final low = await makeCappedPdf(ScanInput([path.path], 1200000));
      expect(high.bytes.length, greaterThan(1200000));
      expect(low.bytes.length, lessThanOrEqualTo(1200000));
      await expectLater(
        makeCappedPdf(ScanInput([path.path, path.path], 100000)),
        throwsA(isA<PdfLimitException>()),
      );
    },
  );

  test(
    'transparent PNG is converted to opaque white and invalid files are rejected',
    () {
      final png = im.Image(width: 240, height: 300, numChannels: 4);
      final src = File('${tmp.path}/transparent.png')
        ..writeAsBytesSync(im.encodePng(png));
      final out = File('${tmp.path}/normalized.jpg');
      normalizePickedPage((src.path, out.path));
      final white = im.decodeJpg(out.readAsBytesSync())!.getPixel(10, 10);
      expect(white.r, greaterThan(240));
      expect(white.g, greaterThan(240));
      expect(white.b, greaterThan(240));
      final bad = File('${tmp.path}/bad.jpg')..writeAsBytesSync(Uint8List(20));
      expect(
        () => normalizePickedPage((bad.path, out.path)),
        throwsFormatException,
      );
    },
  );

  test('guide sample set paths resolve and have bilingual content', () {
    final guides =
        jsonDecode(File('assets/guides.json').readAsStringSync()) as List;
    expect(guides, hasLength(6));
    expect(guides.expand((g) => g['checks'] as List), hasLength(21));
    final pages = guides.expand((g) => g['pages'] as List).toList();
    expect(pages, hasLength(15));
    for (final p in pages) {
      expect(p['en'], isNotEmpty);
      expect(p['ar'], isNotEmpty);
      expect(File(p['path'] as String).existsSync(), isTrue);
    }
  });
}
