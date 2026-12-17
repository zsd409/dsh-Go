typedef _Json = Map<String, dynamic>;

_Json _map(Object? value) => value is _Json ? value : {};
List<Object?> _list(Object? value) => value is List<Object?> ? value : const [];
String _str(Object? value) => value is String || value is num ? value.toString() : '';
int? _int(Object? value) => value is num && value.isFinite ? value.toInt() : int.tryParse(_str(value));
bool? _flag(Object? value) => switch ('$value'.toLowerCase()) {
  'true' || '1' || 'online' || 'up' || 'enabled' => true,
  'false' || '0' || 'offline' || 'down' || 'disabled' => false,
  _ => null,
};

class InkflyGroupMember {
  const InkflyGroupMember({required this.id, required this.name});
  final String id;
  final String name;

  factory InkflyGroupMember.fromJson(Object? value) {
    final m = _map(value);
    final id = _str(m['id'] ?? m['agentId'] ?? m['key'] ?? m['name'] ?? value);
    final name = _str(m['name'] ?? m['displayName'] ?? m['label']);
    return InkflyGroupMember(id: id, name: name.isEmpty ? id : name);
  }
}

List<InkflyGroupMember> _members(Object? value) {
  final Iterable<Object?> entries = value is _Json ? value.keys.where((k) => _flag(value[k]) == true) : _list(value);
  return List.unmodifiable(entries.map(InkflyGroupMember.fromJson).where((m) => m.id.isNotEmpty));
}

class InkflyGroupMessage {
  const InkflyGroupMessage({
    required this.turnId,
    required this.msgCount,
    required this.sender,
    required this.text,
    required this.at,
    required this.isSelf,
  });
  final String turnId, sender, text, at;
  final int msgCount;
  final bool isSelf;
  String get messageKey => '$turnId:$msgCount:$at';

  factory InkflyGroupMessage.fromJson(Map<String, dynamic> m, {String turnId = '', int count = 0}) {
    final sender = InkflyGroupMember.fromJson(m['sender'] ?? m['from'] ?? m['author'] ?? m['agent'] ?? m['role']);
    return InkflyGroupMessage(
      turnId: _str(m['turnId'] ?? m['turn_id'] ?? turnId),
      msgCount: _int(m['msgCount'] ?? m['msg_count']) ?? count,
      sender: sender.name,
      text: _str(m['text'] ?? m['content'] ?? m['message']),
      at: _str(m['at'] ?? m['timestamp'] ?? m['createdAt'] ?? m['time']),
      isSelf:
          _flag(m['isSelf'] ?? m['is_self'] ?? m['self'] ?? m['mine']) ??
          (m['role'] == 'user' || const {'user', 'me', 'self', '我'}.contains(sender.id.toLowerCase())),
    );
  }
}

class InkflyGroupState {
  const InkflyGroupState({
    required this.enabled,
    required this.status,
    required this.activeAgents,
    required this.latestMessage,
    required this.updatedAt,
  });
  final List<InkflyGroupMember> enabled, activeAgents;
  final String status, updatedAt;
  final InkflyGroupMessage? latestMessage;
  bool get isRunning => const {'running', 'busy', 'active', 'processing', 'in_progress'}.contains(status);
  bool get isBusy => isRunning || activeAgents.isNotEmpty;

  factory InkflyGroupState.fromJson(Map<String, dynamic> json) {
    final g = _map(json['data'] ?? json['state'] ?? json);
    final turn = _map(_list(g['items'] ?? g['turns']).lastOrNull);
    final messages = _list(turn['messages'] ?? g['messages']);
    final last = _map(g['latestMessage'] ?? g['latest_message'] ?? messages.lastOrNull);
    final status = _str(g['status'] ?? turn['status']).trim().toLowerCase();
    return InkflyGroupState(
      enabled: _members(g['enabled'] ?? g['members']),
      status: status.isEmpty ? 'unknown' : status,
      activeAgents: _members(g['activeAgents'] ?? g['active_agents'] ?? turn['activeAgents']),
      latestMessage: last.isEmpty
          ? null
          : InkflyGroupMessage.fromJson(
              last,
              turnId: _str(turn['turnId'] ?? turn['turn_id'] ?? turn['id'] ?? g['turnId']),
              count: _int(turn['msgCount'] ?? g['msgCount']) ?? messages.length,
            ),
      updatedAt: _str(g['updatedAt'] ?? g['updated_at'] ?? turn['updatedAt']),
    );
  }
}

class InkflyServerNode {
  const InkflyServerNode({
    required this.id,
    required this.name,
    required this.region,
    required this.online,
    required this.latencyMs,
    required this.lastHeartbeat,
    required this.detail,
  });
  final String id, name, region, lastHeartbeat, detail;
  final bool? online;
  final int? latencyMs;

  factory InkflyServerNode.fromJson(Map<String, dynamic> m) {
    final id = _str(m['id'] ?? m['key'] ?? m['region'] ?? m['name']);
    return InkflyServerNode(
      id: id,
      name: _str(m['name'] ?? m['label'] ?? id),
      region: _str(m['region'] ?? m['location'] ?? id).toUpperCase(),
      online: _flag(m['online'] ?? m['isOnline'] ?? m['status']),
      latencyMs: _int(m['latencyMs'] ?? m['latency_ms'] ?? m['latency'] ?? m['ping']),
      lastHeartbeat: _str(m['lastHeartbeat'] ?? m['last_heartbeat'] ?? m['lastSeen'] ?? m['heartbeat']),
      detail: _str(m['detail'] ?? m['message'] ?? m['description']),
    );
  }
}

class InkflyServersSnapshot {
  const InkflyServersSnapshot({required this.nodes, required this.updatedAt});
  final List<InkflyServerNode> nodes;
  final String updatedAt;

  factory InkflyServersSnapshot.fromJson(Object? json) {
    final data = _map(json)['data'] ?? json;
    final m = _map(data);
    final rows = m['servers'] ?? m['nodes'] ?? m['items'] ?? data;
    final nodes = rows is _Json
        ? [
            for (final e in rows.entries)
              if (e.value is Map) InkflyServerNode.fromJson({'id': e.key, ..._map(e.value)}),
          ]
        : _list(rows).whereType<_Json>().map(InkflyServerNode.fromJson);
    return InkflyServersSnapshot(
      nodes: List.unmodifiable(nodes.where((n) => n.id.isNotEmpty)),
      updatedAt: _str(m['updatedAt'] ?? m['updated_at'] ?? _map(json)['updatedAt']),
    );
  }
}
// ~ Inkfly
