import '../http/http_gateway.dart';
import '../models/models.dart';
import '../sources/musicbrainz_client.dart';
import 'ids.dart';
import 'lucene.dart';

sealed class ArtistResolution {
  const ArtistResolution();
}

class Found extends ArtistResolution {
  const Found(this.artist);
  final Artist artist;
}

class Ambiguous extends ArtistResolution {
  const Ambiguous(this.candidates);
  final List<Artist> candidates;
}

class NotFound extends ArtistResolution {
  const NotFound();
}

/// Turns what the user typed (a name or an MBID) into one artist.
class ArtistResolver {
  ArtistResolver(this._mb);

  final MusicBrainzClient _mb;

  Future<ArtistResolution> resolve(String nameOrMbid) async {
    final input = nameOrMbid.trim();
    if (input.isEmpty) return const NotFound();

    if (isMbid(input)) {
      try {
        return Found(await _mb.getArtist(input));
      } on UpstreamException catch (e) {
        if (e.statusCode == 404 || e.statusCode == 400) return const NotFound();
        rethrow;
      }
    }

    final quoted = luceneQuote(input);
    final hits = await _mb.searchArtists(
      'artist:$quoted OR alias:$quoted',
      limit: 5,
    );
    if (hits.isEmpty) return const NotFound();

    final lower = input.toLowerCase();
    final exact = hits.where((a) => a.name.toLowerCase() == lower).toList();
    if (exact.length > 1) return Ambiguous(exact.take(5).toList());
    final chosen = exact.isNotEmpty ? exact.single : hits.first;
    return Found(await _mb.getArtist(chosen.mbid));
  }
}
