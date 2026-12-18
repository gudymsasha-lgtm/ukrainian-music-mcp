import '../http/http_gateway.dart';
import '../models/models.dart';

/// Thin client for the MusicBrainz WS/2 JSON API.
class MusicBrainzClient {
  MusicBrainzClient(this._gw);

  final HttpGateway _gw;

  static const _service = 'musicbrainz';

  Uri _uri(String path, Map<String, String> query) => Uri.https(
        'musicbrainz.org',
        '/ws/2/$path',
        {...query, 'fmt': 'json'},
      );

  /// Searches artists with a Lucene query, e.g. `country:UA AND tag:"rock"`.
  Future<List<Artist>> searchArtists(String luceneQuery,
      {int limit = 25}) async {
    final json = await _gw.getJson(
      _uri('artist', {'query': luceneQuery, 'limit': '$limit'}),
      service: _service,
    );
    return (json['artists'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Artist.fromJson)
        .toList();
  }

  /// Looks up one artist with tags and URL relations.
  Future<Artist> getArtist(String mbid) async {
    final json = await _gw.getJson(
      _uri('artist/$mbid', {'inc': 'tags url-rels artist-rels'}),
      service: _service,
    );
    return Artist.fromJson(json);
  }

  /// Looks up an area with its area relations (to find what it is part of).
  Future<Area> getArea(String mbid) async {
    final json = await _gw.getJson(
      _uri('area/$mbid', {'inc': 'area-rels'}),
      service: _service,
    );
    return Area.fromJson(json);
  }

  /// Browses an artist's releases with their tracks.
  Future<ReleasePage> browseReleases(
    String artistMbid, {
    int offset = 0,
    int limit = 100,
  }) async {
    final json = await _gw.getJson(
      _uri('release', {
        'artist': artistMbid,
        'inc': 'recordings',
        'limit': '$limit',
        'offset': '$offset',
      }),
      service: _service,
    );
    return ReleasePage.fromJson(json);
  }

  /// Looks up a recording with the releases it appears on.
  Future<Recording> getRecording(String mbid) async {
    final json = await _gw.getJson(
      _uri('recording/$mbid', {'inc': 'releases'}),
      service: _service,
    );
    return Recording.fromJson(json);
  }
}
