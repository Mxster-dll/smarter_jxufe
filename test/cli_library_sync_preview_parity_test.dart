import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_local_store.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('manual sync preview renders counts without uploading', () async {
    final dataDir = await Directory.systemTemp.createTemp('library_sync_preview_');
    addTearDown(() => dataDir.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: dataDir.path);
    addTearDown(kernel.close);
    final remote = _PreviewRemote();
    final command = LibrarySyncCommand(
      serviceFactory: (_, account) async => LibspSyncService(
        remote: remote,
        newId: () => fail('preview generated a local ID'),
        store: HiveLibspLocalStore(
          account: account,
          openBox: (_) async => fail('preview accessed local payload'),
          openAccountBox: (_, _, {required migrateLegacy}) async =>
              fail('preview accessed local account payload'),
        ),
      ),
    );
    final result = await command.run(CliRunContext(
      kernel: kernel,
      options: parseCliArgs([
        'library-sync', 'upload', '--account', '00000001', '--human',
      ]),
      verbose: false,
      diagnostics: StringBuffer(),
      now: DateTime.utc(2026, 12, 1),
    ));

    expect(result.data, {
      'preview': true,
      'action': 'upload',
      'ownedWords': 0,
      'unrelatedWordsUntouched': 1,
      'confirmation': '--force',
    });
    expect(result.human, allOf(
      contains('立即同步预览（尚未上传）'),
      contains('云端同步词：0 条'),
      contains('其他订阅词：1 条（保留）'),
      contains('library-sync upload --force --account ID'),
      isNot(contains(_PreviewRemote.privateWord)),
    ));
    expect(remote.listCalls, 1);
  });
}

class _PreviewRemote implements LibspRemote {
  static const privateWord = 'synthetic-foreign-subscription';
  int listCalls = 0;

  @override
  Future<List<LibspRemoteWord>> listWords() async {
    listCalls++;
    return [const LibspRemoteWord(subId: 1, subName: privateWord)];
  }

  @override
  Future<void> addWord(String name, {void Function()? beforeWrite}) async =>
      fail('preview added a cloud word');

  @override
  Future<void> deleteWord(int subId, {void Function()? beforeWrite}) async =>
      fail('preview deleted a cloud word');
}
