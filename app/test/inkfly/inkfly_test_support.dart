import 'dart:async';
import 'dart:io';

import 'package:dsh_app/inkfly/inkfly_cloud_client.dart';
import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_files_state.dart';
import 'package:dsh_app/inkfly/inkfly_mascot_state.dart';
import 'package:dsh_app/inkfly/inkfly_models.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

Widget inkflyTestApp({
  required Widget home,
  required List<Override> overrides,
  bool dark = false,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  ),
);

InkflyCloudState inkflyCloudState({
  InkflyGroupState? groupState,
  InkflyServersSnapshot? servers,
  bool isPolling = false,
  int unreadCount = 0,
  String? lastNotifiedKey,
  InkflyApiException? lastError,
  bool hasAuthCookie = false,
  List<InkflyGroupTurn> olderTurns = const [],
  bool hasMoreHistory = true,
  bool isLoadingHistory = false,
}) => InkflyCloudState(
  groupState: groupState,
  servers: servers,
  isPolling: isPolling,
  unreadCount: unreadCount,
  lastNotifiedKey: lastNotifiedKey,
  lastError: lastError,
  hasAuthCookie: hasAuthCookie,
  olderTurns: olderTurns,
  hasMoreHistory: hasMoreHistory,
  isLoadingHistory: isLoadingHistory,
);

InkflyCloudState withCloud(
  InkflyCloudState current, {
  InkflyGroupState? groupState,
  InkflyServersSnapshot? servers,
  bool? isPolling,
  int? unreadCount,
  InkflyApiException? lastError,
  bool clearError = false,
  bool? hasAuthCookie,
  List<InkflyGroupTurn>? olderTurns,
  bool? hasMoreHistory,
  bool? isLoadingHistory,
}) => InkflyCloudState(
  groupState: groupState ?? current.groupState,
  servers: servers ?? current.servers,
  isPolling: isPolling ?? current.isPolling,
  unreadCount: unreadCount ?? current.unreadCount,
  lastNotifiedKey: current.lastNotifiedKey,
  lastError: clearError ? null : (lastError ?? current.lastError),
  hasAuthCookie: hasAuthCookie ?? current.hasAuthCookie,
  olderTurns: olderTurns ?? current.olderTurns,
  hasMoreHistory: hasMoreHistory ?? current.hasMoreHistory,
  isLoadingHistory: isLoadingHistory ?? current.isLoadingHistory,
);

class FakeInkflyCloud extends InkflyCloudController {
  FakeInkflyCloud(this.initial);

  InkflyCloudState initial;
  final actions = <({String action, String? text, String? target})>[];
  final casualCalls = <({int version, bool casual})>[];
  final logins = <String>[];
  final cookies = <String?>[];
  final olderPages = <List<InkflyGroupTurn>>[];
  int refreshCalls = 0;
  int verifyCalls = 0;
  int logoutCalls = 0;
  int markAllReadCalls = 0;
  int loadOlderCalls = 0;
  int pollingStarts = 0;
  int pollingStops = 0;
  bool verifyResult = true;
  Object? loginError;
  Object? verifyError;
  Object? logoutError;
  Object? actionError;
  Object? casualError;
  Object? olderError;

  @override
  InkflyCloudState build() => initial;

  void emit(InkflyCloudState next) {
    state = next;
  }

  @override
  void startPolling() {
    pollingStarts++;
  }

  @override
  void stopPolling() {
    pollingStops++;
  }

  @override
  void markAllRead() {
    markAllReadCalls++;
    emit(withCloud(state, unreadCount: 0));
  }

  @override
  Future<void> refreshNow() async {
    refreshCalls++;
  }

  @override
  Future<void> loadOlderTurns() async {
    loadOlderCalls++;
    if (olderError case final error?) throw error;
    final older = olderPages.isEmpty ? const <InkflyGroupTurn>[] : olderPages.removeAt(0);
    emit(
      withCloud(
        state,
        olderTurns: List.unmodifiable([...older, ...state.olderTurns]),
        hasMoreHistory: olderPages.isNotEmpty,
        clearError: true,
      ),
    );
  }

  @override
  Future<void> sendAction({required String action, String? text, String? target}) async {
    actions.add((action: action, text: text, target: target));
    if (actionError case final error?) throw error;
  }

  @override
  Future<void> setCasual({required int settingsVersion, required bool casual}) async {
    casualCalls.add((version: settingsVersion, casual: casual));
    if (casualError case final error?) throw error;
  }

  @override
  Future<void> loginAdmin(String password) async {
    logins.add(password);
    if (loginError case final error?) throw error;
    emit(withCloud(state, hasAuthCookie: true));
  }

  @override
  Future<bool> verifyAdmin() async {
    verifyCalls++;
    if (verifyError case final error?) throw error;
    return verifyResult;
  }

