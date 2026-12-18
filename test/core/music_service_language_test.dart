import 'package:test/test.dart';

import '../fakes.dart';

Map<String, Object?> _release(
  String id,
  String? language,
  List<(String, String)> tracks,
) =>
    {
      'id': id,
      'title': id,
      'text-representation': {'language': language},
      'media': [
        {
          'tracks': [
            for (final (recId, title) in tracks)
              {
                'id': 't-$recId',
                'title': title,
                'recording': {'id': recId, 'title': title},
              },
          ],
        },
      ],
    };

void main() {
  late FakeMusicBrainz mb;

  setUp(() {
    mb = FakeMusicBrainz();
    mb.onSearch = (_) => [artistJson('a1', 'Artist')];
    mb.artists['a1'] = artistJson('a1', 'Artist', country: 'UA');
  });

  test('detectSongLanguage without mbid uses letters', () async {
    final result = await serviceWith(mb).detectSongLanguage(title: 'Обійми');
    expect(result['verdict'],
        {'language': 'ukrainian', 'confidence': 'medium', 'basis': 'letters'});
    expect(result['sources'], isEmpty);
  });

  test('detectSongLanguage with mbid uses release languages', () async {
    mb.recordings['r1'] = {
      'id': 'r1',
      'title': 'Stefania',
      'releases': [
        {
          'id': 'x',
          'text-representation': {'language': 'ukr'},
        },
      ],
    };
    final result = await serviceWith(mb)
        .detectSongLanguage(title: '', recordingMbid: 'r1');
    expect(result['title'], 'Stefania');
    expect(result['recording_mbid'], 'r1');
    expect((result['verdict'] as Map)['language'], 'ukrainian');
    expect((result['verdict'] as Map)['basis'], 'musicbrainz');
  });

  test('discography groups recordings across releases and splits by language',
      () async {
    mb.onReleases = (_) => {
          'release-count': 2,
          'releases': [
            _release('A', 'ukr', [('rec1', 'Obiimy')]),
            _release('B', null,
                [('rec1', 'Obiimy'), ('rec2', 'Ёлка'), ('rec3', 'Song')]),
          ],
        };
    final result = await serviceWith(mb).ukrainianDiscography('Artist');

    List<String> titles(String key) =>
        [for (final s in result[key] as List) (s as Map)['title'] as String];

    expect(titles('ukrainian'), ['Obiimy']);
    expect(titles('other'), ['Ёлка']);
    expect(titles('unknown'), ['Song']);
    expect(result['releases_scanned'], 2);
    expect(result['truncated'], isFalse);
    expect(mb.releaseCalls, 1);
  });

  test('caps releases and flags truncated', () async {
    mb.onReleases = (offset) => {
          'release-count': 450,
          'releases': [
            for (var i = 0; i < 100; i++)
              _release('r${offset + i}', 'ukr',
                  [('rec${offset + i}', 'Song ${offset + i}')]),
          ],
        };
    final result = await serviceWith(mb).ukrainianDiscography('Artist');

    expect(mb.releaseCalls, 2);
    expect(result['releases_scanned'], 200);
    expect(result['truncated'], isTrue);
    expect(result['ukrainian'] as List, hasLength(200));
  });

  test('discography of ambiguous name returns candidates', () async {
    mb.onSearch = (_) => [artistJson('s1', 'Sonce'), artistJson('s2', 'Sonce')];
    final result = await serviceWith(mb).ukrainianDiscography('Sonce');
    expect(result['status'], 'ambiguous');
    expect(mb.releaseCalls, 0);
  });
}
