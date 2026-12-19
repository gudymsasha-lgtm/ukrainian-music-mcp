/// Data models parsed from MusicBrainz WS/2 JSON.
library;

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

Map<String, dynamic>? _map(Object? value) =>
    value is Map<String, dynamic> ? value : null;

/// Whether a tag marks hate music (neo-Nazi / white-power scenes).
/// Artists with such tags are never recommended or listed.
bool isBlockedTag(String tag) {
  final t = tag.toLowerCase().trim();
  if (t == 'nsbm' || t == 'rac') return true;
  if (t.contains('national socialist') ||
      t.contains('white power') ||
      t.contains('rock against communism')) {
    return true;
  }
  return t.contains('nazi') && !t.contains('anti');
}

/// Where a piece of data came from, with its license.
class Source {
  const Source({required this.name, required this.url, required this.license});

  final String name;
  final String url;
  final String license;

  Map<String, Object?> toJson() => {
        'name': name,
        'url': url,
        'license': license,
      };
}

const kMusicBrainzSource = Source(
  name: 'MusicBrainz',
  url: 'https://musicbrainz.org',
  license: 'CC0',
);
const kListenBrainzSource = Source(
  name: 'ListenBrainz',
  url: 'https://listenbrainz.org',
  license: 'CC0',
);
const kWikidataSource = Source(
  name: 'Wikidata',
  url: 'https://www.wikidata.org',
  license: 'CC0',
);

/// A short reference to an area (country, region, city) inside another entity.
class AreaRef {
  const AreaRef({
    required this.mbid,
    required this.name,
    this.iso31661Codes = const [],
    this.iso31662Codes = const [],
  });

  factory AreaRef.fromJson(Map<String, dynamic> json) => AreaRef(
        mbid: json['id'] as String,
        name: json['name'] as String? ?? '',
        iso31661Codes: _strings(json['iso-3166-1-codes']),
        iso31662Codes: _strings(json['iso-3166-2-codes']),
      );

  final String mbid;
  final String name;
  final List<String> iso31661Codes;
  final List<String> iso31662Codes;

  Map<String, Object?> toJson() => {'mbid': mbid, 'name': name};
}

/// A full area lookup, with the area it is part of.
class Area {
  const Area({
    required this.mbid,
    required this.name,
    this.type,
    this.iso31661Codes = const [],
    this.iso31662Codes = const [],
    this.partOf,
  });

  factory Area.fromJson(Map<String, dynamic> json) {
    AreaRef? parent;
    for (final rel in (json['relations'] as List? ?? const [])) {
      final r = _map(rel);
      if (r == null) continue;
      final area = _map(r['area']);
      if (r['type'] == 'part of' &&
          r['direction'] == 'backward' &&
          area != null) {
        parent = AreaRef.fromJson(area);
        break;
      }
    }
    return Area(
      mbid: json['id'] as String,
      name: json['name'] as String? ?? '',
      type: json['type'] as String?,
      iso31661Codes: _strings(json['iso-3166-1-codes']),
      iso31662Codes: _strings(json['iso-3166-2-codes']),
      partOf: parent,
    );
  }

  final String mbid;
  final String name;
  final String? type;
  final List<String> iso31661Codes;
  final List<String> iso31662Codes;
  final AreaRef? partOf;
}

/// An artist (person or group).
class Artist {
  const Artist({
    required this.mbid,
    required this.name,
    this.type,
    this.country,
    this.area,
    this.beginArea,
    this.begin,
    this.end,
    this.ended = false,
    this.tags = const [],
    this.disambiguation,
    this.wikidataId,
    this.members = const [],
    this.links = const [],
    this.score = 0,
  });

  factory Artist.fromJson(Map<String, dynamic> json) {
    final lifeSpan = _map(json['life-span']) ?? const <String, dynamic>{};
    final rawTags = (json['tags'] as List? ?? const [])
        .map(_map)
        .whereType<Map<String, dynamic>>()
        .toList()
      ..sort(
        (a, b) =>
            ((b['count'] as num?) ?? 0).compareTo((a['count'] as num?) ?? 0),
      );
    String? wikidata;
    final links = <Map<String, String>>[];
    final members = <String>[];
    for (final rel in (json['relations'] as List? ?? const [])) {
      final r = _map(rel);
      if (r == null) continue;
      final type = r['type'] as String? ?? '';
      final url = _map(r['url'])?['resource'] as String?;
      if (url != null) {
        links.add({'type': type, 'url': url});
        if (type == 'wikidata') wikidata ??= url.split('/').last;
      }
      final other = _map(r['artist']);
      final memberName = other?['name'] as String?;
      if (type == 'member of band' &&
          r['direction'] == 'backward' &&
          memberName != null &&
          !members.contains(memberName)) {
        members.add(memberName);
      }
    }
    final area = _map(json['area']);
    final beginArea = _map(json['begin-area']) ?? _map(json['begin_area']);
    final score = json['score'];
    return Artist(
      mbid: json['id'] as String,
      name: json['name'] as String? ?? '',
      type: json['type'] as String?,
      country: json['country'] as String?,
      area: area == null ? null : AreaRef.fromJson(area),
      beginArea: beginArea == null ? null : AreaRef.fromJson(beginArea),
      begin: lifeSpan['begin'] as String?,
      end: lifeSpan['end'] as String?,
      ended: lifeSpan['ended'] == true,
      tags: rawTags.map((t) => t['name']).whereType<String>().toList(),
      disambiguation: (json['disambiguation'] as String?)?.isEmpty ?? true
          ? null
          : json['disambiguation'] as String,
      wikidataId: wikidata,
      members: members,
      links: links,
      score: score is num ? score.toInt() : int.tryParse('$score') ?? 0,
    );
  }

