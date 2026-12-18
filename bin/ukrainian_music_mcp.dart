import 'package:mcp_dart/mcp_dart.dart' show StdioServerTransport;
import 'package:ukr_music_mcp/ukr_music_mcp.dart';

/// Entry point: an MCP server over stdio. Nothing may be printed to stdout.
Future<void> main() async {
  final gateway = HttpGateway();
  final mb = MusicBrainzClient(gateway);
  final service = MusicService(
    mb: mb,
    lb: ListenBrainzClient(gateway),
    wiki: WikipediaClient(gateway),
  );
  await buildServer(service).connect(StdioServerTransport());
}
