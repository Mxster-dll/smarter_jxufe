import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/competition.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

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
      description: '读取本人志愿服务活动、累计认定时长与分数进度；数据来自学校综合管理平台。',
    ),
    invocation: emptyCliAiToolInvocation,
  );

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
      if (activities.isEmpty) {
        throw CliException(CliErrorCode.unavailable, '暂无可导出的志愿时长记录。');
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
    return {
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
      'activities': [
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
      'records': [for (final r in report.records) {
        'year': r.year, 'project': r.projectName, 'credit': r.credit,
        'platform': r.platform,
      }],
      'board': {
        'totalRequired': overview.totalRequired, 'totalPassed': overview.totalPassed,
        'progressFraction': overview.progressFraction,
        'milestones': overview.milestones,
        'rows': [for (final r in overview.boardRows) {
          'name': r.name, 'earned': r.earned, 'required': r.required,
          'standard': r.standard, 'status': r.status,
          'passed': r.hasRequirement ? r.passed : null,
          'progressFraction': r.progressFraction,
        }],
      },
    };
  }
}

class CompetitionCommand extends _SspCommand {
  @override
  String get name => 'competition';

  @override
  String get summary => '查询学科竞赛，或显式确认后提交、删除本人申请';

  @override
  String get usage => 'sjxufe competition [applications|games] '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition publicity [--page N] [--student-id ID] '
      '[--name NAME] [--class CLASS] [--account ID]\n'
      '       sjxufe competition publicity-detail ID [--type individual|team] '
      '[--account ID]\n'
      '       sjxufe competition (application-detail|application-award) ID '
      '[--page N] [--year YEAR] [--name KEYWORD] [--account ID]\n'
      '       sjxufe competition awards GAME_ID [--account ID]\n'
      '       sjxufe competition members (--name NAME | --student-id ID) '
      '[--page N] [--account ID]\n'
      '       sjxufe competition apply --values FILE --force [--account ID]\n'
      '       sjxufe competition delete ID --year YEAR --name EXACT_NAME --force '
      '[--account ID]';

