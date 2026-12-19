import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/http/disk_cache.dart';

void main() {
  late Directory temp;
  var clock = DateTime.utc(2026, 12, 19, 12);

  final uriA = Uri.parse('https://musicbrainz.org/ws/2/artist/a?fmt=json');
  final uriB = Uri.parse('https://musicbrainz.org/ws/2/artist/b?fmt=json');

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ukr_music_cache_test');
    clock = DateTime.utc(2026, 12, 19, 12);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  DiskCache cache([Directory? dir]) => DiskCache(dir ?? temp, now: () => clock);

  File fileFor(Uri uri) => File(
      '${temp.path}${Platform.pathSeparator}${DiskCache.fileNameFor(uri)}');

  test('fnv1a64Hex matches reference vectors', () {
    expect(fnv1a64Hex(''), 'cbf29ce484222325');
    expect(fnv1a64Hex('a'), 'af63dc4c8601ec8c');
  });

  test('fileNameFor is stable and ends with .json', () {
    final name = DiskCache.fileNameFor(uriA);
    expect(DiskCache.fileNameFor(uriA), name);
    expect(name, endsWith('.json'));
    expect(name, hasLength(21));
    expect(DiskCache.fileNameFor(uriB), isNot(name));
  });

  test('write then read returns the body', () async {
    await cache().write(uriA, {'name': 'Океан Ельзи'});
    expect(await cache().read(uriA), {'name': 'Океан Ельзи'});
  });

  test('read returns null after TTL', () async {
    await cache().write(uriA, {'x': 1});
    clock = clock.add(const Duration(days: 8));
    expect(await cache().read(uriA), isNull);
  });

  test('read returns null when stored url differs', () async {
    fileFor(uriA).writeAsStringSync(jsonEncode({
      'url': uriB.toString(),
      'fetched_at': clock.toIso8601String(),
      'body': {'x': 1},
    }));
    expect(await cache().read(uriA), isNull);
    expect(fileFor(uriA).existsSync(), isTrue); // someone else's entry stays
  });

  test('corrupt file is a miss and gets deleted', () async {
    fileFor(uriA).writeAsStringSync('{"url":');
    expect(await cache().read(uriA), isNull);
    expect(fileFor(uriA).existsSync(), isFalse);
  });

  test('write to an unwritable location does not throw', () async {
    final notADir = File('${temp.path}${Platform.pathSeparator}plain.txt')
      ..writeAsStringSync('x');
    final broken = cache(Directory(notADir.path));
    await broken.write(uriA, {'x': 1});
    expect(await broken.read(uriA), isNull);
  });

  test('prune deletes expired and unreadable files only', () async {
    await cache().write(uriA, {'fresh': true});
    clock = clock.subtract(const Duration(days: 10));
    await cache().write(uriB, {'old': true});
    clock = clock.add(const Duration(days: 10));
    File('${temp.path}${Platform.pathSeparator}junk.json')
        .writeAsStringSync('not json');

    expect(await cache().prune(), 2);
    expect(fileFor(uriA).existsSync(), isTrue);
    expect(fileFor(uriB).existsSync(), isFalse);
  });

  test('prune of a missing folder returns 0', () async {
    final missing = Directory('${temp.path}${Platform.pathSeparator}nope');
    expect(await cache(missing).prune(), 0);
  });

  test('defaultCacheDirectory follows env rules', () {
    expect(
      defaultCacheDirectory({'LOCALAPPDATA': r'C:\Users\x\AppData\Local'},
              isWindows: true)
          ?.path,
      r'C:\Users\x\AppData\Local\ukrainian-music-mcp\cache',
    );
    expect(
      defaultCacheDirectory({'USERPROFILE': r'C:\Users\x'}, isWindows: true)
          ?.path,
      r'C:\Users\x\AppData\Local\ukrainian-music-mcp\cache',
    );
    expect(
      defaultCacheDirectory({'XDG_CACHE_HOME': '/xdg', 'HOME': '/home/x'},
              isWindows: false)
          ?.path,
      '/xdg/ukrainian-music-mcp',
    );
    expect(
      defaultCacheDirectory({'HOME': '/home/x'}, isWindows: false)?.path,
      '/home/x/.cache/ukrainian-music-mcp',
    );
    expect(
      defaultCacheDirectory(
              {'UKR_MUSIC_MCP_CACHE_DIR': '/custom', 'HOME': '/home/x'},
              isWindows: false)
          ?.path,
      '/custom',
    );
    expect(
      defaultCacheDirectory(
          {'UKR_MUSIC_MCP_NO_DISK_CACHE': '1', 'HOME': '/home/x'},
          isWindows: false),
      isNull,
    );
    expect(defaultCacheDirectory({}, isWindows: false), isNull);
  });

  test('write leaves no temp files behind, even when writes overlap', () async {
    await Future.wait([
      cache().write(uriA, {'n': 1}),
      cache().write(uriA, {'n': 2}),
      cache().write(uriB, {'n': 3}),
    ]);
    final names = temp.listSync().map((e) => e.uri.pathSegments.last);
    expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
    expect(await cache().read(uriA), anyOf({'n': 1}, {'n': 2}));
  });

  test('file with invalid UTF-8 is a miss and gets deleted', () async {
    fileFor(uriA).writeAsBytesSync([0xff, 0xfe, 0x00, 0x7b]);
    expect(await cache().read(uriA), isNull);
    expect(fileFor(uriA).existsSync(), isFalse);
  });

  test('prune removes invalid UTF-8 files', () async {
    File('${temp.path}${Platform.pathSeparator}bad.json')
        .writeAsBytesSync([0xff, 0xfe]);
    expect(await cache().prune(), 1);
  });

  test('prune removes old temp files and keeps fresh ones', () async {
    final old = File('${temp.path}${Platform.pathSeparator}x.json.1.a.tmp')
      ..writeAsStringSync('{')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 2)));
    final fresh = File('${temp.path}${Platform.pathSeparator}y.json.1.b.tmp')
      ..writeAsStringSync('{');
    expect(await cache().prune(), 1);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
  });
}
