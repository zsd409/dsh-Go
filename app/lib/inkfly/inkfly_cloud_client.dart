import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'inkfly_auth.dart';
import 'inkfly_models.dart';

enum InkflyApiError { unauthorized, network, timeout, server, parse }

class InkflyApiException implements Exception {
  const InkflyApiException(this.kind, [this.statusCode]);
  final InkflyApiError kind;
  final int? statusCode;

  @override
  String toString() => 'InkflyApiException(${kind.name}, $statusCode)';
}

class InkflyCloudClient {
  InkflyCloudClient({required this.cookieStore, http.Client? client, this.timeout = const Duration(seconds: 10)})
    : _client = client ?? http.Client();

  final InkflyCookieStore cookieStore;
  final http.Client _client;
  final Duration timeout;
  bool hasAuthCookie = false;

  Future<InkflyGroupState> fetchGroupState() async {
    final data = await _request('/group-api/state');
    if (data is! Map<String, dynamic>) throw const InkflyApiException(InkflyApiError.parse);
    return InkflyGroupState.fromJson(data);
  }

  Future<void> postGroupAction({required String action, String? text, String? target}) async {
    await _request('/group-api/action', body: {'action': action, 'text': ?text, 'target': ?target});
  }

  Future<InkflyServersSnapshot> fetchServers() async {
    final data = await _request('/api/servers');
    if (data is! Map && data is! List) throw const InkflyApiException(InkflyApiError.parse);
    return InkflyServersSnapshot.fromJson(data);
  }

  Future<Object?> _request(String path, {Map<String, String>? body}) async {
    final group = path.startsWith('/group-api/');
    final request = http.Request(body == null ? 'GET' : 'POST', Uri.https(group ? 'ql.inkfly.icu' : 'inkfly.icu', path))
      ..followRedirects = false;
    if (group) request.headers['X-Qinglan-Group'] = '1';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final http.Response response;
    try {
      final value = await cookieStore.read();
      hasAuthCookie = value != null && value.isNotEmpty;
      if (hasAuthCookie) request.headers['Cookie'] = 'inkfly_admin=$value';
      response = await _client.send(request).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw const InkflyApiException(InkflyApiError.timeout);
    } on Exception {
      throw const InkflyApiException(InkflyApiError.network);
    }
    final code = response.statusCode;
    if (code == 401 || code == 403) throw InkflyApiException(InkflyApiError.unauthorized, code);
    if (code < 200 || code >= 300) throw InkflyApiException(InkflyApiError.server, code);
    if (body != null && response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw InkflyApiException(InkflyApiError.parse, code);
    }
  }

  void close() => _client.close();
}
// ~ Inkfly
