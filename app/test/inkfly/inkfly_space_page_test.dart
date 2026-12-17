import 'dart:async';

import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_mascot_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show secretStoreProvider;
import 'package:dsh_app/ui/plugins/islands/island_platform.dart';
import 'package:dsh_app/ui/inkfly/inkfly_space_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_tokens.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/ui/web/web_view_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../web/support/fake_webview.dart';

class _DelayedStore extends MemorySecretStore {
  final pending = Completer<String?>();

  @override
  Future<String?> read(String key) => pending.future;
}

class _FakeCloudController extends InkflyCloudController {
  @override
  InkflyCloudState build() => const InkflyCloudState();

  @override
  void startPolling() {}

  @override
  void stopPolling() {}

  @override
  void markAllRead() {}

  @override
  Future<void> refreshNow() async {}

  @override
  Future<void> sendAction({required String action, String? text, String? target}) async {}

  @override
  Future<void> updateAdminCookie(String? value) async {}
}

const _idleSnapshot = InkflyMascotSnapshot(
  mood: InkflyMascotMood.idle,
  expression: '温柔微笑',
  motion: 'fan_flutter',
  statusLabel: '待命中',
  activeAgents: [],
  unreadCount: 0,
  latestPreview: null,
  nodes: [],
  hasError: false,
  isBusy: false,
  isCloudRunning: false,
  nowHour: 14,
);

List<Override> _overrides() => [
  secretStoreProvider.overrideWithValue(MemorySecretStore()),
  inkflyCloudProvider.overrideWith(_FakeCloudController.new),
  inkflyMascotProvider.overrideWithValue(_idleSnapshot),
];

Widget _app({required bool dark, Widget? home, List<Override>? overrides}) => ProviderScope(
  overrides: overrides ?? _overrides(),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home ?? const InkflySpacePage(),
  ),
);

