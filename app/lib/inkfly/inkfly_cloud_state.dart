import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../state/hosts_state.dart';
import '../state/notify_state.dart';
import 'inkfly_auth.dart';
import 'inkfly_cloud_client.dart';
import 'inkfly_files_state.dart';
import 'inkfly_models.dart';

final inkflyCloudProvider = NotifierProvider<InkflyCloudController, InkflyCloudState>(InkflyCloudController.new);

class InkflyCloudState {
  const InkflyCloudState({
    this.groupState,
    this.servers,
    this.isPolling = false,
    this.unreadCount = 0,
    this.lastNotifiedKey,
    this.lastError,
    this.hasAuthCookie = false,
    this.olderTurns = const [],
    this.hasMoreHistory = true,
    this.isLoadingHistory = false,
  });
  final InkflyGroupState? groupState;
  final InkflyServersSnapshot? servers;
  final bool isPolling, hasAuthCookie;
  final int unreadCount;
  final String? lastNotifiedKey;
  final InkflyApiException? lastError;
  final List<InkflyGroupTurn> olderTurns;
  final bool hasMoreHistory, isLoadingHistory;

  List<InkflyGroupTurn> get turns {
    final turns = {
      for (final turn in olderTurns) turn.id: turn,
      for (final turn in groupState?.items ?? []) turn.id: turn,
    }.values.toList()..sort((a, b) => a.seq.compareTo(b.seq));
    return List.unmodifiable(turns);
  }

  InkflyCloudState _copy({
    InkflyGroupState? groupState,
    InkflyServersSnapshot? servers,
    bool? isPolling,
    int? unreadCount,
    String? lastNotifiedKey,
    InkflyApiException? error,
    bool clearError = false,
    bool? hasAuthCookie,
    List<InkflyGroupTurn>? olderTurns,
    bool? hasMoreHistory,
    bool? isLoadingHistory,
  }) => InkflyCloudState(
    groupState: groupState ?? this.groupState,
    servers: servers ?? this.servers,
    isPolling: isPolling ?? this.isPolling,
    unreadCount: unreadCount ?? this.unreadCount,
    lastNotifiedKey: lastNotifiedKey ?? this.lastNotifiedKey,
    lastError: clearError ? null : error ?? lastError,
    hasAuthCookie: hasAuthCookie ?? this.hasAuthCookie,
    olderTurns: olderTurns ?? this.olderTurns,
    hasMoreHistory: hasMoreHistory ?? this.hasMoreHistory,
    isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
  );
}

class InkflyCloudController extends Notifier<InkflyCloudState> {
  InkflyCloudController({http.Client? client, this._notify, this._bridge}) : _http = client;
  final http.Client? _http;
  final Future<void> Function(NotifyPost)? _notify;
  final InkflyCookieBridge? _bridge;
  late InkflyCloudClient _api;
  Timer? _timer;
  Future<void>? _pending;
  Future<void> _accountOperation = Future.value();
  int _generation = 0;
  int _accountGeneration = 0;
  int _failures = 0;

  @override
  InkflyCloudState build() {
    if (_http == null && _bridge == null) {
      _api = ref.read(inkflyCloudClientProvider);
    } else {
      _api = InkflyCloudClient(
        cookieStore: InkflyCookieStore(ref.read(secretStoreProvider)),
        client: _http,
        bridge: _bridge ?? const InkflyCookieBridge(),
      );
      ref.onDispose(_api.close);
    }
    ref.onDispose(() {
      _generation++;
      _accountGeneration++;
      _timer?.cancel();
    });
    return const InkflyCloudState();
  }

  void startPolling() {
    if (!ref.mounted || state.isPolling) return;
    state = state._copy(isPolling: true);
    unawaited(refreshNow());
  }

  void stopPolling() {
    if (!ref.mounted || !state.isPolling) return;
    _timer?.cancel();
    _generation++;
    _pending = null;
    state = state._copy(isPolling: false);
  }

  void markAllRead() => state = state._copy(unreadCount: 0);

  Future<void> refreshNow() => _pending ??= _refresh(_generation);

