import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../state/hosts_state.dart';
import '../state/notify_state.dart';
import 'inkfly_auth.dart';
import 'inkfly_cloud_client.dart';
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
  });
  final InkflyGroupState? groupState;
  final InkflyServersSnapshot? servers;
  final bool isPolling, hasAuthCookie;
  final int unreadCount;
  final String? lastNotifiedKey;
  final InkflyApiException? lastError;

  InkflyCloudState _copy({
    InkflyGroupState? groupState,
    InkflyServersSnapshot? servers,
    bool? isPolling,
    int? unreadCount,
    String? lastNotifiedKey,
    InkflyApiException? error,
    bool clearError = false,
    bool? hasAuthCookie,
  }) => InkflyCloudState(
    groupState: groupState ?? this.groupState,
    servers: servers ?? this.servers,
    isPolling: isPolling ?? this.isPolling,
    unreadCount: unreadCount ?? this.unreadCount,
    lastNotifiedKey: lastNotifiedKey ?? this.lastNotifiedKey,
    lastError: clearError ? null : error ?? lastError,
    hasAuthCookie: hasAuthCookie ?? this.hasAuthCookie,
  );
}

class InkflyCloudController extends Notifier<InkflyCloudState> {
  InkflyCloudController({http.Client? client, this._notify, this._bridge = const InkflyCookieBridge()})
    : _http = client;
  final http.Client? _http;
  final Future<void> Function(NotifyPost)? _notify;
  final InkflyCookieBridge _bridge;
  late InkflyCloudClient _api;
  Timer? _timer;
  Future<void>? _pending;
  int _generation = 0;
  int _failures = 0;

  @override
  InkflyCloudState build() {
    _api = InkflyCloudClient(cookieStore: InkflyCookieStore(ref.read(secretStoreProvider)), client: _http);
    ref.onDispose(() {
      _generation++;
      _timer?.cancel();
      _api.close();
    });
    return const InkflyCloudState();
  }

  void startPolling() {
    if (state.isPolling) return;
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
        if (msg != null &&
            !msg.isSelf &&
            msg.messageKey != old.latestMessage?.messageKey &&
            msg.messageKey != previous.lastNotifiedKey) {
          key = msg.messageKey;
          alerts.add((msg.messageKey, msg.sender, msg.text));
        }
        if (old.isRunning && const {'idle', 'done', 'completed', 'finished', 'success'}.contains(group.status)) {
          alerts.add(('done', 'Inkfly 工作组', '任务已完成'));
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
      _failures = error == null ? 0 : (_failures + 1).clamp(1, 3);
      state = previous._copy(
        groupState: group,
        servers: servers,
        hasAuthCookie: _api.hasAuthCookie,
        error: error,
        clearError: error == null,
        unreadCount: previous.unreadCount + alerts.length,
        lastNotifiedKey: key,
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

  Future<void> sendAction({required String action, String? text, String? target}) async {
    final generation = _generation;
    try {
      await _api.postGroupAction(action: action, text: text, target: target);
      await _pending;
      if (generation == _generation) await refreshNow();
    } on InkflyApiException catch (e) {
      if (generation == _generation) state = state._copy(error: e);
      rethrow;
    }
  }

  Future<void> updateAdminCookie(String? value) async {
    await _api.cookieStore.write(value);
    if (!ref.mounted) return;
    final generation = ++_generation;
    _timer?.cancel();
    _pending = null;
    _failures = 0;
    final cookie = value?.trim() ?? '';
    state = InkflyCloudState(isPolling: state.isPolling, hasAuthCookie: cookie.isNotEmpty);
    await _bridge.inject(cookie);
    if (generation == _generation && state.isPolling) await refreshNow();
  }
}
// ~ Inkfly
