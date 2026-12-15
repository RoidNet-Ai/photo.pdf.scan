import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_pdf_scan/library.dart';

void main() {
  late Directory tmp;
  late ProviderContainer container;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('scanner-library');
    container = ProviderContainer(
      overrides: [libraryDirProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  });

  Future<File> source(String name, int bytes) async {
    final f = File('${tmp.path}/src-$name');
    await f.writeAsBytes(List<int>.filled(bytes, 7));
    return f;
  }

  test('keeping a file copies it in and lists it newest first', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final first = await library.keep(
      source: await source('a.pdf', 100),
      name: 'first.pdf',
      pages: 2,
      bytes: 100,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = await library.keep(
      source: await source('b.pdf', 200),
      name: 'second.pdf',
      pages: 5,
      bytes: 200,
    );
    expect(File(first.path).existsSync(), isTrue);
    expect(File(first.path).lengthSync(), 100);
    final list = container.read(libraryProvider).value!;
    expect([for (final d in list) d.name], ['second.pdf', 'first.pdf']);
    expect(list.first.pages, 5);
    expect(list.first.bytes, 200);
    expect(list.first.id, second.id);
  });

  test('two files with the same name do not overwrite each other', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final a = await library.keep(
      source: await source('a.pdf', 10),
      name: 'scan.pdf',
      pages: 1,
      bytes: 10,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final b = await library.keep(
      source: await source('b.pdf', 20),
      name: 'scan.pdf',
      pages: 1,
      bytes: 20,
    );
    expect(a.path, isNot(b.path));
    expect(File(a.path).existsSync(), isTrue);
    expect(File(b.path).existsSync(), isTrue);
    expect(container.read(libraryProvider).value, hasLength(2));
  });

  test('the index survives a restart', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    await library.keep(
      source: await source('a.pdf', 10),
      name: 'kept.pdf',
      pages: 3,
      bytes: 10,
    );
    final second = ProviderContainer(
      overrides: [libraryDirProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(second.dispose);
    final reloaded = await second.read(libraryProvider.future);
    expect([for (final d in reloaded) d.name], ['kept.pdf']);
    expect(reloaded.single.pages, 3);
  });

  test(
    'a record whose file has gone is dropped, and the index follows',
    () async {
      final library = container.read(libraryProvider.notifier);
      await container.read(libraryProvider.future);
      final kept = await library.keep(
        source: await source('a.pdf', 10),
        name: 'gone.pdf',
        pages: 1,
        bytes: 10,
      );
      await File(kept.path).delete();
      final second = ProviderContainer(
        overrides: [libraryDirProvider.overrideWithValue(() async => tmp)],
      );
      addTearDown(second.dispose);
      expect(await second.read(libraryProvider.future), isEmpty);
      final raw = jsonDecode(
        await File('${tmp.path}/index.json').readAsString(),
      );
      expect(raw, isEmpty);
    },
  );

  test('renaming keeps the id on disk and the name the user typed', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final kept = await library.keep(
      source: await source('a.pdf', 10),
      name: 'scan-2026-12-13.pdf',
      pages: 2,
      bytes: 10,
    );
    final renamed = await library.rename(kept, '  إقامة  ');
    expect(renamed.name, 'إقامة.pdf');
    expect(renamed.id, kept.id);
    expect(File(renamed.path).existsSync(), isTrue);
    expect(File(kept.path).existsSync(), isFalse);
    expect(renamed.path, contains(kept.id));
    final listed = container.read(libraryProvider).value!;
    expect([for (final d in listed) d.name], ['إقامة.pdf']);
    expect(listed.single.pages, 2);
  });

  test('a renamed document survives a restart', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final kept = await library.keep(
      source: await source('a.pdf', 10),
      name: 'old.pdf',
      pages: 1,
      bytes: 10,
    );
    await library.rename(kept, 'new');
    final second = ProviderContainer(
      overrides: [libraryDirProvider.overrideWithValue(() async => tmp)],
    );
    addTearDown(second.dispose);
    final reloaded = await second.read(libraryProvider.future);
    expect([for (final d in reloaded) d.name], ['new.pdf']);
    expect(File(reloaded.single.path).existsSync(), isTrue);
  });

  test('a name cannot escape the documents folder', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final kept = await library.keep(
      source: await source('a.pdf', 10),
      name: 'a.pdf',
      pages: 1,
      bytes: 10,
    );
    final renamed = await library.rename(kept, '../../etc/passwd');
    expect(renamed.path, startsWith(tmp.path));
    expect(renamed.name.contains('/'), isFalse);
    expect(File(renamed.path).existsSync(), isTrue);
  });

  test('removing a document deletes the file and the record', () async {
    final library = container.read(libraryProvider.notifier);
    await container.read(libraryProvider.future);
    final kept = await library.keep(
      source: await source('a.pdf', 10),
      name: 'bye.pdf',
      pages: 1,
      bytes: 10,
    );
    await library.remove(kept);
    expect(File(kept.path).existsSync(), isFalse);
    expect(container.read(libraryProvider).value, isEmpty);
  });

  test('a damaged index is empty rather than fatal', () async {
    await File('${tmp.path}/index.json').writeAsString('not json');
    final docs = await container.read(libraryProvider.future);
    expect(docs, isEmpty);
  });
}
