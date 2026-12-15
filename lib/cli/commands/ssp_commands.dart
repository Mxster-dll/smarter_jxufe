import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/anti_corruption/competition_parser.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/competition_repository.dart'
    show competitionCertificateUri;
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/competition.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/volunteer_activity.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/competition_delete_confirmation.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/competition_list_empty_state.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_exception.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

abstract class _SspCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.unavailable;

  @override
  String get usage => 'sjxufe $name [--account ID]';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    validateOptions(ctx.options);
    final accountId = await ctx.ensureAccount();
    final account = await ctx.kernel.savedAccount(accountId);
    if (account == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    try {
      return CliCommandResult(await load(ctx, account), meta: {'source': 'network'});
    } on SspAuthenticationException {
      throw CliException(CliErrorCode.auth, '综合管理平台认证失败，请在 App 或 CLI 完成登录。');
    } on SspSessionExpiredException {
      throw CliException(CliErrorCode.auth, '综合管理平台会话已失效。');
    } on SspApiException {
      throw CliException(CliErrorCode.network, '综合管理平台未能返回可用数据。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接综合管理平台。');
    }
  }

  void validateOptions(CliOptions options) {
    if (options.rest.isNotEmpty) throw CliUsageException(usage);
  }

  Future<Map<String, Object?>> load(CliRunContext ctx, Account account);
}

class VolunteerCommand extends _SspCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => const CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_volunteer_hours',
      description: '读取本人累计与本学年志愿时长、分数进度，以及按日期从近到远的活动记录。',
      parameters: {
        'type': 'object',
        'properties': {
          'limit': {'type': 'integer', 'description': '最多列几条活动（默认 20）',
            'minimum': 1, 'maximum': 100, 'default': 20},
        },
      },
    ),
    invocation: _aiInvocation,
  );

  static CliAiToolInvocation _aiInvocation(Map<String, dynamic> args) {
    final limit = args['limit'] ?? 20;
    if (limit is! int || limit < 1 || limit > 100) {
      throw CliUsageException('limit 必须为 1 至 100 的整数。');
    }
    return (positionals: const [], flags: {'ai-activity-limit': '$limit'});
  }

  @override
  String get name => 'volunteer';

  @override
  String get summary => '查看本人的志愿时长与活动，或导出认定登记表';

  @override
  String get usage =>
      'sjxufe volunteer [--account ID]\n'
      'sjxufe volunteer export --output PATH [--account ID]';

  @override
  void validateOptions(CliOptions options) {
    if (options.rest.isEmpty) {
      if (options.has('output')) throw CliUsageException(usage);
      return;
    }
    if (options.rest.length != 1 || options.rest.single != 'export') {
      throw CliUsageException(usage);
    }
    final output = options.opt('output');
    if (output == null || output.trim().isEmpty) {
      throw CliUsageException('export 必须指定 --output，且不会覆盖已有文件。\n$usage');
    }
  }

  @override
  Future<Map<String, Object?>> load(CliRunContext ctx, Account account) async {
    final repo = await ctx.kernel.volunteerHoursRepository(account.cardNumber);
    if (ctx.options.rest.isNotEmpty && ctx.options.rest.first == 'export') {
      final outputPath = ctx.options.opt('output')!.trim();
      final output = File(outputPath);
      if (await output.exists()) {
        throw CliUsageException('输出文件已存在，为保护数据不会覆盖：$outputPath');
      }

      final activities = await repo.fetchActivities(account.cardNumber);
      final empty = VolunteerHoursEmptyState.fromActivities(activities);
      if (empty != null) {
        throw CliException(CliErrorCode.unavailable, empty.exportMessage);
      }
      final file = await repo.exportRecognitionForm(account.cardNumber);
      try {
        await output.parent.create(recursive: true);
      } on FileSystemException catch (error) {
        throw CliException(CliErrorCode.usage, '无法创建输出目录：$error');
      }

      RandomAccessFile? handle;
      try {
        await output.create(exclusive: true);
        handle = await output.open(mode: FileMode.writeOnly);
        await handle.writeFrom(file.bytes);
        await handle.flush();
      } on FileSystemException catch (error) {
        throw CliException(CliErrorCode.usage, '输出文件已存在或无法写入，为保护数据不会覆盖：$outputPath ($error)');
      } finally {
        await handle?.close();
      }
      return {
        'path': output.absolute.path,
        'fileName': file.fileName,
        'mimeType': file.mimeType,
        'sizeInBytes': file.sizeInBytes,
      };
    }
    final activities = await repo.fetchActivities(account.cardNumber);
    final progress = VolunteerHoursProgress(activities);
    final empty = VolunteerHoursEmptyState.fromActivities(activities);
    final aiLimit = ctx.options.intOpt('ai-activity-limit');
    return {
      if (empty != null)
        'emptyState': {'reason': 'no_activities', 'message': empty.message},
      'totalHours': progress.totalHours,
      'score': progress.score,
      'progressFraction': progress.fraction,
      'milestones': [
        for (final step in VolunteerHoursProgress.milestones)
          {
            'hours': step.hours,
            'score': step.score,
            'reached': progress.reaches(step.hours),
          },
      ],
      if (aiLimit != null)
        ..._aiActivities(activities, ctx.now, aiLimit.clamp(1, 100))
      else 'activities': [
        for (final a in activities) {
          'index': a.index,
          'name': a.activityName, 'department': a.department,
          'initiator': a.initiator, 'responsiblePerson': a.responsiblePerson,
          'category': a.activityCategory, 'hours': a.hours,
          'recognizedHours': a.recognizedHours,
          'applicationStatus': a.applicationStatus,
          'recognitionStatus': a.recognitionStatus,
          'startDate': a.startDate, 'endDate': a.endDate,
          'activityTimeText': a.activityTimeText,
        },
      ],
    };
  }

  static Map<String, Object?> _aiActivities(
    List<VolunteerActivity> activities, DateTime now, int limit,
  ) {
    final term = currentSchoolTerm(now, terms: AppKernel.offlineSemesterTerms());
    final stats = volunteerHoursStats(activities, xn: term.xn);
    final recent = [...activities]..sort((a, b) {
      final first = a.activityDate;
      final second = b.activityDate;
      if (first == null) return second == null ? 0 : 1;
      return second == null ? -1 : second.compareTo(first);
    });
    return {
      'yearKnown': stats.yearKnown,
      'yearLabel': stats.yearKnown ? stats.yearLabel : null,
      'currentYear': stats.yearKnown ? stats.currentYear : null,
      'previousYear': stats.yearKnown ? stats.previousYear : null,
      'activityCount': activities.length,
      'activities': [
        for (final a in recent.take(limit))
          {'name': a.activityName, 'category': a.activityCategory,
            'recognizedHours': a.recognizedHours, 'activityTimeText': a.activityTimeText,
            'recognitionStatus': a.recognitionStatus},
      ],
    };
  }
}

