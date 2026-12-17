import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_auth.dart';
import '../../inkfly/inkfly_cloud_state.dart';
import '../../state/hosts_state.dart' show secretStoreProvider;
import '../common/pressable.dart';
import '../shell/page_frame.dart' show GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../theme/glass.dart';
import '../theme/motion.dart';
import '../theme/squircle.dart';
import '../theme/surfaces.dart';
import '../web/web_view_page.dart';
import 'inkfly_mascot_console.dart';
import 'inkfly_tokens.dart';

const _inkflyControlRadius = 9.0;

const _inkflySpaceTitle = InkflyStrings(zh: 'Inkfly 空间', en: 'Inkfly Space');
const _inkflySpaceSubtitle = InkflyStrings(zh: '墨羽青翡 · 全家桶与月夜魔女猫', en: 'Inkfly Emerald · hub and moonlit companion');
const _inkflyMascotTitle = InkflyStrings(zh: '魔女猫', en: 'Witch Cat');

Future<void> openInkflySpace(BuildContext context) async {
  await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const InkflySpacePage()));
}

/// 站点首次选中才挂载，切换标签只转交返回键，保留网页和播放状态。
class InkflySpacePage extends ConsumerStatefulWidget {
  const InkflySpacePage({super.key});

  @override
  ConsumerState<InkflySpacePage> createState() => _InkflySpacePageState();
}

class _InkflySpacePageState extends ConsumerState<InkflySpacePage> {
  static const _mascotIndex = 0;
  static const _siteOffset = 1;

  late final InkflyCloudController _cloud;
  Future<void>? _cookieSync;
  int _selected = _mascotIndex;
  final _loadedSites = <String>{};

  @override
  void initState() {
    super.initState();
    _cloud = ref.read(inkflyCloudProvider.notifier);
    // Riverpod disallows provider writes during widget lifecycle callbacks.
    scheduleMicrotask(() {
      if (mounted) _cloud.startPolling();
    });
  }

  @override
  void dispose() {
    scheduleMicrotask(_cloud.stopPolling);
    super.dispose();
  }

  Future<void> _syncCookie() async {
    try {
      final cookie = await InkflyCookieStore(ref.read(secretStoreProvider)).read().timeout(const Duration(seconds: 2));
      if (!mounted || _selected == _mascotIndex) return;
      await const InkflyCookieBridge().inject(cookie);
    } on Object {
      // Secure storage or WebView cookie support may be unavailable; the site
      // still loads, only the admin cookie might be missing.
    }
  }

  Future<void> _select(int index) async {
    if (_selected == index) return;
    setState(() => _selected = index);
    if (index == _mascotIndex) return;
    final site = InkflySite.values[index - _siteOffset];
    if (_loadedSites.contains(site.id)) return;
    await (_cookieSync ??= _syncCookie().whenComplete(() => _cookieSync = null));
    if (!mounted || _selected != index || _loadedSites.contains(site.id)) return;
    setState(() => _loadedSites.add(site.id));
  }

  Widget _siteTab(InkflySite site, int index) {
    if (!_loadedSites.contains(site.id)) {
      return _selected == index ? const Center(child: CircularProgressIndicator()) : const SizedBox.shrink();
    }
    return WebViewPage(
      key: ValueKey('inkfly-web-${site.id}'),
      url: site.uri,
      title: site.title.of(context),
      subtitle: site.subtitle.of(context),
      lightBackground: InkflyColors.light.bg,
      darkBackground: InkflyColors.dark.bg,
      embedded: true,
      active: _selected == index,
      showChrome: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final unread = ref.watch(inkflyCloudProvider.select((state) => state.unreadCount));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(theme.brightness),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: colors.bg,
        body: InkflyGridBackdrop(
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 20, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GlassIconButton(
                        key: const ValueKey('inkfly-back'),
                        icon: AppIcons.back,
                        tooltip: const InkflyStrings(zh: '返回', en: 'Back').of(context),
                        onPressed: () => Navigator.of(context).maybePop(),
                        grouped: false,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _inkflySpaceTitle.of(context),
                              style: textTheme.headlineSmall?.copyWith(
                                color: colors.text,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _inkflySpaceSubtitle.of(context),
                              style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: GlassSurface(
                    key: const ValueKey('inkfly-space-nav'),
                    tier: GlassTier.pill,
                    stadium: true,
                    style: _navStyle(colors),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Segment(
                          icon: AppIcons.pet,
                          label: _inkflyMascotTitle.of(context),
                          selected: _selected == _mascotIndex,
                          onTap: () => unawaited(_select(_mascotIndex)),
                          colors: colors,
                        ),
                        for (var i = 0; i < InkflySite.values.length; i++)
                          _Segment(
                            icon: _iconForSite(InkflySite.values[i]),
                            label: InkflySite.values[i].shortTitle.of(context),
                            selected: _selected == i + _siteOffset,
                            badge: InkflySite.values[i].id == InkflySite.workGroup.id ? unread : 0,
                            onTap: () => unawaited(_select(i + _siteOffset)),
                            colors: colors,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: IndexedStack(
                    index: _selected,
                    sizing: StackFit.expand,
                    children: [
                      InkflyMascotConsole(onOpenWorkGroup: () => unawaited(_select(_siteOffset))),
                      for (var i = 0; i < InkflySite.values.length; i++)
                        _siteTab(InkflySite.values[i], i + _siteOffset),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

IconData _iconForSite(InkflySite site) => switch (site.id) {
  'group' => AppIcons.groupChat,
  'library' => AppIcons.bookmark,
  'audiobooks' => AppIcons.audio,
  _ => AppIcons.webApp,
};

GlassStyle _navStyle(InkflyColors colors) => GlassStyle(
  fill: colors.bgElev.withValues(alpha: 0.78),
  fallbackFill: colors.bgElev.withValues(alpha: 0.96),
  hairline: colors.borderStrong.withValues(alpha: 0.50),
  hairlineWidth: 1.0,
  rim: colors.sage.withValues(alpha: 0.16),
  blurSigma: 18,
  saturation: 1.2,
  shadows: [BoxShadow(color: colors.text.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 8))],
);

class _Segment extends StatelessWidget {
  const _Segment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.colors,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final InkflyColors colors;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final duration = AppMotion.of(context, AppMotion.quick);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotion.std,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: ShapeDecoration(
            color: selected ? colors.accentSoft : Colors.transparent,
            shape: Squircle.border(
              _inkflyControlRadius,
              side: selected ? BorderSide(color: colors.accent.withValues(alpha: 0.28)) : BorderSide.none,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: selected ? colors.accent : colors.textMuted),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: selected ? colors.accent : colors.textMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (badge > 0)
                Container(
                  key: const ValueKey('inkfly-nav-unread'),
                  margin: const EdgeInsets.only(left: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: colors.danger, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    badge > 99 ? '99+' : '$badge',
                    style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
// ~ Inkfly
