import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_alerts.dart';
import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_models.dart';
import '../common/pressable.dart';
import '../shell/page_frame.dart' show GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'inkfly_account_page.dart';
import 'inkfly_files_page.dart';
import 'inkfly_tokens.dart';
import 'inkfly_widgets.dart';

const _groupQuickActions = <({String key, String label})>[
  (key: 'inkfly-group-quick-workgroup', label: '@工作组'),
  (key: 'inkfly-group-quick-relay', label: '@接力'),
  (key: 'inkfly-group-quick-qinglan', label: '@顾清澜'),
];

/// 100% native Flutter AI work group: Inkfly Emerald bubbles over the app's
/// own backdrop, with no WebView in sight.
class InkflyGroupPage extends ConsumerStatefulWidget {
  const InkflyGroupPage({super.key});

  static MaterialPageRoute<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: inkflyGroupSessionId),
    builder: (_) => const InkflyGroupPage(),
  );

  @override
  ConsumerState<InkflyGroupPage> createState() => _InkflyGroupPageState();
}

class _InkflyGroupPageState extends ConsumerState<InkflyGroupPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  late final InkflyGroupPresence _presence = ref.read(inkflyGroupPresenceProvider);
  ModalRoute<dynamic>? _route;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _markReadIfViewing);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _presence.route = _route;
    WidgetsBinding.instance.addPostFrameCallback((_) => _markReadIfViewing());
  }

  void _markReadIfViewing() {
    if (mounted && _route?.isCurrent == true && _presence.isViewing) {
      ref.read(inkflyCloudProvider.notifier).markAllRead();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_presence.route == _route) _presence.route = null;
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openAccount() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const InkflyAccountPage())));
  }

  void _openFiles() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const InkflyFilesPage())));
  }

  Future<void> _refresh() async {
    try {
      await ref.read(inkflyCloudProvider.notifier).refreshNow();
    } on Object {
      // refreshNow records the failure on the cloud state.
    }
  }

  Future<void> _loadOlder() async {
    if (_sending) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).loadOlderTurns();
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    }
  }

  Future<void> _send({String? quick}) async {
    if (_sending) return;
    final draft = _input.text;
    final text = quick ?? draft.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).sendAction(action: 'start', text: text);
      if (!mounted) return;
      if (quick == null && _input.text == draft) _input.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _run(String action, String target) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).sendAction(action: action, target: target);
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleCasual() async {
    if (_sending) return;
    final settings = ref.read(inkflyCloudProvider).groupState?.settings;
    if (settings == null) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref
          .read(inkflyCloudProvider.notifier)
          .setCasual(settingsVersion: settings.version, casual: !settings.casual);
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final theme = Theme.of(context);
    final cloud = ref.watch(inkflyCloudProvider);
    final group = cloud.groupState;
    final turns = cloud.turns;
    final loggedIn = cloud.hasAuthCookie;
    final activeTurn = group?.activeTurn;
    final onlineMembers = group?.members.length ?? 0;
    final memberText = group == null
        ? const InkflyStrings(zh: '正在连接…', en: 'Connecting…').of(context)
        : InkflyStrings(zh: '在线成员 $onlineMembers', en: '$onlineMembers online').of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(theme.brightness),
      child: AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            child: Column(
              children: [
                SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: NavigationToolbar(
                      centerMiddle: true,
                      middleSpacing: 8,
                      leading: Center(
                        widthFactor: 1,
                        child: GlassIconButton(
                          key: const ValueKey('inkfly-group-back'),
                          icon: AppIcons.back,
                          tooltip: const InkflyStrings(zh: '返回', en: 'Back').of(context),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      middle: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            const InkflyStrings(zh: 'AI 工作群', en: 'AI Work Group').of(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            memberText,
                            key: const ValueKey('inkfly-group-members'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: colors.textMuted),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          GlassIconButton(
                            key: const ValueKey('inkfly-group-files'),
                            icon: AppIcons.files,
                            tooltip: const InkflyStrings(zh: '文件柜', en: 'File cabinet').of(context),
                            onPressed: _openFiles,
                          ),
                          GlassIconButton(
                            key: const ValueKey('inkfly-group-refresh'),
                            icon: AppIcons.refresh,
                            tooltip: const InkflyStrings(zh: '刷新', en: 'Refresh').of(context),
                            onPressed: () => unawaited(_refresh()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: !loggedIn
                      ? InkflyLoginCard(onLogin: _openAccount)
                      : turns.isEmpty
                      ? _EmptyGroup(colors: colors, error: cloud.lastError)
                      : ListView(
                          controller: _scroll,
                          // Offset zero stays at the latest reply, including replies added to the same turn.
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                          children: [
                            for (final turn in turns.reversed)
                              _TurnView(key: ValueKey(turn.id), turn: turn, colors: colors),
                            if (cloud.lastError case final error?)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  inkflyErrorText(error, context),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelSmall?.copyWith(color: colors.textMuted),
                                ),
                              ),
                            if (cloud.hasMoreHistory)
                              Center(
                                child: TextButton(
                                  key: const ValueKey('inkfly-load-older'),
                                  onPressed: cloud.isLoadingHistory ? null : () => unawaited(_loadOlder()),
                                  child: cloud.isLoadingHistory
                                      ? SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
                                        )
                                      : Text(
                                          const InkflyStrings(zh: '加载更早消息', en: 'Load earlier messages').of(context),
                                        ),
                                ),
                              ),
                          ],
                        ),
                ),
                if (loggedIn)
                  _GroupComposer(
                    colors: colors,
                    input: _input,
                    sending: _sending,
                    casual: group?.settings?.casual ?? false,
                    activeTurn: activeTurn,
                    onCasual: group?.settings == null ? null : () => unawaited(_toggleCasual()),
                    onQuick: _sending ? null : (label) => unawaited(_send(quick: label)),
                    onSend: _sending ? null : () => unawaited(_send()),
                    onStop: _sending || activeTurn == null ? null : () => unawaited(_run('stop', activeTurn.id)),
                    onContinue: _sending || activeTurn == null
                        ? null
                        : () => unawaited(_run('continue', activeTurn.id)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyGroup extends StatelessWidget {
  const _EmptyGroup({required this.colors, required this.error});

  final Object? error;

  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
              child: Icon(AppIcons.groupChat, size: 26, color: colors.accent),
            ),
            const SizedBox(height: 12),
            Text(
              const InkflyStrings(zh: '还没有消息', en: 'No messages yet').of(context),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              error == null
                  ? const InkflyStrings(zh: '给工作组发第一条消息吧。', en: 'Send the first message to the group.').of(context)
                  : inkflyErrorText(error!, context),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _TurnView extends StatelessWidget {
  const _TurnView({super.key, required this.turn, required this.colors});

  final InkflyGroupTurn turn;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.recalled)
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: ShapeDecoration(
                color: colors.bgSoft,
                shape: Squircle.border(AppShape.lg, side: BorderSide(color: colors.border)),
              ),
              child: Text(
                const InkflyStrings(zh: '已撤回', en: 'Recalled').of(context),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            ),
          )
        else if (turn.text.trim().isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: ShapeDecoration(color: colors.accent, shape: Squircle.border(AppShape.lg)),
                child: Text(
                  turn.text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: dark ? colors.bg : Colors.white,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        for (final message in turn.messages)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _AgentMessage(message: message, colors: colors),
          ),
        if (turn.error case final error? when error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 34),
            child: Text(error, style: theme.textTheme.labelSmall?.copyWith(color: colors.warning, height: 1.4)),
          ),
        const SizedBox(height: 18),
      ],
    );
  }
}

class _AgentMessage extends StatelessWidget {
  const _AgentMessage({required this.message, required this.colors});

  final InkflyGroupMessage message;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = message.agent.trim().isEmpty ? 'Agent' : message.agent.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
          child: Text(
            name.substring(0, 1),
            style: theme.textTheme.labelSmall?.copyWith(color: colors.accent, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.accent, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 6),
                  Text(inkflyClockOf(message.at), style: theme.textTheme.labelSmall?.copyWith(color: colors.textMuted)),
                ],
              ),
              const SizedBox(height: 4),
              GlassSurface(
                tier: GlassTier.card,
                style: inkflyCardStyle(colors),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(AppShape.md),
                  bottomLeft: Radius.circular(AppShape.md),
                  bottomRight: Radius.circular(AppShape.md),
                ),
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                child: Text(
                  message.text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.text, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupComposer extends StatelessWidget {
  const _GroupComposer({
    required this.colors,
    required this.input,
    required this.sending,
    required this.casual,
    required this.activeTurn,
    required this.onCasual,
    required this.onQuick,
    required this.onSend,
    required this.onStop,
    required this.onContinue,
  });

  final InkflyColors colors;
  final TextEditingController input;
  final bool sending;
  final bool casual;
  final InkflyGroupTurn? activeTurn;
  final VoidCallback? onCasual;
  final ValueChanged<String>? onQuick;
  final VoidCallback? onSend;
  final VoidCallback? onStop;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = activeTurn?.status == 'waiting';
    final showStop = activeTurn != null && !waiting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: GlassSurface(
        key: const ValueKey('inkfly-group-composer'),
        tier: GlassTier.chrome,
        style: inkflyGlassStyle(colors),
        borderRadius: BorderRadius.circular(20),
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
                        InkflyPill(
                          key: const ValueKey('inkfly-casual-toggle'),
                          label: const InkflyStrings(zh: '闲聊', en: 'Casual').of(context),
                          icon: AppIcons.chat,
                          selected: casual,
                          onTap: sending ? null : onCasual,
                        ),
                        const SizedBox(width: 6),
                        for (final action in _groupQuickActions) ...[
                          InkflyPill(
                            key: ValueKey(action.key),
                            label: action.label,
                            selected: false,
                            onTap: onQuick == null ? null : () => onQuick!(action.label),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showStop) _GroupStopButton(onTap: onStop) else if (waiting) _GroupContinueButton(onTap: onContinue),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('inkfly-group-input'),
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend?.call(),
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.text),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colors.bgSoft.withValues(alpha: 0.82),
                      hintText: const InkflyStrings(zh: '给工作组发消息…', en: 'Message the group…').of(context),
                      hintStyle: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.accent),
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
                      key: const ValueKey('inkfly-group-send'),
                      onTap: enabled ? onSend : null,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: enabled ? colors.accent : colors.border,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(AppIcons.send, size: 18, color: enabled ? colors.bg : colors.textMuted),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupStopButton extends StatelessWidget {
  const _GroupStopButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      key: const ValueKey('inkfly-group-stop'),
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

class _GroupContinueButton extends StatelessWidget {
  const _GroupContinueButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Pressable(
      key: const ValueKey('inkfly-group-continue'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: ShapeDecoration(
          color: colors.accentSoft,
          shape: StadiumBorder(side: BorderSide(color: colors.accent.withValues(alpha: 0.35))),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.play, size: 13, color: dark ? colors.accentHover : colors.accent),
            const SizedBox(width: 4),
            Text(
              const InkflyStrings(zh: '继续', en: 'Continue').of(context),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: dark ? colors.accentHover : colors.accent, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
// ~ Inkfly
