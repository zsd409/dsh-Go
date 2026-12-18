import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_mascot_state.dart';
import '../common/pressable.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'inkfly_account_page.dart';
import 'inkfly_group_page.dart';
import 'inkfly_live2d_stage.dart';
import 'inkfly_tokens.dart';
import 'inkfly_widgets.dart';

const _quickActions = <({String key, String label})>[
  (key: 'inkfly-mascot-quick-workgroup', label: '@工作组'),
  (key: 'inkfly-mascot-quick-relay', label: '@接力'),
  (key: 'inkfly-mascot-quick-qinglan', label: '@顾清澜'),
];

/// 100% full-screen moonlit witch cat: the Live2D stage runs edge to edge
/// behind a single thin dark glass island and a collapsible input capsule.
class InkflyMascotPage extends ConsumerStatefulWidget {
  const InkflyMascotPage({super.key, this.stageController});

  /// Injectable for widget tests; otherwise the page owns its stage controller.
  final InkflyLive2DController? stageController;

  @override
  ConsumerState<InkflyMascotPage> createState() => _InkflyMascotPageState();
}

class _InkflyMascotPageState extends ConsumerState<InkflyMascotPage> with InkflyPollingMixin<InkflyMascotPage> {
  late final InkflyLive2DController _controller = widget.stageController ?? InkflyLive2DController();
  final _input = TextEditingController();
  bool _sending = false;
  bool _collapsed = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toggleStudio() {
    _controller.toggleStudioUi();
    if (mounted) setState(() {});
  }

