import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../inkfly/inkfly_live2d_server.dart';
import '../../inkfly/inkfly_mascot_state.dart';
import '../theme/app_icons.dart';
import '../web/web_view_guard.dart';
import 'inkfly_tokens.dart';

/// Builds a `window.InkflyCompanion` call with every argument JSON-encoded and
/// a null check around the page bridge.
String inkflyCompanionScript(String method, List<Object?> args) {
  final encoded = args.map(jsonEncode).join(', ');
  return 'if (window.InkflyCompanion) { '
      'if (typeof window.InkflyCompanion.$method === "function") { '
      'window.InkflyCompanion.$method($encoded); '
      '} '
      '}';
}

/// Commands the Flutter console sends to the Live2D page. Commands issued
/// before the page is ready are remembered and replayed when it finishes
/// loading.
class InkflyLive2DController {
  InkflyLive2DController({this.onCommand});

  /// Test hook: observes every command, whether or not a WebView is attached.
  final void Function(String method, List<Object?> args)? onCommand;

  WebViewController? _web;
  bool _ready = false;
  int _page = 0;
  bool _studioVisible = false;
  String? _expression;
  String? _motion;
  String? _sentExpression;
  String? _sentMotion;

  bool get studioVisible => _studioVisible;

  void attach(WebViewController web) {
    _web = web;
    _ready = false;
    _sentExpression = null;
  }

  void detach() {
    _web = null;
    _page++;
    _ready = false;
    _sentExpression = null;
  }

  // React installs the bridge in useEffect, which may run after page finish.
  Future<void> markReady() async {
    final web = _web;
    if (web == null) return;
    final page = ++_page;
    _ready = false;
    for (var attempt = 0; ; attempt++) {
      final ready = await web.runJavaScriptReturningResult('typeof window.InkflyCompanion !== "undefined"');
      if (page != _page || _web != web) return;
      if (ready == true || ready == 'true') break;
      if (attempt == 40) throw TimeoutException('InkflyCompanion unavailable');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (page != _page || _web != web) return;
    }
    _ready = true;
    _sentExpression = null;
    _dispatchMood();
    _send('toggleStudioUi', [_studioVisible]);
  }

  void applyMood(String expression, String? motion) {
    _expression = expression;
    _motion = motion;
    if (_ready) _dispatchMood();
  }

  void _dispatchMood() {
    final expression = _expression;
    if (expression == null) return;
    if (_sentExpression == expression && _sentMotion == _motion) return;
    _sentExpression = expression;
    _sentMotion = _motion;
    _send('setExpression', [expression]);
    final motion = _motion;
    if (motion != null && motion.isNotEmpty) _send('playMotion', [motion]);
  }

  void toggleStudioUi() => setStudioUiVisible(!_studioVisible);

  void setStudioUiVisible(bool visible) {
    _studioVisible = visible;
    _send('toggleStudioUi', [visible]);
  }

  void resetView() => _send('resetView', const []);

  void _send(String method, List<Object?> args) {
    onCommand?.call(method, args);
    final web = _web;
    if (web == null || !_ready) return;
    unawaited(web.runJavaScript(inkflyCompanionScript(method, args)).catchError((Object _) {}));
  }
}

/// The moonlit witch cat stage. Uses the bundled Live2D page in a WebView when
/// the platform has one, and falls back to a Flutter stage everywhere else
/// (tests, unsupported desktop targets, or a failed load).
class InkflyLive2DStage extends ConsumerStatefulWidget {
  const InkflyLive2DStage({super.key, this.controller, this.snapshot});

  final InkflyLive2DController? controller;

  /// Test/override snapshot; otherwise follows [inkflyMascotProvider].
  final InkflyMascotSnapshot? snapshot;

  @override
  ConsumerState<InkflyLive2DStage> createState() => _InkflyLive2DStageState();
}

class _InkflyLive2DStageState extends ConsumerState<InkflyLive2DStage> {
  late final InkflyLive2DController _controller = widget.controller ?? InkflyLive2DController();
  InkflyLive2DServer? _server;
  WebViewController? _web;
  WebViewGuard? _guard;
  int _generation = 0;
  bool _fallback = false;
  String? _appliedExpression;
  String? _appliedMotion;

  @override
  void initState() {
    super.initState();
    if (WebViewPlatform.instance == null) {
      _fallback = true;
    } else {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    final generation = _generation;
    bool stale() => !mounted || generation != _generation;
    WebViewController? web;
    WebViewGuard? guard;
    try {
      final opened = await InkflyLive2DServer.start();
      if (stale()) {
        await opened.close();
        return;
      }
      _server = opened;
      final controller = WebViewController(onPermissionRequest: (request) => unawaited(request.deny()));
      web = controller;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(const Color(0xFF100D20));
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              opened.ownsUrl(request.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
          onPageFinished: (url) async {
            if (stale() || _web != controller || !opened.ownsUrl(url)) return;
            final current = widget.snapshot ?? ref.read<InkflyMascotSnapshot>(inkflyMascotProvider);
            _controller.applyMood(current.expression, current.motion);
            try {
              await _controller.markReady();
            } on Object {
              if (!stale()) _fail();
            }
          },
          onWebResourceError: (error) {
            if (stale() || _web != controller) return;
            if (error.isForMainFrame ?? true) _fail();
          },
        ),
      );
      if (stale()) {
        WebViewGuard.release(controller);
        await opened.close();
        return;
      }
      final activeGuard = WebViewGuard(
        onGone: (_) {
          if (!stale()) _fail();
        },
      );
      guard = activeGuard;
      if (!mounted) return;
      try {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final zoom = MediaQuery.textScalerOf(context).scale(100).round().clamp(50, 300);
        await activeGuard.attach(controller, dark: dark, textZoom: zoom);
      } on Object {
        // Renderer guarding is a platform extra; a fake/desktop backend may not
        // provide the islands channel.
      }
      if (stale()) {
        activeGuard.dispose();
        WebViewGuard.release(controller);
        await opened.close();
        return;
      }
      _guard = activeGuard;
      _controller.attach(controller);
      setState(() => _web = controller);
      await controller.loadRequest(opened.entryUri);
    } on Object {
      guard?.dispose();
      if (web != null) WebViewGuard.release(web);
      final failedServer = _server;
      if (failedServer != null) await failedServer.close();
      if (!stale()) {
        _server = null;
        _guard = null;
        _web = null;
        _controller.detach();
        setState(() => _fallback = true);
      }
    }
  }

