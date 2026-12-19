import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import '../core/hooks.dart';
import '../core/music_service.dart' show MusicService;
import '../http/http_gateway.dart' show UpstreamException;
import '../log.dart' as logger;
import 'interaction.dart';
import 'prompts.dart';
import 'resources.dart';

const kServerName = 'ukrainian-music-mcp';
const kServerVersion = '0.2.0';

/// Names of the six tools, in registration order.
const kToolNames = [
  'search_ukrainian_artists',
  'get_artist_profile',
  'find_similar_ukrainian_artists',
  'detect_song_language',
  'get_ukrainian_discography',
  'find_ukrainian_alternative',
];

/// Runs a tool body and turns its result or failure into a [CallToolResult].
Future<CallToolResult> runTool(
  Future<Map<String, Object?>> Function() body,
) async {
  try {
    final result = await body();
    return CallToolResult(
      content: [TextContent(text: jsonEncode(result))],
      structuredContent: Map<String, dynamic>.from(result),
    );
  } on UpstreamException catch (e) {
    final what =
        e.statusCode == null ? 'network error' : 'HTTP ${e.statusCode}';
    return CallToolResult(
      isError: true,
      content: [
        TextContent(
          text: '${e.service} is unavailable right now ($what). '
              'Please try again in a minute.',
        ),
      ],
    );
  } on ArgumentError catch (e) {
    return CallToolResult(
      isError: true,
      content: [TextContent(text: '${e.message}')],
    );
  } catch (e, stackTrace) {
    logger.log('Tool failed: $e\n$stackTrace');
    return CallToolResult(
      isError: true,
      content: [TextContent(text: 'Tool failed: $e')],
    );
  }
}

String _requiredString(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is String && value.trim().isNotEmpty) return value;
  throw ArgumentError('Missing required argument "$key".');
}

String? _string(Map<String, dynamic> args, String key) {
  final value = args[key];
  return value is String && value.trim().isNotEmpty ? value : null;
}

