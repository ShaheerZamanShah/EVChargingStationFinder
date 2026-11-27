import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config.dart';

class NetworkException implements Exception {
  NetworkException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _client = http.Client();

Map<String, String> get _headers => {'User-Agent': AppConfig.userAgent, 'Accept': 'application/json'};

/// GET JSON, trying each base URL in order until one answers.
Future<dynamic> getJsonWithFallback(List<Uri> uris, {Duration timeout = const Duration(seconds: 15)}) async {
  Object? lastError;
  for (final uri in uris) {
    try {
      final res = await _client.get(uri, headers: _headers).timeout(timeout);
      if (res.statusCode == 200) return jsonDecode(utf8.decode(res.bodyBytes));
      lastError = 'HTTP ${res.statusCode}';
      // 400 means the request itself was bad — another server won't help.
      if (res.statusCode == 400) break;
    } on TimeoutException {
      lastError = 'timed out';
    } catch (e) {
      lastError = e;
    }
  }
  throw NetworkException('Network request failed ($lastError)');
}

/// POST a form as a "hedged" request: the first server is asked straight
/// away and each next one joins after [stagger] if no answer has arrived.
/// The first successful JSON response wins; it fails only when all fail.
/// Public Overpass servers are often slow or busy, so this keeps latency
/// close to the fastest healthy server without flooding all of them.
Future<dynamic> postFormWithFallback(List<Uri> uris, Map<String, String> form,
    {Duration timeout = const Duration(seconds: 30), Duration stagger = const Duration(seconds: 4)}) {
  final done = Completer<dynamic>();
  var pending = uris.length;
  Object? lastError;

  void fail(Object e) {
    lastError = e;
    pending--;
    if (pending == 0 && !done.isCompleted) {
      done.completeError(NetworkException('Network request failed ($lastError)'));
    }
  }

  for (var i = 0; i < uris.length; i++) {
    final uri = uris[i];
    Future<void>.delayed(stagger * i, () async {
      if (done.isCompleted) {
        pending--;
        return;
      }
      try {
        final res = await _client.post(uri, headers: _headers, body: form).timeout(timeout);
        if (res.statusCode != 200) return fail('HTTP ${res.statusCode}');
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        // Overpass reports runtime errors (e.g. timeouts) inside a 200 body.
        final remark = json is Map ? json['remark'] as String? : null;
        if (remark != null && remark.toLowerCase().contains('error')) return fail(remark);
        if (!done.isCompleted) done.complete(json);
        pending--;
      } on TimeoutException {
        fail('timed out');
      } catch (e) {
        fail(e);
      }
    });
  }
  return done.future;
}