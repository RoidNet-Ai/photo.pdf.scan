import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class ScanInput {
  const ScanInput(this.paths, this.limit);
  final List<String> paths;
  final int limit;
}

class PdfResult {
  const PdfResult(this.bytes, this.pages, this.heavyCompression);
  final Uint8List bytes;
  // Exact JPEGs embedded in the PDF, in the same page order.
  final List<Uint8List> pages;
  final bool heavyCompression;
}

class PdfLimitException implements Exception {
  const PdfLimitException();
}

/// How many steps the onboarding has. The step eyebrow says "of {total}" and
/// takes this number, so the copy cannot claim a different count.
const onboardingSteps = 4;

abstract final class PdfSettings {
  static const maxPages = 30;
  static const sourceMaxEdge = 2700;
  static const inputMaxBytes = 28 * 1000 * 1000;
  static const maxPixels = 24 * 1000 * 1000;
  static const mbBytes = 1000 * 1000;
  static const minMb = 0.1;
  static const maxMb = 25.0;
  // Order favours text detail over lowering resolution first.
  static const profiles = [
    // A single page keeps the full detail of the normalised capture; the cap
    // walks down this ladder only when it has to.
    (2700, 88),
    (2400, 88),
    (2400, 73),
    (2100, 72),
    (1800, 70),
    (1600, 65),
    (1450, 60),
    (1300, 54),
    (1200, 48),
  ];
}

im.Image _decode(Uint8List bytes) {
  final decoder = im.findDecoderForData(bytes);
  if (decoder is! im.JpegDecoder && decoder is! im.PngDecoder) {
    throw const FormatException('Unsupported image');
  }
  final info = decoder!.startDecode(bytes);
  if (info == null || info.width * info.height > PdfSettings.maxPixels) {
    throw const FormatException('Unreadable or oversized image');
  }
  final source = decoder.decodeFrame(0);
  if (source == null) throw const FormatException('Unreadable image');
  return im.bakeOrientation(source);
}

im.Image _resample(im.Image source, int maxEdge) {
  if (math.max(source.width, source.height) <= maxEdge) return source;
  return im.copyResize(
    source,
    width: source.width >= source.height ? maxEdge : null,
    height: source.height > source.width ? maxEdge : null,
    interpolation: im.Interpolation.average,
  );
}

Uint8List _whiteJpeg(im.Image source, int quality) {
  // Use an opaque white background for PNGs with transparency. Do not copy EXIF.
  final rgb = im.Image(
    width: source.width,
    height: source.height,
    numChannels: 3,
  );
  im.fill(rgb, color: im.ColorRgb8(255, 255, 255));
  im.compositeImage(rgb, source);
  return im.encodeJpg(rgb, quality: quality);
}

Uint8List normalizePickedPage((String, String) paths) {
  final original = File(paths.$1);
  if (original.lengthSync() > PdfSettings.inputMaxBytes) {
    throw const FormatException('Image file too large');
  }
  final ready = _resample(
    _decode(original.readAsBytesSync()),
    PdfSettings.sourceMaxEdge,
  );
  File(paths.$2).writeAsBytesSync(_whiteJpeg(ready, 94), flush: true);
  return _whiteJpeg(_resample(ready, 160), 82);
}

/// 90 degrees clockwise, keeping the page's pixels and quality.
Uint8List rotateQuarter(Uint8List jpeg) =>
    _whiteJpeg(_rotateImage(_decode(jpeg)), 94);

im.Image _rotateImage(im.Image page) => im.copyRotate(page, angle: 90);

/// Makes a photographed page read like a scan: the paper goes to white and
/// the ink to black. Each colour channel is stretched between its own ink and
/// paper levels, so a page shot under a warm lamp comes out neutral instead of
/// turning yellow, and a flat page with nothing to stretch is left alone.
Uint8List enhancePage(Uint8List jpeg) =>
    _whiteJpeg(_enhanceImage(_decode(jpeg)), 92);

