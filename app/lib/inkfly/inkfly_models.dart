String _string(Object? value) => value?.toString() ?? '';

class InkflyGroupMember {
  const InkflyGroupMember({required this.id, required this.name});
  final String id, name;
}

List<InkflyGroupMember> _members(Iterable<dynamic> names) =>
    List.unmodifiable(names.cast<String>().map((name) => InkflyGroupMember(id: name, name: name)));

class InkflyGroupMessage {
  const InkflyGroupMessage({
    required this.turnId,
    required this.msgCount,
    required String sender,
    required this.text,
    required this._at,
    this.isSelf = false,
    this.sticker,
  }) : agent = sender;

  final String turnId, agent, text;
  final Object _at;
  final int msgCount;
  final bool isSelf;
  final String? sticker;

  String get sender => agent;
  bool get hasContent => text.trim().isNotEmpty || (sticker?.isNotEmpty ?? false);
  num get at => _at is num ? _at : num.parse(_at as String);
  String get messageKey => '$turnId:$msgCount:$at';

  factory InkflyGroupMessage.fromJson(Map<String, dynamic> json, {required String turnId, required int count}) =>
      InkflyGroupMessage(
        turnId: turnId,
        msgCount: count,
        sender: json['agent'] as String,
        text: json['text'] as String,
        at: json['at'] as num,
        isSelf: json['isSelf'] == true,
        sticker: switch (json['sticker']) {
          final Map<String, dynamic> sticker => sticker['name'] as String?,
          final String name => name,
          _ => null,
        },
      );
}

class InkflyGroupTurn {
  const InkflyGroupTurn({
    required this.id,
    required this.seq,
    required this.text,
    required this.at,
    required this.status,
    required this.route,
    required this.messages,
    required this.casual,
    required this.relay,
    required this.manual,
    required this.error,
    required this.recalled,
  });

  final String id, text, status;
  final int seq;
  final num at;
  final List<String> route;
  final List<InkflyGroupMessage> messages;
  final bool casual, relay, manual, recalled;
  final String? error;

  bool get isActive => const {'running', 'waiting', 'stopping'}.contains(status);

  factory InkflyGroupTurn.fromJson(Map<String, dynamic> json) {
    final id = _string(json['id']);
    final messages = (json['messages'] as List).cast<Map<String, dynamic>>();
    return InkflyGroupTurn(
      id: id,
      seq: (json['seq'] as num).toInt(),
      text: json['text'] as String,
      at: json['at'] as num,
      status: json['status'] as String,
      route: List.unmodifiable((json['route'] as List).cast<String>()),
      messages: List.unmodifiable([
        for (final (index, message) in messages.indexed)
          InkflyGroupMessage.fromJson(message, turnId: id, count: index + 1),
      ]),
      casual: json['casual'] as bool? ?? false,
      relay: json['relay'] as bool? ?? false,
      manual: json['manual'] as bool? ?? false,
      error: json['error'] as String?,
      recalled: json['recalled'] as bool? ?? false,
    );
  }
}

class InkflyGroupSettings {
  const InkflyGroupSettings({
    required this.version,
    required this.casual,
    required this.models,
    required this.choices,
    required this.effort,
  });

  final int version;
  final bool casual;
  final Object? models, choices, effort;

  factory InkflyGroupSettings.fromJson(Map<String, dynamic> json) => InkflyGroupSettings(
    version: (json['version'] as num).toInt(),
    casual: json['casual'] as bool,
    models: json['models'],
    choices: json['choices'],
    effort: json['effort'],
  );
}

class InkflyGroupPin {
  const InkflyGroupPin({required this.id, required this.index, required this.agent, required this.text});
  final String id, agent, text;
  final int index;

  factory InkflyGroupPin.fromJson(Map<String, dynamic> json) => InkflyGroupPin(
    id: _string(json['id']),
    index: (json['index'] as num).toInt(),
    agent: json['agent'] as String,
    text: json['text'] as String,
  );
}

class InkflyGroupState {
  const InkflyGroupState({
    required this.enabled,
    this._status,
    this._activeAgents,
    this._latestMessage,
    this.updatedAt = '',
    this.demo = false,
    this.items = const [],
    this.members = const [],
    this.relay = false,
    this.settings,
    this.pin,
  });

  final bool demo, relay;
  final List<InkflyGroupTurn> items;
  final List<InkflyGroupMember> members, enabled;
  final InkflyGroupSettings? settings;
  final InkflyGroupPin? pin;
  final String updatedAt;
  final String? _status;
  final List<InkflyGroupMember>? _activeAgents;
  final InkflyGroupMessage? _latestMessage;

