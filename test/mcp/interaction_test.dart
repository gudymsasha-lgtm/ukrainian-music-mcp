import 'dart:async';

import 'package:mcp_dart/mcp_dart.dart'
    show ClientCapabilities, ElicitRequest, ElicitResult;
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/core/hooks.dart';
import 'package:ukr_music_mcp/src/mcp/interaction.dart';
import 'package:ukr_music_mcp/src/models/models.dart';

const _s1 = Artist(
  mbid: 's1',
  name: 'Sonce',
  disambiguation: 'Kyiv band',
  country: 'UA',
  begin: '2005-03-01',
);
const _s2 = Artist(mbid: 's2', name: 'Sonce');

ElicitResult _result(String action, [Map<String, dynamic>? content]) =>
    ElicitResult.fromJson({
      'action': action,
      if (content != null) 'content': content,
    });

void main() {
  test('candidateLabel joins non-empty parts', () {
    expect(candidateLabel(_s1), 'Sonce — Kyiv band, UA, 2005');
    expect(candidateLabel(_s2), 'Sonce (s2)');
    expect(
      candidateLabel(const Artist(mbid: '1a1a1a1a-0000-4000', name: 'X')),
      'X (1a1a1a1a)',
    );
  });

  test('artistElicitJson offers candidate ids and none', () {
    final json = artistElicitJson('Sonce', [_s1, _s2]);
    expect(json['mode'], 'form');
    expect(json['message'],
        'Several artists match "Sonce". Which one did you mean?');
    final schema = json['requestedSchema'] as Map;
    expect(schema['required'], ['artist']);
    final field = (schema['properties'] as Map)['artist'] as Map;
    final options = (field['oneOf'] as List).cast<Map>();
    expect(options.map((o) => o['const']), ['s1', 's2', 'none']);
    expect(options.map((o) => o['title']),
        ['Sonce — Kyiv band, UA, 2005', 'Sonce (s2)', 'None of these']);
    expect(field.containsKey('enum'), isFalse);
  });

  test('artistElicitJson offers at most five candidates', () {
    final many = [
      for (var i = 0; i < 8; i++) Artist(mbid: 'a$i', name: 'A'),
    ];
    final field = ((artistElicitJson('A', many)['requestedSchema']
        as Map)['properties'] as Map)['artist'] as Map;
    expect(field['oneOf'] as List, hasLength(6)); // 5 + none
  });

  test('artistElicitRequest builds a form request', () {
    final request = artistElicitRequest('Sonce', [_s1, _s2]);
    expect(request.message,
        'Several artists match "Sonce". Which one did you mean?');
  });

  test('choiceFromElicitResult maps accept, none, decline, cancel', () {
    expect(choiceFromElicitResult(_result('accept', {'artist': 's1'})),
        isA<Chosen>().having((c) => c.mbid, 'mbid', 's1'));
    expect(choiceFromElicitResult(_result('accept', {'artist': 'none'})),
        isA<NoneOfThese>());
    expect(choiceFromElicitResult(_result('decline')), isA<NoAnswer>());
    expect(choiceFromElicitResult(_result('cancel')), isA<NoAnswer>());
    expect(choiceFromElicitResult(_result('accept')), isA<NoAnswer>());
  });

  test('chooserFor is null when the client has no elicitation', () {
    expect(
      chooserFor(
        clientSupportsElicitation: false,
        query: 'Sonce',
        elicit: (_) async => _result('accept', {'artist': 's1'}),
      ),
      isNull,
    );
  });

  test('chooser returns the picked artist', () async {
    ElicitRequest? sent;
    final choose = chooserFor(
      clientSupportsElicitation: true,
      query: 'Sonce',
      elicit: (request) async {
        sent = request;
        return _result('accept', {'artist': 's2'});
      },
    )!;
    final choice = await choose([_s1, _s2]);
    expect(choice, isA<Chosen>().having((c) => c.mbid, 'mbid', 's2'));
    expect(sent?.message, contains('Sonce'));
  });

  test('chooser falls back to NoAnswer on error', () async {
    final choose = chooserFor(
      clientSupportsElicitation: true,
      query: 'Sonce',
      elicit: (_) async => throw StateError('client gone'),
    )!;
    expect(await choose([_s1, _s2]), isA<NoAnswer>());
  });

  test('chooser falls back to NoAnswer on timeout', () async {
    final choose = chooserFor(
      clientSupportsElicitation: true,
      query: 'Sonce',
      elicit: (_) => Completer<ElicitResult>().future, // never answers
      timeout: const Duration(milliseconds: 50),
    )!;
    expect(await choose([_s1, _s2]), isA<NoAnswer>());
  });

  test('progressFor is null without progressToken', () {
    expect(
      progressFor(
        progressToken: null,
        send: (p, {total, message}) async {},
      ),
      isNull,
    );
  });

  test('progressFor forwards progress, total and message', () async {
    final sent = <(double, double?, String?)>[];
    final report = progressFor(
      progressToken: 'token-1',
      send: (p, {total, message}) async => sent.add((p, total, message)),
    )!;
    await report(1, 4, 'Found Seed');
    expect(sent, [(1.0, 4.0, 'Found Seed')]);
  });

  test('supportsElicitation reads initialize capabilities too', () {
    final withForms =
        ClientCapabilities.fromJson({'elicitation': <String, dynamic>{}});
    final without = ClientCapabilities.fromJson(<String, dynamic>{});
    expect(supportsElicitation(null, null), isFalse);
    expect(
        supportsElicitation(null, withForms), isTrue); // declared at initialize
    expect(supportsElicitation(withForms, null), isTrue); // stateless request
    expect(supportsElicitation(null, without), isFalse);
  });

  test('chooser default guard is longer than the protocol timeout', () {
    expect(kElicitGuard > kElicitTimeout, isTrue);
    expect(kElicitTimeout < const Duration(seconds: 60), isTrue);
  });
}
