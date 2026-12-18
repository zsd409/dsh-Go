import 'package:dsh_app/inkfly/inkfly_auth.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_models.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show secretStoreProvider;
import 'package:dsh_app/ui/inkfly/inkfly_account_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inkfly_test_support.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  void useTallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('renders sign-in badge, nodes and single-page entries', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(
      inkflyCloudState(
        servers: InkflyServersSnapshot(
          nodes: [
            inkflyNode('HK', online: true, latency: 24, cpu: 12, mem: 34, disk: 56),
            inkflyNode('JD', online: false, latency: 48, cpu: 5, mem: 20, disk: 40),
            inkflyNode('JP', latency: null, cpu: null, mem: null, disk: null),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyAccountPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(InkflyAccountPage), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-account-badge')), findsOneWidget);
    expect(find.text('未登录'), findsOneWidget);
    for (final region in ['HK', 'JD', 'JP']) {
      expect(find.byKey(ValueKey('inkfly-node-$region')), findsOneWidget, reason: region);
    }
    expect(find.text('在线'), findsOneWidget);
    expect(find.text('离线'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('24 ms'), findsOneWidget);
    expect(find.text('12%'), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-open-home')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-open-group')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-open-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-open-audiobooks')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inkfly-refresh')));
    await tester.pump();
    expect(cloud.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login, verify and logout use the cloud controller', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState());
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyAccountPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('inkfly-login-submit')));
    await tester.pump();
    expect(find.text('请输入管理员密码'), findsOneWidget);
    expect(cloud.logins, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('inkfly-login-password')), 's3cret');
    await tester.tap(find.byKey(const ValueKey('inkfly-login-submit')));
    await tester.pump();
    await tester.pump();
    expect(cloud.logins, ['s3cret']);
    expect(find.text('已登录'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inkfly-verify')));
    await tester.pump();
    await tester.pump();
    expect(cloud.verifyCalls, 1);

    await tester.tap(find.byKey(const ValueKey('inkfly-logout')));
    await tester.pump();
    await tester.pump();
    expect(cloud.logoutCalls, 1);
    expect(find.text('未登录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('file cabinet passkey saves and clears through secure storage', (tester) async {
    useTallView(tester);
    final store = MemorySecretStore({'inkfly_owner_passkey': 'old'});
    final cookies = InkflyCookieStore(store);
    final cloud = FakeInkflyCloud(inkflyCloudState());
    await tester.pumpWidget(
      inkflyTestApp(
        home: const InkflyAccountPage(),
        overrides: [secretStoreProvider.overrideWithValue(store), inkflyCloudProvider.overrideWith(() => cloud)],
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final field = find.byKey(const ValueKey('inkfly-passkey-field'));
    expect(tester.widget<TextField>(field).controller?.text, 'old');
    expect(tester.widget<Text>(find.byKey(const ValueKey('inkfly-passkey-state'))).data, '已设置');

    await tester.enterText(field, ' new ');
    await tester.tap(find.byKey(const ValueKey('inkfly-passkey-save')));
    await tester.pump();
    await tester.pump();
    expect(await cookies.readOwnerPasskey(), ' new ');
    expect(tester.widget<Text>(find.byKey(const ValueKey('inkfly-passkey-state'))).data, '已设置');

    await tester.tap(find.byKey(const ValueKey('inkfly-passkey-clear')));
    await tester.pump();
    await tester.pump();
    expect(await cookies.readOwnerPasskey(), isNull);
    expect(tester.widget<Text>(find.byKey(const ValueKey('inkfly-passkey-state'))).data, '未设置');
    expect(tester.takeException(), isNull);
  });
}
// ~ Inkfly
