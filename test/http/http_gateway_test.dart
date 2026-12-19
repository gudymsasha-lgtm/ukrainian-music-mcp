import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/http/disk_cache.dart';
import 'package:ukr_music_mcp/src/http/http_gateway.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

final _mb1 = Uri.parse('https://musicbrainz.org/ws/2/artist?query=a&fmt=json');
final _mb2 = Uri.parse('https://musicbrainz.org/ws/2/artist?query=b&fmt=json');
final _lb1 = Uri.parse('https://labs.api.listenbrainz.org/x?a=1');
final _lb2 = Uri.parse('https://labs.api.listenbrainz.org/x?a=2');

void main() {
  test('sends User-Agent on every request', () async {
    final agents = <String?>[];
    final gw = HttpGateway(
      inner: MockClient((req) async {
        agents.add(req.headers['user-agent'] ?? req.headers['User-Agent']);
        return _json({'ok': true});
      }),
    );
    await gw.getJson(_lb1, service: 'listenbrainz');
    await gw.getJson(_lb2, service: 'listenbrainz');
    expect(agents, [kUserAgent, kUserAgent]);
  });

  test('spaces musicbrainz.org requests by >= 1100 ms', () async {
    final gw = HttpGateway(inner: MockClient((_) async => _json({})));
    final watch = Stopwatch()..start();
    await gw.getJson(_mb1, service: 'musicbrainz');
    await gw.getJson(_mb2, service: 'musicbrainz');
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(1100));
  });

  test('does not throttle other hosts', () async {
    final gw = HttpGateway(inner: MockClient((_) async => _json({})));
    final watch = Stopwatch()..start();
    await gw.getJson(_lb1, service: 'listenbrainz');
    await gw.getJson(_lb2, service: 'listenbrainz');
    expect(watch.elapsedMilliseconds, lessThan(300));
  });

  test('serves repeated URI from cache within TTL', () async {
    var calls = 0;
    final gw = HttpGateway(
      inner: MockClient((_) async {
        calls++;
        return _json({'n': calls});
      }),
    );
    final a = await gw.getJson(_lb1, service: 'listenbrainz');
    final b = await gw.getJson(_lb1, service: 'listenbrainz');
    expect(calls, 1);
    expect(b, a);
  });

  test('refetches after TTL', () async {
    var calls = 0;
    var clock = DateTime(2026, 12, 18);
    final gw = HttpGateway(
      inner: MockClient((_) async {
        calls++;
        return _json({'n': calls});
      }),
      now: () => clock,
    );
    await gw.getJson(_lb1, service: 'listenbrainz');
    clock = clock.add(const Duration(hours: 25));
    await gw.getJson(_lb1, service: 'listenbrainz');
    expect(calls, 2);
  });

  test('retries once on 503 then succeeds', () async {
    final statuses = [503, 200];
    final gw = HttpGateway(
      inner: MockClient((_) async => _json({'ok': true}, statuses.removeAt(0))),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    final result = await gw.getJson(_mb1, service: 'musicbrainz');
    expect(result, {'ok': true});
  });

  test('throws UpstreamException when still busy after all retries', () async {
    final gw = HttpGateway(
      inner: MockClient((_) async => _json({}, 503)),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    expect(
      () => gw.getJson(_mb1, service: 'musicbrainz'),
      throwsA(
        isA<UpstreamException>()
            .having((e) => e.statusCode, 'statusCode', 503)
            .having((e) => e.service, 'service', 'musicbrainz'),
      ),
    );
  });

  test('throws UpstreamException on network error', () async {
    final gw = HttpGateway(
      inner: MockClient((_) async => throw http.ClientException('offline')),
      minIntervalByHost: const {},
    );
    expect(
      () => gw.getJson(_mb1, service: 'musicbrainz'),
      throwsA(
        isA<UpstreamException>().having((e) => e.statusCode, 'status', null),
      ),
    );
  });

  test('getJsonList returns a JSON array', () async {
    final gw = HttpGateway(inner: MockClient((_) async => _json([1, 2])));
    expect(await gw.getJsonList(_lb1, service: 'listenbrainz'), [1, 2]);
  });

  test('retries once on network error then succeeds', () async {
    var calls = 0;
    final gw = HttpGateway(
      inner: MockClient((_) async {
        calls++;
        if (calls == 1) throw http.ClientException('flaky');
        return _json({'ok': true});
      }),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    expect(await gw.getJson(_mb1, service: 'musicbrainz'), {'ok': true});
    expect(calls, 2);
  });

  test('times out a stalled request', () async {
    var calls = 0;
    final gw = HttpGateway(
      inner: MockClient((_) {
        calls++;
        return Completer<http.Response>().future; // never completes
      }),
      requestTimeout: const Duration(milliseconds: 50),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    await expectLater(
      gw.getJson(_mb1, service: 'musicbrainz'),
      throwsA(
        isA<UpstreamException>().having((e) => e.statusCode, 'status', null),
      ),
    );
    expect(calls, 2);
  });

  test('retries a busy server up to three times', () async {
    final statuses = [503, 429, 503, 200];
    var calls = 0;
    final gw = HttpGateway(
      inner: MockClient((_) async {
        calls++;
        return _json({'ok': true}, statuses.removeAt(0));
      }),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    expect(await gw.getJson(_mb1, service: 'musicbrainz'), {'ok': true});
    expect(calls, 4);
  });

  test('gives up after the fourth busy answer', () async {
    var calls = 0;
    final gw = HttpGateway(
      inner: MockClient((_) async {
        calls++;
        return _json({}, 503);
      }),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    await expectLater(
      gw.getJson(_mb1, service: 'musicbrainz'),
      throwsA(isA<UpstreamException>()),
    );
    expect(calls, 4);
  });

  test('backs off exponentially between busy retries', () async {
    final statuses = [503, 503, 200];
    final gw = HttpGateway(
      inner: MockClient((_) async => _json({}, statuses.removeAt(0))),
      retryDelay: const Duration(milliseconds: 100),
      minIntervalByHost: const {},
    );
    final watch = Stopwatch()..start();
    await gw.getJson(_mb1, service: 'musicbrainz');
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(300)); // 100 + 200
  });

  test('honours Retry-After on a busy answer', () async {
    final responses = [
      http.Response('{}', 503, headers: {'retry-after': '1'}),
      _json({'ok': true}),
    ];
    final gw = HttpGateway(
      inner: MockClient((_) async => responses.removeAt(0)),
      retryDelay: Duration.zero,
      minIntervalByHost: const {},
    );
    final watch = Stopwatch()..start();
    await gw.getJson(_mb1, service: 'musicbrainz');
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(1000));
  });

  group('disk cache', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('ukr_gw_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    HttpGateway gateway(DiskCache disk, void Function() onCall) => HttpGateway(
          inner: MockClient((_) async {
            onCall();
            return _json({'from': 'network'});
          }),
          minIntervalByHost: const {},
          diskCache: disk,
        );

    test('disk hit avoids the network', () async {
      final disk = DiskCache(temp);
      await disk.write(_lb1, {'from': 'disk'});
      var calls = 0;
      final result =
          await gateway(disk, () => calls++).getJson(_lb1, service: 'lb');
      expect(result, {'from': 'disk'});
      expect(calls, 0);
    });

    test('network result is written to disk', () async {
      final disk = DiskCache(temp);
      await gateway(disk, () {}).getJson(_lb1, service: 'lb');
      expect(
        File('${temp.path}${Platform.pathSeparator}${DiskCache.fileNameFor(_lb1)}')
            .existsSync(),
        isTrue,
      );
    });

    test('second gateway on same dir reads from disk', () async {
      var calls = 0;
      await gateway(DiskCache(temp), () => calls++)
          .getJson(_lb1, service: 'lb');
      await gateway(DiskCache(temp), () => calls++)
          .getJson(_lb1, service: 'lb');
      expect(calls, 1);
    });

    test('gateway works when disk cache fails', () async {
      final notADir = File('${temp.path}${Platform.pathSeparator}plain.txt')
        ..writeAsStringSync('x');
      var calls = 0;
      final result =
          await gateway(DiskCache(Directory(notADir.path)), () => calls++)
              .getJson(_lb1, service: 'lb');
      expect(result, {'from': 'network'});
      expect(calls, 1);
    });
  });
}
