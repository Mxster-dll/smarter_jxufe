/// CLI adapter for the shared fill-form kernel and DOCX domain API.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/fill_form/domain/docx_fields.dart';
import 'package:smarter_jxufe/features/fill_form/domain/fill_form_years.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart' show zcYearLabel;

class FillFormCommand extends CliCommand {
  @override
  String get name => 'fill-form';
  @override
  String get summary => '扫描、预览并导出 DOCX 表单';
  @override
  String get usage =>
      'sjxufe fill-form years [--cached]\n'
      'sjxufe fill-form inspect --file PATH [--year YYYY [--refresh-volunteer]] [--account ID]\n'
      'sjxufe fill-form preview --file PATH [--values JSON_PATH | --values-stdin] [--year YYYY [--refresh-volunteer]] [--account ID]\n'
      'sjxufe fill-form export --file PATH --output PATH [--values JSON_PATH | --values-stdin] [--year YYYY [--refresh-volunteer]] [--account ID]';
  @override
  bool get needsLogin => false;
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final options = ctx.options;
    final subcommand = options.rest.firstOrNull;
    if (subcommand == 'years') return _years(ctx);
    if (options.rest.length != 1 || !const {'inspect', 'preview', 'export'}.contains(subcommand)) {
      throw CliUsageException(usage);
    }
    if (subcommand == 'preview' && options.has('output')) {
      throw CliUsageException('preview 只显示填写结果，不接受 --output。');
    }
    final sourcePath = options.opt('file');
    if (sourcePath == null || sourcePath.trim().isEmpty) {
      throw CliUsageException('--file 必须指定 .docx 模板。');
    }
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw CliException(CliErrorCode.usage, '模板文件不存在：$sourcePath');
    }
    final form = ctx.kernel.parseFillForm(await source.readAsBytes());
    if (form == null) {
      throw CliException(CliErrorCode.usage, '文件不是有效的 DOCX：$sourcePath');
    }
    final fileName = p.basename(source.path);
    final suggestedFileName = form.suggestedFileName(fileName);
    final emptyState = form.emptyState;
    final template = <String, Object?>{
      'title': form.title,
      'fileName': fileName,
      'displayTitle': form.displayTitle(fileName),
      'suggestedFileName': suggestedFileName,
      'paragraphCount': form.paragraphCount,
      'emptyState': emptyState == null ? null : {
        'reason': emptyState.reason,
        'title': emptyState.title,
        'message': emptyState.message,
        'actionLabel': emptyState.actionLabel,
      },
    };

    final yearText = options.opt('year');
    if (options.has('year') && yearText == null) {
      throw CliUsageException('--year 必须提供学年结束年份。');
    }
    final year = yearText == null
        ? fillFormDefaultYearEnd(ctx.now)
        : int.tryParse(yearText);
    if (year == null || year < 1900 || year > 9999) {
      throw CliUsageException('--year 必须是有效学年结束年份。');
    }
    final refreshVolunteer = options.boolOf('refresh-volunteer');
    if (refreshVolunteer && yearText == null) {
      throw CliUsageException('--refresh-volunteer 必须与 --year 一起使用。');
    }
    if (refreshVolunteer && ctx.offline) {
      throw CliUsageException('--refresh-volunteer 不能与 --cached 或 --no-refresh 同时使用。');
    }
    final accountArg = options.opt('account');
    if (options.has('account') && (accountArg == null || accountArg.trim().isEmpty)) {
      throw CliUsageException('--account 必须提供学号。');
    }
    late final String account;
    if (accountArg != null) {
      account = accountArg.trim();
      if (await ctx.kernel.savedAccount(account) == null) {
        throw CliException(
          CliErrorCode.notLoggedIn,
          '本地没有保存账号：$account',
          hint: '先登录该账号，或省略 --account 使用当前账号。',
        );
      }
    } else if (yearText != null) {
      account = await ctx.ensureAccount();
    } else {
      account = await ctx.kernel.resolveAccount();
    }
    final meta = <String, Object?>{'source': 'docx-and-local-cache'};
    Future<Map<String, String>> autoValues() async {
      final snapshot = await ctx.kernel.fillFormData(
        account, year, now: ctx.now, refreshVolunteer: refreshVolunteer,
      );
      if (account.isNotEmpty) {
        final cachedAt = snapshot.volunteerCachedAt;
        if (snapshot.volunteerLive) meta['source'] = 'docx-and-live-volunteer';
        meta['volunteer'] = {
          'source': snapshot.volunteerLive ? 'live' : (cachedAt == null ? 'unavailable' : 'cache'),
          if (snapshot.volunteerRefreshUnavailable) 'refresh': 'unavailable',
          if (cachedAt != null) 'fetchedAt': cachedAt.toIso8601String(),
        };
      }
      return ctx.kernel.autoFillForm(form, snapshot.data);
    }

    if (subcommand == 'inspect') {
      if (options.has('output') || options.has('values') || options.boolOf('values-stdin')) {
        throw CliUsageException('inspect 不接受 --output、--values 或 --values-stdin。');
      }
      final values = await autoValues();
      return CliCommandResult({
        ...template,
        'yearEnd': year,
        'account': account.isEmpty ? null : account,
        'fieldCount': form.scan.fields.length,
        'suggestedFieldCount': values.length,
        'fields': [for (final field in form.scan.fields) _fieldJson(field, values)],
        'sections': _sectionsJson(form.scan.fields, values),
      }, meta: meta);
    }

    final outputPath = options.opt('output');
    final File? output;
    if (subcommand == 'export') {
      if (outputPath == null || outputPath.trim().isEmpty) {
        throw CliUsageException('export 必须指定 --output，且不会覆盖已有文件。');
      }
      if (_normalizePath(sourcePath) == _normalizePath(outputPath)) {
        throw CliUsageException('输出路径不能与源模板相同。');
      }
      output = File(outputPath);
      if (await output.exists()) {
        throw CliUsageException('输出文件已存在，为保护数据不会覆盖：$outputPath');
      }
    } else {
      output = null;
    }
    if (options.has('values') && options.boolOf('values-stdin')) {
      throw CliUsageException('--values 与 --values-stdin 不能同时使用。');
    }
    var overrides = const <String, String>{};
    if (options.boolOf('values-stdin')) {
      final readLine = ctx.readInputLine;
      if (readLine == null) {
        throw CliUsageException('--values-stdin 需要从管道或重定向读取一行 UTF-8 JSON。');
      }
      String? input;
      try {
        input = await readLine();
      } catch (_) {
        throw CliUsageException('--values-stdin 输入无法读取；请提供一行字段 id 到文本的 JSON 对象。');
      }
      if (input == null) {
        throw CliUsageException('--values-stdin 未收到输入；请提供一行字段 id 到文本的 JSON 对象。');
      }
      overrides = _readValuesJson(input, sourceLabel: '--values-stdin');
    } else if (options.has('values')) {
      final valuesPath = options.opt('values');
      if (valuesPath == null || valuesPath.trim().isEmpty) {
        throw CliUsageException('--values 必须提供 JSON 文件路径。');
      }
      overrides = _readValuesJson(
        await File(valuesPath).readAsString(),
        sourceLabel: '--values',
      );
    }
    final fieldIds = form.scan.fields.map((field) => field.id).toSet();
    if (overrides.keys.any((id) => !fieldIds.contains(id))) {
      throw CliUsageException('输入含未知字段 id。');
    }
    final suggestions = await autoValues();
    final values = {...suggestions, ...overrides};
    final filledFieldIds = [
      for (final field in form.scan.fields)
        if ((values[field.id] ?? '').trim().isNotEmpty) field.id,
    ];
    if (output == null) {
      return CliCommandResult({
        'previewOnly': true,
        ...template,
        'yearEnd': year,
        'account': account.isEmpty ? null : account,
        'fieldCount': form.scan.fields.length,
        'suggestedFieldCount': suggestions.length,
        'fields': [for (final field in form.scan.fields) {
          ..._fieldJson(field, suggestions),
          'effectiveValue': values[field.id],
          'overridden': overrides.containsKey(field.id),
          'canRestore': canRestoreDocxField(suggestions[field.id], values[field.id]),
        }],
        'sections': _sectionsJson(form.scan.fields, values),
        'filledFieldIds': filledFieldIds,
      }, meta: meta);
    }
    final bytes = ctx.kernel.exportFillForm(form, values);
    if (bytes == null) throw CliException(CliErrorCode.internal, 'DOCX 写回失败。');
    ctx.ensureActive();
    try {
      await output.parent.create(recursive: true);
      await output.create(exclusive: true);
    } on FileSystemException {
      throw CliUsageException('输出文件已存在或无法创建，为保护数据不会覆盖：$outputPath');
    }
    try {
      await output.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (error) {
      throw CliException(CliErrorCode.internal, 'DOCX 写入失败：$error');
    }
    return CliCommandResult({
      'path': output.absolute.path,
      'title': form.title,
      'suggestedFileName': suggestedFileName,
      'fieldCount': form.scan.fields.length,
      'filledFieldIds': filledFieldIds,
    }, meta: meta);
  }

  CliCommandResult _years(CliRunContext ctx) {
    const allowed = {'cached', 'no-refresh', 'data-dir', 'assets-dir', 'timeout',
      'json', 'human', 'verbose'};
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((flag) => !allowed.contains(flag))) {
      throw CliUsageException('years 只列出学年候选，不接受模板、学年或账号参数。');
    }
    final range = fillFormYearPickerRange(ctx.now);
    final defaultEnd = range.initialYear + 1;
    return CliCommandResult({
      'defaultYearEnd': defaultEnd,
      'years': [for (var start = range.startYear; start < range.endYear; start++) {
        'yearStart': start,
        'yearEnd': start + 1,
        'label': zcYearLabel(start + 1),
      }],
    }, meta: const {'source': 'local-calendar-rule', 'account': null}, human: [
      '默认：${zcYearLabel(defaultEnd)}',
      for (var start = range.startYear; start < range.endYear; start++)
        '${start + 1}  ${zcYearLabel(start + 1)}',
    ].join('\n'));
  }
}

