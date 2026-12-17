import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/inkfly/inkfly_auth.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_client.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_models.dart';
import 'package:dsh_app/notify/notify_channel.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:webview_flutter/webview_flutter.dart';

http.Response jsonResponse(Object data) => http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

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
  late MemorySecretStore secrets;
  late InkflyCookieStore cookies;
  setUp(() {
    secrets = MemorySecretStore();
    cookies = InkflyCookieStore(secrets);
  });

  test('latest turn and message, mixed member formats and missing fields', () {
    final group = InkflyGroupState.fromJson({
      'enabled': [
        'a',
        null,
        {'id': 2, 'name': '二'},
      ],
      'active_agents': {'a': 1, 'b': false},
      'items': [
        null,
        {
          'id': 7,
          'status': 'RUNNING',
          'messages': [
            {'text': 'old'},
            {
              'author': {'name': '云'},
              'content': '新',
              'timestamp': 42,
              'is_self': '0',
            },
          ],
        },
      ],
    });
    expect(group.enabled.map((m) => m.name), ['a', '二']);
    expect(group.activeAgents.single.id, 'a');
    expect(group.isRunning, true);
    expect(group.latestMessage!.messageKey, '7:2:42');
    expect(group.latestMessage!.sender, '云');
    expect(group.latestMessage!.text, '新');
    expect(group.latestMessage!.isSelf, false);
    expect(InkflyGroupState.fromJson({'items': false, 'enabled': null}).latestMessage, isNull);
    expect(
      InkflyGroupState.fromJson({
        'latestMessage': {'role': 'user'},
      }).latestMessage!.isSelf,
      true,
    );
    final nodes = InkflyServersSnapshot.fromJson({
      'data': {
        'servers': {
          'hk': {'status': 'up', 'latency_ms': '24', 'lastSeen': 12},
          'JP': {},
        },
      },
    }).nodes;
    expect(nodes.first.region, 'HK');
    expect(nodes.first.online, true);
    expect(nodes.first.latencyMs, 24);
    expect(nodes.first.lastHeartbeat, '12');
    expect(nodes.last.online, isNull);
    expect(InkflyServersSnapshot.fromJson([null, 4, {}]).nodes, isEmpty);
  });

  test('cookie storage, injection scope, unsupported platform and removal', () async {
    await cookies.write(' sample ');
    expect(await cookies.read(), 'sample');
    expect(() => cookies.write('invalid; extra'), throwsFormatException);
    WebViewCookie? received;
    final bridge = InkflyCookieBridge(
      setCookie: (cookie) async {
        received = cookie;
      },
    );
    expect(await bridge.inject(await cookies.read()), true);
    expect(received!.domain, '.inkfly.icu');
    expect(received!.name, 'inkfly_admin');
    expect(received!.path, '/');
    expect(received!.value, 'sample');
    expect(await InkflyCookieBridge(setCookie: (_) async => throw UnsupportedError('test')).inject(null), false);
    expect(await const InkflyCookieBridge().inject(null), false);
    await cookies.write(null);
    expect(secrets.values, isEmpty);
  });

  test('GET and POST routes, optional cookie, scoped headers and UTF-8 body', () async {
    final calls = <http.Request>[];
    final api = InkflyCloudClient(
      cookieStore: cookies,
      client: MockClient((r) async {
        calls.add(r);
        if (r.method == 'POST') return http.Response('', 204);
        return jsonResponse({
          'status': 'idle',
          'servers': [
            {'id': 'JD'},
          ],
        });
      }),
    );
    addTearDown(api.close);
    await api.fetchGroupState();
    expect(calls.first.headers['cookie'], isNull);
    await cookies.write('sample');
    await api.fetchGroupState();
    await api.postGroupAction(action: 'start', text: '你好', target: '组');
    await api.postGroupAction(action: 'stop');
    expect((await api.fetchServers()).nodes.single.id, 'JD');
    expect(calls.map((r) => r.method), ['GET', 'GET', 'POST', 'POST', 'GET']);
    expect(calls[1].url.toString(), 'https://ql.inkfly.icu/group-api/state');
    expect(calls[2].url.toString(), 'https://ql.inkfly.icu/group-api/action');
    expect(calls.last.url.toString(), 'https://inkfly.icu/api/servers');
    for (final r in calls.skip(1)) {
      expect(r.headers['cookie'], 'inkfly_admin=sample');
      expect(r.headers['x-qinglan-group'], r == calls.last ? null : '1');
    }
    expect(calls[2].headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(utf8.decode(calls[2].bodyBytes)), {'action': 'start', 'text': '你好', 'target': '组'});
    expect(jsonDecode(calls[3].body), {'action': 'stop'});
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

  group('cloud controller', () {
    late ProviderContainer container;
    late InkflyCloudController controller;
    late _Client client;
    final posts = <NotifyPost>[];
    final injected = <String>[];
    final calls = <http.Request>[];
    var status = 'running', at = 1, online = true, self = false, fail = false;
    Completer<void>? gate;
    InkflyCloudState current() => container.read(inkflyCloudProvider);

    setUp(() {
      posts.clear();
      calls.clear();
      injected.clear();
      status = 'running';
      at = 1;
      online = true;
      self = false;
      fail = false;
      gate = null;
      client = _Client((r) async {
        calls.add(r);
        await gate?.future;
        if (r.url.path == '/api/servers') {
          return jsonResponse([
            {'id': 'HK', 'online': online},
          ]);
        }
        if (fail) return http.Response('', 403);
        return jsonResponse({
          'status': status,
          'latestMessage': {'turnId': 't', 'msgCount': 1, 'at': at, 'isSelf': self, 'text': '新消息'},
        });
      });
      container = ProviderContainer(
        overrides: [
          secretStoreProvider.overrideWithValue(secrets),
          inkflyCloudProvider.overrideWith(
            () => InkflyCloudController(
              client: client,
              notify: (post) async {
                posts.add(post);
              },
              bridge: InkflyCookieBridge(
                setCookie: (c) async {
                  injected.add(c.value);
                },
              ),
            ),
          ),
        ],
      );
      controller = container.read(inkflyCloudProvider.notifier);
    });
    tearDown(() {
      if (!client.closed) container.dispose();
    });

    test('baseline, simultaneous events, stable keys, self and mark read', () async {
      await controller.refreshNow();
      expect(posts, isEmpty);
      status = 'completed';
      at++;
      online = false;
      await controller.refreshNow();
      expect(posts.map((e) => e.key), ['t:1:2', 'done', 'offline:HK']);
      expect(current().unreadCount, 3);
      expect(current().lastNotifiedKey, 't:1:2');
      controller.markAllRead();
      await controller.refreshNow();
      self = true;
      at++;
      await controller.refreshNow();
      expect(current().unreadCount, 0);
      expect(posts, hasLength(3));
    });

    test('partial failure, action failure and recovery', () async {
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
      expect(calls.where((r) => r.method == 'POST'), hasLength(2));
      expect(calls.last.method, 'GET');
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
      status = 'idle';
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
