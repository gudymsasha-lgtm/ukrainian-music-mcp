import '../http/http_gateway.dart';
import '../log.dart';
import '../models/models.dart';
import '../sources/musicbrainz_client.dart';

/// Decides whether an artist is Ukrainian: their country is UA, or their
/// area / begin area lies inside Ukraine.
///
/// Never throws: when an area lookup fails the artist counts as not
/// Ukrainian, so one bad request cannot sink a whole search.
class UkrainianCheck {
  UkrainianCheck(this._mb);

  final MusicBrainzClient _mb;
  final _areas = <String, Area>{};

  static const _maxDepth = 4;

  /// Ukrainian judging only by what the artist record already holds
  /// (country and area codes): no requests. Used where many candidates are
  /// checked, to stay within MusicBrainz's 1 request per second.
  bool isUkrainianFast(Artist artist) {
    if (artist.country == 'UA') return true;
    return [artist.area, artist.beginArea].whereType<AreaRef>().any(
          (r) =>
              r.iso31661Codes.contains('UA') ||
              _hasUaSubdivision(r.iso31662Codes),
        );
  }

  Future<bool> isUkrainian(Artist artist) async {
    if (artist.country == 'UA') return true;
    final refs = [artist.area, artist.beginArea].whereType<AreaRef>().toList();
    if (refs.any((r) => _hasUaSubdivision(r.iso31662Codes))) return true;
    // A known foreign country and no begin area: nothing left to check.
    if (artist.country != null && artist.beginArea == null) return false;
    try {
      for (final ref in refs) {
        if (_isForeign(ref.iso31661Codes, ref.iso31662Codes)) continue;
        if (await _insideUkraine(ref.mbid)) return true;
      }
    } on UpstreamException catch (e) {
      log('Area lookup failed for ${artist.name}, treating as not Ukrainian: $e');
    }
    return false;
  }

  Future<bool> _insideUkraine(String mbid) async {
    String? current = mbid;
    for (var depth = 0; depth < _maxDepth && current != null; depth++) {
      final area = await _area(current);
      if (area.iso31661Codes.contains('UA') ||
          _hasUaSubdivision(area.iso31662Codes)) {
        return true;
      }
      if (_isForeign(area.iso31661Codes, area.iso31662Codes)) return false;
      final parent = area.partOf;
      if (parent != null) {
        if (parent.iso31661Codes.contains('UA') ||
            _hasUaSubdivision(parent.iso31662Codes)) {
          return true;
        }
        if (_isForeign(parent.iso31661Codes, parent.iso31662Codes)) {
          return false;
        }
      }
      current = parent?.mbid;
    }
    return false;
  }

  Future<Area> _area(String mbid) async =>
      _areas[mbid] ??= await _mb.getArea(mbid);

  static bool _hasUaSubdivision(List<String> codes) =>
      codes.any((c) => c.startsWith('UA-'));

  /// Any country or subdivision code that is not Ukrainian.
  static bool _isForeign(List<String> countryCodes, List<String> subCodes) =>
      countryCodes.any((c) => c != 'UA') ||
      subCodes.any((c) => !c.startsWith('UA-'));
}
