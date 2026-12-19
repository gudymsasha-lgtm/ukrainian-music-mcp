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

const _recId = '3c3c3c3c-0000-4000-8000-000000000001';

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
    mb.recordings[_recId] = {
      'id': _recId,
      'title': 'Stefania',
      'releases': [
        {
          'id': 'x',
          'text-representation': {'language': 'ukr'},
        },
      ],
    };
    final result = await serviceWith(mb)
        .detectSongLanguage(title: '', recordingMbid: _recId);
    expect(result['title'], 'Stefania');
    expect(result['recording_mbid'], _recId);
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

  test('detectSongLanguage rejects a recording_mbid that is not a UUID',
      () async {
    expect(
      () => serviceWith(mb)
          .detectSongLanguage(title: 'x', recordingMbid: 'abc/../x'),
      throwsArgumentError,
    );
  });

  test('detectSongLanguage returns not_found for an unknown recording',
      () async {
    final result = await serviceWith(mb)
        .detectSongLanguage(title: 'x', recordingMbid: _recId);
    expect(result['status'], 'not_found');
  });

  test('short release pages are not skipped', () async {
    mb.onReleases = (offset) => {
          'release-count': 150,
          'releases': [
            for (var i = offset; i < offset + 25 && i < 150; i++)
              _release('r$i', 'ukr', [('rec$i', 'Song $i')]),
          ],
        };
    final result = await serviceWith(mb).ukrainianDiscography('Artist');
    expect(mb.releaseCalls, 6);
    expect(result['releases_scanned'], 150);
    expect(result['truncated'], isFalse);
    expect(result['ukrainian'] as List, hasLength(150));
  });

  test('merges songs with the same title in a bucket and counts versions',
      () async {
    mb.onReleases = (_) => {
          'release-count': 2,
          'releases': [
            _release('A', 'ukr', [('rec1', 'Obiimy')]),
            _release('B', 'ukr', [('rec2', 'obiimy '), ('rec3', 'Other')]),
          ],
        };
    final result = await serviceWith(mb).ukrainianDiscography('Artist');
    final songs = (result['ukrainian'] as List).cast<Map>();
    expect(songs.map((s) => s['title']), ['Obiimy', 'Other']);
    expect(songs.first['versions'], 2);
    expect((result['artist'] as Map).containsKey('links'), isFalse);
  });
}
