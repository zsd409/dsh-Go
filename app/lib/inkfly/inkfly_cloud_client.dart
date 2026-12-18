import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../state/hosts_state.dart';
import 'inkfly_auth.dart';
import 'inkfly_files_models.dart';
import 'inkfly_models.dart';

enum InkflyApiError { unauthorized, network, timeout, server, parse }

class InkflyApiException implements Exception {
  const InkflyApiException(this.kind, [this.statusCode]);
  final InkflyApiError kind;
  final int? statusCode;

  @override
  String toString() => 'InkflyApiException(${kind.name}, $statusCode)';
}

final inkflyCloudClientProvider = Provider<InkflyCloudClient>((ref) {
  final client = InkflyCloudClient(cookieStore: InkflyCookieStore(ref.watch(secretStoreProvider)));
  ref.onDispose(client.close);
  return client;
});

class InkflyCloudClient {
  InkflyCloudClient({
    required this.cookieStore,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    this._bridge = const InkflyCookieBridge(),
  }) : _client = client ?? http.Client();

  static const _adminHost = 'inkfly.icu';
  static const _qinglanHost = 'ql.inkfly.icu';
  static final _adminCookie = RegExp('(?:^|,)[ \t]*$inkflyAdminCookieName=([^;,]+)');

  final InkflyCookieStore cookieStore;
  final http.Client _client;
  final InkflyCookieBridge _bridge;
  final Duration timeout;
  bool hasAuthCookie = false;

  Future<void> setAdminCookie(String? value) async {
    await cookieStore.write(value);
    hasAuthCookie = value?.trim().isNotEmpty == true;
    await _bridge.inject(value?.trim());
  }

  Future<void> loginAdmin(String password) async {
    final response = await _response(_request(_adminHost, '/api/auth/admin/login', body: {'password': password}));
    final headers = response.headers.entries
        .where((header) => header.key.toLowerCase() == 'set-cookie')
        .map((header) => header.value)
        .join(',');
    final cookie = _adminCookie.firstMatch(headers)?.group(1);
    if (response.statusCode != 200 || cookie == null || cookie.trim().isEmpty) {
      throw InkflyApiException(InkflyApiError.parse, response.statusCode);
    }
    _readJson(response, _requireOk);
    try {
      await setAdminCookie(cookie);
    } on FormatException {
      throw InkflyApiException(InkflyApiError.parse, response.statusCode);
    }
  }

  Future<bool> verifyAdmin() async {
    try {
      final response = await _response(_request(_adminHost, '/api/auth/admin/verify'));
      if (response.statusCode != 200) throw InkflyApiException(InkflyApiError.server, response.statusCode);
      _readJson(response, _requireOk);
      return true;
    } on InkflyApiException catch (e) {
      if (e.statusCode == 401) return false;
      rethrow;
    }
  }

  Future<void> logoutAdmin() async {
    try {
      await _response(_request(_adminHost, '/api/auth/admin/logout', method: 'POST'));
    } finally {
      await setAdminCookie(null);
    }
  }

  Future<InkflyGroupState> fetchGroupState() async => _readJson(
    await _response(_request(_qinglanHost, '/group-api/state')),
    (data) => InkflyGroupState.fromJson(data as Map<String, dynamic>),
  );

  Future<List<InkflyGroupTurn>> fetchGroupBefore(int seq) async => _readJson(
    await _response(_request(_qinglanHost, '/group-api/before/$seq')),
    (data) => List.unmodifiable((data as List).cast<Map<String, dynamic>>().map(InkflyGroupTurn.fromJson)),
  );

  Future<void> startGroupTurn(String text, {int? settingsVersion, List<String>? route, bool? manual}) =>
      _postGroupAction({
        'action': 'start',
        'text': text,
        'settingsVersion': ?settingsVersion,
        'route': ?route,
        'manual': ?manual,
      });

  Future<void> stopGroupTurn(String turnId) => _postGroupAction({'action': 'stop', 'id': turnId});

  Future<void> continueGroupTurn(String turnId) => _postGroupAction({'action': 'continue', 'id': turnId});

  Future<void> setGroupCasual({required int settingsVersion, required bool casual}) =>
      _postGroupAction({'action': 'preferences', 'version': settingsVersion, 'casual': casual});

  Future<void> _postGroupAction(Map<String, Object?> body) =>
      _mutation(_request(_qinglanHost, '/group-api/action', body: body));

  Future<InkflyServersSnapshot> fetchServers() async => _readJson(
    await _response(_request(_adminHost, '/api/servers')),
    (data) => InkflyServersSnapshot.fromJson(data as Map<String, dynamic>),
  );

  Future<InkflyFileListing> listFiles(InkflyFileFilter filter) async {
    if (filter == InkflyFileFilter.vault) return _vaultFiles();
    if (filter != InkflyFileFilter.all) return _nodeFiles(filter);
    final (nodes, vault) = await (AsyncValue.guard(() => _nodeFiles(filter)), AsyncValue.guard(_vaultFiles)).wait;
    if (nodes.hasError && vault.hasError) throw nodes.error!;
    final items = [...?nodes.value?.items, ...?vault.value?.items];
    num millis(InkflyFileItem item) => item.mtime < 100000000000 ? item.mtime * 1000 : item.mtime;
    items.sort((a, b) => millis(b).compareTo(millis(a)));
    return InkflyFileListing(
      items: List.unmodifiable(items),
      a: nodes.value?.a,
      b: nodes.value?.b,
      bOnline: nodes.value?.bOnline ?? false,
      missingSource: nodes.hasError
          ? 'A/B'
          : vault.hasError
          ? 'Inkfly'
          : null,
    );
  }