List<Map<String, Object?>> _sectionsJson(
  Iterable<DocxField> fields,
  Map<String, String> values,
) => [for (final section in docxFieldSections(fields)) {
  'title': section.title,
  'tableIndex': section.tableIndex,
  'fieldCount': section.fields.length,
  'filledCount': section.filledCount(values),
  'fieldIds': [for (final field in section.fields) field.id],
}];

Map<String, String> _readValuesJson(
  String source, {
  required String sourceLabel,
}) {
  dynamic decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw CliUsageException('$sourceLabel 不是有效 JSON。');
  }
  if (decoded is! Map || decoded.keys.any((key) => key is! String) ||
      decoded.values.any((value) => value is! String)) {
    throw CliUsageException('$sourceLabel 必须是字段 id 到文本的 JSON 对象。');
  }
  return <String, String>{
    for (final entry in decoded.entries)
      entry.key as String: entry.value as String,
  };
}

Map<String, Object?> _fieldJson(DocxField field, Map<String, String> values) => {
  'id': field.id,
  'kind': field.kind.name,
  'label': field.label,
  'context': field.context,
  'group': field.group,
  'hint': field.hint,
  'initial': field.initial,
  'suggestedValue': values[field.id],
  'column': field.column,
  if (field.listTable case final table?)
    'listTable': {
      'format': 'tsv',
      'materialRows': table.materialRows,
      'columns': [
        for (final column in table.columns)
          {'header': column.header, 'kind': column.kind.name},
      ],
    },
};

String _normalizePath(String path) =>
    File(path).absolute.path.replaceAll('\\', '/').toLowerCase();

