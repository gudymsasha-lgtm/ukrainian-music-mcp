import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/core/artist_resolver.dart';

import '../fakes.dart';

const _uuid = '1a1a1a1a-0000-4000-8000-000000000001';

void main() {
  late FakeMusicBrainz mb;
  late ArtistResolver resolver;

  setUp(() {
    mb = FakeMusicBrainz();
    resolver = ArtistResolver(mb.client);
  });

  test('resolve UUID uses getArtist', () async {
    mb.artists[_uuid] = artistJson(_uuid, 'Okean Elzy', country: 'UA');
    final r = await resolver.resolve(_uuid);
    expect(r, isA<Found>().having((f) => f.artist.name, 'name', 'Okean Elzy'));
    expect(mb.searches, isEmpty);
  });

  test('resolve unknown UUID returns NotFound', () async {
    expect(await resolver.resolve(_uuid), isA<NotFound>());
  });

  test('resolve searches name and alias, then looks up the hit', () async {
    mb.onSearch = (_) => [artistJson('a1', 'Okean Elzy')];
    mb.artists['a1'] = artistJson('a1', 'Okean Elzy', wikidata: 'Q1');
    final r = await resolver.resolve('Океан Ельзи');
    expect(mb.searches.single, 'artist:"Океан Ельзи" OR alias:"Океан Ельзи"');
    expect(
        r, isA<Found>().having((f) => f.artist.wikidataId, 'wikidata', 'Q1'));
  });

  test('resolve returns Ambiguous for two exact-name matches', () async {
    mb.onSearch = (_) => [
          artistJson('s1', 'Sonce'),
          artistJson('s2', 'sonce'),
          artistJson('s3', 'Sonce Band'),
        ];
    final r = await resolver.resolve('Sonce');
    expect(
      r,
      isA<Ambiguous>()
          .having((a) => a.candidates.map((c) => c.mbid), 'ids', ['s1', 's2']),
    );
  });

  test('resolve prefers the single exact match over the first hit', () async {
    mb.onSearch =
        (_) => [artistJson('x', 'Sonce Band'), artistJson('y', 'Sonce')];
    mb.artists['y'] = artistJson('y', 'Sonce');
    final r = await resolver.resolve('Sonce');
    expect(r, isA<Found>().having((f) => f.artist.mbid, 'mbid', 'y'));
  });

  test('resolve returns NotFound for zero hits', () async {
    expect(await resolver.resolve('Nobody'), isA<NotFound>());
  });

  test('resolve returns NotFound for blank input', () async {
    expect(await resolver.resolve('   '), isA<NotFound>());
    expect(mb.searches, isEmpty);
  });

  test('falls back to fuzzy search when the exact phrase finds nothing',
      () async {
    mb.onSearch =
        (q) => q.contains('~') ? [artistJson('tk', 'Tina Karol')] : [];
    mb.artists['tk'] = artistJson('tk', 'Tina Karol', country: 'UA');
    final r = await resolver.resolve('Тіна Кароль');
    expect(mb.searches, [
      'artist:"Тіна Кароль" OR alias:"Тіна Кароль"',
      'artist:(Тіна~ AND Кароль~) OR alias:(Тіна~ AND Кароль~)',
    ]);
    expect(r, isA<Found>().having((f) => f.artist.name, 'name', 'Tina Karol'));
  });

  test('fuzzy query keeps short words exact and drops symbols', () {
    expect(ArtistResolver.fuzzyQuery('DJ «Pasha»!'),
        'artist:(DJ AND Pasha~) OR alias:(DJ AND Pasha~)');
    expect(ArtistResolver.fuzzyQuery('!!!'), isNull);
  });

  test('NotFound when fuzzy search finds nothing too', () async {
    expect(await resolver.resolve('Zzzz Qqqq'), isA<NotFound>());
    expect(mb.searches, hasLength(2));
  });
}
