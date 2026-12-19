import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/core/hooks.dart';
import 'package:ukr_music_mcp/src/models/models.dart';

import '../fakes.dart';

void main() {
  late FakeMusicBrainz mb;

  setUp(() {
    mb = FakeMusicBrainz();
    mb.onSearch = (q) => q.startsWith('artist:')
        ? [artistJson('s1', 'Sonce'), artistJson('s2', 'Sonce')]
        : [];
    mb.artists['s1'] = artistJson('s1', 'Sonce', country: 'UA');
    mb.artists['s2'] = artistJson('s2', 'Sonce', country: 'UA');
  });

  group('artist choice', () {
    test('choose picks one of the candidates', () async {
      List<Artist>? offered;
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (candidates) async {
          offered = candidates;
          return const Chosen('s2');
        },
      );
      expect(offered?.map((a) => a.mbid), ['s1', 's2']);
      expect(result['status'], 'ok');
      expect((result['artist'] as Map)['mbid'], 's2');
    });

    test('NoneOfThese gives not_found', () async {
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (_) async => const NoneOfThese(),
      );
      expect(result['status'], 'not_found');
    });

    test('NoAnswer keeps the ambiguous answer', () async {
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (_) async => const NoAnswer(),
      );
      expect(result['status'], 'ambiguous');
    });

    test('unknown mbid from choose keeps the ambiguous answer', () async {
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (_) async => const Chosen('zzz'),
      );
      expect(result['status'], 'ambiguous');
    });

    test('choose throwing keeps the ambiguous answer', () async {
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (_) async => throw StateError('client gone'),
      );
      expect(result['status'], 'ambiguous');
    });

    test('choose is not called when the name is unambiguous', () async {
      mb.onSearch = (_) => [artistJson('s1', 'Sonce')];
      var called = false;
      final result = await serviceWith(mb).artistProfile(
        'Sonce',
        choose: (_) async {
          called = true;
          return const NoAnswer();
        },
      );
      expect(called, isFalse);
      expect(result['status'], 'ok');
    });

    test('discography uses the chosen artist', () async {
      final result = await serviceWith(mb).ukrainianDiscography(
        'Sonce',
        choose: (_) async => const Chosen('s1'),
      );
      expect((result['artist'] as Map)['mbid'], 's1');
    });
  });

  group('progress', () {
    late List<(double, double, String)> reports;
    Future<void> record(double p, double t, String m) async =>
        reports.add((p, t, m));

    setUp(() {
      reports = [];
      mb.onSearch =
          (q) => q.startsWith('artist:') ? [artistJson('a1', 'Seed')] : [];
      mb.artists['a1'] = artistJson('a1', 'Seed', country: 'UA');
    });

    test('discography reports progress per page', () async {
      mb.onReleases = (offset) => {
            'release-count': 150,
            'releases': [
              for (var i = offset; i < offset + 100 && i < 150; i++)
                {
                  'id': 'r$i',
                  'title': 'r$i',
                  'media': <Object>[],
                },
            ],
          };
      await serviceWith(mb).ukrainianDiscography('Seed', progress: record);
      expect(reports, [
        (100.0, 150.0, 'Scanned 100 of 150 releases'),
        (150.0, 150.0, 'Scanned 150 of 150 releases'),
      ]);
    });

    test('similar reports four stages', () async {
      await serviceWith(mb).similarUkrainianArtists('Seed', progress: record);
      expect(reports.map((r) => r.$1), [1.0, 2.0, 3.0, 4.0]);
      expect(reports.every((r) => r.$2 == 4.0), isTrue);
      expect(reports.first.$3, 'Found Seed');
    });

    test('progress failures are ignored', () async {
      final result = await serviceWith(mb).ukrainianAlternative(
        'Seed',
        progress: (p, t, m) async => throw StateError('client gone'),
      );
      expect(result['status'], 'ok');
    });
  });

  group('progress edge cases', () {
    late List<(double, double, String)> reports;
    Future<void> record(double p, double t, String m) async =>
        reports.add((p, t, m));

    setUp(() {
      reports = [];
      mb.onSearch =
          (q) => q.startsWith('artist:') ? [artistJson('a1', 'Seed')] : [];
      mb.artists['a1'] = artistJson('a1', 'Seed', country: 'UA');
    });

    test('no progress for an artist without releases (no 0 of 0)', () async {
      await serviceWith(mb).ukrainianDiscography('Seed', progress: record);
      expect(reports, isEmpty);
    });

    test('an empty later page does not repeat the last value', () async {
      mb.onReleases = (offset) => {
            'release-count': 150,
            'releases': [
              if (offset == 0)
                for (var i = 0; i < 100; i++)
                  {'id': 'r$i', 'title': 'r$i', 'media': <Object>[]},
            ],
          };
      await serviceWith(mb).ukrainianDiscography('Seed', progress: record);
      expect(reports, [(100.0, 150.0, 'Scanned 100 of 150 releases')]);
    });
  });
}
