import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/zongce/domain/material_grouping.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_activity.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_engine.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_rules.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_tip_data.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_weights.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/materials/data/material_scan.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';

class MaterialsCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'list_materials',
      description: '读取本账号本地材料库与材料计分。',
      parameters: {
        'type': 'object',
        'properties': {
          'type': {'type': 'string', 'description': '材料显示名或类型名称包含的关键词'},
          'year': {'type': 'integer', 'minimum': 2000, 'maximum': 2100, 'description': '材料日期的自然年'},
        },
      },
    ),
    cachedByDefault: true,
    invocation: (args) {
      final year = args['year'];
      if (year != null && (year is! int || year < 2000 || year > 2100)) {
        throw CliUsageException('year 必须是 2000 到 2100 的整数。');
      }
      if (args['type'] != null && args['type'] is! String) {
        throw CliUsageException('type 必须是字符串。');
      }
      return emptyCliAiToolInvocation(args);
    },
    projectResult: (result, args, _) {
      final type = (args['type'] as String?)?.trim();
      final year = args['year'] as int?;
      if ((type == null || type.isEmpty) && year == null) return null;
      final all = (result as _MaterialsRead).materials;
      final items = filterMaterials(all, type: type, year: year);
      return cliAiJsonResult({
        'totalCount': all.length,
        'count': items.length,
        'items': [
          for (final item in items) {
            'id': item.id, 'typeId': item.typeId.name, 'name': item.displayName,
            'dateIso': item.dateIso, 'manualScore': item.manualScore,
            'points': zcMaterialValue(item), 'attachmentCount': item.files.length,
          },
        ],
        'groups': _groups(items),
      });
    },
  );

  @override
  String get name => 'materials';

  @override
  String get summary => '查看或维护本账号材料库及附件';

  @override
  String get usage =>
      'sjxufe materials [--account ID] [--cached]\n'
      '       materials types [--cached]\n'
      '       materials activities TYPE_ID [KEYWORD] [--cached]\n'
      '       materials scan IMAGE\n'
      '       materials images-to-pdf IMAGE... --output PATH\n'
      '       materials attachments MATERIAL_ID [--account ID] [--cached]\n'
      '       materials attachment MATERIAL_ID INDEX --output PATH [--account ID]\n'
      '       materials add --record-json JSON [--account ID]\n'
      '       materials edit MATERIAL_ID --record-json JSON [--account ID]\n'
      '       materials attach MATERIAL_ID PATH... [--account ID]\n'
      '       materials detach MATERIAL_ID INDEX [--account ID]\n'
      '       materials delete-preview MATERIAL_ID [--account ID] [--cached] [--human]\n'
      '       materials delete MATERIAL_ID --force [--account ID]';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (
    options.rest.firstOrNull
  ) {
    'add' || 'edit' || 'attach' || 'detach' || 'delete' || 'attachment' ||
    'images-to-pdf' => CliCachedMode.writes,
    'scan' => CliCachedMode.unavailable,
    _ => cachedMode,
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final action = args.firstOrNull;
    final valid = switch (action) {
      null => true,
      'types' || 'add' => args.length == 1,
      'activities' => args.length == 2 || args.length == 3,
      'attachments' || 'edit' || 'delete' || 'delete-preview' || 'scan' =>
        args.length == 2,
      'attachment' => args.length == 3,
      'detach' => args.length == 3,
      'attach' => args.length >= 3,
      'images-to-pdf' => args.length >= 2,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    if (action == 'delete' && !ctx.options.boolOf('force')) {
      throw CliUsageException(
        '删除材料前请先运行 materials delete-preview，再显式添加 --force 确认。',
      );
    }
    if (action != 'delete' && ctx.options.has('force')) {
      throw CliUsageException('--force 仅用于 materials delete。');
    }
    final recordWrite = action == 'add' || action == 'edit';
    if (!recordWrite && ctx.options.has('record-json')) {
      throw CliUsageException('--record-json 仅用于 materials add / edit。');
    }
    if (!{'images-to-pdf', 'attachment'}.contains(action) &&
        ctx.options.has('output')) {
      throw CliUsageException('--output 仅用于 materials images-to-pdf / attachment。');
    }
    final patch = recordWrite ? _materialPatch(ctx.options.opt('record-json')) : null;
    if (action == 'scan') return _scan(ctx, args[1]);
    if (action == 'images-to-pdf') return _exportPdf(ctx, args.sublist(1));
    if (action == 'attachment') return _exportAttachment(ctx, args[1], args[2]);
    if (action == 'activities') return _activities(args[1], args.elementAtOrNull(2));
    if (action == 'types') {
      return CliCommandResult({
        'items': [
          for (final spec in zcTypeSpecs)
            {
              'id': spec.id.name,
              'label': spec.label,
              'section': spec.section,
              'dimension': spec.dim,
              'aggregation': spec.agg.name,
              'cumulative': spec.cumulative,
              'needName': spec.needName,
              'needDate': spec.needDate,
              'needOrganization': spec.needOrg,
              'showsDate': true,
              'showsOrganization': spec.needOrg && spec.id != ZcTypeId.contest,
              'dateRequired': false,
              'organizationRequired': false,
              'needCategory': spec.needCat,
              'quantityLabel': spec.qtyLabel,
              'manualScore': spec.manualScore,
              'levels': spec.levels,
              'options': spec.opts,
              'hint': spec.hint,
            },
        ],
      }, meta: const {'source': 'catalog'});
    }
    final account = await _savedAccount(ctx);
    if (action == 'delete-preview') return _previewDeletion(ctx, account, args[1]);
    final store = await ctx.kernel.zcStore(account);
    if (cachedModeFor(ctx.options) == CliCachedMode.writes) {
      return _write(store, action!, args, patch);
    }
    final items = await store.loadMaterials();
    if (action == 'attachments') {
      final matches = items.where((item) => item.id == args[1]).toList();
      if (matches.length != 1) {
        throw CliException(CliErrorCode.unavailable, '没有找到指定的本地材料记录。');
      }
      final material = matches.single;
      final attachments = <Map<String, Object?>>[];
      for (var index = 0; index < material.files.length; index++) {
        final name = material.files[index];
        try {
          final path = store.fileAbsPath(name);
          final file = File(path);
          final exists = await file.exists();
          attachments.add({
            'index': index,
            'name': name,
            'path': path,
            'exists': exists,
            'bytes': exists ? await file.length() : null,
          });
        } on ZcFileException {
          throw CliException(CliErrorCode.unavailable, '材料记录含有无效的附件路径。');
        }
      }
      return CliCommandResult({
        'materialId': material.id,
        'materialName': material.name,
        'attachmentCount': attachments.length,
        'attachments': attachments,
      }, meta: const {'source': 'local-files'});
    }
    return _MaterialsRead({
      'items': items.map(_materialRow).toList(),
      'groups': _groups(items),
    }, items);
  }

  static List<Map<String, Object?>> _groups(List<ZcMaterial> items) => [
    for (final group in groupMaterialsByType(items)) {
      'typeId': group.typeId.name,
      'label': group.label,
      'count': group.count,
      'materialIds': [for (final material in group.materials) material.id],
    },
  ];

  Future<CliCommandResult> _exportAttachment(
    CliRunContext ctx,
    String materialId,
    String rawIndex,
  ) async {
    final index = int.tryParse(rawIndex);
    if (index == null || index < 0) {
      throw CliUsageException('附件 INDEX 必须是从 0 开始的整数。');
    }
    final outputPath = ctx.options.opt('output');
    if (outputPath == null || outputPath.trim().isEmpty) {
      throw CliUsageException('导出材料附件必须指定 --output PATH。');
    }
    final store = await ctx.kernel.zcStore(await _savedAccount(ctx));
    try {
      final items = await store.loadMaterials();
      final matches = items.where((item) => item.id == materialId).toList();
      if (matches.length != 1 || index >= matches.single.files.length) {
        throw CliException(CliErrorCode.unavailable, '没有找到指定的本地材料附件。');
      }
      final material = matches.single;
      final bytes = await store.readAttachmentBytes(material.files[index]);
      final output = File(outputPath);
      var createdOutput = false;
      try {
        await output.create(exclusive: true);
        createdOutput = true;
        await output.writeAsBytes(bytes, flush: true);
      } on FileSystemException {
        // Exclusive create can fail because a pre-existing (even empty) target
        // exists. Never remove it; cleanup is allowed only after our create won.
        if (createdOutput) {
          try {
            await output.delete();
          } on FileSystemException {
            // Best effort cleanup of a partial file created by this command.
          }
        }
        throw CliException(
          CliErrorCode.unavailable,
          '输出路径已存在或无法写入；不会覆盖已有文件。',
        );
      }
      return CliCommandResult({
        'exported': true,
        'materialId': material.id,
        'index': index,
        'name': material.files[index],
        'path': output.absolute.path,
        'bytes': bytes.length,
      }, meta: const {'source': 'local-files', 'write': true});
    } on ZcFileException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  static CliCommandResult _activities(String typeId, String? keyword) {
    final type = ZcTypeId.values.asNameMap()[typeId];
    final spec = zcTypeSpecOf[type];
    if (spec == null) {
      throw CliUsageException('未知材料类型；可用类型见 materials types。');
    }
    return CliCommandResult({
      'typeId': typeId,
      'items': [
        for (final item in zcActivityItems(spec))
          if (zcActivityMatches(item, keyword ?? ''))
            {
              'title': item.title,
              'group': item.group,
              'other': item.other,
              'draft': {
                'typeId': typeId,
                if (item.namePrefill != null) 'name': item.namePrefill,
                if (item.levelIdx != null) 'level': item.levelIdx,
                if (item.cat != null) 'cat': item.cat,
              },
            },
      ],
    }, meta: const {'source': 'catalog'});
  }

  static Map<String, Object?> _materialRow(ZcMaterial item) => {
    ...item.toJson()..remove('files'),
    'attachmentCount': item.files.length,
    'points': zcMaterialValue(item),
  };

  Future<CliCommandResult> _scan(CliRunContext ctx, String path) async {
    final config = (await ctx.kernel.aiSettings()).active;
    if (config == null || !config.ready) {
      throw CliException(
        CliErrorCode.unavailable,
        '尚未配置可用的 AI 助手。',
        hint: '先在 GUI「设置 → AI 助手」配置接口地址、模型和 API Key。',
      );
    }
    final Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      throw CliUsageException('无法读取指定的图片文件。');
    }
    try {
      final scan = await ctx.kernel.scanMaterial(bytes, config: config);
      return CliCommandResult({
        'draft': scan.draftJson(),
        'confidence': scan.confidence,
        'recognizedLevelIndex': scan.levelIndex,
        'recognizedOptionIndex': scan.optionIndex,
        'saved': false,
      }, meta: const {'source': 'ai-vision'});
    } on MaterialScanImageException catch (error) {
      throw CliUsageException(error.message);
    } catch (_) {
      throw CliException(
        CliErrorCode.network,
        'AI 识图失败：请求未成功或模型未返回可用的识别结果。',
        hint: '检查视觉模型配置和所选图片；CLI 不回显服务端错误细节。',
      );
    }
  }

  Future<CliCommandResult> _exportPdf(CliRunContext ctx, List<String> paths) async {
    final outputPath = ctx.options.opt('output');
    if (outputPath == null) throw CliUsageException('必须指定 --output PATH。');
    final output = File(outputPath);
    if (await FileSystemEntity.type(outputPath, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw CliUsageException('输出路径已存在，不会覆盖。');
    }
    final images = <Uint8List>[];
    for (var i = 0; i < paths.length; i++) {
      try {
        images.add(await File(paths[i]).readAsBytes());
      } on FileSystemException {
        throw CliUsageException('无法读取第 ${i + 1} 张图片。');
      }
    }
    final Uint8List pdf;
    try {
      pdf = await ctx.kernel.buildMaterialsPdf(images);
    } on FormatException catch (error) {
      throw CliUsageException(error.message);
    }
    try {
      await output.create(exclusive: true);
    } on FileSystemException {
      throw CliUsageException('输出路径已存在或无法创建，请检查父目录。');
    }
    try {
      await output.writeAsBytes(pdf, flush: true);
    } on FileSystemException {
      throw CliException(CliErrorCode.unavailable, 'PDF 写入失败，请检查输出文件。');
    }
    return CliCommandResult({
      'path': output.absolute.path,
      'pageCount': paths.length,
      'bytes': pdf.length,
    }, meta: const {'source': 'local-files', 'write': true});
  }

  Future<CliCommandResult> _previewDeletion(CliRunContext ctx, String account, String id) async {
    try {
      final plan = await ctx.kernel.previewZcMaterialDeletion(account, id);
      return CliCommandResult(
        {
          'previewOnly': true,
          'materialId': plan.material.id,
          'displayName': plan.material.displayName,
          'attachmentCount': plan.attachmentCount,
          'cleanupCandidateCount': plan.cleanupCandidateCount,
          'retainedAttachmentCount': plan.retainedAttachmentCount,
          'unverifiedAttachmentCount': plan.unverifiedAttachmentCount,
          'title': plan.title,
          'message': plan.message,
        },
        meta: const {'source': 'local'},
        human: [plan.title, plan.message].join('\n'),
      );
    } on ZcMaterialNotFoundException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on ZcFileException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  Future<CliCommandResult> _write(
    ZcStore store,
    String action,
    List<String> args,
    Map<String, dynamic>? patch,
  ) async {
    const meta = {'source': 'local', 'write': true};
    try {
      if (action == 'delete') {
        final removed = await store.deleteMaterial(args[1]);
        return CliCommandResult({
          'deleted': true,
          'materialId': removed.id,
          'attachmentCount': removed.files.length,
        }, meta: meta);
      }
      final ZcMaterial saved;
      if (patch != null) {
        saved = await store.saveMaterial(
          id: action == 'edit' ? args[1] : null,
          edit: (before) => _editMaterialRecord(before, patch),
        );
      } else {
        final index = action == 'detach' ? int.tryParse(args[2]) : null;
        if (action == 'detach' && (index == null || index < 0)) {
          throw CliUsageException('附件 INDEX 必须是从 0 开始的整数。');
        }
        saved = await store.updateMaterialAttachments(
          args[1],
          importPaths: action == 'attach' ? args.skip(2).toList() : const [],
          removeIndex: index,
        );
      }
      return CliCommandResult({'material': _materialRow(saved)}, meta: meta);
    } on FormatException catch (error) {
      throw CliUsageException(error.message);
    } on ZcMaterialNotFoundException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on ZcFileException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on FileSystemException {
      throw CliException(CliErrorCode.unavailable, '无法读写本地附件。');
    }
  }
}

Map<String, dynamic> _materialPatch(String? raw) {
  final Map<String, dynamic> patch;
  try {
    final decoded = raw == null ? null : jsonDecode(raw);
    if (decoded is! Map<String, dynamic> || decoded.isEmpty) {
      throw const FormatException();
    }
    patch = decoded;
  } on FormatException {
    throw CliUsageException('--record-json 必须是非空 JSON 对象。');
  }
  for (final entry in patch.entries) {
    final value = entry.value;
    final valid = switch (entry.key) {
      'typeId' => value is String && ZcTypeId.values.asNameMap().containsKey(value),
      'name' || 'dateIso' || 'org' || 'cat' || 'note' => value is String,
      'level' || 'opt' => value is int && value >= 0,
      'qty' => value is num && value.isFinite && value >= 0,
      'manualScore' => value == null || value is num && value.isFinite && value >= 0,
      'isTeam' => value == null || value is bool,
      'teamSize' || 'rank' => value == null || value is int && value > 0,
      _ => false,
    };
    if (!valid) throw CliUsageException('无效或不支持的材料字段：${entry.key}。ID 由内核管理；附件请使用 attach / detach。');
  }
  return patch;
}

ZcMaterial _editMaterialRecord(ZcMaterial? before, Map<String, dynamic> patch) {
  final fields = {...?before?.toJson(), ...patch};
  final type = ZcTypeId.values.asNameMap()[fields['typeId']];
  if (type == null) throw CliUsageException('新增材料必须指定 typeId；可用类型见 materials types。');
  for (final key in ['name', 'dateIso', 'org', 'cat', 'note']) {
    if (patch.containsKey(key)) fields[key] = (patch[key] as String).trim();
  }
  if (type == ZcTypeId.contest) {
    if (before == null && !patch.containsKey('isTeam')) fields['isTeam'] = false;
    if (!patch.containsKey('cat') &&
        (before?.typeId != type || patch.containsKey('name'))) {
      final hit = zcMatchContest(fields['name'] as String? ?? '');
      if (hit != null) fields['cat'] = hit.cat;
    }
    if (patch.containsKey('isTeam') && fields['isTeam'] != true &&
        !patch.containsKey('teamSize')) {
      fields.remove('teamSize');
    }
  } else {
    for (final key in ['isTeam', 'teamSize', 'rank']) {
      if (patch[key] != null) throw CliUsageException('$key 仅适用于学科竞赛。');
      fields.remove(key);
    }
  }
  return ZcMaterial.fromJson(fields);
}

/// AI 投影使用已读取的领域对象。直接命令只序列化原有的 data。
class _MaterialsRead extends CliCommandResult {
  _MaterialsRead(super.data, this.materials) : super(meta: const {'source': 'local'});
  final List<ZcMaterial> materials;
}

class ZongceCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_zongce',
      description: '读取本账号指定测评学年的五育测算、材料明细、总评与等第。',
      parameters: {
        'type': 'object',
        'properties': {
          'year': {'type': 'integer', 'minimum': 2000, 'maximum': 2100},
          'detail': {'type': 'boolean', 'description': 'true 展开全部计分明细和逐条材料贡献，false 只列前 12 条；省略沿用原 CLI 视图。'},
        },
      },
    ),
    invocation: (args) {
      final year = args['year'];
      if (year != null && year is! int) {
        throw CliUsageException('year 必须是整数。');
      }
      if (args['detail'] != null && args['detail'] is! bool) {
        throw CliUsageException('detail 必须是布尔值。');
      }
      return (
        positionals: const [],
        flags: {if (year is int) 'year-end': '$year'},
      );
    },
    projectResult: (result, args, _) {
      final detail = args['detail'];
      if (detail == null) return null;
      final materials = (result as _MaterialsRead).materials;
      final data = result.data;
      final details = data['details'] as List;
      final scores = data['scores'] as Map;
      return cliAiJsonResult({
        ...cliAiScalarFields(data, const ['yearEnd', 'yearLabel', 'total', 'overallGrade', 'materialCount']),
        'weights': cliAiScalarFields(data['weights'], const ['d', 'z', 't', 'm', 'l']),
        'scores': {
          for (final dim in ['deyu', 'zhiyu', 'tiyu', 'meiyu', 'laoyu'])
            dim: cliAiScalarFields(scores[dim], const ['score', 'grade']),
        },
        for (final source in ['weight', 'volunteer', 'tice'])
          source: cliAiScalarFields(data[source], const ['value', 'source']),
        'details': [
          for (final row in detail == true ? details : details.take(12))
            cliAiScalarFields(row, const ['label', 'value', 'auto']),
        ],
        if (detail == true) ...{
          'materials': _aiMaterialDetails(materials, data['contributingMaterialIds'] as Map),
          if (materials.length > 40) 'omittedMaterialCount': materials.length - 40,
        },
      });
    },
  );

  static List<Map<String, Object?>> _aiMaterialDetails(List<ZcMaterial> materials, Map ids) {
    final moral = (ids['deyu'] as List<String>).toSet();
    final contest = (ids['zhiyuContests'] as List<String>).toSet();
    return materials.take(40).map((m) {
      final points = zcMaterialValue(m);
      final counted = zcMaterialCounted(m, moral: moral, contest: contest);
      return {
        'name': m.displayName, 'type': m.spec.label, 'section': m.spec.section,
        'option': m.optionLabel, 'points': points,
        if (points != null && counted != null) 'counted': counted,
      };
    }).toList();
  }

  @override
  String get name => 'zongce';

  @override
  String get summary => '离线测算五育分数、总评和等次';

  @override
  String get usage =>
      'sjxufe zongce [--year-end YYYY] [--account ID] [--cached] [--refresh-curriculum] [--refresh-volunteer] [--refresh-tice]\n'
      '       sjxufe zongce manual set --values JSON [--year-end YYYY] [--account ID]\n'
      '       sjxufe zongce tice save [--year-end YYYY] [--account ID]\n'
      '       sjxufe zongce rules [SECTION_OR_RULE_ID] [--cached]\n'
      '       sjxufe zongce options [--cached]\n'
      '  志愿时长优先取手填值，否则默认读取对应学年的本地快照；显式刷新才联网。';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  static bool _isManualWrite(CliOptions options) =>
      options.rest.length == 2 &&
      options.rest[0] == 'manual' &&
      options.rest[1] == 'set';

  static bool _isTiceSave(CliOptions options) =>
      options.rest.length == 2 &&
      options.rest[0] == 'tice' &&
      options.rest[1] == 'save';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      _isManualWrite(options) || _isTiceSave(options) ? CliCachedMode.writes : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final options = ctx.options;
    final rest = options.rest;
    final manualValues = options.opt('values');
    if (rest.isNotEmpty && rest.first == 'rules') return _rules(options);
    if (rest.isNotEmpty && rest.first == 'options') return _choices(options, ctx.now);
    if (_isTiceSave(options)) return _saveTice(ctx);
    final refreshVolunteer = options.boolOf('refresh-volunteer');
    final refreshTice = options.boolOf('refresh-tice');
    final refreshCurriculum = options.boolOf('refresh-curriculum');
    if (_isManualWrite(options)) {
      if (ctx.offline || options.has('refresh-volunteer') ||
          options.has('refresh-tice') || options.has('refresh-curriculum') ||
          manualValues == null) {
        throw CliUsageException('manual set 需要 --values JSON，且不能与离线或刷新选项一起使用。\n$usage');
      }
      final yearEnd = options.has('year-end')
          ? options.intOpt('year-end') : zcDefaultYear(ctx.now);
      if (yearEnd == null || yearEnd < 1000 || yearEnd > 9999) {
        throw CliUsageException(usage);
      }
      final Map<String, dynamic> updates;
      try {
        final decoded = jsonDecode(manualValues);
        if (decoded is! Map<String, dynamic> || decoded.isEmpty) {
          throw const FormatException();
        }
        updates = decoded;
      } on FormatException {
        throw CliUsageException('--values 必须是非空 JSON 对象。');
      }
      final account = await _savedAccount(ctx);
      final store = await ctx.kernel.zcStore(account);
      try {
        final updated = await store.patchManual(yearEnd, updates);
        return CliCommandResult({
          'yearEnd': yearEnd,
          'manual': updated.toJson(),
          'updatedFields': updates.keys.toList()..sort(),
        }, meta: const {'source': 'local', 'write': true});
      } on FormatException catch (error) {
        throw CliUsageException(error.message);
      }
    }
    if (rest.isNotEmpty || options.has('values')) {
      throw CliUsageException(usage);
    }
    final yearEnd = options.has('year-end')
        ? options.intOpt('year-end') : zcDefaultYear(ctx.now);
    if (options.rest.isNotEmpty || yearEnd == null || yearEnd < 1000 || yearEnd > 9999) {
      throw CliUsageException(usage);
    }
    if (ctx.offline && refreshVolunteer) {
      throw CliUsageException('--cached 与 --refresh-volunteer 不能同时使用。');
    }
    if (ctx.offline && refreshTice) {
      throw CliUsageException('--cached 与 --refresh-tice 不能同时使用。');
    }
    if (options.has('refresh-curriculum') && (!refreshCurriculum || ctx.offline)) {
      throw CliUsageException('--refresh-curriculum 不接受值，不能与 --cached 或 --no-refresh 同用。');
    }
    final account = await _savedAccount(ctx);
    final store = await ctx.kernel.zcStore(account);
    final (materials, manual) = await (store.loadMaterials(), store.loadManual(yearEnd)).wait;
    final autoWeight = manual.weight == null
        ? await ctx.kernel.zcWeightFromGrades(account, yearEnd, cacheOnly: !refreshCurriculum)
        : null;
    double? liveVolunteer;
    final shouldRefreshVolunteer = refreshVolunteer && manual.volunteerHours == null;
    if (shouldRefreshVolunteer) {
      try {
        liveVolunteer = await ctx.kernel.zcAutoVolunteerHours(account, yearEnd);
      } on Exception {
        ctx.log('自动获取综测志愿时长失败。');
      }
    }
    final cachedVolunteer = manual.volunteerHours == null && liveVolunteer == null
        ? await ctx.kernel.cachedZcVolunteerHours(account, yearEnd) : null;
    final autoVolunteer = liveVolunteer ?? cachedVolunteer?.value;
    double? autoTice;
    final shouldRefreshTice = refreshTice && !manual.tMian;
    if (shouldRefreshTice) {
      try {
        autoTice = (await ctx.kernel.zcTiceReading(account, yearEnd))?.score;
      } on Exception {
        ctx.log('自动获取综测体测成绩失败。');
      }
    }
    final result = zcCalculate(
      materials,
      manual: autoTice == null ? manual : manual.copyWith(tScore: autoTice),
      autoWeight: autoWeight,
      autoVolunteer: autoVolunteer,
    );
    final moralIds = zcMoralContributingIds(materials, open: manual.openAccumulate);
    final contestIds = zcContestContributingIds(materials, open: manual.openAccumulate);
    final hasVolunteerHours = manual.volunteerHours != null || autoVolunteer != null;
    final volunteerPoints = hasVolunteerHours ? zcVolunteerScore(result.volunteerUsed) : null;
    Map<String, Object?> score(double value, String grade) => {'score': value, 'grade': grade};

    return _MaterialsRead({
      'yearEnd': yearEnd,
      'yearLabel': zcYearLabel(yearEnd),
      'materialCount': materials.length,
      'contributingMaterialIds': {
        'deyu': moralIds.toList(),
        'zhiyuContests': contestIds.toList(),
      },
      'manual': manual.toJson(),
      'scores': {
        'deyu': score(result.deyu, result.gD.name),
        'zhiyu': score(result.zhiyu, result.gZ.name),
        'tiyu': score(result.tiyu, result.gT.name),
        'meiyu': score(result.meiyu, result.gM.name),
        'laoyu': score(result.laoyu, result.gL.name),
      },
      'total': result.total,
      'overallGrade': result.overall.name,
      'weights': result.weights.toJson(),
      'weight': {
        'value': result.weightMissing ? null : result.weightUsed,
        'source': result.weightMissing ? 'unavailable' : (result.weightAuto ? 'cache' : 'manual'),
      },
      'volunteer': {
        'value': hasVolunteerHours ? result.volunteerUsed : null,
        'source': manual.volunteerHours != null
            ? 'manual'
            : (liveVolunteer != null ? 'live' : (cachedVolunteer != null ? 'cache' : 'unavailable')),
        if (cachedVolunteer != null) 'fetchedAt': cachedVolunteer.savedAt.toIso8601String(),
        if (shouldRefreshVolunteer && liveVolunteer == null) 'refresh': 'unavailable',
      },
      'volunteerTiers': [
        for (final (hours, points) in zcVolunteerTiers.reversed) {
          'hours': hours,
          'points': points,
          'reached': volunteerPoints == null ? null : volunteerPoints >= points,
        },
      ],
      'tice': {
        'value': manual.tMian ? 60 : (autoTice ?? manual.tScore),
        'source': manual.tMian ? 'exempt' : (autoTice == null ? 'local' : 'live'),
        if (shouldRefreshTice && autoTice == null) 'refresh': 'unavailable',
      },
      'details': [
        for (final row in result.details) {'label': row.label, 'value': row.value, 'auto': row.auto},
      ],
    }, materials);
  }

  static const _catalogMeta = {'source': 'local', 'account': null};
  static const _catalogFlags = {
    'account', 'data-dir', 'assets-dir', 'cached', 'no-refresh',
    'timeout', 'json', 'human', 'verbose',
  };

  Future<CliCommandResult> _saveTice(CliRunContext ctx) async {
    final options = ctx.options;
    final yearEnd = options.has('year-end')
        ? options.intOpt('year-end') : zcDefaultYear(ctx.now);
    if (ctx.offline || yearEnd == null || yearEnd < 1000 || yearEnd > 9999 ||
        options.flags.keys.any((key) => key != 'year-end' && !_catalogFlags.contains(key))) {
      throw CliUsageException('用法：sjxufe zongce tice save [--year-end YYYY] [--account ID]');
    }
    final account = await _savedAccount(ctx);
    final store = await ctx.kernel.zcStore(account);
    CliCommandResult exempt() => CliCommandResult({
      'yearEnd': yearEnd, 'status': 'exempt', 'score': null,
    }, meta: const {'source': 'local', 'write': false});
    if ((await store.loadManual(yearEnd)).tMian) return exempt();

    final double? score;
    try {
      score = (await ctx.kernel.zcTiceReading(account, yearEnd))?.score;
    } on TiceRequestException {
      throw CliException(CliErrorCode.network, '体测服务请求失败或响应格式异常。');
    }
    if (score == null) {
      throw CliException(CliErrorCode.unavailable, '未取得本人该学年的有效实测体测成绩。');
    }
    ctx.ensureActive();
    final save = store.fillMeasuredTice(yearEnd, score);
    if (save == null) return exempt();
    await save;
    return CliCommandResult({
      'yearEnd': yearEnd, 'status': 'saved', 'score': score,
    }, meta: const {'source': 'network', 'write': true});
  }

  static void _validateCatalog(CliOptions options, int maxArgs, String usage) {
    if (options.rest.length > maxArgs ||
        options.flags.keys.any((key) => !_catalogFlags.contains(key))) {
      throw CliUsageException(usage);
    }
  }

  static CliCommandResult _choices(CliOptions options, DateTime now) {
    _validateCatalog(options, 1, '用法：sjxufe zongce options [--cached]');
    final defaultYearEnd = zcDefaultYear(now);
    final range = zcYearPickerRange(latestEnd: defaultYearEnd, yearEnd: defaultYearEnd);
    return CliCommandResult({
      'defaultYearEnd': defaultYearEnd,
      'years': [
        for (var yearEnd = range.startYear + 1; yearEnd <= range.endYear; yearEnd++)
          {'yearEnd': yearEnd, 'label': zcYearLabel(yearEnd)},
      ],
      'weightPresets': {
        'default': ZcWeights.initial.toJson(),
        'even': ZcWeights.even.toJson(),
      },
      'weightTolerance': kZcWeightTolerance,
      'ranks': [for (final rank in ZcRank.values) {'id': rank.name, 'label': rank.label}],
    }, meta: _catalogMeta);
  }

  static CliCommandResult _rules(CliOptions options) {
    _validateCatalog(options, 2, '用法：sjxufe zongce rules [SECTION_OR_RULE_ID] [--cached]');
    if (options.rest.length == 1) {
      return CliCommandResult({
        'sections': zcTipRefs,
        'rules': [
          for (final entry in zcTipBlocks.entries)
            {'id': entry.key, 'title': entry.value.title},
        ],
      }, meta: _catalogMeta);
    }

    final key = options.rest[1];
    final section = zcTipRefs[key];
    if (section == null && !zcTipBlocks.containsKey(key)) {
      throw CliException(CliErrorCode.unavailable, '未找到指定综测规则或分节。');
    }
    return CliCommandResult({
      'section': section == null ? null : key,
      'rules': [for (final id in section ?? [key]) _ruleJson(id, zcTipBlocks[id]!)],
    }, meta: _catalogMeta);
  }

  static Map<String, Object?> _ruleJson(String id, ZcTipBlock block) => {
    'id': id,
    'title': block.title,
    'parts': [
      for (final part in block.parts)
        switch (part) {
          ZcTipRow() => {'kind': 'row', 'label': part.k, 'value': part.v},
          ZcTipTable() => {
            'kind': 'table', 'head': part.head, 'rows': part.rows, 'caption': part.cap,
          },
          _ => throw StateError('Unexpected zongce rule part'),
        },
    ],
  };
}

Future<String> _savedAccount(CliRunContext ctx) async {
  final account = await ctx.ensureAccount();
  if (await ctx.kernel.savedAccount(account) == null) {
    throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
  }
  return account;
}
