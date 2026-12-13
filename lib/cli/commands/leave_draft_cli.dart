import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_gateway.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';

const leaveSubmitUsage =
    'sjxufe leave submit --approver USERNAME --force [--values FILE] [--prefill FILE]';

const leaveDraftUsage =
    'sjxufe leave draft show [--cached]\n'
    'sjxufe leave draft save --values FILE\n'
    'sjxufe leave draft clear --force\n'
    'sjxufe leave draft preview [--values FILE] [--prefill FILE] [--show-sensitive]\n'
    'sjxufe leave draft upload --file PATH --force\n'
    'sjxufe leave draft detach --force [--account ID]\n'
    'sjxufe leave draft attachment --output PATH';

Future<CliCommandResult> runLeaveDraft(CliRunContext ctx) async {
  final args = ctx.options.rest;
  final isSubmit = args.firstOrNull == 'submit';
  final action = isSubmit ? 'submit' : args.elementAtOrNull(1);
  final usesForm = action == 'preview' || isSubmit;
  String? pathOption(String name) {
    final value = ctx.options.opt(name)?.trim();
    return value == null || value.isEmpty ? null : value;
  }
  final path = pathOption('values');
  final prefillPath = pathOption('prefill');
  final approver = pathOption('approver');
  final uploadPath = pathOption('file');
  final exportPath = pathOption('output');
  final confirmed = ctx.options.boolOf('force');
  final allowed = {
    'account',
    'data-dir',
    'timeout',
    'json',
    'human',
    'verbose',
    if (action == 'show') ...['cached', 'no-refresh'],
    if (action == 'save' || usesForm) 'values',
    if (usesForm) 'prefill',
    if (action == 'preview') 'show-sensitive',
    if (action == 'clear' || action == 'upload' || action == 'detach' || isSubmit)
      'force',
    if (action == 'upload') 'file',
    if (action == 'attachment') 'output',
    if (isSubmit) 'approver',
  };
  final validFormPaths = (!ctx.options.has('values') || path != null) &&
      (!ctx.options.has('prefill') || prefillPath != null);
  final valid = switch (action) {
    'show' => true,
    'save' => path != null,
    'clear' || 'detach' => confirmed,
    'preview' =>
      validFormPaths &&
          (!ctx.options.has('show-sensitive') ||
              ctx.options.boolOf('show-sensitive')),
    'upload' => confirmed && uploadPath != null,
    'attachment' => exportPath != null,
    'submit' => isSubmit && confirmed && approver != null && validFormPaths,
    _ => false,
  };
  if (args.length != (isSubmit ? 1 : 2) ||
      !valid ||
      ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
    throw CliUsageException(
      isSubmit ? '请指定班主任账号并用 --force 确认提交；提交后不可撤回。' : '请检查请假草稿命令参数。',
      hint: isSubmit ? leaveSubmitUsage : leaveDraftUsage,
    );
  }

  final account = await ctx.ensureAccount();
  final store = await ctx.kernel.leaveApplicationDraftStore();
  const local = {'source': 'local-draft'};
  if (action == 'detach') {
    ctx.ensureActive();
    final removed = await store.detachMaterial(account);
    return CliCommandResult(
      {'removed': removed},
      meta: local,
      human: removed ? '已从本机草稿移除材料；未删除校方文件。' : '本机草稿没有可移除的材料。',
    );
  }
  final saved = store.read(account);
  if (action == 'show') {
    return CliCommandResult(_draftJson(saved), meta: local);
  }
  if (action == 'clear') {
    await store.clear(account);
    return CliCommandResult({'cleared': saved != null}, meta: local);
  }
  final draft = path == null ? saved : await _readValues(path, saved?.material);
  if (draft == null) {
    throw CliUsageException(
      usesForm ? '没有可用的草稿，请指定 --values FILE 或先保存草稿。' : '请先保存请假草稿。',
    );
  }
  if (action == 'save') {
    if (draft.end.isBefore(draft.start)) {
      throw CliUsageException('结束日期不能早于开始日期。');
    }
    await store.save(account, draft);
    return CliCommandResult(_draftJson(draft), meta: local);
  }

  final overrides = prefillPath == null
      ? const <String, dynamic>{}
      : await _readPrefill(prefillPath);
  final output = exportPath == null ? null : File(exportPath);
  final attachment = draft.material;
  if (output != null) {
    if (attachment == null) throw CliUsageException('草稿没有已上传的材料。');
    if (await FileSystemEntity.type(output.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw CliUsageException('输出文件已存在，不会覆盖。');
    }
  }

  try {
    final gateway = await ctx.kernel.leaveApplicationGateway(account: account);
    final prepared = await gateway.prepare();
    final session = prepared.session;
    if (uploadPath != null) {
      final file = File(uploadPath);
      final fileName = p.basename(file.path);
      final bytes = await _readMaterial(file, session.uploadPolicy.maxBytes);
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '未确认材料上传结果，请先核对草稿附件。',
        hint: 'sjxufe leave draft show',
      );
      ctx.beginRemoteWrite(uncertain);
      final LeaveMaterial material;
      try {
        material = await gateway.uploadMaterial(
          session: session,
          fileName: fileName,
          bytes: bytes,
        );
      } on DioException {
        throw uncertain;
      }
      var draftSaved = false;
      try {
        await store.save(account, draft.withMaterial(material));
        draftSaved = true;
      } catch (_) {
        ctx.log('材料已上传，但未能写入本地草稿。');
      }
      return CliCommandResult({
        'uploaded': true,
        'draftSaved': draftSaved,
        'attachment': _materialJson(material),
      }, meta: {'source': 'network'});
    }
    if (output != null && attachment != null) {
      final bytes = await gateway.fetchMaterialPreview(
        session: session,
        material: attachment,
      );
      try {
        await output.create(exclusive: true);
        await output.writeAsBytes(bytes, flush: true);
      } on FileSystemException {
        throw CliUsageException('无法创建输出文件；请确认目录存在且路径未被占用。');
      }
      return CliCommandResult({
        'path': output.absolute.path,
        'fileName': attachment.fileName,
        'sizeBytes': bytes.length,
      }, meta: {'source': 'network'});
    }

    final defaults = prepared.prefill;
    final form = draft.withPrefill(LeaveDraftPrefill(
      sex: overrides['sex'] as String? ?? defaults.sex,
      className: overrides['className'] as String? ?? defaults.className,
      dormitory: overrides['dormitory'] as String? ?? defaults.dormitory,
      phone: overrides['phone'] as String? ?? defaults.phone,
      parentPhone: overrides['parentPhone'] as String? ?? defaults.parentPhone,
    ));
    final errors = form.validate();
    if (isSubmit) {
      if (errors.isNotEmpty) {
        throw CliException(CliErrorCode.usage, '请假表单未通过校验。',
          details: {'validationErrors': errors},
        );
      }
      final matches = session.actors.where((actor) => actor.username == approver);
      final actor = matches.singleOrNull;
      if (actor == null) {
        throw CliUsageException('班主任账号不在本次候选中，或匹配不唯一。',
          hint: '请先用 sjxufe leave draft preview 查看候选。',
        );
      }
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '请假提交结果未知。请勿重复提交，先查请假列表核对。',
        hint: 'sjxufe leave list',
      );
      ctx.beginRemoteWrite(uncertain);
      final LeaveSubmissionReceipt receipt;
      try {
        receipt = await gateway.submit(session: session, draft: form, actor: actor);
      } on LeaveSubmissionUnknownException {
        throw uncertain;
      }
      var draftCleared = false;
      try {
        await store.clear(account);
        draftCleared = true;
      } catch (_) {
        ctx.log('申请已提交，但未能清理本地草稿。');
      }
      return CliCommandResult({
        'submitted': true,
        'message': receipt.message,
        'draftCleared': draftCleared,
      }, meta: {'source': 'network'});
    }
    return _preview(ctx, draft, session, form, errors);
  } on LeaveApplicationGuidMissingException catch (error) {
    throw CliException(CliErrorCode.unavailable, error.message);
  } on LeaveApiException catch (error) {
    throw CliException(CliErrorCode.network, error.message);
  } on DioException {
    throw CliException(CliErrorCode.network, '未能连接请假服务。');
  }
}