  @override
  void validateOptions(CliOptions options) {
    final rest = options.rest;
    if (rest.isNotEmpty && rest.first == 'apply') {
      if (rest.length != 1 || (options.opt('values') ?? '').trim().isEmpty ||
          !options.boolOf('force') ||
          (options.has('account') && (options.opt('account') ?? '').trim().isEmpty) ||
          options.flags.keys.any((key) => !const {
            'values', 'force', 'account', 'data-dir', 'assets-dir',
            'timeout', 'json', 'human', 'verbose',
          }.contains(key))) {
        throw CliUsageException('提交申请须指定 --values FILE，并用 --force 确认。', hint: usage);
      }
      return;
    }
    if (rest.isNotEmpty && rest.first == 'delete') {
      if (rest.length != 2 || (int.tryParse(rest[1]) ?? 0) <= 0 ||
          (options.opt('year') ?? '').trim().isEmpty ||
          (options.opt('name') ?? '').trim().isEmpty ||
          (options.has('account') &&
              (options.opt('account') ?? '').trim().isEmpty) ||
          !options.boolOf('force') ||
          options.flags.keys.any((key) => !const {
            'year', 'name', 'force', 'account', 'data-dir', 'assets-dir',
            'timeout', 'json', 'human', 'verbose',
          }.contains(key))) {
        throw CliUsageException(
          '删除须指定申请 ID、比赛年份和完整比赛名称，并用 --force 确认。',
          hint: usage,
        );
      }
      return;
    }
    final validView = rest.isEmpty ||
        (rest.length == 1 &&
            const {'applications', 'games', 'publicity', 'members'}.contains(rest.first)) ||
        (rest.length == 2 &&
            const {
              'publicity-detail', 'application-detail', 'application-award',
              'awards',
            }.contains(rest.first) &&
            int.tryParse(rest[1]) != null && int.parse(rest[1]) > 0);
    if (!validView) {
      throw CliUsageException(usage);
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
    final id = account.cardNumber;
    if (view == 'apply') return _apply(ctx, id);
    final repo = await ctx.kernel.competitionRepository(id);
    if (view == 'members') {
      final members = await repo.fetchStudents(
        id, page: page, name: keyword, studentId: opts.optOr('student-id', ''),
      );
      return _page(view, members, (student) => {
        'memberId': student.rowId,
        'studentId': student.studentId,
        'name': student.name,
        'college': student.college,
        'className': student.className,
      });
    }
    if (view == 'delete') {
      final applyId = int.parse(opts.rest[1]);
      final unknown = CliException(
        CliErrorCode.outcomeUnknown,
        '删除请求可能已到达平台，但无法确认结果。',
        hint: '先查询 competition applications 核对本人申请，不要直接重试。',
      );
      try {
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
          'tiers': [
            for (final tier in award.tiers)
              {'label': tier.label, 'score': tier.score, 'selected': tier.selected},
          ],
        };
      }
      final detail = await repo.fetchApplyDetail(id, id: detailId, type: type);
      return _detail(view, detailId, type, detail);
    }
    if (view == 'publicity-detail') {
      final detailId = int.parse(opts.rest[1]);
      final type = opts.optOr('type', 'individual') == 'team'
          ? CompetitionType.team
          : CompetitionType.individual;
      final detail = await repo.fetchPublicityDetail(id, id: detailId, type: type);
      return _detail(view, detailId, type, detail);
    }
    if (view == 'publicity') {
      final publicity = await repo.fetchPublicityList(
        id,
        page: page,
        studentId: opts.optOr('student-id', ''),
        name: opts.optOr('name', ''),
        className: opts.optOr('class', ''),
      );
      return _page(view, publicity, (row) => {
        'id': row.id, 'studentId': row.studentId, 'studentName': row.studentName,
        'college': row.college, 'className': row.className,
        'gameName': row.gameName, 'type': row.type.name, 'time': row.time,
      });
    }
    if (view == 'games') {
      final games = await repo.fetchGames(id, page: page, year: year, gameName: keyword);
      return _page(view, games, (game) => {
        'id': game.id, 'year': game.year, 'name': game.name, 'level': game.level,
        'college': game.college, 'time': game.time, 'url': game.url,
      });
    }
    final applications = await repo.fetchApplyList(id, page: page, year: year, gameName: keyword);
    return _page(view, applications, (row) => {
      'id': row.id, 'year': row.year, 'gameName': row.gameName,
      'type': row.type.name, 'applyTime': row.applyTime, 'status': row.status,
    });
  }

  Future<Map<String, Object?>> _apply(CliRunContext ctx, String account) async {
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
    try {
      final applied = await repo.submitApplyChecked(account, game: matches.single,
        awardName: award, type: type, memberStudentIds: members.cast<String>(),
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

  Map<String, String>? _awardLevel(CompetitionAwardLevel level) =>
      level.isNotEmpty ? {'level': level.level, 'award': level.award} : null;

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
      Map<String, Object?> Function(T) encode) => {
    'view': view,
    'page': page.page,
    'totalPages': page.totalPages,
    'items': page.items.map(encode).toList(growable: false),
  };
}

class JhReadCommand extends _SspCommand {
  @override
  String get name => 'jh-read';

  @override
  String get summary => '查看本人的蛟湖阅读考核记录';

  @override
  String get usage => 'sjxufe jh-read [--account ID] [--show-sensitive]';

  @override
  Future<Map<String, Object?>> load(CliRunContext ctx, Account account) async {
    final name = account.displayName.trim();
    if (name.isEmpty) {
      throw CliException(CliErrorCode.unavailable, '本机账号记录没有学生姓名。',
        hint: '先在 App 打开「我的」，加载学籍信息。');
    }
    final repo = await ctx.kernel.jhReadRepository(account.cardNumber);
    final records = await repo.fetchReadRecords(
      account: account.cardNumber, studentName: name,
    );
    final showSensitive = ctx.options.boolOf('show-sensitive');
    return {'records': [for (final r in records) {
      'bonusName': r.bonusName, 'entryLearning': r.entryLearning,
      'borrowQualified': r.borrowQualified, 'credit': r.credit,
      if (showSensitive) ...{
        'studentId': r.studentId,
        'name': r.name,
        'college': r.college,
        'className': r.className,
      },
    }]};
  }
}
