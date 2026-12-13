import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_subscribe_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_codec.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_remote_adapter.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_local_store.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_payload.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_controller.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';
import 'package:smarter_jxufe/features/library_sync/presentation/libsp_sync_card.dart';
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

  test('offline local status reports the cloud-sync card account gate', () async {
    const account = '2202500001';
    final cmd = LibrarySyncCommand(
      serviceFactory: (_, _) async => fail('cached status opened a remote session'),
    );
    Future<CliCommandResult> read() =>
        cmd.run(context(['local-status', '--cached']));

    final guest = await read();
    expect(guest.data['guiActions'], {
      'toggleAutomaticSync': false,
      'upload': false,
      'restore': false,
      'clear': false,
    });
    expect(guest.data['display'], containsPair(
      'accountHint', '需要先登录（同步用的是你的统一身份认证账号）',
    ));
    expect(guest.data['comparisonAccountScope'], 'no_account');
    expect(guest.data['guiCurrentAccount'], containsPair('hasAccount', false));
    expect(guest.human, contains('需要先登录'));
    final guestWithExplicitAccount = await cmd.run(
      context(['local-status', '--cached', '--account', account]),
    );
    expect(guestWithExplicitAccount.data['guiActions'], guest.data['guiActions']);

    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(account);
    final signedIn = await read();
    expect(signedIn.data['guiActions'], {
      'toggleAutomaticSync': true,
      'upload': true,
      'restore': true,
      'clear': true,
    });
    expect(signedIn.data['display'], containsPair(
      'accountHint', '存到图书馆「我的订阅」，换机或重装后可恢复',
    ));
    expect(jsonEncode(signedIn.data), isNot(contains(account)));
  });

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
    expect(result.data['display'], containsPair('lastUploadResult', null));
    expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
    await box.put('state', '{broken');
    final malformed = (await command().run(ctx)).data;
    expect(malformed['enabled'], false);
    expect(malformed['display'], containsPair('lastUploadedAt', '没有上传记录'));
  });

  test('offline local status exposes the GUI comparison and upload receipt text', () async {
    final box = await kernel.box(libspSyncPrefsBoxName);
    final finished = DateTime(2026, 12, 1, 9, 5).millisecondsSinceEpoch;
    await box.put('state', jsonEncode({
      'lastUploadedAt': finished,
      'lastUploadResult': {
        'status': 'confirmed',
        'finishedAt': finished,
        'automatic': false,
        'verifiedCopies': 1,
        'trim': {'notes': 2},
      },
    }));
    remote.beforeList = () => fail('cached status contacted the library');
    final args = ['--data-dir', temp.path, 'library-sync', 'local-status', '--cached'];
    final raw = box.get('state');
    await kernel.close();

    Future<String> read(String mode) async {
      final out = StringBuffer();
      final err = StringBuffer();
      expect(await runCli([...args, mode], commands: [command()], out: out, err: err), 0);
      expect(out.toString(), isNot(contains(_FakeRemote.privateWord)));
      expect(err.toString(), isNot(contains(_FakeRemote.privateWord)));
      return out.toString();
    }

    const receipt = '2026-12-01 09:05 手动上传已确认；仅校验通过一份副本（已精简：2 条备注 未同步）';
    expect(jsonDecode(await read('--json'))['data']['display'], {
      'accountHint': '需要先登录（同步用的是你的统一身份认证账号）',
      'lastUploadedAt': '2026-12-01 09:05',
      'localChangesSinceVerifiedUpload': '未知（无法核对本机数据）',
      'lastUploadResult': receipt,
    });
    final human = await read('--human');
    expect(human, contains('本机与上次完整上传相比：未知（无法核对本机数据）'));
    expect(human, contains('上次上传结果：$receipt'));
    kernel = await AppKernel.open(dataDir: temp.path);
    expect((await kernel.box(libspSyncPrefsBoxName)).get('state'), raw);
  });

  test('cached comparison uses the captured upload and survives reopening Hive', () async {
    const account = '2202500001';
    const other = '2202500002';
    final accounts = await kernel.accountRepository();
    for (final id in [account, other]) {
      await accounts.saveAccount(Account(cardNumber: id, password: 'Test123456'));
    }
    await kernel.setCurrentAccount(account);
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
    final readOnly = LibrarySyncCommand(
      serviceFactory: (_, _) async => fail('cached status opened a remote session'),
    );
    Future<String> read(String selected, String mode) async {
      final out = StringBuffer();
      final err = StringBuffer();
      expect(await runCli([
        '--data-dir', temp.path, 'library-sync', 'local-status', '--cached',
        '--account', selected, mode,
      ], commands: [readOnly], now: now, out: out, err: err), 0);
      for (final private in [account, other, 'edited-during-upload']) {
        expect(out.toString(), isNot(contains(private)));
        expect(err.toString(), isNot(contains(private)));
      }
      return out.toString();
    }
    Future<Map<String, dynamic>> status(String selected) async =>
        jsonDecode(await read(selected, '--json'))['data'] as Map<String, dynamic>;

    final current = await status(account);
    expect(current['comparisonAccountScope'], 'current_account');
    expect(current['localChangesSinceVerifiedUpload'], 'different');
    final selected = await status(other);
    expect(selected['comparisonAccountScope'], 'selected_account');
    expect(selected['localChangesSinceVerifiedUpload'], 'unknown');
    expect(selected['display'], containsPair(
      'localChangesSinceVerifiedUpload', '未知（无法核对本机数据）',
    ));
    expect(selected['guiCurrentAccount'], {
      'hasAccount': true,
      'localChangesSinceVerifiedUpload': 'different',
      'display': current['display'],
    });
    expect(selected['guiActions'], current['guiActions']);
    final human = await read(other, '--human');
    expect(human, contains('GUI 当前账号 · 本机与上次完整上传相比：有改动'));
    expect(human, contains('命令指定账号 · 本机与上次完整上传相比：未知（无法核对本机数据）'));
    kernel = await AppKernel.open(dataDir: temp.path);
    expect((await kernel.currentAccountRecord())?.cardNumber, account);
    await (await kernel.box(kLibspSyncedPrefBoxes.first)).put('test-value', 'before-upload');
    await kernel.close();
    expect((await status(account))['localChangesSinceVerifiedUpload'], 'unchanged');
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
    final confirmed = await localStatus();
    expect(confirmed['localChangesSinceVerifiedUpload'], 'unchanged');
    expect(confirmed['display'], containsPair(
      'localChangesSinceVerifiedUpload', '无改动（未核对当前云端）',
    ));
    expect(confirmed['lastUploadResult'], allOf(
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
    expect(failed['display']['lastUploadResult'], endsWith('手动上传未确认成功'));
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
    expect(enabled.human, contains('本次未上传'));
    await changed.future.timeout(const Duration(seconds: 1));
    final disabled = await command().run(context(['disable']));
    expect(disabled.data, containsPair('enabled', false));
    expect(disabled.human, contains('未清除云端数据'));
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
    expect(upload.data, containsPair('slotsWritten', 2));
    expect(upload.data['warning'], isNull);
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

  test('oversized upload reports a local limit and leaves cloud words unchanged', () async {
    service = LibspSyncService(
      remote: remote,
      store: store,
      newId: () => 'generated-id',
      maxEnvelopeBytes: 1,
    );
    final originalWords = remote.words.toList();
    await expectLater(
      command().run(context(['upload', '--force', '--account', '2202500001'])),
      throwsA(isA<CliException>()
          .having((e) => e.code, 'code', CliErrorCode.network)
          .having((e) => e.details, 'details', {'reason': 'snapshot_too_large'})
          .having((e) => e.message, 'message', contains('未写入云端'))),
    );
    expect(remote.words, originalWords);
  });

  test('automatic upload reports failed verification without claiming no cloud write', () async {
    const account = '2202500001';
    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(account);
    await (await kernel.libspSyncStorage()).setEnabled(true);
    remote.truncateAdds = true;
    await expectLater(
      command().run(context(['auto-upload', '--force', '--account', account])),
      throwsA(isA<CliException>()
          .having((e) => e.code, 'code', CliErrorCode.network)
          .having((e) => e.details, 'details', {'reason': 'verification_failed'})
          .having((e) => e.message, 'message', contains('读回校验'))),
    );
    expect(remote.words.length, greaterThan(1));
    final local = await command().run(context(['local-status', '--cached']));
    expect(local.data['lastUploadResult'], containsPair('status', 'unconfirmed'));
    expect(local.data['dailyAutomaticUploads'], 0);
  });

  for (final action in ['upload', 'auto-upload']) {
    test('$action reports when only one cloud copy could be verified', () async {
      const account = '2202500001';
      final automatic = action == 'auto-upload';
      final storage = await kernel.libspSyncStorage();
      if (automatic) {
        await (await kernel.accountRepository()).saveAccount(
          const Account(cardNumber: account, password: 'Test123456'),
        );
        await kernel.setCurrentAccount(account);
        await storage.setEnabled(true);
      }
      remote.allowOnlyFirstSlot = true;
      final result = await command().run(context([action, '--force', '--account', account]));
      expect(result.data, containsPair('ok', true));
      expect(result.data, containsPair('slotsWritten', 1));
      final warning = result.data['warning'];
      expect(warning, isA<Map<String, String>>());
      expect(warning, containsPair('code', 'single_verified_copy'));
      expect(warning, containsPair('message', contains('只剩一份')));
      expect(result.human, contains('只剩一份'));
      expect(result.data['message'], result.human);
      expect(storage.read().lastUploadResult?.verifiedCopies, 1);
      expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
      expect(result.human, isNot(contains(_FakeRemote.privateWord)));
    });
  }

  for (final failReadback in [false, true]) {
    test('clear JSON reports counts only after readback (failure: $failReadback)', () async {
      const account = '2202500001';
      final cmd = command();
      await cmd.run(context(['upload', '--force', '--account', account]));
      final targets = remote.words.skip(1).toList();
      expect(targets.length, greaterThan(1));
      remote.refuseDelete.add(targets.first.subId);
      if (failReadback) {
        remote.beforeList = () async {
          if (remote.deleteCount != 0) throw StateError(_FakeRemote.privateWord);
        };
      }
      await kernel.close();

      final out = StringBuffer();
      final err = StringBuffer();
      expect(await runCli([
        '--data-dir', temp.path, 'library-sync', 'clear', '--force',
        '--account', account, '--json',
      ], commands: [cmd], now: now, out: out, err: err),
          CliErrorCode.network.exitCode);
      final response = jsonDecode(out.toString()) as Map<String, dynamic>;
      expect(response['ok'], false);
      expect(response['error']['code'], 'network_failed');
      expect(remote.deleteCount, targets.length);
      expect(remote.words.map((word) => word.subId), [1, targets.first.subId]);
      expect(out.toString(), isNot(contains(_FakeRemote.privateWord)));
      expect(err.toString(), isNot(contains(_FakeRemote.privateWord)));
      expect(response['error']['details'], failReadback ? isNull : {
        'deleted': targets.length - 1,
        'remaining': 1,
      });
    });
  }

  test('subscription list distinguishes an empty readback from an invalid one', () async {
    final dio = Dio();
    addTearDown(dio.close);
    Object? payload;
    var status = 200;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      handler.resolve(Response(requestOptions: options, data: payload, statusCode: status));
    }));
    final subscribe = LibspSubscribeRemoteDataSource(dio);
    Future<List<LibspRemoteWord>> read() => subscribe.listWords('synthetic-cookie');

    for (final empty in [[], {'success': true, 'data': []}, {'data': {'rows': []}}]) {
      payload = empty;
      expect(await read(), isEmpty);
    }
    payload = {'data': [{'subId': 1, 'subName': _FakeRemote.privateWord}]};
    expect((await read()).single.subId, 1);
    for (final invalid in [
      {'success': false, 'data': []},
      {'success': true, 'data': null},
      {'data': [{'subId': 1}, {'subId': 2, 'subName': _FakeRemote.privateWord}]},
    ]) {
      payload = invalid;
      await expectLater(read(), throwsA(isA<LibspInvalidListException>()));
    }
    payload = {'data': []};
    status = 500;
    await expectLater(read(), throwsA(isA<LibspInvalidListException>()));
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
    final disabled = await cmd.run(ctx);
    expect(disabled.data, containsPair('skippedReason', 'disabled'));
    expect(disabled.human, contains('自动同步已关闭，未上传'));

    final box = await kernel.box(libspSyncPrefsBoxName);
    await storage.setEnabled(true);
    await box.put('state', jsonEncode(storage.read().copyWith(
      lastUploadedAt: ctx.now.millisecondsSinceEpoch - 15000,
    ).toJson()));
    final cooling = await cmd.run(ctx);
    expect(cooling.data, containsPair('skippedReason', 'cooldown'));
    expect(cooling.data, containsPair('remainingCooldownMs', 45000));
    expect(cooling.human, contains('45000 毫秒'));
    final preview = await cmd.run(context(['auto-upload', '--cached']));
    expect(preview.human, cooling.human);

    await box.put('state', jsonEncode(storage.read().copyWith(
      lastUploadedAt: ctx.now.millisecondsSinceEpoch - 60000,
      dailyCount: libspDailyUploadLimit,
      dailyCountDay: 20261201,
    ).toJson()));
    final exhausted = await cmd.run(ctx);
    expect(exhausted.data, containsPair('skippedReason', 'daily_limit'));
    expect(exhausted.human, contains('次数已用尽，未上传'));
    expect(accounts, isEmpty);
    expect(remote.addCount, 0);
  });

  test('offline automatic upload reports a missing implicit account', () async {
    final cmd = LibrarySyncCommand(
      clock: () => now,
      serviceFactory: (_, _) async => fail('must not open a library session'),
    );
    final storage = await kernel.libspSyncStorage();
    final previewContext = context(['auto-upload', '--cached']);
    final disabled = await executeCliCommand(cmd, previewContext);
    expect(disabled.data, containsPair('skippedReason', 'disabled'));

    await storage.setEnabled(true);
    final preview = await executeCliCommand(cmd, previewContext);
    expect(preview.data, containsPair('enabled', true));
    expect(preview.data, containsPair('preview', true));
    expect(preview.data, containsPair('eligible', false));
    expect(preview.data, containsPair('uploaded', false));
    expect(preview.data, containsPair('skippedReason', 'no_current_account'));
    expect(preview.data, containsPair('remainingCooldownMs', 0));
    expect(preview.data, containsPair('remainingAutomaticUploadsToday', libspDailyUploadLimit));
    expect(preview.data, containsPair('lastUploadResult', null));
    expect(preview.human, '本机没有当前账号，无法自动上传。');

    for (final args in [
      ['auto-upload', '--force'],
      ['auto-upload', '--cached', '--account', '2202500001'],
    ]) {
      await expectLater(
        executeCliCommand(cmd, context(args)),
        throwsA(isA<CliException>().having(
          (error) => error.code, 'code', CliErrorCode.notLoggedIn,
        )),
      );
    }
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
    expect(preview.human, contains('符合本机条件，尚未上传'));
    expect(preview.human, contains('今日剩余 $libspDailyUploadLimit 次'));
    expect(preview.human, contains('--force'));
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

  test('clear preview explains what it preserves without changing sync or cloud data', () async {
    final storage = await kernel.libspSyncStorage();
    await storage.setEnabled(true);
    final result = await command().run(
      context(['clear', '--account', '2202500001']),
    );

    expect(result.data['preview'], isTrue);
    expect(result.data['ownedWords'], 0);
    expect(result.data['confirmation'], '--force');
    expect(result.data['requiresAccount'], isTrue);
    expect(result.data['confirmationTitle'], '清除云端的同步数据？');
    expect(result.data['confirmationText'], contains('本机数据也不受影响'));
    expect(result.data['confirmationText'], contains('不会关闭自动同步'));
    expect(result.data['automaticSyncEnabled'], isTrue);
    expect(result.human, contains('不会关闭自动同步'));
    expect(result.human, contains('library-sync clear --account ID --force'));
    expect(storage.read().enabled, isTrue);
    expect(remote.addCount, 0);
    expect(remote.deleteCount, 0);
    expect(jsonEncode(result.data), isNot(contains(_FakeRemote.privateWord)));
  });

  test('clear requires an explicit account even after previewing the active account', () async {
    const first = '2202500001';
    const second = '2202500002';
    final repository = await kernel.accountRepository();
    for (final account in [first, second]) {
      await repository.saveAccount(Account(cardNumber: account, password: 'Test123456'));
    }
    await kernel.setCurrentAccount(first);
    final selectedAccounts = <String>[];
    final cmd = LibrarySyncCommand(serviceFactory: (_, selected) async {
      selectedAccounts.add(selected);
      return service;
    });

    await executeCliCommand(cmd, context(['clear']));
    await kernel.setCurrentAccount(second);

    await expectLater(
      executeCliCommand(cmd, context(['clear', '--force'])),
      throwsA(isA<CliException>().having((e) => e.code, 'code', CliErrorCode.usage)),
    );
    expect(selectedAccounts, [first]);

    await executeCliCommand(cmd, context(['clear', '--account', first, '--force']));
    expect(selectedAccounts, [first, first]);
    expect(await kernel.resolveAccount(), second);
  });

  test('cached disclosure and clear confirmation never open a library session', () async {
    final storage = await kernel.libspSyncStorage();
    await storage.setEnabled(true);
    await kernel.close();
    final cmd = LibrarySyncCommand(serviceFactory: (_, _) async {
      fail('cached confirmation must not open a library session');
    });

    Future<String> runCached(List<String> args, {int code = 0, String format = '--json'}) async {
      final out = StringBuffer();
      final exitCode = await runCli([
        '--data-dir', temp.path, 'library-sync', ...args, '--cached', format,
      ], commands: [cmd], now: now, out: out, err: StringBuffer());
      expect(exitCode, code, reason: out.toString());
      return out.toString();
    }

    Future<Map<String, dynamic>> invoke(List<String> args, {int code = 0}) async =>
        jsonDecode(await runCached(args, code: code)) as Map<String, dynamic>;

    final disclosure = (await invoke(['enable']))['data'];
    expect(disclosure, containsPair('confirmationTitle', kLibspSyncDisclosureTitle));
    expect(disclosure, containsPair('includesTitle', kLibspSyncIncludesTitle));
    expect(disclosure, containsPair('includes', kLibspSyncDisclosureItems));
    expect(disclosure, containsPair('excludesTitle', kLibspSyncExcludesTitle));
    expect(disclosure, containsPair('excludes', kLibspSyncExcludedItems));
    expect(disclosure, containsPair('storage', kLibspSyncStorageNote));
    expect(disclosure, containsPair('confirmationLabel', kLibspSyncEnableLabel));
    expect(disclosure, containsPair('confirmation', '--confirm-disclosure'));
    expect(disclosure, containsPair('remoteUpload', false));
    final human = await runCached(['enable'], format: '--human');
    expect(human.split('\n').first, '同步会用到图书馆的「我的订阅」');
    expect(human, stringContainsInOrder([
      '会同步这些内容：',
      ...kLibspSyncDisclosureItems.map((item) => '· $item'),
      '不会同步：',
      ...kLibspSyncExcludedItems.map((item) => '· $item'),
      kLibspSyncStorageNote,
      '知道了，开启',
      'library-sync enable --confirm-disclosure',
    ]));
    await invoke(['enable', '--confirm-disclosure'], code: CliErrorCode.usage.exitCode);
    await invoke(['disable'], code: CliErrorCode.usage.exitCode);

    final clear = (await invoke(['clear', '--account', '2202500001']))['data'];
    expect(clear, containsPair('automaticSyncEnabled', true));
    expect(clear, containsPair('confirmationTitle', kLibspSyncClearTitle));
    expect(clear, containsPair('confirmationText', kLibspSyncClearExplanation));
    expect(clear, containsPair('ownedWords', null));
    expect(clear, containsPair('unrelatedWordsUntouched', null));
    expect(clear, containsPair('requiresAccount', true));
    expect((await invoke(['clear']))['data'], clear);
    await invoke(['clear', '--force'], code: CliErrorCode.cacheMiss.exitCode);
  });

  testWidgets('clear preview matches the GUI confirmation and cancel stays read-only', (tester) async {
    const account = '2202500001';
    final result = (await tester.runAsync(
      () => command().run(context(['clear', '--account', account])),
    ))!;
    final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentAccountProvider.overrideWith((ref) => account),
        libspSyncPrefsProvider.overrideWith((ref) => prefs),
        libspLocalChangesProvider(account).overrideWith((ref) async => LibspLocalChanges.unknown),
        libspSyncControllerProvider.overrideWith((ref) => LibspSyncController(
          service: (_) async => service,
          prefs: prefs,
          gate: LibspSyncStorage.gate,
          account: () => ref.read(currentAccountProvider),
        )),
      ],
      child: const MaterialApp(home: Scaffold(body: LibspSyncCard())),
    ));

    await tester.tap(find.text('清除云端数据'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(result.data['confirmationTitle'], (dialog.title as Text).data);
    expect(result.data['confirmationText'], (dialog.content as Text).data);
    expect(result.data['automaticSyncEnabled'], isFalse);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect((remote.addCount, remote.deleteCount, store.localWrites), (0, 0, 0));
  });

  testWidgets('clear confirmation stops if the GUI account changes', (tester) async {
    const first = '2202500001';
    const second = '2202500002';
    final selectedAccounts = <String>[];
    final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentAccountProvider.overrideWith((ref) => first),
        libspSyncPrefsProvider.overrideWith((ref) => prefs),
        for (final account in [first, second])
          libspLocalChangesProvider(account).overrideWith((ref) async => LibspLocalChanges.unknown),
        libspSyncControllerProvider.overrideWith((ref) => LibspSyncController(
          service: (selected) async {
            selectedAccounts.add(selected);
            return service;
          },
          prefs: prefs,
          gate: LibspSyncStorage.gate,
          account: () => ref.read(currentAccountProvider),
        )),
      ],
      child: const MaterialApp(home: Scaffold(body: LibspSyncCard())),
    ));

    await tester.tap(find.text('清除云端数据'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LibspSyncCard)));
    container.read(currentAccountProvider.notifier).state = second;
    await tester.pump();
    await tester.tap(find.text('清除'));
    await tester.pump();

    expect(selectedAccounts, isEmpty);
    expect(find.textContaining('请重新确认'), findsWidgets);
    expect((remote.addCount, remote.deleteCount, store.localWrites), (0, 0, 0));
  });

  testWidgets('restore preview matches the GUI confirmation and stays read-only', (tester) async {
    const account = '2202500001';
    final result = (await tester.runAsync(() async {
      expect((await service.upload(account: account, nowMs: 1000)).ok, isTrue);
      final before = (remote.addCount, remote.deleteCount, store.localWrites);
      final out = StringBuffer();
      final args = ['--data-dir', temp.path, 'library-sync', 'restore', '--account', account];
      final cmd = command();
      expect(await runCli([...args, '--human'], commands: [cmd], now: now,
          out: out, err: StringBuffer()), 0);
      final preview = await cmd.run(context(['restore', '--account', account]));
      final snapshot = preview.data['snapshot'] as Map<String, Object?>;
      return (before: before, human: out.toString(), data: preview.data, snapshot: snapshot);
    }))!;
    final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentAccountProvider.overrideWith((ref) => account),
        libspSyncPrefsProvider.overrideWith((ref) => prefs),
        libspLocalChangesProvider(account).overrideWith((ref) async => LibspLocalChanges.unknown),
        libspSyncControllerProvider.overrideWith((ref) => LibspSyncController(
          service: (_) async => service,
          prefs: prefs,
          gate: LibspSyncStorage.gate,
          account: () => ref.read(currentAccountProvider),
        )),
      ],
      child: const MaterialApp(home: Scaffold(body: LibspSyncCard())),
    ));

    await tester.tap(find.text('从云端恢复'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    final title = (dialog.title as Text).data!;
    final body = (dialog.content as Column).children.whereType<Text>().map((text) => text.data!).toList();
    expect(result.data['confirmationTitle'], title);
    expect(result.data['confirmationText'], body.skip(1).join('\n'));
    expect(result.human, contains(title));
    for (final line in body) {
      expect(result.human, contains(line));
    }
    expect(result.human, contains(result.snapshot['label'] as String));
    expect(result.human, contains('留档失败则不会恢复'));
    final snapshotId = result.snapshot['snapshotId'];
    expect(result.human, contains('--force --snapshot-id $snapshotId'));
    expect(result.human, isNot(contains(_FakeRemote.privateWord)));

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect((remote.addCount, remote.deleteCount, store.localWrites), result.before);
  });

  for (final readFails in [false, true]) {
    testWidgets('GUI and CLI distinguish an absent cloud snapshot from a read failure: $readFails', (tester) async {
      const account = '2202500001';
      const empty = '云端还没有可恢复的快照，先点「立即同步」';
      const failed = '读取云端失败，请稍后重试。';
      if (readFails) {
        remote.beforeList = () async => throw StateError(_FakeRemote.privateWord);
      }
      final prefs = LibspSyncPrefsStore(open: kernel.libspSyncStorage);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentAccountProvider.overrideWith((ref) => account),
          libspSyncPrefsProvider.overrideWith((ref) => prefs),
          libspLocalChangesProvider(account).overrideWith((ref) async => LibspLocalChanges.unknown),
          libspSyncControllerProvider.overrideWith((ref) => LibspSyncController(
            service: (_) async => service,
            prefs: prefs,
            gate: LibspSyncStorage.gate,
            account: () => ref.read(currentAccountProvider),
          )),
        ],
        child: const MaterialApp(home: Scaffold(body: LibspSyncCard())),
      ));

      await tester.tap(find.text('从云端恢复'));
      await tester.pumpAndSettle();
      final snack = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
      expect(tester.widget<Text>(snack).data, readFails ? failed : empty);
      expect(find.textContaining(_FakeRemote.privateWord), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);

      final result = command().run(context(['restore', '--account', account]));
      if (readFails) {
        await expectLater(result, throwsA(isA<CliException>()
            .having((error) => error.code, 'code', CliErrorCode.network)
            .having((error) => error.message, 'message', failed)));
      } else {
        final preview = await result;
        expect(preview.data, containsPair('snapshot', null));
        expect(preview.human, contains('没有可恢复的快照'));
      }
      expect((remote.addCount, remote.deleteCount, store.localWrites), (0, 0, 0));
    });
  }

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

    expect(snapshot['label'], allOf(
      contains('的快照 · 仅偏好'),
      contains('另有你自己的 1 条订阅词，不会被改动'),
    ));
    expect(jsonEncode(preview.data), isNot(contains(_FakeRemote.privateWord)));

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

  test('cloud status reads once and shares the GUI restore summary without writing', () async {
    const account = '2202500001';
    final cmd = command();
    expect((await service.upload(account: account, nowMs: 1000)).ok, isTrue);
    final preview = await cmd.run(context(['restore', '--account', account]));
    final expected = await service.latestSummary();
    final before = (remote.addCount, remote.deleteCount, store.localWrites);
    var reads = 0;
    remote.beforeList = () async { reads++; };

    final status = await cmd.run(context(['status', '--account', account]));

    expect(reads, 1);
    expect(status.data['snapshot'], preview.data['snapshot']);
    expect(status.data['ownedWords'], greaterThan(0));
    expect(status.data['unrelatedWordsUntouched'], 1);
    expect(status.data['slots'], isNotEmpty);
    expect(status.human, contains(expected!.label));
    expect(jsonEncode(status.data), isNot(contains(_FakeRemote.privateWord)));
    expect(status.human, isNot(contains(_FakeRemote.privateWord)));
    expect((remote.addCount, remote.deleteCount, store.localWrites), before);
  });

  test('cloud status distinguishes an absent snapshot from a read failure', () async {
    const account = '2202500001';
    final cmd = command();
    final status = await cmd.run(context(['--account', account]));
    expect(status.data, containsPair('snapshot', null));
    expect(status.data['emptyState'], {'message': kLibspRestoreEmptyMessage});
    expect(status.human, contains(kLibspRestoreEmptyMessage));
    expect(status.data['unrelatedWordsUntouched'], 1);

    remote.beforeList = () async => throw StateError(_FakeRemote.privateWord);
    await expectLater(
      cmd.run(context(['status', '--account', account])),
      throwsA(isA<CliException>()
          .having((e) => e.code, 'code', CliErrorCode.network)
          .having((e) => e.message, 'message', kLibspRestorePreviewFailed)),
    );
    expect((remote.addCount, remote.deleteCount, store.localWrites), (0, 0, 0));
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

  test('manual upload records an unconfirmed receipt if service setup fails', () async {
    const account = '2202500001';
    final args = ['upload', '--force', '--account', account];
    await command().run(context(args));
    final writes = (remote.addCount, remote.deleteCount);
    final failing = LibrarySyncCommand(serviceFactory: (_, _) async {
      throw StateError(_FakeRemote.privateWord);
    });

    await expectLater(failing.run(context(args)), throwsA(isA<CliException>()
        .having((error) => error.code, 'code', CliErrorCode.network)
        .having((error) => error.message, 'message', isNot(contains(_FakeRemote.privateWord)))));

    final result = await command().run(context(['local-status']));
    expect(result.data['lastUploadResult'], allOf(
      containsPair('status', 'unconfirmed'),
      containsPair('automatic', false),
    ));
    expect(result.data['lastUploadedAt'], isNotNull);
    expect((remote.addCount, remote.deleteCount), writes);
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
  bool truncateAdds = false;
  bool allowOnlyFirstSlot = false;
  int? _firstSlot;
  bool keepDeletedWords = false;
  final refuseDelete = <int>{};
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
    if (allowOnlyFirstSlot) {
      final slot = decodeLibspWord(name)!.slot;
      _firstSlot ??= slot;
      if (slot != _firstSlot) throw StateError(privateWord);
    }
    words.add(LibspRemoteWord(
      subId: addCount + 1,
      subName: truncateAdds ? name.substring(0, 8) : name,
    ));
  }

  @override
  Future<void> deleteWord(int subId, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    deleteCount++;
    await beforeMutation?.call();
    if (!keepDeletedWords && !refuseDelete.contains(subId)) {
      words.removeWhere((word) => word.subId == subId);
    }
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
