import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:smarter_jxufe/cli/cli_chaoxing_request.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart'
    show KernelAuthError, KernelNetworkError;
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart'
    show TeachingMaterialPageOutOfRange;
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_links.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';

class ChaoxingCommand extends CliCommand {
  @override
  String get name => 'chaoxing';

  @override
  String get summary => '读取学习通快照和详情、导出资料/课件 PDF/通知图片/附件，显式确认后暂存或提交作业';

  @override
  String get usage => 'sjxufe chaoxing [--account ID] [--cached]\n'
      '       sjxufe chaoxing today [--account ID] [--cached]\n'
      '       sjxufe chaoxing works [--filter all|todo|pending-review|done] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing notices [--filter all|unread|pinned] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing signs [COURSE_KEY] [--filter all|unknown|known|ongoing] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing courses [--term TERM] [--query TEXT] [--account ID] [--cached]\n'
      '       sjxufe chaoxing refresh [--account ID]\n'
      '       sjxufe chaoxing refresh-signs --force [--all] [--account ID]\n'
      '       sjxufe chaoxing clear-cache --account ID --force\n'
      '       sjxufe chaoxing check-now [--push-preview] [--account ID]\n'
      '       sjxufe chaoxing space [inbox|courses] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section overview [--account ID] [--cached]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section progress|signs [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY --section study [--show-sensitive --force] [--account ID]\n'
      '       sjxufe chaoxing sign SIGN_KEY [--class-id ID] [--account ID] [--cached]\n'
      '       sjxufe chaoxing slides COURSE_KEY SECTION_KEY [--output FILE [--page N]] [--account ID]\n'
      '       sjxufe chaoxing detail COURSE_KEY [FOLDER_NAME_OR_KEY ...] --section materials [--file NAME_OR_KEY --output FILE] [--account ID]\n'
      '       sjxufe chaoxing notice NOTICE_ID [--account ID] [--cached]\n'
      '       sjxufe chaoxing notice NOTICE_ID attachment NAME_OR_KEY --output FILE [--account ID]\n'
      '       sjxufe chaoxing notice NOTICE_ID media ENTRY_KEY --output FILE [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY attachment NAME_OR_KEY --output FILE [--account ID]\n'
      '       sjxufe chaoxing work WORK_KEY draft|submit --values FILE --force [--account ID]\n'
      '  --push-preview 按本机桌面账本预览新通知，不写账本、不发送系统通知。';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'clear-cache' ? CliCachedMode.writes : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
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
    if (args.firstOrNull == 'clear-cache') return _clearCache(ctx);
    if (args.firstOrNull == 'space') return _learningSpace(ctx);
    if (args.firstOrNull == 'today') return _today(ctx);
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
    final slides = args.isNotEmpty && args.first == 'slides';
    final slidePage = slides ? ctx.options.intOpt('page') : null;
    if (ctx.options.has('page') && (slidePage == null || slidePage < 1)) {
      throw CliUsageException('--page 仅用于课件导出，必须是从 1 开始的整数。');
    }
    final section = ctx.options.opt('section');
    final showStudyHeader = detail && section == 'study' &&
        ctx.options.boolOf('show-sensitive');
    if (showStudyHeader && !ctx.options.boolOf('force')) {
      throw CliUsageException('学习记录页头可能含姓名；输出时须同时指定 --show-sensitive 和 --force。');
    }
    final materials = detail && section == 'materials';
    final exportAttachment = (work || notice) && args.length == 4 && args[2] == 'attachment';
    final exportNoticeImage = notice && args.length == 4 && args[2] == 'media';
    final exportMaterial = materials && ctx.options.has('file');
    final exportSlides = slides && ctx.options.has('output');
    final write = work && args.length == 3 && const {'draft', 'submit'}.contains(args[2]);
    if ((!detail && !refresh && !refreshSigns && !checkNow && !signDetail && !work && !notice && !slides && !list && args.isNotEmpty) ||
        (detail && (args.length < 2 || (!materials && args.length != 2))) ||
        (signDetail && (args.length != 2 || args[1].trim().isEmpty)) ||
        (refresh && args.length != 1) ||
        (refreshSigns && (args.length != 1 || ctx.options.flags.keys.any((key) =>
          !const {'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
            'verbose', 'cached', 'no-refresh', 'force', 'all'}.contains(key)))) ||
        (checkNow && (args.length != 1 || ctx.options.flags.keys.any((key) =>
          !const {'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
            'verbose', 'cached', 'no-refresh', 'push-preview'}.contains(key)))) ||
        (slides && (args.length != 3 || args[1].trim().isEmpty || args[2].trim().isEmpty))) {
      throw CliUsageException(usage);
    }
    final filterName = ctx.options.optOr('filter', 'all');
    final query = ctx.options.optOr('query', '');
    final workFilter = switch (filterName) {
      'all' => ChaoxingWorkFilter.all,
      'todo' => ChaoxingWorkFilter.todo,
      'pending-review' => ChaoxingWorkFilter.pendingReview,
      'done' => ChaoxingWorkFilter.done,
      _ => null,
    };
    final noticeFilter = switch (filterName) {
      'all' => ChaoxingNoticeFilter.all,
      'unread' => ChaoxingNoticeFilter.unread,
      'pinned' => ChaoxingNoticeFilter.pinned,
      _ => null,
    };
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
    if (work && ((args.length != 2 && !exportAttachment && !write) ||
        !RegExp(r'^[^/\s]+/[^/\s]+$').hasMatch(args[1]))) {
      throw CliUsageException(usage);
    }
    if (notice && ((args.length != 2 && !exportAttachment && !exportNoticeImage) || args[1].trim().isEmpty ||
        ctx.options.has('force'))) {
      throw CliUsageException(usage);
    }
    final outputPath = ctx.options.opt('output');
    final valuesPath = ctx.options.opt('values');
    final fileName = ctx.options.opt('file');
    if ((!materials && ctx.options.has('file')) ||
        (slides && (ctx.options.has('section') || (slidePage != null && !exportSlides))) ||
        (materials && (ctx.options.has('force') || args.skip(2).any((name) => name.trim().isEmpty))) ||
        (exportMaterial && (fileName == null || fileName.trim().isEmpty))) {
      throw CliUsageException(usage);
    }
    if (write) {
      if (!ctx.options.boolOf('force') || valuesPath == null || valuesPath.trim().isEmpty) {
        throw CliUsageException('作业暂存或正式提交必须指定 --values FILE 和 --force；正式提交不可撤回。');
      }
    } else if (ctx.options.has('values') || (work && ctx.options.has('force'))) {
      throw CliUsageException(usage);
    }
    if (exportAttachment || exportNoticeImage || exportMaterial || exportSlides) {
      if (outputPath == null || outputPath.trim().isEmpty ||
          ((exportAttachment || exportNoticeImage) && args[3].trim().isEmpty)) {
        throw CliUsageException(usage);
      }
    } else if (ctx.options.has('output')) {
      throw CliUsageException(usage);
    }
    if (detail && !const {'overview', 'progress', 'study', 'materials', 'signs'}.contains(section)) {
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
    if (notice && (exportAttachment || exportNoticeImage) && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '通知附件和图片没有本地文件缓存，--cached 模式不会联网。');
    }
    if (slides && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通课件读取需要在线认证和浏览器，--cached 模式不会联网。');
    }
    if (detail && section != 'overview' && ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习通课程详情需要联网，--cached 模式不会请求网络。',
          hint: '去掉 --cached 后指定单课程详情；详情读取会遵守学习通请求限流与风控冷却。');
    }
    final output = (exportAttachment || exportNoticeImage || exportMaterial || exportSlides)
        ? File(outputPath!).absolute : null;
    if (output != null) await _checkOutputPath(output);
    final values = write ? await _loadWorkValues(valuesPath!) : null;
    final account = await _savedAccount(ctx);
    if (checkNow) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final notices = await requestChaoxingData(
        () => repository.fetchNoticesOnly(),
        subject: '通知',
      );
      if (notices == null) {
        throw CliException(
          CliErrorCode.network,
          '未能获取学习通通知；本次检查结果未知，不代表没有通知。',
        );
      }
      return CliCommandResult({
        'checked': true,
        'noticeCount': notices.length,
        'notices': [for (final item in notices) _noticeJson(item)],
        if (preview == 'true')
          'pushPreview': await _noticePushPreview(ctx, account, notices),
      }, meta: {'source': 'live', 'scope': 'notice-check'});
    }
    final store = await ctx.kernel.chaoxingStore(account);
    final snapshot = await store.load();
    if (refresh) {
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      final updated = await repository.refresh(
        previous: snapshot,
        force: true,
        onProgress: ctx.verbose
            ? (progress) => ctx.log('学习通刷新 ${progress.phase.name} ${progress.done}/${progress.total}')
            : null,
      );
      return CliCommandResult(_snapshotJson(updated), meta: {
        'source': 'live',
        'fetchedAt': updated.fetchedAt?.toIso8601String(),
        'throttled': updated.throttled,
      });
    }
    if (snapshot == null) _missingSnapshot();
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
        'scope': allCourses ? 'all-terms' : 'current-term',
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
        final result = chaoxingSignList(snapshot, course: course, query: query,
          filter: signFilter!, now: ctx.now);
        final pendingKeys = snapshot.pendingCourseKeys.where((key) =>
            course == null || key == course.key).toList();
        final skippedKeys = snapshot.skippedCourseKeys.where((key) =>
            course == null || key == course.key).toList();
        return CliCommandResult({
          'courseKey': course?.key,
          'filter': filterName,
          'query': query,
          'asOf': ctx.now.toIso8601String(),
          'totalCount': result.totalCount,
          'matchedCount': result.signs.length,
          'unknownCount': result.unknownCount,
          'failedSignCourseKeys': result.failedKeys,
          'pendingCourseKeys': pendingKeys,
          'skippedCourseKeys': skippedKeys,
          'signs': [for (final sign in result.signs) {
            ...sign.toJson(),
            'key': sign.key,
            'ongoing': sign.isOpenAt(ctx.now),
          }],
        }, meta: {
          'source': 'cache',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
          'throttled': snapshot.throttled,
        });
      }
      if (listCourses) {
        final term = ctx.options.opt('term');
        final courses = chaoxingFilteredCourses(
          snapshot.courses, term: term, query: query,
        );
        final worksByCourse = chaoxingWorksByCourse(snapshot);
        final availableTerms = {
          for (final course in snapshot.courses)
            if (course.termLabel.isNotEmpty) course.termLabel,
        }.toList()..sort((a, b) => b.compareTo(a));
        return CliCommandResult({
          'term': term,
          'query': query,
          'availableTerms': availableTerms,
          'totalCount': snapshot.courses.length,
          'courses': [
            for (final course in courses)
              {
                ..._courseJson(course),
                'works': [
                  for (final item in worksByCourse[course.key] ?? const [])
                    _workJson(item),
                ],
              },
          ],
        }, meta: {
          'source': 'cache',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        });
      }
      return CliCommandResult({
        'filter': filterName,
        'query': query,
        if (listWorks) ...{
          'works': [for (final item in chaoxingFilteredWorks(snapshot,
            filter: workFilter!, query: query)) _workJson(item)],
          'unscannedCourseKeys': snapshot.unscannedCourseKeys.toList(),
          'skippedCourseKeys': snapshot.skippedCourseKeys,
        } else ...{
          'notices': [for (final item in chaoxingFilteredNotices(snapshot,
            filter: noticeFilter!, query: query)) _noticeJson(item)],
          'noticesAvailable': snapshot.noticesAvailable,
          'unreadNoticeCount': snapshot.unreadNoticeCount,
        },
      }, meta: {
        'source': 'cache',
        'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
      });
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
      if (ctx.offline) {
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
          refreshStatus: sign.statusLoaded && sign.status.isKnown ? 'ok' : 'unconfirmed',
          source: 'live');
      } catch (error) {
        if (error is CliException) rethrow;
        return _signDetailResult(selected, ctx.now, refreshStatus: 'failed', source: 'cache');
      }
    }
    if (work) {
      return _workPaper(ctx, account, snapshot, args[1],
        export: output == null ? null : (output: output, name: args[3]),
        write: values == null ? null : (values: values, draft: args[2] == 'draft'));
    }
    if (notice) {
      return _noticeDetail(ctx, account, snapshot, args[1],
        export: output == null ? null : (output: output, name: args[3]),
        exportImage: exportNoticeImage);
    }
    if (slides) {
      final course = _selectCourse(snapshot, args[1]);
      ctx.ensureActive();
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final progress = await requestChaoxingData(
        () => repository.courseProgress(course), subject: '课程进度',
      );
      final selected = <({ChaoxingChapterSection section, String key})>[
        for (final chapter in progress.chapters)
          for (final section in chapter.sections)
            if (progress.canOpenSection(course, section))
              (section: section, key: _sectionEntryKey(account, course, chapter, section)),
      ].where((item) => item.key == args[2]).toList();
      if (selected.length != 1) {
        throw CliException(CliErrorCode.unavailable, '无法从当前课程进度中唯一确认该课件小节。',
          hint: '先运行 sjxufe chaoxing detail ${args[1]} --section progress，再复制目标小节的 entryKey。');
      }
      ctx.ensureActive();
      final slide = selected.single.section;
      final ChaoxingAttachmentFile file;
      int? pageCount;
      try {
        if (output == null) {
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
        throw CliUsageException('课件只有 ${error.pageCount} 页，未生成文件。');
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
        throw CliException(CliErrorCode.unavailable, '学习通没有返回完整、有效的课件页序；未生成文件。');
      }
      ctx.ensureActive();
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
      if (section == 'overview') {
        final overview = chaoxingCourseOverview(snapshot, course);
        return CliCommandResult({
          'course': _courseJson(course),
          'section': section,
          'workCount': overview.works.length,
          'openWorkCount': overview.openWorkCount,
          'works': [for (final work in overview.works) _workJson(work)],
          'signCount': overview.signs.length,
          'signs': [for (final sign in overview.signs) sign.toJson()],
          'scanNote': overview.scanNote,
          'signCoverage': overview.signCoverage,
          'noticesAvailable': overview.noticesAvailable,
          'notices': [for (final notice in overview.notices) _noticeJson(notice)],
        }, meta: {
          'source': 'cache', 'scope': 'single-course',
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
        });
      }
      ctx.ensureActive();
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      switch (section) {
        case 'progress':
          final value = await requestChaoxingData(
            () => repository.courseProgress(course), subject: '课程进度',
          );
          return CliCommandResult({
            'course': _courseJson(course),
            'section': section,
            'hasData': value.hasData,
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
                'entryKey': value.canOpenSection(course, item)
                    ? _sectionEntryKey(account, course, chapter, item) : null,
                'pendingPoints': item.pendingPoints,
                'complete': item.cleared,
              }],
            }],
          }, meta: {'source': 'live', 'scope': 'single-course'});
        case 'study':
          final value = await requestChaoxingData(
            () => repository.courseStudy(course), subject: '课程学习统计',
          );
          return CliCommandResult({
            'course': _courseJson(course),
            'section': section,
            'reminder': value.remindText,
            if (showStudyHeader) 'headerText': value.headerText.isEmpty ? null : value.headerText,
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
              }],
              'series': card.series,
              'seriesLabels': card.seriesLabels,
            }],
          }, meta: {'source': 'live', 'scope': 'single-course'});
        case 'materials':
          return _courseMaterials(ctx, account, repository, course, args.sublist(2),
            export: output == null ? null : (output: output, name: fileName!));
        case 'signs':
          final updated = await repository.refreshSignsFull(snapshot, course: course);
          final status = updated.throttled ? 'throttled'
              : updated.failedSignCourseKeys.contains(course.key) ? 'failed' : 'ok';
          return CliCommandResult({
            'course': _courseJson(course),
            'section': section,
            'refreshStatus': status,
            'signs': [for (final sign in updated.signs)
              if (sign.belongsToCourse(course)) sign.toJson()],
          }, meta: {
            'source': status == 'ok' ? 'live' : 'cache',
            'scope': 'single-course',
            'throttled': updated.throttled,
          });
      }
    }
    return CliCommandResult(_snapshotJson(snapshot), meta: {
      'source': 'cache',
      'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
    });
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
    }, meta: {'source': source, 'scope': 'single-sign'});
  }

  Future<String> _savedAccount(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  Never _missingSnapshot() => throw CliException(
    CliErrorCode.cacheMiss, '没有当前账号的学习通快照。',
    hint: '请先在 GUI 学习通页面刷新数据。',
  );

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
    return CliCommandResult({
      'asOf': ctx.now.toIso8601String(),
      'immediateCount': today.openSignCount + today.todoCount,
      'openSignCount': today.openSignCount,
      'signCount': today.signCount,
      'absentSignCount': today.absentSignCount,
      'todoCount': today.todoCount,
      'finishedWorkCount': today.finishedWorkCount,
      'courseCount': today.courseCount,
      'noticesAvailable': today.noticesAvailable,
      'unreadNoticeCount': today.noticesAvailable ? today.cachedUnreadNoticeCount : null,
      'cachedUnreadNoticeCount': today.cachedUnreadNoticeCount,
      'openSigns': [for (final sign in today.openSigns) {...sign.toJson(), 'key': sign.key}],
      'openWorks': [for (final work in today.openWorks) _workJson(work)],
      'finishedWorks': [for (final work in today.finishedWorks) _workJson(work)],
      'unreadNotices': [for (final notice in today.unreadNotices) _noticeJson(notice)],
      'noticeWorkHints': [for (final notice in today.noticeWorkHints) _noticeJson(notice)],
      'failedCourseKeys': snapshot.failedCourseKeys,
      'failedSignCourseKeys': snapshot.failedSignCourseKeys,
      'pendingCourseKeys': snapshot.pendingCourseKeys,
      'skippedCourseKeys': snapshot.skippedCourseKeys,
      'throttled': snapshot.throttled,
    }, meta: {
      'source': 'cache',
      'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
    });
  }

  Map<String, Object?> _snapshotJson(ChaoxingSnapshot snapshot) => {
      'courses': [for (final c in snapshot.courses) _courseJson(c)],
      'works': [for (final w in snapshot.works) _workJson(w)],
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
      'newCount': plan.fresh.length + plan.overflow,
      'overflowCount': plan.overflow,
      'messages': [
        for (final message in messages)
          {'title': message.title, 'body': message.body},
      ],
    };
  }

  Map<String, Object?> _noticeJson(ChaoxingNotice notice) => {
    'id': notice.id,
    'title': notice.title,
    'content': notice.content,
    'sender': notice.sender,
    'sentAt': notice.sentAt?.toIso8601String(),
    'read': notice.read,
    'top': notice.top,
    'courseId': notice.courseId,
    'attachmentCount': notice.attachments.length,
  };

  Future<CliCommandResult> _noticeDetail(
    CliRunContext ctx, String account, ChaoxingSnapshot snapshot, String id, {
    ({File output, String name})? export,
    bool exportImage = false,
  }) async {
    final notices = snapshot.notices.where((item) => item.id == id).toList();
    if (notices.isEmpty) {
      throw CliException(CliErrorCode.cacheMiss, '快照中找不到这条通知。',
        hint: '先运行 sjxufe chaoxing，从 notices 列表取得通知 ID。');
    }
    if (notices.length != 1) {
      throw CliException(CliErrorCode.unavailable, '快照中通知 ID 不唯一。');
    }
    final notice = notices.single;
    final blocks = chaoxingNoticeBlocks(notice.rtfContent);
    String? imageKeyOf(ChaoxingNoticeImage image) {
      final uri = ChaoxingRepository.noticeImageUri(image);
      return uri == null ? null : _entryKey('notice-image', [account, notice.id, uri.toString()]);
    }
    String? keyOf(ChaoxingNoticeAttachment item) => item.isCloudFile ? _entryKey(
      'notice', [account, notice.id, item.cloudObjectId, item.cloudResid, item.title],
    ) : null;
    final attachments = [for (final item in notice.attachments)
      (item: item, key: keyOf(item), work: chaoxingNoticeAttachmentWork(snapshot, item, notice)),
    ];
    if (export != null) {
      if (exportImage) {
        final images = {
          for (final image in blocks.whereType<ChaoxingNoticeImage>())
            ?imageKeyOf(image): image,
        };
        final image = images[export.name];
        if (image == null) {
          throw CliException(CliErrorCode.unavailable, '该通知图片不存在或不可安全下载。');
        }
        ctx.ensureActive();
        final repository = await ctx.kernel.chaoxingRepository(account: account);
        ctx.ensureActive();
        final file = await requestChaoxingData(
          () => repository.downloadNoticeImage(notice, image),
          subject: '通知图片');
        ctx.ensureActive();
        return _saveAttachment(export.output, file.fileName, file, scope: 'notice-image');
      }
      final matches = attachments.where((entry) =>
          _matchesEntry(export.name, entry.item.title, entry.key, 'notice')).toList();
      if (matches.length != 1 || matches.single.work != null || !matches.single.item.canDownloadFile) {
        throw CliException(CliErrorCode.unavailable, '该附件不存在、无法唯一确认，或平台未开放下载。',
          hint: '重名时请从该通知的 attachments 中复制目标条目的 entryKey。');
      }
      final attachment = matches.single.item;
      ctx.ensureActive();
      final repository = await ctx.kernel.chaoxingRepository(account: account);
      ctx.ensureActive();
      final file = await requestChaoxingData(() => repository.downloadNoticeAttachment(notice, attachment),
        subject: '通知附件');
      ctx.ensureActive();
      return _saveAttachment(export.output, attachment.title, file, scope: 'notice-attachment');
    }
    final showSensitive = ctx.options.boolOf('show-sensitive');
    final courseName = chaoxingCourseNameOf(snapshot, notice.courseId);
    return CliCommandResult({
      ..._noticeJson(notice),
      'senderDisplay': chaoxingNoticeSenderText(notice),
      'courseName': courseName.isEmpty ? null : courseName,
      'recipientText': chaoxingNoticeRecipientText(notice, includeRecipients: showSensitive),
      'body': blocks.isEmpty
          ? [for (final text in chaoxingNoticeParagraphs(notice.content)) {'type': 'text', 'text': text}]
          : [for (final block in blocks) switch (block) {
            ChaoxingNoticeText(:final text) => {'type': 'text', 'text': text},
            ChaoxingNoticeImage() => {'type': 'image', 'entryKey': ?imageKeyOf(block)},
            ChaoxingNoticeEmbed() => {'type': 'embed'},
          }],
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
        'downloadAllowed': entry.work == null && entry.item.canDownloadFile,
        'senderForbidsDownload': entry.item.cloudDownloadForbidden,
        if (entry.work != null) 'workKey': entry.work!.key,
      }],
      if (attachments.isEmpty) 'relatedWorkKeys': [
        for (final work in chaoxingNoticeRelatedWorks(snapshot, notice)) work.key,
      ],
    }, meta: {'source': 'cache', 'scope': 'single-notice',
      'fetchedAt': snapshot.fetchedAt?.toIso8601String()});
  }

  Future<CliCommandResult> _courseMaterials(
    CliRunContext ctx, String account, ChaoxingRepository repository, ChaoxingCourse course,
    List<String> folderPath, {({File output, String name})? export,
  }) async {
    Future<T> request<T>(Future<T> Function() read) =>
        requestChaoxingData(read, subject: '课程资料');
    final pathIds = <String>[];
    final pathNames = <String>[];
    String? keyOf(ChaoxingMaterialRow row) => row.dataId.isEmpty ? null : _entryKey(
      'material', [account, course.key, ...pathIds, row.type, row.dataId, row.name],
    );
    var current = await request(() => repository.courseMaterial(course));
    for (final selector in folderPath) {
      final parent = current;
      final folder = _selectMaterial(parent, selector, keyOf, folder: true);
      ctx.ensureActive();
      current = await request(() => repository.courseMaterial(
        course, current: parent, folder: folder,
      ));
      pathIds.add(folder.dataId);
      pathNames.add(folder.name);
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
    return CliCommandResult({
      'course': _courseJson(course),
      'section': 'materials',
      'folderName': current.folderName,
      'folderPath': pathNames,
      'count': current.count,
      'documentCount': current.documentCount,
      'mediaCount': current.mediaCount,
      // Deliberately omit station IDs, signed URLs/tokens and enc values.
      'rows': [for (final row in current.rows) {
        'name': row.name,
        'entryKey': ?keyOf(row),
        'size': row.size,
        'creator': row.creator,
        'time': row.time,
        'type': row.type,
        'folder': row.isFolder,
        'downloadAllowed': row.canDownload,
      }],
    }, meta: {'source': 'live', 'scope': 'single-course'});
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
    ({File output, String name})? export,
    ({Map<String, String> values, bool draft})? write,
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
    ctx.ensureActive();
    final paper = await _requestWorkData(() => repository.workPaper(course, work));
    if (write != null) {
      final request = _buildWorkWrite(course, work, paper, write.values, draft: write.draft);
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
        throw CliException(CliErrorCode.unavailable, '学习通拒绝了本次作业写入。',
          hint: '请在学习通作业页检查当前状态和提交条件。');
      }
      return CliCommandResult({
        'workKey': key,
        'action': write.draft ? 'draft' : 'submit',
        'studentStatus': result.stuStatus,
      }, meta: {'source': 'live', 'scope': 'single-work'});
    }
    final attachments = [for (final file in paper.attachmentFiles)
      if (file.hasUrl && paper.attachments.contains(file.name))
        (file: file, key: _entryKey('work', [account, course.key, key, file.name, file.url])),
    ];
    if (export != null) {
      if (!paper.gate.open) {
        throw CliException(CliErrorCode.unavailable, paper.gate.blockedMessage);
      }
      final matches = attachments.where((entry) =>
          _matchesEntry(export.name, entry.file.name, entry.key, 'work')).toList();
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
      return _saveAttachment(export.output, attachment.name, file);
    }
    return CliCommandResult({
      'course': _courseJson(course),
      'work': _workJson(work),
      'title': paper.title,
      'scoreText': paper.scoreText,
      'gate': {
        'open': paper.gate.open,
        'finishStandard': paper.gate.finishStandard,
        if (!paper.gate.open) 'message': paper.gate.blockedMessage,
      },
      'questions': [for (final question in paper.questions) {
        'id': question.id,
        'index': question.index,
        'label': question.label,
        'typeName': question.typeName,
        'stems': question.stems,
        'options': question.options,
        if (!paper.gate.notShowLastAnswer) 'myAnswer': question.myAnswer,
      }],
      'attachments': [
        for (final name in paper.attachments)
          if (attachments.any((entry) => entry.file.name == name))
            for (final entry in attachments.where((entry) => entry.file.name == name))
              {'name': name, 'hasFile': true, 'entryKey': entry.key}
          else
            {'name': name, 'hasFile': false},
      ],
    }, meta: {'source': 'live', 'scope': 'single-work'});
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

  ChaoxingWorkSubmitRequest _buildWorkWrite(
    ChaoxingCourse course, ChaoxingWork work, ChaoxingWorkPaper paper,
    Map<String, String> values, {required bool draft,
  }) {
    if (!paper.gate.open) {
      throw CliException(CliErrorCode.unavailable, paper.gate.blockedMessage);
    }
    final fields = paper.formFields;
    if (!paper.canBuildSubmission || paper.pageUrl.isEmpty ||
        const ['courseId', 'classId', 'workRelationId', 'enc_work', 'totalQuestionNum']
            .any((key) => (fields[key] ?? '').trim().isEmpty)) {
      throw CliException(CliErrorCode.unavailable, '作答表单不完整，未发送写入请求。');
    }
    if (fields['courseId'] != course.courseId || fields['classId'] != course.classId ||
        fields['workRelationId'] != work.workId) {
      throw CliException(CliErrorCode.unavailable, '作答表单与指定作业不一致，未发送写入请求。');
    }
    final ids = {for (final question in paper.questions) question.id};
    final idPattern = RegExp(r'^[a-zA-Z0-9_-]+$');
    if (ids.isEmpty || ids.length != paper.questions.length ||
        ids.any((id) => !idPattern.hasMatch(id) || (fields['answertype$id'] ?? '').isEmpty) ||
        fields.keys.any((key) => key.startsWith('answertype') &&
            !ids.contains(key.substring('answertype'.length)))) {
      throw CliException(CliErrorCode.unavailable, '无法确认全部题号和作答类型，未发送写入请求。');
    }
    if (values.length != ids.length || !ids.every(values.containsKey)) {
      throw CliUsageException('答案必须与当前题页的题号完全匹配；留空也须显式填写空字符串。');
    }
    return buildChaoxingWorkSubmitRequest(
      formFields: fields,
      answers: [for (final id in ids) ChaoxingWorkAnswer(
        questionId: id, type: fields['answertype$id']!, text: values[id]!, plainText: true,
      )],
      draft: draft,
    );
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
    const usage = 'sjxufe chaoxing space [inbox|courses] [--account ID]';
    const allowed = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    final args = ctx.options.rest;
    final destination = args.length == 2 ? args[1] : null;
    if ((args.length != 1 && !const {'inbox', 'courses'}.contains(destination)) ||
        ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    if (ctx.offline) {
      throw CliException(CliErrorCode.cacheMiss, '学习空间需要在线认证。');
    }
    final account = await _savedAccount(ctx);
    final repository = await ctx.kernel.chaoxingRepository(account: account);
    ctx.ensureActive();
    if (destination == 'inbox') {
      final data = await requestChaoxingData(
        repository.learningSpaceInbox,
        subject: '收件箱',
      );
      return CliCommandResult({
        'hasNew': data.hasNew,
        'noticeCount': data.notices.length,
        'notices': [for (final notice in data.notices) _noticeJson(notice)],
      }, meta: {'source': 'live', 'scope': 'learning-space-inbox'});
    }
    if (destination == 'courses') {
      final courses = await requestChaoxingData(
        repository.learningSpaceCourses,
        subject: '课程列表',
      );
      return CliCommandResult({
        'courses': [for (final course in courses) _courseJson(course)],
      }, meta: {'source': 'live', 'scope': 'learning-space-courses'});
    }
    final space = await requestChaoxingData(
      repository.learningSpace,
      subject: '学习空间菜单',
    );
    return CliCommandResult({
      'title': space.title,
      'url': ChaoxingEndpoints.spaceBase,
      'menu': space.menu,
    }, meta: {'source': 'live'}, human: [space.title, ...space.menu].join('\n'));
  }

  Future<CliCommandResult> _clearCache(CliRunContext ctx) async {
    final options = ctx.options;
    const flags = {'account', 'force', 'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose'};
    if (options.rest.length != 1 || !options.boolOf('force') ||
        (options.opt('account')?.trim().isEmpty ?? true) ||
        options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException('用法：sjxufe chaoxing clear-cache --account ID --force。只清除指定账号的学习通本地快照。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final store = await ctx.kernel.chaoxingStore(account);
    ctx.ensureActive();
    try {
      await store.clear();
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '未能清除指定账号的学习通本地快照。');
    }
    return CliCommandResult({'account': account, 'cleared': true},
      meta: {'source': 'local', 'scope': 'chaoxing-cache'},
      human: '已清除 $account 的学习通本地快照，未改动线上数据。');
  }

  Map<String, Object?> _workJson(ChaoxingWork work) => {
    'key': work.key,
    'workId': work.workId,
    'title': work.title,
    'courseId': work.courseId,
    'courseName': work.courseName,
    'startAt': work.startAt?.toIso8601String(),
    'dueAt': work.dueAt?.toIso8601String(),
    'status': work.status.name,
    'score': work.score?.isFinite == true ? work.score : null,
  };

  Map<String, Object?> _courseJson(ChaoxingCourse course) => {
    'key': course.key,
    'courseId': course.courseId,
    'classId': course.classId,
    'name': course.displayName,
    'term': course.termLabel,
    'termCode': course.termCode,
  };
}