class SecondClassCommand extends _SspCommand {
  @override
  String get name => 'second-class';

  @override
  String get summary => '查看本人的第二课堂成绩单和学分预警';

  @override
  String get usage =>
      'sjxufe second-class [--account ID] [--show-sensitive --force]';

  @override
  void validateOptions(CliOptions options) {
    super.validateOptions(options);
    if (options.boolOf('show-sensitive') && !options.boolOf('force')) {
      throw CliUsageException('输出成绩单抬头须同时指定 --show-sensitive 和 --force。');
    }
  }

  @override
  Future<Map<String, Object?>> load(CliRunContext ctx, Account account) async {
    final repo = await ctx.kernel.secondClassRepository(account.cardNumber);
    final overview = await repo.fetchOverview(account.cardNumber);
    final report = overview.report;
    final student = report.student;
    final showSensitive = ctx.options.boolOf('show-sensitive');
    if (showSensitive && student.studentId.trim() != account.cardNumber.trim()) {
      throw CliException(CliErrorCode.unavailable, '无法核实第二课堂成绩单所属账号。');
    }
    return {
      if (showSensitive)
        'student': {
          'name': student.name,
          'studentId': student.studentId,
          'className': student.className,
          'major': student.major,
          'college': student.college,
        },
      'totalCredit': report.totalCredit, 'validCredit': report.validCredit,
      'volunteerHours': report.volunteerHours,
      'platformCredits': report.platformCredits,
      'recordsSummaryText': report.recordsSummaryText,
      'records': [for (final r in report.records) {
        'year': r.year, 'project': r.projectName, 'credit': r.credit,
        'platform': r.platform, 'yearText': r.yearText, 'creditText': r.creditText,
      }],
      'board': {
        'totalRequired': overview.totalRequired, 'totalPassed': overview.totalPassed,
        'progressFraction': overview.progressFraction,
        'progressText': overview.progressText,
        'milestones': overview.milestones,
        'rows': [for (final r in overview.boardRows) {
          'name': r.name, 'earned': r.earned, 'required': r.required,
          'standard': r.standard, 'status': r.status,
          'passed': r.hasRequirement ? r.passed : null,
          'progressFraction': r.progressFraction,
          'requirementText': r.requirementText, 'statusText': r.statusText,
        }],
      },
    };
  }
}

class CompetitionCommand extends _SspCommand {
  CompetitionCommand({Future<void> Function(Uri)? openExternal})
    : _openExternal = openExternal ?? openExternalUrl;

  final Future<void> Function(Uri) _openExternal;

  @override
  String get name => 'competition';

  @override
  String get summary => '查询学科竞赛，或显式确认后提交、删除本人申请';