im.Image _enhanceImage(im.Image page) {
  final rgb = page.convert(format: im.Format.uint8, numChannels: 3);
  final src = Uint8List.fromList(rgb.toUint8List());
  final pixels = src.length ~/ 3;
  if (pixels == 0) return page;

  final hist = List.generate(3, (_) => List<int>.filled(256, 0));
  for (var i = 0; i + 2 < src.length; i += 3) {
    hist[0][src[i]]++;
    hist[1][src[i + 1]]++;
    hist[2][src[i + 2]]++;
  }
  int level(List<int> channel, double fraction) {
    final target = (pixels * fraction).round();
    var seen = 0;
    for (var value = 0; value < 256; value++) {
      seen += channel[value];
      if (seen >= target) return value;
    }
    return 255;
  }

  final luts = <List<int>>[];
  for (final channel in hist) {
    final ink = level(channel, 0.02);
    final paper = level(channel, 0.98);
    luts.add(
      List<int>.generate(256, (value) {
        if (paper - ink < 10) return value; // Nothing to stretch here.
        final t = ((value - ink) / (paper - ink)).clamp(0.0, 1.0);
        // A gentle S keeps the mid-tones while paper and ink reach the ends.
        final curved = t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t);
        return (curved * 255).round();
      }),
    );
  }
  for (var i = 0; i + 2 < src.length; i += 3) {
    src[i] = luts[0][src[i]];
    src[i + 1] = luts[1][src[i + 1]];
    src[i + 2] = luts[2][src[i + 2]];
  }
  return im.Image.fromBytes(
    width: rgb.width,
    height: rgb.height,
    bytes: src.buffer,
    numChannels: 3,
    order: im.ChannelOrder.rgb,
  );
}

/// How far the page is off level, in degrees, positive meaning the ink rows
/// run downhill to the right. A document's lines are horizontal, so the angle
/// that makes the rows of dark pixels line up sharpest is the angle it is off
/// by. The search is deliberately small: a page photographed by hand is tilted
/// a few degrees, not ninety.
double detectSkewDegrees(Uint8List jpeg) =>
    detectSkewOnImage(_decode(jpeg));

double detectSkewOnImage(im.Image page) {
  final small = im.copyResize(page, width: 400);
  final rgb = small.convert(format: im.Format.uint8, numChannels: 3);
  final src = rgb.toUint8List();
  final width = rgb.width, height = rgb.height;
  if (width < 20 || height < 20) return 0;
  var sum = 0;
  final luma = Uint8List(width * height);
  for (var i = 0; i < width * height; i++) {
    final value =
        (src[i * 3] * 299 + src[i * 3 + 1] * 587 + src[i * 3 + 2] * 114) ~/ 1000;
    luma[i] = value;
    sum += value;
  }
  final threshold = ((sum / (width * height)) * 0.85).round();

  double sharpness(double degrees) {
    final slope = math.tan(degrees * math.pi / 180);
    final bins = List<double>.filled(height + width, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (luma[y * width + x] >= threshold) continue;
        final bin = (y + (x - width / 2) * slope).round() + width ~/ 2;
        if (bin >= 0 && bin < bins.length) bins[bin] += 1;
      }
    }
    var score = 0.0;
    for (final value in bins) {
      score += value * value;
    }
    return score;
  }

  var best = 0.0, bestScore = -1.0;
  for (var degrees = -6.0; degrees <= 6.0; degrees += 0.5) {
    final score = sharpness(degrees);
    if (score > bestScore) {
      bestScore = score;
      best = degrees;
    }
  }
  return best;
}

/// A black-and-white copy: every pixel becomes paper or ink, nothing between.
/// The cut sits at the page's own paper level, so a dim page and a bright one
/// both come out as clean text, and the file gets much smaller.
Uint8List blackAndWhite(Uint8List jpeg) =>
    _whiteJpeg(_blackWhiteImage(_decode(jpeg)), 92);