  void _fail() {
    _generation++;
    final web = _web;
    _web = null;
    _guard?.dispose();
    _guard = null;
    _controller.detach();
    if (web != null) WebViewGuard.release(web);
    final server = _server;
    _server = null;
    if (server != null) unawaited(server.close());
    if (mounted) setState(() => _fallback = true);
  }

  void _applySnapshot(InkflyMascotSnapshot snapshot) {
    if (_appliedExpression == snapshot.expression && _appliedMotion == snapshot.motion) return;
    _appliedExpression = snapshot.expression;
    _appliedMotion = snapshot.motion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.applyMood(snapshot.expression, snapshot.motion);
    });
  }

  @override
  void dispose() {
    _generation++;
    _controller.detach();
    _guard?.dispose();
    _guard = null;
    final web = _web;
    _web = null;
    if (web != null) WebViewGuard.release(web);
    final server = _server;
    _server = null;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot ?? ref.watch<InkflyMascotSnapshot>(inkflyMascotProvider);
    _applySnapshot(snapshot);
    final web = _web;
    if (web != null && !_fallback) {
      return WebViewWidget(key: const ValueKey('inkfly-live2d-webview'), controller: web);
    }
    return _MascotFallbackStage(snapshot: snapshot);
  }
}

String _moodLabel(InkflyMascotMood mood) => switch (mood) {
  InkflyMascotMood.error => '异常',
  InkflyMascotMood.busy => '施法中',
  InkflyMascotMood.excited => '星芒惊喜',
  InkflyMascotMood.sleepy => '月夜打盹',
  InkflyMascotMood.idle => '待机',
};

class _MascotFallbackStage extends StatelessWidget {
  const _MascotFallbackStage({required this.snapshot});

  final InkflyMascotSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      key: const ValueKey('inkfly-live2d-fallback'),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B1533), Color(0xFF100D20), Color(0xFF0A0818)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _Glow(color: Color(0xFF8B6BFF), alignment: Alignment(-0.55, -0.45), size: 260),
          const _Glow(color: Color(0xFF10B981), alignment: Alignment(0.7, 0.45), size: 220),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _StarDustPainter(color: colors.sage.withValues(alpha: 0.55))),
            ),
          ),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [colors.accent, colors.accentHover],
                        ),
                        boxShadow: [
                          BoxShadow(color: colors.accent.withValues(alpha: 0.38), blurRadius: 36, spreadRadius: 4),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(AppIcons.pet, size: 52, color: colors.bg),
                          Positioned(
                            right: 17,
                            top: 17,
                            child: Icon(AppIcons.starProject, size: 18, color: const Color(0xFFEBD5AF)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      const InkflyStrings(zh: '月夜魔女猫', en: 'Moonlit Witch Cat').of(context),
                      style: textTheme.titleLarge?.copyWith(
                        color: const Color(0xFFF6F0FF),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(snapshot.statusLabel, style: textTheme.bodyMedium?.copyWith(color: const Color(0xFFD1BAFF))),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2A2147).withValues(alpha: 0.86),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFD8C5FF).withValues(alpha: 0.28)),
                      ),
                      child: Text(
                        '${_moodLabel(snapshot.mood)} · ${snapshot.expression}',
                        key: const ValueKey('inkfly-mascot-expression'),
                        style: textTheme.labelMedium?.copyWith(color: const Color(0xFFF6F0FF)),
                      ),
                    ),
                    if (snapshot.motion case final motion? when motion.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(motion, style: textTheme.labelSmall?.copyWith(color: const Color(0xFF9B8EC4))),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.alignment, required this.size});

  final Color color;
  final Alignment alignment;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color.withValues(alpha: 0.32), color.withValues(alpha: 0)]),
          ),
        ),
      ),
    );
  }
}

class _StarDustPainter extends CustomPainter {
  const _StarDustPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const points = [
      (0.12, 0.18, 1.6),
      (0.24, 0.32, 1.0),
      (0.82, 0.14, 1.4),
      (0.9, 0.38, 1.0),
      (0.18, 0.78, 1.1),
      (0.76, 0.84, 1.7),
      (0.62, 0.12, 0.9),
      (0.38, 0.9, 1.0),
    ];
    final paint = Paint()..color = color;
    for (final (x, y, radius) in points) {
      canvas.drawCircle(Offset(size.width * x, size.height * y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarDustPainter old) => old.color != color;
}
// ~ Inkfly