  final String mbid;
  final String name;
  final String? type;
  final String? country;
  final AreaRef? area;
  final AreaRef? beginArea;
  final String? begin;
  final String? end;
  final bool ended;

  /// Genre tags, most voted first.
  final List<String> tags;
  final String? disambiguation;
  final String? wikidataId;

  /// Band members (for groups), from artist relations.
  final List<String> members;

  /// URL relations: `{type, url}`.
  final List<Map<String, String>> links;

  /// Search relevance (0 for lookups).
  final int score;

  /// True when any tag marks hate music; see [isBlockedTag].
  bool get isBlocked => tags.any(isBlockedTag);

  /// Short form for lists: no links, members or areas, at most 8 tags.
  Map<String, Object?> toSummaryJson() => {
        'mbid': mbid,
        'name': name,
        if (disambiguation != null) 'disambiguation': disambiguation,
        'type': type,
        'country': country,
        'begin': begin,
        'ended': ended,
        'tags': tags.take(8).toList(),
        'musicbrainz_url': 'https://musicbrainz.org/artist/$mbid',
      };

  Map<String, Object?> toJson() => {
        'mbid': mbid,
        'name': name,
        if (disambiguation != null) 'disambiguation': disambiguation,
        'type': type,
        'country': country,
        'area': area?.toJson(),
        'begin_area': beginArea?.toJson(),
        'begin': begin,
        'end': end,
        'ended': ended,
        'tags': tags,
        if (members.isNotEmpty) 'members': members,
        if (links.isNotEmpty) 'links': links,
        'musicbrainz_url': 'https://musicbrainz.org/artist/$mbid',
      };
}

/// A track on a release, pointing to its recording.
class TrackRef {
  const TrackRef({required this.recordingMbid, required this.title});

  final String recordingMbid;
  final String title;
}

/// A release with its text language and tracks.
class ReleaseTracks {
  const ReleaseTracks({
    required this.releaseMbid,
    required this.title,
    this.date,
    this.language,
    this.tracks = const [],
  });

  factory ReleaseTracks.fromJson(Map<String, dynamic> json) {
    final tracks = <TrackRef>[];
    for (final medium in (json['media'] as List? ?? const [])) {
      for (final track in (_map(medium)?['tracks'] as List? ?? const [])) {
        final recording = _map(_map(track)?['recording']);
        if (recording == null) continue;
        tracks.add(
          TrackRef(
            recordingMbid: recording['id'] as String,
            title: recording['title'] as String? ??
                _map(track)?['title'] as String? ??
                '',
          ),
        );
      }
    }
    return ReleaseTracks(
      releaseMbid: json['id'] as String,
      title: json['title'] as String? ?? '',
      date: json['date'] as String?,
      language: _map(json['text-representation'])?['language'] as String?,
      tracks: tracks,
    );
  }

  final String releaseMbid;
  final String title;
  final String? date;

  /// ISO 639-3 code from text-representation, e.g. `ukr`.
  final String? language;
  final List<TrackRef> tracks;
}

/// One page of an artist's releases.
class ReleasePage {
  const ReleasePage({required this.total, required this.releases});

  factory ReleasePage.fromJson(Map<String, dynamic> json) => ReleasePage(
        total: (json['release-count'] as num?)?.toInt() ?? 0,
        releases: (json['releases'] as List? ?? const [])
            .map(_map)
            .whereType<Map<String, dynamic>>()
            .map(ReleaseTracks.fromJson)
            .toList(),
      );

  final int total;
  final List<ReleaseTracks> releases;
}

/// A recording with the languages of the releases it appears on.
class Recording {
  const Recording({
    required this.mbid,
    required this.title,
    this.releaseLanguages = const [],
  });

  factory Recording.fromJson(Map<String, dynamic> json) => Recording(
        mbid: json['id'] as String,
        title: json['title'] as String? ?? '',
        releaseLanguages: (json['releases'] as List? ?? const [])
            .map((r) => _map(_map(r)?['text-representation'])?['language'])
            .whereType<String>()
            .toList(),
      );

  final String mbid;
  final String title;
  final List<String> releaseLanguages;
}
