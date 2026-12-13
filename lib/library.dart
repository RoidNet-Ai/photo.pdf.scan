import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// A file the user kept. The PDF is copied into the app's own documents folder
/// the moment an export succeeds, so the list survives the system cache being
/// cleared and the temp draft going away.
class SavedDocument {
  const SavedDocument({
    required this.id,
    required this.name,
    required this.path,
    required this.pages,
    required this.bytes,
    required this.savedAt,
  });

  factory SavedDocument.fromJson(Map<String, Object?> m) => SavedDocument(
    id: m['id']! as String,
    name: m['name']! as String,
    path: m['path']! as String,
    pages: (m['pages']! as num).toInt(),
    bytes: (m['bytes']! as num).toInt(),
    savedAt: DateTime.parse(m['savedAt']! as String),
  );

  final String id, name, path;
  final int pages, bytes;
  final DateTime savedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'pages': pages,
    'bytes': bytes,
    'savedAt': savedAt.toIso8601String(),
  };
}

/// The documents folder. Overridden in tests with a temp directory, which is
/// how the store is exercised without the platform channel.
final libraryDirProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/documents');
  },
);

final libraryProvider = AsyncNotifierProvider<Library, List<SavedDocument>>(
  Library.new,
);

/// An index of kept documents beside the files themselves. The index is the
/// only thing the list reads, so opening the screen costs one small read; the
/// PDFs are only touched when one is opened or removed.
///
/// A record whose file has gone is dropped on load rather than shown as a row
/// that fails when tapped: people delete files in their own file manager, and
/// the app should follow the disk rather than argue with it.
class Library extends AsyncNotifier<List<SavedDocument>> {
  Future<Directory> Function() get _dirFn => ref.read(libraryDirProvider);

  @override
  Future<List<SavedDocument>> build() async => _read();

  File _index(Directory dir) => File('${dir.path}/index.json');

  Future<List<SavedDocument>> _read() async {
    final dir = await _dirFn();
    if (!dir.existsSync()) return const [];
    final index = _index(dir);
    if (!index.existsSync()) return const [];
    final kept = <SavedDocument>[];
    var recorded = 0;
    try {
      final raw = jsonDecode(await index.readAsString()) as List;
      recorded = raw.length;
      for (final item in raw) {
        final doc = SavedDocument.fromJson((item as Map).cast());
        if (File(doc.path).existsSync()) kept.add(doc);
      }
    } catch (_) {
      // A damaged index is not worth losing sleep over: the files are still
      // there and a rebuild is one export away.
      return const [];
    }
    kept.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    // Drop what the disk no longer has, once, so the list stops offering it.
    if (kept.length != recorded) await _write(dir, kept);
    return kept;
  }

  Future<void> _write(Directory dir, List<SavedDocument> docs) async {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    await _index(dir).writeAsString(
      jsonEncode([for (final d in docs) d.toJson()]),
      flush: true,
    );
  }

  /// Copies the finished file into the library and records it. Returns the
  /// record so a caller can name the file it just kept.
  Future<SavedDocument> keep({
    required File source,
    required String name,
    required int pages,
    required int bytes,
  }) async {
    final dir = await _dirFn();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final savedAt = DateTime.now();
    final id = '${savedAt.microsecondsSinceEpoch}';
    // The name the user chose stays the name they see; the id keeps two files
    // with the same name apart on disk.
    final file = File('${dir.path}/$id-$name');
    await source.copy(file.path);
    final doc = SavedDocument(
      id: id,
      name: name,
      path: file.path,
      pages: pages,
      bytes: bytes,
      savedAt: savedAt,
    );
    final next = [doc, ...state.value ?? await _read()];
    await _write(dir, next);
    state = AsyncData(next);
    return doc;
  }

  /// Renames a kept document. The file keeps the id in front of its name so two
  /// documents can still share a name on disk; what the user sees is the name
  /// they typed.
  Future<SavedDocument> rename(SavedDocument doc, String name) async {
    final clean = name.trim().replaceAll(RegExp(r'[/\\]'), '-');
    final withSuffix = clean.toLowerCase().endsWith('.pdf')
        ? clean
        : '$clean.pdf';
    final dir = await _dirFn();
    final file = File(doc.path);
    final target = File('${dir.path}/${doc.id}-$withSuffix');
    if (file.existsSync()) await file.rename(target.path);
    final renamed = SavedDocument(
      id: doc.id,
      name: withSuffix,
      path: target.path,
      pages: doc.pages,
      bytes: doc.bytes,
      savedAt: doc.savedAt,
    );
    final next = [
      for (final d in state.value ?? await _read())
        if (d.id == doc.id) renamed else d,
    ];
    await _write(dir, next);
    state = AsyncData(next);
    return renamed;
  }

  Future<void> remove(SavedDocument doc) async {
    final file = File(doc.path);
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {
        // A file that cannot be deleted still leaves the list: the row is what
        // the user asked to be rid of.
      }
    }
    final dir = await _dirFn();
    final next = [
      for (final d in state.value ?? await _read())
        if (d.id != doc.id) d,
    ];
    await _write(dir, next);
    state = AsyncData(next);
  }
}
