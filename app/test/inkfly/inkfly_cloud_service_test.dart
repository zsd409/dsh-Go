import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/inkfly/inkfly_auth.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_client.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_files_state.dart';
import 'package:dsh_app/inkfly/inkfly_models.dart';
import 'package:dsh_app/notify/notify_channel.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/artifacts.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

http.Response jsonResponse(Object data, {Map<String, String> headers = const {}}) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200, headers: headers);

Map<String, Object?> turn(int seq, {String status = 'done', bool recalled = false, num at = 42}) => {
  'id': 't$seq',
  'seq': seq,
  'text': '老板原文',
  'at': 41,
  'status': status,
  'route': ['云'],
  'messages': [
    {'agent': '云', 'text': '新', 'at': at, 'sticker': 'wave'},
  ],
  'casual': true,
  'relay': false,
  'manual': true,
  'error': null,
  'recalled': recalled,
};

Map<String, Object?> groupState(List<Map<String, Object?>> turns) => {
  'demo': false,
  'items': turns,
  'members': ['云', '清澜'],
  'enabled': ['云'],
  'relay': true,
  'settings': {
    'version': 5,
    'casual': true,
    'models': {'云': 'model'},
    'choices': ['model'],
    'effort': {'云': 'high'},
  },
  'pin': {'id': 't1', 'index': 0, 'agent': '云', 'text': '新'},
};

const _file = InkflyFileItem(
  name: '报告 #1+.pdf',
  size: 4,
  mtime: 42.5,
  node: InkflyFileNode.b,
  url: '/not-the-download-endpoint',
);

class _Client extends MockClient {
  _Client(super.fn);
  bool closed = false;
  @override
  void close() {
    closed = true;
    super.close();
  }
}

