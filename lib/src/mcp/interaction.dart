/// Elicitation (asking the user to pick an artist) and progress reporting,
/// built from what the MCP client supports.
library;

import 'package:mcp_dart/mcp_dart.dart'
    show ClientCapabilities, ElicitRequest, ElicitResult;

import '../core/hooks.dart';
import '../log.dart';
import '../models/models.dart';

const kNoneOfThese = 'none';

/// How long the protocol waits for the user's answer: under the ~60 s most
/// clients allow a tool call, so the candidate list still arrives in time.
const kElicitTimeout = Duration(seconds: 50);

/// Outer guard, a little longer so the protocol timeout fires first and the
/// client's form gets cancelled properly.
const kElicitGuard = Duration(seconds: 55);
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
  if (details.isEmpty) {
    // Without details several candidates would look identical in the form.
    final shortId = a.mbid.length > 8 ? a.mbid.substring(0, 8) : a.mbid;
    return '${a.name} ($shortId)';
  }
  return '${a.name} — ${details.join(', ')}';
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

/// Whether the client can show elicitation forms. Stateless clients send
/// their capabilities with each request ([fromRequest]); most clients declare
/// them once, at `initialize` ([fromInitialize]).
bool supportsElicitation(
  ClientCapabilities? fromRequest,
  ClientCapabilities? fromInitialize,
) =>
    (fromRequest ?? fromInitialize)?.elicitation?.supportsForm ?? false;

/// A [ChooseArtist] that asks through [elicit], or null when the client
/// cannot show forms. Errors and timeouts become [NoAnswer].
ChooseArtist? chooserFor({
  required bool clientSupportsElicitation,
  required String query,
  required Future<ElicitResult> Function(ElicitRequest request) elicit,
  Duration timeout = kElicitGuard,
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
