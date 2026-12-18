import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../inkfly/inkfly_cloud_state.dart';
import '../../inkfly/inkfly_files_state.dart';
import '../common/pressable.dart';
import '../shell/page_frame.dart' show AppPage, GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'inkfly_account_page.dart';
import 'inkfly_tokens.dart';
import 'inkfly_widgets.dart';

enum _FileMenuAction { open, share, delete }

/// A/B node files and the main site file library.
class InkflyFilesPage extends ConsumerStatefulWidget {
  const InkflyFilesPage({super.key});

  @override
  ConsumerState<InkflyFilesPage> createState() => _InkflyFilesPageState();
}

class _InkflyFilesPageState extends ConsumerState<InkflyFilesPage> {
  late final AppLifecycleListener _lifecycle;
  bool _uploading = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshVisible());
  }

  void _refreshVisible() {
    if (!mounted || _uploading || ModalRoute.of(context)?.isCurrent != true) return;
    if (ref.read(inkflyCloudProvider).hasAuthCookie) {
      unawaited(ref.read(inkflyFilesProvider.notifier).refresh());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openAccount() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const InkflyAccountPage()));
    if (mounted && ref.read(inkflyCloudProvider).hasAuthCookie) await ref.read(inkflyFilesProvider.notifier).refresh();
  }

  Future<void> _openVault([InkflyFileItem? item]) async {
    await openInkflySite(
      context,
      ref,
      InkflySite.home,
      fragment: item == null ? '/files' : Uri.parse(item.url).fragment,
    );
    if (mounted && ref.read(inkflyCloudProvider).hasAuthCookie) await ref.read(inkflyFilesProvider.notifier).refresh();
  }

  Future<void> _upload() async {
    if (_uploading) return;
    if (!ref.read(inkflyCloudProvider).hasAuthCookie) {
      _openAccount();
      return;
    }
    final filter = ref.read(inkflyFilesProvider).filter;
    final node = switch (filter) {
      InkflyFileFilter.a => InkflyFileNode.a,
      InkflyFileFilter.b => InkflyFileNode.b,
      InkflyFileFilter.vault => InkflyFileNode.vault,
      InkflyFileFilter.all => await showDialog<InkflyFileNode>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(const InkflyStrings(zh: '上传到', en: 'Upload to').of(context)),
          children: [
            for (final target in InkflyFileNode.values)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, target),
                child: Text(
                  target == InkflyFileNode.vault ? InkflySite.home.title.of(context) : target.name.toUpperCase(),
                ),
              ),
          ],
        ),
      ),
    };
    if (!mounted || node == null) return;
    if (node == InkflyFileNode.vault) return _openVault();
    setState(() => _uploading = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Directory? staging;
    try {
      final picked = await FilePicker.pickFile();
      if (!mounted || picked == null) return;
      final path = picked.path;
      final File upload;
      if (path != null) {
        upload = File(path);
      } else {
        final root = await getTemporaryDirectory();
        staging = await root.createTemp('inkfly-upload-');
        upload = File.fromUri(staging.uri.resolve('upload'));
        final sink = upload.openWrite();
        try {
          await sink.addStream(picked.readAsByteStream());
        } finally {
          await sink.close();
        }
      }
      if (!mounted || !ref.read(inkflyCloudProvider).hasAuthCookie) return;
      await ref.read(inkflyFilesProvider.notifier).uploadFile(upload, node: node, name: picked.name);
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            InkflyStrings(
              zh: '已上传到节点 ${node.name.toUpperCase()}',
              en: 'Uploaded to node ${node.name.toUpperCase()}',
            ).of(context),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      try {
        await staging?.delete(recursive: true);
      } on FileSystemException {
        // Cleanup must not replace the upload result.
      }
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _download(InkflyFileItem item) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final result = await ref.read(inkflyFilesProvider.notifier).downloadAndSave(item);
      if (!mounted) return;
      if (result == null) return;
      final message = result.chosenPlace
          ? const InkflyStrings(zh: '文件已保存', en: 'File saved').of(context)
          : InkflyStrings(zh: '已保存到 ${result.location}', en: 'Saved to ${result.location}').of(context);
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    }
  }

  Future<void> _openFile(InkflyFileItem item) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyFilesProvider.notifier).downloadAndOpen(item);
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    }
  }

  Future<void> _shareFile(InkflyFileItem item) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(inkflyFilesProvider.notifier).downloadAndShare(item);
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    }
  }

  Future<void> _deleteFile(InkflyFileItem item) async {
    if (_deleting) return;
    _deleting = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(const InkflyStrings(zh: '删除文件？', en: 'Delete file?').of(dialog)),
          content: Text(
            InkflyStrings(
              zh: item.node == InkflyFileNode.vault
                  ? '将从 Inkfly 主站永久删除「${item.name}」，分享链接也会失效。'
                  : '将从文件柜永久删除「${item.name}」。',
              en: item.node == InkflyFileNode.vault
                  ? 'Permanently delete ${item.name} from Inkfly and invalidate its share link?'
                  : 'This permanently removes "${item.name}" from the cabinet.',
            ).of(dialog),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(const InkflyStrings(zh: '取消', en: 'Cancel').of(dialog)),
            ),
            FilledButton(
              key: const ValueKey('inkfly-delete-confirm'),
              style: FilledButton.styleFrom(backgroundColor: InkflyColors.of(dialog).danger),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(const InkflyStrings(zh: '删除', en: 'Delete').of(dialog)),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || !ref.read(inkflyCloudProvider).hasAuthCookie) return;
      await ref.read(inkflyFilesProvider.notifier).deleteFile(item);
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(const InkflyStrings(zh: '文件已删除', en: 'File deleted').of(context)),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(SnackBar(content: Text(inkflyErrorText(error, context))));
    } finally {
      _deleting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = InkflyColors.of(context);
    final cloud = ref.watch(inkflyCloudProvider);
    final files = ref.watch(inkflyFilesProvider);
    final loggedIn = cloud.hasAuthCookie;
    ref.listen<bool>(inkflyCloudProvider.select((state) => state.hasAuthCookie), (previous, next) {
      if (next && previous != true) unawaited(ref.read(inkflyFilesProvider.notifier).refresh());
    });
    final space = files.space.value;
    final listing = files.listing;
    final missing = listing.value?.missingSource;
    final labelAll = const InkflyStrings(zh: '全部', en: 'All').of(context);
    return AppPage(
      title: const InkflyStrings(zh: '文件柜', en: 'File cabinet').of(context),
      actions: [
        GlassIconButton(
          key: const ValueKey('inkfly-files-upload'),
          icon: AppIcons.uploadToHost,
          tooltip: const InkflyStrings(zh: '上传文件', en: 'Upload file').of(context),
          onPressed: _uploading ? null : () => unawaited(_upload()),
        ),
        GlassIconButton(
          key: const ValueKey('inkfly-files-refresh'),
          icon: AppIcons.refresh,
          tooltip: const InkflyStrings(zh: '刷新', en: 'Refresh').of(context),
          onPressed: () => unawaited(ref.read(inkflyFilesProvider.notifier).refresh()),
        ),
      ],
      slivers: [
        SliverList.list(
          children: [
            if (!loggedIn)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: InkflyLoginCard(onLogin: _openAccount),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    for (final filter in InkflyFileFilter.values) ...[
                      InkflyPill(
                        key: ValueKey('inkfly-files-filter-${filter.name}'),
                        label: switch (filter) {
                          InkflyFileFilter.all => labelAll,
                          InkflyFileFilter.vault => InkflySite.home.shortTitle.of(context),
                          InkflyFileFilter.a => 'A',
                          InkflyFileFilter.b => 'B',
                        },
                        selected: files.filter == filter,
                        onTap: () => unawaited(ref.read(inkflyFilesProvider.notifier).selectFilter(filter)),
                      ),
                      if (filter != InkflyFileFilter.values.last) const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              if (missing != null)
                TextButton(
                  onPressed: () => unawaited(ref.read(inkflyFilesProvider.notifier).refresh()),
                  child: Text(
                    InkflyStrings(zh: '$missing 文件加载失败，点此重试', en: '$missing files unavailable. Retry').of(context),
                  ),
                ),
              if (files.filter != InkflyFileFilter.vault)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _SpaceCard(space: space, colors: colors),
                ),
              if (listing.isLoading && files.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator(color: colors.accent)),
                )
              else if (listing.hasError && files.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: GlassSurface(
                    tier: GlassTier.card,
                    style: inkflyCardStyle(colors),
                    borderRadius: BorderRadius.circular(AppShape.md),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Column(
                      children: [
                        Text(
                          inkflyErrorText(listing.error!, context),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textMuted),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => unawaited(ref.read(inkflyFilesProvider.notifier).refresh()),
                          child: Text(const InkflyStrings(zh: '重试', en: 'Retry').of(context)),
                        ),
                      ],
                    ),
                  ),
                )
              else if (files.items.isEmpty && missing == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                  child: Column(
                    children: [
                      Icon(AppIcons.folderOpen, size: 34, color: colors.textMuted),
                      const SizedBox(height: 8),
                      Text(
                        const InkflyStrings(zh: '文件柜还是空的', en: 'The cabinet is empty').of(context),
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        const InkflyStrings(
                          zh: '点右上角上传第一个文件。',
                          en: 'Upload the first file from the top right.',
                        ).of(context),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: Column(
                    children: [
                      for (final item in files.items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _FileCard(
                            item: item,
                            colors: colors,
                            progress: files.downloadFor(item),
                            onDownload: () => unawaited(_download(item)),
                            onOpen: () => unawaited(item.locked ? _openVault(item) : _openFile(item)),
                            onShare: () => unawaited(_shareFile(item)),
                            onDelete: () => unawaited(_deleteFile(item)),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

class _SpaceCard extends StatelessWidget {
  const _SpaceCard({required this.space, required this.colors});

  final InkflyFileSpace? space;
  final InkflyColors colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final current = space;
    final ratio = current == null || current.total <= 0
        ? 0.0
        : (current.used / current.total).clamp(0.0, 1.0).toDouble();
    return GlassSurface(
      key: const ValueKey('inkfly-files-space'),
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
                const InkflyStrings(zh: 'A/B 存储空间', en: 'A/B storage').of(context),
                style: textTheme.labelSmall?.copyWith(color: colors.textMuted),
              ),
              const Spacer(),
              Text(
                current == null ? '—' : '${inkflyFormatBytes(current.used)} / ${inkflyFormatBytes(current.total)}',
                key: const ValueKey('inkfly-files-space-text'),
                style: textTheme.labelSmall?.copyWith(color: colors.text, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.item,
    required this.colors,
    required this.progress,
    required this.onDownload,
    required this.onOpen,
    required this.onShare,
    required this.onDelete,
  });

  final InkflyFileItem item;
  final InkflyColors colors;
  final InkflyDownloadProgress? progress;
  final VoidCallback onDownload;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final download = progress;
    final busy = download != null;
    final total = download?.total;
    final ratio = total != null && total > 0 ? (download!.received / total).clamp(0.0, 1.0).toDouble() : null;
    return GlassSurface(
      key: ValueKey('inkfly-file-${item.node.name}-${item.name}'),
      tier: GlassTier.card,
      style: inkflyCardStyle(colors),
      borderRadius: BorderRadius.circular(AppShape.md),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
                child: Icon(_iconForFile(item.name), size: 18, color: colors.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(color: colors.text, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          inkflyFormatBytes(item.size),
                          style: textTheme.labelSmall?.copyWith(color: colors.textMuted),
                        ),
                        Text(' · ', style: textTheme.labelSmall?.copyWith(color: colors.textMuted)),
                        Flexible(
                          child: Text(
                            inkflyDateOf(item.mtime),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(color: colors.textMuted),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: colors.accentSoft, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            item.node == InkflyFileNode.vault
                                ? InkflySite.home.shortTitle.of(context)
                                : '${item.node.name.toUpperCase()} 节点',
                            style: textTheme.labelSmall?.copyWith(color: colors.accent, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (item.locked)
                TextButton(
                  onPressed: onOpen,
                  child: Text(const InkflyStrings(zh: '主站解锁', en: 'Unlock').of(context)),
                )
              else
                Pressable(
                  key: ValueKey('inkfly-file-download-${item.name}'),
                  onTap: busy ? null : onDownload,
                  scale: 0.94,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
                    child: busy
                        ? Padding(
                            padding: const EdgeInsets.all(9),
                            child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
                          )
                        : Icon(AppIcons.download, size: 17, color: colors.accent),
                  ),
                ),
              PopupMenuButton<_FileMenuAction>(
                key: ValueKey('inkfly-file-menu-${item.name}'),
                icon: Icon(AppIcons.more, size: 18, color: colors.textMuted),
                tooltip: const InkflyStrings(zh: '更多操作', en: 'More actions').of(context),
                onSelected: (action) {
                  switch (action) {
                    case _FileMenuAction.open:
                      onOpen();
                    case _FileMenuAction.share:
                      onShare();
                    case _FileMenuAction.delete:
                      onDelete();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: ValueKey('inkfly-file-open-${item.name}'),
                    value: _FileMenuAction.open,
                    child: Text(const InkflyStrings(zh: '打开', en: 'Open').of(context)),
                  ),
                  if (!item.locked)
                    PopupMenuItem(
                      key: ValueKey('inkfly-file-share-${item.name}'),
                      value: _FileMenuAction.share,
                      child: Text(const InkflyStrings(zh: '系统分享', en: 'Share').of(context)),
                    ),
                  PopupMenuItem(
                    key: ValueKey('inkfly-file-delete-${item.name}'),
                    value: _FileMenuAction.delete,
                    child: Text(
                      const InkflyStrings(zh: '删除', en: 'Delete').of(context),
                      style: TextStyle(color: colors.danger),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (busy)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 4,
                      backgroundColor: colors.border,
                      valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      ratio == null
                          ? '${const InkflyStrings(zh: '下载中', en: 'Downloading').of(context)} ${inkflyFormatBytes(download.received)}'
                          : '${(ratio * 100).round()}%',
                      key: ValueKey('inkfly-file-progress-${item.name}'),
                      style: textTheme.labelSmall?.copyWith(color: colors.textMuted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

IconData _iconForFile(String name) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot < 0 ? '' : lower.substring(dot + 1);
  return switch (ext) {
    'pdf' => AppIcons.pdf,
    'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' || 'svg' || 'heic' => AppIcons.image,
    'mp4' || 'mov' || 'mkv' || 'webm' || 'avi' => AppIcons.videoFile,
    'mp3' || 'wav' || 'flac' || 'm4a' || 'ogg' || 'aac' => AppIcons.audioFile,
    'zip' || 'rar' || '7z' || 'tar' || 'gz' => AppIcons.zip,
    'xls' || 'xlsx' || 'csv' => AppIcons.spreadsheet,
    'ppt' || 'pptx' => AppIcons.slides,
    'txt' || 'md' || 'doc' || 'docx' => AppIcons.document,
    'dart' || 'js' || 'ts' || 'py' || 'json' || 'yaml' || 'yml' || 'html' || 'css' => AppIcons.code,
    _ => AppIcons.file,
  };
}
// ~ Inkfly
