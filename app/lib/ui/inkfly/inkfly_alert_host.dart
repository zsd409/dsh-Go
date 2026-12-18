import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_alerts.dart';
import '../../inkfly/inkfly_cloud_state.dart';
import '../../state/notify_state.dart';
import '../common/discard_guard.dart';
import 'inkfly_group_page.dart';

class InkflyAlertHost extends ConsumerStatefulWidget {
  const InkflyAlertHost({super.key, this.onReveal});

  final VoidCallback? onReveal;

  @override
  ConsumerState<InkflyAlertHost> createState() => _InkflyAlertHostState();
}

class _InkflyAlertHostState extends ConsumerState<InkflyAlertHost> {
  late final InkflyCloudController _cloud;
  StreamSubscription<NotifyTap>? _taps;

  @override
  void initState() {
    super.initState();
    _cloud = ref.read(inkflyCloudProvider.notifier);
    ref.listenManual(
      inkflyCloudProvider.select((state) => state.hasAuthCookie),
      (_, _) => scheduleMicrotask(_syncPolling),
      fireImmediately: true,
    );
    unawaited(_cloud.restoreAuth());
  }

  void _syncPolling() {
    if (!mounted) return;
    if (ref.read(inkflyCloudProvider).hasAuthCookie) {
      _cloud.startPolling();
    } else {
      _cloud.stopPolling();
    }
  }

  Future<void> _onTap(NotifyTap tap) async {
    if (!isInkflyGroupTap(tap) || !mounted || !await DiscardGuard.confirmLeave(context) || !mounted) return;
    widget.onReveal?.call();
    final navigator = Navigator.of(context, rootNavigator: true);
    var atGroup = false;
    navigator.popUntil((route) => (atGroup = route.settings.name == inkflyGroupSessionId) || route.isFirst);
    _cloud.markAllRead();
    if (!atGroup) unawaited(navigator.push(InkflyGroupPage.route()));
  }

  @override
  void dispose() {
    unawaited(_taps?.cancel());
    scheduleMicrotask(_cloud.stopPolling);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final native = ref.watch(notifySystemStatusProvider.select((status) => status.value?.native ?? false));
    if (native) _taps ??= ref.read(notifyChannelProvider).taps.listen(_onTap);
    return const SizedBox.shrink();
  }
}
// ~ Inkfly