  @override
  String get usage => 'sjxufe competition [applications] [--with-awards] '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition games '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition publicity [--page N] [--student-id ID] '
      '[--name NAME] [--class CLASS] [--with-awards] [--account ID]\n'
      '       sjxufe competition publicity-detail ID [--type individual|team] '
      '[--account ID]\n'
      '       sjxufe competition (application-detail|application-award) ID '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition application-detail ID --open-attachment N '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition publicity-detail ID --open-attachment N '
      '[--type individual|team] [--page N] [--student-id ID] [--name NAME] '
      '[--class CLASS] [--account ID]\n'
      '       sjxufe competition awards GAME_ID [--account ID]\n'
      '       sjxufe competition applicant [--account ID]\n'
      '       sjxufe competition members (--name NAME | --student-id ID) '
      '[--page N] [--account ID]\n'
      '       sjxufe competition apply-preview --values FILE [--account ID]\n'
      '       sjxufe competition apply --values FILE --force [--account ID]\n'
      '       sjxufe competition delete-preview ID --year YEAR --name EXACT_NAME '
      '[--account ID]\n'
      '       sjxufe competition delete ID --year YEAR --name EXACT_NAME --force '
      '[--account ID]';

  @override
  void validateOptions(CliOptions options) {
    final rest = options.rest;
    if (options.has('open-attachment')) {
      final action = rest.isEmpty ? '' : rest.first;
      final allowed = {
        'open-attachment', 'page', 'name', 'account', 'data-dir', 'assets-dir',
        'timeout', 'json', 'human', 'verbose',
        if (action == 'application-detail') 'year',
        if (action == 'publicity-detail') ...['student-id', 'class', 'type'],
      };
      if (!const {'application-detail', 'publicity-detail'}.contains(action) ||
          (options.intOpt('open-attachment') ?? 0) <= 0 ||
          (options.has('account') && (options.opt('account') ?? '').trim().isEmpty) ||
          (options.has('type') && options.opt('type') == null) ||
          options.flags.keys.any((key) => !allowed.contains(key))) {
        throw CliUsageException('只可在详情命令里指定有效的证书附件序号。', hint: usage);
      }
    }
    if (rest.isNotEmpty && const {'apply', 'apply-preview'}.contains(rest.first)) {
      final preview = rest.first == 'apply-preview';
      if (rest.length != 1 || (options.opt('values') ?? '').trim().isEmpty ||
          (preview ? options.has('force') : !options.boolOf('force')) ||
          (options.has('account') && (options.opt('account') ?? '').trim().isEmpty) ||
          options.flags.keys.any((key) => !const {
            'values', 'force', 'account', 'data-dir', 'assets-dir',
            'timeout', 'json', 'human', 'verbose',
          }.contains(key))) {
        throw CliUsageException(preview
          ? '预检申请须指定 --values FILE，不接受 --force。'
          : '提交申请须指定 --values FILE，并用 --force 确认。', hint: usage);
      }
      return;
    }
    if (rest.isNotEmpty && const {'delete', 'delete-preview'}.contains(rest.first)) {
      final preview = rest.first == 'delete-preview';
      if (rest.length != 2 || (int.tryParse(rest[1]) ?? 0) <= 0 ||
          (options.opt('year') ?? '').trim().isEmpty ||
          (options.opt('name') ?? '').trim().isEmpty ||
          (options.has('account') &&
              (options.opt('account') ?? '').trim().isEmpty) ||
          (preview ? options.has('force') : !options.boolOf('force')) ||
          options.flags.keys.any((key) => !const {
            'year', 'name', 'force', 'account', 'data-dir', 'assets-dir',
            'timeout', 'json', 'human', 'verbose',
          }.contains(key))) {
        throw CliUsageException(
          preview
              ? '删除预览须指定申请 ID、比赛年份和完整比赛名称，不接受 --force。'
              : '删除须指定申请 ID、比赛年份和完整比赛名称，并用 --force 确认。',
          hint: usage,
        );
      }
      return;
    }
    final validView = rest.isEmpty ||
        (rest.length == 1 &&
            const {'applications', 'games', 'publicity', 'members', 'applicant'}
                .contains(rest.first)) ||
        (rest.length == 2 &&
            const {
              'publicity-detail', 'application-detail', 'application-award',
              'awards',
            }.contains(rest.first) &&
            int.tryParse(rest[1]) != null && int.parse(rest[1]) > 0);
    if (!validView) {
      throw CliUsageException(usage);
    }
    if (rest.isNotEmpty && rest.first == 'applicant' &&
        ((options.has('account') && (options.opt('account') ?? '').trim().isEmpty) ||
            options.flags.keys.any((key) => !const {
              'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose',
            }.contains(key)))) {
      throw CliUsageException('查询本人只接受账号，不接受成员筛选条件。', hint: usage);
    }
    if (options.has('with-awards') &&
        (!options.boolOf('with-awards') ||
            (rest.isNotEmpty && (rest.length != 1 ||
                !const {'applications', 'publicity'}.contains(rest.first))))) {
      throw CliUsageException('--with-awards 只用于本人申请列表或公示列表，且不带参数。');
    }
    if (options.has('page') && (options.intOpt('page') ?? 0) < 1) {
      throw CliUsageException('--page 必须是正整数。');
    }
    for (final flag in ['year', 'name']) {
      if (options.has(flag) && (options.opt(flag) ?? '').trim().isEmpty) {
        throw CliUsageException('--$flag 需要非空参数。');
      }
    }
    if (options.has('student-id') &&
        (options.opt('student-id') ?? '').trim().isEmpty) {
      throw CliUsageException('--student-id 需要非空参数。');
    }
    if (rest.isNotEmpty && rest.first == 'members') {
      if ((!options.has('name') && !options.has('student-id')) ||
          (options.has('account') && (options.opt('account') ?? '').trim().isEmpty) ||
          options.flags.keys.any((key) => !const {
            'name', 'student-id', 'page', 'account', 'data-dir', 'assets-dir',
            'timeout', 'json', 'human', 'verbose',
          }.contains(key))) {
        throw CliUsageException('查团队成员须指定姓名或学号。', hint: usage);
      }
    }
    if (options.has('class') && (options.opt('class') ?? '').trim().isEmpty) {
      throw CliUsageException('--class 需要非空参数。');
    }
    final type = options.opt('type');
    if (type != null && !const {'individual', 'team'}.contains(type)) {
      throw CliUsageException('--type 只能是 individual 或 team。');
    }
  }

