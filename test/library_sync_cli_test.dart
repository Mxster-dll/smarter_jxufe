import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_subscribe_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_remote_adapter.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_local_store.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_payload.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_controller.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_store.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  late Directory temp;
  late AppKernel kernel;
  late _FakeRemote remote;
  late _FakeStore store;
  late LibspSyncService service;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sjxufe_library_sync_cli');
    kernel = await AppKernel.open(dataDir: temp.path);
    remote = _FakeRemote();
    store = _FakeStore();
    service = LibspSyncService(
      remote: remote,
      store: store,
      newId: () => 'generated-id',
    );
  });

  tearDown(() async {
    await kernel.close();
    await temp.delete(recursive: true);
  });

  final now = DateTime.utc(2026, 12, 1);
  CliRunContext context(List<String> argv) => CliRunContext(
    kernel: kernel,
    options: parseCliArgs(['library-sync', ...argv]),
    verbose: false,
    diagnostics: StringBuffer(),
    now: now,
  );

  LibrarySyncCommand command() =>
      LibrarySyncCommand(serviceFactory: (kernel, account) async => service);

  test('offline local status reads legacy data without exposing old errors', () async {
    final box = await kernel.box(libspSyncPrefsBoxName);
    await box.put('state', jsonEncode({
      'enabled': true,
      'lastUploadedAt': DateTime.utc(2026, 11, 30, 23, 59, 45).millisecondsSinceEpoch,
      'dailyCount': 7,
      'dailyCountDay': 20261130,
      'lastError': _FakeRemote.privateWord,
    }));
    final ctx = context(['local-status', '--cached']);
    expect(command().cachedModeFor(ctx.options), CliCachedMode.readOnly);
    final result = await command().run(ctx);
    expect(result.data, containsPair('enabled', true));
    expect(result.data, containsPair('dailyAutomaticUploads', 0));
    expect(result.data, containsPair('remainingCooldownMs', 45000));
    expect(result.data, containsPair('hasLastError', true));
    expect(result.data, containsPair('lastUploadResult', null));
    expect(result.data, containsPair('localChangesSinceVerifiedUpload', 'unknown'));
    expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
    await box.put('state', '{broken');
    expect((await command().run(ctx)).data['enabled'], false);
  });

  test('cached comparison uses the captured upload and survives reopening Hive', () async {
    const account = '2202500001';
    const other = '2202500002';
    final box = await kernel.box(kLibspSyncedPrefBoxes.first);
    await box.put('test-value', 'before-upload');
    final cmd = LibrarySyncCommand(serviceFactory: (_, selected) async {
      expect(selected, account);
      return LibspSyncService(
        remote: remote,
        store: const HiveLibspLocalStore(account: account),
        newId: () => 'generated-id',
      );
    });
    remote.beforeMutation = () => box.put('test-value', 'edited-during-upload');
    await cmd.run(context(['upload', '--force', '--account', account]));
    await kernel.close();

    remote.beforeList = () => fail('cached status contacted the library');
    Future<String?> comparison(String selected) async {
      final out = StringBuffer();
      expect(await runCli([
        '--data-dir', temp.path, 'library-sync', 'local-status', '--cached',
        '--account', selected, '--json',
      ], commands: [cmd], now: now, out: out, err: StringBuffer()), 0);
      expect(out.toString(), isNot(contains('edited-during-upload')));
      return jsonDecode(out.toString())['data']['localChangesSinceVerifiedUpload'] as String?;
    }

    expect(await comparison(account), 'different');
    expect(await comparison(other), 'unknown');
    kernel = await AppKernel.open(dataDir: temp.path);
    await (await kernel.box(kLibspSyncedPrefBoxes.first)).put('test-value', 'before-upload');
    await kernel.close();
    expect(await comparison(account), 'unchanged');
  });

  test('GUI comparison responds to zongce writes without uploading', () async {
    const account = '2202500001';
    final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    final gui = LibspSyncController(
      service: (_) async => service,
      prefs: prefs,
      gate: LibspSyncStorage.gate,
      account: () => account,
      clock: () => now,
    );
    addTearDown(gui.dispose);
    addTearDown(prefs.dispose);
    await gui.syncNow();
    final writes = remote.addCount;
    remote.beforeList = () => fail('GUI comparison contacted the library');
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = libspLocalChangesProvider(account);
    final changed = Completer<LibspLocalChanges>();
    container.listen(provider, (_, next) {
      if (!next.isLoading && next.valueOrNull == LibspLocalChanges.different &&
          !changed.isCompleted) {
        changed.complete(next.valueOrNull);
      }
    });
    expect(await container.read(provider.future), LibspLocalChanges.unchanged);
    final zongce = await kernel.box(accountScopedBoxName(zcBoxName, account));
    await zongce.put('manual-test', 'synthetic-entry');
    expect(await changed.future.timeout(const Duration(seconds: 5)), LibspLocalChanges.different);
    expect(remote.addCount, writes);
  });

  test('malformed local courses and trimmed uploads do not report unchanged', () async {
    const account = '2202500001';
    final box = await kernel.box(accountScopedBoxName(geBoxName, account));
    final cmd = LibrarySyncCommand(serviceFactory: (_, selected) async => LibspSyncService(
      remote: remote,
      store: HiveLibspLocalStore(account: selected),
      newId: () => 'generated-id',
      maxEnvelopeBytes: 600,
    ));
    Future<Object?> comparison() async => (await cmd.run(context([
      'local-status', '--cached', '--account', account,
    ]))).data['localChangesSinceVerifiedUpload'];
    final upload = context(['upload', '--force', '--account', account]);
    await cmd.run(upload);
    expect(await comparison(), 'unchanged');
    await box.put('courses', '{invalid');
    expect(await comparison(), 'unknown');
    final random = Random(14);
    final longNote = String.fromCharCodes(List.generate(3000, (_) => 32 + random.nextInt(90)));
    await box.put('courses', jsonEncode([{'name': '合成示例', 'note': longNote}]));
    expect(await comparison(), 'different');
    final trimmed = await cmd.run(context(['upload', '--force', '--account', account]));
    expect(trimmed.data['trim'], containsPair('notes', 1));
    expect(await comparison(), 'unknown');
  });

  test('offline CLI reads the last upload result shared with the GUI', () async {
    const account = '2202500001';
    final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    final gui = LibspSyncController(
      service: (_) async => service,
      prefs: prefs,
      gate: LibspSyncStorage.gate,
      account: () => account,
      clock: () => now,
    );
    try {
      await gui.syncNow();
      expect(gui.status, LibspSyncStatus.ok);
    } finally {
      gui.dispose();
      prefs.dispose();
    }
    await kernel.close();

    Future<Map<String, dynamic>> invoke(List<String> args, {int code = 0}) async {
      final out = StringBuffer();
      final err = StringBuffer();
      expect(await runCli(
        ['--data-dir', temp.path, 'library-sync', ...args, '--json'],
        commands: [command()],
        now: now,
        out: out,
        err: err,
      ), code, reason: out.toString());
      expect(out.toString(), isNot(contains(_FakeRemote.privateWord)));
      expect(err.toString(), isNot(contains(_FakeRemote.privateWord)));
      return jsonDecode(out.toString()) as Map<String, dynamic>;
    }

    Future<Map<String, dynamic>> localStatus() async =>
        (await invoke(['local-status', '--cached', '--account', account]))['data'] as Map<String, dynamic>;

    final writes = remote.addCount + remote.deleteCount;
    remote.beforeList = () => fail('cached status contacted the library');
    expect((await localStatus())['localChangesSinceVerifiedUpload'], 'unchanged');
    expect((await localStatus())['lastUploadResult'], allOf(
      containsPair('status', 'confirmed'),
      containsPair('verifiedCopies', 2),
      containsPair('automatic', false),
    ));
    expect(remote.addCount + remote.deleteCount, writes);
    remote.beforeList = () async => throw StateError(_FakeRemote.privateWord);
    await invoke(['upload', '--force', '--account', account], code: CliErrorCode.network.exitCode);
    final failed = await localStatus();
    expect(failed['localChangesSinceVerifiedUpload'], 'unknown');
    expect(failed['lastUploadedAt'], now.millisecondsSinceEpoch);
    expect(failed['lastUploadResult'], allOf(
      containsPair('status', 'unconfirmed'),
      containsPair('finishedAt', now.millisecondsSinceEpoch),
      containsPair('automatic', false),
    ));
    remote.beforeList = null;
    await invoke(['upload', '--force', '--account', account]);
    expect((await localStatus())['localChangesSinceVerifiedUpload'], 'unchanged');
    await invoke(['clear', '--force', '--account', account]);
    expect((await localStatus())['lastUploadResult'], isNull);
    expect((await localStatus())['localChangesSinceVerifiedUpload'], 'unknown');
  });

  test('opt-in updates the GUI adapter, requires disclosure and does not upload', () async {
    const account = '2202500001';
    final gui = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    addTearDown(gui.dispose);
    await gui.ensureLoaded();
    final preview = await command().run(context(['enable', '--force']));
    expect(preview.data, containsPair('confirmation', '--confirm-disclosure'));
    expect(preview.data['includes'], kLibspSyncDisclosureItems);
    expect((preview.data['includes'] as List<String>).join(), contains('宿舍房间号'));
    expect(gui.enabled, false);
    await expectLater(
      command().run(context(['enable', '--confirm-disclosure', '--account', account])),
      throwsA(isA<CliException>().having((e) => e.code, 'code', CliErrorCode.notLoggedIn)),
    );
    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(account);
    final changed = Completer<void>();
    gui.addListener(() {
      if (gui.enabled && !changed.isCompleted) changed.complete();
    });
    final enabled = await command().run(context(['--confirm-disclosure', 'enable']));
    expect(enabled.data, containsPair('enabled', true));
    await changed.future.timeout(const Duration(seconds: 1));
    final disabled = await command().run(context(['disable']));
    expect(disabled.data, containsPair('enabled', false));
    expect(remote.addCount, 0);
    expect(remote.deleteCount, 0);
  });

  test('manual upload records success but not automatic quota; only clean clear resets timestamps', () async {
    const account = '2202500001';
    final box = await kernel.box(libspSyncPrefsBoxName);
    await box.put('state', jsonEncode({
      'enabled': true,
      'dailyCount': libspDailyUploadLimit,
      'dailyCountDay': 20261201,
    }));
    final storage = await kernel.libspSyncStorage();
    final upload = await command().run(context(['upload', '--force', '--account', account]));
    expect(upload.data, containsPair('ok', true));
    expect(storage.read().dailyCount, libspDailyUploadLimit);
    expect(storage.read().lastUploadedAt, DateTime.utc(2026, 12, 1).millisecondsSinceEpoch);
    expect(storage.read().lastCloudGeneratedAt, storage.read().lastUploadedAt);

    remote.keepDeletedWords = true;
    await expectLater(
      command().run(context(['clear', '--force', '--account', account])),
      throwsA(isA<CliException>().having((e) => e.code, 'code', CliErrorCode.network)),
    );
    expect(storage.read().lastUploadedAt, isNotNull);
    remote.keepDeletedWords = false;
    await command().run(context(['clear', '--force', '--account', account]));
    expect(storage.read().lastUploadedAt, isNull);
    expect(storage.read().lastCloudGeneratedAt, isNull);
    expect(storage.read().enabled, true);
    expect(storage.read().dailyCount, libspDailyUploadLimit);
    expect(remote.words.single.subName, _FakeRemote.privateWord);
  });

  test('automatic upload skips disabled, cooldown and daily limit without a session', () async {
    final accounts = <String>[];
    final cmd = LibrarySyncCommand(
      clock: () => now,
      serviceFactory: (_, account) async {
        accounts.add(account);
        return service;
      },
    );
    final ctx = context(['auto-upload', '--force']);
    final storage = await kernel.libspSyncStorage();
    expect((await cmd.run(ctx)).data, containsPair('skippedReason', 'disabled'));

    final box = await kernel.box(libspSyncPrefsBoxName);
    await storage.setEnabled(true);
    await box.put('state', jsonEncode(storage.read().copyWith(
      lastUploadedAt: ctx.now.millisecondsSinceEpoch - 15000,
    ).toJson()));
    final cooling = (await cmd.run(ctx)).data;
    expect(cooling, containsPair('skippedReason', 'cooldown'));
    expect(cooling, containsPair('remainingCooldownMs', 45000));

    await box.put('state', jsonEncode(storage.read().copyWith(
      lastUploadedAt: ctx.now.millisecondsSinceEpoch - 60000,
      dailyCount: libspDailyUploadLimit,
      dailyCountDay: 20261201,
    ).toJson()));
    expect((await cmd.run(ctx)).data, containsPair('skippedReason', 'daily_limit'));
    expect(accounts, isEmpty);
    expect(remote.addCount, 0);
  });

  test('automatic upload previews offline, uses only the current account and shares quota', () async {
    const account = '2202500001';
    final accounts = <String>[];
    var time = now;
    final doneAt = now.add(const Duration(seconds: 65));
    final cmd = LibrarySyncCommand(
      clock: () => time,
      serviceFactory: (_, account) async {
        accounts.add(account);
        return service;
      },
    );
    final storage = await kernel.libspSyncStorage();
    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(account);
    await storage.setEnabled(true);

    final preview = await executeCliCommand(cmd, context(['auto-upload', '--cached']));
    expect(preview.data, containsPair('preview', true));
    expect(preview.data, containsPair('eligible', true));
    await expectLater(
      executeCliCommand(cmd, context(['auto-upload', '--force', '--cached'])),
      throwsA(isA<CliException>()),
    );
    await expectLater(
      cmd.run(context(['auto-upload', '--force', '--account', '2202500002'])),
      throwsA(isA<CliUsageException>()),
    );
    expect(accounts, isEmpty);

    remote.onAdd = () => time = doneAt;
    final result = await cmd.run(context(['auto-upload', '--force']));
    expect(result.data, containsPair('uploaded', true));
    expect(result.data['lastUploadResult'], containsPair('automatic', true));
    expect(result.data, containsPair('remainingAutomaticUploadsToday', 19));
    expect(accounts, [account]);
    expect(storage.read().dailyCount, 1);
    expect(storage.read().lastUploadedAt, doneAt.millisecondsSinceEpoch);
    expect(storage.read().lastCloudGeneratedAt, now.millisecondsSinceEpoch);
    expect(result.data, containsPair('remainingCooldownMs', 60000));

    final guiPrefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    addTearDown(guiPrefs.dispose);
    var guiServiceCalls = 0;
    final gui = LibspSyncController(
      service: (_) async {
        guiServiceCalls++;
        return service;
      },
      prefs: guiPrefs,
      gate: LibspSyncStorage.gate,
      account: () => account,
      clock: () => time,
    );
    addTearDown(gui.dispose);
    time = doneAt.add(const Duration(seconds: 59));
    await gui.syncNow(auto: true);
    expect(gui.status, LibspSyncStatus.idle);
    expect(guiServiceCalls, 0);
    time = doneAt.add(const Duration(seconds: 60));
    remote.onAdd = null;
    await gui.syncNow(auto: true);
    expect(gui.status, LibspSyncStatus.ok);
    expect(guiServiceCalls, 1);
    final next = (await cmd.run(context(['auto-upload', '--force']))).data;
    expect(next, containsPair('skippedReason', 'cooldown'));
    expect(next, containsPair('remainingAutomaticUploadsToday', 18));
    expect(accounts, [account]);
  });

  test(
    'upload defaults to a safe preview and never emits subscription text',
    () async {
      final result = await command().run(
        context(['upload', '--account', '2202500001']),
      );

      expect(result.data['preview'], isTrue);
      expect(result.data['confirmation'], '--force');
      expect(remote.addCount, 0);
      expect(remote.deleteCount, 0);
      expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
    },
  );

  test('clear without --force only previews the operation', () async {
    final result = await command().run(
      context(['clear', '--account', '2202500001']),
    );

    expect(result.data['preview'], isTrue);
    expect(result.data['ownedWords'], 0);
    expect(remote.deleteCount, 0);
    expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
  });

  test('restore refuses an unseen newer version before uploading a backup', () async {
    const account = '2202500001';
    final cmd = command();
    expect((await service.upload(account: account, nowMs: 1000)).ok, isTrue);
    final preview = await cmd.run(context(['restore', '--account', account]));
    final snapshot = preview.data['snapshot'] as Map<String, Object?>;
    expect(snapshot['snapshotId'], matches(RegExp(r'^[0-9a-f]{64}$')));
    expect((await service.upload(account: account, nowMs: 2000)).ok, isTrue);
    final before = (remote.addCount, remote.deleteCount);

    await expectLater(
      cmd.run(context([
        'restore', '--account', account, '--force',
        '--snapshot-id', snapshot['snapshotId'] as String,
      ])),
      throwsA(isA<CliException>()
          .having((e) => e.code, 'code', CliErrorCode.unavailable)
          .having((e) => e.details?['reason'], 'reason', 'snapshot_changed')),
    );
    expect((remote.addCount, remote.deleteCount), before);
    expect(store.localWrites, 0);
  });

  test('restore requires the preview ID and reports the version actually restored', () async {
    const account = '2202500001';
    final cmd = command();
    final generatedAt = DateTime.utc(2026, 11, 30).millisecondsSinceEpoch;
    expect((await service.upload(account: account, nowMs: generatedAt)).ok, isTrue);
    final preview = await cmd.run(context(['restore', '--account', account]));
    final snapshot = preview.data['snapshot'] as Map<String, Object?>;
    final before = (remote.addCount, remote.deleteCount);

    await expectLater(
      cmd.run(context(['restore', '--force', '--account', account])),
      throwsA(isA<CliException>().having((e) => e.code, 'code', CliErrorCode.usage)),
    );
    expect((remote.addCount, remote.deleteCount), before);
    expect(store.localWrites, 0);

    final restored = await cmd.run(context([
      'restore', '--force', '--account', account,
      '--snapshot-id', snapshot['snapshotId'] as String,
    ]));
    expect(restored.data['restored'], isTrue);
    expect(restored.data['snapshot'], snapshot);
    expect(store.localWrites, greaterThan(0));
    final nextPreview = await cmd.run(context(['restore', '--account', account]));
    expect(nextPreview.data['snapshot'], isNot(equals(snapshot)));
  });

  test('restore does not write locally if pre-restore backup fails', () async {
    const account = '2202500001';
    final uploaded = await service.upload(
      account: account,
      nowMs: DateTime.utc(2026, 11, 30).millisecondsSinceEpoch,
    );
    expect(uploaded.ok, isTrue);
    final preview = await command().run(context(['restore', '--account', account]));
    final snapshot = preview.data['snapshot'] as Map<String, Object?>;
    final before = remote.addCount;
    remote.failAdds = true;

    await expectLater(
      command().run(context([
        'restore', '--force', '--account', account,
        '--snapshot-id', snapshot['snapshotId'] as String,
      ])),
      throwsA(isA<CliException>()
          .having((e) => e.code, 'code', CliErrorCode.network)
          .having((e) => e.message, 'message', contains('恢复前留档失败'))),
    );
    expect(remote.addCount, greaterThan(before));
    expect(store.localWrites, 0);
  });

  test('upload errors do not expose remote exception text', () async {
    remote.failAdds = true;

    try {
      await command().run(
        context(['upload', '--force', '--account', '2202500001']),
      );
      fail('Expected a sanitized network error.');
    } on CliException catch (error) {
      expect(error.code, CliErrorCode.network);
      expect(error.message, isNot(contains(_FakeRemote.privateWord)));
    }
    final result = await command().run(context(['local-status']));
    expect(result.data, containsPair('hasLastError', true));
    expect(result.data, containsPair('lastUploadedAt', null));
  });

  for (final action in ['upload', 'auto-upload', 'clear', 'restore']) {
    for (final atWrite in [false, true]) {
      test('$action distinguishes timeout ${atWrite ? 'during' : 'before'} a cloud write', () async {
        const account = '2202500001';
        final cmd = command();
        if (action == 'auto-upload') {
          await (await kernel.accountRepository()).saveAccount(
            const Account(cardNumber: account, password: 'Test123456'),
          );
          await kernel.setCurrentAccount(account);
          await (await kernel.libspSyncStorage()).setEnabled(true);
        }
        String? snapshotId;
        if (action == 'clear' || action == 'restore') {
          expect((await service.upload(account: account, nowMs: 1000)).ok, true);
          snapshotId = (await service.latestSummary())!.snapshotId;
        }
        final addsBefore = remote.addCount;
        final deletesBefore = remote.deleteCount;
        final paused = Completer<void>();
        final resume = Completer<void>();
        Future<void> pauseOnce() async {
          if (paused.isCompleted) return;
          paused.complete();
          await resume.future;
        }
        if (atWrite) {
          remote.beforeMutation = pauseOnce;
        } else {
          remote.beforeList = pauseOnce;
        }
        final ctx = context([
          action, '--force', '--account', account,
          if (action == 'restore') ...['--snapshot-id', snapshotId!],
        ]);
        final tracked = _TrackedCommand(cmd);
        final execution = executeCliCommand(tracked, ctx,
          timeout: const Duration(milliseconds: 150));
        try {
          await expectLater(execution, throwsA(isA<CliException>().having(
            (e) => e.code, 'code',
            atWrite ? CliErrorCode.outcomeUnknown : CliErrorCode.network,
          )));
          expect(paused.isCompleted, true);
        } finally {
          resume.complete();
          await tracked.pending?.then<void>((_) {}, onError: (Object _) {});
        }
        expect(remote.addCount - addsBefore + remote.deleteCount - deletesBefore,
          atWrite ? 1 : 0);
        expect(store.localWrites, 0);
      });
    }
  }

  test('the remote adapter checks each dispatch, including a renewed session', () async {
    final auth = _FakeSessionAuth();
    final subscribe = _ExpiringSubscribe();
    final adapter = LibspRemoteAdapter(
      subscribe: subscribe,
      auth: auth,
      authRepository: _FakeAuthRepository(),
    );
    final canceled = StateError('deadline passed');
    var checks = 0;
    await expectLater(
      adapter.addWord('example', beforeWrite: () {
        checks++;
        expect(auth.sessionCount, checks);
        if (checks == 2) throw canceled;
      }),
      throwsA(same(canceled)),
    );
    expect(checks, 2);
    expect(subscribe.addAttempts, 1);
  });
}

