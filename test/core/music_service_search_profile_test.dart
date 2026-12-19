import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/sources/wikipedia_client.dart';

import '../fakes.dart';

void main() {
  late FakeMusicBrainz mb;

  setUp(() => mb = FakeMusicBrainz());

  test('search without city uses country:UA and genre/decade/active parts',
      () async {
    mb.onSearch = (_) => [artistJson('a1', 'Okean Elzy', country: 'UA')];
    final result = await serviceWith(mb).searchUkrainianArtists(
      query: 'Okean',
      genre: 'rock',
      decade: 1995,
      activeOnly: true,
    );
    expect(
      mb.searches.single,
      'country:UA AND (artist:"Okean" OR alias:"Okean") AND tag:"rock" '
      'AND begin:[1990 TO 2000} AND ended:false',
    );
    expect(result['status'], 'ok');
    expect(
        (result['artists'] as List).single, containsPair('name', 'Okean Elzy'));
    expect(result['sources'], [
      {
        'name': 'MusicBrainz',
        'url': 'https://musicbrainz.org',
        'license': 'CC0'
      },
    ]);
  });

  test('search with city filters out non-Ukrainian results', () async {
    mb.onSearch = (_) => [
          artistJson('ua', 'Lviv Band'),
          artistJson('pl', 'Polish Lviv Fans'),
        ];
    final result = await serviceWith(mb, ukrainian: {'ua'})
        .searchUkrainianArtists(city: 'Lviv');
    expect(mb.searches.single, '(area:"Lviv" OR beginarea:"Lviv")');
    expect((result['artists'] as List).map((a) => (a as Map)['mbid']), ['ua']);
  });

  test('search escapes quotes in query', () async {
    await serviceWith(mb).searchUkrainianArtists(query: 'A "B"');
    expect(mb.searches.single,
        r'country:UA AND (artist:"A \"B\"" OR alias:"A \"B\"")');
  });

  test('search clamps limit to 25', () async {
    mb.onSearch = (_) => [
          for (var i = 0; i < 30; i++) artistJson('a$i', 'A$i', country: 'UA'),
        ];
    final result = await serviceWith(mb).searchUkrainianArtists(limit: 100);
    expect(result['artists'] as List, hasLength(25));
  });

  test('profile includes wikipedia and CC BY-SA source when available',
      () async {
    mb.onSearch = (_) => [artistJson('a1', 'Okean Elzy')];
    mb.artists['a1'] = artistJson('a1', 'Okean Elzy', wikidata: 'Q1');
    const wiki = WikiSummary(
      title: 'Океан Ельзи',
      extract: 'Український рок-гурт.',
      url: 'https://uk.wikipedia.org/wiki/Океан_Ельзи',
    );
    final result = await serviceWith(mb, ukrainian: {'a1'}, wiki: wiki)
        .artistProfile('Okean Elzy');

    expect(result['status'], 'ok');
    expect(result['is_ukrainian'], isTrue);
    expect(
        result['wikipedia'], containsPair('extract', 'Український рок-гурт.'));
    final sources = (result['sources'] as List).cast<Map>();
    expect(sources.map((s) => s['name']),
        ['MusicBrainz', 'Wikidata', 'Wikipedia (uk)']);
    expect(sources.last['license'], 'CC BY-SA 4.0');
    expect(sources.last['url'], wiki.url);
  });

  test('profile without wikidata has no wikipedia', () async {
    mb.onSearch = (_) => [artistJson('a1', 'Band')];
    mb.artists['a1'] = artistJson('a1', 'Band');
    final result = await serviceWith(mb).artistProfile('Band');
    expect(result['wikipedia'], isNull);
    expect(result['is_ukrainian'], isFalse);
    expect((result['sources'] as List).map((s) => (s as Map)['name']),
        ['MusicBrainz']);
  });

  test('profile of unknown name returns not_found', () async {
    final result = await serviceWith(mb).artistProfile('Nobody');
    expect(result['status'], 'not_found');
    expect(result['query'], 'Nobody');
  });

  test('profile of ambiguous name returns candidates', () async {
    mb.onSearch = (_) => [artistJson('s1', 'Sonce'), artistJson('s2', 'Sonce')];
    final result = await serviceWith(mb).artistProfile('Sonce');
    expect(result['status'], 'ambiguous');
    expect(result['candidates'] as List, hasLength(2));
  });

  test('search never returns artists with hate-music tags', () async {
    mb.onSearch = (_) => [
          artistJson('bad', 'Bad', country: 'UA', tags: ['NSBM']),
          artistJson('ok', 'Ok', country: 'UA', tags: ['anti-nazi', 'punk']),
        ];
    final result = await serviceWith(mb).searchUkrainianArtists(genre: 'metal');
    expect((result['artists'] as List).map((a) => (a as Map)['mbid']), ['ok']);
  });

  test('ambiguous candidates are compact (at most 8 tags, no links)', () async {
    mb.onSearch = (_) => [
          artistJson('s1', 'Sonce',
              tags: [for (var i = 0; i < 20; i++) 't$i'], wikidata: 'Q1'),
          artistJson('s2', 'Sonce'),
        ];
    final result = await serviceWith(mb).artistProfile('Sonce');
    final first = (result['candidates'] as List).first as Map;
    expect(first['tags'] as List, hasLength(8));
    expect(first.containsKey('links'), isFalse);
    expect(first.containsKey('area'), isFalse);
  });
}
