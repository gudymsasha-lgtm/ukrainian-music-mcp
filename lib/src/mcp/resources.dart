import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import '../core/music_service.dart' show MusicService;
import '../data/genres.dart';
import '../data/regions.dart';

const kGenresUri = 'ukrmusic://genres';
const kRegionsUri = 'ukrmusic://regions';
const kArtistTemplate = 'ukrmusic://artist/{mbid}';

String genresJson() => jsonEncode(kGenres);

String regionsJson() =>
    jsonEncode({'regions': kRegions, 'cities': kMajorCities});

/// The `mbid` template variable may arrive as a string or a list.
String mbidFromVariable(Object? value) => switch (value) {
      final String s => s,
      [final String first, ...] => first,
      _ => '',
    };

Future<String> artistResourceJson(MusicService service, Object? mbid) async =>
    jsonEncode(await service.artistProfile(mbidFromVariable(mbid)));

ReadResourceResult _json(Uri uri, String text) => ReadResourceResult(
      contents: [
        TextResourceContents(
          uri: uri.toString(),
          text: text,
          mimeType: 'application/json',
        ),
      ],
    );

void registerResources(McpServer server, MusicService service) {
  server.registerResource(
    'genres',
    kGenresUri,
    (
      description: 'Genre tags that work well with search_ukrainian_artists.',
      mimeType: 'application/json',
    ),
    (uri, extra) => _json(uri, genresJson()),
    title: 'Genres',
  );

  server.registerResource(
    'regions',
    kRegionsUri,
    (
      description: 'Ukrainian regions and major cities, named as in '
          'MusicBrainz.',
      mimeType: 'application/json',
    ),
    (uri, extra) => _json(uri, regionsJson()),
    title: 'Regions and cities of Ukraine',
  );

  server.registerResourceTemplate(
    'artist',
    ResourceTemplateRegistration(kArtistTemplate, listCallback: null),
    (
      description: 'Artist profile by MusicBrainz ID (same as '
          'get_artist_profile).',
      mimeType: 'application/json',
    ),
    (uri, variables, extra) async =>
        _json(uri, await artistResourceJson(service, variables['mbid'])),
    title: 'Artist profile',
  );
}
