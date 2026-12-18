import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_mascot_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show secretStoreProvider;
import 'package:dsh_app/ui/inkfly/inkfly_account_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_group_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_live2d_stage.dart';
import 'package:dsh_app/ui/inkfly/inkfly_mascot_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_tokens.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'inkfly_test_support.dart';

void main() {
  void useView(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  List<Override> overridesFor(MemorySecretStore store, FakeInkflyCloud cloud, InkflyMascotSnapshot snapshot) => [
    secretStoreProvider.overrideWithValue(store),
    inkflyCloudProvider.overrideWith(() => cloud),
    inkflyMascotProvider.overrideWithValue(snapshot),
  ];

  testWidgets('renders an edge-to-edge dark stage with a thin glass island and composer', (tester) async {
    useView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final snapshot = inkflySnapshot(
      activeAgents: const ['清澜'],
      nodes: [inkflyNode('HK', online: true)],
      isCloudRunning: true,
      statusLabel: '云端 Agent 运行中',
    );
    await tester.pumpWidget(
      inkflyTestApp(home: const InkflyMascotPage(), overrides: overridesFor(store, cloud, snapshot)),
    );
    await tester.pump();
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, InkflyColors.dark.bg);
    expect(find.byKey(const ValueKey('inkfly-live2d-fallback')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-top-island')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('inkfly-mascot-top-island'))).height, 42);
    expect(find.byKey(const ValueKey('inkfly-mascot-back')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('inkfly-mascot-status'))).data, '清澜');
    expect(find.byKey(const ValueKey('inkfly-mascot-node-dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-group')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-studio')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-reset')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-unread')), findsNothing);
    expect(find.text('@工作组'), findsOneWidget);
    expect(find.text('@接力'), findsOneWidget);
    expect(find.text('@顾清澜'), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-composer')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-stop')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-send')), findsOneWidget);
    expect(cloud.pollingStarts, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick pills, draft send, studio, reset and collapse work', (tester) async {
    useView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final snapshot = inkflySnapshot(activeAgents: const ['清澜'], nodes: [inkflyNode('HK', online: true)]);
    final commands = <({String method, List<Object?> args})>[];
    final controller = InkflyLive2DController(onCommand: (method, args) => commands.add((method: method, args: args)));
    await tester.pumpWidget(
      inkflyTestApp(
        home: InkflyMascotPage(stageController: controller),
        overrides: overridesFor(store, cloud, snapshot),
      ),
    );
    await tester.pump();
    await tester.pump();

    for (final key in ['inkfly-mascot-quick-workgroup', 'inkfly-mascot-quick-relay', 'inkfly-mascot-quick-qinglan']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.pump();
    }
    expect(cloud.actions.map((entry) => entry.action), ['start', 'start', 'start']);
    expect(cloud.actions.map((entry) => entry.text), ['@工作组', '@接力', '@顾清澜']);

    await tester.enterText(find.byKey(const ValueKey('inkfly-mascot-input')), '查一下节点');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-send')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.last.action, 'start');
    expect(cloud.actions.last.text, '查一下节点');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('inkfly-mascot-input'))).controller?.text, isEmpty);

    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-studio')));
    await tester.pump();
    expect(commands.any((entry) => entry.method == 'toggleStudioUi'), isTrue);
    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-reset')));
    await tester.pump();
    expect(commands.any((entry) => entry.method == 'resetView'), isTrue);

    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-composer-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('inkfly-mascot-composer')), findsNothing);
    expect(find.byKey(const ValueKey('inkfly-mascot-composer-ball')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-composer-ball')));
    await tester.pump();
    expect(find.byKey(const ValueKey('inkfly-mascot-composer')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('running stop and new-message bubble use the native group controller', (tester) async {
    useView(tester);
    final store = MemorySecretStore();
    final group = inkflyGroup([
      inkflyTurnJson(
        1,
        messages: [
          {'agent': '清澜', 'text': '节点已恢复', 'at': 1700000000, 'sticker': null},
        ],
      ),
    ]);
    final cloud = FakeInkflyCloud(inkflyCloudState(groupState: group, unreadCount: 2, hasAuthCookie: true));
    final snapshot = inkflySnapshot(
      activeAgents: const ['清澜'],
      unreadCount: 2,
      latestPreview: '清澜: 节点已恢复',
      nodes: [inkflyNode('HK', online: true)],
      isCloudRunning: true,
    );
    await tester.pumpWidget(
      inkflyTestApp(home: const InkflyMascotPage(), overrides: overridesFor(store, cloud, snapshot)),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('inkfly-mascot-unread')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-mascot-message-bubble')), findsOneWidget);
    expect(find.text('清澜: 节点已恢复'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-stop')));
    await tester.pump();
    await tester.pump();
    expect(cloud.actions.last.action, 'stop');
    expect(cloud.actions.last.text, isNull);

    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-message-bubble')));
    await tester.pumpAndSettle();
    expect(cloud.markAllReadCalls, 1);
    expect(find.byType(InkflyGroupPage), findsOneWidget);
    expect(cloud.pollingStarts, 1);
    expect(cloud.pollingStops, 0);
    await tester.tap(find.byKey(const ValueKey('inkfly-group-back')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflyMascotPage), findsOneWidget);
    expect(cloud.pollingStops, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-out status jumps to the account page', (tester) async {
    useView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: false));
    final snapshot = inkflySnapshot(statusLabel: '待命中');
    await tester.pumpWidget(
      inkflyTestApp(home: const InkflyMascotPage(), overrides: overridesFor(store, cloud, snapshot)),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.widget<Text>(find.byKey(const ValueKey('inkfly-mascot-status'))).data, '未登录 · 点此登录');
    await tester.tap(find.byKey(const ValueKey('inkfly-mascot-status')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflyAccountPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the stage full size around a hinge and an open keyboard', (tester) async {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1;
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(440, 0, 20, 400),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ];
    addTearDown(tester.view.reset);

    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true, unreadCount: 1));
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyMascotPage(),
        overrides: overridesFor(MemorySecretStore(), cloud, inkflySnapshot(unreadCount: 1)),
      ),
    );
    final stage = find.byType(InkflyLive2DStage);
    final top = find.byKey(const ValueKey('inkfly-mascot-top-island'));
    final composer = find.byKey(const ValueKey('inkfly-mascot-composer'));

    expect(tester.getRect(stage), const Rect.fromLTWH(0, 0, 900, 400));
    expect(tester.getRect(top).right, lessThan(440));
    expect(tester.getRect(composer).right, lessThan(440));
    await tester.enterText(find.byKey(const ValueKey('inkfly-mascot-input')), '测试输入');
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();

    expect(tester.getRect(stage), const Rect.fromLTWH(0, 0, 900, 400));
    expect(tester.getRect(composer).bottom, lessThanOrEqualTo(180));
    expect(tester.getRect(composer).top, greaterThan(tester.getRect(top).bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('polling starts on mount and stops when the page is removed', (tester) async {
    useView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final overrides = overridesFor(store, cloud, inkflySnapshot());
    await tester.pumpWidget(inkflyTestApp(home: const InkflyMascotPage(), overrides: overrides));
    await tester.pump();
    await tester.pump();
    expect(cloud.pollingStarts, 1);

    await tester.pumpWidget(inkflyTestApp(home: const SizedBox(), overrides: overrides));
    await tester.pump();
    await tester.pump();
    expect(cloud.pollingStops, 1);
    expect(tester.takeException(), isNull);
  });
}
// ~ Inkfly