im.Image _blackWhiteImage(im.Image page) {
  final rgb = page.convert(format: im.Format.uint8, numChannels: 3);
  final src = rgb.toUint8List();
  final total = rgb.width * rgb.height;
  if (total == 0) return page;
  final hist = List<int>.filled(256, 0);
  final luma = Uint8List(total);
  for (var i = 0; i < total; i++) {
    final value =
        (src[i * 3] * 299 + src[i * 3 + 1] * 587 + src[i * 3 + 2] * 114) ~/ 1000;
    luma[i] = value;
    hist[value]++;
  }
  var seen = 0, paper = 255;
  for (var v = 0; v < 256; v++) {
    seen += hist[v];
    if (seen >= total * 0.9) {
      paper = v;
      break;
    }
  }
  final cut = (paper * 0.72).round();
  for (var i = 0; i < total; i++) {
    final value = luma[i] < cut ? 0 : 255;
    src[i * 3] = value;
    src[i * 3 + 1] = value;
    src[i * 3 + 2] = value;
  }
  return im.Image.fromBytes(
    width: rgb.width,
    height: rgb.height,
    bytes: src.buffer,
    numChannels: 3,
    order: im.ChannelOrder.rgb,
  );
}

/// Levels a page that was photographed at an angle. A page already within half
/// a degree is left alone: rotating it would soften the text for no gain.
Uint8List straightenPage(Uint8List jpeg) {
  final angle = detectSkewDegrees(jpeg);
  if (angle.abs() < 0.5) return jpeg;
  return _whiteJpeg(_straightenImage(_decode(jpeg), angle), 94);
}

im.Image _straightenImage(im.Image page, double angle) => im.copyRotate(
  page,
  angle: -angle,
  interpolation: im.Interpolation.linear,
);

/// One step of an edit, kept so a page can be rebuilt from its original bytes
/// in a single encode. Re-encoding at every step loses a little detail each
/// time, and nobody notices until they zoom into the small print.
class EditOp {
  const EditOp(this.kind, [this.values = const []]);
  final String kind;
  final List<double> values;
}

const editRotate = 'rotate';
const editEnhance = 'enhance';
const editCrop = 'crop';
const editStraighten = 'straighten';
const editBlackWhite = 'blackWhite';
const editBands = 'bands';
const editStrokes = 'strokes';

/// Applies every edit to the original bytes in order and encodes once.
Uint8List applyEdits((Uint8List, List<EditOp>) input) {
  final (source, ops) = input;
  var page = _decode(source);
  for (final op in ops) {
    page = switch (op.kind) {
      editRotate => _rotateImage(page),
      editEnhance => _enhanceImage(page),
      editCrop => _cropImage(page),
      editStraighten => _straightenImage(page, op.values.first),
      editBlackWhite => _blackWhiteImage(page),
      editBands => _bandsImage(page, op.values),
      editStrokes => _strokesImage(page, op.values, 0.055),
      _ => page,
    };
  }
  return _whiteJpeg(page, 94);
}

/// Crops the page to the sheet, dropping the desk, the hand and the shadow
/// around it. Rows and columns count as page when most of them are as bright
/// as the paper; a page with no clear edge is returned untouched rather than
/// cut down to nothing.
Uint8List cropToPage(Uint8List jpeg) =>
    _whiteJpeg(_cropImage(_decode(jpeg)), 94);

im.Image _cropImage(im.Image page) {
  final rgb = page.convert(format: im.Format.uint8, numChannels: 3);
  final src = rgb.toUint8List();
  final width = rgb.width, height = rgb.height;
  if (width < 8 || height < 8) return page;

  final hist = List<int>.filled(256, 0);
  final total = width * height;
  for (var i = 0; i + 2 < src.length; i += 3) {
    hist[(src[i] * 299 + src[i + 1] * 587 + src[i + 2] * 114) ~/ 1000]++;
  }
  var seen = 0, paper = 255;
  for (var v = 0; v < 256; v++) {
    seen += hist[v];
    if (seen >= total * 0.9) {
      paper = v;
      break;
    }
  }
  final bright = (paper * 0.75).round();
  bool isBright(int i) =>
      (src[i] * 299 + src[i + 1] * 587 + src[i + 2] * 114) ~/ 1000 >= bright;

  bool rowIsPage(int y) {
    var hits = 0;
    for (var x = 0; x < width; x++) {
      if (isBright((y * width + x) * 3)) hits++;
    }
    return hits * 2 > width;
  }

  bool columnIsPage(int x) {
    var hits = 0;
    for (var y = 0; y < height; y++) {
      if (isBright((y * width + x) * 3)) hits++;
    }
    return hits * 2 > height;
  }

  var top = 0;
  while (top < height && !rowIsPage(top)) {
    top++;
  }
  var bottom = height - 1;
  while (bottom > top && !rowIsPage(bottom)) {
    bottom--;
  }
  var left = 0;
  while (left < width && !columnIsPage(left)) {
    left++;
  }
  var right = width - 1;
  while (right > left && !columnIsPage(right)) {
    right--;
  }
  if (top >= bottom || left >= right) return page;
  final cropWidth = right - left + 1, cropHeight = bottom - top + 1;
  // A crop that throws away most of the picture is more likely a misread than
  // a sheet on a desk, so leave the page alone.
  if (cropWidth < width * 0.3 || cropHeight < height * 0.3) {
    return page;
  }
  return im.copyCrop(
    page,
    x: left,
    y: top,
    width: cropWidth,
    height: cropHeight,
  );
}

