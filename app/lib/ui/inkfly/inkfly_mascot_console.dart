import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_mascot_state.dart';
import '../../inkfly/inkfly_models.dart';
import '../common/pressable.dart';
import '../shell/page_frame.dart' show GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/glass.dart';
import '../theme/surfaces.dart';
import 'inkfly_live2d_stage.dart';
import 'inkfly_tokens.dart';

const _thinBorderRadius = 12.0;

const _nodeRegions = <String>['HK', 'JD', 'JP'];

const _quickActions = <({String key, String label})>[
  (key: 'inkfly-quick-workgroup', label: '@工作组'),
  (key: 'inkfly-quick-relay', label: '@接力'),
  (key: 'inkfly-quick-qinglan', label: '@顾清澜'),
];

/// The SSO cookie sheet, backed by the existing [InkflyCloudController]
/// admin-cookie entry (secure storage + WebView cookie bridge).
Future<void> showInkflyAuthSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => const _InkflyAuthSheet(),
);

/// The moonlit witch cat console: the Live2D stage with frosted status,
/// message and remote-control chrome above it.
class InkflyMascotConsole extends ConsumerStatefulWidget {
  const InkflyMascotConsole({super.key, this.onOpenWorkGroup, this.stageController});

  /// Switches the enclosing hub to the work-group tab.
  final VoidCallback? onOpenWorkGroup;

  /// Injectable for widget tests; otherwise the console owns its controller.
  final InkflyLive2DController? stageController;

  @override
  ConsumerState<InkflyMascotConsole> createState() => _InkflyMascotConsoleState();
}

class _InkflyMascotConsoleState extends ConsumerState<InkflyMascotConsole> {
  late final InkflyLive2DController _controller = widget.stageController ?? InkflyLive2DController();
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toggleStudio() {
    _controller.toggleStudioUi();
    if (mounted) setState(() {});
  }

  void _openAuthSheet() {
    unawaited(showInkflyAuthSheet(context));
  }

  void _openGroupAndRead() {
    widget.onOpenWorkGroup?.call();
    ref.read(inkflyCloudProvider.notifier).markAllRead();
  }

  Future<void> _send({String? quick, bool stop = false}) async {
    final draft = _input.text;
    final text = stop ? null : quick ?? draft.trim();
    if (_sending || text == '') return;
    setState(() => _sending = true);
    try {
      await ref.read(inkflyCloudProvider.notifier).sendAction(action: stop ? 'stop' : 'start', text: text);
      if (mounted && !stop && quick == null && _input.text == draft) _input.clear();
    } on Object {
      if (!mounted) return;
      final message = stop
          ? const InkflyStrings(zh: '停止失败', en: 'Stop failed')
          : const InkflyStrings(zh: '发送失败', en: 'Send failed');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message.of(context))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final snapshot = ref.watch(inkflyMascotProvider);
    final showBubble = snapshot.unreadCount > 0;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: InkflyLive2DStage(controller: _controller)),
        Positioned(
          top: 10,
          left: 12,
          right: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StatusCapsule(
                snapshot: snapshot,
                colors: colors,
                studioVisible: _controller.studioVisible,
                onToggleStudio: _toggleStudio,
                onResetView: _controller.resetView,
                onAuth: _openAuthSheet,
              ),
              if (showBubble)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 26),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _MessageBubble(snapshot: snapshot, colors: colors, onTap: _openGroupAndRead),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: _RemoteBar(
            colors: colors,
            isCloudRunning: snapshot.isCloudRunning,
            controller: _input,
            onQuick: _sending ? null : (label) => unawaited(_send(quick: label)),
            onStop: _sending ? null : () => unawaited(_send(stop: true)),
            onSubmit: _sending ? null : () => unawaited(_send()),
          ),
        ),
      ],
    );
  }
}

class _StatusCapsule extends StatelessWidget {
  const _StatusCapsule({
    required this.snapshot,
    required this.colors,
    required this.studioVisible,
    required this.onToggleStudio,
    required this.onResetView,
    required this.onAuth,
  });

