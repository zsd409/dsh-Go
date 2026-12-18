import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_alerts.dart';
import '../../inkfly/inkfly_auth.dart';
import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_models.dart';
import '../../state/hosts_state.dart' show secretStoreProvider;
import '../shell/page_frame.dart' show AppPage, GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../web/web_view_page.dart';
import 'inkfly_tokens.dart';
import 'inkfly_widgets.dart';

Future<void> openInkflySite(BuildContext context, WidgetRef ref, InkflySite site, {String? fragment}) async {
  try {
    final store = InkflyCookieStore(ref.read(secretStoreProvider));
    final cookie = await store.read().timeout(const Duration(seconds: 2));
    if (cookie != null && cookie.isNotEmpty) await const InkflyCookieBridge().inject(cookie);
  } on Object {
    // The website also supports an independent sign-in.
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => WebViewPage(
        url: fragment == null ? site.uri : site.uri.replace(fragment: fragment),
        title: site.title.of(context),
        subtitle: site.subtitle.of(context),
        lightBackground: InkflyColors.light.bg,
        darkBackground: InkflyColors.dark.bg,
      ),
    ),
  );
}

/// 设置 › Inkfly 账号: administrator password sign-in, optional file-cabinet
/// write passkey, HK / JD / JP node cards and full-screen entries to the
/// Inkfly websites.
class InkflyAccountPage extends ConsumerStatefulWidget {
  const InkflyAccountPage({super.key});

  @override
  ConsumerState<InkflyAccountPage> createState() => _InkflyAccountPageState();
}

class _InkflyAccountPageState extends ConsumerState<InkflyAccountPage> {
  final _password = TextEditingController();
  final _passkey = TextEditingController();
  late final InkflyCookieStore _cookies;
  bool _obscurePassword = true;
  bool _obscurePasskey = true;
  bool _loginBusy = false;
  bool _verifyBusy = false;
  bool _logoutBusy = false;
  bool _passkeyBusy = false;
  bool _refreshBusy = false;
  bool _hasPasskey = false;
  String? _loginError;

  bool get _accountBusy => _loginBusy || _verifyBusy || _logoutBusy;

  @override
  void initState() {
    super.initState();
    _cookies = InkflyCookieStore(ref.read(secretStoreProvider));
    unawaited(_loadPasskey());
  }

  @override
  void dispose() {
    _password.dispose();
    _passkey.dispose();
    super.dispose();
  }

  Future<void> _loadPasskey() async {
    try {
      final value = await _cookies.readOwnerPasskey();
      if (!mounted) return;
      if (value != null && value.isNotEmpty) {
        if (_passkey.text.isEmpty) _passkey.text = value;
        if (!_hasPasskey) setState(() => _hasPasskey = true);
      }
    } on Object {
      // Secure storage may be unavailable; the rest of the page still works.
    }
  }

