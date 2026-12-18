// Pure mapping from the local pet/Agent signals and the cloud Inkfly group
// state to what the 月夜魔女猫 Live2D stage shows. Both sources feed one
// five-level priority: error > busy > excited > sleepy > idle.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pets/pet_mood.dart' show PetSignals;
import '../pets/pet_signals.dart' show petSignalsProvider, petStateProvider;
import '../pets/pet_state.dart' show PetState, PetStateName;
import 'inkfly_cloud_state.dart';
import 'inkfly_models.dart';

/// Every expression key `window.InkflyCompanion.setExpression` accepts.
const inkflyMascotExpressions = <String>{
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
};

/// Every motion key `window.InkflyCompanion.playMotion` accepts.
const inkflyMascotMotions = <String>{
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
};

enum InkflyMascotMood { error, busy, excited, sleepy, idle }

@immutable
class InkflyMascotSnapshot {
  const InkflyMascotSnapshot({
    required this.mood,
    required this.expression,
    required this.motion,
    required this.statusLabel,
    required this.activeAgents,
    required this.unreadCount,
    required this.latestPreview,
    required this.nodes,
    required this.hasError,
    required this.isBusy,
    required this.isCloudRunning,
    required this.nowHour,
  });

  final InkflyMascotMood mood;
  final String expression;
  final String? motion;
  final String statusLabel;
  final List<String> activeAgents;
  final int unreadCount;
  final String? latestPreview;
  final List<InkflyServerNode> nodes;
  final bool hasError;
  final bool isBusy;
  final bool isCloudRunning;
  final int nowHour;
}

const _cloudErrorStatuses = {'error', 'failed', 'failure', 'offline', 'crashed'};
const _cloudFinishedStatuses = {'done', 'completed', 'finished', 'success'};

InkflyMascotSnapshot deriveInkflyMascotSnapshot({
  required PetState petState,
  required PetSignals petSignals,
  required InkflyCloudState cloud,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final group = cloud.groupState;
  final nodes = List<InkflyServerNode>.unmodifiable(cloud.servers?.nodes ?? const <InkflyServerNode>[]);
  final status = group?.status ?? '';
  final cloudRunning = group?.isBusy == true;
  final statusError = _cloudErrorStatuses.contains(status);
  final nodeOffline = nodes.any((node) => node.online == false);
  final localError = petState.state == PetStateName.error;
  final hasError = nodeOffline || cloud.lastError != null || statusError || localError;

  final localBusy = switch (petState.state) {
    PetStateName.working || PetStateName.thinking || PetStateName.juggling || PetStateName.sweeping => true,
    _ => false,
  };
  final isBusy = cloudRunning || localBusy;

  final localExcited = switch (petState.state) {
    PetStateName.notification || PetStateName.attention || PetStateName.waking => true,
    _ => false,
  };
  final cloudFinished = _cloudFinishedStatuses.contains(status);
  final hasExcitedSignal = cloud.unreadCount > 0 || localExcited || cloudFinished;

  final activeAgents = <String>[];
  void addAgent(String? value) {
    final name = value?.trim() ?? '';
    if (name.isNotEmpty && !activeAgents.contains(name)) activeAgents.add(name);
  }

  for (final member in group?.activeAgents ?? const <InkflyGroupMember>[]) {
    addAgent(member.name);
  }
  for (final run in petSignals.runs) {
    addAgent(run.title ?? run.sessionId);
  }
  final focus = petSignals.focus;
  if (focus != null && focus.running) addAgent(focus.title ?? focus.sessionId);

  final message = group?.latestMessage;
  final previewText = message == null
      ? ''
      : (message.sender.trim().isEmpty ? message.text : '${message.sender}: ${message.text}').trim();
  final latestPreview = previewText.isEmpty ? null : previewText;

  final InkflyMascotMood mood;
  final String expression;
  final String? motion;
  final String statusLabel;
  if (hasError) {
    mood = InkflyMascotMood.error;
    expression = '委屈泪眼';
    motion = 'tsundere';
    statusLabel = nodeOffline
        ? '节点离线'
        : (cloud.lastError != null || statusError)
        ? '云端异常'
        : '本地异常';
  } else if (isBusy) {
    mood = InkflyMascotMood.busy;
    expression = '月夜施法';
    motion = 'magic_cast';
    statusLabel = cloudRunning ? '云端 Agent 运行中' : '本地 Agent 运行中';
  } else if (hasExcitedSignal) {
    mood = InkflyMascotMood.excited;
    expression = '星芒惊喜';
    motion = 'ear_perk';
    statusLabel = cloud.unreadCount > 0
        ? '有新的群消息'
        : localExcited
        ? '任务有新动态'
        : '云端任务已完成';
  } else if (at.hour >= 0 && at.hour < 6) {
    mood = InkflyMascotMood.sleepy;
    expression = '困倦';
    motion = 'sleepy_yawn';
    statusLabel = '月夜打盹中';
  } else {
    mood = InkflyMascotMood.idle;
    expression = '温柔微笑';
    motion = 'fan_flutter';
    statusLabel = '待命中';
  }

  return InkflyMascotSnapshot(
    mood: mood,
    expression: expression,
    motion: motion,
    statusLabel: statusLabel,
    activeAgents: List.unmodifiable(activeAgents),
    unreadCount: cloud.unreadCount,
    latestPreview: latestPreview,
    nodes: nodes,
    hasError: hasError,
    isBusy: isBusy,
    isCloudRunning: cloudRunning,
    nowHour: at.hour,
  );
}

final inkflyMascotProvider = Provider<InkflyMascotSnapshot>((ref) {
  final cloud = ref.watch(inkflyCloudProvider);
  return deriveInkflyMascotSnapshot(
    petState: ref.watch(petStateProvider),
    petSignals: ref.watch(petSignalsProvider),
    cloud: cloud.hasAuthCookie ? cloud : const InkflyCloudState(),
  );
});
// ~ Inkfly
