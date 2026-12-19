import 'dart:convert';
import 'dart:io';

import '../log.dart';

/// 64-bit FNV-1a hash of [input] (UTF-8) as 16 lowercase hex digits.
String fnv1a64Hex(String input) {
  var hash = -3750763034362895579; // 0xcbf29ce484222325 as a signed 64-bit int
  const prime = 0x100000001b3;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash *= prime; // wraps modulo 2^64 on the Dart VM
  }
  // Dart ints are signed, so print the two 32-bit halves separately.
  final high = (hash >> 32) & 0xFFFFFFFF;
  final low = hash & 0xFFFFFFFF;
  return high.toRadixString(16).padLeft(8, '0') +
      low.toRadixString(16).padLeft(8, '0');
}

/// Where the disk cache lives, or null when it is switched off.
///
/// `UKR_MUSIC_MCP_NO_DISK_CACHE=1` switches it off and
/// `UKR_MUSIC_MCP_CACHE_DIR` overrides the folder. Otherwise:
/// `%LOCALAPPDATA%\ukrainian-music-mcp\cache` on Windows,
/// `$XDG_CACHE_HOME/ukrainian-music-mcp` or `~/.cache/ukrainian-music-mcp`
/// elsewhere.
Directory? defaultCacheDirectory(
  Map<String, String> env, {
  required bool isWindows,
}) {
  if (env['UKR_MUSIC_MCP_NO_DISK_CACHE'] == '1') return null;
  String? nonEmpty(String? value) =>
      (value == null || value.trim().isEmpty) ? null : value;

  final override = nonEmpty(env['UKR_MUSIC_MCP_CACHE_DIR']);
  if (override != null) return Directory(override);

  if (isWindows) {
    final profile = nonEmpty(env['USERPROFILE']);
    final local = nonEmpty(env['LOCALAPPDATA']) ??
        (profile == null ? null : '$profile\\AppData\\Local');
    return local == null
        ? null
        : Directory('$local\\ukrainian-music-mcp\\cache');
  }
  final xdg = nonEmpty(env['XDG_CACHE_HOME']);
  if (xdg != null) return Directory('$xdg/ukrainian-music-mcp');
  final home = nonEmpty(env['HOME']);
  return home == null ? null : Directory('$home/.cache/ukrainian-music-mcp');
}

/// One JSON file per cached URL: `{url, fetched_at, body}`.
///
/// Never throws: any disk problem is logged and treated as a cache miss.
class DiskCache {
  DiskCache(
    this.dir, {
    this.ttl = const Duration(days: 7),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Directory dir;
  final Duration ttl;
  final DateTime Function() _now;

  static String fileNameFor(Uri uri) => '${fnv1a64Hex(uri.toString())}.json';

  File _fileFor(Uri uri) =>
      File('${dir.path}${Platform.pathSeparator}${fileNameFor(uri)}');

  /// The cached body for [uri], or null when missing, expired, unreadable
  /// or belonging to another URL (a hash collision).
  Future<Object?> read(Uri uri) async {
    final file = _fileFor(uri);
    try {
      if (!await file.exists()) return null;
      final Object? stored;
      try {
        stored = jsonDecode(await file.readAsString());
      } on FormatException {
        await _delete(file);
        return null;
      }
      if (stored is! Map) {
        await _delete(file);
        return null;
      }
      if (stored['url'] != uri.toString()) return null;
      final fetchedAt = DateTime.tryParse('${stored['fetched_at']}');
      if (fetchedAt == null) {
        await _delete(file);
        return null;
      }
      if (_now().difference(fetchedAt) >= ttl) return null;
      return stored['body'];
    } on FileSystemException catch (e) {
      log('disk cache read failed: $e');
      return null;
    }
  }

  /// Stores [body] for [uri] atomically (temp file, then rename).
  Future<void> write(Uri uri, Object? body) async {
    final file = _fileFor(uri);
    final temp = File('${file.path}.tmp');
    try {
      await dir.create(recursive: true);
      await temp.writeAsString(
        jsonEncode({
          'url': uri.toString(),
          'fetched_at': _now().toUtc().toIso8601String(),
          'body': body,
        }),
        flush: true,
      );
      await temp.rename(file.path);
    } on Exception catch (e) {
      log('disk cache write failed: $e');
      try {
        if (await temp.exists()) await temp.delete();
      } on Exception {
        // Nothing more to do.
      }
    }
  }

  /// Deletes expired or unreadable entries. Returns how many were deleted.
  Future<int> prune() async {
    var removed = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        if (await _isStale(entity) && await _delete(entity)) removed++;
      }
    } on FileSystemException catch (e) {
      log('disk cache prune failed: $e');
    }
    return removed;
  }

  Future<bool> _isStale(File file) async {
    try {
      final stored = jsonDecode(await file.readAsString());
      if (stored is! Map) return true;
      final fetchedAt = DateTime.tryParse('${stored['fetched_at']}');
      return fetchedAt == null || _now().difference(fetchedAt) >= ttl;
    } on FormatException {
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<bool> _delete(File file) async {
    try {
      await file.delete();
      return true;
    } on FileSystemException catch (e) {
      log('disk cache delete failed: $e');
      return false;
    }
  }
}