  @override
  Future<Map<String, Object?>> load(CliRunContext ctx, Account account) async {
    final opts = ctx.options;
    final view = opts.rest.isEmpty ? 'applications' : opts.rest.first;
    final page = opts.intOpt('page') ?? 1;
    final year = opts.optOr('year', '');
    final keyword = opts.optOr('name', '');
    final attachmentIndex = opts.intOpt('open-attachment');
    final id = account.cardNumber;
    if (view == 'apply') return _apply(ctx, id);
    if (view == 'apply-preview') return _apply(ctx, id, preview: true);
    final repo = await ctx.kernel.competitionRepository(id);
    if (view == 'applicant') {
      try {
        final student = await repo.fetchApplicant(id);
        return {'view': view, 'member': _member(student)};
      } on CompetitionApplyPreflightException catch (error) {
        throw CliException(CliErrorCode.unavailable, error.message);
      }
    }
    if (view == 'members') {
      final members = await repo.fetchStudents(
        id, page: page, name: keyword, studentId: opts.optOr('student-id', ''),
      );
      return _page(view, members, _member);
    }
    if (view == 'delete' || view == 'delete-preview') {
      final applyId = int.parse(opts.rest[1]);
      final unknown = CliException(
        CliErrorCode.outcomeUnknown,
        '删除请求可能已到达平台，但无法确认结果。',
        hint: '先查询 competition applications 核对本人申请，不要直接重试。',
      );
      try {
        if (view == 'delete-preview') {
          final target = await repo.previewDeleteApply(
            id, id: applyId, year: year, gameName: keyword,
          );
          return {
            'view': view,
            'id': target.id,
            'year': target.year,
            'gameName': target.gameName,
            'deleted': false,
            'confirmation': {
              'title': CompetitionDeleteConfirmation.title,
              'text': CompetitionDeleteConfirmation.text(target.gameName),
            },
          };
        }
        await repo.deleteApplyChecked(
          id, id: applyId, year: year, gameName: keyword,
          beforeSend: () => ctx.beginRemoteWrite(unknown),
        );
      } on CompetitionDeleteTargetException catch (error) {
        throw CliException(
          CliErrorCode.unavailable, error.message,
          hint: '先查询 competition applications，核对 ID、年份和完整比赛名称。',
        );
      } on CompetitionDeleteOutcomeUnknownException {
        throw unknown;
      }
      return {'view': view, 'id': applyId, 'deleted': true};
    }
    if (view == 'awards') {
      final gameId = int.parse(opts.rest[1]);
      final awards = await repo.fetchAwards(id, gameId: gameId);
      return {
        'view': view,
        'gameId': gameId,
        'items': [
          for (final award in awards) {'name': award.name, 'score': award.score},
        ],
      };
    }
    if (view == 'application-detail' || view == 'application-award') {
      final detailId = int.parse(opts.rest[1]);
      final applications = await repo.fetchApplyList(
        id, page: page, year: year, gameName: keyword,
      );
      final matches = applications.items.where((row) => row.id == detailId);
      if (matches.length != 1) {
        throw CliException(
          CliErrorCode.unavailable,
          '无法在本人申请列表的指定页唯一确认该申请。',
          hint: '先查询 competition applications，再沿用同一页码和筛选条件。',
        );
      }
      final type = matches.single.type;
      if (view == 'application-award') {
        final award = await repo.fetchApplyAward(id, id: detailId, type: type);
        final display = award.detailDisplay;
        return {
          'view': view,
          'id': detailId,
          'type': type.name,
          'hasData': award.hasData,
          'submitted': _awardLevel(award.submitted),
          'granted': _awardLevel(award.granted),
          'submittedScore': award.submittedScore,
          'grantedScore': award.grantedScore,
          'personalScore': award.personalScore,
          'score': award.score,
          'scored': award.scored,
          'display': {
            'score': display.score, 'status': display.status,
            'submitted': display.submitted, 'granted': display.granted,
            'personalScore': display.personalScore, 'explanation': display.explanation,
          },
          'tiers': [
            for (final tier in award.tiers) {
              'label': tier.label, 'score': tier.score, 'selected': tier.selected,
              'highlighted': award.highlightsTier(tier),
            },
          ],
        };
      }
      final detail = await repo.fetchApplyDetail(id, id: detailId, type: type);
      if (attachmentIndex != null) {
        return _openAttachment(ctx, view, detailId, type, detail, attachmentIndex);
      }
      return _detail(view, detailId, type, detail);
    }
    if (view == 'publicity-detail') {
      final detailId = int.parse(opts.rest[1]);
      var type = opts.optOr('type', 'individual') == 'team'
          ? CompetitionType.team
          : CompetitionType.individual;
      if (attachmentIndex != null) {
        final publicity = await repo.fetchPublicityList(
          id, page: page, studentId: opts.optOr('student-id', ''),
          name: keyword, className: opts.optOr('class', ''),
        );
        final matches = publicity.items.where((row) => row.id == detailId &&
            (!opts.has('type') || row.type == type));
        if (matches.length != 1) {
          throw CliException(
            CliErrorCode.unavailable,
            '无法在公示列表的指定页唯一确认该记录。',
            hint: '先查询 competition publicity，再沿用同一页码和筛选条件。',
          );
        }
        type = matches.single.type;
      }
      final detail = await repo.fetchPublicityDetail(id, id: detailId, type: type);
      if (attachmentIndex != null) {
        return _openAttachment(ctx, view, detailId, type, detail, attachmentIndex);
      }
      return {
        ..._detail(view, detailId, type, detail),
        'awardLevel': _publicityAwardLevel(competitionAwardLevelOf(detail)),
      };
    }
    if (view == 'publicity') {
      final publicity = await repo.fetchPublicityList(
        id,
        page: page,
        studentId: opts.optOr('student-id', ''),
        name: opts.optOr('name', ''),
        className: opts.optOr('class', ''),
      );
      Map<String, Object?> encode(CompetitionPublicity row) => {
        'id': row.id, 'studentId': row.studentId, 'studentName': row.studentName,
        'college': row.college, 'className': row.className,
        'gameName': row.gameName, 'type': row.type.name, 'time': row.time,
      };
      if (!opts.boolOf('with-awards')) return _page(view, publicity, encode);

      return _pageWithAwards(ctx, view, publicity, encode, 'awardLevel', (row) async =>
        _publicityAwardLevel(await repo.fetchPublicityAward(id, id: row.id, type: row.type)),
      );
    }
    if (view == 'games') {
      final games = await repo.fetchGames(id, page: page, year: year, gameName: keyword);
      return _page(view, games, (game) => {
        'id': game.id, 'year': game.year, 'name': game.name, 'level': game.level,
        'college': game.college, 'time': game.time, 'url': game.url,
      });
    }
    final applications = await repo.fetchApplyList(id, page: page, year: year, gameName: keyword);
    Map<String, Object?> encode(CompetitionApply row) => {
      'id': row.id, 'year': row.year, 'gameName': row.gameName,
      'type': row.type.name, 'applyTime': row.applyTime, 'status': row.status,
    };
    if (!opts.boolOf('with-awards')) return _page(view, applications, encode);
    return _pageWithAwards(ctx, view, applications, encode, 'award', (row) async {
      final award = await repo.fetchApplyAward(id, id: row.id, type: row.type);
      final label = award.scoreLabel;
      if (label == null) return null;
      return {'score': award.score, 'scored': award.scored, 'label': label};
    });
  }

