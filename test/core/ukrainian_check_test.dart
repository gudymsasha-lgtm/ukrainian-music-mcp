import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/core/ukrainian_check.dart';
import 'package:ukr_music_mcp/src/models/models.dart';
import 'package:ukr_music_mcp/src/sources/musicbrainz_client.dart';

import '../support.dart';

/// Area lookups served from this map: id → MusicBrainz area JSON.
final _areas = <String, Map<String, Object?>>{
  // Lviv → (no codes) → Lviv Oblast → Ukraine
  'lviv': {
    'id': 'lviv',
    'name': 'Lviv',
    'relations': [
      {
        'type': 'part of',
        'direction': 'backward',
        'area': {'id': 'lviv-oblast', 'name': 'Lviv Oblast'},
      },
    ],
  },
  'lviv-oblast': {
    'id': 'lviv-oblast',
    'name': 'Lviv Oblast',
    'relations': [
      {
        'type': 'part of',
        'direction': 'backward',
        'area': {'id': 'ukraine', 'name': 'Ukraine'},
      },
    ],
  },
  'ukraine': {
    'id': 'ukraine',
    'name': 'Ukraine',
    'iso-3166-1-codes': ['UA'],
  },
  // Kraków → Lesser Poland → Poland
  'krakow': {
    'id': 'krakow',
    'name': 'Kraków',
    'relations': [
      {
        'type': 'part of',
        'direction': 'backward',
        'area': {
          'id': 'lesser-poland',
          'name': 'Lesser Poland',
          'iso-3166-2-codes': ['PL-12'],
        },
      },
    ],
  },
  'lesser-poland': {
    'id': 'lesser-poland',
    'name': 'Lesser Poland',
    'iso-3166-2-codes': ['PL-12'],
    'relations': [
      {
        'type': 'part of',
        'direction': 'backward',
        'area': {'id': 'poland', 'name': 'Poland'},
      },
    ],
  },
  'poland': {
    'id': 'poland',
    'name': 'Poland',
    'iso-3166-1-codes': ['PL'],
  },
};

void main() {
  late Map<String, int> lookups;
  late UkrainianCheck check;

  setUp(() {
    lookups = {};
    check = UkrainianCheck(
      MusicBrainzClient(
        fakeGateway((http.Request req) async {
          final id = req.url.pathSegments.last;
          lookups[id] = (lookups[id] ?? 0) + 1;
          final area = _areas[id];
          return area == null ? jsonResponse({}, 404) : jsonResponse(area);
        }),
      ),
    );
  });

  Artist artist({String? country, AreaRef? area, AreaRef? beginArea}) => Artist(
        mbid: 'x',
        name: 'X',
        country: country,
        area: area,
        beginArea: beginArea,
      );

  test('country UA is Ukrainian', () async {
    expect(await check.isUkrainian(artist(country: 'UA')), isTrue);
    expect(lookups, isEmpty);
  });

  test('area with UA- iso-3166-2 code is Ukrainian', () async {
    final a = artist(
      area: const AreaRef(mbid: 'k', name: 'Kyiv', iso31662Codes: ['UA-30']),
    );
    expect(await check.isUkrainian(a), isTrue);
    expect(lookups, isEmpty);
  });

  test('city area resolves via part-of chain to UA', () async {
    final a = artist(beginArea: const AreaRef(mbid: 'lviv', name: 'Lviv'));
    expect(await check.isUkrainian(a), isTrue);
    expect(lookups.keys, containsAll(['lviv', 'lviv-oblast', 'ukraine']));
  });

  test('Polish city is not Ukrainian', () async {
    final a = artist(area: const AreaRef(mbid: 'krakow', name: 'Kraków'));
    expect(await check.isUkrainian(a), isFalse);
  });

  test('artist without country or areas is not Ukrainian', () async {
    expect(await check.isUkrainian(artist()), isFalse);
  });

  test('area lookups are cached', () async {
    final a = artist(beginArea: const AreaRef(mbid: 'lviv', name: 'Lviv'));
    await check.isUkrainian(a);
    await check.isUkrainian(a);
    expect(lookups['lviv'], 1);
    expect(lookups['lviv-oblast'], 1);
  });

  test('stops walking at the first foreign code', () async {
    final a = artist(area: const AreaRef(mbid: 'krakow', name: 'Kraków'));
    expect(await check.isUkrainian(a), isFalse);
    expect(lookups, {'krakow': 1}); // Lesser Poland is PL-12: no more lookups
  });

  test('known foreign country without begin area needs no lookups', () async {
    final a = artist(
      country: 'US',
      area: const AreaRef(mbid: 'lviv', name: 'Somewhere'),
    );
    expect(await check.isUkrainian(a), isFalse);
    expect(lookups, isEmpty);
  });

  test('foreign country but Ukrainian begin area is Ukrainian', () async {
    final a = artist(
      country: 'US',
      beginArea: const AreaRef(mbid: 'lviv', name: 'Lviv'),
    );
    expect(await check.isUkrainian(a), isTrue);
  });

  test('ref with a foreign country code is skipped without lookup', () async {
    final a = artist(
      area:
          const AreaRef(mbid: 'poland', name: 'Poland', iso31661Codes: ['PL']),
    );
    expect(await check.isUkrainian(a), isFalse);
    expect(lookups, isEmpty);
  });

  test('failed area lookup counts as not Ukrainian', () async {
    final a = artist(beginArea: const AreaRef(mbid: 'missing', name: '?'));
    expect(await check.isUkrainian(a), isFalse);
  });

  test('fast check uses country and codes only, never looks up', () {
    expect(check.isUkrainianFast(artist(country: 'UA')), isTrue);
    expect(
      check.isUkrainianFast(
        artist(
            area: const AreaRef(
                mbid: 'k', name: 'Kyiv', iso31662Codes: ['UA-30'])),
      ),
      isTrue,
    );
    expect(
      check.isUkrainianFast(
        artist(
            area: const AreaRef(
                mbid: 'u', name: 'Ukraine', iso31661Codes: ['UA'])),
      ),
      isTrue,
    );
    // A bare city reference is not enough without a lookup.
    expect(
      check.isUkrainianFast(
        artist(beginArea: const AreaRef(mbid: 'lviv', name: 'Lviv')),
      ),
      isFalse,
    );
    expect(lookups, isEmpty);
  });
}
