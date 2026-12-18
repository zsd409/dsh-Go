import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../state/artifacts.dart';
import 'inkfly_cloud_client.dart';
import 'inkfly_files_models.dart';

export 'inkfly_files_models.dart';

final inkflyFilesProvider = NotifierProvider<InkflyFilesController, InkflyFilesState>(InkflyFilesController.new);

typedef InkflySaveResult = ({String location, bool chosenPlace});
typedef InkflyDownloadProgress = ({InkflyFileItem item, int received, int? total});

class InkflyFilesState {
  const InkflyFilesState({
    this.filter = InkflyFileFilter.all,
    this.listing = const AsyncData(null),
    this.space = const AsyncData(null),
    this.downloads = const {},
  });

  final InkflyFileFilter filter;
  final AsyncValue<InkflyFileListing?> listing;
  final AsyncValue<InkflyFileSpace?> space;
  final Map<int, InkflyDownloadProgress> downloads;

  List<InkflyFileItem> get items => listing.value?.items ?? const [];

  InkflyDownloadProgress? downloadFor(InkflyFileItem item) => downloads.values
      .where(
        (entry) => entry.item.name == item.name && entry.item.node == item.node && entry.item.vaultId == item.vaultId,
      )
      .firstOrNull;

  InkflyFilesState _copy({
    InkflyFileFilter? filter,
    AsyncValue<InkflyFileListing?>? listing,
    AsyncValue<InkflyFileSpace?>? space,
    Map<int, InkflyDownloadProgress>? downloads,
  }) => InkflyFilesState(
    filter: filter ?? this.filter,
    listing: listing ?? this.listing,
    space: space ?? this.space,
    downloads: downloads ?? this.downloads,
  );
}

class InkflyFilesController extends Notifier<InkflyFilesState> {
  InkflyFilesController({Future<Directory> Function()? temporaryDirectory, this._share})
    : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  final Future<Directory> Function() _temporaryDirectory;
  final Future<ShareResult> Function(ShareParams)? _share;
  int _generation = 0;
  int _listRequest = 0;
  int _downloadId = 0;

  @override
  InkflyFilesState build() {
    ref.onDispose(() => _generation++);
    return const InkflyFilesState();
  }

  Future<void> selectFilter(InkflyFileFilter filter) {
    state = state._copy(filter: filter);
    return refresh();
  }

  Future<void> refresh() async {
    final api = ref.read(inkflyCloudClientProvider);
    final filter = state.filter;
    final request = ++_listRequest;
    final generation = _generation;
    state = state._copy(listing: const AsyncLoading(), space: const AsyncLoading());

    final (listing, space) = await (
      AsyncValue.guard<InkflyFileListing?>(() => api.listFiles(filter)),
      AsyncValue.guard<InkflyFileSpace?>(() async => filter == InkflyFileFilter.vault ? null : api.fetchFileSpace()),
    ).wait;
    if (generation == _generation && request == _listRequest) {
      state = state._copy(listing: listing, space: space);
    }
  }

  Future<InkflySaveResult?> downloadAndSave(InkflyFileItem item) async {
    final channel = ref.read(filesChannelProvider);
    try {
      return await _download(item, (file, mime) async {
        final where = await channel.saveToDownloads(file.path, name: item.name, mime: mime);
        return (location: where, chosenPlace: savedInChosenPlace(where));
      });
    } catch (error) {
      if (saveWindowDismissed(error)) return null;
      rethrow;
    }
  }

  Future<void> downloadAndOpen(InkflyFileItem item) async {
    final channel = ref.read(filesChannelProvider);
    await _download(item, (file, mime) => channel.open(file.path, name: item.name, mime: mime));
  }

  Future<void> downloadAndShare(InkflyFileItem item) async {
    final share = _share ?? SharePlus.instance.share;
    await _download(
      item,
      (file, mime) => share(
        ShareParams(
          files: [XFile(file.path, name: item.name, mimeType: mime)],
          fileNameOverrides: [item.name],
        ),
      ),
    );
  }

  Future<T?> _download<T>(InkflyFileItem item, Future<T> Function(File file, String mime) action) async {
    if (state.downloadFor(item) != null) return null;
    final api = ref.read(inkflyCloudClientProvider);
    final generation = _generation;
    final id = ++_downloadId;
    void progress(int received, int? total) {
      if (generation == _generation) {
        state = state._copy(
          downloads: Map.unmodifiable({...state.downloads, id: (item: item, received: received, total: total)}),
        );
      }
    }

    progress(0, null);
    Directory? directory;
    try {
      final root = await _temporaryDirectory();
      directory = await root.createTemp('inkfly-');
      if (generation != _generation) return null;
      final file = File.fromUri(directory.uri.resolve('download'));
      await api.downloadFile(item, file, onProgress: progress);
      if (generation != _generation) return null;
      return await action(file, mimeTypeOf(item.name));
    } finally {
      try {
        await directory?.delete(recursive: true);
      } on FileSystemException {
        // Cleanup must not replace the save result, including cancellation.
      } finally {
        if (generation == _generation) {
          state = state._copy(downloads: Map.unmodifiable({...state.downloads}..remove(id)));
        }
      }
    }
  }

  Future<void> uploadFile(File file, {required InkflyFileNode node, String? name}) async {
    final generation = _generation;
    await ref.read(inkflyCloudClientProvider).uploadFile(file, node: node, name: name);
    if (generation == _generation) await refresh();
  }

  Future<void> deleteFile(InkflyFileItem item) async {
    final generation = _generation;
    await ref.read(inkflyCloudClientProvider).deleteFile(item);
    if (generation == _generation) await refresh();
  }
}
// ~ Inkfly
