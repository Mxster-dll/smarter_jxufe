import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';

class MaterialAwardEdit {
  const MaterialAwardEdit(this.id, {required this.excluded});

  final String id;
  final bool excluded;

  static bool matches(CliOptions options) =>
      options.rest.firstOrNull == 'material';

  static MaterialAwardEdit parse(CliOptions options, String usage) {
    const allowed = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    final rest = options.rest;
    if (rest.length != 3 ||
        (rest[1] != 'exclude' && rest[1] != 'restore') ||
        rest[2].trim().isEmpty ||
        options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    return MaterialAwardEdit(rest[2], excluded: rest[1] == 'exclude');
  }

  Future<CliCommandResult> run(
    CliRunContext ctx,
    String account,
    Future<({Set<String> ids, bool changed})> Function(
      String id, {required bool excluded}
    ) save,
  ) async {
    // Restoring a stale ignore entry also works after its source was deleted.
    if (excluded) {
      final store = await ctx.kernel.zcStore(account);
      final materials = await store.loadMaterials();
      if (!materials.any((material) => material.id == id)) {
        throw CliException(CliErrorCode.unavailable, '本账号没有指定的材料。');
      }
    }
    try {
      final result = await save(id, excluded: excluded);
      return CliCommandResult({
        'materialId': id,
        'excluded': result.ids.contains(id),
        'changed': result.changed,
      }, meta: const {'source': 'local-ledger'});
    } on AccountScopedListWriteException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }
}
