import 'dart:convert';

import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/data/genres.dart';
import 'package:ukr_music_mcp/src/mcp/prompts.dart';
import 'package:ukr_music_mcp/src/mcp/resources.dart';

import '../fakes.dart';

void main() {
  test('genres resource lists kGenres', () {
    expect(jsonDecode(genresJson()), kGenres);
  });

  test('regions resource has regions and cities', () {
    final json = jsonDecode(regionsJson()) as Map;
    expect(json['regions'], contains('Lviv Oblast'));
    expect(json['cities'], contains('Kharkiv'));
  });

  test('artist resource template returns profile JSON', () async {
    final mb = FakeMusicBrainz();
    const id = '1a1a1a1a-0000-4000-8000-000000000001';
    mb.artists[id] = artistJson(id, 'Okean Elzy', country: 'UA');
    final json = jsonDecode(
      await artistResourceJson(serviceWith(mb, ukrainian: {id}), id),
    ) as Map;
    expect(json['status'], 'ok');
    expect((json['artist'] as Map)['name'], 'Okean Elzy');
  });

  test('template variable may be a list', () {
    expect(mbidFromVariable(['abc', 'def']), 'abc');
    expect(mbidFromVariable('abc'), 'abc');
    expect(mbidFromVariable(null), '');
  });

  test('friday_bar_playlist renders genre and city into the message', () {
    final text = fridayBarPlaylistText(genre: 'rock', city: 'Lviv');
    expect(text,
        contains('Ukrainian songs in genre rock from artists from Lviv.'));
    expect(text, contains('search_ukrainian_artists'));
    expect(fridayBarPlaylistText(), contains('Ukrainian songs. Use'));
  });

  test('compare and ukrainize prompts include their arguments', () {
    expect(compareArtistsText('A', 'B'), contains('A and B'));
    expect(ukrainizePlaylistText('Queen - Bohemian Rhapsody'),
        endsWith('Queen - Bohemian Rhapsody'));
  });

  test('genre completion matches prefix "ro" → rock', () {
    expect(completeGenre('ro'), ['rock']);
    expect(completeGenre('R&'), ['r&b']);
  });

  test('city completion matches prefix', () {
    expect(completeCity('kh'), ['Kharkiv', 'Khmelnytskyi', 'Kherson']);
  });

  test('artist completion queries country:UA with prefix', () async {
    final mb = FakeMusicBrainz();
    mb.onSearch = (_) => [
          artistJson('a', 'Okean Elzy'),
          artistJson('b', 'Okean Elzy'),
        ];
    expect(await completeArtist(mb.client, 'Okea'), ['Okean Elzy']);
    expect(mb.searches.single, 'artist:Okea* AND country:UA');
  });

  test('artist completion escapes spaces and drops symbols', () async {
    final mb = FakeMusicBrainz();
    await completeArtist(mb.client, 'Okean (El');
    expect(mb.searches.single, r'artist:Okean\ El* AND country:UA');
  });

  test('artist completion returns [] on upstream error', () async {
    final mb = FakeMusicBrainz()..failSearch = true;
    expect(await completeArtist(mb.client, 'Okea'), isEmpty);
  });

  test('artist completion of blank prefix does not search', () async {
    final mb = FakeMusicBrainz();
    expect(await completeArtist(mb.client, '  '), isEmpty);
    expect(mb.searches, isEmpty);
  });

  test('prompt names are fixed', () {
    expect(kPromptNames, [
      'friday_bar_playlist',
      'retro_90s_evening',
      'compare_artists',
      'ukrainize_playlist',
    ]);
  });
}
