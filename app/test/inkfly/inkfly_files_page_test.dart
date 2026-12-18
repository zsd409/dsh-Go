import 'dart:async';
import 'dart:io';

import 'package:dsh_app/inkfly/inkfly_cloud_state.dart';
import 'package:dsh_app/inkfly/inkfly_files_state.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/state/hosts_state.dart' show secretStoreProvider;
import 'package:dsh_app/ui/inkfly/inkfly_account_page.dart';
import 'package:dsh_app/ui/inkfly/inkfly_files_page.dart';
import 'package:dsh_app/ui/shell/page_frame.dart' show GlassIconButton;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'inkfly_test_support.dart';

class _TestPicker extends FilePickerPlatform {
  _TestPicker([this.file]);

  final PlatformFile? file;
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.uri, this.xFile);

  @override
  final Uri uri;
  @override
  final XFile xFile;
  @override
  String get name => 'picked.txt';
  @override
  int? lengthSync() => null;
  @override
  Future<int> length() => xFile.length();
  @override
  Future<Uint8List> readAsBytes() => xFile.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => xFile.openRead();
}

class _UploadCapture extends FakeInkflyFiles {
  _UploadCapture() : super(_filesState());

  late Completer<String> contents;

  @override
  Future<void> uploadFile(File file, {required InkflyFileNode node, String? name}) async {
    contents.complete(file.readAsStringSync());
    await super.uploadFile(file, node: node, name: name);
  }
}

const _fileA = InkflyFileItem(name: '报告.pdf', size: 2048, mtime: 1700000000, node: InkflyFileNode.a, url: '/a');
const _fileB = InkflyFileItem(name: '录音.mp3', size: 4096, mtime: 1700000100, node: InkflyFileNode.b, url: '/b');

InkflyFilesState _filesState() => const InkflyFilesState(
  filter: InkflyFileFilter.all,
  listing: AsyncData<InkflyFileListing?>(InkflyFileListing(items: [_fileA, _fileB], a: 0, b: 1, bOnline: true)),
  space: AsyncData<InkflyFileSpace?>(
    InkflyFileSpace(total: 1024 * 1024 * 100, used: 1024 * 1024 * 50, free: 1024 * 1024 * 50, a: null, b: null),
  ),
);

