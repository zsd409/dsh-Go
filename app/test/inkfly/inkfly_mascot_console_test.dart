import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/inkfly/inkfly_cloud_client.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_live2d_server.dart';
import 'package:dsh_app/inkfly/inkfly_mascot_state.dart';
import 'package:dsh_app/inkfly/inkfly_models.dart';
import 'package:dsh_app/pets/pet_mood.dart' show PetRun, PetSignals;
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show HostRef, secretStoreProvider;
import 'package:dsh_app/ui/inkfly/inkfly_live2d_stage.dart';
import 'package:dsh_app/ui/inkfly/inkfly_mascot_console.dart';
import 'package:dsh_app/ui/inkfly/inkfly_space_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_tokens.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/ui/web/web_view_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:webview_flutter/webview_flutter.dart' show WebViewController;
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../web/support/fake_webview.dart';

InkflyServerNode _node(String region, {bool? online}) => InkflyServerNode(
  id: region,
  name: region,
  region: region,
  online: online,
  latencyMs: online == true ? 24 : null,
  lastHeartbeat: '',
  detail: '',
);

InkflyServersSnapshot _servers(List<InkflyServerNode> nodes) => InkflyServersSnapshot(nodes: nodes, updatedAt: '');

PetSignals _signals({List<PetRun> runs = const []}) => PetSignals(lastInteraction: DateTime(2026, 1, 1), runs: runs);

InkflyGroupState _group({
  String status = 'idle',
  List<InkflyGroupMember> activeAgents = const [],
  InkflyGroupMessage? latestMessage,
}) => InkflyGroupState(
  enabled: const [],
  status: status,
  activeAgents: activeAgents,
  latestMessage: latestMessage,
  updatedAt: '',
);

const _message = InkflyGroupMessage(turnId: 't1', msgCount: 1, sender: '清澜', text: '节点已恢复', at: '1', isSelf: false);

InkflyMascotSnapshot _derive({
  PetState petState = const PetState(),
  PetSignals? petSignals,
  InkflyCloudState cloud = const InkflyCloudState(),
  DateTime? now,
}) => deriveInkflyMascotSnapshot(
  petState: petState,
  petSignals: petSignals ?? _signals(),
  cloud: cloud,
  now: now ?? DateTime(2026, 1, 1, 14),
);

InkflyMascotSnapshot _snapshot({
  InkflyMascotMood mood = InkflyMascotMood.idle,
  String expression = '温柔微笑',
  String? motion = 'fan_flutter',
  String statusLabel = '待命中',
  List<String> activeAgents = const [],
  int unreadCount = 0,
  String? latestPreview,
  List<InkflyServerNode> nodes = const [],
  bool isCloudRunning = false,
}) => InkflyMascotSnapshot(
  mood: mood,
  expression: expression,
  motion: motion,
  statusLabel: statusLabel,
  activeAgents: activeAgents,
  unreadCount: unreadCount,
  latestPreview: latestPreview,
  nodes: nodes,
  hasError: mood == InkflyMascotMood.error,
  isBusy: isCloudRunning || mood == InkflyMascotMood.busy,
  isCloudRunning: isCloudRunning,
  nowHour: 14,
);

/// HttpOverrides' own client is the real one; the test binding answers every
/// request with 400 otherwise.
class _RealHttp extends HttpOverrides {}

class _Assets extends CachingAssetBundle {
  _Assets(this.files);

  final Map<String, List<int>> files;

