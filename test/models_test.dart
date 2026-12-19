import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/models/models.dart';

void main() {
  test('isBlockedTag catches hate-music tags', () {
    for (final tag in [
      'nsbm',
      'NSBM',
      'national socialist black metal',
      'white power',
      'RAC',
      'rock against communism',
      'neo-nazi',
    ]) {
      expect(isBlockedTag(tag), isTrue, reason: tag);
    }
  });

  test('isBlockedTag lets ordinary and anti-fascist tags through', () {
    for (final tag in [
      'black metal',
      'folk',
      'anti-nazi',
      'racing',
      'ukrainian'
    ]) {
      expect(isBlockedTag(tag), isFalse, reason: tag);
    }
  });

  test('summary JSON has no links, members or areas and at most 8 tags', () {
    final artist = Artist.fromJson({
      'id': 'x',
      'name': 'X',
      'area': {'id': 'a', 'name': 'Ukraine'},
      'tags': [
        for (var i = 0; i < 12; i++) {'name': 't$i', 'count': 12 - i},
      ],
      'relations': [
        {
          'type': 'official homepage',
          'url': {'resource': 'https://x.example'},
        },
      ],
    });
    final json = artist.toSummaryJson();
    expect(json.keys, isNot(contains('links')));
    expect(json.keys, isNot(contains('area')));
    expect(json['tags'] as List, hasLength(8));
  });
}