  Future<Map<String, Object?>> _apply(
    CliRunContext ctx, String account, {
    bool preview = false,
  }) async {
    final Object? input;
    try {
      final bytes = await _readBoundedFile(File(ctx.options.opt('values')!), 64 * 1024);
      input = jsonDecode(utf8.decode(bytes));
    } on FileSystemException {
      throw CliUsageException('无法读取申请 JSON。');
    } on FormatException {
      throw CliUsageException('申请须为 UTF-8 JSON。');
    }
    if (input is! Map<String, dynamic> || input.keys.any((key) => !const {
      'gameId', 'year', 'gameName', 'award', 'type', 'page', 'memberStudentIds', 'attachments',
    }.contains(key))) {
      throw CliUsageException('不支持的竞赛申请 JSON 结构或字段。');
    }
    final values = input;
    String field(String key) {
      final value = values[key];
      if (value is! String || value.trim().isEmpty) {
        throw CliUsageException('申请 JSON 的 $key 须为非空文本。');
      }
      return value.trim();
    }
    final gameId = input['gameId'];
    final page = input.containsKey('page') ? input['page'] : 1;
    if (gameId is! int || gameId <= 0 || page is! int || page <= 0) {
      throw CliUsageException('申请 JSON 的 gameId 和 page 须为正整数。');
    }
    final year = field('year');
    final name = field('gameName');
    final award = field('award');
    final type = switch (field('type')) {
      'individual' => CompetitionType.individual,
      'team' => CompetitionType.team,
      _ => throw CliUsageException('申请 JSON 的 type 须为 individual 或 team。'),
    };
    final members = input.containsKey('memberStudentIds') ? input['memberStudentIds'] : const <String>[];
    if (members is! List || members.any((value) => value is! String || value.trim().isEmpty)) {
      throw CliUsageException('memberStudentIds 须为按排名排序的学号字符串数组。');
    }
    final paths = input['attachments'];
    if (paths is! List || paths.isEmpty || paths.length > competitionMaxAttachments ||
        paths.any((value) => value is! String || value.trim().isEmpty)) {
      throw CliUsageException('attachments 须为 1–10 个证书图片路径。');
    }
    final attachments = <CompetitionAttachment>[];
    for (final (i, path) in paths.cast<String>().indexed) {
      try {
        final file = File(path);
        final bytes = await _readBoundedFile(file, competitionMaxAttachmentBytes);
        final image = CompetitionAttachment(fileName: file.uri.pathSegments.last, bytes: bytes);
        if (image.uploadMimeType == null) {
          throw CliUsageException('第 ${i + 1} 张证书不是 JPG/JPEG/PNG 图片。');
        }
        attachments.add(image);
      } on FileSystemException {
        throw CliUsageException('无法读取第 ${i + 1} 张证书图片。');
      }
    }
    ctx.ensureActive();
    final repo = await ctx.kernel.competitionRepository(account);
    final games = await repo.fetchGames(account, page: page, year: year, gameName: name);
    final matches = games.items.where((game) => game.id == gameId && game.year == year && game.name == name);
    if (matches.length != 1) {
      throw CliException(CliErrorCode.unavailable, '无法在指定目录页唯一确认比赛。',
        hint: '先用 competition games 按年份和完整名称查询，再使用返回的比赛 ID 和页码。');
    }
    final unknown = CliException(CliErrorCode.outcomeUnknown, '证书上传或申请提交已开始，但无法确认最终结果。',
      hint: '先查询 competition applications 核对本人申请，不要直接重试。');
    final game = matches.single;
    final memberStudentIds = members.cast<String>().map((id) => id.trim()).toList(growable: false);
    try {
      if (preview) {
        final checked = await repo.previewApply(account, game: game, awardName: award,
          type: type, memberStudentIds: memberStudentIds, attachments: attachments,
        );
        return {
          'view': 'apply-preview', 'submitted': false,
          'gameId': game.id, 'year': game.year, 'gameName': game.name,
          'type': type.name, 'award': checked.name, 'awardLevel': game.level,
          'referenceScore': checked.score, 'memberStudentIds': memberStudentIds,
          'attachmentCount': attachments.length,
        };
      }
      final applied = await repo.submitApplyChecked(account, game: game,
        awardName: award, type: type, memberStudentIds: memberStudentIds,
        attachments: attachments, beforeSend: () => ctx.beginRemoteWrite(unknown),
      );
      return {'view': 'apply', 'submitted': true, 'id': applied.id,
        'gameId': gameId, 'year': applied.year, 'gameName': applied.gameName,
        'type': applied.type.name, 'status': applied.status};
    } on CompetitionApplyInputException catch (error) {
      throw CliUsageException(error.message);
    } on CompetitionApplyPreflightException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on CompetitionApplyOutcomeUnknownException {
      throw unknown;
    }
  }

