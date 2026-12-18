import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_cloud_client.dart';
import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_models.dart';
import '../common/pressable.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'inkfly_tokens.dart';

const inkflyNodeRegions = <String>['HK', 'JD', 'JP'];

GlassStyle inkflyGlassStyle(InkflyColors colors) => GlassStyle(
  fill: colors.bgElev.withValues(alpha: 0.78),
  fallbackFill: colors.bgElev.withValues(alpha: 0.96),
  hairline: colors.borderStrong.withValues(alpha: 0.50),
  hairlineWidth: 1.0,
  rim: colors.sage.withValues(alpha: 0.16),
  blurSigma: 18,
  saturation: 1.2,
  shadows: [BoxShadow(color: colors.text.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 8))],
);

GlassStyle inkflyCardStyle(InkflyColors colors) => GlassStyle(
  fill: colors.bgElev.withValues(alpha: 0.86),
  fallbackFill: colors.bgElev.withValues(alpha: 0.96),
  hairline: colors.borderStrong.withValues(alpha: 0.45),
  hairlineWidth: 1.0,
  rim: colors.sage.withValues(alpha: 0.14),
);

/// Dark glass for chrome floating over the moonlit Live2D stage.
GlassStyle inkflyDarkGlassStyle({double fillAlpha = 0.56}) => GlassStyle(
  fill: const Color(0xFF0D1716).withValues(alpha: fillAlpha),
  fallbackFill: const Color(0xFF0D1716).withValues(alpha: fillAlpha),
  hairline: Colors.white.withValues(alpha: 0.14),
  hairlineWidth: 1.0,
  rim: const Color(0xFF10B981).withValues(alpha: 0.30),
  shadows: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 8))],
);

final _inkflyPollingLeases = <InkflyCloudController, int>{};

/// Shares one polling session across every native Inkfly page on the stack.
mixin InkflyPollingMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final InkflyCloudController _inkflyPollingCloud;

  @override
  void initState() {
    super.initState();
    _inkflyPollingCloud = ref.read(inkflyCloudProvider.notifier);
    final cloud = _inkflyPollingCloud;
    final leases = _inkflyPollingLeases[cloud] ?? 0;
    _inkflyPollingLeases[cloud] = leases + 1;
    if (leases == 0) {
      scheduleMicrotask(() {
        if (_inkflyPollingLeases.containsKey(cloud)) cloud.startPolling();
      });
    }
  }

  @override
  void dispose() {
    final cloud = _inkflyPollingCloud;
    final leases = _inkflyPollingLeases[cloud]! - 1;
    if (leases == 0) {
      _inkflyPollingLeases.remove(cloud);
      scheduleMicrotask(() {
        if (!_inkflyPollingLeases.containsKey(cloud)) cloud.stopPolling();
      });
    } else {
      _inkflyPollingLeases[cloud] = leases;
    }
    super.dispose();
  }
}

InkflyServerNode? inkflyNodeFor(List<InkflyServerNode> nodes, String region) {
  final target = region.toUpperCase();
  for (final node in nodes) {
    if (node.region.toUpperCase() == target || node.id.toUpperCase() == target) return node;
  }
  final aliases = switch (target) {
    'HK' => const ['HK', 'HONG KONG', '香港'],
    'JD' => const ['JD', '华北', '京东', '北京', 'BEIJING'],
    'JP' => const ['JP', 'JAPAN', '日本', '大阪', '东京', 'OSAKA', 'TOKYO'],
    _ => <String>[target],
  };
  for (final node in nodes) {
    final hay = '${node.region} ${node.name} ${node.id}'.toUpperCase();
    if (aliases.any(hay.contains)) return node;
  }
  return null;
}

String _two(int value) => value.toString().padLeft(2, '0');