  Future<void> _login() async {
    if (_accountBusy) return;
    final password = _password.text;
    if (password.isEmpty) {
      setState(() => _loginError = const InkflyStrings(zh: '请输入管理员密码', en: 'Enter the admin password').of(context));
      return;
    }
    setState(() {
      _loginBusy = true;
      _obscurePassword = true;
      _loginError = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).loginAdmin(password);
      if (!mounted) return;
      _password.clear();
      setState(() => _loginBusy = false);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(const InkflyStrings(zh: '已登录 Inkfly 账号', en: 'Signed in to Inkfly').of(context)),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loginBusy = false;
        _loginError = inkflyErrorText(error, context);
      });
    }
  }

  Future<void> _verify() async {
    if (_accountBusy) return;
    setState(() => _verifyBusy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final ok = await ref.read(inkflyCloudProvider.notifier).verifyAdmin();
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            (ok
                    ? const InkflyStrings(zh: '登录校验通过', en: 'Signed in and verified')
                    : const InkflyStrings(zh: '登录已失效，请重新登录', en: 'Session expired; sign in again'))
                .of(context),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _verifyBusy = false);
    }
  }

  Future<void> _logout() async {
    if (_accountBusy) return;
    setState(() => _logoutBusy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).logoutAdmin();
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(const InkflyStrings(zh: '已登出 Inkfly 账号', en: 'Signed out of Inkfly').of(context)),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _logoutBusy = false);
    }
  }

  Future<void> _savePasskey({bool clear = false}) async {
    if (_passkeyBusy) return;
    final value = clear ? null : _passkey.text;
    setState(() => _passkeyBusy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await _cookies.writeOwnerPasskey(value);
      if (!mounted) return;
      final cleared = value == null || value.isEmpty;
      if (cleared) _passkey.clear();
      setState(() {
        _hasPasskey = !cleared;
        _passkeyBusy = false;
      });
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            (cleared
                    ? const InkflyStrings(zh: '已清除文件柜写操作口令', en: 'File cabinet passkey cleared')
                    : const InkflyStrings(zh: '已保存文件柜写操作口令', en: 'File cabinet passkey saved'))
                .of(context),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _passkeyBusy = false);
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    }
  }

  Future<void> _refresh() async {
    if (_refreshBusy) return;
    setState(() => _refreshBusy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyCloudProvider.notifier).refreshNow();
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      if (mounted) setState(() => _refreshBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final cloud = ref.watch(inkflyCloudProvider);
    final nodes = cloud.servers?.nodes ?? const <InkflyServerNode>[];
    final loggedIn = cloud.hasAuthCookie;
    final notifications = ref.watch(inkflyNotificationsProvider);
    return AppPage.list(
      title: const InkflyStrings(zh: 'Inkfly 账号', en: 'Inkfly Account').of(context),
      actions: [
        GlassIconButton(
          key: const ValueKey('inkfly-refresh'),
          icon: AppIcons.refresh,
          tooltip: const InkflyStrings(zh: '刷新节点状态', en: 'Refresh nodes').of(context),
          onPressed: _refreshBusy ? null : () => unawaited(_refresh()),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _AccountCard(
            colors: colors,
            loggedIn: loggedIn,
            password: _password,
            obscurePassword: _obscurePassword,
            loginBusy: _loginBusy,
            verifyBusy: _verifyBusy,
            logoutBusy: _logoutBusy,
            loginError: _loginError,
            onTogglePassword: () => setState(() => _obscurePassword = !_obscurePassword),
            onPasswordChanged: (_) {
              if (_loginError != null) setState(() => _loginError = null);
            },
            onLogin: () => unawaited(_login()),
            onVerify: () => unawaited(_verify()),
            onLogout: () => unawaited(_logout()),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('inkfly-group-notifications'),
          title: Text(const InkflyStrings(zh: '工作群消息通知', en: 'Work group notifications').of(context)),
          subtitle: Text(
            const InkflyStrings(
              zh: '打开 App 或后台保活期间自动接收新消息提醒；鸿蒙深度熄屏时请在系统电池设置中允许后台活动。',
              en: 'Receive alerts while the app is open or running in the background. On HarmonyOS, allow background activity in system battery settings for deep screen-off periods.',
            ).of(context),
          ),
          value: notifications.value ?? true,
          onChanged: notifications.isLoading
              ? null
              : (enabled) => ref.read(inkflyNotificationsProvider.notifier).setEnabled(enabled),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _PasskeyCard(
            colors: colors,
            controller: _passkey,
            obscure: _obscurePasskey,
            busy: _passkeyBusy,
            hasPasskey: _hasPasskey,
            onToggleObscure: () => setState(() => _obscurePasskey = !_obscurePasskey),
            onSave: () => unawaited(_savePasskey()),
            onClear: () => unawaited(_savePasskey(clear: true)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  const InkflyStrings(zh: '节点状态', en: 'Nodes').of(context),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
                ),
              ),
              if (_refreshBusy)
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          child: Column(
            children: [
              for (final region in inkflyNodeRegions) ...[
                _NodeCard(region: region, node: inkflyNodeFor(nodes, region), colors: colors),
                if (region != inkflyNodeRegions.last) const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            const InkflyStrings(zh: '独立单页', en: 'Single pages').of(context),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            children: [
              for (final site in InkflySite.values) ...[
                _SiteEntry(
                  key: ValueKey('inkfly-open-${site.id}'),
                  colors: colors,
                  site: site,
                  icon: switch (site) {
                    InkflySite.home => AppIcons.home,
                    InkflySite.workGroup => AppIcons.groupChat,
                    InkflySite.library => AppIcons.bookmark,
                    _ => AppIcons.audio,
                  },
                  onTap: () => unawaited(openInkflySite(context, ref, site)),
                ),
                if (site != InkflySite.values.last) const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.colors,
    required this.loggedIn,
    required this.password,
    required this.obscurePassword,
    required this.loginBusy,
    required this.verifyBusy,
    required this.logoutBusy,
    required this.loginError,
    required this.onTogglePassword,
    required this.onPasswordChanged,
    required this.onLogin,
    required this.onVerify,
    required this.onLogout,
  });

  final InkflyColors colors;
  final bool loggedIn;
  final TextEditingController password;
  final bool obscurePassword;
  final bool loginBusy;
  final bool verifyBusy;
  final bool logoutBusy;
  final String? loginError;
  final VoidCallback onTogglePassword;
  final ValueChanged<String> onPasswordChanged;
  final VoidCallback onLogin;
  final VoidCallback onVerify;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final busy = loginBusy || verifyBusy || logoutBusy;
    return GlassSurface(
      key: const ValueKey('inkfly-account-card'),
      tier: GlassTier.card,
      style: inkflyCardStyle(colors),
      borderRadius: BorderRadius.circular(AppShape.lg),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                key: const ValueKey('inkfly-account-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: ShapeDecoration(
                  color: loggedIn ? colors.accentSoft : colors.bgSoft,
                  shape: StadiumBorder(
                    side: BorderSide(color: loggedIn ? colors.accent.withValues(alpha: 0.40) : colors.border),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: loggedIn ? colors.accent : colors.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      (loggedIn
                              ? const InkflyStrings(zh: '已登录', en: 'Signed in')
                              : const InkflyStrings(zh: '未登录', en: 'Signed out'))
                          .of(context),
                      style: textTheme.labelSmall?.copyWith(
                        color: loggedIn ? colors.accent : colors.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey('inkfly-verify'),
                onPressed: loggedIn && !busy ? onVerify : null,
                child: Text(const InkflyStrings(zh: '校验', en: 'Verify').of(context)),
              ),
              const SizedBox(width: 2),
              TextButton(
                key: const ValueKey('inkfly-logout'),
                onPressed: loggedIn && !busy ? onLogout : null,
                style: TextButton.styleFrom(foregroundColor: colors.danger),
                child: Text(const InkflyStrings(zh: '登出', en: 'Sign out').of(context)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            const InkflyStrings(zh: '主站管理员密码登录', en: 'Admin password sign-in').of(context),
            style: textTheme.titleSmall?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('inkfly-login-password'),
            controller: password,
            enabled: !busy,
            obscureText: obscurePassword,
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: onPasswordChanged,
            onSubmitted: (_) => onLogin(),
            style: textTheme.bodyMedium?.copyWith(color: colors.text),
            decoration: InputDecoration(
              hintText: const InkflyStrings(zh: '管理员密码', en: 'Admin password').of(context),
              hintStyle: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              filled: true,
              fillColor: colors.bgSoft,
              suffixIcon: IconButton(
                key: const ValueKey('inkfly-login-visibility'),
                tooltip:
                    (obscurePassword
                            ? const InkflyStrings(zh: '显示密码', en: 'Show password')
                            : const InkflyStrings(zh: '隐藏密码', en: 'Hide password'))
                        .of(context),
                onPressed: busy ? null : onTogglePassword,
                icon: Icon(
                  obscurePassword ? AppIcons.showSecret : AppIcons.hideSecret,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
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
          if (loginError != null) ...[
            const SizedBox(height: 8),
            Text(loginError!, style: textTheme.labelSmall?.copyWith(color: colors.danger)),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey('inkfly-login-submit'),
              onPressed: busy ? null : onLogin,
              child: Text(
                (loginBusy
                        ? const InkflyStrings(zh: '登录中…', en: 'Signing in…')
                        : const InkflyStrings(zh: '登录', en: 'Sign in'))
                    .of(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PasskeyCard extends StatelessWidget {
  const _PasskeyCard({
    required this.colors,
    required this.controller,
    required this.obscure,
    required this.busy,
    required this.hasPasskey,
    required this.onToggleObscure,
    required this.onSave,
    required this.onClear,
  });

  final InkflyColors colors;
  final TextEditingController controller;
  final bool obscure;
  final bool busy;
  final bool hasPasskey;
  final VoidCallback onToggleObscure;
  final VoidCallback onSave;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassSurface(
      key: const ValueKey('inkfly-passkey-card'),
      tier: GlassTier.card,
      style: inkflyCardStyle(colors),
      borderRadius: BorderRadius.circular(AppShape.lg),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  const InkflyStrings(zh: '文件柜写操作口令（可选）', en: 'File cabinet passkey (optional)').of(context),
                  style: textTheme.titleSmall?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                (hasPasskey ? const InkflyStrings(zh: '已设置', en: 'Set') : const InkflyStrings(zh: '未设置', en: 'Not set'))
                    .of(context),
                key: const ValueKey('inkfly-passkey-state'),
                style: textTheme.labelSmall?.copyWith(color: hasPasskey ? colors.accent : colors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            const InkflyStrings(
              zh: '保存后仅存于本机安全存储，用于文件柜的上传与删除。',
              en: 'Kept in secure storage on this device and used for cabinet uploads and deletes.',
            ).of(context),
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted, height: 1.45),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('inkfly-passkey-field'),
            controller: controller,
            obscureText: obscure,
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            style: textTheme.bodyMedium?.copyWith(color: colors.text),
            decoration: InputDecoration(
              hintText: const InkflyStrings(zh: 'ownerPasskey', en: 'ownerPasskey').of(context),
              hintStyle: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              filled: true,
              fillColor: colors.bgSoft,
              suffixIcon: IconButton(
                key: const ValueKey('inkfly-passkey-visibility'),
                tooltip:
                    (obscure
                            ? const InkflyStrings(zh: '显示口令', en: 'Show passkey')
                            : const InkflyStrings(zh: '隐藏口令', en: 'Hide passkey'))
                        .of(context),
                onPressed: onToggleObscure,
                icon: Icon(obscure ? AppIcons.showSecret : AppIcons.hideSecret, size: 18, color: colors.textMuted),
              ),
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
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('inkfly-passkey-clear'),
                onPressed: busy ? null : onClear,
                child: Text(const InkflyStrings(zh: '清除', en: 'Clear').of(context)),
              ),
              const SizedBox(width: 6),
              FilledButton(
                key: const ValueKey('inkfly-passkey-save'),
                onPressed: busy ? null : onSave,
                child: Text(const InkflyStrings(zh: '保存', en: 'Save').of(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({required this.region, required this.node, required this.colors});

  final String region;
  final InkflyServerNode? node;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final online = node?.online;
    final statusColor = online == true
        ? colors.accent
        : online == false
        ? colors.warning
        : colors.textMuted;
    return GlassSurface(
      key: ValueKey('inkfly-node-$region'),
      tier: GlassTier.card,
      style: inkflyCardStyle(colors),
      borderRadius: BorderRadius.circular(AppShape.md),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                region,
                style: textTheme.titleSmall?.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  node?.name ?? const InkflyStrings(zh: '未配置节点', en: 'Node not configured').of(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: ShapeDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  shape: StadiumBorder(side: BorderSide(color: statusColor.withValues(alpha: 0.34))),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      inkflyNodeStatus(node, context),
                      style: textTheme.labelSmall?.copyWith(color: statusColor, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _NodeMetric(
                  label: const InkflyStrings(zh: '延迟', en: 'Latency').of(context),
                  value: node?.latencyMs == null ? '—' : '${node?.latencyMs} ms',
                  percent: null,
                  colors: colors,
                ),
              ),
              Expanded(
                child: _NodeMetric(
                  label: 'CPU',
                  value: _percent(node?.cpuPercent),
                  percent: node?.cpuPercent?.toDouble(),
                  colors: colors,
                ),
              ),
              Expanded(
                child: _NodeMetric(
                  label: const InkflyStrings(zh: '内存', en: 'Memory').of(context),
                  value: _percent(node?.memPercent),
                  percent: node?.memPercent?.toDouble(),
                  colors: colors,
                ),
              ),
              Expanded(
                child: _NodeMetric(
                  label: const InkflyStrings(zh: '磁盘', en: 'Disk').of(context),
                  value: _percent(node?.diskPercent),
                  percent: node?.diskPercent?.toDouble(),
                  colors: colors,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _percent(num? value) => value == null ? '—' : '${value.toStringAsFixed(value < 10 ? 1 : 0)}%';
}

class _NodeMetric extends StatelessWidget {
  const _NodeMetric({required this.label, required this.value, required this.percent, required this.colors});

  final String label;
  final String value;
  final double? percent;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final clamped = (percent ?? 0).clamp(0.0, 100.0) / 100;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.labelSmall?.copyWith(color: colors.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.labelMedium?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: percent == null ? 0.0 : clamped,
              minHeight: 3,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _SiteEntry extends StatelessWidget {
  const _SiteEntry({super.key, required this.colors, required this.site, required this.icon, required this.onTap});

  final InkflyColors colors;
  final InkflySite site;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassSurface(
      tier: GlassTier.card,
      style: inkflyCardStyle(colors),
      borderRadius: BorderRadius.circular(AppShape.md),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: colors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  site.title.of(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(color: colors.text, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  site.subtitle.of(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(AppIcons.openExternal, size: 17, color: colors.textMuted),
        ],
      ),
    );
  }
}
// ~ Inkfly