Future<void> _pumpFiles(
  WidgetTester tester, {
  required FakeInkflyCloud cloud,
  required FakeInkflyFiles files,
  required MemorySecretStore store,
}) async {
  tester.view.physicalSize = const Size(430, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    inkflyTestApp(
      home: const InkflyFilesPage(),
      overrides: [
        secretStoreProvider.overrideWithValue(store),
        inkflyCloudProvider.overrideWith(() => cloud),
        inkflyFilesProvider.overrideWith(() => files),
      ],
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('all sources offer an upload destination and reload after backgrounding', (tester) async {
    final files = FakeInkflyFiles(_filesState());
    await _pumpFiles(
      tester,
      cloud: FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true)),
      files: files,
      store: MemorySecretStore(),
    );
    final before = files.refreshCalls;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(files.refreshCalls, greaterThan(before));
    await tester.tap(find.byKey(const ValueKey('inkfly-files-upload')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SimpleDialogOption, 'Inkfly 主站'), findsOneWidget);
    expect(find.byType(SimpleDialogOption), findsNWidgets(3));
    Navigator.pop(tester.element(find.byType(SimpleDialog)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inkfly-files-filter-vault')));
    await tester.pump();
    expect(files.filters.last, InkflyFileFilter.vault);
    expect(files.uploads, isEmpty);
  });

  for (final localPath in [true, false]) {
    testWidgets('uploads a picker result with ${localPath ? 'a local path' : 'bytes only'}', (tester) async {
      final root = Directory.systemTemp.createTempSync('inkfly-picker-test-');
      final sample = File.fromUri(root.uri.resolve('source.txt'))..writeAsStringSync('path contents');
      final originalPicker = FilePickerPlatform.instance;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (_) async => root.path);
      FilePickerPlatform.instance = _TestPicker(
        localPath
            ? _PickedFile(sample.uri, XFile(sample.path))
            : _PickedFile(Uri.parse('content://picker/file'), XFile.fromData(Uint8List.fromList([97, 98]))),
      );
      addTearDown(() async {
        FilePickerPlatform.instance = originalPicker;
        messenger.setMockMethodCallHandler(paths, null);
        await root.delete(recursive: true);
      });

      final files = _UploadCapture();
      await _pumpFiles(
        tester,
        cloud: FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true)),
        files: files,
        store: MemorySecretStore(),
      );
      await tester.tap(find.byKey(const ValueKey('inkfly-files-filter-b')));
      await tester.pump();
      final upload = tester.widget<GlassIconButton>(find.byKey(const ValueKey('inkfly-files-upload')));
      await tester.runAsync(() async {
        files.contents = Completer<String>();
        upload.onPressed!();
        expect(await files.contents.future.timeout(const Duration(seconds: 3)), localPath ? 'path contents' : 'ab');
      });
      expect(files.uploads.single, (name: 'picked.txt', node: InkflyFileNode.b));
      expect(sample.readAsStringSync(), 'path contents');
    });
  }

  testWidgets('renders files, space, filters and saves through the controller', (tester) async {
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final files = FakeInkflyFiles(_filesState())..saveResult = (location: 'Download/DSH-Go/报告.pdf', chosenPlace: false);
    await _pumpFiles(tester, cloud: cloud, files: files, store: store);

    expect(find.byType(InkflyFilesPage), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-files-upload')), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-files-refresh')), findsOneWidget);
    expect(find.text('报告.pdf'), findsOneWidget);
    expect(find.text('录音.mp3'), findsOneWidget);
    expect(find.text('A 节点'), findsOneWidget);
    expect(find.text('B 节点'), findsOneWidget);
    expect(find.byKey(const ValueKey('inkfly-files-space')), findsOneWidget);
    expect(find.textContaining('MB'), findsWidgets);
    expect(files.refreshCalls, greaterThanOrEqualTo(1));

    await tester.tap(find.byKey(const ValueKey('inkfly-files-filter-b')));
    await tester.pump();
    expect(files.filters.last, InkflyFileFilter.b);

    await tester.tap(find.byKey(const ValueKey('inkfly-file-download-报告.pdf')));
    await tester.pump();
    await tester.pump();
    expect(files.saved, [_fileA]);
    expect(find.textContaining('Download/DSH-Go/报告.pdf'), findsOneWidget);

    final before = files.refreshCalls;
    await tester.tap(find.byKey(const ValueKey('inkfly-files-refresh')));
    await tester.pump();
    expect(files.refreshCalls, greaterThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('download shows live progress and reports a chosen place', (tester) async {
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final files = FakeInkflyFiles(_filesState())
      ..progressToPublish = (item: _fileA, received: 2, total: 4)
      ..saveGate = Completer<void>()
      ..saveResult = (location: 'file://mock/report.pdf', chosenPlace: true);
    await _pumpFiles(tester, cloud: cloud, files: files, store: store);

    await tester.tap(find.byKey(const ValueKey('inkfly-file-download-报告.pdf')));
    await tester.pump();
    expect(find.byKey(const ValueKey('inkfly-file-progress-报告.pdf')), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    files.saveGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('inkfly-file-progress-报告.pdf')), findsNothing);
    expect(find.text('文件已保存'), findsOneWidget);
    expect(files.saved, [_fileA]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more menu opens, shares and deletes after confirmation', (tester) async {
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: true));
    final files = FakeInkflyFiles(_filesState());
    await _pumpFiles(tester, cloud: cloud, files: files, store: store);

    await tester.tap(find.byKey(const ValueKey('inkfly-file-menu-报告.pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inkfly-file-open-报告.pdf')));
    await tester.pumpAndSettle();
    expect(files.opened, [_fileA]);

    await tester.tap(find.byKey(const ValueKey('inkfly-file-menu-录音.mp3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inkfly-file-share-录音.mp3')));
    await tester.pumpAndSettle();
    expect(files.shared, [_fileB]);

    await tester.tap(find.byKey(const ValueKey('inkfly-file-menu-报告.pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inkfly-file-delete-报告.pdf')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inkfly-delete-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inkfly-delete-confirm')));
    await tester.pump();
    await tester.pump();
    expect(files.deleted, [_fileA]);
    expect(find.text('文件已删除'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('upload button cancels cleanly and signed-out state shows login guide', (tester) async {
    final store = MemorySecretStore();
    final cloud = FakeInkflyCloud(inkflyCloudState(hasAuthCookie: false));
    final files = FakeInkflyFiles(_filesState());
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _TestPicker();
    addTearDown(() => FilePickerPlatform.instance = original);
    await _pumpFiles(tester, cloud: cloud, files: files, store: store);

    expect(find.byKey(const ValueKey('inkfly-login-guide')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inkfly-login-guide-action')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflyAccountPage), findsOneWidget);

    await Navigator.of(tester.element(find.byType(InkflyAccountPage))).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(InkflyFilesPage), findsOneWidget);

    // Signed out upload routes to the account page instead of invoking the picker.
    await tester.tap(find.byKey(const ValueKey('inkfly-files-upload')));
    await tester.pumpAndSettle();
    expect(find.byType(InkflyAccountPage), findsOneWidget);
    expect(files.uploads, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
// ~ Inkfly