  @override
  Future<void> logoutAdmin() async {
    logoutCalls++;
    if (logoutError case final error?) throw error;
    emit(withCloud(state, hasAuthCookie: false));
  }

  @override
  Future<void> updateAdminCookie(String? value) async {
    cookies.add(value);
    emit(withCloud(state, hasAuthCookie: value?.trim().isNotEmpty == true));
  }
}

class FakeInkflyFiles extends InkflyFilesController {
  FakeInkflyFiles(this.initial);

  InkflyFilesState initial;
  final filters = <InkflyFileFilter>[];
  final saved = <InkflyFileItem>[];
  final opened = <InkflyFileItem>[];
  final shared = <InkflyFileItem>[];
  final deleted = <InkflyFileItem>[];
  final uploads = <({String name, InkflyFileNode node})>[];
  int refreshCalls = 0;
  InkflySaveResult? saveResult = (location: 'Download/DSH-Go/file', chosenPlace: false);
  Completer<void>? saveGate;
  InkflyDownloadProgress? progressToPublish;
  Object? saveError;
  Object? deleteError;
  Object? uploadError;

  @override
  InkflyFilesState build() => initial;

  void emit(InkflyFilesState next) {
    state = next;
  }

  @override
  Future<void> selectFilter(InkflyFileFilter filter) async {
    filters.add(filter);
    emit(InkflyFilesState(filter: filter, listing: state.listing, space: state.space, downloads: state.downloads));
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  Future<InkflySaveResult?> downloadAndSave(InkflyFileItem item) async {
    saved.add(item);
    if (progressToPublish case final progress?) {
      emit(
        InkflyFilesState(
          filter: state.filter,
          listing: state.listing,
          space: state.space,
          downloads: {1: (item: item, received: progress.received, total: progress.total)},
        ),
      );
    }
    if (saveGate case final gate?) await gate.future;
    if (saveError case final error?) throw error;
    if (progressToPublish != null) {
      emit(InkflyFilesState(filter: state.filter, listing: state.listing, space: state.space, downloads: const {}));
    }
    return saveResult;
  }

  @override
  Future<void> downloadAndOpen(InkflyFileItem item) async {
    opened.add(item);
    if (saveError case final error?) throw error;
  }

  @override
  Future<void> downloadAndShare(InkflyFileItem item) async {
    shared.add(item);
    if (saveError case final error?) throw error;
  }

  @override
  Future<void> uploadFile(File file, {required InkflyFileNode node, String? name}) async {
    uploads.add((name: name ?? file.uri.pathSegments.last, node: node));
    if (uploadError case final error?) throw error;
  }

  @override
  Future<void> deleteFile(InkflyFileItem item) async {
    deleted.add(item);
    if (deleteError case final error?) throw error;
  }
}

InkflyServerNode inkflyNode(
  String region, {
  bool? online,
  int? latency = 24,
  num? cpu = 12,
  num? mem = 34,
  num? disk = 56,
}) => InkflyServerNode(
  id: region,
  name: '$region node',
  region: region,
  latencyMs: latency,
  online: online,
  cpuPercent: cpu,
  memPercent: mem,
  diskPercent: disk,
);

Map<String, Object?> inkflyTurnJson(
  int seq, {
  String text = '老板原文',
  String status = 'done',
  List<String> route = const ['清澜'],
  List<Map<String, Object?>>? messages,
  bool casual = false,
  bool recalled = false,
  String? error,
}) => {
  'id': 't$seq',
  'seq': seq,
  'text': text,
  'at': 41 + seq,
  'status': status,
  'route': route,
  'messages':
      messages ??
      [
        {'agent': '清澜', 'text': '收到', 'at': 42 + seq, 'sticker': null},
      ],
  'casual': casual,
  'relay': false,
  'manual': true,
  'error': error,
  'recalled': recalled,
};

Map<String, Object?> inkflyGroupJson(
  List<Map<String, Object?>> turns, {
  List<String> members = const ['清澜', '墨羽'],
  List<String> enabled = const ['清澜'],
  bool casual = false,
  int version = 3,
}) => {
  'demo': false,
  'items': turns,
  'members': members,
  'enabled': enabled,
  'relay': false,
  'settings': {
    'version': version,
    'casual': casual,
    'models': {'清澜': 'model-a'},
    'choices': ['model-a'],
    'effort': {'清澜': 'high'},
  },
  'pin': null,
};

InkflyGroupState inkflyGroup(
  List<Map<String, Object?>> turns, {
  List<String> members = const ['清澜', '墨羽'],
  List<String> enabled = const ['清澜'],
  bool casual = false,
  int version = 3,
}) => InkflyGroupState.fromJson(
  inkflyGroupJson(turns, members: members, enabled: enabled, casual: casual, version: version),
);

InkflyMascotSnapshot inkflySnapshot({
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
// ~ Inkfly
