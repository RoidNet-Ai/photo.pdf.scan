import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

/// What the viewer needs from a PDF, with no plugin in the way. The real one
/// rasterises through pdfx; the tests use a fake, because a native rasteriser
/// cannot run in a widget test and a viewer that is only exercised on a phone
/// is a viewer nobody has checked.
abstract class PdfPageSource {
  Future<int> pageCount(File file);
  Future<Uint8List> renderPage(File file, int page);
}

/// pdfx 2.11.1, published 2026-11-27, with Android, iOS, web, macOS and Windows
/// platforms. Chosen over pdf_render, whose last release was August 2024, and
/// over the commercial viewer packages, which would put a licence key in a
/// local-only app.
class PdfxSource implements PdfPageSource {
  const PdfxSource();

  @override
  Future<int> pageCount(File file) async {
    final doc = await pdfx.PdfDocument.openFile(file.path);
    try {
      return doc.pagesCount;
    } finally {
      await doc.close();
    }
  }

  @override
  Future<Uint8List> renderPage(File file, int page) async {
    final doc = await pdfx.PdfDocument.openFile(file.path);
    try {
      final pdfPage = await doc.getPage(pdfxPageNumber(page));
      try {
        // Twice the page box: a phone screen at 2x wants roughly that, and a
        // page rendered at 1x looks soft on every device sold today.
        final image = await pdfPage.render(
          width: pdfPage.width * 2,
          height: pdfPage.height * 2,
          format: pdfx.PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        if (image == null) {
          throw StateError('page $page rendered empty');
        }
        return image.bytes;
      } finally {
        await pdfPage.close();
      }
    } finally {
      await doc.close();
    }
  }
}

/// pdfx numbers pages from one, this app from zero. Getting this wrong renders
/// nothing at all and throws, which is what the first device run showed; the
/// conversion lives here so a test can hold it.
int pdfxPageNumber(int zeroBased) => zeroBased + 1;

final pdfSourceProvider = Provider<PdfPageSource>((_) => const PdfxSource());

/// The pages held in memory while reading: the one on screen and its
/// neighbours, nothing else. A twenty-page document must not cost twenty
/// bitmaps, and a page the reader has moved away from is not coming back in the
/// next second.
class PageCache {
  PageCache({this.radius = 1});
  final int radius;
  final _pages = <int, Uint8List>{};

  Iterable<int> get pages => _pages.keys;

  Uint8List? operator [](int page) => _pages[page];

  /// Records a rendered page. What is kept is decided by the page on screen,
  /// not by the page being stored: warming a neighbour must not evict the other
  /// neighbour.
  void put(int page, Uint8List bytes, {required int around}) {
    _pages[page] = bytes;
    final keep = {
      for (var p = around - radius; p <= around + radius; p++)
        if (p >= 0) p,
    };
    _pages.removeWhere((p, _) => !keep.contains(p));
  }

  bool holds(int page) => _pages.containsKey(page);

  void clear() => _pages.clear();
}

/// The reader's position and the cache together, so a test can drive the
/// position without a rasteriser and still check what was kept.
class PdfReaderState {
  PdfReaderState({required this.source, required this.file, this.radius = 1})
    : cache = PageCache(radius: radius);

  final PdfPageSource source;
  final File file;
  final int radius;
  final PageCache cache;

  int? pageCount;
  int page = 0;

  Future<int> load() async {
    pageCount = await source.pageCount(file);
    return pageCount!;
  }

  /// Shows [page], rendering it if it is not already in the cache, and warms
  /// the neighbours so turning a page is instant when the reader does it.
  Future<Uint8List> show(int page) async {
    final count = pageCount ?? await load();
    final target = page.clamp(0, count == 0 ? 0 : count - 1);
    this.page = target;
    final cached = cache[target];
    if (cached != null) {
      unawaited(_warm(target, count));
      return cached;
    }
    final bytes = await source.renderPage(file, target);
    cache.put(target, bytes, around: target);
    unawaited(_warm(target, count));
    return bytes;
  }

  Future<void> _warm(int page, int count) async {
    for (var p = page - radius; p <= page + radius; p++) {
      if (p < 0 || p >= count || p == page || cache.holds(p)) continue;
      try {
        cache.put(p, await source.renderPage(file, p), around: page);
      } catch (_) {
        // A neighbour that will not render is not the reader's problem until
        // they turn to it.
      }
    }
  }
}
