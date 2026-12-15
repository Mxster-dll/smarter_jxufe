import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_subscribe_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_codec.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

enum _ClearCase { rejected, residual, readbackTimeout }

void main() {
  for (final scenario in _ClearCase.values) {
    test('library-sync clear receipt: ${scenario.name}', () async {
      final temp = await Directory.systemTemp.createTemp('libsp_clear_receipt');
      addTearDown(() => temp.delete(recursive: true));
      final kernel = await AppKernel.open(dataDir: temp.path);
      addTearDown(kernel.close);
      const account = '2202500001';
      final remote = _SyntheticRemote(scenario);
      final command = LibrarySyncCommand(
        serviceFactory: (_, _) async => LibspSyncService(
          remote: remote,
          store: _UnusedStore(),
          newId: () => fail('Clear must not generate a snapshot ID.'),
        ),
      );
      final context = CliRunContext(
        kernel: kernel,
        options: parseCliArgs([
          'library-sync', 'clear', '--force', '--account', account,
        ]),
        verbose: false,
        diagnostics: StringBuffer(),
        now: DateTime.utc(2026, 12, 1),
      );

      final residual = scenario == _ClearCase.residual;
      await expectLater(
        command.run(context),
        throwsA(isA<CliException>()
            .having((error) => error.code, 'code', CliErrorCode.network)
            .having((error) => error.details, 'details',
                residual ? {'deleted': 0, 'remaining': 1} : isNull)
            .having((error) => error.message, 'message',
                residual ? contains('仍') : kLibspClearUnconfirmed)),
      );
      expect(remote.deletedIds, [2]);
      expect(remote.reads, scenario == _ClearCase.rejected ? 1 : 2);
    });
  }
}

class _SyntheticRemote implements LibspRemote {
  _SyntheticRemote(this.scenario);

  final _ClearCase scenario;
  final deletedIds = <int>[];
  var reads = 0;

  static const _foreign = LibspRemoteWord(subId: 1, subName: 'synthetic-foreign');
  final _owned = LibspRemoteWord(
    subId: 2,
    subName: encodeLibspWords([1], slot: 0).single,
  );

  @override
  Future<List<LibspRemoteWord>> listWords() async {
    reads++;
    if (reads > 1 && scenario == _ClearCase.readbackTimeout) {
      throw TimeoutException('synthetic readback error');
    }
    return [_foreign, _owned];
  }

  @override
  Future<void> deleteWord(int subId, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    deletedIds.add(subId);
    if (scenario == _ClearCase.rejected) {
      throw LibspWriteRejectedException('synthetic rejection');
    }
  }

  @override
  Future<void> addWord(String name, {void Function()? beforeWrite}) async =>
      fail('Clear must not add words.');
}

class _UnusedStore implements LibspLocalStore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('Clear must not access the snapshot store: ${invocation.memberName}');
}
