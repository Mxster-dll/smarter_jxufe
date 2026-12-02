import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';

class ClassroomAliasesCommand extends CliCommand {
  @override
  String get name => 'classroom-aliases';

  @override
  String get summary => '查看、登记或撤销 GUI 共用的本地教室别名';

  @override
  String get usage =>
      'sjxufe classroom-aliases [list]\n'
      'sjxufe classroom-aliases remember ALIAS --campus CODE --room CODE\n'
      'sjxufe classroom-aliases forget ALIAS\n'
      'sjxufe classroom-aliases undo TOKEN';

  // Only remember needs a login; the other actions are local.
  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final action = rest.isEmpty ? 'list' : rest.first;
    final writing = action == 'remember' || action == 'forget' || action == 'undo';
    const globalFlags = {
      'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose',
      'cached', 'no-refresh',
    };
    const rememberFlags = {'account', 'campus', 'room'};
    if ((!writing && action != 'list') ||
        (writing ? rest.length != 2 : rest.length > 1) ||
        ctx.options.flags.keys.any((flag) => !globalFlags.contains(flag) &&
            !(action == 'remember' && rememberFlags.contains(flag)))) {
      throw CliUsageException(usage);
    }
    if (writing && ctx.offline) {
      throw CliUsageException('修改教室别名不能与 --cached 一起使用。');
    }
    if ((action == 'remember' || action == 'forget') &&
        normalizePublicQueryName(rest[1]).isEmpty) {
      throw CliUsageException('教室别名不能为空。');
    }

    const meta = {'source': 'local-classroom-aliases'};
    if (action == 'undo') {
      final undo = _decodeUndo(rest[1]);
      if (undo == null) {
        throw CliUsageException('无效的撤销凭据，请使用 remember 返回的 undoToken。');
      }
      final changed = await ctx.kernel.undoClassroomAliasRegistration(undo);
      return CliCommandResult(
        {'changed': changed, 'status': changed ? 'undone' : 'conflict'},
        meta: meta,
        human: changed ? '已撤销这次登记。' : '相关别名已更改，未撤销这次登记。',
      );
    }
    if (action == 'forget') {
      final changed = await ctx.kernel.forgetClassroomAlias(rest[1]);
      return CliCommandResult(
        {'changed': changed},
        meta: meta,
        human: changed ? '已删除该别名。' : '没有找到该别名。',
      );
    }
    if (action == 'remember') {
      final campus = ctx.options.opt('campus')?.trim() ?? '';
      final room = ctx.options.opt('room')?.trim() ?? '';
      final codePattern = RegExp(r'^[A-Za-z0-9_-]+$');
      if (!codePattern.hasMatch(campus) || !codePattern.hasMatch(room)) {
        throw CliUsageException('登记别名需要提供有效的 --campus 与 --room 代码。');
      }
      final registration = await ctx.kernel.rememberClassroomAliasByCode(
        account: await ctx.ensureAccount(),
        campusCode: campus,
        roomCode: room,
        alias: rest[1],
      );
      if (registration == null) {
        throw CliUsageException(
          '该校区的教务清单中没有唯一匹配的实体教室。',
          hint: '用 public-options classrooms --campus CODE 查看可用教室。',
        );
      }
      final aliasKey = normalizePublicQueryName(rest[1]);
      final entry = registration.table.entries.firstWhere(
        (entry) => entry.aliasKey == aliasKey,
      );
      final undo = registration.undo;
      final token = undo == null ? null : _encodeUndo(undo);
      return CliCommandResult(
        {'entry': entry.toJson(), 'undoToken': token},
        meta: meta,
        human: token == null
            ? '「$aliasKey」已指向 ${entry.room.label}，没有改动。'
            : '已登记「$aliasKey」→ ${entry.room.label}。\n'
                '撤销：sjxufe classroom-aliases undo $token',
      );
    }

    final table = await ctx.kernel.classroomAliases();
    return CliCommandResult(
      {'count': table.length, 'entries': table.toJson()},
      meta: meta,
      human: table.isEmpty ? '没有登记教室别名。' : table.entries
          .map((entry) => '${entry.aliasKey}\t${entry.room.label}')
          .join('\n'),
    );
  }
}

const _undoVersion = 'v1.';

String _encodeUndo(ClassroomAliasUndo undo) =>
    '$_undoVersion${base64Url.encode(utf8.encode(jsonEncode(undo.toJson())))}';

ClassroomAliasUndo? _decodeUndo(String token) {
  if (!token.startsWith(_undoVersion)) return null;
  try {
    final bytes = base64Url.decode(token.substring(_undoVersion.length));
    return ClassroomAliasUndo.fromJson(jsonDecode(utf8.decode(bytes)));
  } on FormatException {
    return null;
  }
}
