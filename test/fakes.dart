import 'package:http/http.dart' as http;
import 'package:ukr_music_mcp/src/core/music_service.dart';
import 'package:ukr_music_mcp/src/core/ukrainian_check.dart';
import 'package:ukr_music_mcp/src/http/http_gateway.dart';
import 'package:ukr_music_mcp/src/models/models.dart';
import 'package:ukr_music_mcp/src/sources/listenbrainz_client.dart';
import 'package:ukr_music_mcp/src/sources/musicbrainz_client.dart';
import 'package:ukr_music_mcp/src/sources/wikipedia_client.dart';

import 'support.dart';

/// MusicBrainz artist JSON as the API returns it.
Map<String, Object?> artistJson(
  String id,
  String name, {
  String? country,
  List<String> tags = const [],
  String? wikidata,
  int score = 100,
}) =>
    {
      'id': id,
      'name': name,
      'score': score,
      if (country != null) 'country': country,
      'tags': [
        for (var i = 0; i < tags.length; i++)
          {'name': tags[i], 'count': tags.length - i},
      ],
      if (wikidata != null)
        'relations': [
          {
            'type': 'wikidata',
            'url': {'resource': 'https://www.wikidata.org/wiki/$wikidata'},
          },
        ],
    };

/// A scriptable fake of the MusicBrainz API.
class FakeMusicBrainz {
  final searches = <String>[];
  final artists = <String, Map<String, Object?>>{};
  final recordings = <String, Map<String, Object?>>{};
  List<Map<String, Object?>> Function(String query) onSearch = (_) => [];
  Map<String, Object?> Function(int offset) onReleases =
      (_) => {'release-count': 0, 'releases': <Object>[]};
  int releaseCalls = 0;
  int artistLookups = 0;
  bool failLookups = false;
  bool failSearch = false;

  late final client = MusicBrainzClient(fakeGateway(_handle));

  Future<http.Response> _handle(http.Request req) async {
    switch (req.url.pathSegments) {
      case ['ws', '2', 'artist']:
        final q = req.url.queryParameters['query']!;
        searches.add(q);
        if (failSearch) return jsonResponse({}, 500);
        if (q.startsWith('arid:(')) {
          // Batched lookup by MBIDs: answer from [artists], in query order.
          final ids = q.substring(6, q.length - 1).split(' OR ');
          return jsonResponse({
            'artists': [
              for (final id in ids)
                if (artists[id] case final a?) a,
            ],
          });
        }
        return jsonResponse({'artists': onSearch(q)});
      case ['ws', '2', 'artist', final id]:
        artistLookups++;
        if (failLookups) return jsonResponse({}, 500);
        final a = artists[id];
        return a == null
            ? jsonResponse({'error': 'Not Found'}, 404)
            : jsonResponse(a);
      case ['ws', '2', 'release']:
        releaseCalls++;
        return jsonResponse(
          onReleases(int.parse(req.url.queryParameters['offset'] ?? '0')),
        );
      case ['ws', '2', 'recording', final id]:
        final r = recordings[id];
        return r == null ? jsonResponse({}, 404) : jsonResponse(r);
    }
    return jsonResponse({}, 404);
  }
}

/// Ukrainian iff the artist's MBID is in [ukrainian].
class FakeCheck extends UkrainianCheck {
  FakeCheck(this.ukrainian) : super(MusicBrainzClient(HttpGateway()));

  final Set<String> ukrainian;

  @override
  Future<bool> isUkrainian(Artist artist) async =>
      ukrainian.contains(artist.mbid);

  @override
  bool isUkrainianFast(Artist artist) => ukrainian.contains(artist.mbid);
}

class FakeListenBrainz extends ListenBrainzClient {
  FakeListenBrainz([this.similar = const []]) : super(HttpGateway());

  final List<SimilarArtist> similar;

  @override
  Future<List<SimilarArtist>> similarArtists(String mbid,
          {int limit = 20}) async =>
      similar;
}

class FakeWikipedia extends WikipediaClient {
  FakeWikipedia([this.summary]) : super(HttpGateway());

  final WikiSummary? summary;

  @override
  Future<WikiSummary?> ukSummary(String wikidataId) async => summary;
}

MusicService serviceWith(
  FakeMusicBrainz mb, {
  Set<String> ukrainian = const {},
  List<SimilarArtist> similar = const [],
  WikiSummary? wiki,
  Duration timeBudget = const Duration(seconds: 40),
}) =>
    MusicService(
      mb: mb.client,
      lb: FakeListenBrainz(similar),
      wiki: FakeWikipedia(wiki),
      check: FakeCheck(ukrainian),
      neighborsTimeBudget: timeBudget,
    );
