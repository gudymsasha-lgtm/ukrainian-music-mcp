import '../models/models.dart';
import '../sources/musicbrainz_client.dart';

/// Decides whether an artist is Ukrainian: their country is UA, or their
/// area / begin area lies inside Ukraine.
class UkrainianCheck {
  UkrainianCheck(this._mb);

  final MusicBrainzClient _mb;
  final _areas = <String, Area>{};

  static const _maxDepth = 4;

  Future<bool> isUkrainian(Artist artist) async {
    if (artist.country == 'UA') return true;
    final refs = [artist.area, artist.beginArea].whereType<AreaRef>().toList();
    if (refs.any((r) => _hasUaSubdivision(r.iso31662Codes))) return true;
    for (final ref in refs) {
      if (await _insideUkraine(ref.mbid)) return true;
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
      final parent = area.partOf;
      if (parent != null && _hasUaSubdivision(parent.iso31662Codes)) {
        return true;
      }
      current = parent?.mbid;
    }
    return false;
  }

  Future<Area> _area(String mbid) async =>
      _areas[mbid] ??= await _mb.getArea(mbid);

  static bool _hasUaSubdivision(List<String> codes) =>
      codes.any((c) => c.startsWith('UA-'));
}
