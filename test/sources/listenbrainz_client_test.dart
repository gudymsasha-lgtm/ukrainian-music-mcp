import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/sources/listenbrainz_client.dart';

import '../support.dart';

void main() {
  late List<Uri> requested;

  ListenBrainzClient lbReturning(Object? body, [int status = 200]) {
    requested = [];
    return ListenBrainzClient(
      fakeGateway((http.Request req) async {
        requested.add(req.url);
        return jsonResponse(body, status);
      }),
    );
  }

  test('similarArtists parses response and drops seed', () async {
    final lb = lbReturning([
      {'artist_mbid': 'seed', 'name': 'Seed', 'score': 999},
      {'artist_mbid': 'b', 'name': 'B', 'score': 50},
      {'artist_mbid': 'c', 'name': 'C', 'score': 40},
    ]);
    final result = await lb.similarArtists('seed');

    expect(requested.single.host, 'labs.api.listenbrainz.org');
    expect(requested.single.path, '/similar-artists/json');
    expect(requested.single.queryParameters['artist_mbids'], 'seed');
    expect(requested.single.queryParameters['algorithm'],
        kSimilarArtistsAlgorithm);
    expect(result.map((s) => s.mbid), ['b', 'c']);
    expect(result.first.name, 'B');
    expect(result.first.score, 50);
  });

  test('similarArtists accepts dataset-wrapped rows', () async {
    final lb = lbReturning([
      {'type': 'markup', 'data': 'html'},
      {
        'type': 'dataset',
        'data': [
          {'similar_artist_mbid': 'b', 'similar_artist_name': 'B'},
        ],
      },
    ]);
    final result = await lb.similarArtists('seed');
    expect(result.map((s) => s.mbid), ['b']);
  });

  test('similarArtists respects limit', () async {
    final lb = lbReturning([
      for (var i = 0; i < 10; i++) {'artist_mbid': 'a$i', 'name': 'A$i'},
    ]);
    expect(await lb.similarArtists('seed', limit: 3), hasLength(3));
  });

  test('similarArtists returns [] on HTTP error', () async {
    final lb = lbReturning({'error': 'boom'}, 500);
    expect(await lb.similarArtists('seed'), isEmpty);
  });

  test('similarArtists returns [] on unexpected JSON shape', () async {
    final lb = lbReturning({'not': 'a list'});
    expect(await lb.similarArtists('seed'), isEmpty);
  });
}
