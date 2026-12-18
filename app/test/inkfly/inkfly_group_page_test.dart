import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show secretStoreProvider;
import 'package:dsh_app/ui/inkfly/inkfly_account_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_group_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inkfly_test_support.dart';

void main() {
  void useTallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('renders native turns, online members, actions and stops a running turn', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final group = inkflyGroup([
      inkflyTurnJson(
        1,
        text: '今天的节点情况',
        messages: [
          {'agent': '清澜', 'text': '节点都正常', 'at': 1700000000, 'sticker': null},
        ],
      ),
      inkflyTurnJson(
        2,
        text: '再检查一下',
        status: 'running',
        messages: [
          {'agent': '墨羽', 'text': '正在检查', 'at': 1700000100, 'sticker': null},
        ],
      ),
    ]);
    final cloud = FakeInkflyCloud(inkflyCloudState(groupState: group, hasAuthCookie: true, hasMoreHistory: true));
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyGroupPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(InkflyGroupPage), findsOneWidget);
    expect(find.text('AI 工作群'), findsOneWidget);
    expect(find.text('在线成员 2'), findsOneWidget);
    expect(find.text('今天的节点情况'), findsOneWidget);
    expect(tester.getTopLeft(find.text('今天的节点情况')).dy, lessThan(tester.getTopLeft(find.text('再检查一下')).dy));
    expect(find.text('节点都正常'), findsOneWidget);
    expect(find.text('墨羽'), findsOneWidget);
    expect(find.text('正在检查'), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-load-older')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-files')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-mascot')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-stop')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-continue')), findsNothing);
    expect(cloud.pollingStarts, 1);

    await tester.tap(find.byKey(const ValueKey('inkfly-group-stop')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.last.action, 'stop');
    expect(cloud.actions.last.target, 't2');

    await tester.tap(find.byKey(const ValueKey('inkfly-group-refresh')));
    await tester.pump();
    expect(cloud.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick pills, draft send and casual toggle go through controller', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final group = inkflyGroup([inkflyTurnJson(1, text: '你好')], casual: false, version: 7);
    final cloud = FakeInkflyCloud(inkflyCloudState(groupState: group, hasAuthCookie: true, hasMoreHistory: false));
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyGroupPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('inkfly-group-quick-relay')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.single.action, 'start');
    expect(cloud.actions.single.text, '@接力');

    await tester.enterText(find.byKey(const ValueKey('inkfly-group-input')), '查一下节点');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('inkfly-group-send')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.last.action, 'start');
    expect(cloud.actions.last.text, '查一下节点');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('inkfly-group-input'))).controller?.text, isEmpty);

    await tester.tap(find.byKey(const ValueKey('inkfly-casual-toggle')));
    await tester.pump();
    await tester.pump();
    expect(cloud.casualCalls.single.version, 7);
    expect(cloud.casualCalls.single.casual, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waiting turn continues and earlier messages load at the top', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final older = inkflyGroup([
      inkflyTurnJson(
        1,
        text: '更早的老板消息',
        messages: [
          {'agent': '清澜', 'text': '更早回复', 'at': 1699999000, 'sticker': null},
        ],
      ),
    ]).items;
    final group = inkflyGroup([inkflyTurnJson(2, text: '等待续写', status: 'waiting')]);
    final cloud = FakeInkflyCloud(inkflyCloudState(groupState: group, hasAuthCookie: true, hasMoreHistory: true))
      ..olderPages.add(older);
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyGroupPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('inkfly-group-continue')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-stop')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('inkfly-group-continue')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.single.action, 'continue');
    expect(cloud.actions.single.target, 't2');

    await tester.tap(find.byKey(const ValueKey('inkfly-load-older')));
    await tester.pump();
    await tester.pump();
    expect(cloud.loadOlderCalls, 1);
    expect(find.text('更早的老板消息'), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-load-older')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('follows a new reply in the active turn and returns to latest after sending', (tester) async {
    tester.view.physicalSize = const Size(430, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final older = [for (var i = 1; i < 12; i++) inkflyTurnJson(i)];
    final cloud = FakeInkflyCloud(
      inkflyCloudState(groupState: inkflyGroup([...older, inkflyTurnJson(12, status: 'running')]), hasAuthCookie: true),
    );
    await tester.pumpWidget(
      inkflyTestApp(home: const InkflyGroupPage(), overrides: [inkflyCloudProvider.overrideWith(() => cloud)]),
    );
    await tester.pump();
    final list = find.byType(ListView);
    final position = tester.widget<ListView>(list).controller!.position;
    expect(position.pixels, 0);

    cloud.emit(
      inkflyCloudState(
        hasAuthCookie: true,
        groupState: inkflyGroup([
          ...older,
          inkflyTurnJson(
            12,
            status: 'running',
            messages: [
              {'agent': '清澜', 'text': '同一轮的新回复', 'at': 65, 'sticker': null},
            ],
          ),
        ]),
      ),
    );
    await tester.pump();
    expect(position.pixels, 0);
    expect(find.text('同一轮的新回复').hitTestable(), findsOneWidget);

    position.jumpTo(250);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('inkfly-group-quick-workgroup')));
    await tester.pump();
    expect(position.pixels, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-out state shows the native login guide that opens the account page', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: false, hasMoreHistory: false));
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyGroupPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('inkfly-login-guide')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-group-composer')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('inkfly-login-guide-action')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflyAccountPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
// ~ Inkfly