/// The vertical extent of the ink block that contains [y] (0..1), already
/// widened by a margin. Covering this box hides a whole line: its Arabic label,
/// its English line and the space between them. A fixed-height band leaves the
/// tops of the glyphs showing, which is a redaction that lies about itself.
/// The line box under a tap, as fractions of the page: top, bottom, left and
/// right. The box is as wide as the row's own ink, never the full page: a band
/// that runs to both edges of a photographed document erases a slice of its
/// border, and a gap in the border points at the one row that was removed.
List<double> inkRowAt((Uint8List, double) input) {
  final (jpeg, y) = input;
  final page = _decode(jpeg);
  final rgb = page.convert(format: im.Format.uint8, numChannels: 3);
  final src = rgb.toUint8List();
  final width = rgb.width, height = rgb.height;
  if (width == 0 || height == 0) return [0, 1];

  final hist = List<int>.filled(256, 0);
  for (var i = 0; i + 2 < src.length; i += 3) {
    hist[(src[i] * 299 + src[i + 1] * 587 + src[i + 2] * 114) ~/ 1000]++;
  }
  var seen = 0, paper = 255;
  final total = width * height;
  for (var v = 0; v < 256; v++) {
    seen += hist[v];
    if (seen >= total * 0.9) {
      paper = v;
      break;
    }
  }
  final inkBelow = (paper * 0.78).round();
  bool rowHasInk(int row) {
    final base = row * width * 3;
    for (var x = 0; x < width; x++) {
      final i = base + x * 3;
      if ((src[i] * 299 + src[i + 1] * 587 + src[i + 2] * 114) ~/ 1000 <
          inkBelow) {
        return true;
      }
    }
    return false;
  }

  int lum(int i) =>
      (src[i] * 299 + src[i + 1] * 587 + src[i + 2] * 114) ~/ 1000;

  // Columns dark down most of the page are the document's own rules, not the
  // row's text. The band has to leave them alone.
  final darkPerColumn = List<int>.filled(width, 0);
  for (var row = 0; row < height; row++) {
    final base = row * width * 3;
    for (var x = 0; x < width; x++) {
      if (lum(base + x * 3) < inkBelow) darkPerColumn[x]++;
    }
  }
  final ruleRun = (height * 0.5).round();
  bool isRule(int x) => darkPerColumn[x] >= ruleRun;

  final tap = (y.clamp(0.0, 1.0) * height).round().clamp(0, height - 1);
  var top = tap, bottom = tap;
  if (rowHasInk(tap)) {
    while (top > 0 && rowHasInk(top - 1)) {
      top--;
    }
    while (bottom < height - 1 && rowHasInk(bottom + 1)) {
      bottom++;
    }
  }
  // A block taller than a quarter of the page is not a line: it is a dark
  // photograph, a shadow or a table. Cover a band around the tap instead.
  if (!rowHasInk(tap) || bottom - top > height * 0.25) {
    final half = (height * 0.035).round();
    top = tap - half;
    bottom = tap + half;
  }
  final margin = ((bottom - top) * 0.35).round().clamp(6, height ~/ 6);
  top = (top - margin).clamp(0, height - 1);
  bottom = (bottom + margin).clamp(0, height - 1);

  // The content margin: inside the outermost rules, or the page itself when the
  // document has no frame.
  var contentLeft = 0, contentRight = width - 1;
  for (var x = 0; x < width ~/ 2; x++) {
    if (isRule(x)) contentLeft = x + 2;
  }
  for (var x = width - 1; x > width ~/ 2; x--) {
    if (isRule(x)) contentRight = x - 2;
  }
  if (contentRight - contentLeft < width ~/ 4) {
    contentLeft = 0;
    contentRight = width - 1;
  }

  // How wide the row's own ink is, ignoring the rules it runs between.
  var left = width, right = -1;
  for (var x = contentLeft; x <= contentRight; x++) {
    if (isRule(x)) continue;
    for (var row = top; row <= bottom; row++) {
      if (lum((row * width + x) * 3) < inkBelow) {
        if (x < left) left = x;
        if (x > right) right = x;
        break;
      }
    }
  }
  final padX = ((bottom - top) * 0.35).round().clamp(6, width ~/ 6);
  if (right < left) {
    left = contentLeft;
    right = contentRight;
  } else {
    left = (left - padX).clamp(contentLeft, contentRight);
    right = (right + padX).clamp(contentLeft, contentRight);
  }
  return [top / height, bottom / height, left / width, right / width];
}

