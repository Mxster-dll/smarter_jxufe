import 'dart:io';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/cli_pdfium.dart';
import 'package:smarter_jxufe/cli/commands/leave_draft_cli.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';

/// Read applications and manage or submit the local application draft.
class LeaveCommand extends CliCommand {
  @override
  String get name => 'leave';
  @override
  String get summary => '查询本人请假、下载签章证明、管理草稿及提交申请';
  @override
  String get usage =>
      'sjxufe leave <list|detail INSTANCE_ID|approvals INSTANCE_ID>\n'
      'sjxufe leave proof INSTANCE_ID --output PATH [--format pdf|png]\n'
      '$leaveSubmitUsage\n'
      '$leaveDraftUsage';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) {
    if (options.rest.firstOrNull == 'submit') return CliCachedMode.writes;
    if (options.rest.firstOrNull != 'draft') return CliCachedMode.unavailable;
    return switch (options.rest.elementAtOrNull(1)) {
      'show' => CliCachedMode.readOnly,
      'save' || 'clear' || 'upload' => CliCachedMode.writes,
      _ => CliCachedMode.unavailable,
    };
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.isEmpty) throw CliUsageException('缺少请假子命令。', hint: usage);
    final subcommand = args.first;
    if (subcommand == 'draft' || subcommand == 'submit') return runLeaveDraft(ctx);
    final outputPath = ctx.options.opt('output')?.trim();
    var format = LeaveProofFormat.pdf;
    if (subcommand == 'proof') {
      if (args.length != 2 || args[1].trim().isEmpty) {
        throw CliUsageException('proof 需要 instance-id。', hint: usage);
      }
      if (outputPath == null || outputPath.isEmpty) {
        throw CliUsageException('proof 必须指定 --output PATH。', hint: usage);
      }
      if (ctx.options.has('format')) {
        format = switch (ctx.options.opt('format')) {
          'pdf' => LeaveProofFormat.pdf,
          'png' => LeaveProofFormat.png,
          _ => throw CliUsageException('--format 只接受 pdf 或 png。', hint: usage),
        };
      }
    } else if (ctx.options.has('output')) {
      throw CliUsageException('只有 proof 可用 --output。', hint: usage);
    } else if (ctx.options.has('format')) {
      throw CliUsageException('只有 proof 可用 --format。', hint: usage);
    }
    final account = await ctx.ensureAccount();
    final guid = (await ctx.kernel.platformGuid())?.trim();
    if (guid == null || guid.isEmpty) {
      throw CliException(
        CliErrorCode.unavailable,
        '未配置平台标识（GUID），无法读取请假记录。',
        hint: '先在 App 中完成平台标识配置。',
      );
    }
    final ds = ctx.kernel.leaveRemoteDataSource;
    switch (subcommand) {
      case 'list':
        if (args.length != 1) throw CliUsageException('参数数量不正确。', hint: usage);
        final records = await ds.fetchList(guid: guid, wxUsername: account);
        return CliCommandResult(
          {
            'items': records
                .map(
                  (r) => {
                    'instanceId': r.instanceId,
                    'statusFlag': r.statusFlag,
                    'inProgress': r.inProgress,
                    'defDescription': r.defDescription,
                    'sequenceName': r.sequenceName,
                    'formTitle': r.formTitle,
                    'curTaskName': r.curTaskName,
                    'startedByName': r.startedByName,
                    'startedByDept': r.startedByDept,
                    'startedByGroup': r.startedByGroup,
                    'startedAt': r.startedAt?.toIso8601String(),
                    'endedAt': r.endedAt?.toIso8601String(),
                  },
                )
                .toList(),
          },
          meta: {'source': 'network'},
        );
      case 'detail':
      case 'approvals':
        if (args.length != 2 || args[1].trim().isEmpty) {
          throw CliUsageException('需要提供 instance-id。', hint: usage);
        }
        final id = args[1].trim();
        if (args[0] == 'detail') {
          final v = await ds.fetchDetail(
            guid: guid,
            wxUsername: account,
            instanceId: id,
          );
          return CliCommandResult(
            {
              'detail': {
                'instanceId': v.instanceId,
                'statusName': v.statusName,
                'leaveType': v.leaveType,
                'reason': v.reason,
                'leaveStart': v.leaveStart,
                'leaveEnd': v.leaveEnd,
                'leaveDays': v.leaveDays,
                'appliedByName': v.appliedByName,
                'deptName': v.deptName,
                'className': v.className,
                'leaveNanchang': v.leaveNanchang,
                'classHours': v.classHours,
                'applyDate': v.applyDate,
                'sex': v.sex,
              },
            },
            meta: {'source': 'network'},
          );
        }
        final steps = await ds.fetchApprovals(
          guid: guid,
          wxUsername: account,
          instanceId: id,
        );
        return CliCommandResult(
          {
            'instanceId': id,
            'items': steps
                .map(
                  (s) => {
                    'actName': s.actName,
                    'sequenceName': s.sequenceName,
                    'comment': s.comment,
                    'assignName': s.assignName,
                    'assignDept': s.assignDept,
                    'operTime': s.operTime?.toIso8601String(),
                  },
                )
                .toList(),
          },
          meta: {'source': 'network'},
        );
      case 'proof':
        final output = File(outputPath!);
        if (await FileSystemEntity.type(output.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw CliUsageException('输出文件已存在，为保护数据不会覆盖：$outputPath');
        }
        if (format == LeaveProofFormat.png) await configureCliPdfium();
        final LeaveOfficialProof proof;
        try {
          final info = await ds.fetchDetail(
            guid: guid,
            wxUsername: account,
            instanceId: args[1].trim(),
          );
          proof = await ctx.kernel.leaveOfficialProof(
            account: account,
            info: info,
          );
        } on LeaveApiException catch (error) {
          throw CliException(CliErrorCode.network, error.message);
        }
        final export = await ctx.kernel.buildLeaveProofExport(proof, format);
        try {
          await output.parent.create(recursive: true);
        } on FileSystemException catch (error) {
          throw CliException(CliErrorCode.usage, '无法创建输出目录：$error');
        }
        RandomAccessFile? handle;
        try {
          await output.create(exclusive: true);
          handle = await output.open(mode: FileMode.writeOnly);
          await handle.writeFrom(export.bytes);
          await handle.flush();
        } on FileSystemException catch (error) {
          throw CliException(
            CliErrorCode.usage,
            '输出文件已存在或无法写入，为保护数据不会覆盖：$outputPath ($error)',
          );
        } finally {
          await handle?.close();
        }
        return CliCommandResult(
          {
            'path': output.absolute.path,
            'fileName': export.fileName,
            'mimeType': export.mimeType,
            'sizeInBytes': export.bytes.length,
          },
          meta: {'source': 'network'},
        );
      default:
        throw CliUsageException('未知请假子命令：${args[0]}', hint: usage);
    }
  }
}