  Future<void> _refresh(int generation) async {
    _timer?.cancel();
    InkflyApiException? error;
    Future<T?> attempt<T>(Future<T> request) async {
      try {
        return await request;
      } on InkflyApiException catch (e) {
        if (error == null || e.kind == InkflyApiError.unauthorized) error = e;
        return null;
      }
    }

    try {
      final (group, servers) = await (attempt(_api.fetchGroupState()), attempt(_api.fetchServers())).wait;
      if (generation != _generation) return;
      final previous = state;
      final alerts = <(String, String, String)>[];
      final old = previous.groupState;
      final msg = group?.latestMessage;
      String? key;
      if (old != null && group != null) {
        final knownTurn = old.items.where((turn) => turn.id == msg?.turnId).firstOrNull;
        if (msg != null &&
            msg.messageKey != old.latestMessage?.messageKey &&
            msg.messageKey != previous.lastNotifiedKey &&
            knownTurn?.messages.any((message) => message.messageKey == msg.messageKey) != true) {
          key = msg.messageKey;
          alerts.add((msg.messageKey, msg.agent, msg.text));
        }
        final lastActive = old.activeTurn;
        if (lastActive != null && group.items.any((turn) => turn.id == lastActive.id && turn.status == 'done')) {
          alerts.add(('done', 'Inkfly 工作群', '任务已完成'));
        }
      }
      if (servers != null && previous.servers != null) {
        final online = {
          for (final n in previous.servers!.nodes)
            if (n.online == true) n.id,
        };
        for (final n in servers.nodes) {
          if (n.online == false && online.remove(n.id)) alerts.add(('offline:${n.id}', 'Inkfly 节点', '${n.name} 已离线'));
        }
      }
      final firstSeq = group?.items.firstOrNull?.seq;
      final olderTurns = firstSeq == null
          ? null
          : List<InkflyGroupTurn>.unmodifiable(previous.turns.takeWhile((turn) => turn.seq < firstSeq));
      _failures = error == null ? 0 : (_failures + 1).clamp(1, 3);
      state = previous._copy(
        groupState: group,
        servers: servers,
        hasAuthCookie: _api.hasAuthCookie,
        error: error,
        clearError: error == null,
        unreadCount: previous.unreadCount + alerts.length,
        lastNotifiedKey: key,
        olderTurns: olderTurns,
      );
      for (final (id, title, text) in alerts) {
        if (generation != _generation) return;
        final show = _notify ?? ref.read(notifyChannelProvider).show;
        await show(
          NotifyPost(
            group: notifyGroup(HostRef.local, 'inkfly'),
            key: id,
            attention: false,
            title: title,
            text: text,
            publicText: 'Inkfly 有新动态',
            sessionId: 'inkfly',
            host: HostRef.local,
            kind: 'inkfly',
          ),
        );
      }
    } finally {
      if (generation == _generation) {
        _pending = null;
        if (state.isPolling) {
          final seconds = _failures > 0
              ? 8 << _failures
              : state.groupState?.isBusy == true
              ? 3
              : 8;
          _timer = Timer(Duration(seconds: seconds), refreshNow);
        }
      }
    }
  }

  Future<void> loadOlderTurns() async {
    final first = state.turns.firstOrNull;
    if (first == null || state.isLoadingHistory || !state.hasMoreHistory) return;
    final account = _accountGeneration;
    state = state._copy(isLoadingHistory: true);
    try {
      final older = (await _api.fetchGroupBefore(first.seq)).where((turn) => turn.seq < first.seq).toList();
      if (account != _accountGeneration) return;
      state = state._copy(
        olderTurns: List.unmodifiable([...older, ...state.olderTurns]),
        hasMoreHistory: older.isNotEmpty,
        clearError: true,
      );
    } on InkflyApiException catch (e) {
      if (account == _accountGeneration) state = state._copy(error: e);
      rethrow;
    } finally {
      if (account == _accountGeneration) state = state._copy(isLoadingHistory: false);
    }
  }

  Future<void> startTurn(String text, {int? settingsVersion, List<String>? route, bool? manual}) =>
      _runAction(() => _api.startGroupTurn(text, settingsVersion: settingsVersion, route: route, manual: manual));

  Future<void> stopTurn(String turnId) => _runAction(() => _api.stopGroupTurn(turnId));
  Future<void> continueTurn(String turnId) => _runAction(() => _api.continueGroupTurn(turnId));
  Future<void> setCasual({required int settingsVersion, required bool casual}) =>
      _runAction(() => _api.setGroupCasual(settingsVersion: settingsVersion, casual: casual));

  Future<void> sendAction({required String action, String? text, String? target}) async {
    switch (action) {
      case 'start':
        await startTurn(text!, settingsVersion: state.groupState?.settings?.version);
      case 'stop':
        final id = target ?? state.groupState?.activeTurn?.id;
        if (id != null) await stopTurn(id);
      case 'continue':
        final group = state.groupState;
        final id = target ?? group?.activeTurn?.id ?? group?.items.lastOrNull?.id;
        if (id != null) await continueTurn(id);
      default:
        throw ArgumentError.value(action, 'action');
    }
  }

  Future<void> _runAction(Future<void> Function() action) async {
    final account = _accountGeneration;
    try {
      await action();
      if (account != _accountGeneration) return;
      await _pending;
      if (account == _accountGeneration) await refreshNow();
    } on InkflyApiException catch (e) {
      if (account == _accountGeneration) state = state._copy(error: e);
      rethrow;
    }
  }

  Future<void> loginAdmin(String password) => _changeAccount(() async {
    await _api.loginAdmin(password);
    await _resetAccount(refresh: true);
  });

  Future<bool> verifyAdmin() => _changeAccount(() async {
    final verified = await _api.verifyAdmin();
    if (!verified) {
      await _api.setAdminCookie(null);
      await _resetAccount();
    }
    return verified;
  });

  Future<void> logoutAdmin() => _changeAccount(() async {
    try {
      await _api.logoutAdmin();
    } finally {
      await _resetAccount();
    }
  });

  Future<void> updateAdminCookie(String? value) => _changeAccount(() async {
    await _api.setAdminCookie(value);
    await _resetAccount();
  });

  Future<T> _changeAccount<T>(Future<T> Function() operation) {
    final next = _accountOperation.then((_) => operation());
    _accountOperation = next.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return next;
  }

  Future<void> _resetAccount({bool refresh = false}) async {
    if (!ref.mounted) return;
    _generation++;
    _accountGeneration++;
    _timer?.cancel();
    _pending = null;
    _failures = 0;
    ref.invalidate(inkflyFilesProvider);
    state = InkflyCloudState(isPolling: state.isPolling, hasAuthCookie: _api.hasAuthCookie);
    if (refresh || state.isPolling) await refreshNow();
  }
}
// ~ Inkfly
