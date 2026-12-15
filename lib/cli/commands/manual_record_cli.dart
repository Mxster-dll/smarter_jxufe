import 'dart:convert';
import 'dart:io';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';
import 'package:smarter_jxufe/features/materials/data/manual_award_ledger.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';

export 'package:smarter_jxufe/cli/cli_options.dart' show parseCliCalendarDate;

class ManualRecordCli {
  const ManualRecordCli._(this.action, this.id, this.path);

  final String action;
  final String? id;
  final String? path;

  static bool matches(CliOptions options) =>
      options.rest.firstOrNull == 'record';

  static bool matchesPreview(CliOptions options) =>
      matches(options) && options.rest.elementAtOrNull(1) == 'preview';

  static ManualRecordCli parse(
    CliOptions options,
    String usage, {
    bool allowPreview = false,
  }) {
    const allowed = {
      'account',
      'data-dir',
      'assets-dir',
      'timeout',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
      'values',
      'force',
    };
    final rest = options.rest;
    final action = rest.length >= 2 ? rest[1] : '';
    final path = options.opt('values');
    final valid = switch (action) {
      'add' => rest.length == 2 && path != null && path.trim().isNotEmpty,
      'preview' =>
        allowPreview &&
            rest.length == 2 &&
            path != null &&
            path.trim().isNotEmpty,
      'edit' => rest.length == 3 && path != null && path.trim().isNotEmpty,
      'remove' =>
        rest.length == 3 && !options.has('values') && options.boolOf('force'),
      _ => false,
    };
    if (!valid ||
        (rest.length == 3 && rest[2].trim().isEmpty) ||
        options.flags.keys.any((key) => !allowed.contains(key)) ||
        (options.boolOf('force') && action != 'remove')) {
      throw CliUsageException(usage);
    }
    return ManualRecordCli._(action, rest.elementAtOrNull(2), path);
  }

  Future<CliCommandResult> run<T extends Object>({
    required ManualAwardLedger<T> ledger,
    required String Function() newId,
    required Set<String> fields,
    required Future<T> Function(String id, ManualRecordValues values) build,
    required Map<String, Object?> Function(T) encode,
  }) async {
    const meta = {'source': 'local-ledger'};
    try {
      if (action == 'remove') {
        final result = await ledger.remove(id!);
        return CliCommandResult({
          'id': id,
          'changed': result.changed,
        }, meta: meta);
      }
      final recordId = id ?? newId();
      final values = await readValues(fields);
      final record = await build(recordId, values);
      await ledger.save(record, replace: action == 'edit');
      return CliCommandResult({
        'id': recordId,
        'changed': true,
        'record': encode(record),
      }, meta: meta);
    } on ManualAwardRecordException catch (error) {
      throw CliUsageException(error.message);
    } on AccountScopedListWriteException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  Future<ManualRecordValues> readValues(Set<String> fields) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(await File(path!).readAsString());
    } on FileSystemException {
      throw CliUsageException('无法读取 --values 指定的文件。');
    } on FormatException {
      throw CliUsageException('--values 必须是有效的 UTF-8 JSON。');
    }
    if (decoded is! Map<String, dynamic>) {
      throw CliUsageException('--values 必须是一个 JSON 对象。');
    }
    for (final field in decoded.keys) {
      if (!fields.contains(field)) throw CliUsageException('不支持字段 $field。');
    }
    return ManualRecordValues._(decoded);
  }
}

class ManualRecordValues {
  const ManualRecordValues._(this._values);

  final Map<String, dynamic> _values;

  bool has(String key) => _values.containsKey(key);

  String? string(String key) {
    final value = _values[key];
    if (value == null) return null;
    if (value is String) return value.trim();
    throw CliUsageException('$key 必须是字符串。');
  }

  String requiredString(String key) {
    final value = string(key);
    if (value == null || value.isEmpty) throw CliUsageException('$key 不能为空。');
    return value;
  }

  bool boolean(String key, {bool fallback = false}) {
    if (!has(key)) return fallback;
    final value = _values[key];
    if (value is bool) return value;
    throw CliUsageException('$key 必须是布尔值。');
  }

  int? integer(String key, {required int min, int? max}) {
    final value = _values[key];
    if (value == null) return null;
    if (value is int && value >= min && (max == null || value <= max)) {
      return value;
    }
    final range = max == null ? '不小于 $min' : '在 $min 到 $max 之间';
    throw CliUsageException('$key 必须是 $range 的整数。');
  }

  int get teamSize {
    if (!has('teamSize')) return kMinTeamSize;
    return integer('teamSize', min: kMinTeamSize, max: kMaxTeamSize) ??
        (throw CliUsageException('teamSize 必须是整数。'));
  }

  T enumValue<T extends Enum>(String key, List<T> choices, {T? fallback}) {
    if (!has(key) && fallback != null) return fallback;
    final value = requiredString(key);
    for (final choice in choices) {
      if (choice.name == value) return choice;
    }
    final names = choices.map((choice) => choice.name).join('、');
    throw CliUsageException('$key 必须是：$names。');
  }

  DateTime? date(String key) {
    final value = string(key);
    if (value == null) return null;
    final parsed = parseCliCalendarDate(value);
    if (parsed == null) throw CliUsageException('$key 必须是有效的 YYYY-MM-DD。');
    return parsed;
  }
}
