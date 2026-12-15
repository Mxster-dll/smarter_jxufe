import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/cli_pdfium.dart';
import 'package:smarter_jxufe/cli/commands/leave_draft_cli.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_flowchart.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// Read applications and manage or submit the local application draft.
class LeaveCommand extends CliCommand {
  @override
  String get name => 'leave';
  @override
  String get summary => '查看请假流程图、查询本人请假、获取签章证明、管理草稿及提交申请';
  @override
  String get usage =>
      'sjxufe leave list [--page N] [--human]\n'
      'sjxufe leave approvals INSTANCE_ID\n'
      'sjxufe leave detail INSTANCE_ID [--with-approvals] [--show-sensitive --force]\n'
      'sjxufe leave flowchart [--cached]\n'
      'sjxufe leave proof INSTANCE_ID --output PATH [--format pdf|png]\n'
      'sjxufe leave proof-link INSTANCE_ID --show-sensitive --force\n'
      'sjxufe leave compress --file PATH --output IMAGE.jpg --max-bytes N [--cached]\n'
      '$leaveSubmitUsage\n'
      '$leaveDraftUsage';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) {
    if (options.rest.firstOrNull case 'flowchart' || 'compress') {
      return CliCachedMode.readOnly;
    }
    if (options.rest.firstOrNull == 'submit') return CliCachedMode.writes;
    if (options.rest.firstOrNull != 'draft') return CliCachedMode.unavailable;
    return switch (options.rest.elementAtOrNull(1)) {
      'show' => CliCachedMode.readOnly,
      'preview' when options.boolOf('use-defaults') => CliCachedMode.readOnly,
      'save' || 'clear' || 'upload' || 'detach' => CliCachedMode.writes,
      _ => CliCachedMode.unavailable,
    };
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.isEmpty) throw CliUsageException('缺少请假子命令。', hint: usage);
    final subcommand = args.first;
    final page = ctx.options.has('page') ? ctx.options.intOpt('page') : 1;
    if ((ctx.options.has('page') && subcommand != 'list') ||
        page == null || page < 1 || (subcommand == 'list' && args.length != 1)) {
      throw CliUsageException('--page 仅用于 leave list，页码须为正整数。', hint: usage);
    }
    final withApprovals = ctx.options.boolOf('with-approvals');
    if (ctx.options.has('with-approvals') &&
        (subcommand != 'detail' || !withApprovals)) {
      throw CliUsageException('只有 detail 可用 --with-approvals 开关。', hint: usage);
    }
    if (subcommand == 'draft' || subcommand == 'submit') return runLeaveDraft(ctx);
    final showSensitive = ctx.options.boolOf('show-sensitive');
    final forceSensitive = ctx.options.boolOf('force');
    if (subcommand == 'proof-link') {
      if (args.length != 2 || args[1].trim().isEmpty) {
        throw CliUsageException('proof-link 需要 instance-id。', hint: usage);
      }
      if (!showSensitive || !forceSensitive) {
        throw CliUsageException(
          '请假证明下载地址含个人信息，须同时指定 --show-sensitive --force。',
          hint: usage,
        );
      }
    } else if ((ctx.options.has('show-sensitive') || ctx.options.has('force')) &&
        (subcommand != 'detail' || !showSensitive || !forceSensitive)) {
      throw CliUsageException(
        '请假详情的个人字段须同时指定 --show-sensitive --force。',
        hint: usage,
      );
    }
    final outputPath = ctx.options.opt('output')?.trim();
    if (subcommand == 'compress') return _compress(ctx, outputPath);
    if (ctx.options.has('max-bytes')) {
      throw CliUsageException('只有 compress 可用 --max-bytes。', hint: usage);
    }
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
      throw CliUsageException('只有 proof 或 compress 可用 --output。', hint: usage);
    } else if (ctx.options.has('format')) {
      throw CliUsageException('只有 proof 可用 --format。', hint: usage);
    }
    if (subcommand == 'flowchart') {
      if (args.length != 1) {
        throw CliUsageException('flowchart 不接受位置参数。', hint: usage);
      }
      return _flowchart();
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
    switch (subcommand) {
      case 'list':
        ctx.ensureActive();
        final result = await ctx.kernel.leaveListPage(guid: guid, account: account, page: page);
        final records = result.records;
        return CliCommandResult(
          {
            'pagination': {
              'page': result.page,
              'pageSize': result.pageSize,
              'totalCount': result.totalCount,
              'hasNext': result.hasNext,
            },
            if (records.isEmpty) 'emptyState': {'message': leaveListEmptyMessage},
            'items': records
                .map(
                  (r) => {
                    'instanceId': r.instanceId,
                    'detailArgv': ['leave', 'detail', '--', r.instanceId],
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
                    'display': {
                      'title': r.displayTitle,
                      'status': r.displayStatus,
                      'subtitle': r.displaySubtitle,
                    },
                  },
                )
                .toList(),
          },
          meta: {'source': 'network'},
          human: records.isEmpty ? leaveListEmptyMessage : [
            '请假记录 · 第 ${result.page} 页 · ${records.length} 条',
            for (final record in records) ...[
              '${record.displayTitle} · ${record.displayStatus}',
              if (record.displaySubtitle.isNotEmpty) '  ${record.displaySubtitle}',
            ],
            '详情命令见 JSON 的 items[].detailArgv。',
          ].join('\n'),
        );
      case 'detail':
      case 'approvals':
        if (args.length != 2 || args[1].trim().isEmpty) {
          throw CliUsageException('需要提供 instance-id。', hint: usage);
        }
        final id = args[1].trim();
        if (subcommand == 'detail') {
          final bundle = withApprovals
              ? await ctx.kernel.leaveDetailWithApprovals(
                  guid: guid,
                  account: account,
                  instanceId: id,
                  requireOwnRecord: showSensitive,
                )
              : null;
          final v = bundle?.info ??
              await ctx.kernel.leaveDetail(
                guid: guid,
                account: account,
                instanceId: id,
                requireOwnRecord: showSensitive,
              );
          return CliCommandResult(
            {
              'detail': {
                'instanceId': v.instanceId,
                'statusName': v.statusName,
                'displayStatus': v.displayStatus,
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
                'hasMaterial': v.hasMaterial,
                'hasOfficialProof': v.hasOfficialProof,
                if (showSensitive) 'appliedByUsername': v.appliedByUsername,
                if (showSensitive) 'buildingDormitory': v.buildingDormitory,
                if (showSensitive) 'myPhone': v.myPhone,
                if (showSensitive) 'parentPhone': v.parentPhone,
                if (showSensitive) 'sex': v.sex,
              },
              if (bundle != null) 'approvals': _approvalData(bundle.timeline),
            },
            meta: {'source': 'network'},
          );
        }
        final timeline = await ctx.kernel.leaveApprovals(
          guid: guid,
          account: account,
          instanceId: id,
        );
        return CliCommandResult(
          {
            'instanceId': id,
            ..._approvalData(timeline),
          },
          meta: {'source': 'network'},
        );
      case 'proof-link':
        final info = await ctx.kernel.leaveDetail(
          guid: guid,
          account: account,
          instanceId: args[1].trim(),
          requireOwnRecord: true,
        );
        ctx.ensureActive();
        final proof = await ctx.kernel.leaveOfficialProof(account: account, info: info);
        return CliCommandResult(
          {
            'sourceUrl': proof.sourceUrl,
            'fileName': proof.fileName,
            'mimeType': LeaveProofFormat.pdf.mimeType,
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
        final info = await ctx.kernel.leaveDetail(
          guid: guid,
          account: account,
          instanceId: args[1].trim(),
        );
        final proof = await ctx.kernel.leaveOfficialProof(account: account, info: info);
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

  Future<CliCommandResult> _compress(CliRunContext ctx, String? outputPath) async {
    final inputPath = ctx.options.opt('file');
    final maxBytes = int.tryParse(ctx.options.opt('max-bytes') ?? '', radix: 10);
    if (ctx.options.rest.length != 1 || ctx.options.has('format') ||
        inputPath == null || inputPath.trim().isEmpty ||
        outputPath == null || outputPath.isEmpty) {
      throw CliUsageException('compress 需要 --file、--output 和 --max-bytes。', hint: usage);
    }
    if (maxBytes == null || maxBytes < 1) {
      throw CliUsageException('--max-bytes 须为正整数。', hint: usage);
    }
    if (!const {'.jpg', '.jpeg'}.contains(p.extension(outputPath).toLowerCase())) {
      throw CliUsageException('输出路径必须以 .jpg 或 .jpeg 结尾。', hint: usage);
    }
    final input = File(inputPath);
    final output = File(outputPath);
    try {
      if (await FileSystemEntity.type(output.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw CliUsageException('输出路径已存在，为保护数据不会覆盖：$outputPath');
      }
      if (await FileSystemEntity.type(input.path) != FileSystemEntityType.file) {
        throw CliUsageException('--file 必须指向可读取的普通文件。');
      }
      final bytes = await input.readAsBytes();
      final result = await ctx.kernel.prepareCompressedLeaveMaterial(
        bytes,
        maxBytes: maxBytes,
      );
      ctx.ensureActive();
      await output.create(exclusive: true);
      await output.writeAsBytes(result.bytes, flush: true);
      return CliCommandResult(
        {
          'path': output.absolute.path,
          'fileName': p.basename(output.path),
          'mimeType': 'image/jpeg',
          'width': result.width,
          'height': result.height,
          'sizeBytes': result.bytes.length,
        },
        meta: {'source': 'local-file', 'account': null},
      );
    } on FormatException catch (error) {
      throw CliUsageException(error.message);
    } on FileSystemException {
      throw CliUsageException('无法读取输入或创建输出文件；不会覆盖已有路径。');
    }
  }

  Map<String, Object?> _approvalData(LeaveApprovalTimeline timeline) => {
    'status': timeline.status.name,
    'emptyText': timeline.emptyText,
    'items': [
      for (final step in timeline.records)
        {
          'actName': step.actName,
          'displayActName': step.displayActName,
          'sequenceName': step.sequenceName,
          'comment': step.comment,
          'assignName': step.assignName,
          'assignDept': step.assignDept,
          'operTime': step.operTime?.toIso8601String(),
        },
    ],
    'trailingNode': switch (timeline.trailingNode) {
      final node? => {
        'kind': node.kind.name,
        'title': node.kind.title,
        'operation': node.operation,
      },
      null => null,
    },
  };

  CliCommandResult _flowchart() {
    const graph = AppKernel.leaveFlowchart;
    String nodeText(LeaveFlowNode node) =>
        node.label ?? '${graph.gatewayLabel} [${node.name}]';

    return CliCommandResult(
      {
        'title': graph.title,
        'nodes': [
          for (final node in graph.nodes)
            {'id': node.name, 'kind': node.kind.name, 'label': node.label},
        ],
        'edges': [
          for (final edge in graph.edges)
            {'from': edge.from.name, 'to': edge.to.name, 'label': edge.label},
        ],
      },
      meta: {'source': 'bundled'},
      human: [
        graph.title,
        for (final edge in graph.edges)
          '${nodeText(edge.from)} → ${nodeText(edge.to)}'
          '${edge.label == null ? '' : '（${edge.label}）'}',
      ].join('\n'),
    );
  }
}