  final InkflyMascotSnapshot snapshot;
  final InkflyColors colors;
  final bool studioVisible;
  final VoidCallback onToggleStudio;
  final VoidCallback onResetView;
  final VoidCallback onAuth;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.labelSmall?.copyWith(color: colors.textMuted);
    final moodColor = switch (snapshot.mood) {
      InkflyMascotMood.error => colors.danger,
      InkflyMascotMood.busy => colors.warning,
      InkflyMascotMood.excited => colors.accent,
      InkflyMascotMood.sleepy => colors.sage,
      InkflyMascotMood.idle => colors.accentHover,
    };
    return GlassSurface(
      key: const ValueKey('inkfly-status-capsule'),
      tier: GlassTier.chrome,
      style: _glassStyle(colors),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: moodColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        snapshot.statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelLarge?.copyWith(color: colors.text, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (snapshot.unreadCount > 0)
                      Container(
                        key: const ValueKey('inkfly-unread-badge'),
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: colors.danger, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          snapshot.unreadCount > 99 ? '99+' : '${snapshot.unreadCount}',
                          style: textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
                if (snapshot.activeAgents.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 15),
                    child: Text(
                      snapshot.activeAgents.join(' · '),
                      key: const ValueKey('inkfly-active-agents'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted?.copyWith(color: colors.text),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 7, left: 15),
                  child: Row(
                    children: [
                      for (final region in _nodeRegions)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _NodeIndicator(region: region, node: _nodeFor(snapshot.nodes, region), colors: colors),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassIconButton(
                key: const ValueKey('inkfly-studio-toggle'),
                icon: AppIcons.configure,
                tooltip: InkflyStrings(
                  zh: studioVisible ? '收起工作台' : '换装/调参工作台',
                  en: studioVisible ? 'Hide studio' : 'Studio & tuning',
                ).of(context),
                onPressed: onToggleStudio,
                grouped: false,
                tier: GlassTier.pill,
                size: 34,
                iconSize: 17,
              ),
              const SizedBox(width: 4),
              GlassIconButton(
                key: const ValueKey('inkfly-reset-view'),
                icon: AppIcons.restart,
                tooltip: const InkflyStrings(zh: '重置视角', en: 'Reset view').of(context),
                onPressed: onResetView,
                grouped: false,
                tier: GlassTier.pill,
                size: 34,
                iconSize: 17,
              ),
              const SizedBox(width: 4),
              GlassIconButton(
                key: const ValueKey('inkfly-auth-cookie'),
                icon: AppIcons.apiKey,
                tooltip: const InkflyStrings(zh: 'SSO Cookie 鉴权', en: 'SSO cookie auth').of(context),
                onPressed: onAuth,
                grouped: false,
                tier: GlassTier.pill,
                size: 34,
                iconSize: 17,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

InkflyServerNode? _nodeFor(List<InkflyServerNode> nodes, String region) {
  for (final node in nodes) {
    if (node.region.toUpperCase() == region || node.id.toUpperCase() == region) return node;
  }
  return null;
}

class _NodeIndicator extends StatelessWidget {
  const _NodeIndicator({required this.region, required this.node, required this.colors});

  final String region;
  final InkflyServerNode? node;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final online = node?.online;
    final color = online == true
        ? colors.accent
        : online == false
        ? colors.danger
        : colors.textMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          region,
          key: ValueKey('inkfly-node-$region'),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.textMuted),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.snapshot, required this.colors, required this.onTap});

  final InkflyMascotSnapshot snapshot;
  final InkflyColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final preview = snapshot.latestPreview ?? const InkflyStrings(zh: '云端有新动态', en: 'New cloud activity').of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: GlassSurface(
        key: const ValueKey('inkfly-message-bubble'),
        tier: GlassTier.chrome,
        style: _glassStyle(colors),
        borderRadius: const BorderRadius.all(Radius.circular(_thinBorderRadius)),
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.notifications, size: 17, color: colors.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    const InkflyStrings(zh: '工作群新消息', en: 'New group message').of(context),
                    style: textTheme.labelSmall?.copyWith(color: colors.textMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(color: colors.text),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(AppIcons.disclosure, size: 14, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _RemoteBar extends StatelessWidget {
  const _RemoteBar({
    required this.colors,
    required this.isCloudRunning,
    required this.controller,
    required this.onQuick,
    required this.onStop,
    required this.onSubmit,
  });

  final InkflyColors colors;
  final bool isCloudRunning;
  final TextEditingController controller;
  final ValueChanged<String>? onQuick;
  final VoidCallback? onStop;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassSurface(
      key: const ValueKey('inkfly-remote-bar'),
      tier: GlassTier.chrome,
      style: _glassStyle(colors),
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final action in _quickActions) ...[
                        _QuickPill(
                          key: ValueKey(action.key),
                          label: action.label,
                          colors: colors,
                          onTap: onQuick == null ? null : () => onQuick!(action.label),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              if (isCloudRunning) ...[
                const SizedBox(width: 6),
                Pressable(
                  key: const ValueKey('inkfly-stop-action'),
                  onTap: onStop,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(color: colors.danger, borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(AppIcons.stopGenerating, size: 13, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          const InkflyStrings(zh: '停止', en: 'Stop').of(context),
                          style: textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('inkfly-remote-input'),
                  controller: controller,
                  minLines: 1,
                  maxLines: 2,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSubmit?.call(),
                  style: textTheme.bodySmall?.copyWith(color: colors.text),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: colors.bgElev.withValues(alpha: 0.72),
                    hintText: const InkflyStrings(zh: '给工作组发消息…', en: 'Message the group…').of(context),
                    hintStyle: textTheme.bodySmall?.copyWith(color: colors.textMuted),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(_thinBorderRadius),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(_thinBorderRadius),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(_thinBorderRadius),
                      borderSide: BorderSide(color: colors.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Pressable(
                key: const ValueKey('inkfly-remote-send'),
                onTap: onSubmit,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: onSubmit == null ? colors.textMuted : colors.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(AppIcons.send, size: 18, color: colors.bg),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({super.key, required this.label, required this.colors, required this.onTap});

  final String label;
  final InkflyColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: ShapeDecoration(
          color: colors.accentSoft,
          shape: StadiumBorder(side: BorderSide(color: colors.accent.withValues(alpha: 0.26))),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.accent, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

GlassStyle _glassStyle(InkflyColors colors) => GlassStyle(
  fill: colors.bgElev.withValues(alpha: 0.78),
  fallbackFill: colors.bgElev.withValues(alpha: 0.96),
  hairline: colors.borderStrong.withValues(alpha: 0.50),
  hairlineWidth: 1.0,
  rim: colors.sage.withValues(alpha: 0.16),
  blurSigma: 18,
  saturation: 1.2,
  shadows: [BoxShadow(color: colors.text.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 8))],
);

class _InkflyAuthSheet extends ConsumerStatefulWidget {
  const _InkflyAuthSheet();

  @override
  ConsumerState<_InkflyAuthSheet> createState() => _InkflyAuthSheetState();
}

class _InkflyAuthSheetState extends ConsumerState<_InkflyAuthSheet> {
  final _controller = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit({bool clear = false}) async {
    if (_saving) return;
    final value = clear ? null : _controller.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).updateAdminCookie(value);
      if (!mounted) return;
      final message = value == null || value.isEmpty
          ? const InkflyStrings(zh: '已清除 SSO Cookie', en: 'SSO cookie cleared').of(context)
          : const InkflyStrings(zh: '已保存 SSO Cookie', en: 'SSO cookie saved').of(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } on FormatException {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = const InkflyStrings(zh: 'Cookie 含非法字符', en: 'Invalid cookie characters').of(context);
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = const InkflyStrings(zh: '保存失败', en: 'Save failed').of(context);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: GlassSurface(
        tier: GlassTier.sheet,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              const InkflyStrings(zh: 'Inkfly SSO Cookie 鉴权', en: 'Inkfly SSO cookie auth').of(context),
              style: textTheme.titleMedium?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              const InkflyStrings(
                zh: 'Cookie 仅保存在本机安全存储，并注入 WebView 的 inkfly.icu 域；留空保存即清除。',
                en: 'Stored in this device’s secure storage and injected for inkfly.icu; save empty to clear.',
              ).of(context),
              style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('inkfly-auth-field'),
              controller: _controller,
              obscureText: true,
              enableIMEPersonalizedLearning: false,
              autocorrect: false,
              enableSuggestions: false,
              style: textTheme.bodyMedium?.copyWith(color: colors.text),
              decoration: InputDecoration(
                labelText: const InkflyStrings(zh: 'inkfly_admin Cookie', en: 'inkfly_admin cookie').of(context),
                filled: true,
                fillColor: colors.bgSoft,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(_thinBorderRadius),
                  borderSide: BorderSide(color: colors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(_thinBorderRadius),
                  borderSide: BorderSide(color: colors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(_thinBorderRadius),
                  borderSide: BorderSide(color: colors.accent),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: textTheme.labelSmall?.copyWith(color: colors.danger)),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey('inkfly-auth-clear'),
                  onPressed: _saving ? null : () => unawaited(_submit(clear: true)),
                  child: Text(const InkflyStrings(zh: '清除', en: 'Clear').of(context)),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('inkfly-auth-save'),
                  onPressed: _saving ? null : () => unawaited(_submit()),
                  child: Text(const InkflyStrings(zh: '保存', en: 'Save').of(context)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
// ~ Inkfly