  void _openAccount() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const InkflyAccountPage())));
  }

  void _openGroup() {
    ref.read(inkflyCloudProvider.notifier).markAllRead();
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const InkflyGroupPage())));
  }

  Future<void> _send({String? quick, bool stop = false}) async {
    if (!ref.read(inkflyCloudProvider).hasAuthCookie) {
      _openAccount();
      return;
    }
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
    const colors = InkflyColors.dark;
    final snapshot = ref.watch(inkflyMascotProvider);
    final loggedIn = ref.watch(inkflyCloudProvider.select((state) => state.hasAuthCookie));
    final showBubble = loggedIn && snapshot.unreadCount > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(Brightness.dark),
      child: Scaffold(
        backgroundColor: colors.bg,
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: InkflyLive2DStage(controller: _controller)),
            DisplayFeatureSubScreen(
              child: SafeArea(
                child: Builder(
                  builder: (context) {
                    // Move only the controls when the keyboard appears so the canvas keeps its viewport.
                    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Column(
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: _TopIsland(
                                snapshot: snapshot,
                                loggedIn: loggedIn,
                                studioVisible: _controller.studioVisible,
                                onBack: () => Navigator.of(context).maybePop(),
                                onAccount: _openAccount,
                                onOpenGroup: _openGroup,
                                onToggleStudio: _toggleStudio,
                                onResetView: _controller.resetView,
                              ),
                            ),
                            if (showBubble && keyboard == 0 && constraints.maxHeight >= 300)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 520),
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: _MessageBubble(snapshot: snapshot, onTap: _openGroup),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(bottom: keyboard),
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 520),
                                    child: _collapsed
                                        ? Align(
                                            alignment: Alignment.bottomRight,
                                            child: _CollapsedInputBall(onTap: () => setState(() => _collapsed = false)),
                                          )
                                        : SingleChildScrollView(
                                            reverse: true,
                                            hitTestBehavior: HitTestBehavior.deferToChild,
                                            child: _Composer(
                                              input: _input,
                                              sending: _sending,
                                              isCloudRunning: loggedIn && snapshot.isCloudRunning,
                                              onQuick: _sending ? null : (label) => unawaited(_send(quick: label)),
                                              onStop: _sending ? null : () => unawaited(_send(stop: true)),
                                              onSubmit: _sending ? null : () => unawaited(_send()),
                                              onCollapse: () {
                                                FocusScope.of(context).unfocus();
                                                setState(() => _collapsed = true);
                                              },
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopIsland extends StatelessWidget {
  const _TopIsland({
    required this.snapshot,
    required this.loggedIn,
    required this.studioVisible,
    required this.onBack,
    required this.onAccount,
    required this.onOpenGroup,
    required this.onToggleStudio,
    required this.onResetView,
  });

  final InkflyMascotSnapshot snapshot;
  final bool loggedIn;
  final bool studioVisible;
  final VoidCallback onBack;
  final VoidCallback onAccount;
  final VoidCallback onOpenGroup;
  final VoidCallback onToggleStudio;
  final VoidCallback onResetView;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: GlassSurface(
        key: const ValueKey('inkfly-mascot-top-island'),
        tier: GlassTier.chrome,
        stadium: true,
        style: inkflyDarkGlassStyle(fillAlpha: 0.52),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            _IslandCircleButton(
              key: const ValueKey('inkfly-mascot-back'),
              icon: AppIcons.back,
              tooltip: const InkflyStrings(zh: '返回', en: 'Back').of(context),
              onTap: onBack,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: _StatusCapsule(snapshot: snapshot, loggedIn: loggedIn, onTap: loggedIn ? null : onAccount),
            ),
            const SizedBox(width: 2),
            _IslandCircleButton(
              key: const ValueKey('inkfly-mascot-group'),
              icon: AppIcons.groupChat,
              tooltip: const InkflyStrings(zh: 'AI 工作群', en: 'AI work group').of(context),
              onTap: onOpenGroup,
              badge: loggedIn && snapshot.unreadCount > 0
                  ? Container(
                      key: const ValueKey('inkfly-mascot-unread'),
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: Color(0xFFFF6B6B), shape: BoxShape.circle),
                    )
                  : null,
            ),
            _IslandCircleButton(
              key: const ValueKey('inkfly-mascot-studio'),
              icon: AppIcons.configure,
              tooltip: InkflyStrings(
                zh: studioVisible ? '收起工作台' : '换装/调参',
                en: studioVisible ? 'Hide studio' : 'Outfit & tuning',
              ).of(context),
              onTap: onToggleStudio,
            ),
            _IslandCircleButton(
              key: const ValueKey('inkfly-mascot-reset'),
              icon: AppIcons.restart,
              tooltip: const InkflyStrings(zh: '重置视角', en: 'Reset view').of(context),
              onTap: onResetView,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCapsule extends StatelessWidget {
  const _StatusCapsule({required this.snapshot, required this.loggedIn, required this.onTap});

  final InkflyMascotSnapshot snapshot;
  final bool loggedIn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const textColor = Color(0xFFE4F2EF);
    final label = loggedIn
        ? (snapshot.activeAgents.isEmpty
              ? (snapshot.statusLabel.isEmpty ? '待命中' : snapshot.statusLabel)
              : snapshot.activeAgents.join(' · '))
        : const InkflyStrings(zh: '未登录 · 点此登录', en: 'Signed out · Tap to sign in').of(context);
    final nodeOnline = snapshot.nodes.any((node) => node.online == true);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            if (!loggedIn)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(AppIcons.lock, size: 13, color: Color(0xFFB8C9C5)),
              )
            else
              Container(
                margin: const EdgeInsets.only(left: 4),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: nodeOnline ? const Color(0xFF34D399) : const Color(0xFF8EA9A4),
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                key: const ValueKey('inkfly-mascot-status'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: textColor, fontWeight: FontWeight.w600),
              ),
            ),
            if (loggedIn && snapshot.nodes.isNotEmpty)
              Container(
                key: const ValueKey('inkfly-mascot-node-dot'),
                margin: const EdgeInsets.only(left: 6, right: 4),
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: nodeOnline ? const Color(0xFF34D399) : const Color(0xFF8EA9A4),
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IslandCircleButton extends StatelessWidget {
  const _IslandCircleButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.badge});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    Widget button = Pressable(
      onTap: onTap,
      scale: 0.93,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Icon(icon, size: 16, color: const Color(0xFFE4F2EF)),
      ),
    );
    if (badge case final badge?) {
      button = Stack(
        clipBehavior: Clip.none,
        children: [
          button,
          Positioned(top: 2, right: 2, child: badge),
        ],
      );
    }
    return Tooltip(message: tooltip, child: button);
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.snapshot, required this.onTap});

  final InkflyMascotSnapshot snapshot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const textColor = Color(0xFFE4F2EF);
    const muted = Color(0xFF8EA9A4);
    final textTheme = Theme.of(context).textTheme;
    final preview = snapshot.latestPreview ?? const InkflyStrings(zh: '云端有新动态', en: 'New cloud activity').of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: GlassSurface(
        key: const ValueKey('inkfly-mascot-message-bubble'),
        tier: GlassTier.chrome,
        style: inkflyDarkGlassStyle(fillAlpha: 0.60),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.notifications, size: 16, color: Color(0xFF34D399)),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    const InkflyStrings(zh: '工作群新消息', en: 'New group message').of(context),
                    style: textTheme.labelSmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(color: textColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(AppIcons.disclosure, size: 14, color: muted),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.sending,
    required this.isCloudRunning,
    required this.onQuick,
    required this.onStop,
    required this.onSubmit,
    required this.onCollapse,
  });

  final TextEditingController input;
  final bool sending;
  final bool isCloudRunning;
  final ValueChanged<String>? onQuick;
  final VoidCallback? onStop;
  final VoidCallback? onSubmit;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    const colors = InkflyColors.dark;
    final textTheme = Theme.of(context).textTheme;
    return GlassSurface(
      key: const ValueKey('inkfly-mascot-composer'),
      tier: GlassTier.chrome,
      style: inkflyDarkGlassStyle(fillAlpha: 0.62),
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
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
                        _ComposerQuickPill(
                          key: ValueKey(action.key),
                          label: action.label,
                          onTap: onQuick == null ? null : () => onQuick!(action.label),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              if (isCloudRunning) ...[const SizedBox(width: 4), _StopButton(onTap: onStop)],
              const SizedBox(width: 4),
              _ComposerCircleButton(
                key: const ValueKey('inkfly-mascot-composer-toggle'),
                icon: AppIcons.collapse,
                tooltip: const InkflyStrings(zh: '收起输入框', en: 'Hide composer').of(context),
                onTap: onCollapse,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('inkfly-mascot-input'),
                  controller: input,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSubmit?.call(),
                  style: textTheme.bodySmall?.copyWith(color: const Color(0xFFE4F2EF)),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF12211F).withValues(alpha: 0.44),
                    hintText: const InkflyStrings(zh: '给工作组发消息…', en: 'Message the group…').of(context),
                    hintStyle: textTheme.bodySmall?.copyWith(color: const Color(0xFF8EA9A4)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF274A45)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF274A45)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: input,
                builder: (context, value, _) {
                  final enabled = !sending && value.text.trim().isNotEmpty;
                  return Pressable(
                    key: const ValueKey('inkfly-mascot-send'),
                    onTap: enabled ? onSubmit : null,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: enabled ? colors.accent : const Color(0xFF274A45),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(AppIcons.send, size: 18, color: enabled ? colors.bg : const Color(0xFF8EA9A4)),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComposerQuickPill extends StatelessWidget {
  const _ComposerQuickPill({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const colors = InkflyColors.dark;
    return Pressable(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: ShapeDecoration(
          color: colors.accentSoft,
          shape: StadiumBorder(side: BorderSide(color: colors.accent.withValues(alpha: 0.28))),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: const Color(0xFF34D399), fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _StopButton extends StatelessWidget {
  const _StopButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      key: const ValueKey('inkfly-mascot-stop'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.stopGenerating, size: 13, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              const InkflyStrings(zh: '停止', en: 'Stop').of(context),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerCircleButton extends StatelessWidget {
  const _ComposerCircleButton({super.key, required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        scale: 0.93,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Icon(icon, size: 15, color: const Color(0xFFE4F2EF)),
        ),
      ),
    );
  }
}

class _CollapsedInputBall extends StatelessWidget {
  const _CollapsedInputBall({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 48,
      child: GlassSurface(
        key: const ValueKey('inkfly-mascot-composer-ball'),
        tier: GlassTier.chrome,
        circle: true,
        style: inkflyDarkGlassStyle(fillAlpha: 0.68),
        onTap: onTap,
        child: const Center(child: Icon(AppIcons.chat, size: 20, color: Color(0xFFE4F2EF))),
      ),
    );
  }
}
// ~ Inkfly
