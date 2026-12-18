import 'package:mcp_dart/mcp_dart.dart';

import '../core/music_service.dart' show MusicService;
import '../data/genres.dart';
import '../data/regions.dart';
import '../http/http_gateway.dart' show UpstreamException;
import '../sources/musicbrainz_client.dart';

const kPromptNames = [
  'friday_bar_playlist',
  'retro_90s_evening',
  'compare_artists',
  'ukrainize_playlist',
];

// ------------------------------------------------------------ prompt texts

String fridayBarPlaylistText({String? genre, String? city}) {
  final inGenre = genre == null || genre.isEmpty ? '' : ' in genre $genre';
  final fromCity =
      city == null || city.isEmpty ? '' : ' from artists from $city';
  return 'Build a ~3-hour Friday-night bar playlist of Ukrainian songs'
      '$inGenre$fromCity. Use search_ukrainian_artists and '
      'get_ukrainian_discography; include only songs whose language is '
      'ukrainian. Group by energy: warm-up, peak, wind-down.';
}

String retro90sEveningText({String? genre}) {
  final inGenre = genre == null || genre.isEmpty ? '' : ' ($genre)';
  return 'Plan a retro evening of Ukrainian music from the 1990s$inGenre. '
      'Use search_ukrainian_artists with decade 1990, then pick well-known '
      'songs and give one line of context per artist.';
}

String compareArtistsText(String artistA, String artistB) =>
    'Compare these two artists: $artistA and $artistB. Cover origin, years '
    'active, genres, language of their songs (use get_artist_profile and '
    'get_ukrainian_discography for each), and who to recommend to whom.';

String ukrainizePlaylistText(String playlist) =>
    'For each foreign artist in this playlist suggest Ukrainian alternatives '
    'with find_ukrainian_alternative and pick one Ukrainian-language song for '
    'each. Return the new playlist as a table.\n\nPlaylist:\n$playlist';

// ------------------------------------------------------------- completions

List<String> _prefixMatch(List<String> values, String prefix) {
  final p = prefix.trim().toLowerCase();
  return values.where((v) => v.toLowerCase().startsWith(p)).toList();
}

List<String> completeGenre(String prefix) => _prefixMatch(kGenres, prefix);

List<String> completeCity(String prefix) => _prefixMatch(kMajorCities, prefix);

/// Ukrainian artist names starting with [prefix]; `[]` on any upstream error.
Future<List<String>> completeArtist(
  MusicBrainzClient mb,
  String prefix,
) async {
  final term = prefix
      .trim()
      .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), '')
      .replaceAll(' ', r'\ ');
  if (term.isEmpty) return const [];
  try {
    final hits =
        await mb.searchArtists('artist:$term* AND country:UA', limit: 10);
    return <String>{for (final a in hits) a.name}.toList();
  } on UpstreamException {
    return const [];
  }
}

// ------------------------------------------------------------ registration

GetPromptResult _userPrompt(String text) => GetPromptResult(
      messages: [
        PromptMessage(
          role: PromptMessageRole.user,
          content: TextContent(text: text),
        ),
      ],
    );

String? _arg(Map<String, dynamic>? args, String key) {
  final value = args?[key];
  return value is String ? value : null;
}

void registerPrompts(McpServer server, MusicService service) {
  final genre = PromptArgumentDefinition(
    description: 'Optional genre, e.g. rock or pop.',
    completable: CompletableField(def: CompletableDef(complete: completeGenre)),
  );
  final city = PromptArgumentDefinition(
    description: 'Optional Ukrainian city, e.g. Lviv.',
    completable: CompletableField(def: CompletableDef(complete: completeCity)),
  );
  PromptArgumentDefinition artist(String description) =>
      PromptArgumentDefinition(
        description: description,
        required: true,
        completable: CompletableField(
          def: CompletableDef(
            complete: (value) => completeArtist(service.mb, value),
          ),
        ),
      );

  server.registerPrompt(
    'friday_bar_playlist',
    title: 'Friday bar playlist',
    description: 'A Friday-night bar playlist of Ukrainian-language songs.',
    argsSchema: {'genre': genre, 'city': city},
    callback: (args, extra) => _userPrompt(
      fridayBarPlaylistText(
          genre: _arg(args, 'genre'), city: _arg(args, 'city')),
    ),
  );

  server.registerPrompt(
    'retro_90s_evening',
    title: 'Retro 90s evening',
    description: 'An evening of Ukrainian music from the 1990s.',
    argsSchema: {'genre': genre},
    callback: (args, extra) =>
        _userPrompt(retro90sEveningText(genre: _arg(args, 'genre'))),
  );

  server.registerPrompt(
    'compare_artists',
    title: 'Compare two artists',
    description: 'Compare two artists side by side.',
    argsSchema: {
      'artist_a': artist('First artist.'),
      'artist_b': artist('Second artist.'),
    },
    callback: (args, extra) => _userPrompt(
      compareArtistsText(
          _arg(args, 'artist_a') ?? '', _arg(args, 'artist_b') ?? ''),
    ),
  );

  server.registerPrompt(
    'ukrainize_playlist',
    title: 'Make my playlist Ukrainian',
    description: 'Replace foreign artists in a playlist with Ukrainian ones.',
    argsSchema: {
      'playlist': const PromptArgumentDefinition(
        description: 'The playlist, one song per line (Artist - Title).',
        required: true,
      ),
    },
    callback: (args, extra) =>
        _userPrompt(ukrainizePlaylistText(_arg(args, 'playlist') ?? '')),
  );
}
