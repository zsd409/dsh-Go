// Serves the bundled 月夜魔女猫 Live2D stage to its WebView from loopback. The
// assets live in the app bundle, but the page loads its script, textures and
// rig over HTTP from the same origin, which a file:// page cannot do. Any app
// on the phone can reach a loopback port, so every path starts with a
// per-launch random token; nothing else answers.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

/// The asset directory registered in pubspec.yaml.
const live2DAssetPrefix = 'assets/inkfly/live2d';

const _contentTypes = <String, String>{
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.wasm': 'application/wasm',
  '.moc3': 'application/octet-stream',
  '.wav': 'audio/wav',
  '.mp3': 'audio/mpeg',
  '.ogg': 'audio/ogg',
  '.m4a': 'audio/mp4',
  '.woff2': 'font/woff2',
  '.woff': 'font/woff',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.txt': 'text/plain; charset=utf-8',
  '.bin': 'application/octet-stream',
};

final _controlChar = RegExp(r'[\x00-\x1f\x7f]');

/// MIME type for a Live2D asset path; unknown extensions are binary.
String live2DContentType(String path) {
  final dot = path.lastIndexOf('.');
  return _contentTypes[dot < 0 ? '' : path.substring(dot).toLowerCase()] ?? 'application/octet-stream';
}

/// Whether [path] is a non-empty relative path that stays under the Live2D
/// asset directory. Rejects `..`, `.`, backslashes, empty segments, absolute
/// paths and control characters before the path is ever handed to the bundle.
bool isSafeLive2DPath(String path) => path.split('/').every(_safeSegment);

bool _safeSegment(String segment) =>
    segment.isNotEmpty &&
    segment != '.' &&
    segment != '..' &&
    !segment.contains('%') &&
    !segment.contains('/') &&
    !segment.contains('\\') &&
    !_controlChar.hasMatch(segment);

class InkflyLive2DServer {
  InkflyLive2DServer._(this._server, this._token, this._assets);

  /// Start a server on an ephemeral loopback port. [assets] is injectable for
  /// tests; the app uses [rootBundle].
  static Future<InkflyLive2DServer> start([AssetBundle? assets]) async {
    final random = Random.secure();
    final token = base64Url.encode(List.generate(24, (_) => random.nextInt(256))).replaceAll('=', '');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return InkflyLive2DServer._(server, token, assets ?? rootBundle).._listen();
  }

  final HttpServer _server;
  final String _token;
  final AssetBundle _assets;
  final _requests = <Future<void>>{};
  bool _closed = false;
  Future<void>? _closing;

  /// The companion-mode page with the one-shot token in its path.
  Uri get entryUri => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: _server.port,
    pathSegments: [_token, 'index.html'],
    queryParameters: const {'companion': '1'},
  );

  bool ownsUrl(String url) {
    if (_closed) return false;
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'http' &&
        uri.host == '127.0.0.1' &&
        uri.port == _server.port &&
        uri.pathSegments.length >= 2 &&
        _same(uri.pathSegments.first, _token);
  }

  /// Idempotent; waits for in-flight handlers so a late asset load cannot
  /// touch a replaced bundle after the socket closed.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    await _server.close(force: true);
    await Future.wait(List.of(_requests));
  }

  void _listen() {
    _server.listen((request) {
      late final Future<void> pending;
      pending = _handle(request)
          .catchError((Object _) {
            // The WebView went away mid-response.
          })
          .whenComplete(() => _requests.remove(pending));
      _requests.add(pending);
    });
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    if (_closed) return response.close();
    final List<String> segments;
    try {
      segments = request.uri.pathSegments;
    } on FormatException {
      return _refuse(response, HttpStatus.notFound);
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      return _refuse(response, HttpStatus.notFound);
    }
    if (segments.isEmpty || !_same(segments.first, _token)) {
      return _refuse(response, HttpStatus.forbidden);
    }
    if (segments.length < 2) return _refuse(response, HttpStatus.notFound);
    final relative = segments.sublist(1);
    if (relative.any((segment) => !_safeSegment(segment))) {
      return _refuse(response, HttpStatus.notFound);
    }
    final path = relative.join('/');

    final ByteData data;
    try {
      data = await _assets.load('$live2DAssetPrefix/$path');
    } on Object {
      return _refuse(response, HttpStatus.notFound);
    }
    if (_closed) return response.close();
    final bytes = Uint8List.sublistView(data);
    _headers(response, live2DContentType(path), bytes.length);
    if (request.method == 'GET') response.add(bytes);
    await response.close();
  }

  void _headers(HttpResponse response, String type, int length) {
    response.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set('X-Content-Type-Options', 'nosniff')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    response.contentLength = length;
  }

  Future<void> _refuse(HttpResponse response, int status) async {
    response.statusCode = status;
    response.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    await response.close();
  }
}

/// Comparison that doesn't stop at the first different byte.
bool _same(String a, String b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return difference == 0;
}
// ~ Inkfly