int? _int(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool _bool(Map<String, dynamic> args, String key) {
  final value = args[key];
  return value == true || value == 'true';
}

final _annotations = ToolAnnotations(
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: true,
);

final _outputSchema = ToolOutputSchema(
  properties: {
    'status': JsonSchema.string(
      description: 'ok, ambiguous or not_found',
    ),
  },
  required: ['status'],
);

final _artistArg = JsonSchema.string(
  description:
      'Artist name (any spelling, Cyrillic or Latin) or MusicBrainz ID.',
);

final _limitArg = JsonSchema.integer(
  description: 'Maximum number of artists to return (1-25, default 10).',
);

/// Asks the user through [server] when [extra]'s client can show forms.
ChooseArtist? _chooser(
  McpServer server,
  RequestHandlerExtra extra,
  String query,
) =>
    chooserFor(
      clientSupportsElicitation: supportsElicitation(
        extra.clientCapabilities,
        server.server.getClientCapabilities(),
      ),
      query: query,
      elicit: (request) => server.elicitInput(
        request,
        const RequestOptions(timeout: kElicitTimeout),
      ),
    );

/// Progress notifications when the request carried a progress token.
ReportProgress? _progress(RequestHandlerExtra extra) => progressFor(
      progressToken: extra.meta?['progressToken'],
      send: (progress, {total, message}) =>
          extra.sendProgress(progress, total: total, message: message),
    );

/// Builds the MCP server with all tools, resources and prompts.
McpServer buildServer(MusicService service) {
  final server = McpServer(
    const Implementation(name: kServerName, version: kServerVersion),
    options: McpServerOptions(
      capabilities: ServerCapabilities(
        tools: ServerCapabilitiesTools(),
        resources: ServerCapabilitiesResources(),
        prompts: ServerCapabilitiesPrompts(),
      ),
    ),
  );

  server.registerTool(
    'search_ukrainian_artists',
    title: 'Search Ukrainian artists',
    description: 'Find Ukrainian artists by name, genre, city, decade they '
        'started, or only those still active.',
    inputSchema: ToolInputSchema(
      properties: {
        'query': JsonSchema.string(description: 'Part of the artist name.'),
        'genre': JsonSchema.string(
          description: 'Genre tag, e.g. rock, pop, folk, hip hop.',
        ),
        'city': JsonSchema.string(
          description: 'Ukrainian city in English, e.g. Lviv, Kharkiv.',
        ),
        'decade': JsonSchema.integer(
          description: 'Decade the artist started, e.g. 1990.',
        ),
        'active_only': JsonSchema.boolean(
          description: 'Only artists that are still active.',
        ),
        'limit': _limitArg,
      },
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(
      () => service.searchUkrainianArtists(
        query: _string(args, 'query'),
        genre: _string(args, 'genre'),
        city: _string(args, 'city'),
        decade: _int(args, 'decade'),
        activeOnly: _bool(args, 'active_only'),
        limit: _int(args, 'limit') ?? 10,
      ),
    ),
  );

  server.registerTool(
    'get_artist_profile',
    title: 'Artist profile',
    description: 'Profile of one artist: years, city, members, genres, links, '
        'whether they are Ukrainian, and a short Ukrainian Wikipedia summary.',
    inputSchema: ToolInputSchema(
      properties: {'artist': _artistArg},
      required: ['artist'],
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(() {
      final artist = _requiredString(args, 'artist');
      return service.artistProfile(
        artist,
        choose: _chooser(server, extra, artist),
      );
    }),
  );

  server.registerTool(
    'find_similar_ukrainian_artists',
    title: 'Similar Ukrainian artists',
    description: 'Ukrainian artists similar to a Ukrainian artist. For a '
        'non-Ukrainian artist use find_ukrainian_alternative instead.',
    inputSchema: ToolInputSchema(
      properties: {'artist': _artistArg, 'limit': _limitArg},
      required: ['artist'],
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(() {
      final artist = _requiredString(args, 'artist');
      return service.similarUkrainianArtists(
        artist,
        limit: _int(args, 'limit') ?? 10,
        choose: _chooser(server, extra, artist),
        progress: _progress(extra),
      );
    }),
  );

  server.registerTool(
    'detect_song_language',
    title: 'Song language',
    description: 'Tell whether a song is in Ukrainian, Russian or another '
        'language. Answers unknown rather than guessing.',
    inputSchema: ToolInputSchema(
      properties: {
        'title': JsonSchema.string(description: 'Song title.'),
        'recording_mbid': JsonSchema.string(
          description: 'Optional MusicBrainz recording ID for a better answer.',
        ),
      },
      required: ['title'],
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(
      () => service.detectSongLanguage(
        title: args['title'] is String ? args['title'] as String : '',
        recordingMbid: _string(args, 'recording_mbid'),
      ),
    ),
  );

  server.registerTool(
    'get_ukrainian_discography',
    title: 'Ukrainian-language discography',
    description: "An artist's songs split into Ukrainian-language, other "
        'languages and unknown. Scans up to 200 releases.',
    inputSchema: ToolInputSchema(
      properties: {
        'artist': _artistArg,
        'detail': JsonSchema.string(
          description: 'One of "summary" (default): counts and the first 30 '
              'Ukrainian songs; or "full": every song with its language '
              'verdict.',
        ),
      },
      required: ['artist'],
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(() {
      final artist = _requiredString(args, 'artist');
      return service.ukrainianDiscography(
        artist,
        detail: _string(args, 'detail') ?? 'summary',
        choose: _chooser(server, extra, artist),
        progress: _progress(extra),
      );
    }),
  );

  server.registerTool(
    'find_ukrainian_alternative',
    title: 'Ukrainian alternative',
    description: 'Use when the user names a non-Ukrainian artist and wants '
        'Ukrainian artists in a similar style; for a Ukrainian seed use '
        'find_similar_ukrainian_artists.',
    inputSchema: ToolInputSchema(
      properties: {
        'artist': JsonSchema.string(
          description: 'Non-Ukrainian artist name or MusicBrainz ID.',
        ),
        'limit': _limitArg,
      },
      required: ['artist'],
    ),
    outputSchema: _outputSchema,
    annotations: _annotations,
    callback: (args, extra) => runTool(() {
      final artist = _requiredString(args, 'artist');
      return service.ukrainianAlternative(
        artist,
        limit: _int(args, 'limit') ?? 10,
        choose: _chooser(server, extra, artist),
        progress: _progress(extra),
      );
    }),
  );

  registerResources(server, service);
  registerPrompts(server, service);
  return server;
}
