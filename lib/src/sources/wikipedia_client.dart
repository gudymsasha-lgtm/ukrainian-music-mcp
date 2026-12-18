import '../http/http_gateway.dart';
import '../log.dart';

class WikiSummary {
  const WikiSummary({
    required this.title,
    required this.extract,
    required this.url,
  });

  final String title;
  final String extract;
  final String url;

  Map<String, Object?> toJson() => {
        'title': title,
        'extract': extract,
        'url': url,
      };
}

/// Short descriptions from Ukrainian Wikipedia, found through Wikidata.
class WikipediaClient {
  WikipediaClient(this._gw);

  final HttpGateway _gw;

  /// Summary of the Ukrainian Wikipedia article linked from [wikidataId],
  /// or null when there is none or anything fails.
  Future<WikiSummary?> ukSummary(String wikidataId) async {
    try {
      final entity = await _gw.getJson(
        Uri.https(
            'www.wikidata.org', '/wiki/Special:EntityData/$wikidataId.json'),
        service: 'wikidata',
      );
      final entities = entity['entities'];
      if (entities is! Map || entities.isEmpty) return null;
      final first = entities.values.first;
      final sitelinks = first is Map ? first['sitelinks'] : null;
      final ukwiki = sitelinks is Map ? sitelinks['ukwiki'] : null;
      final title = ukwiki is Map ? ukwiki['title'] : null;
      if (title is! String || title.isEmpty) return null;

      final pageName = title.replaceAll(' ', '_');
      final summary = await _gw.getJson(
        Uri.https('uk.wikipedia.org', '/api/rest_v1/page/summary/$pageName'),
        service: 'wikipedia',
      );
      final extract = summary['extract'];
      if (extract is! String || extract.isEmpty) return null;
      final urls = summary['content_urls'];
      final desktop = urls is Map ? urls['desktop'] : null;
      final page = desktop is Map ? desktop['page'] : null;
      return WikiSummary(
        title: title,
        extract: extract,
        url: page is String ? page : 'https://uk.wikipedia.org/wiki/$pageName',
      );
    } on UpstreamException catch (e) {
      log('Wikipedia summary unavailable for $wikidataId: $e');
      return null;
    }
  }
}