/// Covers a band for each box. [boxes] are flat groups of four fractions: top,
/// bottom, left and right, as [inkRowAt] returns them.
Uint8List hideBands((Uint8List, List<double>) input) {
  final (bytes, boxes) = input;
  return _whiteJpeg(_bandsImage(_decode(bytes), boxes), 92);
}

im.Image _bandsImage(im.Image page, List<double> boxes) {
  if (boxes.length < 4) return page;
  final white = im.ColorRgb8(255, 255, 255);
  for (var i = 0; i + 3 < boxes.length; i += 4) {
    final top = (boxes[i] * page.height).round().clamp(0, page.height - 1);
    final bottom =
        (boxes[i + 1] * page.height).round().clamp(top, page.height - 1);
    final left = (boxes[i + 2] * page.width).round().clamp(0, page.width - 1);
    final right =
        (boxes[i + 3] * page.width).round().clamp(left, page.width - 1);
    im.fillRect(
      page,
      x1: left,
      y1: top,
      x2: right,
      y2: bottom,
      color: white,
    );
  }
  return page;
}

/// Paints opaque white over the strokes. Strokes are [x0,y0,x1,y1,...] in 0..1.
Uint8List eraseStrokes((Uint8List, List<double>, double) input) {
  final (bytes, flat, radius) = input;
  return _whiteJpeg(_strokesImage(_decode(bytes), flat, radius), 92);
}

im.Image _strokesImage(im.Image page, List<double> flat, double radius) {
  final thickness = (radius * page.width).round().clamp(4, 400);
  final white = im.ColorRgb8(255, 255, 255);
  for (var i = 0; i + 3 < flat.length; i += 4) {
    im.drawLine(
      page,
      x1: (flat[i] * page.width).round(),
      y1: (flat[i + 1] * page.height).round(),
      x2: (flat[i + 2] * page.width).round(),
      y2: (flat[i + 3] * page.height).round(),
      color: white,
      thickness: thickness,
      antialias: true,
    );
  }
  return page;
}

/// Pixel size from the JPEG header, without decoding the whole page.
(int, int) pageSize(Uint8List bytes) {
  final decoder = im.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (info == null) throw const FormatException('Unreadable image');
  return (info.width, info.height);
}

/// Page bytes plus the decoded size, for the editor's overlay geometry.
(Uint8List, int, int) loadPage(String path) {
  final bytes = File(path).readAsBytesSync();
  final page = _decode(bytes);
  return (bytes, page.width, page.height);
}

Uint8List pageThumbnail(String path) {
  final ready = _decode(File(path).readAsBytesSync());
  return _whiteJpeg(_resample(ready, 160), 82);
}

/// The page takes the picture's own shape at A4 width, so a scan fills its page
/// instead of sitting in a white band. Reviewers of the big scanners complain
/// about exactly those bands. Narrow or very tall pictures are clamped to a
/// printable range.
const double _a4Short = 595.28;
const double _a4Long = 841.89;