CliCommandResult _preview(
  CliRunContext ctx,
  LeaveSavedDraft draft,
  LeaveApplicationSession session,
  LeaveDraft form,
  List<String> errors,
) {
  final showPhones = ctx.options.boolOf('show-sensitive');
  return CliCommandResult(
    {
      ..._draftJson(draft),
      'days': form.days,
      'formValid': errors.isEmpty,
      'validationErrors': errors,
      'applicant': {
        'username': session.username,
        'name': session.name,
        'departmentName': session.departmentName,
        'sex': form.sex,
        'className': form.className,
        'dormitory': form.dormitory,
        if (showPhones) 'phone': form.phone,
        if (showPhones) 'parentPhone': form.parentPhone,
      },
      'approvers': [
        for (final actor in session.actors)
          {'username': actor.username, 'name': actor.name},
      ],
      'materialRequirements': {
        'extensions': session.uploadPolicy.extensions,
        'maxBytes': session.uploadPolicy.maxBytes,
        'maxFiles': session.uploadPolicy.maxFiles,
      },
    },
    meta: {'source': 'network'},
  );
}

Map<String, Object?> _draftJson(LeaveSavedDraft? draft) => {
  'values': draft == null
      ? null
      : {
          'type': draft.type.name,
          'leavesNanchang': draft.leavesNanchang,
          'start': _dateText(draft.start),
          'end': _dateText(draft.end),
          'reason': draft.reason,
          'promised': draft.promised,
          'classHours': draft.classHours,
        },
  'attachment': _materialJson(draft?.material),
};

