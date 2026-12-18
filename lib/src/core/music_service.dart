import '../http/http_gateway.dart';
import '../models/models.dart';
import '../sources/listenbrainz_client.dart';
import '../sources/musicbrainz_client.dart';
import '../sources/wikipedia_client.dart';
import 'artist_resolver.dart';
import 'language_detector.dart';
import 'lucene.dart';
import 'ukrainian_check.dart';

typedef Json = Map<String, Object?>;

/// The six tool functions. Knows nothing about MCP: every method returns a
/// JSON-ready map with a `status` and `sources`.
class MusicService {
  MusicService({
    required this.mb,
    required ListenBrainzClient lb,
    required WikipediaClient wiki,
    UkrainianCheck? check,
    ArtistResolver? resolver,
  })  : _lb = lb,
        _wiki = wiki,
        _check = check ?? UkrainianCheck(mb),
        _resolver = resolver ?? ArtistResolver(mb);

  final MusicBrainzClient mb;
  final ListenBrainzClient _lb;
  final WikipediaClient _wiki;
  final UkrainianCheck _check;
  final ArtistResolver _resolver;

  static const maxReleasesDefault = 200;
  static const _pageSize = 100;

  // ---------------------------------------------------------------- search

  Future<Json> searchUkrainianArtists({
    String? query,
    String? genre,
    String? city,
    int? decade,
    bool activeOnly = false,
    int limit = 10,
  }) async {
    final max = limit.clamp(1, 25);
    final cityName = _clean(city);
    final parts = <String>[
      if (cityName == null)
        'country:UA'
      else
        '(area:${luceneQuote(cityName)} OR beginarea:${luceneQuote(cityName)})',
      if (_clean(query) case final q?) 'artist:${luceneQuote(q)}',
      if (_clean(genre) case final g?) 'tag:${luceneQuote(g)}',
      if (decade != null)
        'begin:[${decade - decade % 10} TO ${decade - decade % 10 + 9}]',
      if (activeOnly) 'ended:false',
    ];
    final lucene = parts.join(' AND ');
    final hits =
        await mb.searchArtists(lucene, limit: cityName == null ? max : 25);

    final artists = <Artist>[];
    for (final a in hits) {
      if (artists.length >= max) break;
      if (cityName != null && !await _check.isUkrainian(a)) continue;
      artists.add(a);
    }
    return {
      'status': 'ok',
      'query': lucene,
      'artists': [for (final a in artists) a.toJson()],
      'sources': _sources([kMusicBrainzSource]),
    };
  }

  // --------------------------------------------------------------- profile

  Future<Json> artistProfile(String nameOrMbid) async {
    final resolution = await _resolver.resolve(nameOrMbid);
    if (resolution is! Found) return _failure(resolution, nameOrMbid);
    final artist = resolution.artist;

    final isUkrainian = await _check.isUkrainian(artist);
    final wikidataId = artist.wikidataId;
    final wiki = wikidataId == null ? null : await _wiki.ukSummary(wikidataId);

    return {
      'status': 'ok',
      'artist': artist.toJson(),
      'is_ukrainian': isUkrainian,
      'wikipedia': wiki?.toJson(),
      'sources': _sources([
        kMusicBrainzSource,
        if (wikidataId != null) kWikidataSource,
        if (wiki != null)
          Source(
            name: 'Wikipedia (uk)',
            url: wiki.url,
            license: 'CC BY-SA 4.0',
          ),
      ]),
    };
  }

  // ------------------------------------------------- similar / alternative

  Future<Json> similarUkrainianArtists(String nameOrMbid, {int limit = 10}) =>
      _neighborsResult(nameOrMbid, limit);

  Future<Json> ukrainianAlternative(String foreignArtist, {int limit = 10}) =>
      _neighborsResult(foreignArtist, limit);

