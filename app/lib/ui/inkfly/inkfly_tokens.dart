import 'package:flutter/material.dart';

/// Inkfly 主站的双主题语义色,与 ThemePack.inkflyEmerald 的色板一致。
@immutable
class InkflyColors {
  const InkflyColors({
    required this.bg,
    required this.bgElev,
    required this.bgSoft,
    required this.text,
    required this.textMuted,
    required this.border,
    required this.borderStrong,
    required this.sage,
    required this.accent,
    required this.accentHover,
    required this.accentSoft,
    required this.warning,
    required this.danger,
  });

  final Color bg;
  final Color bgElev;
  final Color bgSoft;
  final Color text;
  final Color textMuted;
  final Color border;
  final Color borderStrong;
  final Color sage;
  final Color accent;
  final Color accentHover;
  final Color accentSoft;
  final Color warning;
  final Color danger;

  static const light = InkflyColors(
    bg: Color(0xFFF6F8F8),
    bgElev: Color(0xFFFFFFFF),
    bgSoft: Color(0xFFEEF4F3),
    text: Color(0xFF142220),
    textMuted: Color(0xFF5B6F6C),
    border: Color(0xFFDCE8E6),
    borderStrong: Color(0xFFC0D6D3),
    sage: Color(0xFFA1C5C0),
    accent: Color(0xFF0F8A67),
    accentHover: Color(0xFF0B7053),
    accentSoft: Color(0x1F10B981),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
  );

  static const dark = InkflyColors(
    bg: Color(0xFF070D0C),
    bgElev: Color(0xFF0D1716),
    bgSoft: Color(0xFF12211F),
    text: Color(0xFFE4F2EF),
    textMuted: Color(0xFF8EA9A4),
    border: Color(0xFF1B322F),
    borderStrong: Color(0xFF274A45),
    sage: Color(0xFFA1C5C0),
    accent: Color(0xFF10B981),
    accentHover: Color(0xFF34D399),
    accentSoft: Color(0x2910B981),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
  );

  static InkflyColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// 轻量双语文案:Inkfly 页面的新文案集中在 UI 骨架里,不扩写全局 ARB。
@immutable
class InkflyStrings {
  const InkflyStrings({required this.zh, required this.en});

  final String zh;
  final String en;

  String of(BuildContext context) => Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
}

/// 全家桶站点元数据。URL 保持主站原样(包括清澜工作群的 `#group`)。
@immutable
class InkflySite {
  const InkflySite({
    required this.id,
    required this.title,
    required this.shortTitle,
    required this.subtitle,
    required this.url,
  });

  final String id;
  final InkflyStrings title;
  final InkflyStrings shortTitle;
  final InkflyStrings subtitle;
  final String url;

  Uri get uri => Uri.parse(url);
  String get host => uri.host;

  static const workGroup = InkflySite(
    id: 'group',
    title: InkflyStrings(zh: '工作群 & 清澜', en: 'Work Group & Qinglan'),
    shortTitle: InkflyStrings(zh: '工作群', en: 'Group'),
    subtitle: InkflyStrings(zh: 'AI 工作群 · 清澜 V2', en: 'AI group · Qinglan V2'),
    url: 'https://ql.inkfly.icu/#group',
  );

  static const library = InkflySite(
    id: 'library',
    title: InkflyStrings(zh: '书库 & 导图', en: 'Library & Mindmap'),
    shortTitle: InkflyStrings(zh: '书库', en: 'Library'),
    subtitle: InkflyStrings(zh: '传书、阅读与导图', en: 'Books, uploads and mindmaps'),
    url: 'https://read.inkfly.icu/',
  );

  static const audiobooks = InkflySite(
    id: 'audiobooks',
    title: InkflyStrings(zh: '有声书工作室', en: 'Audiobook Studio'),
    shortTitle: InkflyStrings(zh: '有声书', en: 'Audio'),
    subtitle: InkflyStrings(zh: '配音与有声书制作', en: 'Narration and audiobook studio'),
    url: 'https://inkfly.icu/tts/',
  );

  static const home = InkflySite(
    id: 'home',
    title: InkflyStrings(zh: 'Inkfly 主站', en: 'Inkfly Home'),
    shortTitle: InkflyStrings(zh: '主站', en: 'Home'),
    subtitle: InkflyStrings(zh: '主站与节点监控', en: 'Home and node monitoring'),
    url: 'https://inkfly.icu/',
  );

  static const values = <InkflySite>[home, workGroup, library, audiobooks];
}

/// 暗色极客微网格。只压在页面背景上,不拦截输入,也不覆盖内容。
class InkflyGridBackdrop extends StatelessWidget {
  const InkflyGridBackdrop({super.key, required this.child, this.opacity = 0.16});

  final Widget child;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    // 明暗切换时保留同一棵子树，避免销毁已加载的 WebView。
    final colors = InkflyColors.of(context);
    return CustomPaint(
      painter: Theme.of(context).brightness == Brightness.dark
          ? InkflyGridPainter(color: colors.borderStrong, opacity: opacity)
          : null,
      child: child,
    );
  }
}

class InkflyGridPainter extends CustomPainter {
  const InkflyGridPainter({required this.color, this.step = 32.0, this.opacity = 0.16});

  final Color color;
  final double step;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || step <= 0 || opacity <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..strokeWidth = 0.5;
    for (var x = 0.0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant InkflyGridPainter old) =>
      old.color != color || old.step != step || old.opacity != opacity;
}
// ~ Inkfly
