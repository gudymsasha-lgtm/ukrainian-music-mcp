import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/sources/listenbrainz_client.dart';

import '../fakes.dart';

SimilarArtist _similar(String id) =>
    SimilarArtist(mbid: id, name: id, score: 1);

void main() {
  late FakeMusicBrainz mb;

  setUp(() {
    mb = FakeMusicBrainz();
    mb.onSearch = (q) => q.startsWith('artist:')
        ? [artistJson('seed', 'Seed')]
        : [artistJson('t1', 'Tag Band', country: 'UA')];
    mb.artists['seed'] =
        artistJson('seed', 'Seed', tags: ['rock', 'indie', 'pop', 'jazz']);
    mb.artists['ua1'] = artistJson('ua1', 'UA One', country: 'UA');
    mb.artists['us1'] = artistJson('us1', 'US One', country: 'US');
  });

  List<String> ids(Map<String, Object?> result) =>
      [for (final a in result['artists'] as List) (a as Map)['mbid'] as String];

  List<String> bases(Map<String, Object?> result) => [
        for (final a in result['artists'] as List) (a as Map)['basis'] as String
      ];

  test('neighbors keep only Ukrainian LB candidates with basis listenbrainz',
      () async {
    final result = await serviceWith(
      mb,
      ukrainian: {'ua1', 't1'},
      similar: [_similar('us1'), _similar('ua1')],
    ).similarUkrainianArtists('Seed', limit: 1);

    expect(ids(result), ['ua1']);
    expect(bases(result), ['listenbrainz']);
    expect((result['sources'] as List).map((s) => (s as Map)['name']),
        ['MusicBrainz', 'ListenBrainz']);
  });

  test('falls back to tags when labs fails', () async {
    final result = await serviceWith(mb, ukrainian: {'t1'})
        .similarUkrainianArtists('Seed');

    expect(mb.searches.last, 'country:UA AND tag:("rock" OR "indie" OR "pop")');
    expect(ids(result), ['t1']);
    expect(bases(result), ['tags']);
    expect((result['sources'] as List).map((s) => (s as Map)['name']),
        ['MusicBrainz']);
  });

  test('LB candidates come first, then tags fill the rest', () async {
    final result = await serviceWith(
      mb,
      ukrainian: {'ua1', 't1'},
      similar: [_similar('ua1')],
    ).similarUkrainianArtists('Seed');
    expect(ids(result), ['ua1', 't1']);
    expect(bases(result), ['listenbrainz', 'tags']);
  });

  test('alternative for foreign artist returns Ukrainian artists only',
      () async {
    mb.onSearch = (q) => q.startsWith('artist:')
        ? [artistJson('seed', 'Imagine Dragons')]
        : <Map<String, Object?>>[];
    mb.artists['seed'] = artistJson('seed', 'Imagine Dragons', country: 'US');
    final result = await serviceWith(
      mb,
      ukrainian: {'ua1'},
      similar: [_similar('us1'), _similar('ua1')],
    ).ukrainianAlternative('Imagine Dragons');

    expect((result['seed'] as Map)['name'], 'Imagine Dragons');
    expect(ids(result), ['ua1']);
  });

  test('neighbors exclude seed and duplicates', () async {
    mb.onSearch = (q) => q.startsWith('artist:')
        ? [artistJson('seed', 'Seed')]
        : [artistJson('seed', 'Seed'), artistJson('ua1', 'UA One')];
    final result = await serviceWith(
      mb,
      ukrainian: {'ua1'},
      similar: [_similar('ua1'), _similar('ua1')],
    ).similarUkrainianArtists('Seed');
    expect(ids(result), ['ua1']);
  });

  test('skips LB candidates whose lookup fails', () async {
    final result = await serviceWith(
      mb,
      ukrainian: {'ua1', 't1'},
      similar: [_similar('missing'), _similar('ua1')],
    ).similarUkrainianArtists('Seed', limit: 1);
    expect(ids(result), ['ua1']);
  });

  test('no tags and no LB data returns note', () async {
    mb.artists['seed'] = artistJson('seed', 'Seed');
    final result = await serviceWith(mb).similarUkrainianArtists('Seed');
    expect(result['artists'], isEmpty);
    expect(result['note'], 'not enough data for this artist');
  });

  test('unknown artist returns not_found', () async {
    mb.onSearch = (_) => [];
    final result = await serviceWith(mb).ukrainianAlternative('Nobody');
    expect(result['status'], 'not_found');
  });
}
