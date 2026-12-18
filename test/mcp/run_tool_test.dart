import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart' show CallToolResult, TextContent;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/http/http_gateway.dart';
import 'package:ukr_music_mcp/src/mcp/server.dart';

String _text(CallToolResult result) =>
    (result.content.single as TextContent).text;

void main() {
  test('runTool returns structuredContent and JSON text on success', () async {
    final result = await runTool(() async => {
          'status': 'ok',
          'artists': [
            {'name': 'Okean Elzy'},
          ],
        });
    expect(result.isError, isFalse);
    expect(result.structuredContent, {
      'status': 'ok',
      'artists': [
        {'name': 'Okean Elzy'},
      ],
    });
    expect(jsonDecode(_text(result)), result.structuredContent);
  });

  test('runTool maps UpstreamException to isError with service name', () async {
    final result = await runTool(
      () async => throw const UpstreamException('musicbrainz', 503, 'busy'),
    );
    expect(result.isError, isTrue);
    expect(_text(result),
        contains('musicbrainz is unavailable right now (HTTP 503)'));
  });

  test('runTool says network error when there is no status', () async {
    final result = await runTool(
      () async => throw const UpstreamException('wikipedia', null, 'offline'),
    );
    expect(_text(result), contains('(network error)'));
  });

  test('runTool maps missing argument to a readable error', () async {
    final result = await runTool(
      () async => throw ArgumentError('Missing required argument "artist".'),
    );
    expect(result.isError, isTrue);
    expect(_text(result), 'Missing required argument "artist".');
  });

  test('runTool maps unexpected error to isError', () async {
    final result = await runTool(() async => throw StateError('boom'));
    expect(result.isError, isTrue);
    expect(_text(result), contains('boom'));
  });
}
