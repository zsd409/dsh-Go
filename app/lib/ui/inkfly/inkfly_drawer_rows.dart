import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../inkfly/inkfly_cloud_state.dart';
import '../common/status_dot.dart';
import '../theme/theme.dart';
import 'inkfly_tokens.dart';

/// The drawer's native Inkfly entries: same 44dp grid, press feedback and
/// trailing note rhythm as CompanionDrawerRow.
class InkflyMascotDrawerRow extends StatelessWidget {
  const InkflyMascotDrawerRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _InkflyDrawerRow(
      title: const InkflyStrings(zh: '月夜魔女猫', en: 'Moonlit Witch Cat').of(context),
      note: const InkflyStrings(zh: '沉浸', en: 'Live').of(context),
      onTap: onTap,
    );
  }
}

class InkflyGroupDrawerRow extends ConsumerWidget {
  const InkflyGroupDrawerRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(inkflyCloudProvider.select((state) => state.unreadCount));
    return _InkflyDrawerRow(
      title: const InkflyStrings(zh: 'AI 工作群', en: 'AI Work Group').of(context),
      note: const InkflyStrings(zh: '群聊', en: 'Group').of(context),
      unread: unread,
      onTap: onTap,
    );
  }
}

class InkflyFilesDrawerRow extends StatelessWidget {
  const InkflyFilesDrawerRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _InkflyDrawerRow(
      title: const InkflyStrings(zh: '文件柜', en: 'File cabinet').of(context),
      note: const InkflyStrings(zh: '文件', en: 'Files').of(context),
      onTap: onTap,
    );
  }
}

class _InkflyDrawerRow extends StatelessWidget {
  const _InkflyDrawerRow({
    required this.title,
    required this.note,
    required this.onTap,
    this.unread = 0,
  });

  final String title;
  final String note;
  final VoidCallback onTap;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final shape = Squircle.border(AppShape.md);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      child: Semantics(
        button: true,
        label: unread > 0 ? '$title · $note · $unread' : '$title · $note',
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
                        title,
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
                    if (unread > 0)
                      Container(
                        key: const ValueKey('inkfly-drawer-unread'),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: colors.danger, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(right: 7),
                        child: StatusDot(tone: StatusTone.ok, size: 6),
                      ),
                    if (unread > 0) const SizedBox(width: 6),
                    Text(
                      note,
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