  Future<InkflyFileListing> _vaultFiles() async =>
      _readJson(await _response(_request(_adminHost, '/api/items', query: {'type': 'file'})), (data) {
        final items = (data as Map<String, dynamic>)['items'] as List;
        return InkflyFileListing(
          items: List.unmodifiable(items.cast<Map<String, dynamic>>().map(InkflyFileItem.fromVault)),
          a: null,
          b: null,
          bOnline: false,
        );
      });

  Future<InkflyFileListing> _nodeFiles(InkflyFileFilter filter) async => _readJson(
    await _response(_request(_qinglanHost, '/filesapi/list', query: {'node': filter.name})),
    (data) => InkflyFileListing.fromJson(_requireOk(data)),
  );

  Future<InkflyFileSpace> fetchFileSpace() async => _readJson(
    await _response(_request(_qinglanHost, '/filesapi/space')),
    (data) => InkflyFileSpace.fromJson(_requireOk(data)),
  );

  Future<void> downloadFile(
    InkflyFileItem item,
    File destination, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final abort = Completer<void>();
    if (item.locked) throw const InkflyApiException(InkflyApiError.unauthorized);
    final uri = item.node == InkflyFileNode.vault
        ? Uri(
            scheme: 'https',
            host: _adminHost,
            pathSegments: ['api', 'items', item.vaultId!, 'raw'],
            queryParameters: {'download': '1'},
          )
        : Uri.parse('https://$_qinglanHost/filesapi/get/${Uri.encodeComponent(item.name)}?node=${item.node.name}');
    final request = http.AbortableRequest('GET', uri, abortTrigger: abort.future);
    try {
      final response = await _send(request).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.listen(null).cancel();
        _checkStatus(response.statusCode);
      }
      final RandomAccessFile output;
      try {
        output = await destination.open(mode: FileMode.write);
      } on FileSystemException {
        await response.stream.listen(null).cancel();
        rethrow;
      }
      try {
        var received = 0;
        final total = response.contentLength;
        onProgress?.call(received, total);
        await for (final chunk in response.stream.timeout(timeout)) {
          await output.writeFrom(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await output.close();
      }
    } on TimeoutException {
      throw const InkflyApiException(InkflyApiError.timeout);
    } on http.ClientException {
      throw const InkflyApiException(InkflyApiError.network);
    } finally {
      abort.complete();
    }
  }

  Future<void> uploadFile(File file, {required InkflyFileNode node, String? name}) async {
    if (node == InkflyFileNode.vault) throw ArgumentError('Use the Vault upload form for visibility settings');
    final request = http.MultipartRequest('POST', Uri.https(_qinglanHost, '/filesapi/upload'))
      ..fields['node'] = node.name
      ..files.add(await http.MultipartFile.fromPath('file', file.path, filename: name));
    await _mutation(request, owner: true);
  }

  Future<void> deleteFile(InkflyFileItem item) {
    if (item.node == InkflyFileNode.vault) {
      final uri = Uri(scheme: 'https', host: _adminHost, pathSegments: ['api', 'items', item.vaultId!]);
      return _mutation(http.Request('DELETE', uri));
    }
    return _mutation(
      _request(_qinglanHost, '/filesapi/del', body: {'name': item.name, 'node': item.node.name}),
      owner: true,
    );
  }

  http.Request _request(
    String host,
    String path, {
    String? method,
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) {
    final request = http.Request(method ?? (body == null ? 'GET' : 'POST'), Uri.https(host, path, query));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    return request;
  }

  Future<http.StreamedResponse> _send(http.BaseRequest request, {bool owner = false}) async {
    request.followRedirects = false;
    if (request.url.path.startsWith('/group-api/')) request.headers['X-Qinglan-Group'] = '1';
    try {
      final value = await cookieStore.read();
      hasAuthCookie = value != null && value.isNotEmpty;
      if (hasAuthCookie) request.headers['Cookie'] = '$inkflyAdminCookieName=$value';
      if (owner) {
        final token = await cookieStore.readOwnerToken();
        if (token != null) request.headers['X-Owner-Token'] = token;
      }
      return await _client.send(request);
    } on TimeoutException {
      throw const InkflyApiException(InkflyApiError.timeout);
    } on Exception {
      throw const InkflyApiException(InkflyApiError.network);
    }
  }

  Future<http.Response> _response(http.BaseRequest request, {bool owner = false}) async {
    final http.Response response;
    try {
      response = await _send(request, owner: owner).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw const InkflyApiException(InkflyApiError.timeout);
    } on http.ClientException {
      throw const InkflyApiException(InkflyApiError.network);
    }
    _checkStatus(response.statusCode);
    return response;
  }

  void _checkStatus(int code) {
    if (code == 401 || code == 403) throw InkflyApiException(InkflyApiError.unauthorized, code);
    if (code < 200 || code >= 300) throw InkflyApiException(InkflyApiError.server, code);
  }

  Future<void> _mutation(http.BaseRequest request, {bool owner = false}) async {
    final response = await _response(request, owner: owner);
    if (response.bodyBytes.isEmpty) return;
    if (_readJson(response, (data) => data is Map && data['ok'] == false)) {
      throw InkflyApiException(InkflyApiError.server, response.statusCode);
    }
  }

  Map<String, dynamic> _requireOk(Object? data) {
    final json = data as Map<String, dynamic>;
    if (json['ok'] != true) throw const InkflyApiException(InkflyApiError.server);
    return json;
  }

  T _readJson<T>(http.Response response, T Function(Object?) parse) {
    try {
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw InkflyApiException(InkflyApiError.parse, response.statusCode);
    } on TypeError {
      throw InkflyApiException(InkflyApiError.parse, response.statusCode);
    } on ArgumentError {
      throw InkflyApiException(InkflyApiError.parse, response.statusCode);
    }
  }

  void close() => _client.close();
}
// ~ Inkfly
