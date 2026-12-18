final _mbid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Whether [value] looks like a MusicBrainz ID (a UUID).
bool isMbid(String value) => _mbid.hasMatch(value.trim());
