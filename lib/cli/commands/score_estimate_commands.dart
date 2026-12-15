import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_summary.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_chaoxing_application.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_memo_importer.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_composition.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_engine.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_models.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_model_guide.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_part_presets.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_memo.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_deadline.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_delete_impact.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_chaoxing_sync.dart';

class ScoreEstimateCommand extends CliCommand {
  @override
  List<CliAiToolDescriptor> get aiToolDescriptors => [
    aiToolDescriptor!,
    CliAiToolDescriptor(
      spec: const AiToolSpec(
        name: 'get_deadlines',
        description: '从 GUI 分数估计课程的本地截止日期中读取未来事项；沿用重复周期滚动和本期完成状态规则。',
        parameters: {
          'type': 'object',
          'properties': {
            'days': {'type': 'integer', 'minimum': 0, 'maximum': 365},
            'course': {'type': 'string'},
            'include_done': {'type': 'boolean'},
          },
        },
      ),
      cachedByDefault: true,
      invocation: (args) {
        final days = args['days'];
        final course = args['course'];
        final includeDone = args['include_done'];
        if (days != null && days is! int || course != null && course is! String ||
            includeDone != null && includeDone is! bool) {
          throw CliUsageException('days 应为整数，course 应为字符串，include_done 应为布尔值。');
        }
        if (days is int && (days < 0 || days > 365)) {
          throw CliUsageException('days 需在 0..365。');
        }
        return (positionals: const [], flags: const {'cached': 'true'});
      },
      projectResult: _deadlineProjection,
    ),
  ];

  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_score_estimate',
      description: '读取 GUI 分数估计模块的本地课程、分项和加权汇总；严格离线。可按课程名关键词过滤。',
      parameters: {
        'type': 'object',
        'properties': {
          'course': {'type': 'string'},
          'detail': {'type': 'boolean', 'description': 'true 展开计分分项，false 只给汇总和逐课估分；省略沿用原 CLI 视图。'},
        },
      },
    ),
    cachedByDefault: true,
    invocation: (args) {
      final course = args['course'];
      if (course != null && course is! String) {
        throw CliUsageException('course 必须是字符串。');
      }
      if (args['detail'] != null && args['detail'] is! bool) {
        throw CliUsageException('detail 必须是布尔值。');
      }
      return (
        positionals: const [],
        flags: {
          'cached': 'true',
          if (course is String && course.trim().isNotEmpty) 'query': course.trim(),
        },
      );
    },
    projectResult: _estimateProjection,
  );

  @override
  String get name => 'score-estimate';

  @override
  String get summary => '读取分数估计与加权汇总，编辑本地账本，从课表导入课程';

  @override
  String get usage =>
      'sjxufe score-estimate [--query TEXT | --course-id ID] [--goal SCORE] [--account ID] [--cached | --refresh-curriculum]\n'
      '  --course-id ID  只显示指定课程，并给出含／不含本课的加权对照\n'
      '  --goal SCORE  反推达到该总评所需的期末分（默认 85，与 GUI 初始值一致）\n'
      '  --refresh-curriculum  按 GUI 口径在缺缓存时请求培养方案与实践环节；不刷新教务成绩\n'
      'sjxufe score-estimate model\n'
      'sjxufe score-estimate import-schedule preview [--cached]\n'
      'sjxufe score-estimate import-schedule apply [--from-cache]\n'
      'sjxufe score-estimate sync-credits preview [--cached]\n'
      'sjxufe score-estimate sync-credits apply [--from-cache]\n'
      'sjxufe score-estimate sync-chaoxing [--force]\n'
      'sjxufe score-estimate sync-chaoxing preview --course-id ID [--cached]\n'
      'sjxufe score-estimate sync-chaoxing --course-id ID [--force --part-id ID]\n'
      'sjxufe score-estimate memo show|clear-text COURSE_ID\n'
      'sjxufe score-estimate memo set-text COURSE_ID TEXT\n'
      'sjxufe score-estimate memo add-images COURSE_ID FILE...\n'
      'sjxufe score-estimate memo image-path COURSE_ID FILE_NAME\n'
      'sjxufe score-estimate memo image-preview COURSE_ID FILE_NAME --json [--cached]\n'
      'sjxufe score-estimate memo remove-image-preview COURSE_ID FILE_NAME [--cached]\n'
      'sjxufe score-estimate memo remove-image COURSE_ID FILE_NAME --force\n'
      'sjxufe score-estimate course add --name NAME [课程选项]\n'
      'sjxufe score-estimate course update COURSE_ID [--name NAME] [课程选项] [--clear-final-score]\n'
      'sjxufe score-estimate course delete-preview COURSE_ID [--cached]\n'
      'sjxufe score-estimate course delete COURSE_ID --force\n'
      '  课程选项: --code CODE --daily-percent PCT --credits N --final-score N --note TEXT\n'
      'sjxufe score-estimate part presets [--cached]\n'
      'sjxufe score-estimate part add COURSE_ID [--preset ID] [分项选项]\n'
      '  未指定预设或选择 custom 时，须提供 --name；显式选项覆盖预设。\n'
      'sjxufe score-estimate part update COURSE_ID PART_ID [分项选项]\n'
      'sjxufe score-estimate part bump COURSE_ID PART_ID --delta=N（如 --delta=-1）\n'
      'sjxufe score-estimate part delete COURSE_ID PART_ID\n'
      '  分项选项: --name NAME --mode up|down|score --target N --current N --score N --cap N --note TEXT --source manual|chaoxing\n'
      'sjxufe score-estimate deadline reminders [--course-id ID] [--cached]\n'
      'sjxufe score-estimate deadline add COURSE_ID --title TITLE --due-at ISO-8601 [截止选项]\n'
      'sjxufe score-estimate deadline update COURSE_ID DEADLINE_ID [截止选项]\n'
      'sjxufe score-estimate deadline done|undone COURSE_ID DEADLINE_ID\n'
      'sjxufe score-estimate deadline delete-preview COURSE_ID DEADLINE_ID [--cached]\n'
      'sjxufe score-estimate deadline delete COURSE_ID DEADLINE_ID --force\n'
      '  截止选项: --title TITLE --due-at ISO-8601 --kind onlineCourse|homework|exam|other --repeat none|weekly|biweekly --note TEXT --remind true|false';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.isEmpty || _isPreview(options.rest, 'import-schedule') ||
          _isPreview(options.rest, 'sync-credits') ||
          _isPreview(options.rest, 'sync-chaoxing') || _isPartPresets(options.rest) ||
          _isDeadlineReminders(options.rest) || _isModel(options.rest) ||
          _deletion(options.rest)?.preview == true ||
          (options.rest.length > 1 && options.rest.first == 'memo' &&
              const {'show', 'image-path', 'image-preview'}.contains(options.rest[1]))
          ? cachedMode
          : CliCachedMode.writes;

  static bool _isPreview(List<String> args, String command) =>
      args.length == 2 && args[0] == command && args[1] == 'preview';

  static bool _isPartPresets(List<String> args) =>
      args.length == 2 && args[0] == 'part' && args[1] == 'presets';

  static bool _isDeadlineReminders(List<String> args) =>
      args.length == 2 && args[0] == 'deadline' && args[1] == 'reminders';

  static bool _isModel(List<String> args) =>
      args.length == 1 && args.single == 'model';

  static ({GeDeleteKind kind, bool preview})? _deletion(List<String> args) =>
      args.length < 2 ? null : switch ((args[0], args[1])) {
        ('course', 'delete' || 'delete-preview') =>
          (kind: GeDeleteKind.course, preview: args[1] == 'delete-preview'),
        ('deadline', 'delete' || 'delete-preview') =>
          (kind: GeDeleteKind.deadline, preview: args[1] == 'delete-preview'),
        ('memo', 'remove-image' || 'remove-image-preview') =>
          (kind: GeDeleteKind.memoImage, preview: args[1] == 'remove-image-preview'),
        _ => null,
      };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final opts = ctx.options;
    final deletion = _deletion(opts.rest);
    if (deletion != null) return _delete(ctx, deletion.kind, preview: deletion.preview);
    if (_isDeadlineReminders(opts.rest)) return _deadlineReminders(ctx);
    if (_isModel(opts.rest)) {
      _validateFlags(opts, const {});
      return CliCommandResult({
        'sections': [
          for (final section in GeModelSection.values) {
            'id': section.name,
            'title': section.title,
            'description': section.description,
          },
        ],
      }, meta: const {'source': 'local', 'account': null});
    }
    if (_isPartPresets(opts.rest)) {
      _validateFlags(opts, const {});
      return CliCommandResult({
        'presets': [
          for (final preset in gePartPresets)
            {
              'id': preset.id,
              'label': preset.label,
              'name': preset.name,
              'mode': preset.mode.name,
              'target': preset.target,
              'current': preset.current,
              'cap': preset.cap,
              'source': preset.source,
            },
        ],
      }, meta: const {'source': 'local', 'account': null});
    }
    if (opts.rest.isNotEmpty && opts.rest.first == 'import-schedule') {
      return _importSchedule(ctx);
    }
    if (opts.rest.isNotEmpty && opts.rest.first == 'memo') return _memo(ctx);
    if (opts.rest.isNotEmpty && opts.rest.first == 'sync-credits') {
      return _syncCredits(ctx);
    }
    if (opts.rest.isNotEmpty && opts.rest.first == 'sync-chaoxing') {
      return _syncChaoxing(ctx);
    }
    if (opts.rest.isNotEmpty) return _write(ctx, opts.rest);
    _validateFlags(opts, const {'query', 'course-id', 'goal', 'refresh-curriculum'});
    final refreshCurriculum = opts.boolOf('refresh-curriculum');
    if (opts.has('refresh-curriculum') && !refreshCurriculum) {
      throw CliUsageException('--refresh-curriculum 不接受参数值。');
    }
    if (refreshCurriculum && ctx.offline) {
      throw CliUsageException('--refresh-curriculum 不能与 --cached 或 --no-refresh 同时使用。');
    }
    final query = _text(opts, 'query');
    final courseId = _text(opts, 'course-id', nonEmpty: true);
    if (courseId != null && opts.has('query')) {
      throw CliUsageException('--course-id 与 --query 不能同时使用。');
    }
    final goal = opts.has('goal') ? opts.doubleOpt('goal') : 85.0;
    if (goal == null || !goal.isFinite || goal < 0 || goal > 100) {
      throw CliUsageException('--goal 必须是 0 到 100 之间的数字。');
    }
    final account = await _savedAccount(ctx);
    final report = await ctx.kernel.scoreEstimateReport(
      account, compareCourseId: courseId, cacheOnly: !refreshCurriculum,
    );
    final summary = report.data.summary;
    final impact = report.data.courseImpact;
    if (courseId != null && impact == null) {
      throw CliException(CliErrorCode.unavailable, '未找到指定课程。');
    }
    final homeworkSync = courseId == null ? null : await ctx.kernel
        .scoreEstimateChaoxing(account)
        .previewCourse(report.courses.firstWhere((course) => course.id == courseId));
    return CliCommandResult({
      'goal': goal,
      'courses': [
        for (var i = 0; i < report.courses.length; i++)
          if (courseId != null ? report.courses[i].id == courseId :
              (query == null || report.courses[i].name.contains(query) ||
                report.courses[i].courseCode.contains(query)))
            _course(report.courses[i], report.data.scores[i], goal: goal, now: ctx.now),
      ],
      'weighted': {
        'average': summary.average,
        'totalCredits': summary.totalCredits,
        'count': summary.count,
        'gradesCount': summary.gradesCount,
        'gradesCredits': summary.gradesCredits,
        'estimateCount': summary.estimateCount,
        'estimateCredits': summary.estimateCredits,
        'pendingCount': report.data.pendingCount,
      },
      'hasCurriculumCredits': report.hasCurriculumCredits,
      if (homeworkSync != null) 'homeworkSync': _homeworkSync(homeworkSync, preview: true),
      if (impact != null) 'courseImpact': {
        'courseId': courseId,
        'withCourseAverage': impact.withCourseAverage,
        'withoutCourseAverage': impact.withoutCourseAverage,
        'delta': impact.delta,
        'exclusionReason': impact.exclusion?.name,
      },
    }, meta: {'source': refreshCurriculum ? 'local-and-curriculum' : 'local'});
  }

  Future<CliCommandResult> _deadlineReminders(CliRunContext ctx) async {
    _validateFlags(ctx.options, const {'course-id'});
    final courseId = _text(ctx.options, 'course-id', nonEmpty: true);
    final plan = await ctx.kernel.previewScoreEstimateDeadlineReminders(
      await _savedAccount(ctx), now: ctx.now, courseId: courseId,
    );
    if (plan == null) {
      throw CliException(CliErrorCode.unavailable, '未找到指定课程。');
    }
    return CliCommandResult({
      'scheduled': false,
      'reminders': [
        for (final reminder in plan) {
          'id': reminder.id,
          'courseId': reminder.courseId,
          'deadlineId': reminder.deadlineId,
          'title': reminder.title,
          'body': reminder.body,
          'when': reminder.when.toIso8601String(),
        },
      ],
    }, meta: const {'source': 'local'});
  }

  Future<CliCommandResult> _memo(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.length < 3 || args[2].trim().isEmpty) throw CliUsageException(usage);
    final action = args[1];
    final valid = switch (action) {
      'show' || 'clear-text' => args.length == 3,
      'set-text' || 'image-path' || 'image-preview' => args.length == 4,
      'add-images' => args.length >= 4,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    _validateFlags(ctx.options, const {});
    if (action == 'image-preview' &&
        (!ctx.options.boolOf('json') ||
            ctx.options.boolOf('human') ||
            args[3].trim().isEmpty)) {
      throw CliUsageException(
        '用法：sjxufe score-estimate memo image-preview COURSE_ID FILE_NAME --json',
      );
    }
    final account = await _savedAccount(ctx);
    final app = ctx.kernel.scoreEstimateMemo(account);
    final id = args[2];
    try {
      final Map<String, Object?> data;
      switch (action) {
        case 'show':
          data = _memoJson(await app.read(id));
        case 'set-text':
        case 'clear-text':
          data = _memoJson(await app.setText(id, action == 'set-text' ? args[3] : ''));
        case 'add-images':
          final out = await app.addImages(id, [
            for (final path in args.skip(3))
              GeMemoSourceFile(name: p.basename(path), path: p.absolute(path)),
          ]);
          data = {
            ..._memoJson(out.memo),
            'added': [for (final image in out.result.added) image.toJson()],
            'skipped': [
              for (final image in out.result.skipped)
                {'name': image.name, 'reason': image.reason.name},
            ],
          };
        case 'image-path':
          final path = await app.imagePath(id, args[3]);
          if (path == null) throw CliException(CliErrorCode.cacheMiss, '本地图片文件缺失。');
          data = {'fileName': args[3], 'path': path};
        case 'image-preview':
          final preview = await app.imagePreview(id, args[3]);
          if (preview == null) {
            throw CliException(CliErrorCode.cacheMiss, '本地备忘录图片缺失或不可读。');
          }
          data = {
            'fileName': args[3],
            'mimeType': preview.mimeType,
            'base64': base64Encode(preview.bytes),
          };
        default:
          throw CliUsageException(usage);
      }
      return CliCommandResult({'courseId': id, ...data}, meta: const {'source': 'local'});
    } on FormatException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on StateError catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  static Map<String, Object?> _memoJson(GeMemo memo) => {
    'text': memo.text,
    'imageCount': memo.imageCount,
    'images': [for (final image in memo.images) image.toJson()],
  };

  Future<CliCommandResult> _delete(
    CliRunContext ctx, GeDeleteKind kind, {required bool preview,
  }) async {
    final opts = ctx.options;
    final args = opts.rest;
    if (args.length != (kind == GeDeleteKind.course ? 3 : 4) ||
        args.skip(2).any((id) => id.trim().isEmpty)) {
      throw CliUsageException(usage);
    }
    _validateFlags(opts, preview ? const {} : const {'force'});
    if (!preview && !opts.boolOf('force')) {
      throw CliUsageException('删除需要显式传入 --force；可先运行 ${args[0]} ${args[1]}-preview 查看影响。');
    }
    final account = await _savedAccount(ctx);
    final courseId = args[2];
    final itemId = args.length == 4 ? args[3] : null;
    const meta = {'source': 'local'};
    final target = {
      'courseId': courseId,
      if (kind == GeDeleteKind.course) 'id': courseId,
      if (kind == GeDeleteKind.deadline) 'id': itemId,
      if (kind == GeDeleteKind.memoImage) 'fileName': itemId,
      if (kind != GeDeleteKind.memoImage) 'systemRemindersUpdated': false,
    };
    try {
      if (preview) {
        final impact = await ctx.kernel.previewScoreEstimateDeletion(
          account: account, kind: kind, courseId: courseId, itemId: itemId,
        );
        return CliCommandResult({
          ...target,
          'title': impact.title,
          'message': impact.message,
          'deleted': false,
          'requiresForce': true,
        }, meta: meta, human: [
          impact.title,
          impact.message,
          if (kind != GeDeleteKind.memoImage) 'CLI 不修改系统提醒排期。',
          '确认删除时，使用对应的删除命令并加上 --force。',
        ].join('\n'));
      }
      Map<String, Object?> details = const {};
      switch (kind) {
        case GeDeleteKind.course:
          await ctx.kernel.deleteScoreEstimateCourse(account: account, id: courseId);
        case GeDeleteKind.deadline:
          await ctx.kernel.deleteScoreEstimateDeadline(
            account: account, courseId: courseId, deadlineId: itemId!,
          );
        case GeDeleteKind.memoImage:
          details = _memoJson(await ctx.kernel.scoreEstimateMemo(account)
              .removeImage(courseId, itemId!));
      }
      return CliCommandResult({...target, ...details, 'deleted': true}, meta: meta);
    } on StateError catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  Future<CliCommandResult> _importSchedule(CliRunContext ctx) async {
    final opts = ctx.options;
    final previewOnly = _isPreview(opts.rest, 'import-schedule');
    if (!previewOnly && (opts.rest.length != 2 || opts.rest[1] != 'apply')) {
      throw CliUsageException(usage);
    }
    _validateFlags(opts, previewOnly ? const {} : const {'from-cache'});
    final cachedOnly = previewOnly ? ctx.offline : (_bool(opts, 'from-cache') ?? false);
    final account = await _savedAccount(ctx);
    final importer = ctx.kernel.scoreEstimateScheduleImport(account);
    final preview = await importer.preview(now: ctx.now, cachedOnly: cachedOnly);
    if (preview == null) {
      throw CliException(
        CliErrorCode.cacheMiss,
        '本地没有可用的本学期课表缓存。',
        hint: '先运行 sjxufe score-estimate import-schedule preview 联网取一次。',
      );
    }
    final added = previewOnly ? const <GeCourse>[] : await importer.apply(preview, now: ctx.now);
    return CliCommandResult({
      'term': {'xn': preview.term.xn, 'xq': preview.term.xq},
      'applied': !previewOnly,
      'skipped': preview.skipped + (previewOnly ? 0 : preview.candidates.length - added.length),
      'count': previewOnly ? preview.candidates.length : added.length,
      if (previewOnly) 'confirmation': preview.confirmation?.toJson(),
      'courses': previewOnly
          ? [
              for (final item in preview.candidates)
                {
                  'name': item.name, 'courseCode': item.courseCode,
                  'credits': item.credits, 'teacher': item.teacher, 'note': item.note,
                },
            ]
          : [for (final course in added) _courseFieldsJson(course)],
    }, meta: {'source': preview.fromCache ? 'cache' : 'live'});
  }

  Future<CliCommandResult> _syncCredits(CliRunContext ctx) async {
    final opts = ctx.options;
    final previewOnly = _isPreview(opts.rest, 'sync-credits');
    if (!previewOnly && (opts.rest.length != 2 || opts.rest[1] != 'apply')) {
      throw CliUsageException(usage);
    }
    _validateFlags(opts, previewOnly ? const {} : const {'from-cache'});
    final cachedOnly = previewOnly ? ctx.offline : (_bool(opts, 'from-cache') ?? false);
    final sync = ctx.kernel.scoreEstimateCreditSync(await _savedAccount(ctx));
    final preview = await sync.preview(cachedOnly: cachedOnly);
    if (preview == null) {
      throw CliException(cachedOnly ? CliErrorCode.cacheMiss : CliErrorCode.unavailable,
          '未取得本专业培养方案。');
    }
    final changes = previewOnly ? preview.changes : await sync.apply(preview);
    return CliCommandResult({
      'majorName': preview.index.majorName,
      'applied': !previewOnly,
      'count': changes.length,
      'skipped': preview.changes.length - changes.length,
      'unmatched': preview.unmatched,
      if (previewOnly) 'confirmation': preview.confirmation?.toJson(),
      'changes': [
        for (final change in changes)
          {
            'courseId': change.course.id,
            'name': change.course.name,
            'previousCredits': change.course.credits,
            'credits': change.next,
          },
      ],
    });
  }

  Future<CliCommandResult> _syncChaoxing(CliRunContext ctx) async {
    final opts = ctx.options;
    final preview = _isPreview(opts.rest, 'sync-chaoxing');
    if (!preview && opts.rest.length != 1) throw CliUsageException(usage);
    _validateFlags(opts, preview ? const {'course-id'} : const {'force', 'course-id', 'part-id'});
    final courseId = _text(opts, 'course-id', nonEmpty: true);
    final partId = _text(opts, 'part-id', nonEmpty: true);
    final force = _bool(opts, 'force') ?? false;
    if (preview && courseId == null) throw CliUsageException('预览须指定 --course-id。');
    if (partId != null && (courseId == null || !force)) {
      throw CliUsageException('--part-id 须与 --course-id 和 --force 一起使用。');
    }
    if (courseId != null && force && partId == null) {
      throw CliUsageException('确认转换单门课的作业分项须指定预览返回的 --part-id。');
    }
    final account = await _savedAccount(ctx);
    final app = ctx.kernel.scoreEstimateChaoxing(account);
    final List<GeHomeworkSync> results;
    try {
      if (preview) {
        return CliCommandResult({
          'applied': false,
          'homeworkSync': _homeworkSync(await app.previewCourseById(courseId!), preview: true),
        }, meta: const {'source': 'cache'});
      }
      results = courseId == null ? await app.syncAll(force: force) : [
        await app.syncCourse(courseId, force: force, expectedPartId: partId),
      ];
    } on GeHomeworkTargetError catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
    final changes = [for (final result in results) if (result.change != null) result.change!];
    return CliCommandResult({
      'applied': true,
      'count': changes.length,
      if (courseId != null) 'homeworkSync': _homeworkSync(results.single),
      'skipped': {
        for (final state in GeHomeworkSyncState.values)
          if (state != GeHomeworkSyncState.updated)
            state.name: results.where((result) => result.state == state).length,
      },
      'changes': [
        for (final change in changes) {
          'courseId': change.course.id,
          'course': change.course.name,
          'partId': change.part.id,
          'part': change.part.name,
          'average': change.average,
          'workCount': change.workCount,
          'adopted': change.adopted,
          'fetchedAt': change.fetchedAt?.toIso8601String(),
          'dailyShare': change.dailyShare,
          'totalShare': change.totalShare,
        },
      ],
    }, meta: const {'source': 'cache'});
  }

  Map<String, Object?> _homeworkSync(GeHomeworkSync result, {bool preview = false}) {
    final homework = result.homework;
    final part = preview ? result.part : result.change?.part ?? result.part;
    return {
      'courseId': result.course.id,
      'state': preview && result.state == GeHomeworkSyncState.updated
          ? 'wouldUpdate' : result.state.name,
      'homework': homework == null ? null : {
        'average': homework.average,
        'workCount': homework.count,
        'fetchedAt': homework.fetchedAt?.toIso8601String(),
      },
      'part': part == null ? null : {
        'id': part.id,
        'name': part.name,
        'mode': part.mode.name,
        'source': part.source,
        'dailyShare': gePartDailyShare(result.course, part),
        'totalShare': gePartTotalShare(result.course, part),
      },
    };
  }

  Future<String> _savedAccount(CliRunContext ctx) async {
    _text(ctx.options, 'account', nonEmpty: true);
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  static const _courseFields = {
    'name', 'code', 'daily-percent', 'credits', 'final-score', 'note',
  };
  static const _partFields = {
    'name', 'mode', 'target', 'current', 'score', 'cap', 'note', 'source',
  };
  static const _deadlineFields = {
    'title', 'kind', 'due-at', 'repeat', 'note', 'remind',
  };

  Future<CliCommandResult> _write(CliRunContext ctx, List<String> args) async {
    if (args.length < 2) throw CliUsageException(usage);
    final opts = ctx.options;
    final entity = args[0];
    final action = args[1];
    final (idCount, fields) = switch ((entity, action)) {
      ('course', 'add') => (0, _courseFields),
      ('course', 'update') => (1, {..._courseFields, 'clear-final-score'}),
      ('part', 'add') => (1, {..._partFields, 'preset'}),
      ('part', 'update') => (2, _partFields),
      ('part', 'bump') => (2, const {'delta'}),
      ('part', 'delete') => (2, const <String>{}),
      ('deadline', 'add') => (1, _deadlineFields),
      ('deadline', 'update') => (2, _deadlineFields),
      ('deadline', 'done' || 'undone') => (2, const <String>{}),
      _ => throw CliUsageException(usage),
    };
    if (args.length != 2 + idCount ||
        args.skip(2).any((id) => id.trim().isEmpty)) {
      throw CliUsageException(usage);
    }
    _validateFlags(opts, fields);
    if (action == 'update' && !fields.any(opts.has)) {
      throw CliUsageException('update 至少需要一个要修改的字段。');
    }
    final account = await _savedAccount(ctx);
    final courseId = idCount > 0 ? args[2] : '';
    final itemId = idCount > 1 ? args[3] : '';
    try {
      final data = switch (entity) {
        'course' => await _writeCourse(ctx, account, action, courseId),
        'part' => await _writePart(ctx, account, action, courseId, itemId),
        _ => await _writeDeadline(ctx, account, action, courseId, itemId),
      };
      return CliCommandResult(data, meta: const {'source': 'local'});
    } on StateError catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  Future<Map<String, Object?>> _writeCourse(
    CliRunContext ctx, String account, String action, String id,
  ) async {
    final kernel = ctx.kernel;
    final opts = ctx.options;
    final name = _text(opts, 'name', nonEmpty: true);
    final code = _text(opts, 'code');
    final daily = _number(opts, 'daily-percent', max: 100);
    final credits = _number(opts, 'credits', max: 100);
    final finalScore = _number(opts, 'final-score', max: 100);
    final note = _text(opts, 'note');
    final clear = _bool(opts, 'clear-final-score') ?? false;
    if (finalScore != null && clear) {
      throw CliUsageException('--final-score 与 --clear-final-score 不能同时使用。');
    }
    final course = action == 'add'
        ? await kernel.addScoreEstimateCourse(
            account: account, name: name ?? _missing('name'),
            courseCode: code ?? '', dailyPercent: daily ?? 30, credits: credits ?? 1,
            finalScore: finalScore, note: note ?? '',
            createdAt: ctx.now.millisecondsSinceEpoch,
          )
        : await kernel.updateScoreEstimateCourse(
            account: account, id: id, name: name, courseCode: code,
            dailyPercent: daily, credits: credits, finalScore: finalScore,
            note: note, clearFinalScore: clear,
          );
    return _courseFieldsJson(course);
  }

  Future<Map<String, Object?>> _writePart(
    CliRunContext ctx, String account, String action, String courseId, String id,
  ) async {
    final kernel = ctx.kernel;
    if (action == 'delete') {
      await kernel.deleteScoreEstimatePart(account: account, courseId: courseId, partId: id);
      return {'courseId': courseId, 'id': id, 'deleted': true};
    }
    final opts = ctx.options;
    if (action == 'bump') {
      final delta = _integer(opts, 'delta', min: -gePartMaxCount, max: gePartMaxCount)
          ?? _missing('delta');
      if (delta == 0) throw CliUsageException('--delta 不能为 0。');
      final part = await kernel.bumpScoreEstimatePart(
        account: account, courseId: courseId, partId: id, delta: delta,
      );
      return _partResult(courseId, part);
    }
    final name = _text(opts, 'name', nonEmpty: true);
    final mode = _enum(opts, 'mode', GePartMode.values);
    final target = _integer(opts, 'target', min: 1);
    final current = _integer(opts, 'current', min: 0, max: gePartMaxCount);
    final score = _number(opts, 'score', max: 1e6);
    final cap = _number(opts, 'cap', max: 1e6);
    final note = _text(opts, 'note');
    final source = _text(opts, 'source');
    if (source != null && source != '' &&
        source != gePartSourceManual && source != gePartSourceChaoxing) {
      throw CliUsageException('--source 必须为 manual、chaoxing 或空值。');
    }
    if (action == 'add') {
      final preset = _preset(opts);
      final partMode = mode ?? preset?.mode ?? GePartMode.up;
      final partTarget = target ?? preset?.target ?? 1;
      final defaultName = preset?.name ?? '';
      final part = await kernel.addScoreEstimatePart(
        account: account, courseId: courseId,
        name: name ?? (defaultName.isEmpty ? _missing('name') : defaultName),
        mode: partMode, target: partTarget,
        current: current ?? gePartInitialCount(partMode, partTarget),
        score: score ?? 0, cap: cap ?? preset?.cap ?? 0,
        note: note ?? '', source: source ?? preset?.source ?? '',
      );
      return _partResult(courseId, part);
    }
    final part = await kernel.updateScoreEstimatePart(
      account: account, courseId: courseId, partId: id, name: name,
      mode: mode, target: target, current: current, score: score,
      cap: cap, note: note, source: source,
    );
    return _partResult(courseId, part);
  }

  static GePartPreset? _preset(CliOptions opts) {
    final id = _text(opts, 'preset', nonEmpty: true);
    if (id == null) return null;
    for (final preset in gePartPresets) {
      if (preset.id == id) return preset;
    }
    throw CliUsageException('未知预设：$id。请运行 score-estimate part presets。');
  }

  static Map<String, Object?> _partResult(String courseId, GePart part) =>
      {'courseId': courseId, ..._partFieldsJson(part)};

  static Map<String, Object?> _partFieldsJson(GePart part) => {
    ...part.toJson(),
    'earnedPoints': gePartScore(part),
    'earnedRatio': gePartRatio(part),
  };

  Future<Map<String, Object?>> _writeDeadline(
    CliRunContext ctx, String account, String action, String courseId, String id,
  ) async {
    final kernel = ctx.kernel;
    if (action == 'done' || action == 'undone') {
      final updated = await kernel.setScoreEstimateDeadlineDone(
        account: account, courseId: courseId, deadlineId: id,
        done: action == 'done', at: ctx.now.millisecondsSinceEpoch,
      );
      return {
        'courseId': courseId,
        ...updated.toJson(),
        'systemRemindersUpdated': false,
      };
    }
    final opts = ctx.options;
    final title = _text(opts, 'title', nonEmpty: true);
    final kind = _enum(opts, 'kind', GeDeadlineKind.values);
    final due = _date(opts);
    final repeat = _enum(opts, 'repeat', GeDeadlineRepeat.values);
    final note = _text(opts, 'note');
    final remind = _bool(opts, 'remind');
    final deadline = action == 'add'
        ? await kernel.addScoreEstimateDeadline(
            account: account, courseId: courseId, title: title ?? _missing('title'),
            dueAt: due ?? _missing('due-at'), kind: kind ?? GeDeadlineKind.homework,
            repeat: repeat ?? GeDeadlineRepeat.none, note: note ?? '',
            remind: remind ?? true, createdAt: ctx.now.millisecondsSinceEpoch,
          )
        : await kernel.updateScoreEstimateDeadline(
            account: account, courseId: courseId, deadlineId: id, title: title,
            dueAt: due, kind: kind, repeat: repeat, note: note, remind: remind,
          );
    return {
      'courseId': courseId,
      ...deadline.toJson(),
      'systemRemindersUpdated': false,
    };
  }

  static void _validateFlags(CliOptions opts, Set<String> fields) {
    const globals = {
      'account', 'data-dir', 'assets-dir', 'cached', 'no-refresh',
      'timeout', 'json', 'human', 'verbose',
    };
    for (final key in opts.flags.keys) {
      if (!globals.contains(key) && !fields.contains(key)) {
        throw CliUsageException('此用法不接受 --$key。');
      }
    }
  }

  static Never _missing(String key) =>
      throw CliUsageException('--$key 需要提供值。');

  static String? _text(CliOptions opts, String key, {bool nonEmpty = false}) {
    if (!opts.has(key)) return null;
    final value = opts.opt(key)?.trim() ?? _missing(key);
    if (nonEmpty && value.isEmpty) _missing(key);
    return value;
  }

  static double? _number(CliOptions opts, String key, {required double max}) {
    if (!opts.has(key)) return null;
    final number = opts.doubleOpt(key);
    if (number == null || !number.isFinite || number < 0 || number > max) {
      throw CliUsageException('--$key 必须为 0 到 $max 的数字。');
    }
    return number;
  }

  static int? _integer(CliOptions opts, String key, {required int min, int? max}) {
    if (!opts.has(key)) return null;
    final number = opts.intOpt(key);
    if (number == null || number < min || (max != null && number > max)) {
      final range = max == null ? '不小于 $min' : '在 $min 到 $max 之间';
      throw CliUsageException('--$key 必须为整数且$range。');
    }
    return number;
  }

  static E? _enum<E extends Enum>(CliOptions opts, String key, List<E> values) {
    if (!opts.has(key)) return null;
    for (final value in values) {
      if (value.name == opts.opt(key)) return value;
    }
    final choices = values.map((value) => value.name).join('|');
    throw CliUsageException('--$key 必须为 $choices。');
  }

  static bool? _bool(CliOptions opts, String key) => switch (opts.flags[key]) {
    null => null,
    'true' => true,
    'false' => false,
    _ => throw CliUsageException('--$key 必须为 true 或 false。'),
  };

  static DateTime? _date(CliOptions opts) {
    if (!opts.has('due-at')) return null;
    final date = DateTime.tryParse(opts.opt('due-at') ?? '');
    if (date == null) throw CliUsageException('--due-at 必须为 ISO-8601 日期时间。');
    return date.toLocal();
  }

  static Map<String, Object?> _courseFieldsJson(GeCourse course) => {
    'id': course.id,
    'name': course.name,
    'courseCode': course.courseCode,
    'dailyPercent': course.dailyPercent,
    'recordedCredits': course.credits,
    'finalScore': course.finalScore,
    'note': course.note,
  };

  Map<String, Object?> _course(
    GeCourse course,
    GeCourseScore score, {
    required double goal,
    required DateTime now,
  }) {
    final calculation = score.calculation;
    final need = geRequiredFinal(calculation, goal);
    final snapshot = geEstimateSnapshot(calculation, course.finalScore);
    final composition = geRatioSegments(
      parts: course.parts, dailyPercent: course.dailyPercent,
    );
    return {
      ..._courseFieldsJson(course),
      'planCredits': score.planCredits,
      'composition': [
        for (final segment in composition) {
          'kind': segment.kind.name,
          'partId': segment.partIndex < 0 ? null : course.parts[segment.partIndex].id,
          'fraction': segment.fraction,
          'pending': segment.pending,
          'label': segment.label,
        },
      ],
      'parts': [
        for (final part in course.parts) _partFieldsJson(part),
      ],
      'deadlines': [
        for (final deadline in geSortedDeadlines(course.deadlines, now)) {
          ...deadline.toJson(),
          'effectiveDueAt': geDeadlineEffectiveDue(deadline, now).toIso8601String(),
          'doneThisPeriod': geDeadlineDoneNow(deadline, now),
          'status': geDeadlineStatus(deadline, now).name,
        },
      ],
      'memo': {'text': course.memo.text, 'imageCount': course.memo.imageCount},
      'score': {
        'value': score.total,
        'displayValue': score.score,
        'source': score.kind.name,
        'estimatedTotal': snapshot.total,
        'estimatedTotalRange': snapshot.total == null
            ? {'min': snapshot.totalRange.$1, 'max': snapshot.totalRange.$2}
            : null,
        'dailyEarnedPoints': calculation.scoreSum,
        'dailyMaxPoints': calculation.capSum,
        'dailyMean': calculation.dailyMean,
        'dailyContribution': calculation.dailyContrib,
        'finalContribution': snapshot.finalContribution,
        'finalContributionRange': snapshot.total == null ? {
          'min': snapshot.finalContributionRange.$1,
          'max': snapshot.finalContributionRange.$2,
        } : null,
        'pointsToPass': snapshot.pointsToPass,
        'credits': score.credits,
        'creditsSource': score.creditsSource.name,
        'weightedContribution': score.contribution,
        'pendingReason': score.pendingReason?.name,
      },
      'goalProjection': {
        'status': need.status.name,
        'requiredFinal': need.requiredFinal,
        'dailyGap': need.dailyGap,
        'maxTotal': need.maxTotal,
      },
    };
  }

  static AiToolResult? _estimateProjection(
    CliCommandResult result, Map<String, dynamic> args, DateTime _,
  ) {
    final detail = args['detail'];
    if (detail == null) return null;
    return cliAiJsonResult({
      'weighted': cliAiScalarFields(result.data['weighted'], const [
        'average', 'totalCredits', 'count', 'gradesCount', 'gradesCredits',
        'estimateCount', 'estimateCredits', 'pendingCount',
      ]),
      'hasCurriculumCredits': result.data['hasCurriculumCredits'] == true,
      'courses': [
        for (final row in (result.data['courses'] as List).whereType<Map>())
          {
            ...cliAiScalarFields(row, const ['name', 'courseCode', 'dailyPercent', 'recordedCredits', 'finalScore']),
            'score': cliAiScalarFields(row['score'], const [
              'value', 'displayValue', 'source', 'estimatedTotal', 'dailyMean',
              'dailyEarnedPoints', 'dailyMaxPoints', 'dailyContribution', 'credits',
              'creditsSource', 'pendingReason',
            ]),
            if (detail == true)
              'parts': [
                for (final part in (row['parts'] as List).whereType<Map>())
                  cliAiScalarFields(part, const ['name', 'mode', 'target', 'current', 'score', 'cap', 'earnedPoints', 'earnedRatio']),
              ],
          },
      ],
    });
  }

  static AiToolResult _deadlineProjection(
    CliCommandResult result,
    Map<String, dynamic> arguments,
    DateTime now,
  ) {
    final daysValue = arguments['days'];
    final days = daysValue is int ? daysValue : 30;
    final courseFilter = arguments['course'];
    final includeDone = arguments['include_done'] == true;
    final includeNotes = arguments['include_notes'] != false;
    final courses = result.data['courses'];
    final entries = <({String course, GeDeadline deadline, DateTime due})>[];
    if (courses is List) {
      for (final row in courses) {
        if (row is! Map) continue;
        final courseName = '${row['name'] ?? ''}';
        if (courseFilter is String && !courseName.contains(courseFilter)) continue;
        for (final deadline in geDeadlinesFromJson(row['deadlines'])) {
          if (!includeDone && geDeadlineDoneNow(deadline, now)) continue;
          final due = geDeadlineEffectiveDue(deadline, now);
          if (days > 0 && due.difference(now).inHours > days * 24) continue;
          entries.add((course: courseName, deadline: deadline, due: due));
        }
      }
    }
    entries.sort((left, right) => left.due.compareTo(right.due));
    return AiToolResult.ok(
      entries.isEmpty
          ? (days > 0 ? '未来 $days 天内没有截止日期。' : '没有未完成的截止日期。')
          : '共 ${entries.length} 条截止日期：\n${[
              for (final entry in entries)
                '· ${entry.course}：${geDeadlineDueText(entry.due, now)} · '
                    '${entry.deadline.displayTitle}（${entry.deadline.kind.label}）'
                    '${entry.deadline.isRepeating ? ' · ${entry.deadline.repeat.label}' : ''}'
                    '${!includeNotes || entry.deadline.note.trim().isEmpty ? '' : ' · ${entry.deadline.note.trim()}'}',
            ].join('\n')}',
    );
  }
}