  Future<Uint8List> _readBoundedFile(File file, int maxBytes) async {
    final input = await file.open();
    try {
      final bytes = await input.read(maxBytes + 1);
      if (bytes.length > maxBytes) throw CliUsageException('申请 JSON 或证书图片超过大小上限。');
      return bytes;
    } finally {
      await input.close();
    }
  }

  Map<String, Object?> _member(CompetitionStudent student) => {
    'memberId': student.rowId,
    'studentId': student.studentId,
    'name': student.name,
    'college': student.college,
    'className': student.className,
  };

  Map<String, String>? _awardLevel(CompetitionAwardLevel level) =>
      level.isNotEmpty ? {'level': level.level, 'award': level.award} : null;

  Map<String, String>? _publicityAwardLevel(CompetitionAwardLevel level) {
    final data = _awardLevel(level);
    return data == null ? null : {...data, 'label': level.label};
  }

  Future<Map<String, Object?>> _openAttachment(
    CliRunContext ctx, String view, int id, CompetitionType type,
    CompetitionDetail detail, int index,
  ) async {
    if (index > detail.attachments.length) {
      throw CliUsageException('该详情没有指定序号的证书附件。');
    }
    final uri = competitionCertificateUri(detail.attachments[index - 1]);
    if (uri == null) {
      throw CliException(CliErrorCode.unavailable, '该地址不是可打开的竞赛证书链接。');
    }
    ctx.ensureActive();
    await _openExternal(uri);
    return {
      'view': view, 'id': id, 'type': type.name,
      'attachmentIndex': index, 'opened': true,
    };
  }

