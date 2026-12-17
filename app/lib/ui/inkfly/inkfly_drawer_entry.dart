import 'package:flutter/material.dart';

import '../common/status_dot.dart';
import '../theme/theme.dart';
import 'inkfly_tokens.dart';

/// 抽屉里的 Inkfly 空间入口:与 CompanionDrawerRow 同一行高、同一网格和
/// 同一按压反馈,放在搜索栏下方、所有会话列表和筛选之上。
class InkflySpaceDrawerRow extends StatelessWidget {
  const InkflySpaceDrawerRow({super.key, required this.onTap});

  final VoidCallback onTap;

  static const _title = InkflyStrings(zh: 'Inkfly 空间', en: 'Inkfly Space');
  static const _note = InkflyStrings(zh: '全家桶', en: 'Hub');

  @override
  Widget build(BuildContext context) {
    final l10nTitle = _title.of(context);
    final l10nNote = _note.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final shape = Squircle.border(AppShape.md);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      child: Semantics(
        button: true,
        label: '$l10nTitle · $l10nNote',
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10nTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          height: 1.4,
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Padding(
                      padding: EdgeInsets.only(right: 7),
                      child: StatusDot(tone: StatusTone.ok, size: 6),
                    ),
                    Text(
                      l10nNote,
                      maxLines: 1,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.textTertiary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
// ~ Inkfly
