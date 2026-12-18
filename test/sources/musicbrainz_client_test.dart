import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/sources/musicbrainz_client.dart';

import '../support.dart';

void main() {
  late List<Uri> requested;

  MusicBrainzClient clientReturning(String fixtureName) {
    requested = [];
    return MusicBrainzClient(
      fakeGateway((http.Request req) async {
        requested.add(req.url);
        return jsonResponse(fixture(fixtureName));
      }),
    );
  }

  test('searchArtists builds query and parses score, country, areas, tags',
      () async {
    final mb = clientReturning('mb_artist_search.json');
    final artists =
        await mb.searchArtists('country:UA AND tag:"rock"', limit: 5);

    final uri = requested.single;
    expect(uri.host, 'musicbrainz.org');
    expect(uri.path, '/ws/2/artist');
    expect(uri.queryParameters['query'], 'country:UA AND tag:"rock"');
    expect(uri.queryParameters['limit'], '5');
    expect(uri.queryParameters['fmt'], 'json');

    expect(artists, hasLength(2));
    final okean = artists.first;
    expect(okean.name, 'Okean Elzy');
    expect(okean.score, 100);
    expect(okean.country, 'UA');
    expect(okean.area?.name, 'Ukraine');
    expect(okean.beginArea?.name, 'Lviv');
    expect(okean.begin, '1994-10-12');
    expect(okean.ended, isFalse);
    expect(okean.tags, ['rock', 'pop rock']); // most voted first

    final singer = artists.last;
    expect(singer.ended, isTrue);
    expect(singer.end, '2010');
    expect(singer.disambiguation, isNull); // empty string → null
    expect(singer.tags, isEmpty);
  });

  test('getArtist extracts wikidataId from url-rels', () async {
    final mb = clientReturning('mb_artist_lookup.json');
    final artist = await mb.getArtist('1a1a1a1a-0000-4000-8000-000000000001');

    expect(requested.single.path,
        '/ws/2/artist/1a1a1a1a-0000-4000-8000-000000000001');
    expect(
        requested.single.queryParameters['inc'], 'tags url-rels artist-rels');
    expect(artist.members, ['Sviatoslav Vakarchuk']); // backward only, no dupes
    expect(
        artist.links.map((l) => l['type']), ['official homepage', 'wikidata']);
    expect(artist.area?.iso31661Codes, ['UA']);
    expect(artist.toJson()['members'], ['Sviatoslav Vakarchuk']);
    expect(artist.wikidataId, 'Q1234567');
    expect(artist.beginArea?.name, 'Lviv'); // begin_area spelling
    expect(artist.disambiguation, 'Ukrainian rock band');
    expect(artist.score, 0);
  });

  test('getArea parses iso codes and part-of parent', () async {
    final mb = clientReturning('mb_area_lviv.json');
    final area = await mb.getArea('a0a0a0a0-0000-4000-8000-0000000lviv');

    expect(requested.single.queryParameters['inc'], 'area-rels');
    expect(area.name, 'Lviv');
    expect(area.type, 'City');
    expect(area.iso31661Codes, isEmpty);
    expect(area.partOf?.name, 'Lviv Oblast'); // backward relation, not forward
    expect(area.partOf?.iso31662Codes, ['UA-46']);
  });

  test('browseReleases parses language and tracks', () async {
    final mb = clientReturning('mb_releases.json');
    final page = await mb.browseReleases('artist-id', offset: 100, limit: 100);

    final q = requested.single.queryParameters;
    expect(requested.single.path, '/ws/2/release');
    expect(q['artist'], 'artist-id');
    expect(q['inc'], 'recordings');
    expect(q['offset'], '100');
    expect(q['limit'], '100');

    expect(page.total, 2);
    expect(page.releases.first.language, 'ukr');
    expect(page.releases.first.tracks.map((t) => t.title), ['Obiimy', 'Two']);
    expect(page.releases.first.tracks.first.recordingMbid,
        '3c3c3c3c-0000-4000-8000-000000000001');
    expect(page.releases.last.language, isNull);
    expect(page.releases.last.tracks, isEmpty);
  });

  test('getRecording collects release languages, skipping nulls', () async {
    final mb = clientReturning('mb_recording.json');
    final rec = await mb.getRecording('3c3c3c3c-0000-4000-8000-000000000001');

    expect(requested.single.queryParameters['inc'], 'releases');
    expect(rec.title, 'Obiimy');
    expect(rec.releaseLanguages, ['ukr', 'ukr']);
  });
}