void main() {
  testWidgets('real polling starts after mount and stops on removal', (tester) async {
    final cloud = InkflyCloudController(client: MockClient((_) async => http.Response('{}', 200)));
    final overrides = <Override>[
      secretStoreProvider.overrideWithValue(MemorySecretStore()),
      inkflyCloudProvider.overrideWith(() => cloud),
      inkflyMascotProvider.overrideWithValue(_idleSnapshot),
    ];
    await tester.pumpWidget(_app(dark: false, overrides: overrides));
    await tester.pump();
    expect(cloud.state.isPolling, isTrue);
    await tester.pumpWidget(_app(dark: false, home: const SizedBox(), overrides: overrides));
    await tester.pump();
    expect(cloud.state.isPolling, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning to the mascot cancels pending site selection', (tester) async {
    final store = _DelayedStore();
    await tester.pumpWidget(
      _app(
        dark: false,
        overrides: [
          secretStoreProvider.overrideWithValue(store),
          inkflyCloudProvider.overrideWith(_FakeCloudController.new),
          inkflyMascotProvider.overrideWithValue(_idleSnapshot),
        ],
      ),
    );
    await tester.tap(find.text('书库').first);
    await tester.pump();
    expect(find.byType(WebViewPage, skipOffstage: false), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('魔女猫').first);
    store.pending.complete(null);
    await tester.pump();
    await tester.pump();
    expect(find.byType(WebViewPage, skipOffstage: false), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('renders the Inkfly space in ${dark ? 'dark' : 'light'} mode', (tester) async {
      await tester.pumpWidget(_app(dark: dark));
      await tester.pumpAndSettle();

      final colors = dark ? InkflyColors.dark : InkflyColors.light;
      final title = tester.widget<Text>(find.text('Inkfly 空间'));
      expect(title.style?.color, colors.text);
      expect(find.byKey(const ValueKey('inkfly-space-nav')), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-back')), findsOneWidget);
      expect(find.byTooltip('返回'), findsOneWidget);
      expect(find.text('月夜魔女猫'), findsOneWidget);
      expect(find.text('魔女猫'), findsOneWidget);
      expect(find.text('工作群'), findsOneWidget);
      expect(find.text('书库'), findsOneWidget);
      expect(find.text('有声书'), findsOneWidget);
      expect(find.text('主站'), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-live2d-fallback')), findsOneWidget);
      expect(find.byType(WebViewPage), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('back button pops the Inkfly space route', (tester) async {
    await tester.pumpWidget(
      _app(
        dark: false,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const InkflySpacePage())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(InkflySpacePage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inkfly-back')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflySpacePage), findsNothing);
  });

  testWidgets('only the visible site owns back and tab changes keep audio alive', (tester) async {
    final web = FakeWebViewPlatform();
    final islands = FakeIslandPlatform();
    final previous = IslandPlatform.instance;
    IslandPlatform.instance = islands;
    addTearDown(() => IslandPlatform.instance = previous);

    const home = Scaffold(body: Text('home'));
    await tester.pumpWidget(_app(dark: false, home: home));
    unawaited(
      Navigator.of(tester.element(find.text('home')))
          .push<void>(MaterialPageRoute(builder: (_) => const InkflySpacePage())),
    );
    await tester.pumpAndSettle();
    // The mascot stage fell back while no WebView platform was registered;
    // install the fake platform only for the site tabs.
    WebViewPlatform.instance = web;
    await tester.tap(find.text('有声书').first);
    await tester.pump();
    await tester.pump();
    final audio = web.controller;
    audio.finish();
    audio.history = 1;
    final pending = Completer<bool>();
    audio.pendingHistory = pending.future;
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.tap(find.text('书库').first);
    await tester.pump();
    await tester.pump();
    pending.complete(false);
    await tester.pump();
    final library = web.controllers.last;
    library.finish();
    library.history = 1;
    await tester.pumpWidget(_app(dark: true, home: home));
    await tester.pumpAndSettle();
    expect(web.controllers, [audio, library]);
    expect(islands.attached.map((e) => e.id), contains(audio.webViewIdentifier));
    expect(islands.paused, isEmpty);
    expect(islands.destroyed, isEmpty);
    expect(audio.loads, [InkflySite.audiobooks.uri]);
    expect(audio.reloads, 0);

    audio.pendingHistory = null;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(library.goBacks, 1);
    expect(audio.goBacks, 0);
    expect(find.byType(InkflySpacePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(audio.goBacks, 0);
  });

  test('InkflySite has the four hub destinations', () {
    expect(InkflySite.values.map((site) => site.title.zh), ['工作群 & 清澜', '书库 & 导图', '有声书工作室', 'Inkfly 主站']);
    expect(InkflySite.values.map((site) => site.title.en), [
      'Work Group & Qinglan',
      'Library & Mindmap',
      'Audiobook Studio',
      'Inkfly Home',
    ]);
    expect(InkflySite.values.map((site) => site.url), [
      'https://ql.inkfly.icu/#group',
      'https://read.inkfly.icu/',
      'https://inkfly.icu/tts/',
      'https://inkfly.icu/',
    ]);
    expect(InkflySite.values.map((site) => site.id), ['group', 'library', 'audiobooks', 'home']);
    expect(InkflySite.values.map((site) => site.host), [
      'ql.inkfly.icu',
      'read.inkfly.icu',
      'inkfly.icu',
      'inkfly.icu',
    ]);
  });

  test('InkflyColors keeps the exact light and dark tokens', () {
    expect(InkflyColors.light.bg, const Color(0xFFF6F8F8));
    expect(InkflyColors.light.bgElev, const Color(0xFFFFFFFF));
    expect(InkflyColors.light.bgSoft, const Color(0xFFEEF4F3));
    expect(InkflyColors.light.text, const Color(0xFF142220));
    expect(InkflyColors.light.textMuted, const Color(0xFF5B6F6C));
    expect(InkflyColors.light.border, const Color(0xFFDCE8E6));
    expect(InkflyColors.light.borderStrong, const Color(0xFFC0D6D3));
    expect(InkflyColors.light.sage, const Color(0xFFA1C5C0));
    expect(InkflyColors.light.accent, const Color(0xFF0F8A67));
    expect(InkflyColors.light.accentHover, const Color(0xFF0B7053));
    expect(InkflyColors.light.accentSoft, const Color(0x1F10B981));
    expect(InkflyColors.light.warning, const Color(0xFFD97706));
    expect(InkflyColors.light.danger, const Color(0xFFDC2626));

    expect(InkflyColors.dark.bg, const Color(0xFF070D0C));
    expect(InkflyColors.dark.bgElev, const Color(0xFF0D1716));
    expect(InkflyColors.dark.bgSoft, const Color(0xFF12211F));
    expect(InkflyColors.dark.text, const Color(0xFFE4F2EF));
    expect(InkflyColors.dark.textMuted, const Color(0xFF8EA9A4));
    expect(InkflyColors.dark.border, const Color(0xFF1B322F));
    expect(InkflyColors.dark.borderStrong, const Color(0xFF274A45));
    expect(InkflyColors.dark.sage, const Color(0xFFA1C5C0));
    expect(InkflyColors.dark.accent, const Color(0xFF10B981));
    expect(InkflyColors.dark.accentHover, const Color(0xFF34D399));
    expect(InkflyColors.dark.accentSoft, const Color(0x2910B981));
    expect(InkflyColors.dark.warning, const Color(0xFFFBBF24));
    expect(InkflyColors.dark.danger, const Color(0xFFF87171));
  });
}
// ~ Inkfly
