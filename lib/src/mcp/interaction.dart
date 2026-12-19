/// Elicitation (asking the user to pick an artist) and progress reporting,
/// built from what the MCP client supports.
library;

import 'package:mcp_dart/mcp_dart.dart'
    show ElicitRequest, ElicitResult, RequestHandlerExtra;

import '../core/hooks.dart';
import '../log.dart';
import '../models/models.dart';

const kNoneOfThese = 'none';
const kElicitTimeout = Duration(minutes: 2);
const _maxChoices = 5;

/// `Name — disambiguation, country, year`, skipping empty parts.
String candidateLabel(Artist a) {
  final year = (a.begin != null && a.begin!.length >= 4)
      ? a.begin!.substring(0, 4)
      : null;
  final details = [a.disambiguation, a.country, year]
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .toList();
  return details.isEmpty ? a.name : '${a.name} — ${details.join(', ')}';
}

/// The `elicitation/create` params as JSON: one required single-select
/// field `artist` with the candidates' MBIDs and "none".
///
/// Titles use `oneOf` with `const`/`title` pairs (titled single-select in
/// the current spec); mcp_dart rejects mixing it with legacy `enumNames`.
Map<String, Object?> artistElicitJson(String query, List<Artist> candidates) {
  final shown = candidates.take(_maxChoices).toList();
  final values = [for (final a in shown) a.mbid, kNoneOfThese];
  final titles = [for (final a in shown) candidateLabel(a), 'None of these'];
  return {
    'mode': 'form',
    'message': 'Several artists match "$query". Which one did you mean?',
    'requestedSchema': {
      'type': 'object',
      'properties': {
        'artist': {
          'type': 'string',
          'title': 'Artist',
          'oneOf': [
            for (var i = 0; i < values.length; i++)
              {'const': values[i], 'title': titles[i]},
          ],
        },
      },
      'required': ['artist'],
    },
  };
}

ElicitRequest artistElicitRequest(String query, List<Artist> candidates) =>
    ElicitRequest.fromJson(artistElicitJson(query, candidates));

/// Maps the user's answer to an [ArtistChoice].
ArtistChoice choiceFromElicitResult(ElicitResult result) {
  if (!result.accepted) return const NoAnswer();
  final picked = result.content?['artist'];
  if (picked == kNoneOfThese) return const NoneOfThese();
  if (picked is String && picked.isNotEmpty) return Chosen(picked);
  return const NoAnswer();
}

/// Whether the client said it can show elicitation forms.
bool supportsElicitation(RequestHandlerExtra extra) =>
    extra.clientCapabilities?.elicitation != null;

/// A [ChooseArtist] that asks through [elicit], or null when the client
/// cannot show forms. Errors and timeouts become [NoAnswer].
ChooseArtist? chooserFor({
  required bool clientSupportsElicitation,
  required String query,
  required Future<ElicitResult> Function(ElicitRequest request) elicit,
  Duration timeout = kElicitTimeout,
}) {
  if (!clientSupportsElicitation) return null;
  return (candidates) async {
    try {
      final result =
          await elicit(artistElicitRequest(query, candidates)).timeout(timeout);
      return choiceFromElicitResult(result);
    } catch (e) {
      log('elicitation failed, keeping the candidate list: $e');
      return const NoAnswer();
    }
  };
}

/// A [ReportProgress] that sends MCP progress notifications, or null when
/// the request carried no progress token.
ReportProgress? progressFor({
  required Object? progressToken,
  required Future<void> Function(double progress,
          {double? total, String? message})
      send,
}) {
  if (progressToken == null) return null;
  return (progress, total, message) =>
      send(progress, total: total, message: message);
}
