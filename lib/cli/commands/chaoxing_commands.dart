import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:smarter_jxufe/cli/cli_chaoxing_request.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart'
    show AppKernel, KernelAuthError, KernelNetworkError;
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart'
    show TeachingMaterialPageOutOfRange;
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_display.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_links.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_scan.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_space.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_today_links.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';

typedef _AttachmentRead = ({String name, File? output});

class ChaoxingCommand extends CliCommand {
  @override
  String get name => 'chaoxing';

  @override
  String get summary => '读取学习通快照和详情、预览或导出附件和课件、导出资料，显式确认后暂存或提交作业';

  @override
  String get usage => 'sjxufe chaoxing [--account ID] [--cached]\n'
      '       sjxufe chaoxing today [--account ID] [--cached] [--human]  今天的快照预览和离线快捷入口\n'
      '       sjxufe chaoxing works [--filter all|todo|pending-review|done] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing notices [--filter all|unread|pinned] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing signs [COURSE_KEY] [--filter all|unknown|known|ongoing] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing courses [--term TERM] [--query TEXT] [--account ID] [--cached] [--human]\n'
      '       sjxufe chaoxing refresh [--account ID]\n'
      '       sjxufe chaoxing refresh-signs --force [--all] [--account ID]\n'
      '       sjxufe chaoxing refresh-signs-preview [--all] [--account ID] [--cached]\n'
      '       sjxufe chaoxing clear-cache-preview --account ID [--cached]\n'
      '       sjxufe chaoxing clear-cache --account ID --force\n'
      '       sjxufe chaoxing check-now [--push-preview | --record] [--account ID]\n'
      '       sjxufe chaoxing space [--account ID]\n'
      '       sjxufe chaoxing space courses [--term TERM] [--query TEXT] [--account ID]\n'
      '       sjxufe chaoxing space inbox [--filter all|unread|pinned] [--query TEXT] [--account ID]\n'
      '       sjxufe chaoxing space inbox NOTICE_ID [--show-sensitive] [--account ID]\n'
      '       sjxufe chaoxing space inbox NOTICE_ID (attachment NAME_OR_KEY | media ENTRY_KEY) (--output FILE | --preview --json) [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section overview [--account ID] [--cached]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section progress [--live] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section signs [--live | --cached] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section works [--live | --cached] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section notices [--live | --cached] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section study [--live] [--show-sensitive --force] [--account ID]\n'
      '       sjxufe chaoxing sign SIGN_KEY [--class-id ID] [--account ID] [--cached]\n'
      '       sjxufe chaoxing sign SIGN_KEY --live --course-key COURSE_KEY [--account ID]\n'
      '       sjxufe chaoxing slides COURSE_KEY SECTION_KEY [--live] [--output FILE [--page N]] [--account ID]\n'
      '       sjxufe chaoxing slides COURSE_KEY SECTION_KEY --page N --preview --json [--live] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY [FOLDER_NAME_OR_KEY ...] --section materials [--live] [--file NAME_OR_KEY --output FILE] [--account ID]\n'
      '       sjxufe chaoxing notice NOTICE_ID [--account ID] [--cached]\n'
      '       sjxufe chaoxing notice NOTICE_ID attachment NAME_OR_KEY (--output FILE | --preview --json) [--account ID]\n'
      '       sjxufe chaoxing notice NOTICE_ID media ENTRY_KEY (--output FILE | --preview --json) [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY attachment NAME_OR_KEY (--output FILE | --preview --json) [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY --live --course-key COURSE_KEY [attachment NAME_OR_KEY (--output FILE | --preview --json)] [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY draft-preview|submit-preview --live --course-key COURSE_KEY --values FILE [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY draft-preview|submit-preview --values FILE [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY draft|submit --values FILE --force [--live --course-key COURSE_KEY] [--account ID]\n'
      '  --live 从同账号实时课程列表核对教学班，不读取或更新学习通快照。\n'
      '  --preview --json 返回 PDF 或图片的 Base64 正文，不落盘；课件预览须指定从 1 开始的页码。\n'
      '  work 仅在题页开放、有题目且作答可见时返回 answerProgress（平台回填的作答统计）。\n'
      '  --push-preview 按本机桌面账本预览新通知，不写账本、不发送系统通知。\n'
      '  --record 记录本次检查，不改变推送基线和轮询时间，不发送系统通知。';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'clear-cache' ? CliCachedMode.writes : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final result = await _run(ctx);
    if (!ctx.options.boolOf('live')) return result;
    return CliCommandResult(result.data, human: result.human,
      meta: {...result.meta, 'source': 'live', 'courseSource': 'live-list'});
  }

  Future<CliCommandResult> _run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final slides = args.firstOrNull == 'slides';
    final inlinePreview = ctx.options.boolOf('preview');
    if (ctx.options.has('preview')) {
      final validTarget = switch (args) {
        ['notice', _, 'attachment' || 'media', _] => true,
        ['work', _, 'attachment', _] => true,
        ['space', 'inbox', _, 'attachment' || 'media', _] => true,
        ['slides', _, _] => ctx.options.has('page'),
        _ => false,
      };
      if (!inlinePreview || !validTarget || !ctx.options.boolOf('json') ||
          ctx.options.has('human') || ctx.options.has('output')) {
        throw CliUsageException('附件预览须用 attachment 或 media，课件预览须用 slides --page N；'
            '两者都须显式指定 --preview --json，不接受 --output 或 --human。');
      }
    }
    final liveCourse = ctx.options.has('live');
    final liveWork = liveCourse && args.firstOrNull == 'work';
    final liveSign = liveCourse && args.firstOrNull == 'sign';
    final workAction = args.firstOrNull == 'work' && args.length == 3 ? args[2] : null;
    final write = const {'draft', 'submit'}.contains(workAction);
    final workPreview = const {'draft-preview', 'submit-preview'}.contains(workAction);
    if (liveCourse && (!ctx.options.boolOf('live') ||
        !(liveWork || liveSign || args.firstOrNull == 'slides' || (args.firstOrNull == 'detail' &&
            const {'progress', 'study', 'materials', 'signs', 'works', 'notices'}.contains(ctx.options.opt('section')))))) {
      throw CliUsageException('--live 仅用于课程详情、课件、作业及签到查询。');
    }
    final liveCourseKey = ctx.options.opt('course-key');
    if (liveWork) {
      final flags = {'live', 'course-key', 'output', 'preview', 'account', 'data-dir',
        'assets-dir', 'timeout', 'json', 'human', 'verbose', 'cached', 'no-refresh',
        if (workPreview || write) 'values', if (write) 'force'};
      final workKey = args.elementAtOrNull(1);
      final keyPattern = RegExp(r'^[^/\s]+/[^/\s]+$');
      if (liveCourseKey == null || !keyPattern.hasMatch(liveCourseKey) ||
          workKey == null || !keyPattern.hasMatch(workKey) ||
          liveCourseKey.split('/').first != workKey.split('/').first ||
          !(args.length == 2 || workPreview || write ||
              (args.length == 4 && args[2] == 'attachment')) ||
          ctx.options.flags.keys.any((key) => !flags.contains(key))) {
        throw CliUsageException('实时作业命令须指定同一课程的 --course-key COURSE_KEY，并提供操作所需参数。');
      }
    } else if (liveSign) {
      const flags = {'live', 'course-key', 'account', 'data-dir', 'assets-dir',
        'timeout', 'json', 'human', 'verbose', 'cached', 'no-refresh'};
      final signKey = args.elementAtOrNull(1);
      final keyPattern = RegExp(r'^[^/\s]+/[^/\s]+$');
      if (args.length != 2 || liveCourseKey == null ||
          !keyPattern.hasMatch(liveCourseKey) || signKey == null ||
          !keyPattern.hasMatch(signKey) ||
          liveCourseKey.split('/').first != signKey.split('/').first ||
          ctx.options.flags.keys.any((key) => !flags.contains(key))) {
        throw CliUsageException('实时签到详情须指定同一课程的 --course-key COURSE_KEY。');
      }
      if (ctx.offline) {
        throw CliException(CliErrorCode.cacheMiss, '实时签到详情需要联网。');
      }
    } else if (ctx.options.has('course-key')) {
      throw CliUsageException('--course-key 仅用于 chaoxing work 或 sign 的 --live 模式。');
    }
    final checkNow = args.firstOrNull == 'check-now';
    final signDetail = args.firstOrNull == 'sign';
    final signClassId = ctx.options.opt('class-id')?.trim();
    if (ctx.options.has('class-id') &&
        (!signDetail || signClassId == null || signClassId.isEmpty)) {
      throw CliUsageException('--class-id ID 仅用于 chaoxing sign，必须指定教学班 ID。');
    }
    final preview = ctx.options.flags['push-preview'];
    if (preview != null && (!checkNow || !const {'true', 'false'}.contains(preview))) {
      throw CliUsageException('--push-preview 仅用于 chaoxing check-now。');
    }
    final record = ctx.options.has('record');
    if (record && (!checkNow || !ctx.options.boolOf('record') || preview == 'true')) {
      throw CliUsageException('--record 仅用于 chaoxing check-now，且不能与 --push-preview 同用。');
    }
    if (args.firstOrNull == 'clear-cache-preview') return _clearCache(ctx, preview: true);
    if (args.firstOrNull == 'clear-cache') return _clearCache(ctx, preview: false);
    if (args.firstOrNull == 'space') return _learningSpace(ctx);
    if (args.firstOrNull == 'today') return _today(ctx);
    if (args.firstOrNull == 'refresh-signs-preview') return _refreshSignsPreview(ctx);
    final detail = args.isNotEmpty && args.first == 'detail';
    final refresh = args.isNotEmpty && args.first == 'refresh';
    final refreshSigns = args.isNotEmpty && args.first == 'refresh-signs';
    final work = args.isNotEmpty && args.first == 'work';
    final notice = args.isNotEmpty && args.first == 'notice';
    final listWorks = args.isNotEmpty && args.first == 'works';
    final listNotices = args.isNotEmpty && args.first == 'notices';
    final listCourses = args.isNotEmpty && args.first == 'courses';
    final listSigns = args.isNotEmpty && args.first == 'signs';
    final list = listWorks || listNotices || listCourses || listSigns;
    final slidePage = slides ? ctx.options.intOpt('page') : null;
    if (ctx.options.has('page') && (slidePage == null || slidePage < 1)) {
      throw CliUsageException('--page 仅用于课件导出或预览，必须是从 1 开始的整数。');
    }
    final section = ctx.options.opt('section');
    final cachedCourseSigns = !liveCourse && section == 'signs' && ctx.offline;
    final snapshotDetail = !liveCourse && const {'overview', 'works', 'notices'}.contains(section);
    final showStudyHeader = detail && section == 'study' &&
        ctx.options.boolOf('show-sensitive');
    if (showStudyHeader && !ctx.options.boolOf('force')) {
      throw CliUsageException('学习记录页头可能含姓名；输出时须同时指定 --show-sensitive 和 --force。');
    }
    final materials = detail && section == 'materials';
    final readAttachment = (work || notice) && args.length == 4 && args[2] == 'attachment';
    final readNoticeImage = notice && args.length == 4 && args[2] == 'media';
    final exportMaterial = materials && ctx.options.has('file');
    final exportSlides = slides && ctx.options.has('output');
    if ((!detail && !refresh && !refreshSigns && !checkNow && !signDetail && !work && !notice && !slides && !list && args.isNotEmpty) ||
        (detail && (args.length < 2 || (!materials && args.length != 2))) ||
        (signDetail && (args.length != 2 || args[1].trim().isEmpty)) ||
        (refresh && args.length != 1) ||
        (refreshSigns && (args.length != 1 || ctx.options.flags.keys.any((key) =>
          !const {'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
            'verbose', 'cached', 'no-refresh', 'force', 'all'}.contains(key)))) ||
        (checkNow && (args.length != 1 || ctx.options.flags.keys.any((key) =>
          !const {'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
            'verbose', 'cached', 'no-refresh', 'push-preview', 'record'}.contains(key)))) ||
        (slides && (args.length != 3 || args[1].trim().isEmpty || args[2].trim().isEmpty))) {
      throw CliUsageException(usage);
    }
    final filterName = ctx.options.optOr('filter', 'all');
    final query = ctx.options.optOr('query', '');
    final workFilter = ChaoxingWorkFilter.values
        .where((filter) => filter.code == filterName).firstOrNull;
    final noticeFilter = _noticeFilterOf(filterName);
    final signFilter = ChaoxingSignFilter.values
        .where((filter) => filter.name == filterName).firstOrNull;
    if (list) {
      const acceptedFlags = {
        'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
        'verbose', 'cached', 'no-refresh', 'filter', 'query', 'term',
      };
      final validLength = args.length == 1 ||
          (listSigns && args.length == 2 && args[1].trim().isNotEmpty);
      final validFilter = switch (args.first) {
        'works' => workFilter != null,
        'notices' => noticeFilter != null,
        'signs' => signFilter != null,
        _ => !ctx.options.has('filter'),
      };
      if (!validLength || !validFilter ||
          ctx.options.flags.keys.any((key) => !acceptedFlags.contains(key)) ||
          (ctx.options.has('filter') && ctx.options.opt('filter') == null) ||
          (ctx.options.has('query') && ctx.options.opt('query') == null) ||
          (ctx.options.has('term') && ctx.options.opt('term') == null) ||
          (!listCourses && ctx.options.has('term'))) {
        throw CliUsageException(usage);
      }
    } else if (ctx.options.has('filter') || ctx.options.has('query')) {
      throw CliUsageException(usage);
    }
    if (work && ((args.length != 2 && !readAttachment && !write && !workPreview) ||
        !RegExp(r'^[^/\s]+/[^/\s]+$').hasMatch(args[1]))) {
      throw CliUsageException(usage);
    }
    if (notice && ((args.length != 2 && !readAttachment && !readNoticeImage) || args[1].trim().isEmpty ||
        ctx.options.has('force'))) {
      throw CliUsageException(usage);
    }
    final outputPath = ctx.options.opt('output');
    final valuesPath = ctx.options.opt('values');
    final fileName = ctx.options.opt('file');
    if ((!materials && ctx.options.has('file')) ||
        (slides && (ctx.options.has('section') || (slidePage != null && !exportSlides && !inlinePreview))) ||
        (materials && (ctx.options.has('force') || args.skip(2).any((name) => name.trim().isEmpty))) ||
        (exportMaterial && (fileName == null || fileName.trim().isEmpty))) {
      throw CliUsageException(usage);
    }
    if (workPreview) {
      if (ctx.options.has('force') || valuesPath == null || valuesPath.trim().isEmpty) {
        throw CliUsageException('作业预览必须指定 --values FILE，不接受 --force。');
      }
    } else if (write) {
      if (!ctx.options.boolOf('force') || valuesPath == null || valuesPath.trim().isEmpty) {
        throw CliUsageException('作业暂存或正式提交必须指定 --values FILE 和 --force；正式提交不可撤回。');
      }
    } else if (ctx.options.has('values') || (work && ctx.options.has('force'))) {
      throw CliUsageException(usage);
    }
    final readsAttachment = readAttachment || readNoticeImage;
    final needsOutput = (!inlinePreview && readsAttachment) || exportMaterial || exportSlides;
    if (readsAttachment && args[3].trim().isEmpty) throw CliUsageException(usage);
    if (needsOutput) {
      if (outputPath == null || outputPath.trim().isEmpty) {
        throw CliUsageException(usage);
      }
    } else if (ctx.options.has('output')) {
      throw CliUsageException(usage);
    }
    if (detail && !const {'overview', 'progress', 'study', 'materials', 'signs',
      'works', 'notices',
    }.contains(section)) {
      throw CliUsageException(usage);
    }
    if (!detail && section != null) throw CliUsageException(usage);
    if (refresh && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通刷新需要联网，--cached 模式不会请求网络。',
          hint: '去掉 --cached 后显式执行 chaoxing refresh。');
    }
    if (refreshSigns) {
      if (ctx.offline) {
        throw CliException(CliErrorCode.cacheMiss, '签到批量更新需要联网；离线查询请用 chaoxing signs。');
      }
      if (!ctx.options.boolOf('force')) {
        throw CliUsageException('签到批量更新会逐课读取个人状态，确认后请加 --force。');
      }
    }
    if (checkNow && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通通知检查需要联网，--cached 模式不会请求网络。');
    }
    if (work && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通作业题页没有本地缓存，--cached 模式不会联网。');
    }
    if (notice && readsAttachment && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '通知附件和图片没有本地文件缓存，--cached 模式不会联网。');
    }
    if (slides && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通课件读取需要在线认证和浏览器，--cached 模式不会联网。');
    }
    if (detail && !snapshotDetail && !cachedCourseSigns && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通课程详情需要联网，--cached 模式不会请求网络。',
          hint: '去掉 --cached 后指定单课程详情；详情读取会遵守学习通请求限流与风控冷却。');
    }
    final output = needsOutput ? File(outputPath!).absolute : null;
    if (output != null) await _checkOutputPath(output);
    final attachmentRead = readsAttachment ? (name: args[3], output: output) : null;
    final values = write || workPreview ? await _loadWorkValues(valuesPath!) : null;
    final submission = values == null ? null : (
      values: values,
      draft: workAction == 'draft' || workAction == 'draft-preview',
      preview: workPreview,
    );
    final account = await _savedAccount(ctx);
    if (liveSign) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final sign = await requestChaoxingData(
        () => repository.learningSpaceSign(liveCourseKey!, args[1]),
        subject: '签到详情',
      );
      return _signDetailResult(sign, ctx.now, source: 'live',
        refreshStatus: sign.hasKnownStatus ? 'ok' : 'unconfirmed');
    }
    if (liveWork) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final selected = await requestChaoxingData(
        () => repository.learningSpaceWork(liveCourseKey!, args[1]),
        subject: '指定教学班的作业',
      );
      return _renderWorkPaper(ctx, account, repository, selected.course, selected.work,
        attachmentRead: attachmentRead,
        submission: submission);
    }
    if (checkNow) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final notices = await requestChaoxingData(
        () => repository.fetchNoticesOnly(),
        subject: '通知',
      );
      final receipt = record ? await _recordNoticeCheck(ctx, account, notices) : null;
      if (notices == null) {
        throw CliException(
          CliErrorCode.network,
          '未能获取学习通通知；本次检查结果未知，不代表没有通知。',
          details: receipt == null ? null : {'pushCheck': receipt},
        );
      }
      return CliCommandResult({
        'checked': true,
        'noticeCount': notices.length,
        'notices': [for (final item in notices) _noticeJson(item)],
        if (preview == 'true')
          'pushPreview': await _noticePushPreview(ctx, account, notices),
        'pushCheck': ?receipt,
      }, meta: {'source': 'live', 'scope': 'notice-check'});
    }
    final ChaoxingRepository? liveRepository;
    final ChaoxingSnapshot? sourceSnapshot;
    if (liveCourse) {
      if (!RegExp(r'^[^/\s]+/[^/\s]+$').hasMatch(args[1])) {
        throw CliUsageException('请从 chaoxing space courses 复制课程键。');
      }
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      if (section == 'notices') {
        final result = await requestChaoxingData(
          () => repository.learningSpaceCourseNotices(args[1]), subject: '课程通知',
        );
        return CliCommandResult({
          'course': _courseJson(result.course),
          'section': section,
          'coverage': 'current_inbox_page',
          'pageNoticeCount': result.pageNoticeCount,
          'noticeCount': result.notices.length,
          'notices': [for (final notice in result.notices) _noticeRowJson(notice, ctx.now)],
        }, meta: const {'scope': 'course-notices'}, human: [
          '${result.course.displayName} · 通知（当前收件箱页）',
          '匹配 ${result.notices.length} 条',
          for (final notice in result.notices) _noticeRowHuman(notice, ctx.now),
        ].join('\n'));
      }
      if (section == 'signs') {
        final result = await requestChaoxingData(
          () => repository.learningSpaceCourseSigns(args[1]), subject: '签到统计',
        );
        return _signListResult(ChaoxingSnapshot(
          courses: [result.course],
          signs: result.signs,
          confirmedSignCourseKeys: [result.course.key],
        ), ctx.now, course: result.course, extra: {
          'course': _courseJson(result.course),
          'section': section,
          'refreshStatus': 'ok',
        }, meta: const {'scope': 'single-course'});
      }
      if (section == 'works') {
        final result = await requestChaoxingData(
          () => repository.learningSpaceCourseWorks(args[1]), subject: '课程作业',
        );
        final works = chaoxingOrderedCourseWorks(result.works, result.course);
        return CliCommandResult({
          'course': _courseJson(result.course),
          'section': section,
          'workCount': works.length,
          'openWorkCount': works.where((work) => work.status.isOpen).length,
          'works': [for (final work in works) _workJson(work, ctx.now)],
        }, meta: const {'scope': 'single-course'}, human: [
          '${result.course.displayName} · 课程作业',
          '共 ${works.length} 条作业',
          for (final work in works) _workRowHuman(work, ctx.now, showCourse: false),
        ].join('\n'));
      }
      final course = await requestChaoxingData(
        () => repository.learningSpaceCourse(args[1]), subject: '教学班',
      );
      liveRepository = repository;
      // Reuse the detail adapters with only the verified course in memory.
      sourceSnapshot = ChaoxingSnapshot(courses: [course]);
    } else {
      liveRepository = null;
      sourceSnapshot = await (await ctx.kernel.chaoxingStore(account)).load();
    }
    if (refresh) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      final updated = await repository.refresh(
        previous: sourceSnapshot,
        force: true,
        onProgress: ctx.verbose
            ? (progress) => ctx.log('学习通刷新 ${progress.phase.name} ${progress.done}/${progress.total}')
            : null,
      );
      return CliCommandResult(_snapshotJson(updated, ctx.now), meta: {
        'source': 'live',
        'fetchedAt': updated.fetchedAt?.toIso8601String(),
        'throttled': updated.throttled,
      });
    }
    final snapshot = sourceSnapshot ?? _missingSnapshot();
    if (refreshSigns) {
      final allCourses = ctx.options.boolOf('all');
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final result = await requestChaoxingData(() => repository.refreshSignStatistics(
        snapshot,
        allCourses: allCourses,
        onProgress: (progress) {
          ctx.ensureActive();
          if (ctx.verbose) ctx.log('学习通签到刷新 ${progress.done}/${progress.total}');
        },
      ), subject: '签到统计');
      final updated = result.updatedCourseKeys;
      final failed = result.failedCourseKeys;
      final status = result.throttled ? 'throttled'
          : failed.isNotEmpty ? (updated.isEmpty ? 'failed' : 'partial')
          : updated.isEmpty ? 'no-targets' : 'ok';
      return CliCommandResult({
        'scope': ChaoxingSignRefreshScope.fromAllCourses(allCourses).code,
        'status': status,
        'updatedCourseKeys': updated,
        'failedCourseKeys': failed,
        'pendingCourseKeys': result.pendingCourseKeys,
      }, meta: {
        'source': updated.isEmpty ? 'cache' : status == 'ok' ? 'live' : 'mixed',
        'throttled': result.throttled,
      });
    }
    if (list) {
      if (listSigns) {
        final course = args.length == 2 ? _selectCourse(snapshot, args[1]) : null;
        return _signListResult(snapshot, ctx.now, course: course, query: query,
          filter: signFilter!, meta: {
            'source': 'cache',
            'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
            'throttled': snapshot.throttled,
          });
      }
      if (listCourses) {
        final result = chaoxingCourseList(
          snapshot.courses, term: ctx.options.opt('term'), query: query,
        );
        final worksByCourse = chaoxingWorksByCourse(snapshot);
        final rows = [for (final course in result.courses) (
          course: course,
          works: worksByCourse[course.key] ?? const <ChaoxingWork>[],
          scan: chaoxingWorkScanStatus(snapshot, course.key),
        )];
        return CliCommandResult({
          'term': result.selectedTerm,
          'query': query,
          'availableTerms': result.availableTerms,
          'allTermsLabel': result.allTermsLabel,
          'totalCount': result.totalCount,
          'matchedCount': result.courses.length,
          'summary': result.summary,
          'emptyReason': result.empty?.reason,
          'emptyText': result.empty?.text,
          'courses': [
            for (final row in rows) _coursePreviewJson(row.course, row.works, row.scan, ctx.now),
          ],
        }, meta: {
          'source': 'cache',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        }, human: [
          result.summary,
          '学期：${result.selectedTerm ?? result.allTermsLabel}',
          if (result.availableTerms.isNotEmpty) '可选学期：${result.availableTerms.join('、')}',
          ?result.empty?.text,
          for (final row in rows) [
            '${row.course.displayName} [${row.course.key}]',
            row.scan.previewText(row.works),
            if (row.scan.note.isNotEmpty) row.scan.note,
          ].join(' · '),
        ].join('\n'));
      }
      if (listWorks) {
        final result = chaoxingWorkList(snapshot, filter: workFilter!, query: query);
        final coverage = result.coverage;
        final empty = result.empty;
        return CliCommandResult({
          'filter': filterName,
          'query': query,
          'works': [for (final item in result.works) _workJson(item, ctx.now)],
          'unscannedCourseKeys': snapshot.unscannedCourseKeys.toList(),
          'skippedCourseKeys': snapshot.skippedCourseKeys,
          'filterOptions': [for (final option in result.filterOptions) {
            'value': option.filter.code,
            'label': option.filter.label,
            'count': option.count,
          }],
          'coverage': {
            'scopeCount': coverage.scopeCount,
            'confirmedCount': coverage.confirmedCount,
            'unresolvedCount': coverage.unresolvedCount,
            'skippedCount': coverage.skippedCount,
          },
          'summary': result.summary,
          'emptyReason': empty?.reason,
          'emptyText': empty?.text,
        }, meta: {
          'source': 'cache',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        }, human: [
          result.summary,
          for (final option in result.filterOptions) '${option.filter.label}（${option.count}）',
          if (empty != null) empty.text,
          for (final work in result.works) _workRowHuman(work, ctx.now),
        ].join('\n'));
      }
      final result = chaoxingNoticeList(snapshot, filter: noticeFilter!, query: query);
      final empty = result.empty;
      final warningText = result.warningText;
      return CliCommandResult({
        'filter': filterName,
        'query': query,
        'notices': [for (final item in result.notices)
          _noticeRowJson(item, ctx.now, snapshot: snapshot,
            snippetLength: chaoxingFullNoticeSnippetLength)],
        'noticesAvailable': snapshot.noticesAvailable,
        'unreadNoticeCount': snapshot.unreadNoticeCount,
        'filterOptions': [for (final option in result.filterOptions) {
          'value': option.filter.name,
          'label': option.filter.label,
          'count': option.count,
        }],
        'summary': result.summary,
        'warningText': warningText,
        'emptyReason': empty?.reason,
        'emptyText': empty?.text,
      }, meta: {
        'source': 'cache',
        'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
      }, human: [
        result.summary,
        for (final option in result.filterOptions) option.text,
        ?warningText,
        if (empty != null) empty.text,
        for (final notice in result.notices) _noticeRowHuman(notice, ctx.now,
          snippetLength: chaoxingFullNoticeSnippetLength),
      ].join('\n'));
    }
    if (signDetail) {
      final matches = snapshot.signs.where((sign) => sign.key == args[1] &&
          (signClassId == null || sign.classId == signClassId)).toList();
      if (matches.isEmpty) {
        throw CliException(CliErrorCode.cacheMiss, '快照中找不到匹配的签到记录。');
      }
      if (matches.length != 1) {
        throw CliException(CliErrorCode.unavailable, '快照中匹配的签到记录不唯一。',
          hint: signClassId == null ? '请从 chaoxing signs 读取 classId 后加 --class-id。' : null);
      }
      final selected = matches.single;
      if (ctx.offline || selected.hasKnownStatus) {
        return _signDetailResult(selected, ctx.now, refreshStatus: 'not_requested', source: 'cache');
      }
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      try {
        final updated = await repository.refreshSignDetail(snapshot, selected);
        final refreshed = updated.signs.where((item) =>
            item.key == selected.key && item.classId == selected.classId).toList();
        if (refreshed.length != 1) {
          throw CliException(CliErrorCode.unavailable, '查询后无法唯一确认该签到记录。');
        }
        final sign = refreshed.single;
        return _signDetailResult(sign, ctx.now,
          refreshStatus: sign.hasKnownStatus ? 'ok' : 'unconfirmed',
          source: 'live');
      } catch (error) {
        if (error is CliException) rethrow;
        return _signDetailResult(selected, ctx.now, refreshStatus: 'failed', source: 'cache');
      }
    }
    if (work) {
      return _workPaper(ctx, account, snapshot, args[1],
        attachmentRead: attachmentRead,
        submission: submission);
    }
    if (notice) {
      return _noticeDetail(ctx, account, snapshot, args[1],
        attachmentRead: attachmentRead, readImage: readNoticeImage);
    }
    if (slides) {
      final course = _selectCourse(snapshot, args[1]);
      ctx.ensureActive();
      final repository = liveRepository ?? await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final progress = await requestChaoxingData(
        () => repository.courseProgress(course), subject: '课程进度',
      );
      final slide = _slideSectionsByKey(account, course, progress)[args[2]]?.singleOrNull;
      if (slide == null) {
        throw CliException(CliErrorCode.unavailable, '无法从当前课程进度中唯一确认该课件小节。',
          hint: '先运行 sjxufe chaoxing detail ${args[1]} --section progress'
              '${liveCourse ? ' --live' : ''}，再复制目标小节的 entryKey。');
      }
      ctx.ensureActive();
      final ChaoxingAttachmentFile file;
      int? pageCount;
      try {
        if (output == null && !inlinePreview) {
          final count = await ctx.kernel.chaoxingTeachingMaterialPageCount(
            account: account, course: course, progress: progress, section: slide,
          );
          ctx.ensureActive();
          return CliCommandResult({'title': slide.name, 'pageCount': count});
        }
        if (slidePage == null) {
          final pdf = await ctx.kernel.exportChaoxingTeachingMaterial(
            account: account, course: course, progress: progress,
            section: slide,
          );
          file = ChaoxingAttachmentFile(
            fileName: '课件.pdf', mimeType: 'application/pdf', bytes: pdf,
          );
        } else {
          final result = await ctx.kernel.exportChaoxingTeachingMaterialPage(
            account: account, course: course, progress: progress,
            section: slide, pageNumber: slidePage,
          );
          file = result.file;
          pageCount = result.pageCount;
        }
      } on TeachingMaterialPageOutOfRange catch (error) {
        throw CliUsageException('课件只有 ${error.pageCount} 页'
            '${inlinePreview ? '，无法预览该页。' : '，未生成文件。'}');
      } on KernelAuthError {
        throw CliException(CliErrorCode.auth, '学习通认证未成功，请重新登录后再试。');
      } on KernelNetworkError {
        throw CliException(CliErrorCode.network, '学习通课件请求失败，请检查网络后重试。');
      } on TimeoutException {
        throw CliException(CliErrorCode.network, '学习通课件阅读或下载超时，请稍后重试。');
      } on SocketException {
        throw CliException(CliErrorCode.network, '学习通课件阅读器连接或页面下载失败，请检查网络后重试。');
      } on ProcessException {
        throw CliException(CliErrorCode.unavailable, '无法启动读取课件所需的 Edge/Chrome 浏览器。',
          hint: '安装 Edge/Chrome，或通过 SJXUFE_BROWSER_PATH 指定浏览器。');
      } on FileSystemException {
        throw CliException(CliErrorCode.unavailable, '无法创建读取课件所需的临时浏览器环境。');
      } on StateError {
        throw CliException(CliErrorCode.unavailable, '课件浏览器不可用或读取器未就绪。',
          hint: '安装 Edge/Chrome，或通过 SJXUFE_BROWSER_PATH 指定浏览器。');
      } on FormatException {
        throw CliException(CliErrorCode.unavailable, '学习通没有返回完整、有效的课件页序；'
            '${inlinePreview ? '无法预览该页。' : '未生成文件。'}');
      }
      ctx.ensureActive();
      if (output == null) {
        return _inlineAttachmentPreview(file.fileName, file,
          scope: 'teaching-material-page',
          extra: {'title': slide.name, 'page': slidePage, 'pageCount': pageCount},
        );
      }
      return _saveAttachment(
        output, file.fileName, file,
        scope: slidePage == null ? 'teaching-material-pdf' : 'teaching-material-page',
        extra: {if (slidePage != null) ...{'page': slidePage, 'pageCount': pageCount}},
      );
    }
    if (detail) {
      final key = args[1];
      final courses = snapshot.courses.where((course) => course.key == key).toList();
      if (courses.isEmpty) {
        throw CliException(CliErrorCode.cacheMiss, '快照中找不到课程键：$key',
            hint: '先运行 `sjxufe chaoxing` 查看可用课程键。');
      }
      if (courses.length != 1) {
        throw CliException(CliErrorCode.unavailable, '快照中课程键不唯一。');
      }
      final course = courses.single;
      if (cachedCourseSigns) {
        return _signListResult(snapshot, ctx.now, course: course, extra: {
          'course': _courseJson(course),
          'section': section,
          'refreshStatus': 'not_requested',
        }, meta: {
          'source': 'cache',
          'scope': 'single-course',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
          'throttled': snapshot.throttled,
        });
      }
      if (snapshotDetail && section != 'overview') {
        final overview = chaoxingCourseOverview(snapshot, course);
        final showWorks = section == 'works';
        final summary = showWorks ? overview.workSummary : overview.noticeSummary;
        final empty = showWorks ? overview.workEmptyMessage : overview.noticeEmptyMessage;
        return CliCommandResult({
          'course': _courseJson(course),
          'section': section,
          'summary': summary,
          'emptyMessage': empty,
          if (showWorks) ...{
            'workCount': overview.works.length,
            'openWorkCount': overview.openWorkCount,
            'scanStatus': overview.workScanStatus.name,
            'scanNote': overview.scanNote,
            'works': [for (final work in overview.works) _workJson(work, ctx.now)],
          } else ...{
            'noticeCount': overview.notices.length,
            'noticesAvailable': overview.noticesAvailable,
            'notices': [for (final notice in overview.notices)
              _noticeRowJson(notice, ctx.now, snapshot: snapshot)],
          },
        }, meta: {
          'source': 'cache', 'scope': 'single-course',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        }, human: [
          '${course.displayName} · ${showWorks ? '课程作业' : '通知'}',
          summary,
          ?empty,
          if (showWorks && empty == null) ...[
            overview.workListDescription,
            for (final work in overview.works) _workRowHuman(work, ctx.now, showCourse: false),
          ],
          if (!showWorks)
            for (final notice in overview.notices) _noticeRowHuman(notice, ctx.now),
        ].join('\n'));
      }
      if (section == 'overview') {
        final overview = chaoxingCourseOverview(snapshot, course);
        return CliCommandResult({
          'course': _courseJson(course),
          'section': section,
          'learningTools': [for (final tool in ChaoxingCourseLearningTool.values) {
            'key': tool.name,
            'title': tool.title,
            'description': tool.description,
            'status': tool.canRequest ? 'on_demand' : 'unavailable',
            'section': tool.canRequest ? tool.name : null,
            if (tool.noticeTitle != null) 'noticeTitle': tool.noticeTitle,
            if (tool.notice != null) 'notice': tool.notice,
          }],
          'workCount': overview.works.length,
          'openWorkCount': overview.openWorkCount,
          'workScanStatus': overview.workScanStatus.name,
          'workEmptyMessage': overview.workEmptyMessage,
          'works': [for (final work in overview.works) _workJson(work, ctx.now)],
          'signCount': overview.signs.length,
          'signs': [for (final sign in overview.signs) sign.toJson()],
          'scanNote': overview.scanNote,
          'signCoverage': overview.signCoverage,
          'noticesAvailable': overview.noticesAvailable,
          'noticeSummary': overview.noticeSummary,
          'noticeEmptyMessage': overview.noticeEmptyMessage,
          'notices': [for (final notice in overview.notices)
            _noticeRowJson(notice, ctx.now, snapshot: snapshot)],
        }, meta: {
          'source': 'cache', 'scope': 'single-course',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        });
      }
      ctx.ensureActive();
      final repository = liveRepository ?? await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      switch (section) {
        case 'progress':
          final value = await requestChaoxingData(
            () => repository.courseProgress(course), subject: '课程进度',
          );
          final progressLabel = value.progressLabel;
          final sectionsByKey = _slideSectionsByKey(account, course, value);
          String? entryKey(ChaoxingChapter chapter, ChaoxingChapterSection item) {
            if (!value.canOpenSection(course, item)) return null;
            final key = _sectionEntryKey(account, course, chapter, item);
            return sectionsByKey[key]?.length == 1 ? key : null;
          }
          return CliCommandResult({
            'course': _courseJson(course),
            'section': section,
            'hasData': value.hasData,
            'coverage': value.hasData ? 'returned_chapters' : 'no_chapters',
            'notice': value.coverageNotice,
            'progressLabel': progressLabel,
            'chapterCount': value.chapterCount,
            'donePoints': value.donePoints,
            'totalPoints': value.totalPoints,
            'percent': value.percent,
            'pendingSectionCount': value.pendingSections.length,
            'chapters': [for (final chapter in value.chapters) {
              'index': chapter.index,
              'name': chapter.name,
              'display': chapter.display,
              'donePoints': chapter.donePoints,
              'totalPoints': chapter.totalPoints,
              'percent': chapter.percent,
              'complete': chapter.complete,
              'sections': [for (final item in chapter.sections) {
                'code': item.code,
                'name': item.name,
                'display': item.display,
                'entryKey': entryKey(chapter, item),
                'pendingPoints': item.pendingPoints,
                'complete': item.cleared,
              }],
            }],
          }, meta: {'source': 'live', 'scope': 'single-course'}, human: [
            '${course.displayName} · 任务点进度',
            if (progressLabel != null) '$progressLabel（${value.percent}%）',
            value.coverageNotice,
            for (final chapter in value.chapters) ...[
              chapter.display,
              for (final item in chapter.sections) ...[
                '  ${item.display}${item.cleared ? '' : ' · ${item.pendingPoints} 个待完成'}',
                if (entryKey(chapter, item) case final key?) '    课件 entryKey：$key',
              ],
            ],
          ].join('\n'));
        case 'study':
          final value = await requestChaoxingData(
            () => repository.courseStudy(course), subject: '课程学习统计',
          );
          final header = showStudyHeader && value.headerText.isNotEmpty
              ? value.headerText : null;
          final emptyMessage = value.hasData
              ? null : ChaoxingCourseStudy.emptyMessage;
          return CliCommandResult({
            'course': _courseJson(course),
            'section': section,
            'hasData': value.hasData,
            'emptyMessage': emptyMessage,
            'reminder': value.remindText,
            if (showStudyHeader) 'headerText': header,
            'requests': value.requests,
            'unavailableCards': [for (final card in value.unavailableCards) {
              'id': card.id,
              'title': card.title,
            }],
            'cards': [for (final card in value.cards) {
              'title': card.title,
              'detailText': card.detailText,
              'rankText': card.rankText,
              'chartLabel': card.chartLabel,
              'chartValue': card.chartValue,
              'metrics': [for (final metric in card.metrics) {
                'value': metric.value,
                'unit': metric.unit,
                'label': metric.label,
                'raw': metric.raw,
                'display': metric.display,
              }],
              'series': card.series,
              'seriesLabels': card.seriesLabels,
              'dailyActivity': [for (var i = 0; i < card.series.length; i++) {
                'label': card.seriesDisplayLabel(i),
                'count': card.series[i],
              }],
            }],
          }, meta: {'source': 'live', 'scope': 'single-course'}, human: [
            '${course.displayName} · 学习记录',
            ?emptyMessage,
            ?header,
            if (value.remindText.isNotEmpty) '智能提醒：${value.remindText}',
            for (final card in value.cards) ...[
              card.title,
              if (card.detailText.isNotEmpty) '  ${card.detailText}',
              if (card.chartValue.isNotEmpty)
                card.chartLabel.isEmpty ? '  ${card.chartValue}'
                    : '  ${card.chartLabel}：${card.chartValue}',
              for (final metric in card.metrics)
                '  ${metric.label}${metric.raw ? '（原始）' : ''}：${metric.display}',
              for (var i = 0; i < card.series.length; i++)
                '  ${card.seriesDisplayLabel(i)}：${card.series[i]} 次',
              if (card.rankText.isNotEmpty) '  ${card.rankText}',
            ],
            if (value.unavailableCards.isNotEmpty)
              '${ChaoxingCourseStudy.unavailableTitle}：'
              '${value.unavailableCards.map((card) => card.title).join('、')}',
            if (value.hasData) ChaoxingCourseStudy.coverageNote,
          ].join('\n'));
        case 'materials':
          return _courseMaterials(ctx, account, repository, course, args.sublist(2),
            liveCourse: liveCourse,
            export: output == null ? null : (output: output, name: fileName!));
        case 'signs':
          final updated = await repository.refreshSignsFull(snapshot, course: course);
          final status = updated.throttled ? 'throttled'
              : updated.failedSignCourseKeys.contains(course.key) ? 'failed' : 'ok';
          return _signListResult(updated, ctx.now, course: course, extra: {
            'course': _courseJson(course),
            'section': section,
            'refreshStatus': status,
          }, meta: {
            'source': status == 'ok' ? 'live' : 'cache',
            'scope': 'single-course',
            'throttled': updated.throttled,
          });
      }
    }
    return CliCommandResult(_snapshotJson(snapshot, ctx.now), meta: {
      'source': 'cache',
      'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
    });
  }

  CliCommandResult _signListResult(
    ChaoxingSnapshot snapshot,
    DateTime now, {
    ChaoxingCourse? course,
    String query = '',
    ChaoxingSignFilter filter = ChaoxingSignFilter.all,
    Map<String, Object?> extra = const {},
    required Map<String, Object?> meta,
  }) {
    final result = chaoxingSignList(snapshot, course: course, query: query,
      filter: filter, now: now);
    final warning = result.coverageWarning;
    Map<String, Object?> signItem(ChaoxingSign sign) => {
      ...sign.toJson(),
      'key': sign.key,
      'ongoing': sign.isOpenAt(now),
      'statusText': chaoxingSignStatusText(sign),
    };
    String signLine(ChaoxingSign sign, {bool showCourse = false}) => [
      sign.typeName.isEmpty ? '签到' : sign.typeName,
      chaoxingSignStatusText(sign),
      if (showCourse) sign.courseName,
      chaoxingSignTimeText(sign.startAt, sign.endAt),
      '[${sign.key}]',
      if (sign.classId.isNotEmpty) '班级 ${sign.classId}',
    ].where((text) => text.trim().isNotEmpty).join(' · ');
    return CliCommandResult({
      ...extra,
      'courseKey': course?.key,
      'filter': filter.name,
      'filterOptions': [for (final option in ChaoxingSignFilter.values) {
        'value': option.name,
        'label': option.label,
      }],
      'query': query,
      'summary': result.summary,
      'asOf': now.toIso8601String(),
      'totalCount': result.totalCount,
      'matchedCount': result.signs.length,
      'unknownCount': result.unknownCount,
      'failedSignCourseKeys': result.failedKeys,
      'pendingCourseKeys': result.pendingKeys,
      'skippedCourseKeys': result.skippedKeys,
      'emptyReason': result.empty?.reason,
      'emptyText': result.empty?.text,
      'coverageWarning': warning == null ? null : {
        'reason': warning.reason,
        'title': warning.title,
        'message': warning.message,
      },
      'signs': result.signs.map(signItem).toList(),
      'ongoingSigns': result.ongoingSigns.map(signItem).toList(),
      'historyGroups': [for (final group in result.historyGroups) {
        'courseTitle': group.courseTitle,
        'summary': group.summary,
        'signs': group.signs.map(signItem).toList(),
      }],
    }, meta: meta, human: [
      result.summary,
      if (warning != null) '${warning.title}：${warning.message}',
      ?result.empty?.text,
      if (result.ongoingSigns.isNotEmpty) ...[
        chaoxingOngoingSignsTitle,
        for (final sign in result.ongoingSigns) signLine(sign, showCourse: course == null),
      ],
      for (final group in result.historyGroups) ...[
        '${group.courseTitle} · ${group.summary}',
        for (final sign in group.signs) signLine(sign),
      ],
    ].join('\n'));
  }

  CliCommandResult _signDetailResult(
    ChaoxingSign sign,
    DateTime now, {
    required String refreshStatus,
    required String source,
  }) {
    final detail = chaoxingSignDetailDisplay(sign, now);
    return CliCommandResult({
      'sign': {
        ...sign.toJson(),
        'key': sign.key,
        'ongoing': detail.ongoing,
        'display': {
          'statusText': detail.statusText,
          'methodText': detail.methodText,
          'courseName': detail.courseName,
          'startAtText': detail.startAtText,
          'endAtText': detail.endAtText,
          'signedAtText': detail.signedAtText,
          'durationText': detail.durationText,
          'openText': detail.openText,
          'attendCountText': detail.attendCountText,
        },
      },
      'refreshStatus': refreshStatus,
    }, human: [
      for (final (label, value) in detail.rows) '$label：$value',
      if (refreshStatus == 'failed') '查询失败，显示缓存记录。',
      if (refreshStatus == 'unconfirmed') '这次查询未能确认个人状态。',
    ].join('\n'), meta: {'source': source, 'scope': 'single-sign'});
  }

  Future<String> _savedAccount(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  Future<CliCommandResult> _refreshSignsPreview(CliRunContext ctx) async {
    final options = ctx.options;
    const flags = {'account', 'data-dir', 'assets-dir', 'timeout', 'json',
      'human', 'verbose', 'cached', 'no-refresh', 'all'};
    if (options.rest.length != 1 ||
        options.flags.keys.any((key) => !flags.contains(key)) ||
        (options.has('all') && !const {'true', 'false'}.contains(options.flags['all']))) {
      throw CliUsageException(usage);
    }
    final account = await _savedAccount(ctx);
    final snapshot = await (await ctx.kernel.chaoxingStore(account)).load();
    if (snapshot == null) _missingSnapshot();
    final scope = ChaoxingSignRefreshScope.fromAllCourses(options.boolOf('all'));
    final term = AppKernel.chaoxingCurrentTermCode(ctx.now);
    final targets = scope.targets(snapshot.courses, currentTermCode: term);
    return CliCommandResult({
      'scope': scope.code,
      'currentTermCode': term,
      'targetCount': targets.length,
      'targetCourseKeys': [for (final course in targets) course.key],
      'confirmation': {
        'title': scope.title,
        'message': scope.message,
        'cancelLabel': scope.cancelLabel,
        'confirmLabel': scope.confirmLabel,
      },
    }, meta: {'account': account, 'source': 'cache'}, human: [
      scope.title,
      scope.message,
      '按本机快照预计更新 ${targets.length} 门课，本次未联网或更新。',
    ].join('\n'));
  }

  Never _missingSnapshot() => throw CliException(
    CliErrorCode.cacheMiss, '没有当前账号的学习通快照。',
    hint: '请先在 GUI 学习通页面刷新数据。',
  );

  Map<String, Object?> _coursePreviewJson(ChaoxingCourse course,
      List<ChaoxingWork> works, ChaoxingWorkScanStatus scan, DateTime now) {
    return {
      ..._courseJson(course),
      'workScanStatus': scan.name,
      'workScanNote': scan.note,
      'workPreviewText': scan.previewText(works),
      'works': [for (final item in works) _workJson(item, now)],
    };
  }

  Future<CliCommandResult> _today(CliRunContext ctx) async {
    const flags = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException(usage);
    }
    final store = await ctx.kernel.chaoxingStore(await _savedAccount(ctx));
    final snapshot = await store.load();
    if (snapshot == null) _missingSnapshot();
    final today = chaoxingToday(snapshot, ctx.now);
    List<String> destination(ChaoxingTodayDestination target) => switch (target) {
      ChaoxingTodayDestination.todoWorks => const ['chaoxing', 'works', '--filter', 'todo', '--cached'],
      ChaoxingTodayDestination.unreadNotices => const ['chaoxing', 'notices', '--filter', 'unread', '--cached'],
      ChaoxingTodayDestination.courses => const ['chaoxing', 'courses', '--cached'],
    };
    const ongoing = ['chaoxing', 'signs', '--filter', 'ongoing', '--cached'];
    final shortcuts = [
      for (final metric in ChaoxingTodayMetric.values) {
        'id': metric.name,
        'label': metric.label,
        'count': metric.count(today),
        'destination': metric.destination.name,
        'argv': destination(metric.destination),
        'requiresSameAccount': true,
        if (metric == ChaoxingTodayMetric.ongoing) 'filteredArgv': ongoing,
      },
    ];
    final coverage = today.workScanCoverage;
    final warning = today.coverageWarning;
    final openSigns = [for (final sign in today.openSigns)
      (item: sign, argv: _todaySignArgv(snapshot, sign))];
    final openWorks = [for (final work in today.openWorks)
      (item: work, argv: _workDetailArgv(snapshot, work))];
    final finishedWorks = [for (final work in today.finishedWorks)
      (item: work, argv: _workDetailArgv(snapshot, work))];
    final unreadNotices = [for (final notice in today.unreadNotices)
      (item: notice, argv: _cachedNoticeDetailArgv(snapshot, notice))];
    final noticeWorkHints = [for (final notice in today.noticeWorkHints)
      (item: notice, argv: _cachedNoticeDetailArgv(snapshot, notice))];
    final safeShellToken = RegExp(r'^[A-Za-z0-9_./=-]+$');
    String? detailLine(List<String>? argv) {
      if (argv == null) return null;
      final label = argv[1] == 'work' ? '详情（联网）' : '详情（缓存）';
      return argv.every((token) => safeShellToken.stringMatch(token) == token)
          ? '    $label → sjxufe ${argv.join(' ')}'
          : '    $label → 使用 JSON 的 detailArgv';
    }
    return CliCommandResult({
      'asOf': ctx.now.toIso8601String(),
      'immediateCount': today.openSignCount + today.todoCount,
      'shortcuts': shortcuts,
      'openSignCount': today.openSignCount,
      'signCount': today.signCount,
      'absentSignCount': today.absentSignCount,
      'todoCount': today.todoCount,
      'finishedWorkCount': today.finishedWorkCount,
      'courseCount': today.courseCount,
      'workScanCoverage': {
        'currentTermScopeCount': coverage.currentTermScopeCount,
        'pendingCount': coverage.pendingCount,
        'failedCount': coverage.failedCount,
        'skippedCount': coverage.skippedCount,
        'summary': coverage.summary,
        'description': coverage.description,
      },
      'coverageWarning': warning == null ? null : {
        'reasons': [for (final reason in warning.reasons) reason.code],
        'message': warning.message,
      },
      'noticesAvailable': today.noticesAvailable,
      'unreadNoticeCount': today.noticesAvailable ? today.cachedUnreadNoticeCount : null,
      'cachedUnreadNoticeCount': today.cachedUnreadNoticeCount,
      'openSigns': [for (final row in openSigns) {
        ...row.item.toJson(), 'key': row.item.key, 'detailArgv': ?row.argv,
      }],
      'openWorks': [for (final row in openWorks) {
        ..._workJson(row.item, ctx.now), 'detailArgv': ?row.argv,
      }],
      'finishedWorks': [for (final row in finishedWorks) {
        ..._workJson(row.item, ctx.now), 'detailArgv': ?row.argv,
      }],
      'unreadNotices': [for (final row in unreadNotices) {
        ..._noticeRowJson(row.item, ctx.now), 'detailArgv': ?row.argv,
      }],
      'noticeWorkHints': [for (final row in noticeWorkHints) {
        ..._noticeRowJson(row.item, ctx.now), 'detailArgv': ?row.argv,
      }],
      'failedCourseKeys': snapshot.failedCourseKeys,
      'failedSignCourseKeys': snapshot.failedSignCourseKeys,
      'pendingCourseKeys': snapshot.pendingCourseKeys,
      'skippedCourseKeys': snapshot.skippedCourseKeys,
      'throttled': snapshot.throttled,
    }, meta: {
      'source': 'cache',
      'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
    }, human: [
      '学习通 · 今天（本地快照：${chaoxingMomentText(snapshot.fetchedAt)}）',
      ?warning?.message,
      '现在要处理：${today.openSignCount + today.todoCount} 项（快照内）',
      if (today.openSigns.isNotEmpty) '正在进行的签到（共 ${today.openSignCount} 场）：',
      for (final (item: sign, :argv) in openSigns) ...[
        '  ${[
          sign.courseName, sign.typeName, chaoxingSignStatusText(sign),
          chaoxingSignTimeText(sign.startAt, sign.endAt), sign.key,
          if (sign.classId.isNotEmpty) '班级 ${sign.classId}',
        ].where((part) => part.isNotEmpty).join(' · ')}',
        ?detailLine(argv),
      ],
      '签到记录：共 ${today.signCount} 条 · 已确认未签 ${today.absentSignCount}',
      if (today.openWorks.isNotEmpty) '待做作业（共 ${today.todoCount} 项，按截止时间排列）：',
      for (final (item: work, :argv) in openWorks) ...[
        '  ${_workRowHuman(work, ctx.now)}',
        ?detailLine(argv),
      ],
      if (today.noticeWorkHints.isNotEmpty) ...[
        '通知里的作业提醒（尚未匹配到本地作业）：',
        for (final (item: notice, :argv) in noticeWorkHints) ...[
          '  ${_noticeRowHuman(notice, ctx.now)}',
          ?detailLine(argv),
        ],
      ],
      if (today.unreadNotices.isNotEmpty) ...[
        '${today.noticesAvailable ? '未读通知' : '上次缓存的未读通知'}：${today.cachedUnreadNoticeCount} 条',
        for (final (item: notice, :argv) in unreadNotices) ...[
          '  ${_noticeRowHuman(notice, ctx.now)}',
          ?detailLine(argv),
        ],
      ],
      if (today.finishedWorks.isNotEmpty) ...[
        '最近完成（共 ${today.finishedWorkCount} 条）：',
        for (final (item: work, :argv) in finishedWorks) ...[
          '  ${_workRowHuman(work, ctx.now)}',
          ?detailLine(argv),
        ],
      ],
      '扫描范围与数据完整性：${coverage.summary}',
      coverage.description,
      '快捷入口（沿用同一账号和数据目录）：',
      for (final metric in ChaoxingTodayMetric.values)
        '  ${metric.label} ${metric.count(today) ?? '—'} → ${destination(metric.destination).join(' ')}',
      '  仅看进行中签到 → ${ongoing.join(' ')}',
    ].join('\n'));
  }

  List<String>? _todaySignArgv(ChaoxingSnapshot snapshot, ChaoxingSign sign) {
    if (sign.courseId.isEmpty || sign.activeId.isEmpty) return null;
    final classId = sign.classId;
    final canSelectClass = classId.isNotEmpty && classId == classId.trim() && classId != 'true';
    final matches = snapshot.signs.where((item) => item.key == sign.key &&
        (!canSelectClass || item.classId == classId));
    if (matches.singleOrNull == null) return null;
    return ['chaoxing', 'sign', '--cached',
      if (canSelectClass) '--class-id=$classId',
      if (sign.key.startsWith('-')) '--', sign.key,
    ];
  }

  List<String>? _cachedNoticeDetailArgv(ChaoxingSnapshot snapshot, ChaoxingNotice notice) {
    if (notice.id.trim().isEmpty ||
        snapshot.notices.where((item) => item.id == notice.id).singleOrNull == null) {
      return null;
    }
    return ['chaoxing', 'notice', '--cached', if (notice.id.startsWith('-')) '--', notice.id];
  }

  Map<String, Object?> _snapshotJson(ChaoxingSnapshot snapshot, DateTime now) => {
      'courses': [for (final c in snapshot.courses) _courseJson(c)],
      'works': [for (final w in snapshot.works) _workJson(w, now)],
      'signs': [for (final sign in snapshot.signs) sign.toJson()],
      'notices': [for (final notice in snapshot.notices) _noticeJson(notice)],
      'todoCount': snapshot.todoCount,
      'unreadNoticeCount': snapshot.unreadNoticeCount,
      'failedCourseKeys': snapshot.failedCourseKeys,
      'failedSignCourseKeys': snapshot.failedSignCourseKeys,
      'pendingCourseKeys': snapshot.pendingCourseKeys,
      'skippedCourseKeys': snapshot.skippedCourseKeys,
      'noticesAvailable': snapshot.noticesAvailable,
      'throttled': snapshot.throttled,
    };

  Future<Map<String, Object?>> _noticePushPreview(
    CliRunContext ctx,
    String account,
    List<ChaoxingNotice> notices,
  ) async {
    final stored = await ctx.kernel.desktopNoticePushStateStore().read();
    final state = chaoxingNoticePushStateForAccount(stored, account);
    final plan = chaoxingNoticePushPlan(notices: notices, state: state);
    final now = ctx.now;
    final messages = [
      for (final notice in plan.fresh) chaoxingNoticePushText(notice, now: now),
      if (plan.overflow > 0) chaoxingNoticePushOverflowText(plan.overflow),
    ];
    return {
      'firstRun': !state.seeded,
      'newCount': plan.newCount,
      'overflowCount': plan.overflow,
      'messages': [
        for (final message in messages)
          {'title': message.title, 'body': message.body},
      ],
    };
  }

  Future<Map<String, Object?>> _recordNoticeCheck(
    CliRunContext ctx,
    String account,
    List<ChaoxingNotice>? notices,
  ) async {
    final store = ctx.kernel.desktopNoticePushStateStore();
    final state = chaoxingNoticePushStateForAccount(await store.read(), account);
    final plan = notices == null ? null : chaoxingNoticePushPlan(notices: notices, state: state);
    final text = chaoxingDesktopNoticeCheckText(plan: plan, firstRun: !state.seeded);
    final checkedAt = ctx.now.toLocal();
    await store.recordCheck(account, checkedAt: checkedAt, newCount: plan?.newCount,
      text: text, beforeWrite: ctx.ensureActive);
    return {
      'recorded': true,
      'checkedAt': checkedAt.toIso8601String(),
      'newCount': plan?.newCount,
      'delivery': 'not_attempted',
      'text': text,
    };
  }

  Map<String, Object?> _noticeJson(ChaoxingNotice notice, {
    ChaoxingSnapshot? snapshot,
  }) => {
    'id': notice.id,
    'title': notice.title,
    'content': notice.content,
    'sender': notice.sender,
    'sentAt': notice.sentAt?.toIso8601String(),
    'read': notice.read,
    'top': notice.top,
    'courseId': notice.courseId,
    'attachmentCount': notice.attachments.length,
    if (snapshot != null) 'detailArgv': ?_cachedNoticeDetailArgv(snapshot, notice),
  };

  Map<String, Object?> _noticeRowJson(ChaoxingNotice notice, DateTime now, {
    ChaoxingSnapshot? snapshot,
    int snippetLength = chaoxingCompactNoticeSnippetLength,
  }) {
    final display = chaoxingNoticeRowDisplay(notice, now, snippetLength: snippetLength);
    return {
      ..._noticeJson(notice, snapshot: snapshot),
      'rowDisplay': {
        'title': display.title,
        'sender': display.sender,
        'sentAtText': display.sentAtText,
        'tags': [for (final tag in display.tags) tag.label],
        'snippet': display.snippet,
      },
    };
  }

  String _noticeRowHuman(ChaoxingNotice notice, DateTime now, {
    int snippetLength = chaoxingCompactNoticeSnippetLength,
  }) {
    final display = chaoxingNoticeRowDisplay(notice, now, snippetLength: snippetLength);
    return [
      [display.title, for (final tag in display.tags) tag.label,
        if (notice.id.isNotEmpty) '[${notice.id}]'].join(' · '),
      '${display.sender} · ${display.sentAtText}',
      if (display.snippet.isNotEmpty) display.snippet,
    ].join('\n');
  }

  Future<CliCommandResult> _noticeDetail(
    CliRunContext ctx, String account, ChaoxingSnapshot snapshot, String id, {
    _AttachmentRead? attachmentRead,
    bool readImage = false,
  }) async {
    final notices = snapshot.notices.where((item) => item.id == id).toList();
    if (notices.isEmpty) {
      throw CliException(CliErrorCode.cacheMiss, '快照中找不到这条通知。',
        hint: '先运行 sjxufe chaoxing，从 notices 列表取得通知 ID。');
    }
    if (notices.length != 1) {
      throw CliException(CliErrorCode.unavailable, '快照中通知 ID 不唯一。');
    }
    return _renderNotice(ctx, account, notices.single, snapshot,
      attachmentRead: attachmentRead, readImage: readImage);
  }

  // Work detail rechecks these identities against the same account's snapshot.
  // The request itself is online and must be invoked separately from the notice.
  List<String>? _workDetailArgv(ChaoxingSnapshot snapshot, ChaoxingWork? work) {
    if (work == null || !RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_-]*/[A-Za-z0-9_-]+$').hasMatch(work.key)) {
      return null;
    }
    final course = snapshot.courses.where((c) => c.courseId == work.courseId).singleOrNull;
    if (course == null || course.classId.trim().isEmpty ||
        snapshot.works.where((w) => w.key == work.key).singleOrNull == null) {
      return null;
    }
    return ['chaoxing', 'work', work.key];
  }

  Future<CliCommandResult> _renderNotice(
    CliRunContext ctx, String account, ChaoxingNotice notice, ChaoxingSnapshot context, {
    _AttachmentRead? attachmentRead,
    bool readImage = false,
    ChaoxingRepository? liveRepository,
  }) async {
    final blocks = chaoxingNoticeBlocks(notice.rtfContent);
    String? imageKeyOf(ChaoxingNoticeImage image) {
      final uri = ChaoxingRepository.noticeImageUri(image);
      return uri == null ? null : _entryKey('notice-image', [account, notice.id, uri.toString()]);
    }
    String? keyOf(ChaoxingNoticeAttachment item) => item.isCloudFile ? _entryKey(
      'notice', [account, notice.id, item.cloudObjectId, item.cloudResid, item.title],
    ) : null;
    final attachments = notice.attachments.map((item) {
      final work = chaoxingNoticeAttachmentWork(context, item, notice);
      final display = chaoxingNoticeAttachmentDisplay(item, hasRelatedWork: work != null);
      return (item: item, key: keyOf(item), work: work, display: display);
    }).toList();
    if (attachmentRead != null) {
      if (readImage) {
        final images = {
          for (final image in blocks.whereType<ChaoxingNoticeImage>())
            ?imageKeyOf(image): image,
        };
        final image = images[attachmentRead.name];
        if (image == null) {
          throw CliException(CliErrorCode.unavailable, '该通知图片不存在或不可安全下载。');
        }
        ctx.ensureActive();
        final repository = liveRepository ?? await ctx.kernel.chaoxingRepository(account: account);
        ctx.ensureActive();
        final file = await requestChaoxingData(
          () => repository.downloadNoticeImage(notice, image),
          subject: '通知图片');
        ctx.ensureActive();
        return _finishAttachmentRead(attachmentRead, file.fileName, file, scope: 'notice-image');
      }
      final matches = attachments.where((entry) =>
          _matchesEntry(attachmentRead.name, entry.item.title, entry.key, 'notice')).toList();
      if (matches.length != 1 ||
          matches.single.display.action != ChaoxingNoticeAttachmentAction.previewOrDownload) {
        throw CliException(CliErrorCode.unavailable, '该附件不存在、无法唯一确认，或平台未开放下载。',
          hint: '重名时请从该通知的 attachments 中复制目标条目的 entryKey。');
      }
      final attachment = matches.single.item;
      ctx.ensureActive();
      final repository = liveRepository ?? await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final file = await requestChaoxingData(() => repository.downloadNoticeAttachment(notice, attachment),
        subject: '通知附件');
      ctx.ensureActive();
      return _finishAttachmentRead(attachmentRead, attachment.title, file, scope: 'notice-attachment');
    }
    final showSensitive = ctx.options.boolOf('show-sensitive');
    final courseName = chaoxingCourseNameOf(context, notice.courseId);
    final sender = chaoxingNoticeSenderText(notice);
    final recipients = chaoxingNoticeRecipientText(notice, includeRecipients: showSensitive);
    final display = chaoxingNoticeDisplay(notice);
    final tags = [for (final tag in display.tags) tag.label];
    final paragraphs = blocks.isEmpty ? chaoxingNoticeParagraphs(notice.content) : const <String>[];
    final bodyEmpty = blocks.isEmpty && paragraphs.isEmpty;
    final relatedWorks = attachments.isEmpty ? chaoxingNoticeRelatedWorks(context, notice) : const <ChaoxingWork>[];
    final body = blocks.isEmpty
        ? [for (final text in paragraphs) {'type': 'text', 'text': text}]
        : [for (final block in blocks) switch (block) {
          ChaoxingNoticeText(:final text) => {'type': 'text', 'text': text},
          ChaoxingNoticeImage() => {'type': 'image', 'entryKey': ?imageKeyOf(block)},
          ChaoxingNoticeEmbed() => {'type': 'embed'},
        }];
    final human = [
      [display.title, ...tags].join(' · '),
      '发件人：$sender',
      '时间：${display.sentAtText}',
      if (courseName.isNotEmpty) '所属课程：$courseName',
      if (recipients.isNotEmpty) '收件范围：$recipients',
      '', '正文',
      if (bodyEmpty) chaoxingNoticeBodyEmptyMessage,
      for (final block in body) switch (block) {
        {'text': final String text} => text,
        {'entryKey': final String key} => '（图片：$key）',
        {'type': 'embed'} => chaoxingNoticeEmbedMessage,
        _ => '（图片不可通过 CLI 导出）',
      },
      if (display.attachmentHeading case final heading?) ...[
        '', heading,
        for (final entry in attachments) ...[
          '${entry.display.title} · ${entry.display.subtitle}',
          if (_workDetailArgv(context, entry.work) case final argv?)
            '  查看作业（联网）：sjxufe ${argv.join(' ')}',
        ],
      ],
      if (relatedWorks.isNotEmpty) ...[
        '', chaoxingNoticeRelatedWorksHeading,
        for (final work in relatedWorks) ...[
          _workRowHuman(work, ctx.now, showCourse: false),
          if (_workDetailArgv(context, work) case final argv?)
            '  查看作业（联网）：sjxufe ${argv.join(' ')}',
        ],
      ],
      '', chaoxingNoticeReadingNote,
    ].join('\n').replaceAll(RegExp(r'[\x00-\x08\x0b-\x1f\x7f-\x9f]'), '');
    return CliCommandResult({
      ..._noticeJson(notice),
      'senderDisplay': sender,
      'courseName': courseName.isEmpty ? null : courseName,
      'recipientText': recipients,
      'display': {
        'title': display.title,
        'tags': tags,
        'sentAtText': display.sentAtText,
        'attachmentHeading': ?display.attachmentHeading,
        if (bodyEmpty) 'bodyEmptyMessage': chaoxingNoticeBodyEmptyMessage,
        if (blocks.any((block) => block is ChaoxingNoticeEmbed))
          'embedMessage': chaoxingNoticeEmbedMessage,
        if (relatedWorks.isNotEmpty) 'relatedWorksHeading': chaoxingNoticeRelatedWorksHeading,
        'readingNote': chaoxingNoticeReadingNote,
      },
      'body': body,
      'receiverCount': notice.receiverCount,
      'readCount': notice.readCount,
      if (showSensitive) ...{
        'recipientNames': notice.recipientNames,
        'recipientClasses': notice.recipientClasses,
      },
      'attachments': [for (final entry in attachments) {
        'title': entry.item.title,
        'entryKey': ?entry.key,
        'kind': entry.item.kind,
        'summary': entry.item.summary,
        'size': entry.item.cloudSize,
        'downloadAllowed': entry.display.action == ChaoxingNoticeAttachmentAction.previewOrDownload,
        'senderForbidsDownload': entry.item.cloudDownloadForbidden,
        if (entry.work != null) 'workKey': entry.work!.key,
        'workArgv': ?_workDetailArgv(context, entry.work),
        'display': {
          'title': entry.display.title, 'subtitle': entry.display.subtitle,
          'action': entry.display.action.name,
        },
      }],
      if (attachments.isEmpty) 'relatedWorkKeys': [for (final work in relatedWorks) work.key],
      if (attachments.isEmpty) 'relatedWorks': [
        for (final work in relatedWorks) {
          ..._workJson(work, ctx.now),
          'workArgv': ?_workDetailArgv(context, work),
        },
      ],
    }, human: human, meta: liveRepository == null
        ? {'source': 'cache', 'scope': 'single-notice', 'fetchedAt': context.fetchedAt?.toIso8601String()}
        : const {'source': 'live', 'scope': 'learning-space-notice'});
  }

  Future<CliCommandResult> _courseMaterials(
    CliRunContext ctx, String account, ChaoxingRepository repository, ChaoxingCourse course,
    List<String> folderPath, {required bool liveCourse, ({File output, String name})? export,
  }) async {
    Future<T> request<T>(Future<T> Function() read) =>
        requestChaoxingData(read, subject: '课程资料');
    final pathIds = <String>[];
    final folderTrail = <({String name, String entryKey})>[];
    List<String> folderArgv(Iterable<String> keys) => [
      'chaoxing', 'detail', '--section', 'materials',
      if (liveCourse) '--live',
      if (course.key.startsWith('-')) '--', course.key, ...keys,
    ];
    String? keyOf(ChaoxingMaterialRow row) => row.dataId.isEmpty ? null : _entryKey(
      'material', [account, course.key, ...pathIds, row.type, row.dataId, row.name],
    );
    var current = await request(() => repository.courseMaterial(course));
    for (final selector in folderPath) {
      final parent = current;
      final folder = _selectMaterial(parent, selector, keyOf, folder: true);
      final folderKey = keyOf(folder);
      if (!folder.canOpenFolder || folderKey == null) {
        throw CliException(CliErrorCode.unavailable, '无法打开资料夹。');
      }
      ctx.ensureActive();
      current = await request(() => repository.courseMaterial(
        course, current: parent, folder: folder,
      ));
      pathIds.add(folder.dataId);
      folderTrail.add((name: folder.name, entryKey: folderKey));
    }
    if (export != null) {
      final row = _selectMaterial(current, export.name, keyOf, folder: false);
      if (!row.canDownload) {
        throw CliException(CliErrorCode.unavailable, '平台未开放该资料下载。');
      }
      ctx.ensureActive();
      final file = await request(() => repository.downloadCourseMaterial(
        course, material: current, row: row,
      ));
      ctx.ensureActive();
      return _saveAttachment(export.output, row.name, file, scope: 'course-material');
    }
    final folderKeys = [for (final folder in folderTrail) folder.entryKey];
    final keyCounts = <String, int>{};
    for (final row in current.rows) {
      if (keyOf(row) case final key?) {
        keyCounts.update(key, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    String? uniqueKeyOf(ChaoxingMaterialRow row) {
      final key = keyOf(row);
      return keyCounts[key] == 1 ? key : null;
    }
    return CliCommandResult({
      'course': _courseJson(course),
      'section': 'materials',
      'folderName': current.folderName,
      'folderPath': [for (final folder in folderTrail) folder.name],
      'folderTrail': [for (final folder in folderTrail)
        {'name': folder.name, 'entryKey': folder.entryKey}],
      if (folderKeys.isNotEmpty) 'parentArgv': folderArgv(folderKeys.take(folderKeys.length - 1)),
      'displayTitle': current.displayTitle,
      'accessNotice': ChaoxingCourseMaterial.accessNotice,
      'count': current.count,
      'documentCount': current.documentCount,
      'mediaCount': current.mediaCount,
      if (current.emptyMessage case final message?) 'emptyState': {'message': message},
      // Deliberately omit station IDs, signed URLs/tokens and enc values.
      'rows': [for (final (row, key) in current.rows.map((row) => (row, uniqueKeyOf(row)))) {
        'name': row.name,
        'entryKey': ?key,
        if (row.canOpenFolder && key != null) 'openArgv': folderArgv([...folderKeys, key]),
        'size': row.size,
        'creator': row.creator,
        'time': row.time,
        'type': row.type,
        'folder': row.isFolder,
        'openAllowed': row.canOpenFolder,
        'downloadAllowed': row.canDownload,
        'displaySubtitle': row.displaySubtitle,
      }],
    }, meta: {'source': 'live', 'scope': 'single-course'}, human: [
      current.displayTitle,
      if (folderKeys.isNotEmpty) '上一级资料夹：使用 JSON 的 parentArgv。',
      if (current.emptyMessage case final message?) message,
      for (final row in current.rows)
        [
          row.name,
          if (row.displaySubtitle.isNotEmpty) row.displaySubtitle,
          if (row.canOpenFolder) '可打开资料夹',
          if (row.canDownload) '可下载',
          if (row.canOpenFolder || row.canDownload)
            if (uniqueKeyOf(row) case final key?) 'entryKey $key',
        ].join(' · '),
      ChaoxingCourseMaterial.accessNotice,
    ].join('\n'));
  }

  ChaoxingMaterialRow _selectMaterial(
    ChaoxingCourseMaterial current, String selector,
    String? Function(ChaoxingMaterialRow) keyOf, {required bool folder,
  }) {
    final matches = current.rows.where((row) => row.isFolder == folder &&
        _matchesEntry(selector, row.name, keyOf(row), 'material')).toList();
    final kind = folder ? '资料夹' : '文件';
    if (matches.isEmpty) {
      throw CliException(CliErrorCode.unavailable, '当前目录没有匹配的$kind。');
    }
    if (matches.length != 1) {
      throw CliException(CliErrorCode.unavailable, '当前目录中无法唯一确认该$kind。',
        hint: '重名时请从当前目录的 rows 中复制目标条目的 entryKey。');
    }
    return matches.single;
  }

  // A reference to a visible row, not a platform ID, URL, or authorization.
  // Keep it independent of list order and resolve it against the current data.
  String _entryKey(String kind, List<String> fields) {
    final digest = sha256.convert(utf8.encode(jsonEncode([kind, ...fields])));
    return 'cx-$kind:$digest';
  }

  String _sectionEntryKey(String account, ChaoxingCourse course,
      ChaoxingChapter chapter, ChaoxingChapterSection section) => _entryKey(
    'chaoxing-section', [account, course.key, chapter.index, chapter.name,
      section.code, section.name, section.knowledgeId],
  );

  Map<String, List<ChaoxingChapterSection>> _slideSectionsByKey(
    String account, ChaoxingCourse course, ChaoxingCourseProgress progress,
  ) {
    final sections = <String, List<ChaoxingChapterSection>>{};
    for (final chapter in progress.chapters) {
      for (final section in chapter.sections) {
        if (!progress.canOpenSection(course, section)) continue;
        final key = _sectionEntryKey(account, course, chapter, section);
        (sections[key] ??= []).add(section);
      }
    }
    return sections;
  }

  ChaoxingCourse _selectCourse(ChaoxingSnapshot snapshot, String key) {
    final courses = snapshot.courses.where((course) => course.key == key).toList();
    if (courses.isEmpty) {
      throw CliException(CliErrorCode.cacheMiss, '快照中找不到课程键：$key',
        hint: '先运行 sjxufe chaoxing 查看可用课程键。');
    }
    if (courses.length != 1) {
      throw CliException(CliErrorCode.unavailable, '快照中课程键不唯一。');
    }
    return courses.single;
  }

  bool _matchesEntry(String selector, String name, String? key, String kind) {
    final prefix = 'cx-$kind:';
    final looksLikeKey = selector.startsWith(prefix) &&
        RegExp(r'^[a-f0-9]{64}$').hasMatch(selector.substring(prefix.length));
    return looksLikeKey ? selector == key : selector == name;
  }

  Future<CliCommandResult> _workPaper(
    CliRunContext ctx, String account, ChaoxingSnapshot snapshot, String key, {
    _AttachmentRead? attachmentRead,
    ({Map<String, String> values, bool draft, bool preview})? submission,
  }) async {
    final works = snapshot.works.where((work) => work.key == key).toList();
    if (works.isEmpty) {
      throw CliException(CliErrorCode.cacheMiss, '快照中找不到这份作业。',
        hint: '先运行 sjxufe chaoxing，从 works 列表取得作业键。');
    }
    if (works.length != 1) {
      throw CliException(CliErrorCode.unavailable, '快照中作业键不唯一。');
    }
    final work = works.single;
    final courses = snapshot.courses.where((course) => course.courseId == work.courseId).toList();
    if (courses.length != 1) {
      throw CliException(CliErrorCode.unavailable, '无法从快照唯一确认作业所属的教学班。');
    }
    ctx.ensureActive();
    final course = courses.single;
    final repository = await ctx.kernel.chaoxingRepository(account: account);
    return _renderWorkPaper(ctx, account, repository, course, work,
      attachmentRead: attachmentRead, submission: submission);
  }

  Future<CliCommandResult> _renderWorkPaper(
    CliRunContext ctx, String account, ChaoxingRepository repository,
    ChaoxingCourse course, ChaoxingWork work, {
    _AttachmentRead? attachmentRead,
    ({Map<String, String> values, bool draft, bool preview})? submission,
  }) async {
    final key = work.key;
    ctx.ensureActive();
    final paper = await _requestWorkData(() => repository.workPaper(course, work));
    final submissionBlock = paper.submissionBlock(
      courseId: course.courseId, classId: course.classId, workId: work.workId,
    );
    if (submission != null) {
      if (submissionBlock != null) {
        throw CliException(CliErrorCode.unavailable,
          submissionBlock == ChaoxingWorkSubmissionBlock.gateBlocked
              ? paper.gate.blockedMessage
              : '${submissionBlock.message}，未发送写入请求。');
      }
      final answers = _workAnswers(paper, submission.values);
      final action = submission.draft ? 'draft' : 'submit';
      if (submission.preview) {
        final courseName = course.displayName;
        final confirmation = ChaoxingWorkConfirmation(
          draft: submission.draft,
          workTitle: work.title,
          courseName: courseName.isEmpty ? work.courseName.trim() : courseName,
          questionCount: paper.questionCount,
          answeredCount: countChaoxingWorkAnswers(answers.map((answer) => answer.text)),
        );
        return CliCommandResult({
          'workKey': key,
          'action': action,
          'confirmation': {
            'title': confirmation.title,
            'workTitle': confirmation.workLabel,
            'courseName': confirmation.courseName,
            'questionCount': confirmation.questionCount,
            'answeredCount': confirmation.answeredCount,
            'unansweredCount': confirmation.unansweredCount,
            'progressText': confirmation.progressText,
            'consequence': confirmation.consequence,
            'cancelLabel': confirmation.cancelLabel,
            'confirmLabel': confirmation.confirmLabel,
            'irreversible': confirmation.irreversible,
          },
        }, meta: const {'source': 'live', 'scope': 'single-work-preview'});
      }
      final request = buildChaoxingWorkSubmitRequest(
        formFields: paper.formFields, answers: answers, draft: submission.draft,
      );
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown, '作业写入可能已发出，但没有收到明确回执。',
        hint: '请先重新读取这份作业并核对平台状态，再决定是否重试。',
      );
      var sendStarted = false;
      ctx.ensureActive();
      final ChaoxingWorkSubmitResult result;
      try {
        result = await _requestWorkData(() => repository.submitWork(
          request: request, referer: paper.pageUrl,
          beforeSend: () {
            ctx.beginRemoteWrite(uncertain);
            sendStarted = true;
          },
        ));
      } catch (_) {
        if (sendStarted) throw uncertain;
        rethrow;
      }
      if (!result.ok) {
        if (!result.acknowledged) throw uncertain;
        final display = result.display.replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f]'), ' ');
        throw CliException(CliErrorCode.unavailable, display,
          hint: '请在学习通作业页检查当前状态和提交条件。');
      }
      return CliCommandResult({
        'workKey': key,
        'action': action,
        'studentStatus': result.stuStatus,
      }, meta: {'source': 'live', 'scope': 'single-work'});
    }
    final attachments = [for (final file in paper.attachmentFiles)
      if (file.hasUrl && paper.attachments.contains(file.name))
        (file: file, key: _entryKey('work', [account, course.key, key, file.name, file.url])),
    ];
    if (attachmentRead != null) {
      if (!paper.gate.open) {
        throw CliException(CliErrorCode.unavailable, paper.gate.blockedMessage);
      }
      final matches = attachments.where((entry) =>
          _matchesEntry(attachmentRead.name, entry.file.name, entry.key, 'work')).toList();
      if (matches.length != 1) {
        throw CliException(CliErrorCode.unavailable, '题页中没有可唯一确认的可下载附件。',
          hint: '重名时请从该作业的 attachments 中复制目标条目的 entryKey。');
      }
      final attachment = matches.single.file;
      ctx.ensureActive();
      final file = await _requestWorkData(() => repository.downloadWorkAttachment(
        attachment, referer: paper.pageUrl,
      ));
      ctx.ensureActive();
      return _finishAttachmentRead(attachmentRead, attachment.name, file, scope: 'work-attachment');
    }
    final showAnswers = paper.gate.open && !paper.gate.notShowLastAnswer;
    final answered = showAnswers && paper.hasQuestions ? paper.answeredCount : null;
    final questionStatus = !paper.gate.open
        ? 'blocked' : paper.hasQuestions ? 'available' : 'no_parseable_questions';
    return CliCommandResult({
      'course': _courseJson(course),
      'work': _workJson(work, ctx.now),
      'title': paper.gate.open ? paper.title : '',
      'scoreText': paper.gate.open ? paper.scoreText : '',
      'questionStatus': questionStatus,
      if (answered != null) 'answerProgress': {
        'questionCount': paper.questionCount,
        'answeredCount': answered,
        'unansweredCount': paper.questionCount - answered,
      },
      'submission': {
        'canDraft': submissionBlock == null,
        'canSubmit': submissionBlock == null,
        if (submissionBlock != null) 'reason': submissionBlock.code,
      },
      'gate': {
        'open': paper.gate.open,
        'finishStandard': paper.gate.finishStandard,
        'answerVisibility': !paper.gate.open
            ? 'unavailable'
            : paper.gate.notShowLastAnswer
                ? 'hidden_by_platform'
                : 'visible',
        if (!paper.gate.open) 'message': paper.gate.blockedMessage,
      },
      'questions': [if (paper.gate.open) for (final question in paper.questions) {
        'id': question.id,
        'index': question.index,
        'label': question.label,
        'typeName': question.typeName,
        'stems': question.stems,
        'options': question.options,
        if (showAnswers) ...{
          'myAnswer': question.myAnswer,
          'myAnswerPlainText': question.answerPlainText,
          'answered': question.answered,
        },
      }],
      'attachments': [
        for (final name in paper.attachments)
          if (attachments.any((entry) => entry.file.name == name))
            for (final entry in attachments.where((entry) => entry.file.name == name))
              {'name': name, 'hasFile': true, 'entryKey': entry.key}
          else
            {'name': name, 'hasFile': false},
      ],
    }, meta: {'source': 'live', 'scope': 'single-work'}, human: [
      work.title.isEmpty ? '（无标题）' : work.title,
      if (course.displayName.isNotEmpty) course.displayName,
      '作业键：$key',
      '课程键：${course.key}',
      '状态：${chaoxingWorkStatusText(work)}',
      '开始时间：${chaoxingMomentText(work.startAt)}',
      '截止时间：${chaoxingMomentText(work.dueAt)}',
      if (work.status.isOpen)
        '剩余时间：${chaoxingCountdownText(work.dueAt, ctx.now)}',
      if (submissionBlock == null)
        '当前题页可暂存或提交。'
      else if (paper.gate.open)
        '${submissionBlock.message}，暂不可保存或提交。',
      if (paper.gate.open && paper.gate.notShowLastAnswer)
        '平台已隐藏上次作答。',
      if (!paper.gate.open)
        paper.gate.blockedMessage
      else if (paper.hasQuestions) ...[
        '题目（${paper.questionCount}）',
        if (answered != null)
          '已答 $answered / ${paper.questionCount} · 未答 ${paper.questionCount - answered}',
        if (paper.scoreText.isNotEmpty) paper.scoreText,
        for (final question in paper.questions) ...[
          '第 ${question.index} 题'
              '${question.id.isEmpty ? '' : ' · ID ${question.id}'}',
          if (question.typeName.isNotEmpty) question.typeName
          else if (question.label.isNotEmpty) question.label,
          ...question.stems,
          for (final option in question.options) '· $option',
          if (showAnswers && question.answered)
            '我的作答：${question.answerPlainText}',
        ],
      ] else
        '题页未返回可读题目。',
      if (paper.attachments.isNotEmpty) ...[
        '作业附件（${paper.attachments.length}）',
        for (final name in paper.attachments)
          if (attachments.any((entry) => entry.file.name == name))
            for (final entry in attachments.where((entry) => entry.file.name == name))
              '$name · ${entry.key}'
          else
            name,
      ],
    ].join('\n'));
  }

  Future<Map<String, String>> _loadWorkValues(String path) async {
    final Object? json;
    try {
      json = jsonDecode(await File(path).readAsString());
    } on FileSystemException {
      throw CliUsageException('无法读取 --values 指定的文件。');
    } on FormatException {
      throw CliUsageException('--values 必须是 UTF-8 JSON 对象。');
    }
    if (json is! Map<String, dynamic> || json.isEmpty ||
        json.entries.any((entry) => entry.key.trim().isEmpty || entry.value is! String)) {
      throw CliUsageException('--values 必须是题号到字符串答案的 JSON 对象。');
    }
    return {for (final entry in json.entries) entry.key: entry.value as String};
  }

  List<ChaoxingWorkAnswer> _workAnswers(
    ChaoxingWorkPaper paper, Map<String, String> values,
  ) {
    final fields = paper.formFields;
    final ids = paper.questions.map((question) => question.id);
    if (values.length != ids.length || !ids.every(values.containsKey)) {
      throw CliUsageException('答案必须与当前题页的题号完全匹配；留空也须显式填写空字符串。');
    }
    return [
      for (final id in ids) ChaoxingWorkAnswer(
        questionId: id, type: fields['answertype$id']!, text: values[id]!, plainText: true,
      ),
    ];
  }

  Future<void> _checkOutputPath(File output) async {
    try {
      if (await FileSystemEntity.type(output.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw CliUsageException('输出路径已存在，不会覆盖。');
      }
      if (!await output.parent.exists()) {
        throw CliUsageException('请先创建输出文件所在的目录。');
      }
    } on FileSystemException {
      throw CliUsageException('无法检查输出路径。');
    }
  }

  Future<CliCommandResult> _finishAttachmentRead(
    _AttachmentRead read, String name, ChaoxingAttachmentFile file, {
    required String scope,
  }) async {
    final output = read.output;
    if (output != null) return _saveAttachment(output, name, file, scope: scope);
    return _inlineAttachmentPreview(name, file, scope: scope);
  }

  CliCommandResult _inlineAttachmentPreview(String name, ChaoxingAttachmentFile file, {
    required String scope,
    Map<String, Object?> extra = const {},
  }) {
    if (!file.canPreview) {
      throw CliException(CliErrorCode.unavailable, '此格式不支持预览。',
        hint: '如需保存此附件，请改用 --output FILE。');
    }
    return CliCommandResult({
      'name': name,
      'mimeType': file.mimeType,
      'byteCount': file.bytes.length,
      'previewKind': file.isPdf ? 'pdf' : 'image',
      'contentBase64': base64Encode(file.bytes),
      ...extra,
    }, meta: {'source': 'live', 'scope': scope});
  }

  Future<CliCommandResult> _saveAttachment(
    File output, String name, ChaoxingAttachmentFile file, {String scope = 'work-attachment',
    Map<String, Object?> extra = const {},
  }) async {
    try {
      await output.create(exclusive: true);
    } on FileSystemException {
      throw CliUsageException('输出文件已存在或无法创建，不会覆盖。');
    }
    try {
      await output.writeAsBytes(file.bytes, flush: true);
    } on FileSystemException {
      throw CliException(CliErrorCode.internal, '无法完整写入文件，请检查输出文件与磁盘空间。');
    }
    return CliCommandResult({
      'name': name,
      'path': output.path,
      'mimeType': file.mimeType,
      'byteCount': file.bytes.length,
      ...extra,
    }, meta: {'source': 'live', 'scope': scope});
  }

  Future<T> _requestWorkData<T>(Future<T> Function() read) =>
      requestChaoxingData(read, subject: '作业');

  Future<CliCommandResult> _learningSpace(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final destination = args.elementAtOrNull(1);
    final inboxList = destination == 'inbox' && args.length == 2;
    final courseList = destination == 'courses' && args.length == 2;
    final detail = destination == 'inbox' && args.length >= 3 && args[2].trim().isNotEmpty;
    final readsAttachment = detail && args.length == 5 &&
        const {'attachment', 'media'}.contains(args[3]) && args[4].trim().isNotEmpty;
    final allowed = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
      if (inboxList) ...['filter', 'query'],
      if (courseList) ...['term', 'query'],
      if (detail && !readsAttachment) 'show-sensitive',
      if (readsAttachment) ...['output', 'preview'],
    };
    final outputPath = ctx.options.opt('output')?.trim();
    final previewAttachment = ctx.options.boolOf('preview');
    final valid = args.length == 1 ||
        (args.length == 2 && const {'inbox', 'courses'}.contains(destination)) ||
        (detail && args.length == 3) ||
        (readsAttachment && (previewAttachment || (outputPath != null && outputPath.isNotEmpty)));
    final filterName = ctx.options.has('filter') ? ctx.options.opt('filter') : 'all';
    final noticeFilter = _noticeFilterOf(filterName);
    final query = ctx.options.opt('query');
    final term = ctx.options.opt('term')?.trim();
    if (!valid || (inboxList && noticeFilter == null) ||
        ((inboxList || courseList) && ctx.options.has('query') && query == null) ||
        (courseList && ctx.options.has('term') && (term?.isEmpty ?? true)) ||
        ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    if (ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习空间需要在线认证。');
    }
    final output = readsAttachment && !previewAttachment ? File(outputPath!).absolute : null;
    if (output != null) await _checkOutputPath(output);
    final account = await _savedAccount(ctx);
    final repository = await ctx.kernel.chaoxingRepository(account: account);
    ctx.ensureActive();
    if (detail) {
      final notice = await requestChaoxingData(
        () => repository.learningSpaceNotice(args[2].trim()),
        subject: '收件箱通知',
      );
      return _renderNotice(ctx, account, notice, ChaoxingSnapshot.empty,
        liveRepository: repository,
        attachmentRead: readsAttachment ? (name: args[4], output: output) : null,
        readImage: readsAttachment && args[3] == 'media');
    }
    if (destination == 'inbox') {
      final data = await requestChaoxingData(
        repository.learningSpaceInbox,
        subject: '收件箱',
      );
      final notices = chaoxingFilteredNotices(
        data.notices, filter: noticeFilter!, query: query ?? '',
      );
      return CliCommandResult({
        'hasNew': data.hasNew,
        'coverage': 'current_page',
        'pageNoticeCount': data.notices.length,
        'noticeCount': notices.length,
        'notices': [for (final notice in notices) _noticeRowJson(notice, ctx.now,
          snippetLength: chaoxingFullNoticeSnippetLength)],
      }, meta: {'source': 'live', 'scope': 'learning-space-inbox'}, human: [
        '学习空间收件箱（当前页） · 匹配 ${notices.length} 条',
        for (final notice in notices) _noticeRowHuman(notice, ctx.now,
          snippetLength: chaoxingFullNoticeSnippetLength),
      ].join('\n'));
    }
    if (destination == 'courses') {
      final allCourses = await requestChaoxingData(
        repository.learningSpaceCourses,
        subject: '课程列表',
      );
      final result = chaoxingCourseList(allCourses, term: term, query: query ?? '', live: true);
      final courses = result.courses;
      final terms = result.availableTerms;
      return CliCommandResult({
        'term': term,
        'query': query ?? '',
        'availableTerms': terms,
        'totalCount': allCourses.length,
        'matchedCount': courses.length,
        'summary': result.summary,
        'emptyReason': result.empty?.reason,
        'emptyText': result.empty?.text,
        'courses': [for (final course in courses) _courseJson(course)],
      }, meta: {'source': 'live', 'scope': 'learning-space-courses'}, human: [
        result.summary,
        if (term != null) '学期：$term',
        if (terms.isNotEmpty) '可选学期：${terms.join('、')}',
        ?result.empty?.text,
        for (final course in courses) '${course.displayName} [${course.key}]',
      ].join('\n'));
    }
    final space = await requestChaoxingData(
      repository.learningSpace,
      subject: '学习空间菜单',
    );
    final entries = [
      for (final entry in space.entries) {
        'label': entry.label,
        'relatedCommand': switch (entry.destination) {
          ChaoxingSpaceDestination.inbox => 'chaoxing space inbox',
          ChaoxingSpaceDestination.courses => 'chaoxing space courses',
          null => null,
        },
        if (entry.destination == null) 'browserCommand': 'chaoxing-browser',
      },
    ];
    return CliCommandResult({
      'title': space.title,
      'url': ChaoxingEndpoints.spaceBase,
      'menu': space.menu,
      'menuEntries': entries,
    }, meta: {'source': 'live'}, human: [
      space.title,
      for (final entry in entries)
        '${entry['label']} → ${entry['relatedCommand'] ?? entry['browserCommand']}',
    ].join('\n'));
  }

  ChaoxingNoticeFilter? _noticeFilterOf(String? name) =>
      ChaoxingNoticeFilter.values.where((filter) => filter.name == name).firstOrNull;

  Future<CliCommandResult> _clearCache(CliRunContext ctx, {required bool preview}) async {
    final options = ctx.options;
    final flags = {'account', if (preview) 'cached' else 'force', 'data-dir',
      'assets-dir', 'timeout', 'json', 'human', 'verbose'};
    if (options.rest.length != 1 || (!preview && !options.boolOf('force')) ||
        (options.opt('account')?.trim().isEmpty ?? true) ||
        options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException(preview
          ? '用法：sjxufe chaoxing clear-cache-preview --account ID [--cached]。'
          : '用法：sjxufe chaoxing clear-cache --account ID --force。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    const meta = {'source': 'local', 'scope': 'chaoxing-cache'};
    if (preview) {
      final store = await ctx.kernel.chaoxingStore(account);
      final hasSnapshot = store.hasSnapshot;
      final status = hasSnapshot ? '有本地快照' : '暂无本地快照';
      return CliCommandResult({
        'account': account,
        'hasSnapshot': hasSnapshot,
        'impact': chaoxingCacheClearImpact,
      }, meta: meta, human: '$account：$status\n$chaoxingCacheClearImpact');
    }
    try {
      await ctx.kernel.clearChaoxingCache(account, beforeWrite: ctx.ensureActive);
    } on ChaoxingCacheClearException {
      throw CliException(CliErrorCode.unavailable, '未能清除指定账号的学习通本地快照。');
    }
    return CliCommandResult({'account': account, 'cleared': true},
      meta: meta,
      human: '已清除 $account 的学习通本地快照，未改动线上数据。');
  }

  String _workRowHuman(ChaoxingWork work, DateTime now, {bool showCourse = true}) {
    final display = chaoxingWorkDisplay(work, now);
    return [
      work.title,
      if (showCourse && work.courseName.isNotEmpty) work.courseName,
      display.statusText,
      '截止 ${display.dueText}',
      ?display.countdownText,
      '[${work.key}]',
    ].join(' · ');
  }

  Map<String, Object?> _workJson(ChaoxingWork work, DateTime now) {
    final display = chaoxingWorkDisplay(work, now);
    return {
      'key': work.key,
      'workId': work.workId,
      'title': work.title,
      'courseId': work.courseId,
      'courseName': work.courseName,
      'startAt': work.startAt?.toIso8601String(),
      'dueAt': work.dueAt?.toIso8601String(),
      'status': work.status.name,
      'score': work.score?.isFinite == true ? work.score : null,
      'display': {
        'statusText': display.statusText,
        'overdue': display.overdue,
        'dueText': display.dueText,
        'countdownText': display.countdownText,
      },
    };
  }

  Map<String, Object?> _courseJson(ChaoxingCourse course) => {
    'key': course.key,
    'courseId': course.courseId,
    'classId': course.classId,
    'name': course.displayName,
    'term': course.termLabel,
    'termCode': course.termCode,
  };
}
