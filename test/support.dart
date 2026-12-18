import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ukr_music_mcp/src/http/http_gateway.dart';

/// Reads `test/fixtures/<name>` as JSON.
Object? fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync());

http.Response jsonResponse(Object? body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// A gateway with no rate limit, backed by [handler].
HttpGateway fakeGateway(Future<http.Response> Function(http.Request) handler) =>
    HttpGateway(
      inner: MockClient(handler),
      minIntervalByHost: const {},
      retryDelay: Duration.zero,
    );
