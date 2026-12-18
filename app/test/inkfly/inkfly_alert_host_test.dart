import 'dart:convert';

import 'package:dsh_app/inkfly/inkfly_alerts.dart';
import 'package:dsh_app/inkfly/inkfly_auth.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_client.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/notify_state.dart';
import 'package:dsh_app/ui/inkfly/inkfly_account_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_alert_host.dart';
import 'package:dsh_app/ui/inkfly/inkfly_drawer_rows.dart';
import 'package:dsh_app/ui/inkfly/inkfly_group_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inkfly_test_support.dart';

void main() {
  const native = MethodChannel('dsh/notify');
  const taps = MethodChannel('dsh/notify/taps');
  late TestDefaultBinaryMessenger messenger;
  late ProviderContainer container;
  late List<Map<Object?, Object?>> posts;
  late List<http.Request> requests;
  late List<Map<String, Object?>> messages;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    posts = [];
    requests = [];
    messages = [
      {'agent': '顾清澜', 'text': '已有消息', 'at': 1},
    ];
    messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'status') return {'enabled': true};
      if (call.method == 'show') posts.add(Map.of(call.arguments as Map));
      return null;
    });
    messenger.setMockMethodCallHandler(taps, (_) async => null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(taps, null);
  });

  Future<void> mount(WidgetTester tester, {bool loggedIn = true}) async {
    final secrets = MemorySecretStore({if (loggedIn) inkflyAdminCookieName: 'test-session'});
    final api = InkflyCloudClient(
      cookieStore: InkflyCookieStore(secrets),
      client: MockClient((request) async {
        requests.add(request);
        final data = switch (request.url.path) {
          '/group-api/state' => inkflyGroupJson([
            {
              'id': 'turn',
              'seq': 1,
              'text': '本人任务',
              'status': 'running',
              'at': 1,
              'route': ['顾清澜'],
              'messages': messages,
            },
          ]),
          '/api/servers' => {'servers': <Object>[]},
          '/api/auth/admin/login' || '/api/auth/admin/logout' => {'ok': true},
          _ => throw StateError('Unexpected request: ${request.url.path}'),
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(data)),
          200,
          headers: {'set-cookie': 'inkfly_admin=test-session; Path=/'},
        );
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      inkflyTestApp(
        overrides: [secretStoreProvider.overrideWithValue(secrets), inkflyCloudClientProvider.overrideWithValue(api)],
        home: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return Scaffold(
              body: Column(
                children: [
                  const InkflyAlertHost(),
                  InkflyGroupDrawerRow(onTap: () => Navigator.of(context).push(InkflyGroupPage.route())),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InkflyAccountPage())),
                    child: const Text('Account'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> sendLifecycle(AppLifecycleState state) => messenger.handlePlatformMessage(
    SystemChannels.lifecycle.name,
    const StringCodec().encodeMessage(state.toString()),
    (_) {},
  );

  Future<void> newMessage(WidgetTester tester, {bool isSelf = false}) async {
    messages.add({'agent': '顾清澜', 'text': '新消息', 'at': messages.length + 1, 'isSelf': isSelf});
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  }

  testWidgets('restores stored auth at launch and polls before opening the group', (tester) async {
    await mount(tester);
    expect(find.byType(InkflyGroupPage), findsNothing);
    expect(container.read(inkflyCloudProvider).hasAuthCookie, isTrue);
    expect(container.read(inkflyCloudProvider).isPolling, isTrue);
    expect(requests.where((request) => request.url.path == '/group-api/state'), hasLength(1));
    expect(requests.map((request) => request.headers['Cookie']), everyElement('inkfly_admin=test-session'));
    expect(posts, isEmpty);

    await container.read(inkflyCloudProvider.notifier).logoutAdmin();
    await tester.pump(const Duration(seconds: 16));
    expect(container.read(inkflyCloudProvider).isPolling, isFalse);
    expect(requests.where((request) => request.url.path == '/group-api/state'), hasLength(1));
  });

  testWidgets('Qinglan empty placeholder alerts once when the actual reply arrives', (tester) async {
    await mount(tester);
    messages.add({'agent': '顾清澜', 'text': '', 'at': 2});
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(posts, isEmpty);
    expect(container.read(inkflyCloudProvider).unreadCount, 0);
    messages.last['text'] = '收到';
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(posts.single['text'], '收到');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(posts, hasLength(1));
  });

  testWidgets('starts polling on login after a signed-out launch', (tester) async {
    await mount(tester, loggedIn: false);
    expect(requests, isEmpty);
    await container.read(inkflyCloudProvider.notifier).loginAdmin('password');
    await tester.pump();
    expect(container.read(inkflyCloudProvider).isPolling, isTrue);
    expect(requests.where((request) => request.url.path == '/group-api/state'), hasLength(1));
  });

  testWidgets('marks read while the group is visible, but posts when the app backgrounds', (tester) async {
    await sendLifecycle(AppLifecycleState.resumed);
    await mount(tester);
    await tester.tap(find.byType(InkflyGroupDrawerRow));
    await tester.pumpAndSettle();
    await newMessage(tester);
    expect(posts, isEmpty);
    expect(container.read(inkflyCloudProvider).unreadCount, 0);

    await sendLifecycle(AppLifecycleState.paused);
    await newMessage(tester);
    expect(posts.single['sessionId'], inkflyGroupSessionId);
    expect(container.read(inkflyCloudProvider).unreadCount, 1);
    await sendLifecycle(AppLifecycleState.resumed);
    await tester.pump();
    expect(container.read(inkflyCloudProvider).unreadCount, 0);
  });

  testWidgets('posts a native preview and updates the drawer badge only for incoming messages', (tester) async {
    await mount(tester);
    await newMessage(tester, isSelf: true);
    expect(posts, isEmpty);
    await newMessage(tester);
    expect(posts.single, containsPair('sessionId', inkflyGroupSessionId));
    expect(posts.single, containsPair('title', 'AI 工作群 · 顾清澜'));
    expect(posts.single, containsPair('text', '新消息'));
    expect(container.read(inkflyCloudProvider).unreadCount, 1);
    expect(find.byKey(const ValueKey('inkfly-drawer-unread')), findsOneWidget);
  });

  testWidgets('notification tap shares the native stream and opens the group with unread cleared', (tester) async {
    await mount(tester);
    await newMessage(tester);
    final otherListener = <NotifyTap>[];
    final subscription = container.read(notifyChannelProvider).taps.listen(otherListener.add);
    addTearDown(subscription.cancel);
    await messenger.handlePlatformMessage(
      taps.name,
      const StandardMethodCodec().encodeSuccessEnvelope({'sessionId': inkflyGroupSessionId}),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(otherListener.single.sessionId, inkflyGroupSessionId);
    expect(find.byType(InkflyGroupPage), findsOneWidget);
    expect(container.read(inkflyCloudProvider).unreadCount, 0);
  });

  testWidgets('disabling the account switch persists and mutes notifications while keeping unread', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('inkfly-group-notifications'));
    await tester.ensureVisible(tile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    container.invalidate(inkflyNotificationsProvider);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await newMessage(tester);
    expect(posts, isEmpty);
    expect(container.read(inkflyCloudProvider).unreadCount, 1);
  });
}
// ~ Inkfly
