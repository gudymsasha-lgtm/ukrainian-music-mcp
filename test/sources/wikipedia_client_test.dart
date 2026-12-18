import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/sources/wikipedia_client.dart';

import '../support.dart';

void main() {
  test('ukSummary follows ukwiki sitelink', () async {
    final requested = <Uri>[];
    final wiki = WikipediaClient(
      fakeGateway((http.Request req) async {
        requested.add(req.url);
        if (req.url.host == 'www.wikidata.org') {
          return jsonResponse({
            'entities': {
              'Q1': {
                'sitelinks': {
                  'ukwiki': {'title': 'Океан Ельзи'},
                },
              },
            },
          });
        }
        return jsonResponse({
          'extract': 'Український рок-гурт.',
          'content_urls': {
            'desktop': {'page': 'https://uk.wikipedia.org/wiki/Океан_Ельзи'},
          },
        });
      }),
    );

    final summary = await wiki.ukSummary('Q1');

    expect(requested.first.path, '/wiki/Special:EntityData/Q1.json');
    expect(requested.last.host, 'uk.wikipedia.org');
    expect(
      Uri.decodeFull(requested.last.path),
      '/api/rest_v1/page/summary/Океан_Ельзи',
    );
    expect(summary?.title, 'Океан Ельзи');
    expect(summary?.extract, 'Український рок-гурт.');
    expect(summary?.url, 'https://uk.wikipedia.org/wiki/Океан_Ельзи');
  });

  test('ukSummary returns null when no ukwiki', () async {
    final wiki = WikipediaClient(
      fakeGateway((_) async => jsonResponse({
            'entities': {
              'Q2': {
                'sitelinks': {
                  'enwiki': {'title': 'X'},
                },
              },
            },
          })),
    );
    expect(await wiki.ukSummary('Q2'), isNull);
  });

  test('ukSummary returns null on upstream error', () async {
    final wiki =
        WikipediaClient(fakeGateway((_) async => jsonResponse({}, 500)));
    expect(await wiki.ukSummary('Q3'), isNull);
  });
}
