import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'free_tier.dart';
import 'pdf_engine.dart';

final pickProvider = Provider<ImagePicker>((ref) => ImagePicker());
final draftProvider = NotifierProvider<Draft, List<String>>(Draft.new);
final cacheProvider = Provider<Future<Directory> Function()>(
  (_) => getTemporaryDirectory,
);
final guidesProvider = FutureProvider<List<Guide>>(
  (_) async =>
      (jsonDecode(await rootBundle.loadString('assets/guides.json')) as List)
          .cast<Map<String, dynamic>>()
          .map(Guide.fromJson)
          .toList(),
);

class Guide {
  const Guide(this.id, this.en, this.ar, this.url, this.checks, this.pages);
  factory Guide.fromJson(Map<String, dynamic> m) => Guide(
    m['id'] as String,
    m['en'] as String,
    m['ar'] as String,
    m['url'] as String?,
    (m['checks'] as List).cast<Map<String, dynamic>>(),
    (m['pages'] as List).cast<Map<String, dynamic>>(),
  );
  final String id, en, ar;
  final String? url;
  final List<Map<String, dynamic>> checks, pages;
  String label(bool arLocale) => arLocale ? ar : en;
}

class Draft extends Notifier<List<String>> {
  Directory? _dir;
  final _thumbs = <String, Uint8List>{};
  Uint8List? thumb(String path) => _thumbs[path];
  var _serial = 0;
  @override
  List<String> build() => const [];

  Future<void> clearPriorSessions() async {
    final root = await ref.read(cacheProvider)();
    // Startup only. If the OS killed the last session, remove its work directory.
    await for (final item in root.list(followLinks: false)) {
      if (item is Directory &&
          item.uri.pathSegments
              .where((s) => s.isNotEmpty)
              .last
              .startsWith('roidnet_pdf_draft_') &&
          item.path != _dir?.path) {
        try {
          await item.delete(recursive: true);
        } on FileSystemException {
          /* Cache is still managed by the OS. */
        }
      }
    }
  }

  Future<Directory> _create() async =>
      (await ref.read(cacheProvider)()).createTemp('roidnet_pdf_draft_');
  String _page(Directory d) => '${d.path}/page-${++_serial}.jpg';

  Future<int> add(List<XFile> picked) async {
    final maxMore = PdfSettings.maxPages - state.length;
    var invalid = 0;
    final additions = <String>[];
    if (picked.isEmpty || maxMore <= 0) return invalid;
    final dir = _dir ??= await _create();
    for (final x in picked) {
      try {
        if (additions.length == maxMore) continue;
        final target = _page(dir);
        _thumbs[target] = await compute(normalizePickedPage, (x.path, target));
        additions.add(target);
      } catch (_) {
        invalid++;
      } finally {
        await _removePickerCacheCopy(x);
      }
    }
    state = [...state, ...additions];
    return invalid;
  }

  Future<void> _removePickerCacheCopy(XFile x) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final root = await ref.read(cacheProvider)();
      final path = File(x.path).absolute.path;
      // The mobile image_picker returns app-owned temporary files, not originals.
      if (path.startsWith('${root.absolute.path}${Platform.pathSeparator}')) {
        await File(path).delete();
      }
    } on FileSystemException {
      /* Picker cache may already have been removed. */
    }
  }

  Future<void> replaceWith(Guide guide) async {
    final next = await _create();
    final paths = <String>[];
    final stagedThumbs = <String, Uint8List>{};
    try {
      for (final p in guide.pages) {
        final bytes = await rootBundle.load(p['path'] as String);
        final f = File(_page(next));
        await f.writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        stagedThumbs[f.path] = bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
        paths.add(f.path);
      }
      if (_dir != null) await _dir!.delete(recursive: true);
    } catch (_) {
      await next.delete(recursive: true);
      rethrow;
    }
    _dir = next;
    ref.read(pageAllowanceProvider.notifier).reset();
    _thumbs
      ..clear()
      ..addAll(stagedThumbs);
    state = List.unmodifiable(paths);
  }

  Future<String> cacheExport(String name, List<int> bytes) async {
    final dir = _dir ??= await _create();
    final file = await File('${dir.path}/$name')
        .writeAsBytes(bytes, flush: true);
    return file.path;
  }

  void move(int from, int to) {
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= state.length ||
        to >= state.length) {
      return;
    }
    final next = [...state];
    next.insert(to, next.removeAt(from));
    state = next;
  }

  Future<void> replacePage(int i, Uint8List bytes) async {
    final path = state[i];
    await File(path).writeAsBytes(bytes, flush: true);
    _thumbs[path] = await compute(pageThumbnail, path);
    state = [...state];
  }

  Future<void> remove(int i) async {
    await File(state[i]).delete();
    _thumbs.remove(state[i]);
    state = [...state]..removeAt(i);
  }

  Future<void> clear() async {
    if (_dir != null && await _dir!.exists()) {
      await _dir!.delete(recursive: true);
    }
    _dir = null;
    ref.read(pageAllowanceProvider.notifier).reset();
    _thumbs.clear();
    state = const [];
  }
}
