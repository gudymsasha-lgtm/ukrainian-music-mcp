import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../log.dart';

const kUserAgent =
    'ukrainian-music-mcp/0.1.0 ( https://github.com/gudymsasha-lgtm/ukrainian-music-mcp )';

/// An upstream service (MusicBrainz, ListenBrainz, Wikipedia...) failed.
class UpstreamException implements Exception {
  const UpstreamException(this.service, this.statusCode, this.message);

  final String service;

  /// HTTP status, or null for a network error.
  final int? statusCode;
  final String message;

  @override
  String toString() =>
      'UpstreamException($service, ${statusCode ?? 'network error'}): $message';
}

/// Shared HTTP access: User-Agent, per-host rate limit, in-memory cache and
/// one retry on 503/429.
class HttpGateway {
  HttpGateway({
    http.Client? inner,
    this.minIntervalByHost = const {
      'musicbrainz.org': Duration(milliseconds: 1100),
    },
    this.cacheTtl = const Duration(hours: 24),
    this.retryDelay = const Duration(seconds: 2),
    this.requestTimeout = const Duration(seconds: 15),
    this.userAgent = kUserAgent,
    DateTime Function()? now,
  })  : _inner = inner ?? http.Client(),
        _now = now ?? DateTime.now;

  final http.Client _inner;
  final Map<String, Duration> minIntervalByHost;
  final Duration cacheTtl;
  final Duration retryDelay;

  /// A request that takes longer than this counts as a network error.
  final Duration requestTimeout;
  final String userAgent;
  final DateTime Function() _now;

  final _cache = <Uri, ({DateTime at, Object? body})>{};
  final _nextSlot = <String, DateTime>{};

  /// GETs [uri] and returns a JSON object.
  Future<Map<String, dynamic>> getJson(
    Uri uri, {
    required String service,
  }) async {
    final body = await _fetch(uri, service);
    if (body is Map<String, dynamic>) return body;
    throw UpstreamException(service, 200, 'Expected a JSON object from $uri');
  }

  /// GETs [uri] and returns a JSON array.
  Future<List<dynamic>> getJsonList(
    Uri uri, {
    required String service,
  }) async {
    final body = await _fetch(uri, service);
    if (body is List<dynamic>) return body;
    throw UpstreamException(service, 200, 'Expected a JSON array from $uri');
  }

  Future<Object?> _fetch(Uri uri, String service) async {
    final cached = _cache[uri];
    if (cached != null && _now().difference(cached.at) < cacheTtl) {
      return cached.body;
    }
    for (var attempt = 1;; attempt++) {
      await _throttle(uri.host);
      final http.Response response;
      try {
        response = await _inner.get(
          uri,
          headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
        ).timeout(requestTimeout);
      } on Exception catch (e) {
        if (attempt == 1) {
          log('$service network error ($e), retrying once');
          await Future<void>.delayed(retryDelay);
          continue;
        }
        throw UpstreamException(service, null, e.toString());
      }
      final status = response.statusCode;
      if ((status == 503 || status == 429) && attempt == 1) {
        log('$service returned $status, retrying once');
        await Future<void>.delayed(retryDelay);
        continue;
      }
      if (status < 200 || status >= 300) {
        throw UpstreamException(service, status, 'HTTP $status for $uri');
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException catch (e) {
        throw UpstreamException(service, status, 'Invalid JSON: $e');
      }
      _cache[uri] = (at: _now(), body: decoded);
      return decoded;
    }
  }

  Duration? _intervalFor(String host) {
    for (final entry in minIntervalByHost.entries) {
      if (host == entry.key || host.endsWith('.${entry.key}')) {
        return entry.value;
      }
    }
    return null;
  }

  Future<void> _throttle(String host) async {
    final interval = _intervalFor(host);
    if (interval == null) return;
    final now = DateTime.now();
    final slot = _nextSlot[host];
    final start = (slot == null || slot.isBefore(now)) ? now : slot;
    _nextSlot[host] = start.add(interval);
    final wait = start.difference(now);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }
}
