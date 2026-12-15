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

  test('PDF and preview contain the identical ordered JPEGs and stay under the byte cap', () async {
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
  });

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

  test('transparent PNG is converted to opaque white and invalid files are rejected', () {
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
  });

  test('the promised page count never exceeds what the app can hold', () {
    // 300 KB per page, measured from the worst page the engine produced.
    expect(pagesForCap(1 * PdfSettings.mbBytes), 3);
    expect(pagesForCap(2 * PdfSettings.mbBytes), 6);
    expect(pagesForCap(5 * PdfSettings.mbBytes), 16);
    expect(pagesForCap(10 * PdfSettings.mbBytes), PdfSettings.maxPages);
    expect(pagesLimitedByCount(5 * PdfSettings.mbBytes), isFalse);
    expect(pagesLimitedByCount(10 * PdfSettings.mbBytes), isTrue);
  });

  test('the app never writes text of its own into the PDF', () async {
    // The practice footers belong to the sample pages themselves. The output must
    // carry the pictures only, so nothing the app draws can sit over a scan.
    final result = await makeCappedPdf(
      ScanInput([
        '$sample/visa-1.jpg',
        '$sample/visa-2.jpg',
        '$sample/visa-3.jpg',
      ], 800000),
    );
    final pdf = latin1.decode(result.bytes);
    expect(pdf, isNot(contains('/Font')));
    expect(pdf, isNot(contains('/Annots')));
  });

  test('the saved file name says the day, the time and the page count', () {
    expect(
      pdfFileName(DateTime(2026, 3, 7, 9, 5), 3),
      'scan-2026-03-07-0905-3p.pdf',
    );
    expect(
      pdfFileName(DateTime(2026, 12, 13, 2, 15), 12),
      'scan-2026-12-13-0215-12p.pdf',
    );
  });

  test(
    'each PDF page takes the picture shape, so no white band is left',
    () async {
      final result = await makeCappedPdf(
        ScanInput([
          '$sample/visa-1.jpg',
          '$sample/visa-2.jpg',
          '$sample/visa-3.jpg',
        ], 800000),
      );
      final pdf = latin1.decode(result.bytes);
      final boxes = RegExp(r'/MediaBox ?\[0 0 ([\d.]+) ([\d.]+)\]')
          .allMatches(pdf)
          .map((m) => (double.parse(m.group(1)!), double.parse(m.group(2)!)))
          .toList();
      expect(boxes, hasLength(3));
      for (var i = 0; i < 3; i++) {
        final (w, h) = pageSize(result.pages[i]);
        final (boxW, boxH) = boxes[i];
        expect(boxW, closeTo(w / h * boxH, 1.0));
        expect(boxH / boxW, closeTo(h / w, 0.02));
      }
    },
  );

  test('page format clamps extreme shapes but keeps ordinary ones exact', () {
    final portrait = pageFormatFor(1200, 1600);
    expect(portrait.height / portrait.width, closeTo(4 / 3, 0.001));
    final landscape = pageFormatFor(1600, 1200);
    expect(landscape.width / landscape.height, closeTo(4 / 3, 0.001));
    final strip = pageFormatFor(4000, 200);
    expect(strip.height / strip.width, greaterThan(0.39));
  });

  test('page tools rotate a quarter and paint white over a stroke', () {
    final dark = im.Image(width: 400, height: 600, numChannels: 3);
    im.fill(dark, color: im.ColorRgb8(20, 20, 20));
    final jpg = Uint8List.fromList(im.encodeJpg(dark, quality: 90));

    final rotated = im.decodeJpg(rotateQuarter(jpg))!;
    expect(rotated.width, 600);
    expect(rotated.height, 400);

    final erased = im.decodeJpg(
      eraseStrokes((jpg, [0.2, 0.5, 0.8, 0.5], 0.06)),
    )!;
    expect(erased.width, 400);
    final overStroke = erased.getPixel(200, 300);
    expect(overStroke.r, greaterThan(240));
    expect(overStroke.g, greaterThan(240));
    final away = erased.getPixel(200, 40);
    expect(away.r, lessThan(60));
    expect(away.g, lessThan(60));

    final file = File('${tmp.path}/page.jpg')..writeAsBytesSync(jpg);
    final thumb = im.decodeJpg(pageThumbnail(file.path))!;
    expect(thumb.width, lessThanOrEqualTo(160));
    final (bytes, w, h) = loadPage(file.path);
    expect(bytes, hasLength(jpg.length));
    expect((w, h), (400, 600));
    expect(PdfSettings.maxPages, 30);
  });

  test(
    'enhance turns a dim photo of a page into white paper and black ink',
    () {
      // A photo taken indoors: the paper is grey and the ink is washed out.
      final dim = im.Image(width: 400, height: 600, numChannels: 3);
      im.fill(dim, color: im.ColorRgb8(186, 183, 178));
      for (var y = 40; y < 560; y += 40) {
        im.drawLine(
          dim,
          x1: 40,
          y1: y,
          x2: 360,
          y2: y,
          color: im.ColorRgb8(96, 92, 88),
          thickness: 6,
        );
      }
      final before = Uint8List.fromList(im.encodeJpg(dim, quality: 92));
      final enhanced = enhancePage(before);
      final after = im.decodeJpg(enhanced)!;
      if (const bool.fromEnvironment('VISUAL_QA')) {
        File('/downloads/enhance-before.png')
            .writeAsBytesSync(im.encodePng(im.decodeJpg(before)!));
        File('/downloads/enhance-after.png')
            .writeAsBytesSync(im.encodePng(after));
      }

      expect(after.width, 400);
      expect(after.height, 600);
      int luma(im.Pixel p) => (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;

      // Paper away from any line.
      final paperBefore = luma(im.decodeJpg(before)!.getPixel(200, 20));
      final paperAfter = luma(after.getPixel(200, 20));
      expect(paperBefore, lessThan(200), reason: 'the sample really is dim');
      expect(paperAfter, greaterThan(238));

      // Ink on a line.
      final inkBefore = luma(im.decodeJpg(before)!.getPixel(200, 40));
      final inkAfter = luma(after.getPixel(200, 40));
      expect(inkAfter, lessThan(45));
      expect(
        paperAfter - inkAfter,
        greaterThan(paperBefore - inkBefore),
        reason: 'the page must separate paper from ink more than it did',
      );
    },
  );

  test('enhance recovers a real page photographed in bad light', () {
    // Take a real sample page and make it look like a photo taken under a
    // warm, dim lamp: darker overall and tinted. The text must come back.
    final real = im.decodeJpg(File('$sample/iqama-1.jpg').readAsBytesSync())!;
    final dim = im.Image.from(real);
    for (final p in dim) {
      p
        ..r = (p.r * 0.62 + 22).round().clamp(0, 255)
        ..g = (p.g * 0.60 + 20).round().clamp(0, 255)
        ..b = (p.b * 0.55 + 12).round().clamp(0, 255);
    }
    final before = Uint8List.fromList(im.encodeJpg(dim, quality: 92));
    final after = im.decodeJpg(enhancePage(before))!;
    if (const bool.fromEnvironment('VISUAL_QA')) {
      File('/downloads/real-before.png')
          .writeAsBytesSync(im.encodePng(im.decodeJpg(before)!));
      File('/downloads/real-after.png').writeAsBytesSync(im.encodePng(after));
    }
    int luma(im.Pixel p) => (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;
    // A patch of paper near the top of the page.
    var sumBefore = 0, sumAfter = 0;
    final beforeImg = im.decodeJpg(before)!;
    for (var y = 4; y < 24; y++) {
      for (var x = 4; x < 24; x++) {
        sumBefore += luma(beforeImg.getPixel(x, y));
        sumAfter += luma(after.getPixel(x, y));
      }
    }
    expect(sumBefore ~/ 400, lessThan(215));
    expect(sumAfter ~/ 400, greaterThan(sumBefore ~/ 400));

    // Paper has to come out neutral. A first version of this filter stretched
    // the channels together and turned a warm photo into a yellow page; only
    // the colour spread catches that, brightness never does.
    var r = 0, g = 0, b = 0;
    for (var y = 4; y < 24; y++) {
      for (var x = 4; x < 24; x++) {
        final p = after.getPixel(x, y);
        r += p.r.round();
        g += p.g.round();
        b += p.b.round();
      }
    }
    final spread = [r, g, b].reduce(max) ~/ 400 - [r, g, b].reduce(min) ~/ 400;
    expect(
      spread,
      lessThan(14),
      reason: 'paper must be neutral, not tinted, after enhancing',
    );
  });

  test('crop to page drops the desk around the sheet', () {
    // A sheet of paper on a dark desk, with unequal margins.
    final scene = im.Image(width: 500, height: 700, numChannels: 3);
    im.fill(scene, color: im.ColorRgb8(45, 42, 40));
    im.fillRect(
      scene,
      x1: 60,
      y1: 120,
      x2: 439,
      y2: 619,
      color: im.ColorRgb8(246, 244, 240),
    );
    final jpg = Uint8List.fromList(im.encodeJpg(scene, quality: 92));
    final cropped = im.decodeJpg(cropToPage(jpg))!;
    expect(cropped.width, closeTo(380, 12));
    expect(cropped.height, closeTo(500, 12));
    // The corner is paper, not desk.
    expect(cropped.getPixel(4, 4).r, greaterThan(200));
  });

  test('crop to page on a real page photographed on a desk', () {
    // A real sample page laid on a dark desk with a wide margin, the way a
    // photo of a document actually arrives.
    final page = im.decodeJpg(File('$sample/iqama-1.jpg').readAsBytesSync())!;
    final desk = im.Image(width: 900, height: 1200, numChannels: 3);
    im.fill(desk, color: im.ColorRgb8(48, 45, 42));
    im.compositeImage(
      desk,
      im.copyResize(page, width: 620),
      dstX: 140,
      dstY: 190,
    );
    final before = Uint8List.fromList(im.encodeJpg(desk, quality: 92));
    final after = im.decodeJpg(cropToPage(before))!;
    if (const bool.fromEnvironment('VISUAL_QA')) {
      File('/downloads/crop-before.png')
          .writeAsBytesSync(im.encodePng(im.decodeJpg(before)!));
      File('/downloads/crop-after.png').writeAsBytesSync(im.encodePng(after));
    }
    expect(after.width, closeTo(620, 20));
    expect(after.height, lessThan(1200));
    // The corner of the result is the sheet, not the desk.
    expect(after.getPixel(6, 6).r, greaterThan(180));
  });

  test('straighten finds the angle a page is off by and levels it', () {
    // Lines of ink, then the whole page turned four degrees, the way a phone
    // held in one hand turns it.
    final page = im.Image(width: 600, height: 800, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(248, 248, 246));
    for (var y = 80; y < 720; y += 40) {
      im.fillRect(
        page,
        x1: 60,
        y1: y,
        x2: 540,
        y2: y + 7,
        color: im.ColorRgb8(40, 40, 40),
      );
    }
    final tilted = im.copyRotate(
      page,
      angle: 4,
      interpolation: im.Interpolation.nearest,
    );
    final jpg = Uint8List.fromList(im.encodeJpg(tilted, quality: 92));
    final found = detectSkewDegrees(jpg);
    expect(
      found.abs(),
      closeTo(4, 1.0),
      reason: 'the page is four degrees off, and the search found $found',
    );
    // The test is the property, not the sign convention: after straightening,
    // the page reads as level.
    final levelled = straightenPage(jpg);
    expect(levelled, isNot(equals(jpg)), reason: 'it must actually rotate');
    final after = detectSkewDegrees(levelled);
    expect(
      after.abs(),
      lessThan(1.0),
      reason: 'the straightened page still reads $after degrees off',
    );

    // A straight page is left exactly as it came.
    final straight = Uint8List.fromList(im.encodeJpg(page, quality: 92));
    expect(detectSkewDegrees(straight).abs(), lessThan(0.6));
    expect(straightenPage(straight), same(straight));
  });

  test('black and white leaves only paper and ink', () {
    final page = im.Image(width: 200, height: 300, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(210, 206, 200));
    im.fillRect(
      page,
      x1: 20,
      y1: 140,
      x2: 180,
      y2: 152,
      color: im.ColorRgb8(120, 116, 112),
    );
    final jpg = Uint8List.fromList(im.encodeJpg(page, quality: 92));
    final bw = im.decodeJpg(blackAndWhite(jpg))!;
    final paperPixel = bw.getPixel(10, 10);
    final inkPixel = bw.getPixel(100, 146);
    expect(paperPixel.r, greaterThan(240));
    expect(inkPixel.r, lessThan(15));
    // Almost nothing in between. The page is stored as JPEG, so a few pixels
    // beside a hard edge ring; the point is that the grey mid-tone is gone.
    var pure = 0, counted = 0;
    for (final p in bw) {
      final value = p.r.round();
      counted++;
      if (value <= 12 || value >= 243) pure++;
    }
    expect(
      pure / counted,
      greaterThan(0.9),
      reason: 'a black-and-white page is paper and ink, not grey',
    );
  });

  test('a hidden row leaves no text in the produced PDF', () async {
    // The whole point of hiding a line is that the words leave the file. A
    // white rectangle over a live text layer would be a curtain, not a
    // redaction: selectable, copyable, extractable. This proves the file has
    // no text layer at all and that the covered pixels are white.
    final source = File('$sample/iqama-1.jpg').readAsBytesSync();
    final box = inkRowAt((source, 0.42));
    final hidden = hideBands((source, box));
    final visible = File('${tmp.path}/visible.jpg')..writeAsBytesSync(source);
    final covered = File('${tmp.path}/covered.jpg')..writeAsBytesSync(hidden);

    final result = await makeCappedPdf(
      ScanInput([visible.path, covered.path], 6 * 1000 * 1000),
    );
    // Written beside the test's own inputs. An absolute path here would only
    // work on the machine that owns that folder: this line passed locally and
    // failed the CI job, which skipped the emulator run.
    File('${tmp.path}/redaction-proof.pdf').writeAsBytesSync(result.bytes);
    if (const bool.fromEnvironment('VISUAL_QA')) {
      File('/downloads/redaction-proof.pdf').writeAsBytesSync(result.bytes);
    }
    final pdf = latin1.decode(result.bytes, allowInvalid: true);
    // No font resource at all, and none of the words that were on the page.
    // The word check is weak on its own (a real text layer would store glyph
    // ids, not words), so the real proof is pdftotext on the written file; the
    // font check is what a text layer cannot do without.
    expect(
      pdf.contains('/Font'),
      isFalse,
      reason: 'a font resource means the PDF carries a text layer',
    );
    for (final word in ['Names', 'fictional', 'DEMO', 'البيانات']) {
      expect(
        pdf.contains(word),
        isFalse,
        reason: '"$word" is in the PDF bytes, so the hidden text survived',
      );
    }
    // The covered page's row is paper, and the visible page still has its ink.
    final coveredImage = im.decodeJpg(hidden)!;
    final row = ((box[0] + box[1]) / 2 * coveredImage.height).round();
    var bright = 0;
    for (var x = 0; x < coveredImage.width; x++) {
      if (coveredImage.getPixel(x, row).r > 235) bright++;
    }
    expect(bright, greaterThan(coveredImage.width * 0.95));
    expect(result.bytes.length, lessThan(6 * 1000 * 1000));
  });

  test('crop to page leaves a page it cannot find alone', () {
    final flat = im.Image(width: 200, height: 300, numChannels: 3);
    im.fill(flat, color: im.ColorRgb8(240, 240, 240));
    final jpg = Uint8List.fromList(im.encodeJpg(flat, quality: 92));
    final same = im.decodeJpg(cropToPage(jpg))!;
    expect((same.width, same.height), (200, 300));
  });

  test('one tap covers a whole line box and no pixel of its ink survives', () {
    // Two lines of text, each a block of ink, with clear paper between them.
    final page = im.Image(width: 400, height: 800, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(250, 250, 250));
    void line(int top, int bottom) => im.fillRect(
      page,
      x1: 40,
      y1: top,
      x2: 360,
      y2: bottom,
      color: im.ColorRgb8(30, 30, 30),
    );
    line(200, 216); // the row the finger lands on
    line(500, 516); // a row that must survive
    final jpg = Uint8List.fromList(im.encodeJpg(page, quality: 95));

    final box = inkRowAt((jpg, 208 / 800));
    final top = box[0], bottom = box[1];
    expect(
      top * 800,
      lessThanOrEqualTo(200 - 4),
      reason: 'the box starts above the ink',
    );
    expect(
      bottom * 800,
      greaterThanOrEqualTo(216 + 4),
      reason: 'the box ends below the ink',
    );

    final hidden = im.decodeJpg(hideBands((jpg, box)))!;
    // Not one dark pixel may be left where the row's ink was.
    for (var y = 198; y <= 218; y++) {
      for (var x = 40; x <= 360; x++) {
        expect(
          hidden.getPixel(x, y).r,
          greaterThan(235),
          reason: 'ink survived at ($x, $y): the redaction is a lie',
        );
      }
    }
    expect(
      hidden.getPixel(200, 508).r,
      lessThan(80),
      reason: 'the row below is untouched',
    );
  });

  test('four edits cost one encode, not four', () {
    // A page of fine stripes: detail that a chain of re-encodes would soften.
    final page = im.Image(width: 600, height: 800, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(250, 250, 250));
    for (var y = 0; y < 800; y += 6) {
      im.fillRect(
        page,
        x1: 0,
        y1: y,
        x2: 599,
        y2: y + 2,
        color: im.ColorRgb8(20, 20, 20),
      );
    }
    final source = Uint8List.fromList(im.encodeJpg(page, quality: 95));

    // Replayed from the original: four quarter turns back to where it started.
    const ops = [
      EditOp(editRotate),
      EditOp(editRotate),
      EditOp(editRotate),
      EditOp(editRotate),
    ];
    final replayed = im.decodeJpg(applyEdits((source, ops)))!;

    // The old way: each step decoded and re-encoded the previous result.
    var chained = source;
    for (var i = 0; i < 4; i++) {
      chained = rotateQuarter(chained);
    }
    final chainedImage = im.decodeJpg(chained)!;

    // Fidelity against the picture before it was ever encoded. Ringing from
    // repeated JPEG passes can look like sharpness, so compare to the source.
    double error(im.Image image) {
      var total = 0.0;
      var counted = 0;
      for (var y = 100; y < image.height - 100; y++) {
        for (var x = 100; x < image.width - 100; x++) {
          total += (image.getPixel(x, y).r - page.getPixel(x, y).r).abs();
          counted++;
        }
      }
      return total / counted;
    }

    expect(
      error(replayed),
      lessThan(error(chainedImage)),
      reason:
          'replaying from the original must stay closer to the capture '
          'than a chain of re-encodes: replay ${error(replayed)}, '
          'chain ${error(chainedImage)}',
    );
  });

  test('a tap on paper covers a band rather than the whole page', () {
    final page = im.Image(width: 300, height: 600, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(248, 248, 248));
    final jpg = Uint8List.fromList(im.encodeJpg(page, quality: 95));
    final box = inkRowAt((jpg, 0.5));
    final top = box[0], bottom = box[1];
    expect(bottom - top, lessThan(0.25));
    expect(bottom - top, greaterThan(0.01));
  });

  test('a hidden row leaves the page border whole', () {
    // A photographed document carries its own frame: two vertical rules running
    // the full height. A band that spans the page slices them, and the gap sits
    // level with the row that was removed, which is the one thing a redaction
    // must not do.
    final page = im.Image(width: 400, height: 800, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(250, 250, 250));
    for (final x in [30, 31, 368, 369]) {
      im.fillRect(
        page,
        x1: x,
        y1: 10,
        x2: x,
        y2: 789,
        color: im.ColorRgb8(20, 20, 20),
      );
    }
    im.fillRect(
      page,
      x1: 60,
      y1: 400,
      x2: 340,
      y2: 416,
      color: im.ColorRgb8(20, 20, 20),
    );
    final jpg = Uint8List.fromList(im.encodeJpg(page, quality: 95));

    final box = inkRowAt((jpg, 408 / 800));
    final hidden = im.decodeJpg(hideBands((jpg, box)))!;

    for (var y = 400; y <= 416; y++) {
      for (var x = 60; x <= 340; x++) {
        expect(
          hidden.getPixel(x, y).r,
          greaterThan(235),
          reason: 'ink survived at ($x, $y): the redaction is a lie',
        );
      }
    }
    final top = (box[0] * 800).round(), bottom = (box[1] * 800).round();
    for (var y = top; y <= bottom; y++) {
      for (final x in [30, 31, 368, 369]) {
        expect(
          hidden.getPixel(x, y).r,
          lessThan(120),
          reason:
              'the page border was cut at ($x, $y), level with the '
              'removed row',
        );
      }
    }
  });

  test('a page with no rules gets a band as wide as its ink, not its width', () {
    // Text on a blank sheet, a receipt or a handwritten note: no dark column
    // runs the page height, so there is no margin to find. The band must still
    // be the row's own width rather than falling back to the whole page.
    final page = im.Image(width: 400, height: 800, numChannels: 3);
    im.fill(page, color: im.ColorRgb8(250, 250, 250));
    im.fillRect(
      page,
      x1: 120,
      y1: 400,
      x2: 280,
      y2: 416,
      color: im.ColorRgb8(30, 30, 30),
    );
    final jpg = Uint8List.fromList(im.encodeJpg(page, quality: 95));

    final box = inkRowAt((jpg, 408 / 800));
    expect(
      box[2],
      greaterThan(0.1),
      reason: 'the band starts inside the page, not at its edge',
    );
    expect(
      box[3],
      lessThan(0.9),
      reason: 'the band stops inside the page, not at its edge',
    );

    final hidden = im.decodeJpg(hideBands((jpg, box)))!;
    for (var y = 400; y <= 416; y++) {
      for (var x = 120; x <= 280; x++) {
        expect(
          hidden.getPixel(x, y).r,
          greaterThan(235),
          reason: 'ink survived at ($x, $y)',
        );
      }
    }
    expect(
      hidden.getPixel(20, 408).r,
      greaterThan(235),
      reason: 'the paper left of the band is untouched',
    );
  });

  test(
    'enhance leaves a page with no contrast alone instead of blowing it out',
    () {
      final flat = im.Image(width: 200, height: 300, numChannels: 3);
      im.fill(flat, color: im.ColorRgb8(200, 200, 200));
      final before = Uint8List.fromList(im.encodeJpg(flat, quality: 92));
      final after = im.decodeJpg(enhancePage(before))!;
      final value = after.getPixel(100, 150).r;
      expect(value, inInclusiveRange(185, 215));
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