Matcher failsWith(InkflyApiError kind) => throwsA(isA<InkflyApiException>().having((e) => e.kind, 'kind', kind));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  late MemorySecretStore secrets;
  late InkflyCookieStore cookies;
  setUp(() {
    secrets = MemorySecretStore();
    cookies = InkflyCookieStore(secrets);
  });

  test('Qinglan member directory and sticker objects survive the live JSON format', () {
    final payload = groupState([
      {
        ...turn(1),
        'messages': [
          {
            'agent': '顾清澜',
            'text': '',
            'at': 123.25,
            'sticker': {'name': '挥手', 'url': '/api/stickers/hello'},
          },
        ],
      },
    ]);
    payload['members'] = {
      '顾清澜': ['qinglan', '私人助理', '工作组'],
      '云': ['other', '助手'],
    };
    final group = InkflyGroupState.fromJson(jsonDecode(jsonEncode(payload)) as Map<String, dynamic>);
    expect(group.members.map((m) => m.name), ['顾清澜', '云']);
    expect(group.latestMessage!.sticker, '挥手');
    expect(group.latestMessage!.hasContent, isTrue);
  });

  test('group models retain wire fields and find the latest active and unrecalled turns independently', () {
    final group = InkflyGroupState.fromJson(
      groupState([turn(1, status: 'running'), turn(2, status: 'waiting'), turn(3, at: 42.25), turn(4, recalled: true)]),
    );
    expect(group.demo, false);
    expect(group.relay, true);
    expect(group.enabled.map((m) => m.name), ['云']);
    expect(group.members.map((m) => m.name), ['云', '清澜']);
    expect(group.activeTurn?.id, 't2');
    expect(group.activeAgents.single.id, '云');
    expect(group.isBusy, true);
    expect(group.status, 'waiting');
    expect(group.items.first.text, '老板原文');
    expect(group.items.first.at, 41);
    expect(group.items.first.manual, true);
    expect(group.items.last.recalled, true);
    expect(group.latestMessage!.messageKey, 't3:1:42.25');
    expect(group.latestMessage!.agent, '云');
    expect(group.latestMessage!.text, '新');
    expect(group.latestMessage!.sticker, 'wave');
    expect(group.settings!.version, 5);
    expect(group.settings!.casual, true);
    expect(group.settings!.models, {'云': 'model'});
    expect(group.settings!.choices, ['model']);
    expect(group.settings!.effort, {'云': 'high'});
    expect(group.pin!.index, 0);
    expect(group.pin!.agent, '云');
    expect(InkflyGroupState.fromJson(groupState([])).latestMessage, isNull);
    expect(InkflyGroupState.fromJson(groupState([turn(1, recalled: true)])).latestMessage, isNull);
  });

  test('server snapshot maps every wire field and preserves unconfigured status', () {
    final nodes = InkflyServersSnapshot.fromJson({
      'servers': [
        {
          'id': 'hk',
          'name': 'HK node',
          'provider': 'cloud',
          'region': 'Hong Kong',
          'specs': '2 CPU',
          'purpose': 'jobs',
          'host': 'mock.invalid',
          'port': 443,
          'probe_type': 'http',
          'url': 'https://mock.invalid',
          'status': 'online',
          'latency_ms': 24,
          'last_checked_at': '2026-12-18T03:00:00Z',
          'cpu_percent': 1.25,
          'mem_percent': 20,
          'mem_used_mb': 512,
          'mem_total_mb': 2048,
          'disk_percent': 30,
          'disk_used_gb': 1.5,
          'disk_total_gb': 5,
          'uptime_sec': 1234,
          'agent_seen_at': '2026-12-18T02:59:00Z',
          'is_demo': true,
        },
        {'id': 'jp', 'name': 'JP node', 'status': 'unconfigured'},
      ],
    }).nodes;
    final node = nodes.first;
    expect([node.id, node.name, node.provider, node.region], ['hk', 'HK node', 'cloud', 'Hong Kong']);
    expect([node.specs, node.purpose, node.host, node.port], ['2 CPU', 'jobs', 'mock.invalid', 443]);
    expect([node.probeType, node.url, node.status, node.latencyMs], ['http', 'https://mock.invalid', 'online', 24]);
    expect([node.lastCheckedAt, node.agentSeenAt], ['2026-12-18T03:00:00Z', '2026-12-18T02:59:00Z']);
    expect([node.cpuPercent, node.memPercent, node.memUsedMb, node.memTotalMb], [1.25, 20, 512, 2048]);
    expect([node.diskPercent, node.diskUsedGb, node.diskTotalGb, node.uptimeSec], [30, 1.5, 5, 1234]);
    expect(node.online, true);
    expect(node.isDemo, true);
    expect(nodes.last.status, 'unconfigured');
    expect(nodes.last.online, isNull);
  });

  test('secure storage validates cookies and preserves passkey whitespace', () async {
    await cookies.write(' sample ');
    expect(await cookies.read(), 'sample');
    expect(() => cookies.write('invalid; extra'), throwsFormatException);
    await cookies.writeOwnerPasskey(' pass ');
    expect(await cookies.readOwnerPasskey(), ' pass ');
    expect(await cookies.readOwnerToken(), '2cf2686aa9f1c20b047cb4616dece091');
    await cookies.write(null);
    expect(await cookies.readOwnerPasskey(), ' pass ');
    await cookies.writeOwnerPasskey(null);
    expect(secrets.values, isEmpty);
    expect(await InkflyCookieBridge(setCookie: (_) async => throw UnsupportedError('test')).inject(null), false);
    expect(await const InkflyCookieBridge().inject(null), false);
  });

  test('native login preserves the encoded cookie, verify reports 401, and logout clears both stores', () async {
    final calls = <http.Request>[];
    final injected = <WebViewCookie>[];
    const value = 'name%2B%3D%3B%E4%BA%91';
    final api = InkflyCloudClient(
      cookieStore: cookies,
      bridge: InkflyCookieBridge(setCookie: (cookie) async => injected.add(cookie)),
      client: MockClient((r) async {
        calls.add(r);
        return switch (r.url.path) {
          '/api/auth/admin/login' => jsonResponse(
            {'ok': true},
            headers: {'Set-Cookie': 'other=one; Expires=Fri, 18 Dec 2026 13:00:00 GMT, inkfly_admin=$value; Path=/'},
          ),
          '/api/auth/admin/verify' when r.headers['Cookie'] == 'inkfly_admin=$value' => jsonResponse({'ok': true}),
          '/api/auth/admin/verify' => http.Response('', 401),
          '/api/auth/admin/logout' => jsonResponse({'ok': true}),
          _ => throw StateError('Unexpected request'),
        };
      }),
    );
    addTearDown(api.close);
    expect(await api.verifyAdmin(), false);
    await api.loginAdmin('密码');
    expect(await api.verifyAdmin(), true);
    expect(await cookies.read(), value);
    expect(injected.single.domain, '.inkfly.icu');
    expect(injected.single.name, 'inkfly_admin');
    expect(injected.single.path, '/');
    expect(injected.single.value, value);
    await api.logoutAdmin();
    expect(await cookies.read(), isNull);
    expect(await api.verifyAdmin(), false);
    expect(injected.last.value, '');
    expect(calls.map((r) => r.method), ['GET', 'POST', 'GET', 'POST', 'GET']);
    expect(calls.map((r) => r.url.origin).toSet(), {'https://inkfly.icu'});
    expect(calls.every((r) => !r.followRedirects && r.headers['X-Qinglan-Group'] == null), true);
    expect(jsonDecode(utf8.decode(calls[1].bodyBytes)), {'password': '密码'});
    expect(calls[3].headers['Cookie'], 'inkfly_admin=$value');
    expect(calls.last.headers['Cookie'], isNull);
  });

  test('group history and all actions use the exact URLs, payloads and headers', () async {
    final calls = <http.Request>[];
    final api = InkflyCloudClient(
      cookieStore: cookies,
      client: MockClient((r) async {
        calls.add(r);
        return switch (r.url.path) {
          '/group-api/state' => jsonResponse(groupState([turn(2)])),
          '/group-api/before/2' => jsonResponse([turn(1)]),
          '/group-api/action' => http.Response('', 204),
          '/api/servers' => jsonResponse({'servers': []}),
          _ => throw StateError('Unexpected request'),
        };
      }),
    );
    addTearDown(api.close);
    await api.fetchGroupState();
    expect(calls.first.headers['Cookie'], isNull);
    await cookies.write('sample');
    expect((await api.fetchGroupBefore(2)).single.id, 't1');
    await api.startGroupTurn('你好', settingsVersion: 5, route: ['云'], manual: false);
    await api.startGroupTurn('再见');
    await api.stopGroupTurn('t2');
    await api.continueGroupTurn('t2');
    await api.setGroupCasual(settingsVersion: 5, casual: false);
    await api.fetchServers();
    expect(calls[1].url.toString(), 'https://ql.inkfly.icu/group-api/before/2');
    expect(calls.last.url.toString(), 'https://inkfly.icu/api/servers');
    for (final r in calls.skip(1)) {
      expect(r.headers['Cookie'], 'inkfly_admin=sample');
      expect(r.headers['X-Qinglan-Group'], r == calls.last ? null : '1');
    }
    final actions = calls.where((r) => r.method == 'POST');
    for (final r in actions) {
      expect(r.url.toString(), 'https://ql.inkfly.icu/group-api/action');
      expect(r.headers['Content-Type'], startsWith('application/json'));
    }
    expect(actions.map((r) => jsonDecode(utf8.decode(r.bodyBytes))), [
      {
        'action': 'start',
        'text': '你好',
        'settingsVersion': 5,
        'route': ['云'],
        'manual': false,
      },
      {'action': 'start', 'text': '再见'},
      {'action': 'stop', 'id': 't2'},
      {'action': 'continue', 'id': 't2'},
      {'action': 'preferences', 'version': 5, 'casual': false},
    ]);
  });

  for (final (code, kind) in [
    (401, InkflyApiError.unauthorized),
    (403, InkflyApiError.unauthorized),
    (503, InkflyApiError.server),
    (200, InkflyApiError.parse),
    (0, InkflyApiError.network),
    (-1, InkflyApiError.timeout),
  ]) {
    test('sanitized API failure $code', () async {
      final api = InkflyCloudClient(
        cookieStore: cookies,
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) async {
          if (code == 0) throw http.ClientException('private');
          if (code < 0) return Completer<http.Response>().future;
          return http.Response('private', code);
        }),
      );
      addTearDown(api.close);
      await expectLater(
        api.fetchGroupState(),
        throwsA(
          isA<InkflyApiException>()
              .having((e) => e.kind, 'kind', kind)
              .having((e) => e.toString(), 'description', isNot(contains('private'))),
        ),
      );
    });
  }

  group('file cabinet', () {
    late Directory root;
    late InkflyCloudClient api;
    late List<http.BaseRequest> calls;
    late List<String> bodies;
    late Completer<void> remaining;
    late Completer<void> firstChunk;
    late bool failDownload;
    late bool unknownLength;
    int vaultStatus = 200;
    int nodeStatus = 200;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('inkfly-test-');
      await cookies.write('sample');
      calls = [];
      bodies = [];
      remaining = Completer<void>();
      firstChunk = Completer<void>();
      failDownload = false;
      unknownLength = false;
      api = InkflyCloudClient(
        cookieStore: cookies,
        client: MockClient.streaming((request, body) async {
          calls.add(request);
          if (request.url.host == 'inkfly.icu') {
            expect(request.headers['Cookie'], 'inkfly_admin=sample');
            expect(request.headers['X-Owner-Token'], isNull);
            if (request.method == 'DELETE') {
              expect(request.url.path, '/api/items/first');
              return http.StreamedResponse(Stream.value(utf8.encode('{"ok":true}')), 200);
            }
            if (request.url.path.endsWith('/raw')) {
              expect(request.url.toString(), 'https://inkfly.icu/api/items/first/raw?download=1');
              return http.StreamedResponse(Stream.value([6, 7]), 200);
            }
            expect(request.url.toString(), 'https://inkfly.icu/api/items?type=file');
            final data = {
              'items': [
                for (final id in ['first', 'second'])
                  {
                    'id': id,
                    'share_code': id,
                    'file_name': _file.name,
                    'file_size': 2,
                    'created_at': 1700000000000,
                    'locked': id == 'second',
                  },
              ],
            };
            return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(data))), vaultStatus);
          }
          if (request.url.path == '/filesapi/list' && nodeStatus != 200) {
            return http.StreamedResponse(const Stream.empty(), nodeStatus);
          }
          expect(request.url.origin, 'https://ql.inkfly.icu');
          expect(request.headers['Cookie'], 'inkfly_admin=sample');
          expect(request.headers['X-Qinglan-Group'], isNull);
          if (request.url.path.startsWith('/filesapi/get/')) {
            expect(
              request.url.toString(),
              'https://ql.inkfly.icu/filesapi/get/${Uri.encodeComponent(_file.name)}?node=b',
            );
            return http.StreamedResponse(
              (() async* {
                yield [1, 2];
                await remaining.future;
                if (failDownload) throw http.ClientException('private file path');
                yield [3, 4];
              })(),
              200,
              contentLength: unknownLength ? null : 4,
            );
          }
          if (request.method == 'POST') bodies.add(utf8.decode(await body.toBytes()));
          final result = switch (request.url.path) {
            '/filesapi/list' => {
              'ok': true,
              'items': [
                {'name': _file.name, 'size': 4, 'mtime': 42.5, 'node': 'b', 'url': _file.url},
              ],
              'a': 0,
              'b': 1,
              'b_online': true,
            },
            '/filesapi/space' => {
              'ok': true,
              'total': 9,
              'used': 4,
              'free': 5,
              'a': null,
              'b': {'free': 5},
            },
            '/filesapi/upload' || '/filesapi/del' => {'ok': true},
            _ => throw StateError('Unexpected request'),
          };
          return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(result))), 200);
        }),
      );
    });

    tearDown(() async {
      api.close();
      await root.delete(recursive: true);
    });

    test('same-name files retain their origin, access policy, and Vault item id', () async {
      final all = await api.listFiles(InkflyFileFilter.all);
      expect(all.items, hasLength(3));
      expect(all.items.last.node, InkflyFileNode.b);
      final vault = await api.listFiles(InkflyFileFilter.vault);
      expect(vault.items.map((item) => item.vaultId), ['first', 'second']);
      final file = File.fromUri(root.uri.resolve('vault'));
      await api.downloadFile(vault.items.first, file);
      expect(await file.readAsBytes(), [6, 7]);
      await expectLater(api.downloadFile(vault.items.last, file), throwsA(isA<InkflyApiException>()));
      await api.deleteFile(vault.items.first);
      expect(calls.last.method, 'DELETE');
    });

    test('a failed source leaves the other visible and marked as incomplete', () async {
      try {
        vaultStatus = 503;
        final nodes = await api.listFiles(InkflyFileFilter.all);
        expect(nodes.items.single.node, InkflyFileNode.b);
        expect(nodes.missingSource, 'Inkfly');
        vaultStatus = 200;
        nodeStatus = 503;
        final vault = await api.listFiles(InkflyFileFilter.all);
        expect(vault.items, hasLength(2));
        expect(vault.missingSource, 'A/B');
        vaultStatus = 503;
        await expectLater(api.listFiles(InkflyFileFilter.all), throwsA(isA<InkflyApiException>()));
      } finally {
        vaultStatus = nodeStatus = 200;
      }
    });

    test('filtering, space, multipart upload and optional owner token', () async {
      final container = ProviderContainer(overrides: [inkflyCloudClientProvider.overrideWithValue(api)]);
      addTearDown(container.dispose);
      final controller = container.read(inkflyFilesProvider.notifier);
      await controller.refresh();
      await controller.selectFilter(InkflyFileFilter.a);
      await controller.selectFilter(InkflyFileFilter.b);
      final state = container.read(inkflyFilesProvider);
      expect(state.filter, InkflyFileFilter.b);
      expect(state.listing.value?.bOnline, true);
      expect([state.listing.value?.a, state.listing.value?.b], [0, 1]);
      expect(state.items.single.name, _file.name);
      expect(state.items.single.mtime, 42.5);
      expect(state.items.single.node, InkflyFileNode.b);
      expect(state.items.single.url, _file.url);
      final space = state.space.value!;
      expect(
        [space.total, space.used, space.free, space.a, space.b],
        [
          9,
          4,
          5,
          null,
          {'free': 5},
        ],
      );
      expect(calls.where((r) => r.url.path == '/filesapi/list').map((r) => r.url.query), [
        'node=all',
        'node=a',
        'node=b',
      ]);

      final local = await File.fromUri(root.uri.resolve('local')).writeAsString('contents');
      await cookies.writeOwnerPasskey(' pass ');
      await controller.uploadFile(local, node: InkflyFileNode.a, name: '送信.pdf');
      await controller.deleteFile(state.items.single);
      await cookies.writeOwnerPasskey(null);
      await controller.deleteFile(state.items.single);
      final writes = calls.where((r) => r.method == 'POST').toList();
      expect(writes.map((r) => r.url.path), ['/filesapi/upload', '/filesapi/del', '/filesapi/del']);
      expect(writes.map((r) => r.headers['X-Owner-Token']), [
        '2cf2686aa9f1c20b047cb4616dece091',
        '2cf2686aa9f1c20b047cb4616dece091',
        null,
      ]);
      expect(writes.first.headers['Content-Type'], startsWith('multipart/form-data; boundary='));
      expect(bodies.first, contains('name="node"\r\n\r\na\r\n'));
      expect(bodies.first, contains('name="file"; filename="送信.pdf"'));
      expect(bodies.first, contains('contents'));
      expect(jsonDecode(bodies[1]), {'name': _file.name, 'node': 'b'});
      expect(calls.where((r) => r.url.path == '/filesapi/space'), hasLength(6));
    });

    test('download writes each chunk before requesting the rest and reports unknown total', () async {
      unknownLength = true;
      final destination = File.fromUri(root.uri.resolve('target'));
      final progress = <(int, int?)>[];
      final download = api.downloadFile(
        _file,
        destination,
        onProgress: (received, total) {
          progress.add((received, total));
          if (received == 2) firstChunk.complete();
        },
      );
      await firstChunk.future;
      try {
        expect(await destination.readAsBytes(), [1, 2]);
        expect(progress, [(0, null), (2, null)]);
      } finally {
        remaining.complete();
      }
      await download;
      expect(await destination.readAsBytes(), [1, 2, 3, 4]);
      expect(progress.last, (4, null));
    });

    test('native save, cancel, open, share and download failure clean up', () async {
      remaining.complete();
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('dsh/files');
      final nativeCalls = <String>[];
      var cancel = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeCalls.add(call.method);
        expect(call.arguments['name'], _file.name);
        expect(call.arguments['mime'], 'application/pdf');
        expect(await File(call.arguments['path'] as String).readAsBytes(), [1, 2, 3, 4]);
        if (cancel) throw PlatformException(code: 'cancelled');
        return call.method == 'saveToDownloads' ? 'file://mock/report.pdf' : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final shares = <ShareParams>[];
      final container = ProviderContainer(
        overrides: [
          filesChannelProvider.overrideWithValue(const FilesChannel(channel)),
          inkflyCloudClientProvider.overrideWithValue(api),
          inkflyFilesProvider.overrideWith(
            () => InkflyFilesController(
              temporaryDirectory: () async => root,
              share: (params) async {
                shares.add(params);
                expect(await params.files!.single.readAsBytes(), [1, 2, 3, 4]);
                return const ShareResult('', ShareResultStatus.success);
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final progress = <int>[];
      container.listen(inkflyFilesProvider, (_, next) {
        progress.addAll(next.downloads.values.map((download) => download.received));
      });
      final controller = container.read(inkflyFilesProvider.notifier);
      final saving = controller.downloadAndSave(_file);
      expect(await controller.downloadAndSave(_file), isNull);
      await controller.downloadAndOpen(_file);
      expect(await saving, (location: 'file://mock/report.pdf', chosenPlace: true));
      expect(progress, [0, 0, 2, 4]);
      expect(await root.list().toList(), isEmpty);
      cancel = true;
      expect(await controller.downloadAndSave(_file), isNull);
      cancel = false;
      expect(await root.list().toList(), isEmpty);
      await controller.downloadAndOpen(_file);
      await controller.downloadAndShare(_file);
      expect(shares.single.fileNameOverrides, [_file.name]);
      expect(shares.single.files!.single.mimeType, 'application/pdf');
      failDownload = true;
      await expectLater(controller.downloadAndSave(_file), failsWith(InkflyApiError.network));
      expect(nativeCalls, ['saveToDownloads', 'saveToDownloads', 'open']);
      expect(container.read(inkflyFilesProvider).downloads, isEmpty);
      expect(await root.list().toList(), isEmpty);
    });
  });

  group('cloud controller', () {
    late ProviderContainer container;
    late InkflyCloudController controller;
    late _Client client;
    final posts = <NotifyPost>[];
    final injected = <String>[];
    final calls = <http.Request>[];
    var status = 'running', at = 1, online = true, recalled = false, fail = false;
    var shifted = false;
    Completer<void>? gate;
    InkflyCloudState current() => container.read(inkflyCloudProvider);

    setUp(() {
      posts.clear();
      calls.clear();
      injected.clear();
      status = 'running';
      at = 1;
      online = true;
      recalled = false;
      fail = false;
      shifted = false;
      gate = null;
      client = _Client((r) async {
        calls.add(r);
        await gate?.future;
        if (r.url.path == '/api/servers') {
          return jsonResponse({
            'servers': [
              {'id': 'HK', 'name': 'HK', 'status': online ? 'online' : 'offline'},
            ],
          });
        }
        if (fail) return http.Response('', 403);
        return switch (r.url.path) {
          '/group-api/state' => jsonResponse(
            groupState([
              if (shifted) turn(4),
              turn(3, status: status, at: at, recalled: recalled),
              if (!shifted) turn(2),
            ]),
          ),
          '/api/auth/admin/login' => http.Response(
            '{"ok":true}',
            200,
            headers: {'set-cookie': 'inkfly_admin=sample; Path=/; Secure'},
          ),
          '/api/auth/admin/verify' => http.Response('', 401),
          '/group-api/before/2' => jsonResponse([turn(2), turn(1), turn(1)]),
          '/group-api/before/1' => jsonResponse([turn(1)]),
          '/group-api/action' => jsonResponse({'ok': true}),
          _ => throw StateError('Unexpected request'),
        };
      });
      container = ProviderContainer(
        overrides: [
          secretStoreProvider.overrideWithValue(secrets),
          inkflyCloudProvider.overrideWith(
            () => InkflyCloudController(
              client: client,
              notify: (post) async => posts.add(post),
              bridge: InkflyCookieBridge(setCookie: (c) async => injected.add(c.value)),
            ),
          ),
        ],
      );
      controller = container.read(inkflyCloudProvider.notifier);
    });
    tearDown(() {
      if (!client.closed) container.dispose();
    });

    test('baseline, simultaneous events, stable keys, recalled and mark read', () async {
      await cookies.write('sample');
      await controller.refreshNow();
      expect(posts, isEmpty);
      status = 'done';
      at++;
      online = false;
      await controller.refreshNow();
      expect(posts.map((e) => e.key), ['t3:1:2', 'done:t3', 'offline:HK']);
      expect(current().unreadCount, 3);
      expect(current().lastNotifiedKey, 't3:1:2');
      controller.markAllRead();
      await controller.refreshNow();
      recalled = true;
      at++;
      await controller.refreshNow();
      expect(current().unreadCount, 0);
      expect(posts, hasLength(3));
    });

    test('partial failure, stop includes an active id, and action recovery', () async {
      await cookies.write('sample');
      await controller.refreshNow();
      fail = true;
      online = false;
      await controller.refreshNow();
      expect(current().groupState!.isRunning, true);
      expect(current().lastError!.kind, InkflyApiError.unauthorized);
      expect(posts.single.key, 'offline:HK');
      await expectLater(controller.sendAction(action: 'stop'), failsWith(InkflyApiError.unauthorized));
      fail = false;
      await controller.sendAction(action: 'continue');
      expect(current().lastError, isNull);
      expect(calls.where((r) => r.method == 'POST').map((r) => jsonDecode(r.body)), [
        {'action': 'stop', 'id': 't3'},
        {'action': 'continue', 'id': 't3'},
      ]);
      expect(calls.last.method, 'GET');
    });

    test('history deduplicates overlapping pages and keeps turns as the poll window advances', () async {
      await controller.refreshNow();
      shifted = true;
      await controller.refreshNow();
      expect(current().turns.map((t) => t.seq), [2, 3, 4]);
      await controller.loadOlderTurns();
      expect(current().turns.map((t) => t.seq), [1, 2, 3, 4]);
      await controller.refreshNow();
      expect(current().turns.map((t) => t.seq), [1, 2, 3, 4]);
      await controller.loadOlderTurns();
      expect(current().hasMoreHistory, false);
      await controller.loadOlderTurns();
      expect(calls.where((r) => r.url.path.startsWith('/group-api/before/')).map((r) => r.url.path), [
        '/group-api/before/2',
        '/group-api/before/1',
      ]);
    });

    test('login syncs the WebView cookie and refreshes both endpoints without polling', () async {
      await controller.loginAdmin('test-password');
      expect(injected, ['sample']);
      expect(current().hasAuthCookie, isTrue);
      expect(current().servers!.nodes.single.id, 'HK');
      expect(current().groupState!.items, hasLength(2));
      final refreshRequests = calls.where((r) => r.method == 'GET').toList();
      expect(refreshRequests.map((r) => r.url.path), unorderedEquals(['/group-api/state', '/api/servers']));
      expect(refreshRequests.map((r) => r.headers['Cookie']), everyElement('inkfly_admin=sample'));

      expect(await controller.verifyAdmin(), isFalse);
      expect(current().hasAuthCookie, isFalse);
      expect(injected, ['sample', '']);
    });

    test('account changes reset data and reject stale in-flight responses', () async {
      gate = Completer<void>();
      final first = controller.refreshNow();
      expect(controller.refreshNow(), same(first));
      await controller.updateAdminCookie('sample');
      gate!.complete();
      await first;
      expect(current().groupState, isNull);
      expect(current().hasAuthCookie, true);
      await controller.refreshNow();
      expect(calls.last.headers['Cookie'], 'inkfly_admin=sample');
      await controller.updateAdminCookie(null);
      expect(injected, ['sample', '']);
      expect(current().hasAuthCookie, false);
      expect(current().groupState, isNull);
    });

    testWidgets('busy, idle, error backoff, stop, restart and disposal', (tester) async {
      Future<void> advance(int seconds) => tester.pump(Duration(seconds: seconds));
      controller.startPolling();
      controller.startPolling();
      await tester.pump();
      expect(calls, hasLength(2));
      status = 'done';
      await advance(2);
      expect(calls, hasLength(2));
      await advance(1);
      expect(calls, hasLength(4));
      fail = true;
      await advance(7);
      expect(calls, hasLength(4));
      await advance(1);
      expect(calls, hasLength(6));
      await advance(15);
      expect(calls, hasLength(6));
      await advance(1);
      expect(calls, hasLength(8));
      controller.stopPolling();
      await advance(70);
      expect(calls, hasLength(8));
      controller.startPolling();
      await tester.pump();
      container.dispose();
      expect(client.closed, true);
      await advance(70);
      expect(calls, hasLength(10));
    });
  });
}
// ~ Inkfly
