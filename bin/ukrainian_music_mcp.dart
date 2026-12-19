import 'dart:async';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart' show StdioServerTransport;
import 'package:ukr_music_mcp/ukr_music_mcp.dart';

/// Entry point: an MCP server over stdio. Nothing may be printed to stdout.
Future<void> main() async {
  final cacheDir = defaultCacheDirectory(
    Platform.environment,
    isWindows: Platform.isWindows,
  );
  final diskCache = cacheDir == null ? null : DiskCache(cacheDir);
  log(cacheDir == null ? 'disk cache: off' : 'disk cache: ${cacheDir.path}');
  if (diskCache != null) unawaited(diskCache.prune());

  final gateway = HttpGateway(diskCache: diskCache);
  final mb = MusicBrainzClient(gateway);
  final service = MusicService(
    mb: mb,
    lb: ListenBrainzClient(gateway),
    wiki: WikipediaClient(gateway),
  );
  await buildServer(service).connect(StdioServerTransport());
}
