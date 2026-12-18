import '../http/http_gateway.dart';
import '../log.dart';

/// Algorithm name for the ListenBrainz Labs similar-artists dataset.
const kSimilarArtistsAlgorithm =
    'session_based_days_9000_session_300_contribution_5_threshold_15_limit_50_skip_30';

class SimilarArtist {
  const SimilarArtist({
    required this.mbid,
    required this.name,
    required this.score,
  });

  final String mbid;
  final String name;
  final num score;
}

/// Client for ListenBrainz (listening statistics, similar artists).
class ListenBrainzClient {
  ListenBrainzClient(this._gw);

  final HttpGateway _gw;

  /// Artists similar to [mbid]. Never throws: any failure gives `[]`, so
  /// callers can fall back to genre tags.
  Future<List<SimilarArtist>> similarArtists(
    String mbid, {
    int limit = 20,
  }) async {
    try {
      final rows = await _gw.getJsonList(
        Uri.https('labs.api.listenbrainz.org', '/similar-artists/json', {
          'artist_mbids': mbid,
          'algorithm': kSimilarArtistsAlgorithm,
        }),
        service: 'listenbrainz',
      );
      final result = <SimilarArtist>[];
      for (final row in _flatten(rows)) {
        final id = row['artist_mbid'] ?? row['similar_artist_mbid'];
        final name =
            row['name'] ?? row['similar_artist_name'] ?? row['artist_name'];
        final score = row['score'] ?? row['total_listen_count'];
        if (id is! String || id == mbid) continue;
        result.add(
          SimilarArtist(
            mbid: id,
            name: name is String ? name : '',
            score: score is num ? score : 0,
          ),
        );
        if (result.length >= limit) break;
      }
      return result;
    } on UpstreamException catch (e) {
      log('ListenBrainz similar artists unavailable: $e');
      return const [];
    } on TypeError catch (e) {
      log('ListenBrainz similar artists: unexpected response shape: $e');
      return const [];
    }
  }

  /// Rows may come as plain objects or wrapped in `{type: dataset, data: [...]}`.
  static Iterable<Map<dynamic, dynamic>> _flatten(List<dynamic> rows) sync* {
    for (final row in rows) {
      if (row is! Map) continue;
      final data = row['data'];
      if (data is List) {
        yield* data.whereType<Map<dynamic, dynamic>>();
      } else {
        yield row;
      }
    }
  }
}
