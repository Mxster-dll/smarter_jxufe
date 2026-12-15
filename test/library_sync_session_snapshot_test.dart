import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_controller.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_session_snapshot.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

import 'libsp_sync_test.dart' show FakeRemote, FakeStore;

void main() {
  test(
    'observer never creates a controller; account switch drops old outcome',
    () async {
      final directory = await Directory.systemTemp.createTemp('libsp-session-');
      addTearDown(() => directory.delete(recursive: true));
      final kernel = await AppKernel.open(dataDir: directory.path);
      addTearDown(kernel.close);
      final observer = LibspSessionObserver();
      var account = 'synthetic-A';
      var created = 0;
      Completer<LibspSyncService>? pending;
      final service = LibspSyncService(
        remote: FakeRemote(),
        store: FakeStore(),
        newId: () => 'fixture',
      );
      final prefs = LibspSyncPrefsStore();
      addTearDown(prefs.dispose);
      final container = ProviderContainer(
        observers: [observer],
        overrides: [
          libspSyncControllerProvider.overrideWith((ref) {
            created++;
            return LibspSyncController(
              service: (_) async =>
                  pending == null ? service : await pending.future,
              prefs: prefs,
              gate: const LibspSyncGate(),
              account: () => account,
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      expect(observer.snapshot(), isNull);
      expect(created, 0);

      final controller = container.read(libspSyncControllerProvider);
      await controller.watchAccount(account);
      expect(observer.snapshot()?.status, LibspSyncStatus.idle);
      await controller.restoreFromCloud(
        expectedAccount: account,
        expectedSnapshotId: 'missing',
      );
      expect(observer.snapshot()?.outcome, LibspSessionOutcome.restoreBlocked);
      await controller.clearCloud(expectedAccount: account);
      expect(observer.snapshot()?.outcome, LibspSessionOutcome.cleared);

      pending = Completer<LibspSyncService>();
      final restore = controller.restoreFromCloud(
        expectedAccount: account,
        expectedSnapshotId: 'missing',
      );
      expect(observer.snapshot()?.busy, isTrue);
      account = 'synthetic-B';
      await controller.watchAccount(account);
      expect(observer.snapshot()?.busy, isTrue);
      expect(observer.snapshot()?.status, LibspSyncStatus.idle);
      expect(observer.snapshot()?.outcome, isNull);
      pending.completeError(StateError('private-old-account-error'));
      await restore;
      expect(observer.snapshot()?.busy, isFalse);
      expect(observer.snapshot()?.outcome, isNull);

      pending = Completer<LibspSyncService>();
      final failed = controller.restoreFromCloud(
        expectedAccount: account,
        expectedSnapshotId: 'missing',
      );
      pending.completeError(StateError('private-token'));
      await failed;
      expect(controller.message, contains('private-token'));
      expect(observer.snapshot()?.toJson(), {
        'scope': 'gui_current_account',
        'hasAccount': true,
        'busy': false,
        'status': 'failed',
        'outcome': 'restoreFailed',
      });
    },
  );

  test('IPC decoding keeps only fixed fields and rejects arbitrary codes', () {
    final reply = <String, Object?>{
      'scope': 'gui_current_account',
      'hasAccount': true,
      'busy': false,
      'status': 'failed',
      'outcome': 'clearFailed',
      'message': 'private-token',
    };
    expect(
      LibspSessionSnapshot.fromJson(reply)?.toJson(),
      isNot(contains('message')),
    );
    reply['outcome'] = 'private-token';
    expect(LibspSessionSnapshot.fromJson(reply), isNull);
  });

  test(
    'Windows CLI requests GUI session before touching locked Hive',
    () async {
      final config = File('.dart_tool/package_config.json').absolute;
      final packages =
          (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
      final flutterTest = packages.cast<Map>().singleWhere(
        (package) => package['name'] == 'flutter_test',
      );
      final flutter = Directory.fromUri(
        config.uri.resolve(flutterTest['rootUri'] as String),
      ).parent.parent.path;
      final dart = p.join(
        flutter,
        'bin',
        'cache',
        'dart-sdk',
        'bin',
        'dart.exe',
      );
      final directory = await Directory.systemTemp.createTemp('libsp-ipc-');
      addTearDown(() => directory.delete(recursive: true));
      final localAppData = p.join(directory.path, 'local');
      final executable = p.join(directory.path, 'sjxufe.dill');
      final build = await Process.run(
        dart,
        ['compile', 'kernel', '-o', executable, 'bin/sjxufe.dart'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(build.exitCode, 0, reason: '${build.stdout}\n${build.stderr}');

      final kernel = await AppKernel.open(
        dataDir: p.join(directory.path, 'data'),
      );
      addTearDown(kernel.close);
      await kernel.libspSyncStorage();
      LibspSessionSnapshot? snapshot = const LibspSessionSnapshot(
        hasAccount: true,
        busy: true,
        status: LibspSyncStatus.running,
        outcome: null,
      );
      var requests = 0;
      final host = await DesktopThemeHost.start(
        kernel,
        localAppData: localAppData,
        librarySyncSnapshot: () {
          requests++;
          return snapshot;
        },
      );
      expect(host, isNotNull);
      addTearDown(host!.close);
      Future<Map> read() async {
        final result = await Process.run(
          dart,
          [
            executable,
            'library-sync',
            'local-status',
            '--cached',
            '--account',
            'synthetic-other',
            '--data-dir',
            kernel.dataDir,
          ],
          environment: {'LOCALAPPDATA': localAppData},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, isNot(contains('synthetic-other')));
        return (jsonDecode(result.stdout as String) as Map)['data'] as Map;
      }

      final busy = await read();
      expect(requests, 1);
      expect(busy['localStatusUnavailable'], 'local_data_busy');
      expect(busy['comparisonAccountScope'], 'requested_account');
      expect(busy['localChangesSinceVerifiedUpload'], 'unknown');
      expect(busy['guiActions'], {
        'toggleAutomaticSync': false,
        'upload': false,
        'restore': false,
        'clear': false,
      });
      expect(busy['guiCurrentAccount']['session'], snapshot.toJson());
      snapshot = null;
      final absent = await read();
      expect(requests, 2);
      expect(absent['guiCurrentAccount']['sessionUnavailable'], isTrue);
      expect((absent['guiActions'] as Map).values, everyElement(isNull));
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
