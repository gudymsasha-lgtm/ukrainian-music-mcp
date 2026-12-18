@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/mcp/prompts.dart';
import 'package:ukr_music_mcp/src/mcp/resources.dart';
import 'package:ukr_music_mcp/src/mcp/server.dart';

/// Starts the real server over stdio and talks JSON-RPC to it.
void main() {
  late Process process;
  final stdoutLines = <String>[];
  final waiters = <int, Completer<Map<String, dynamic>>>{};

  Future<Map<String, dynamic>> request(
    int id,
    String method, [
    Map<String, Object?>? params,
  ]) {
    final completer = waiters.putIfAbsent(id, Completer.new);
    process.stdin.writeln(jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    }));
    return completer.future.timeout(const Duration(seconds: 90));
  }

  setUpAll(() async {
    process = await Process.start(
      Platform.resolvedExecutable,
      ['bin/ukrainian_music_mcp.dart'],
    );
    unawaited(process.stderr.drain<void>());
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      stdoutLines.add(line);
      try {
        final message = jsonDecode(line);
        if (message is Map<String, dynamic> && message['id'] is int) {
          waiters
              .putIfAbsent(message['id'] as int, Completer.new)
              .complete(message);
        }
      } on FormatException {
        // Recorded in stdoutLines; the JSON test below reports it.
      }
    });

    final init = await request(1, 'initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'e2e-test', 'version': '0'},
    });
    expect(init['result'], isNotNull, reason: 'initialize failed: $init');
    process.stdin.writeln(
      jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
    );
  });

  tearDownAll(() => process.kill());

  test('tools/list returns exactly the six tools', () async {
    final response = await request(2, 'tools/list');
    final tools = (response['result']['tools'] as List).cast<Map>();
    expect(tools.map((t) => t['name']).toSet(), kToolNames.toSet());
    for (final tool in tools) {
      expect(tool['annotations']?['readOnlyHint'], isTrue,
          reason: '${tool['name']} should be read-only');
    }
  });

  test('resources/list and templates list our resources', () async {
    final resources = await request(3, 'resources/list');
    final uris = (resources['result']['resources'] as List)
        .map((r) => (r as Map)['uri'])
        .toSet();
    expect(uris, containsAll([kGenresUri, kRegionsUri]));

    final templates = await request(4, 'resources/templates/list');
    final templateUris = (templates['result']['resourceTemplates'] as List)
        .map((r) => (r as Map)['uriTemplate']);
    expect(templateUris, contains(kArtistTemplate));
  });

  test('prompts/list returns the four prompts', () async {
    final response = await request(5, 'prompts/list');
    final names = (response['result']['prompts'] as List)
        .map((p) => (p as Map)['name'])
        .toSet();
    expect(names, kPromptNames.toSet());
  });

  test('every stdout line is JSON', () {
    expect(stdoutLines, isNotEmpty);
    for (final line in stdoutLines) {
      expect(() => jsonDecode(line), returnsNormally,
          reason: 'not JSON: $line');
    }
  });
}