class _FakeAuthRepository implements AuthRepository {
  @override
  Future<Either<Failure, String>> getServiceRedirectUrl(
    String casLoginUrl, {
    bool allowMfa = true,
  }) async => const Right('synthetic-redirect');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSessionAuth implements LibspAuthRemoteDataSource {
  int sessionCount = 0;

  @override
  Future<String> establishSession(String ticketUrl, {List<String>? trace}) async {
    sessionCount++;
    return 'SESSION=synthetic';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ExpiringSubscribe implements LibspSubscribeRemoteDataSource {
  int addAttempts = 0;

  @override
  Future<void> addWord(String cookie, String name) async {
    addAttempts++;
    throw LibspSessionExpiredException();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TrackedCommand extends LibrarySyncCommand {
  _TrackedCommand(LibrarySyncCommand command)
      : super(serviceFactory: command.serviceFactory, clock: command.clock);

  Future<CliCommandResult>? pending;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) => pending = super.run(ctx);
}

class _FakeRemote implements LibspRemote {
  static const privateWord = 'private-word-must-never-appear';

  final List<LibspRemoteWord> words = [
    const LibspRemoteWord(subId: 1, subName: privateWord),
  ];
  bool failAdds = false;
  bool keepDeletedWords = false;
  void Function()? onAdd;
  Future<void> Function()? beforeList;
  Future<void> Function()? beforeMutation;
  int addCount = 0;
  int deleteCount = 0;

  @override
  Future<List<LibspRemoteWord>> listWords() async {
    await beforeList?.call();
    return [...words];
  }

  @override
  Future<void> addWord(String name, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    addCount++;
    await beforeMutation?.call();
    onAdd?.call();
    if (failAdds) throw StateError(privateWord);
    words.add(LibspRemoteWord(subId: addCount + 1, subName: name));
  }

  @override
  Future<void> deleteWord(int subId, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    deleteCount++;
    await beforeMutation?.call();
    if (!keepDeletedWords) words.removeWhere((word) => word.subId == subId);
  }
}

class _FakeStore implements LibspLocalStore {
  int localWrites = 0;

  @override
  Future<Map<String, Map<String, String>>> readPrefs() async => {};

  @override
  Future<List<Map<String, dynamic>>> readCourses() async => [];

  @override
  Future<Map<String, String>> readZongceEntries() async => {};

  @override
  Future<void> writePrefs(Map<String, Map<String, String>> prefs) async {
    localWrites++;
  }

  @override
  Future<void> writeCourses(List<Map<String, dynamic>> courses) async {
    localWrites++;
  }

  @override
  Future<void> writeZongceEntries(Map<String, String> entries) async {
    localWrites++;
  }
}