Map<String, Object?>? _materialJson(LeaveMaterial? material) => material == null
    ? null
    : {'fileName': material.fileName, 'sizeBytes': material.sizeBytes};

Future<List<int>> _readMaterial(File file, int maxBytes) async {
  try {
    if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
      throw CliUsageException('--file 必须指向一个本地文件。');
    }
    final input = await file.open();
    try {
      if (await input.length() > maxBytes) {
        throw CliUsageException('材料超过学校限制的 $maxBytes 字节，请先压缩。');
      }
      return await input.read(maxBytes + 1);
    } finally {
      await input.close();
    }
  } on FileSystemException {
    throw CliUsageException('无法读取 --file 指定的材料。');
  }
}

Future<Map<String, dynamic>> _readJson(String path, String option) async {
  final Object? decoded;
  try {
    decoded = jsonDecode(await File(path).readAsString());
  } on FileSystemException {
    throw CliUsageException('无法读取 $option 指定的文件。');
  } on FormatException {
    throw CliUsageException('$option 必须是有效的 UTF-8 JSON。');
  }
  if (decoded is! Map<String, dynamic>) {
    throw CliUsageException('$option 必须是一个 JSON 对象。');
  }
  return decoded;
}

Future<Map<String, dynamic>> _readPrefill(String path) async {
  final values = await _readJson(path, '--prefill');
  const fields = {'sex', 'className', 'dormitory', 'phone', 'parentPhone'};
  if (values.entries.any((e) => !fields.contains(e.key) || e.value is! String)) {
    throw CliUsageException('--prefill 只接受性别、班级、宿舍及两项电话的字符串字段。');
  }
  return values;
}

Future<LeaveSavedDraft> _readValues(
  String path,
  LeaveMaterial? existing,
) async {
  final values = await _readJson(path, '--values');
  const fields = {
    'type',
    'leavesNanchang',
    'start',
    'end',
    'reason',
    'promised',
    'classHours',
    'removeAttachment',
  };
  if (values.keys.any((key) => !fields.contains(key))) {
    throw CliUsageException('草稿包含未知字段；只接受表单值，不接受流程参数或附件引用。');
  }
  String string(String field) {
    final value = values[field];
    if (value is String) return value;
    throw CliUsageException('$field 必须是字符串。');
  }

  bool boolean(String field) {
    final value = values[field];
    if (value is bool) return value;
    throw CliUsageException('$field 必须是布尔值。');
  }

  DateTime date(String field) {
    final raw = string(field);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) ||
        _dateText(parsed) != raw ||
        parsed.year < 1) {
      throw CliUsageException('$field 必须是有效的 YYYY-MM-DD 日期。');
    }
    return parsed;
  }

  final type = LeaveApplicationType.values.asNameMap()[string('type')];
  if (type == null) {
    throw CliUsageException(
      'type 只接受 personal、sick、classLeave 或 epidemicArea。',
    );
  }
  final removeAttachment =
      values.containsKey('removeAttachment') && boolean('removeAttachment');
  return LeaveSavedDraft(
    type: type,
    leavesNanchang: boolean('leavesNanchang'),
    start: date('start'),
    end: date('end'),
    reason: string('reason'),
    promised: boolean('promised'),
    classHours: string('classHours'),
    material: removeAttachment ? null : existing,
  );
}

String _dateText(DateTime value) => value.toIso8601String().split('T').first;