  Map<String, Object?> _detail(
    String view, int id, CompetitionType type, CompetitionDetail detail,
  ) => {
    'view': view,
    'id': id,
    'type': type.name,
    'fields': [for (final field in detail.fields) {
      'label': field.label, 'value': field.value,
    }],
    'attachments': detail.attachments,
  };

  Map<String, Object?> _page<T>(String view, CompetitionPage<T> page,
      Map<String, Object?> Function(T) encode) =>
      _listResult(view, page, page.items.map(encode).toList(growable: false));

  Map<String, Object?> _listResult<T>(String view, CompetitionPage<T> page,
      List<Map<String, Object?>> items) {
    final empty = items.isEmpty ? switch (view) {
      'applications' => CompetitionListEmptyState.applications,
      'publicity' => CompetitionListEmptyState.publicity,
      _ => null,
    } : null;
    return {
      'view': view, 'page': page.page, 'totalPages': page.totalPages, 'items': items,
      if (empty != null) 'emptyState': {'title': empty.title, 'subtitle': empty.subtitle},
    };
  }

  Future<Map<String, Object?>> _pageWithAwards<T>(
    CliRunContext ctx, String view, CompetitionPage<T> page,
    Map<String, Object?> Function(T) encode, String awardKey,
    Future<Map<String, Object?>?> Function(T) readAward,
  ) async {
    // Only enrich the requested page, serially, without dropping partial results.
    final items = <Map<String, Object?>>[];
    for (final row in page.items) {
      ctx.ensureActive();
      Map<String, Object?>? award;
      var status = 'unavailable';
      try {
        award = await readAward(row);
        status = award == null ? 'empty' : 'ok';
      } catch (error) {
        if (error is! SspApiException && error is! SspSessionExpiredException &&
            error is! DioException) {
          rethrow;
        }
      }
      items.add({...encode(row), 'awardStatus': status, awardKey: award});
    }
    return _listResult(view, page, items);
  }
}

typedef _JhReadSection = ({Map<String, Object?> json, String human});

class JhReadCommand extends _SspCommand {
  @override
  String get name => 'jh-read';

  @override
  String get summary => '查看本人的蛟湖阅读考核记录或整页概览';

  @override
  String get usage =>
      'sjxufe jh-read [--account ID] [--show-sensitive --force] [--human]\n'
      '  sjxufe jh-read screen [--account ID] [--show-sensitive --force] [--cached] [--human]';

  static bool _isScreen(CliOptions options) =>
      options.rest.length == 1 && options.rest.single == 'screen';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      _isScreen(options) ? CliCachedMode.readOnly : super.cachedModeFor(options);

  @override
  void validateOptions(CliOptions options) {
    if (_isScreen(options)) return;
    super.validateOptions(options);
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final options = ctx.options;
    if (options.has('show-sensitive') || options.has('force')) {
      final confirmedDetail = !options.rest.contains('screen') &&
          options.boolOf('show-sensitive') && options.boolOf('force') &&
          options.rest.isEmpty;
      final confirmedScreen = _isScreen(options) &&
          options.boolOf('show-sensitive') && options.boolOf('force');
      if (!confirmedDetail && !confirmedScreen) {
        throw CliUsageException(
          '蛟湖阅读身份字段须在 jh-read 或 screen 上同时指定 --show-sensitive 与 --force。',
          hint: usage,
        );
      }
    }
    if (!_isScreen(options)) {
      final result = await super.run(ctx);
      final records = result.data['records'] as List<Map<String, Object?>>;
      return CliCommandResult(result.data, meta: result.meta, human: _recordsText(records));
    }

    if (ctx.offline) {
      final offline = _screenError(CliErrorCode.cacheMiss, '离线模式仅提供学分说明。',
          status: 'unavailable');
      return _screenResult(offline, offline, source: 'built-in');
    }

    final id = await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account'));
    if (id.isEmpty || await ctx.kernel.savedAccount(id) == null) {
      final missing = _screenError(CliErrorCode.notLoggedIn, '没有可用的本机账号。',
          status: 'unavailable');
      return _screenResult(missing, missing, source: 'built-in');
    }

    final [progress, ssp] = await Future.wait([
      _screenSection(() async {
        final bundle = await ctx.kernel.readCreditProgress(account: id);
        return (
          json: {'status': 'ok', 'data': readCreditProgressJson(bundle)},
          human: readCreditProgressText(bundle),
        );
      }),
      _screenSection(() async {
        final records = await _records(ctx, id);
        return (
          json: {
            'status': records.isEmpty ? 'empty' : 'ok',
            'data': _recordsJson(records),
          },
          human: _recordsText(records),
        );
      }),
    ]);
    return _screenResult(progress, ssp, source: 'mixed');
  }