  Future<Json> _neighborsResult(String nameOrMbid, int limit) async {
    final resolution = await _resolver.resolve(nameOrMbid);
    if (resolution is! Found) return _failure(resolution, nameOrMbid);
    final seed = resolution.artist;
    final max = limit.clamp(1, 25);

    final found = <Json>[];
    final seen = {seed.mbid};

    final similar = await _lb.similarArtists(seed.mbid, limit: 20);
    for (final s in similar.take(15)) {
      if (found.length >= max) break;
      if (!seen.add(s.mbid)) continue;
      final Artist candidate;
      try {
        candidate = await mb.getArtist(s.mbid);
      } on UpstreamException {
        continue;
      }
      if (await _check.isUkrainian(candidate)) {
        found.add({...candidate.toJson(), 'basis': 'listenbrainz'});
      }
    }

    if (found.length < max && seed.tags.isNotEmpty) {
      final tags = seed.tags.take(3).map(luceneQuote).join(' OR ');
      final hits =
          await mb.searchArtists('country:UA AND tag:($tags)', limit: 25);
      for (final a in hits) {
        if (found.length >= max) break;
        if (!seen.add(a.mbid)) continue;
        found.add({...a.toJson(), 'basis': 'tags'});
      }
    }

    return {
      'status': 'ok',
      'seed': seed.toJson(),
      'artists': found,
      if (found.isEmpty) 'note': 'not enough data for this artist',
      'sources': _sources([
        kMusicBrainzSource,
        if (similar.isNotEmpty) kListenBrainzSource,
      ]),
    };
  }

  // -------------------------------------------------------------- language

  Future<Json> detectSongLanguage({
    required String title,
    String? recordingMbid,
  }) async {
    final mbid = _clean(recordingMbid);
    if (mbid == null) {
      return {
        'status': 'ok',
        'title': title,
        'verdict': detectLanguage(title).toJson(),
        'sources': <Json>[],
      };
    }
    final recording = await mb.getRecording(mbid);
    final effectiveTitle = title.trim().isEmpty ? recording.title : title;
    return {
      'status': 'ok',
      'title': effectiveTitle,
      'recording_mbid': mbid,
      'verdict': detectFromReleases(effectiveTitle, recording.releaseLanguages)
          .toJson(),
      'sources': _sources([kMusicBrainzSource]),
    };
  }

  Future<Json> ukrainianDiscography(
    String nameOrMbid, {
    int maxReleases = maxReleasesDefault,
  }) async {
    final resolution = await _resolver.resolve(nameOrMbid);
    if (resolution is! Found) return _failure(resolution, nameOrMbid);
    final artist = resolution.artist;

    final titles = <String, String>{};
    final languages = <String, List<String>>{};
    var offset = 0;
    var total = 0;
    var scanned = 0;
    do {
      final page = await mb.browseReleases(
        artist.mbid,
        offset: offset,
        limit: _pageSize,
      );
      total = page.total;
      for (final release in page.releases) {
        if (scanned >= maxReleases) break;
        scanned++;
        for (final track in release.tracks) {
          titles.putIfAbsent(track.recordingMbid, () => track.title);
          final langs = languages.putIfAbsent(track.recordingMbid, () => []);
          if (release.language != null) langs.add(release.language!);
        }
      }
      if (page.releases.isEmpty) break;
      offset += _pageSize;
    } while (offset < total && offset < maxReleases);

    final buckets = <String, List<Json>>{
      'ukrainian': [],
      'other': [],
      'unknown': [],
    };
    for (final entry in titles.entries) {
      final verdict = detectFromReleases(entry.value, languages[entry.key]!);
      final bucket = switch (verdict.language) {
        SongLanguage.ukrainian => 'ukrainian',
        SongLanguage.unknown => 'unknown',
        SongLanguage.russian || SongLanguage.other => 'other',
      };
      buckets[bucket]!.add({
        'recording_mbid': entry.key,
        'title': entry.value,
        'verdict': verdict.toJson(),
      });
    }
    for (final list in buckets.values) {
      list.sort(
          (a, b) => (a['title'] as String).compareTo(b['title'] as String));
    }

    return {
      'status': 'ok',
      'artist': artist.toJson(),
      ...buckets,
      'releases_scanned': scanned,
      'truncated': total > maxReleases,
      'sources': _sources([kMusicBrainzSource]),
    };
  }

  // --------------------------------------------------------------- helpers

  static String? _clean(String? value) {
    final v = value?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static List<Json> _sources(Iterable<Source> sources) =>
      [for (final s in sources) s.toJson()];

  static Json _failure(ArtistResolution resolution, String query) =>
      switch (resolution) {
        Ambiguous(:final candidates) => {
            'status': 'ambiguous',
            'query': query,
            'candidates': [for (final a in candidates) a.toJson()],
            'sources': _sources([kMusicBrainzSource]),
          },
        _ => {
            'status': 'not_found',
            'query': query,
            'sources': _sources([kMusicBrainzSource]),
          },
      };
}
