import '../http/http_gateway.dart';
import '../log.dart';
import '../models/models.dart';
import '../sources/listenbrainz_client.dart';
import '../sources/musicbrainz_client.dart';
import '../data/genres.dart';
import '../sources/wikipedia_client.dart';
import 'artist_resolver.dart';
import 'hooks.dart';
import 'ids.dart';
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
    this.neighborsTimeBudget = const Duration(seconds: 40),
  })  : _lb = lb,
        _wiki = wiki,
        _check = check ?? UkrainianCheck(mb),
        _resolver = resolver ?? ArtistResolver(mb);

  final MusicBrainzClient mb;
  final ListenBrainzClient _lb;
  final WikipediaClient _wiki;
  final UkrainianCheck _check;
  final ArtistResolver _resolver;

  /// After this long, similar/alternative searches stop checking candidates
  /// and return what they have (MCP clients time out around a minute).
  final Duration neighborsTimeBudget;

  /// How many ListenBrainz candidates are checked.
  static const _maxCandidates = 10;

  /// Ukrainian songs listed in the discography summary.
  static const _summaryTitles = 30;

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
      if (_clean(query) case final q?)
        '(artist:${luceneQuote(q)} OR alias:${luceneQuote(q)})',
      if (_clean(genre) case final g?) 'tag:${luceneQuote(g)}',
      if (decade != null)
        'begin:[${decade - decade % 10} TO ${decade - decade % 10 + 10}}',
      if (activeOnly) 'ended:false',
    ];
    final lucene = parts.join(' AND ');
    final hits =
        await mb.searchArtists(lucene, limit: cityName == null ? max : 25);

    final artists = <Artist>[];
    for (final a in hits) {
      if (artists.length >= max) break;
      if (a.isBlocked) continue;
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

  Future<Json> artistProfile(String nameOrMbid, {ChooseArtist? choose}) async {
    final resolution = await _resolve(nameOrMbid, choose);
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

  Future<Json> similarUkrainianArtists(
    String nameOrMbid, {
    int limit = 10,
    ChooseArtist? choose,
    ReportProgress? progress,
  }) =>
      _neighborsResult(nameOrMbid, limit, choose, progress);

  Future<Json> ukrainianAlternative(
    String foreignArtist, {
    int limit = 10,
    ChooseArtist? choose,
    ReportProgress? progress,
  }) =>
      _neighborsResult(foreignArtist, limit, choose, progress);

  Future<Json> _neighborsResult(
    String nameOrMbid,
    int limit,
    ChooseArtist? choose,
    ReportProgress? progress,
  ) async {
    final resolution = await _resolve(nameOrMbid, choose);
    if (resolution is! Found) return _failure(resolution, nameOrMbid);
    final seed = resolution.artist;
    await _report(progress, 1, 4, 'Found ${seed.name}');
    final max = limit.clamp(1, 25);
    final clock = Stopwatch()..start();
    var timedOut = false;

    final found = <Json>[];
    final seen = {seed.mbid};

    final similar = await _lb.similarArtists(seed.mbid, limit: 20);
    await _report(progress, 2, 4, 'Asked ListenBrainz');
    final candidateIds = [
      for (final s in similar.take(_maxCandidates))
        if (s.mbid != seed.mbid) s.mbid,
    ];
    if (candidateIds.isNotEmpty) {
      // One search fetches every candidate instead of one lookup each.
      List<Artist> candidates;
      try {
        candidates = await mb.searchArtists(
          'arid:(${candidateIds.join(' OR ')})',
          limit: candidateIds.length,
        );
      } on UpstreamException {
        candidates = const [];
      }
      final byId = {for (final a in candidates) a.mbid: a};
      for (final id in candidateIds) {
        if (found.length >= max) break;
        if (clock.elapsed > neighborsTimeBudget) {
          timedOut = true;
          break;
        }
        final candidate = byId[id];
        if (candidate == null || candidate.isBlocked || !seen.add(id)) {
          continue;
        }
        if (_check.isUkrainianFast(candidate)) {
          found.add({...candidate.toSummaryJson(), 'basis': 'listenbrainz'});
        }
      }
    }

    await _report(progress, 3, 4, 'Checked candidates');

    // Only real genres: folksonomy tags like "ukrainian" or "seen live"
    // would match almost any Ukrainian artist.
    final genreTags = seed.tags.where(kGenres.contains).take(3).toList();
    if (found.length < max && genreTags.isNotEmpty) {
      final tags = genreTags.map(luceneQuote).join(' OR ');
      try {
        final hits =
            await mb.searchArtists('country:UA AND tag:($tags)', limit: 25);
        for (final a in hits) {
          if (found.length >= max) break;
          if (a.isBlocked || !seen.add(a.mbid)) continue;
          found.add({...a.toSummaryJson(), 'basis': 'tags'});
        }
      } on UpstreamException {
        if (found.isEmpty) rethrow;
      }
    }
    await _report(progress, 4, 4, 'Searched by genre');

    return {
      'status': 'ok',
      'seed': seed.toSummaryJson(),
      'artists': found,
      if (timedOut)
        'note': 'partial results: time limit reached'
      else if (found.isEmpty)
        'note': 'not enough data for this artist',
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
    if (!isMbid(mbid)) {
      throw ArgumentError(
        'recording_mbid must be a MusicBrainz ID (UUID), got "$mbid".',
      );
    }
    final Recording recording;
    try {
      recording = await mb.getRecording(mbid);
    } on UpstreamException catch (e) {
      if (e.statusCode != 404) rethrow;
      return {
        'status': 'not_found',
        'recording_mbid': mbid,
        'sources': _sources([kMusicBrainzSource]),
      };
    }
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
    String detail = 'summary',
    ChooseArtist? choose,
    ReportProgress? progress,
  }) async {
    final resolution = await _resolve(nameOrMbid, choose);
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
      final cap = total < maxReleases ? total : maxReleases;
      if (cap > 0) {
        await _report(
          progress,
          scanned.toDouble(),
          cap.toDouble(),
          'Scanned $scanned of $cap releases',
        );
      }
      // MusicBrainz may return fewer than asked; advance by what came back.
      offset += page.releases.length;
    } while (offset < total && scanned < maxReleases);

    final buckets = <String, List<Json>>{
      'ukrainian': [],
      'other': [],
      'unknown': [],
    };
    final byTitle = <String, Json>{};
    for (final entry in titles.entries) {
      final verdict = detectFromReleases(entry.value, languages[entry.key]!);
      final bucket = switch (verdict.language) {
        SongLanguage.ukrainian => 'ukrainian',
        SongLanguage.unknown => 'unknown',
        SongLanguage.russian || SongLanguage.other => 'other',
      };
      // Same song on several releases or as several recordings: one entry.
      final key = '$bucket|${entry.value.trim().toLowerCase()}';
      final existing = byTitle[key];
      if (existing != null) {
        existing['versions'] = (existing['versions'] as int) + 1;
        continue;
      }
      final song = <String, Object?>{
        'recording_mbid': entry.key,
        'title': entry.value,
        'versions': 1,
        'verdict': verdict.toJson(),
      };
      byTitle[key] = song;
      buckets[bucket]!.add(song);
    }
    for (final list in buckets.values) {
      list.sort(
          (a, b) => (a['title'] as String).compareTo(b['title'] as String));
    }

    if (detail.trim().toLowerCase() == 'full') {
      return {
        'status': 'ok',
        'artist': artist.toSummaryJson(),
        ...buckets,
        'releases_scanned': scanned,
        'truncated': scanned < total,
        'sources': _sources([kMusicBrainzSource]),
      };
    }

    final ukrainian = buckets['ukrainian']!;
    final shown = ukrainian.take(_summaryTitles).toList();
    return {
      'status': 'ok',
      'artist': artist.toSummaryJson(),
      'counts': {
        for (final entry in buckets.entries) entry.key: entry.value.length,
      },
      'ukrainian': [
        for (final song in shown)
          {'title': song['title'], 'versions': song['versions']},
      ],
      'releases_scanned': scanned,
      'truncated': scanned < total,
      'hint': ukrainian.isEmpty
          ? 'No Ukrainian-language songs found. Call again with '
              'detail: "full" to see all songs.'
          : 'Showing ${shown.length} of ${ukrainian.length} Ukrainian songs. '
              'Call again with detail: "full" for every song with its '
              'language verdict.',
      'sources': _sources([kMusicBrainzSource]),
    };
  }

  // --------------------------------------------------------------- helpers

  /// Resolves [input]; when it is ambiguous and [choose] is given, asks the
  /// user. Any failure of [choose] keeps the ambiguous answer.
  Future<ArtistResolution> _resolve(String input, ChooseArtist? choose) async {
    final resolution = await _resolver.resolve(input);
    if (resolution is! Ambiguous || choose == null) return resolution;
    final ArtistChoice choice;
    try {
      choice = await choose(resolution.candidates);
    } catch (e) {
      log('artist choice failed: $e');
      return resolution;
    }
    return switch (choice) {
      Chosen(:final mbid)
          when resolution.candidates.any((a) => a.mbid == mbid) =>
        Found(await mb.getArtist(mbid)),
      NoneOfThese() => const NotFound(),
      _ => resolution,
    };
  }

  /// Sends progress if a reporter is present; never throws.
  static Future<void> _report(
    ReportProgress? progress,
    double done,
    double total,
    String message,
  ) async {
    if (progress == null) return;
    try {
      await progress(done, total, message);
    } catch (e) {
      log('progress report failed: $e');
    }
  }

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
            'candidates': [for (final a in candidates) a.toSummaryJson()],
            'sources': _sources([kMusicBrainzSource]),
          },
        _ => {
            'status': 'not_found',
            'query': query,
            'sources': _sources([kMusicBrainzSource]),
          },
      };
}