DateTime inkflyTimeOf(num raw) {
  final ms = raw.abs() > 100000000000 ? raw.toInt() : (raw * 1000).round();
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

String inkflyClockOf(num raw) {
  final time = inkflyTimeOf(raw);
  return '${_two(time.hour)}:${_two(time.minute)}';
}

String inkflyDateOf(num raw) {
  final time = inkflyTimeOf(raw);
  return '${time.year}-${_two(time.month)}-${_two(time.day)} ${_two(time.hour)}:${_two(time.minute)}';
}

String inkflyFormatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 ? 0 : (value >= 100 ? 0 : (value >= 10 ? 1 : 2));
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String inkflyNodeStatus(InkflyServerNode? node, BuildContext context) {
  if (node == null) return const InkflyStrings(zh: '未配置', en: 'Not configured').of(context);
  return switch (node.online) {
    true => const InkflyStrings(zh: '在线', en: 'Online').of(context),
    false => const InkflyStrings(zh: '离线', en: 'Offline').of(context),
    null => const InkflyStrings(zh: '未配置', en: 'Not configured').of(context),
  };
}

String inkflyErrorText(Object error, BuildContext context) {
  if (error is InkflyApiException) {
    return switch (error.kind) {
      InkflyApiError.unauthorized => const InkflyStrings(
        zh: '未登录或登录已失效',
        en: 'Not signed in or session expired',
      ).of(context),
      InkflyApiError.network => const InkflyStrings(zh: '网络连接失败', en: 'Network error').of(context),
      InkflyApiError.timeout => const InkflyStrings(zh: '请求超时', en: 'Request timed out').of(context),
      InkflyApiError.server => const InkflyStrings(zh: '服务器暂不可用', en: 'Server unavailable').of(context),
      InkflyApiError.parse => const InkflyStrings(zh: '服务器响应异常', en: 'Unexpected server response').of(context),
    };
  }
  return const InkflyStrings(zh: '操作失败，请稍后重试', en: 'Something went wrong; try again').of(context);
}

/// A compact emerald capsule used for filters and quick actions.
class InkflyPill extends StatelessWidget {
  const InkflyPill({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.icon,
    this.accent,
    this.danger = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? accent;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final tone = danger ? colors.danger : (accent ?? colors.accent);
    final foreground = selected || danger ? tone : colors.textMuted;
    return Pressable(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: ShapeDecoration(
          color: selected || danger ? tone.withValues(alpha: 0.16) : colors.bgElev.withValues(alpha: 0.55),
          shape: StadiumBorder(
            side: BorderSide(color: selected || danger ? tone.withValues(alpha: 0.42) : colors.border),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?) ...[Icon(icon, size: 14, color: foreground), const SizedBox(width: 5)],
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: foreground, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

/// Native login prompt shared by the group and file cabinet pages.
class InkflyLoginCard extends StatelessWidget {
  const InkflyLoginCard({super.key, required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: GlassSurface(
            key: const ValueKey('inkfly-login-guide'),
            tier: GlassTier.card,
            style: inkflyGlassStyle(colors),
            borderRadius: BorderRadius.circular(AppShape.lg),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
                  child: Icon(AppIcons.lock, size: 26, color: colors.accent),
                ),
                const SizedBox(height: 14),
                Text(
                  const InkflyStrings(zh: '登录 Inkfly 账号', en: 'Sign in to Inkfly').of(context),
                  textAlign: TextAlign.center,
                  style: textTheme.titleMedium?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  const InkflyStrings(
                    zh: '登录后即可查看工作群消息、管理文件柜并和月夜魔女猫对话。',
                    en: 'Sign in to read the work group, manage the file cabinet and chat with the witch cat.',
                  ).of(context),
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: colors.textMuted, height: 1.5),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey('inkfly-login-guide-action'),
                  onPressed: onLogin,
                  icon: const Icon(AppIcons.account, size: 17),
                  label: Text(const InkflyStrings(zh: '去登录', en: 'Sign in').of(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
// ~ Inkfly