  CliCommandResult _screenResult(
    _JhReadSection progress, _JhReadSection ssp, {required String source}
  ) {
    const section = SettingsSection.libraryEdu;
    final settingsArgv = ['settings', 'sections', section.name];
    return CliCommandResult({
      'rules': {'status': 'ok', 'data': readCreditRulesJson()},
      'progress': progress.json,
      'ssp': ssp.json,
      'settings': {'label': section.label, 'argv': settingsArgv},
    }, meta: {'source': source}, human: [
      '蛟湖阅读',
      '${section.label}设置：sjxufe ${settingsArgv.join(' ')}',
      '', readCreditRulesText(), '',
      '四部分进度', progress.human, '',
      '学工平台加分记录', ssp.human,
    ].join('\n'));
  }

  String _recordsText(List<Map<String, Object?>> records) {
    if (records.isEmpty) {
      const empty = jhReadRecordsEmptyState;
      return '${empty.title}\n${empty.message}';
    }
    const identityLabels = {
      'studentId': '学号', 'name': '姓名', 'college': '学院', 'className': '班级',
    };
    return records.map((record) => [
      '${record['bonusLabel']}${record['credit'] == '' ? '' : ' · ${record['credit']} 学分'}',
      for (final entry in identityLabels.entries)
        if (record[entry.key] case final String value when value.isNotEmpty)
          '${entry.value}：$value',
      '入馆学习：${record['entryLearningLabel']}；借阅合格：${record['borrowQualifiedLabel']}',
      if (record['hasDetail'] == true) '学工平台已生成该记录详单',
    ].join('\n')).join('\n\n');
  }

  Map<String, Object?> _recordsJson(List<Map<String, Object?>> records) => {
    'records': records,
    if (records.isEmpty) 'emptyState': {
      'title': jhReadRecordsEmptyState.title,
      'message': jhReadRecordsEmptyState.message,
    },
  };

  Future<_JhReadSection> _screenSection(
    Future<_JhReadSection> Function() read,
  ) async {
    try {
      return await read();
    } on KernelDataUnavailableError {
      return _screenError(CliErrorCode.unavailable, '本机账号资料不足，无法读取该区块。',
          status: 'unavailable');
    } on SspAuthenticationException {
      return _screenError(CliErrorCode.auth, '学工平台认证失败。');
    } on SspSessionExpiredException {
      return _screenError(CliErrorCode.auth, '学工平台会话已失效。');
    } on KernelAuthError {
      return _screenError(CliErrorCode.auth, '登录态不可用。');
    } on ReadCreditApiException {
      return _screenError(CliErrorCode.network, '未能取得阅读学分进度。');
    } on SspApiException {
      return _screenError(CliErrorCode.network, '学工平台未能返回可用记录。');
    } on DioException {
      return _screenError(CliErrorCode.network, '无法连接数据源。');
    } catch (_) {
      return _screenError(CliErrorCode.internal, '读取该区块时发生内部错误。');
    }
  }

  _JhReadSection _screenError(
    CliErrorCode code, String message, {String status = 'error'}
  ) => (
    json: {'status': status, 'error': {'code': code.wire, 'message': message}},
    human: message,
  );

  @override
  Future<Map<String, Object?>> load(CliRunContext ctx, Account account) async {
    try {
      return _recordsJson(await _records(ctx, account.cardNumber));
    } on KernelDataUnavailableError catch (e) {
      throw CliException(CliErrorCode.unavailable, e.message,
        hint: '先在 App 打开「我的」，加载学籍信息。');
    }
  }

  Future<List<Map<String, Object?>>> _records(CliRunContext ctx, String id) async {
    final records = await ctx.kernel.jhReadRecords(account: id);
    final showSensitive = ctx.options.boolOf('show-sensitive');
    return [for (final r in records) {
      'bonusName': r.bonusName, 'entryLearning': r.entryLearning,
      'borrowQualified': r.borrowQualified, 'credit': r.credit,
      'bonusLabel': r.bonusLabel, 'entryLearningLabel': r.entryLearningLabel,
      'borrowQualifiedLabel': r.borrowQualifiedLabel,
      if (r.hasDetail) 'hasDetail': true,
      if (showSensitive) ...{
        'studentId': r.studentId,
        'name': r.name,
        'college': r.college,
        'className': r.className,
      },
    }];
  }
}