PdfPageFormat pageFormatFor(int width, int height) {
  final tall = height >= width;
  final pageWidth = tall ? _a4Short : _a4Long;
  final pageHeight = pageWidth * height / width;
  final clamped = pageHeight.clamp(pageWidth * 0.4, _a4Long * 2).toDouble();
  return PdfPageFormat(pageWidth, clamped, marginAll: 0);
}

Future<PdfResult> _encodePdf(List<String> paths, int profile) async {
  final (edge, quality) = PdfSettings.profiles[profile];
  final pdf = pw.Document(creator: 'RoidNet', compress: true);
  final jpegPages = <Uint8List>[];
  for (final path in paths) {
    final source = _decode(File(path).readAsBytesSync());
    final scaled = _resample(source, edge);
    final jpeg = _whiteJpeg(scaled, quality);
    jpegPages.add(jpeg);
    final image = pw.MemoryImage(jpeg);
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormatFor(scaled.width, scaled.height),
        build: (_) => pw.Image(image, fit: pw.BoxFit.contain),
      ),
    );
  }
  return PdfResult(await pdf.save(), jpegPages, profile >= 4);
}

Future<PdfResult> makeCappedPdf(ScanInput input) async {
  if (input.paths.isEmpty ||
      input.paths.length > PdfSettings.maxPages ||
      input.limit < (PdfSettings.mbBytes * PdfSettings.minMb).round() ||
      input.limit > PdfSettings.mbBytes * PdfSettings.maxMb) {
    throw const FormatException('Invalid export request');
  }
  // Profile byte counts can vary by content. Every returned candidate is measured
  // after writing the entire PDF; no output is ever estimated or padded.
  final len = PdfSettings.profiles.length;
  var first = 0;
  var last = len - 1;
  final high = await _encodePdf(input.paths, first);
  if (high.bytes.length <= input.limit) return high;
  var best = await _encodePdf(input.paths, last);
  if (best.bytes.length > input.limit) throw const PdfLimitException();
  while (last - first > 1) {
    final mid = (first + last) ~/ 2;
    final result = await _encodePdf(input.paths, mid);
    if (result.bytes.length <= input.limit) {
      best = result;
      last = mid;
    } else {
      first = mid;
    }
  }
  return best;
}

double? parseLimit(String text) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  var normalized = text
      .trim()
      .replaceAll('٫', '.')
      .replaceAll(',', '.')
      .replaceAll('،', '.');
  for (var n = 0; n < 10; n++) {
    normalized = normalized
        .replaceAll(arabic[n], '$n')
        .replaceAll(persian[n], '$n');
  }
  if (!RegExp(r'^(?:\d+(?:\.\d{0,3})?|\.\d{1,3})$').hasMatch(normalized)) {
    return null;
  }
  final value = double.tryParse(normalized);
  return value != null &&
          value >= PdfSettings.minMb &&
          value <= PdfSettings.maxMb
      ? value
      : null;
}

/// A name a person can recognise in their files app: the day, the time and how
/// many pages. Reviewers of the big scanners complain that their scans land with
/// names like IMG_20240101_1 that they cannot tell apart later.
String pdfFileName(DateTime when, int pages) {
  String two(int v) => v.toString().padLeft(2, '0');
  final date = '${when.year}-${two(when.month)}-${two(when.day)}';
  final time = '${two(when.hour)}${two(when.minute)}';
  return 'scan-$date-$time-${pages}p.pdf';
}

/// How many pages a size limit is promised to hold. Measured, not assumed: the
/// worst page I could produce, a dense photographed page, came down to 235 KB at
/// the lowest quality the app uses, so 300 KB leaves a margin. The count never
/// goes past the app's own page limit, and [pagesLimitedByCount] says when that
/// limit, not the size, is what stops a longer scan.
const int hintBytesPerPage = 300 * 1000;

int pagesForCap(int limitBytes) {
  final bySize = limitBytes ~/ hintBytesPerPage;
  return bySize < PdfSettings.maxPages ? bySize : PdfSettings.maxPages;
}

bool pagesLimitedByCount(int limitBytes) =>
    limitBytes ~/ hintBytesPerPage >= PdfSettings.maxPages;