  InkflyGroupTurn? get activeTurn => items.reversed.where((turn) => turn.isActive).firstOrNull;
  bool get isRunning => status == 'running';
  bool get isBusy => activeTurn != null || (items.isEmpty && (isRunning || activeAgents.isNotEmpty));
  String get status => _status ?? activeTurn?.status ?? items.lastOrNull?.status ?? 'idle';
  List<InkflyGroupMember> get activeAgents => _activeAgents ?? _members(activeTurn?.route ?? const []);
  InkflyGroupMessage? get latestMessage =>
      _latestMessage ??
      items.reversed.where((turn) => !turn.recalled && turn.messages.isNotEmpty).firstOrNull?.messages.last;

  factory InkflyGroupState.fromJson(Map<String, dynamic> json) => InkflyGroupState(
    demo: json['demo'] as bool,
    items: List.unmodifiable(
      (json['items'] as List).cast<Map<String, dynamic>>().map(InkflyGroupTurn.fromJson).toList()
        ..sort((a, b) => a.seq.compareTo(b.seq)),
    ),
    members: _members(switch (json['members']) {
      final Map<String, dynamic> members => members.keys,
      final List names => names,
      _ => throw const FormatException('Invalid group members'),
    }),
    enabled: _members(json['enabled'] as List),
    relay: json['relay'] as bool,
    settings: InkflyGroupSettings.fromJson(json['settings'] as Map<String, dynamic>),
    pin: switch (json['pin']) {
      null => null,
      final Map<String, dynamic> pin => InkflyGroupPin.fromJson(pin),
      _ => throw const FormatException('Invalid workgroup pin'),
    },
  );
}

class InkflyServerNode {
  const InkflyServerNode({
    required this.id,
    required this.name,
    required this.region,
    required this.latencyMs,
    bool? online,
    String? status,
    this._lastHeartbeat,
    this._detail,
    this.provider = '',
    this.specs = '',
    this.purpose = '',
    this.host = '',
    this.port,
    this.probeType = '',
    this.url = '',
    this.lastCheckedAt = '',
    this.cpuPercent,
    this.memPercent,
    this.memUsedMb,
    this.memTotalMb,
    this.diskPercent,
    this.diskUsedGb,
    this.diskTotalGb,
    this.uptimeSec,
    this.agentSeenAt = '',
    this.isDemo = false,
  }) : status = status ?? (online == null ? 'unconfigured' : (online ? 'online' : 'offline'));

  final String id, name, provider, region, specs, purpose, host, probeType, url, status, lastCheckedAt, agentSeenAt;
  final int? port, latencyMs, uptimeSec;
  final num? cpuPercent, memPercent, memUsedMb, memTotalMb, diskPercent, diskUsedGb, diskTotalGb;
  final bool isDemo;
  final String? _lastHeartbeat, _detail;

  bool? get online => switch (status) {
    'online' => true,
    'offline' => false,
    _ => null,
  };
  String get lastHeartbeat => _lastHeartbeat ?? (agentSeenAt.isEmpty ? lastCheckedAt : agentSeenAt);
  String get detail => _detail ?? purpose;

  factory InkflyServerNode.fromJson(Map<String, dynamic> json) => InkflyServerNode(
    id: _string(json['id']),
    name: _string(json['name']),
    provider: _string(json['provider']),
    region: _string(json['region']),
    specs: _string(json['specs']),
    purpose: _string(json['purpose']),
    host: _string(json['host']),
    port: (json['port'] as num?)?.toInt(),
    probeType: _string(json['probe_type']),
    url: _string(json['url']),
    status: json['status'] as String,
    latencyMs: (json['latency_ms'] as num?)?.toInt(),
    lastCheckedAt: _string(json['last_checked_at']),
    cpuPercent: json['cpu_percent'] as num?,
    memPercent: json['mem_percent'] as num?,
    memUsedMb: json['mem_used_mb'] as num?,
    memTotalMb: json['mem_total_mb'] as num?,
    diskPercent: json['disk_percent'] as num?,
    diskUsedGb: json['disk_used_gb'] as num?,
    diskTotalGb: json['disk_total_gb'] as num?,
    uptimeSec: (json['uptime_sec'] as num?)?.toInt(),
    agentSeenAt: _string(json['agent_seen_at']),
    isDemo: json['is_demo'] as bool? ?? false,
  );
}

class InkflyServersSnapshot {
  const InkflyServersSnapshot({required this.nodes, this.updatedAt = ''});
  final List<InkflyServerNode> nodes;
  final String updatedAt;

  factory InkflyServersSnapshot.fromJson(Map<String, dynamic> json) => InkflyServersSnapshot(
    nodes: List.unmodifiable((json['servers'] as List).cast<Map<String, dynamic>>().map(InkflyServerNode.fromJson)),
  );
}
// ~ Inkfly
