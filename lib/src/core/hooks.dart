/// Optional hooks the core calls into; the MCP adapter provides them.
library;

import '../models/models.dart';

/// What the user answered when asked to pick one of several artists.
sealed class ArtistChoice {
  const ArtistChoice();
}

/// The user picked the artist with this MusicBrainz ID.
class Chosen extends ArtistChoice {
  const Chosen(this.mbid);
  final String mbid;
}

/// The user said none of the candidates is the right one.
class NoneOfThese extends ArtistChoice {
  const NoneOfThese();
}

/// No usable answer: declined, cancelled, timed out or not supported.
class NoAnswer extends ArtistChoice {
  const NoAnswer();
}

/// Asks the user to pick one of [candidates].
typedef ChooseArtist = Future<ArtistChoice> Function(List<Artist> candidates);

/// Reports progress of a long operation.
typedef ReportProgress = Future<void> Function(
  double progress,
  double total,
  String message,
);