  @override
  Future<ByteData> load(String key) async {
    final bytes = files[key];
    if (bytes == null) throw StateError('no asset $key');
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

Map<String, List<int>> _assetFiles() => {
  '$live2DAssetPrefix/index.html': utf8.encode('<!doctype html><title>witch</title>'),
  '$live2DAssetPrefix/assets/app.js': utf8.encode('console.log("stage")'),
  '$live2DAssetPrefix/assets/app.css': utf8.encode('body{background:#100d20}'),
  '$live2DAssetPrefix/rig/rig.json': utf8.encode('{"parts":[]}'),
  '$live2DAssetPrefix/rig/parts/hat.png': const [0x89, 0x50, 0x4e, 0x47],
};

class _FakeCloudController extends InkflyCloudController {
  _FakeCloudController(this.initial);

  final InkflyCloudState initial;
  final actions = <({String action, String? text, String? target})>[];
  int markAllReadCalls = 0;
  int updateCookieCalls = 0;
  String? lastCookie;
  Completer<void>? pending;
  Object? sendError;

  @override
  InkflyCloudState build() => initial;

  @override
  void startPolling() {}

  @override
  void stopPolling() {}

  @override
  void markAllRead() {
    markAllReadCalls++;
    final current = state;
    state = InkflyCloudState(
      groupState: current.groupState,
      servers: current.servers,
      isPolling: current.isPolling,
      unreadCount: 0,
      lastNotifiedKey: current.lastNotifiedKey,
      lastError: current.lastError,
      hasAuthCookie: current.hasAuthCookie,
    );
  }

  @override
  Future<void> refreshNow() async {}

  @override
  Future<void> sendAction({required String action, String? text, String? target}) async {
    actions.add((action: action, text: text, target: target));
    await pending?.future;
    if (sendError case final error?) throw error;
  }

  @override
  Future<void> updateAdminCookie(String? value) async {
    updateCookieCalls++;
    lastCookie = value;
    final current = state;
    state = InkflyCloudState(
      groupState: current.groupState,
      servers: current.servers,
      isPolling: current.isPolling,
      unreadCount: current.unreadCount,
      lastNotifiedKey: current.lastNotifiedKey,
      lastError: current.lastError,
      hasAuthCookie: value != null,
    );
  }
}

Widget _consoleApp({
  required _FakeCloudController cloud,
  InkflyMascotSnapshot snapshot = const InkflyMascotSnapshot(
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
  ),
  bool deriveFromCloud = false,
  VoidCallback? onOpenWorkGroup,
  InkflyLive2DController? stageController,
  Widget? home,
}) => ProviderScope(
  overrides: [
    secretStoreProvider.overrideWithValue(MemorySecretStore()),
    inkflyCloudProvider.overrideWith(() => cloud),
    if (deriveFromCloud)
      inkflyMascotProvider.overrideWith((ref) {
        final state = ref.watch(inkflyCloudProvider);
        return deriveInkflyMascotSnapshot(
          petState: const PetState(),
          petSignals: PetSignals(lastInteraction: DateTime(2026, 1, 1)),
          cloud: state,
          now: DateTime(2026, 1, 1, 14),
        );
      })
    else
      inkflyMascotProvider.overrideWithValue(snapshot),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: ThemeMode.light,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home:
        home ??
        Scaffold(
          body: InkflyMascotConsole(onOpenWorkGroup: onOpenWorkGroup, stageController: stageController),
        ),
  ),
);

void main() {
  group('deriveInkflyMascotSnapshot', () {
    test('maps error, busy, excited, sleepy and idle with supported keys', () {
      final idle = _derive();
      expect(idle.mood, InkflyMascotMood.idle);
      expect(idle.expression, '温柔微笑');
      expect(idle.motion, 'fan_flutter');
      expect(idle.isBusy, isFalse);
      expect(idle.hasError, isFalse);
      expect(idle.nowHour, 14);

      final sleepy = _derive(now: DateTime(2026, 1, 1, 2));
      expect(sleepy.mood, InkflyMascotMood.sleepy);
      expect(sleepy.expression, '困倦');
      expect(sleepy.motion, 'sleepy_yawn');
      expect(sleepy.nowHour, 2);
      expect(_derive(now: DateTime(2026, 1, 1, 6)).mood, InkflyMascotMood.idle);

      final excited = _derive(
        cloud: InkflyCloudState(groupState: _group(latestMessage: _message), unreadCount: 2),
      );
      expect(excited.mood, InkflyMascotMood.excited);
      expect(excited.expression, '星芒惊喜');
      expect(excited.motion, 'ear_perk');
      expect(excited.unreadCount, 2);
      expect(excited.latestPreview, '清澜: 节点已恢复');

      for (final state in [PetStateName.notification, PetStateName.attention, PetStateName.waking]) {
        final local = _derive(petState: PetState(state: state));
        expect(local.mood, InkflyMascotMood.excited, reason: state.name);
      }
      expect(
        _derive(
          cloud: InkflyCloudState(groupState: _group(status: 'completed')),
        ).mood,
        InkflyMascotMood.excited,
      );

      final cloudBusy = _derive(
        cloud: InkflyCloudState(
          groupState: _group(
            status: 'running',
            activeAgents: const [InkflyGroupMember(id: 'qinglan', name: '清澜')],
          ),
        ),
      );
      expect(cloudBusy.mood, InkflyMascotMood.busy);
      expect(cloudBusy.expression, '月夜施法');
      expect(cloudBusy.motion, 'magic_cast');
      expect(cloudBusy.isBusy, isTrue);
      expect(cloudBusy.isCloudRunning, isTrue);
      expect(cloudBusy.activeAgents, contains('清澜'));

      final localBusy = _derive(
        petState: const PetState(state: PetStateName.working),
        petSignals: _signals(runs: [PetRun(HostRef.local, 's1', title: '本地任务')]),
      );
      expect(localBusy.mood, InkflyMascotMood.busy);
      expect(localBusy.expression, '月夜施法');
      expect(localBusy.motion, 'magic_cast');
      expect(localBusy.activeAgents, contains('本地任务'));
      for (final state in [PetStateName.thinking, PetStateName.juggling, PetStateName.sweeping]) {
        expect(
          _derive(petState: PetState(state: state)).mood,
          InkflyMascotMood.busy,
          reason: state.name,
        );
      }

      final localError = _derive(petState: const PetState(state: PetStateName.error));
      expect(localError.mood, InkflyMascotMood.error);
      expect(localError.expression, '委屈泪眼');
      expect(localError.motion, 'tsundere');
      expect(localError.hasError, isTrue);

      final cloudError = _derive(
        cloud: const InkflyCloudState(lastError: InkflyApiException(InkflyApiError.unauthorized, 403)),
      );
      expect(cloudError.mood, InkflyMascotMood.error);
      expect(cloudError.expression, '委屈泪眼');
      expect(cloudError.motion, 'tsundere');
      expect(cloudError.hasError, isTrue);

      final nodeError = _derive(
        cloud: InkflyCloudState(servers: _servers([_node('HK', online: true), _node('JD', online: false)])),
      );
      expect(nodeError.mood, InkflyMascotMood.error);
      expect(nodeError.expression, '委屈泪眼');
      expect(nodeError.statusLabel, '节点离线');
      expect(nodeError.hasError, isTrue);

      for (final snapshot in [idle, sleepy, excited, cloudBusy, localBusy, localError, cloudError, nodeError]) {
        expect(inkflyMascotExpressions, contains(snapshot.expression));
        if (snapshot.motion != null) expect(inkflyMascotMotions, contains(snapshot.motion));
      }
    });

    test('keeps the five-level priority order', () {
      final errorWins = _derive(
        petState: const PetState(state: PetStateName.error),
        cloud: InkflyCloudState(
          groupState: _group(
            status: 'running',
            activeAgents: const [InkflyGroupMember(id: 'a', name: 'A')],
          ),
          unreadCount: 3,
          servers: _servers([_node('HK', online: false)]),
        ),
        now: DateTime(2026, 1, 1, 2),
      );
      expect(errorWins.mood, InkflyMascotMood.error);
      expect(errorWins.isBusy, isTrue);
      expect(errorWins.isCloudRunning, isTrue);

      final busyWins = _derive(
        petState: const PetState(state: PetStateName.working),
        cloud: InkflyCloudState(groupState: _group(status: 'running'), unreadCount: 3),
        now: DateTime(2026, 1, 1, 2),
      );
      expect(busyWins.mood, InkflyMascotMood.busy);

      final excitedWins = _derive(
        petState: const PetState(state: PetStateName.notification),
        cloud: const InkflyCloudState(unreadCount: 1),
        now: DateTime(2026, 1, 1, 2),
      );
      expect(excitedWins.mood, InkflyMascotMood.excited);

      expect(_derive(now: DateTime(2026, 1, 1, 2)).mood, InkflyMascotMood.sleepy);
      expect(_derive(now: DateTime(2026, 1, 1, 14)).mood, InkflyMascotMood.idle);
    });

    test('ships the exact companion expression and motion keys', () {
      expect(inkflyMascotExpressions, {
        '默认',
        '温柔微笑',
        '魅惑坏笑',
        '高冷睥睨',
        '星芒惊喜',
        '俏皮眨眼',
        '吐舌卖萌',
        '鼓腮害羞',
        '委屈泪眼',
        '气鼓鼓',
        '困倦',
        '专注',
        '心动陶醉',
        '掩扇浅笑',
        '慵懒微醺',
        '月夜施法',
      });
      expect(inkflyMascotMotions, {
        'fan_flutter',
        'magic_cast',
        'tsundere',
        'graceful_bow',
        'cat_purr',
        'cheeky_blep',
        'fan_peek',
        'ear_perk',
        'sleepy_yawn',
        'arcane_finale',
      });
    });
  });

  group('InkflyLive2DServer', () {
    late InkflyLive2DServer server;
    late HttpClient client;

    Future<(int, List<int>, HttpHeaders)> getBytes(Uri uri, {String method = 'GET'}) =>
        HttpOverrides.runWithHttpOverrides(() async {
          final request = await client.openUrl(method, uri);
          final response = await request.close();
          final bytes = <int>[];
          await for (final chunk in response) {
            bytes.addAll(chunk);
          }
          return (response.statusCode, bytes, response.headers);
        }, _RealHttp());

    Future<(int, String, HttpHeaders)> get(Uri uri, {String method = 'GET'}) async {
      final (status, bytes, headers) = await getBytes(uri, method: method);
      return (status, utf8.decode(bytes), headers);
    }

    Uri at(String path) {
      final entry = server.entryUri;
      final token = entry.pathSegments.first;
      return Uri.parse('http://127.0.0.1:${entry.port}/$token/$path');
    }

    setUp(() async {
      server = await InkflyLive2DServer.start(_Assets(_assetFiles()));
      client = HttpOverrides.runWithHttpOverrides(() => HttpClient(), _RealHttp());
    });

    tearDown(() async {
      client.close(force: true);
      await server.close();
    });

    test('entryUri is loopback, token-scoped and in companion mode', () {
      final entry = server.entryUri;
      expect(entry.host, '127.0.0.1');
      expect(entry.scheme, 'http');
      expect(entry.port, isNot(0));
      expect(entry.pathSegments.last, 'index.html');
      expect(entry.queryParameters['companion'], '1');
      expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(entry.pathSegments.first), isTrue);
      expect(server.ownsUrl(entry.toString()), isTrue);
      expect(server.ownsUrl(at('assets/app.js').toString()), isTrue);
      expect(server.ownsUrl('https://example.com/'), isFalse);
      expect(server.ownsUrl('http://127.0.0.1:${entry.port}/wrong/index.html'), isFalse);
      expect(server.ownsUrl('http://127.0.0.1:1/${entry.pathSegments.first}/index.html'), isFalse);
    });

    test('serves index and subdirectory assets with MIME and hardening headers', () async {
      final (status, body, headers) = await get(server.entryUri);
      expect(status, 200);
      expect(body, contains('witch'));
      expect(headers.contentType?.mimeType, 'text/html');
      expect(headers.contentType?.charset, 'utf-8');
      expect(headers.value('x-content-type-options'), 'nosniff');
      expect(headers.value('cache-control'), 'no-store');

      final js = await get(at('assets/app.js'));
      expect(js.$1, 200);
      expect(js.$2, contains('stage'));
      expect(js.$3.contentType?.mimeType, 'text/javascript');
      expect(js.$3.value('x-content-type-options'), 'nosniff');

      expect((await get(at('assets/app.css'))).$3.contentType?.mimeType, 'text/css');
      final rig = await get(at('rig/rig.json'));
      expect(rig.$1, 200);
      expect(rig.$3.contentType?.mimeType, 'application/json');
      final png = await getBytes(at('rig/parts/hat.png'));
      expect(png.$1, 200);
      expect(png.$2.take(4), [0x89, 0x50, 0x4e, 0x47]);
      expect(png.$3.contentType?.mimeType, 'image/png');

      final head = await get(server.entryUri, method: 'HEAD');
      expect(head.$1, 200);
      expect(head.$2, isEmpty);
      expect(head.$3.value(HttpHeaders.contentLengthHeader), isNotNull);
    });

    test('refuses missing or wrong tokens and path traversal', () async {
      final entry = server.entryUri;
      final token = entry.pathSegments.first;
      final base = 'http://127.0.0.1:${entry.port}';
      for (final path in ['/', '/index.html', '/wrong/index.html', '/${token}x/index.html']) {
        final (status, body, _) = await get(Uri.parse('$base$path'));
        expect(status, 403, reason: path);
        expect(body, isEmpty, reason: path);
      }

      for (final path in [
        '/$token/%2e%2e/index.html',
        '/$token/rig/%2e%2e/%2e%2e/index.html',
        '/$token/..%2findex.html',
        '/$token/rig/%2e%2e%5cindex.html',
      ]) {
        final (status, body, _) = await get(Uri.parse('$base$path'));
        // Uri may resolve a literal `..` before it reaches the server, leaving
        // a path without the token; both are refusals and never asset bytes.
        expect(status, anyOf(403, 404), reason: path);
        expect(body, isEmpty, reason: path);
      }

      expect((await get(at('missing.html'))).$1, 404);
      expect((await get(at('index.html'), method: 'POST')).$1, 404);
      expect((await get(at('index.html'), method: 'DELETE')).$1, 404);
    });

    test('path and MIME helpers reject unsafe input', () {
      expect(isSafeLive2DPath('index.html'), isTrue);
      expect(isSafeLive2DPath('rig/parts/hat.png'), isTrue);
      for (final path in [
        '',
        '/index.html',
        'index.html/',
        'rig\\parts\\hat.png',
        '../index.html',
        '%2e%2e/index.html',
        'rig/%5cindex.html',
        'rig/../index.html',
        'rig//parts/hat.png',
        './index.html',
        'rig/\u0000hat.png',
      ]) {
        expect(isSafeLive2DPath(path), isFalse, reason: path);
      }
      expect(live2DContentType('a.html'), 'text/html; charset=utf-8');
      expect(live2DContentType('a.js'), 'text/javascript; charset=utf-8');
      expect(live2DContentType('a.mjs'), 'text/javascript; charset=utf-8');
      expect(live2DContentType('a.wasm'), 'application/wasm');
      expect(live2DContentType('a.css'), 'text/css; charset=utf-8');
      expect(live2DContentType('a.json'), 'application/json; charset=utf-8');
      expect(live2DContentType('a.png'), 'image/png');
      expect(live2DContentType('a.jpg'), 'image/jpeg');
      expect(live2DContentType('a.webp'), 'image/webp');
      expect(live2DContentType('a.svg'), 'image/svg+xml');
      expect(live2DContentType('a.moc3'), 'application/octet-stream');
      expect(live2DContentType('a.wav'), 'audio/wav');
      expect(live2DContentType('a.mp3'), 'audio/mpeg');
      expect(live2DContentType('a.ogg'), 'audio/ogg');
      expect(live2DContentType('a.woff2'), 'font/woff2');
      expect(live2DContentType('unknown'), 'application/octet-stream');
    });

    test('close releases the port and is idempotent', () async {
      final entry = server.entryUri;
      await server.close();
      await server.close();
      expect(server.ownsUrl(entry.toString()), isFalse);
      final rebound = await ServerSocket.bind(InternetAddress.loopbackIPv4, entry.port);
      await rebound.close();
    });
  });

  group('InkflyLive2DController', () {
    testWidgets('replays only the latest pose when React registers late and on reload', (tester) async {
      final web = FakeWebViewController(const PlatformWebViewControllerCreationParams());
      final controller = InkflyLive2DController()..attach(WebViewController.fromPlatform(web));
      controller.applyMood('温柔微笑', 'fan_flutter');
      final ready = controller.markReady();
      await tester.pump();
      expect(web.scripts, isEmpty);
      controller.applyMood('月夜施法', 'magic_cast');
      web.results = (_) => true;
      await tester.pump(const Duration(milliseconds: 50));
      await ready;
      controller.applyMood('月夜施法', 'magic_cast');
      expect(web.scripts, [
        contains('setExpression("月夜施法")'),
        contains('playMotion("magic_cast")'),
        contains('toggleStudioUi(false)'),
      ]);
      await controller.markReady();
      expect(web.scripts.skip(3), web.scripts.take(3));
    });

    test('guards the page bridge and JSON-encodes arguments', () {
      const expression = '温柔"微笑); window.pwned = true; //';
      final script = inkflyCompanionScript('setExpression', [expression]);
      expect(script, contains('if (window.InkflyCompanion) {'));
      expect(script, contains('typeof window.InkflyCompanion.setExpression === "function"'));
      expect(script, contains('window.InkflyCompanion.setExpression(${jsonEncode(expression)});'));
      expect(inkflyCompanionScript('toggleStudioUi', [true]), contains('toggleStudioUi(true)'));
      expect(inkflyCompanionScript('resetView', const []), contains('resetView()'));

      final controller = InkflyLive2DController();
      expect(controller.studioVisible, isFalse);
      controller.toggleStudioUi();
      expect(controller.studioVisible, isTrue);
      controller.setStudioUiVisible(false);
      expect(controller.studioVisible, isFalse);
    });
  });

  group('InkflyMascotConsole', () {
    testWidgets('renders the fallback stage, status capsule, nodes and remote bar', (tester) async {
      final cloud = _FakeCloudController(const InkflyCloudState());
      final snapshot = _snapshot(
        mood: InkflyMascotMood.busy,
        expression: '月夜施法',
        motion: 'magic_cast',
        statusLabel: '本地 Agent 运行中',
        activeAgents: const ['清澜', '墨羽'],
        nodes: [_node('HK', online: true), _node('JD', online: false), _node('JP')],
      );
      await tester.pumpWidget(_consoleApp(cloud: cloud, snapshot: snapshot));
      await tester.pump();

      expect(find.byKey(const ValueKey('inkfly-live2d-fallback')), findsOneWidget);
      expect(find.textContaining('月夜施法'), findsOneWidget);
      expect(find.text('本地 Agent 运行中'), findsNWidgets(2));
      expect(find.text('清澜 · 墨羽'), findsOneWidget);
      for (final region in ['HK', 'JD', 'JP']) {
        expect(find.text(region), findsOneWidget, reason: region);
      }
      expect(find.byKey(const ValueKey('inkfly-status-capsule')), findsOneWidget);
      expect(find.text('@工作组'), findsOneWidget);
      expect(find.text('@接力'), findsOneWidget);
      expect(find.text('@顾清澜'), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-stop-action')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('quick capsules and free input send start actions', (tester) async {
      final cloud = _FakeCloudController(const InkflyCloudState());
      await tester.pumpWidget(_consoleApp(cloud: cloud));
      await tester.pump();

      for (final label in ['@工作组', '@接力', '@顾清澜']) {
        await tester.tap(find.text(label));
        await tester.pump();
      }
      await tester.enterText(find.byKey(const ValueKey('inkfly-remote-input')), '查一下节点');
      await tester.tap(find.byKey(const ValueKey('inkfly-remote-send')));
      await tester.pump();

      expect(cloud.actions.map((entry) => entry.action), ['start', 'start', 'start', 'start']);
      expect(cloud.actions.map((entry) => entry.text), ['@工作组', '@接力', '@顾清澜', '查一下节点']);
      expect(cloud.actions.every((entry) => entry.target == null), isTrue);
      final field = tester.widget<TextField>(find.byKey(const ValueKey('inkfly-remote-input')));
      expect(field.controller?.text, isEmpty);
    });

    testWidgets('ignores duplicate actions, preserves edits and reports failures', (tester) async {
      final cloud = _FakeCloudController(const InkflyCloudState())..pending = Completer<void>();
      await tester.pumpWidget(_consoleApp(cloud: cloud));
      final input = find.byKey(const ValueKey('inkfly-remote-input'));
      final send = find.byKey(const ValueKey('inkfly-remote-send'));
      await tester.enterText(input, 'first');
      await tester.tap(send);
      await tester.tap(send);
      await tester.tap(find.text('@接力'));
      await tester.enterText(input, 'next');
      expect(cloud.actions, hasLength(1));
      cloud.pending!.complete();
      await tester.pump();
      expect(tester.widget<TextField>(input).controller!.text, 'next');
      cloud.sendError = const InkflyApiException(InkflyApiError.network);
      await tester.tap(send);
      await tester.pump();
      await tester.pump();
      expect(find.text('发送失败'), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, 'next');
    });

    testWidgets('red stop button calls the stop action only while cloud is running', (tester) async {
      final cloud = _FakeCloudController(const InkflyCloudState());
      final running = _snapshot(
        mood: InkflyMascotMood.busy,
        expression: '月夜施法',
        motion: 'magic_cast',
        statusLabel: '云端 Agent 运行中',
        isCloudRunning: true,
      );
      await tester.pumpWidget(_consoleApp(cloud: cloud, snapshot: running));
      await tester.pump();

      final stop = find.byKey(const ValueKey('inkfly-stop-action'));
      expect(stop, findsOneWidget);
      final container = tester.widget<Container>(find.descendant(of: stop, matching: find.byType(Container)).first);
      expect((container.decoration as BoxDecoration?)?.color, InkflyColors.light.danger);

      await tester.tap(stop);
      await tester.pump();
      expect(cloud.actions, hasLength(1));
      expect(cloud.actions.single.action, 'stop');
      expect(cloud.actions.single.text, isNull);
      expect(cloud.actions.single.target, isNull);
    });

    testWidgets('message bubble opens the work group and clears unread', (tester) async {
      final cloud = _FakeCloudController(InkflyCloudState(groupState: _group(latestMessage: _message), unreadCount: 2));
      var opened = 0;
      await tester.pumpWidget(_consoleApp(cloud: cloud, deriveFromCloud: true, onOpenWorkGroup: () => opened++));
      await tester.pump();

      expect(find.byKey(const ValueKey('inkfly-message-bubble')), findsOneWidget);
      expect(find.text('清澜: 节点已恢复'), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-unread-badge')), findsOneWidget);
      expect(find.textContaining('星芒惊喜'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inkfly-message-bubble')));
      await tester.pumpAndSettle();

      expect(opened, 1);
      expect(cloud.markAllReadCalls, 1);
      expect(cloud.state.unreadCount, 0);
      expect(find.byKey(const ValueKey('inkfly-message-bubble')), findsNothing);
      expect(find.byKey(const ValueKey('inkfly-unread-badge')), findsNothing);
      expect(find.textContaining('温柔微笑'), findsOneWidget);
    });

    testWidgets('SSO cookie sheet saves through the cloud controller', (tester) async {
      final cloud = _FakeCloudController(const InkflyCloudState());
      await tester.pumpWidget(_consoleApp(cloud: cloud));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('inkfly-auth-cookie')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inkfly-auth-field')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('inkfly-auth-field')), 'sample-cookie');
      await tester.tap(find.byKey(const ValueKey('inkfly-auth-save')));
      await tester.pumpAndSettle();

      expect(cloud.updateCookieCalls, 1);
      expect(cloud.lastCookie, 'sample-cookie');
      expect(find.byKey(const ValueKey('inkfly-auth-field')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('message bubble switches the hub to the work group and clears unread', (tester) async {
      final cloud = _FakeCloudController(InkflyCloudState(groupState: _group(latestMessage: _message), unreadCount: 2));
      // Mount with no WebView platform so the mascot stage takes its Flutter
      // fallback; the site tab below gets the fake platform.
      await tester.pumpWidget(_consoleApp(cloud: cloud, deriveFromCloud: true, home: const InkflySpacePage()));
      await tester.pumpAndSettle();
      expect(find.byType(InkflySpacePage), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-message-bubble')), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-nav-unread')), findsOneWidget);

      WebViewPlatform.instance = FakeWebViewPlatform();
      await tester.tap(find.byKey(const ValueKey('inkfly-message-bubble')));
      // The site tab's WebView is loading (an indeterminate progress bar), so
      // pump finite frames rather than pumpAndSettle.
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(cloud.markAllReadCalls, 1);
      expect(cloud.state.unreadCount, 0);
      expect(find.byType(WebViewPage), findsOneWidget);
      expect(find.byKey(const ValueKey('inkfly-message-bubble')), findsNothing);
      expect(find.byKey(const ValueKey('inkfly-nav-unread')), findsNothing);
    });
  });
}
// ~ Inkfly
