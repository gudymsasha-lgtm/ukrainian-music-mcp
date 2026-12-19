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
    final result =
        await serviceWith(mb).ukrainianDiscography('Artist', detail: 'full');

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
    final result =
        await serviceWith(mb).ukrainianDiscography('Artist', detail: 'full');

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
    final result =
        await serviceWith(mb).ukrainianDiscography('Artist', detail: 'full');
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
    final result =
        await serviceWith(mb).ukrainianDiscography('Artist', detail: 'full');
    final songs = (result['ukrainian'] as List).cast<Map>();
    expect(songs.map((s) => s['title']), ['Obiimy', 'Other']);
    expect(songs.first['versions'], 2);
    expect((result['artist'] as Map).containsKey('links'), isFalse);
  });

  group('summary mode', () {
    void manyUkrainianSongs(int count) {
      mb.onReleases = (_) => {
            'release-count': 1,
            'releases': [
              _release('A', 'ukr', [
                for (var i = 0; i < count; i++)
                  ('rec$i', 'Song ${i.toString().padLeft(2, '0')}'),
              ]),
            ],
          };
    }

    test('summary is the default and lists at most 30 Ukrainian titles',
        () async {
      manyUkrainianSongs(40);
      final result = await serviceWith(mb).ukrainianDiscography('Artist');
      expect(result['ukrainian'] as List, hasLength(30));
      expect((result['counts'] as Map)['ukrainian'], 40);
    });

    test('summary hint names shown and total counts', () async {
      manyUkrainianSongs(40);
      final result = await serviceWith(mb).ukrainianDiscography('Artist');
      expect(
        result['hint'],
        'Showing 30 of 40 Ukrainian songs. Call again with detail: "full" '
        'for every song with its language verdict.',
      );
    });

    test('summary items have only title and versions', () async {
      manyUkrainianSongs(3);
      final result = await serviceWith(mb).ukrainianDiscography('Artist');
      for (final song in result['ukrainian'] as List) {
        expect((song as Map).keys.toSet(), {'title', 'versions'});
      }
      expect(result.containsKey('other'), isFalse);
    });

    test('summary hint when there are no Ukrainian songs', () async {
      mb.onReleases = (_) => {
            'release-count': 1,
            'releases': [
              _release('A', 'rus', [('r1', 'Song')]),
            ],
          };
      final result = await serviceWith(mb).ukrainianDiscography('Artist');
      expect(
        result['hint'],
        'No Ukrainian-language songs found. Call again with detail: "full" '
        'to see all songs.',
      );
      expect((result['counts'] as Map)['other'], 1);
    });

    test('detail full returns the v1 shape', () async {
      manyUkrainianSongs(3);
      final result =
          await serviceWith(mb).ukrainianDiscography('Artist', detail: 'full');
      expect((result['ukrainian'] as List).first, contains('verdict'));
      expect(result['other'], isA<List>());
      expect(result.containsKey('hint'), isFalse);
    });
  });

  test('detail is case- and space-insensitive', () async {
    mb.onReleases = (_) => {
          'release-count': 1,
          'releases': [
            _release('A', 'ukr', [('rec1', 'Obiimy')]),
          ],
        };
    for (final detail in ['Full', ' full ', 'FULL']) {
      final result =
          await serviceWith(mb).ukrainianDiscography('Artist', detail: detail);
      expect(result.containsKey('hint'), isFalse, reason: detail);
      expect((result['ukrainian'] as List).first, contains('verdict'));
    }
  });
}
