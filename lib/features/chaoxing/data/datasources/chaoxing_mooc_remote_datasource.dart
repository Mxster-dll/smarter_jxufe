/// 学习通 · 课程与作业的数据源。
///
/// 成本口径（实测）：**课程 1 个请求；作业每门课 2 个请求**
/// （课程详情页取 `enc`/`openc` → 作业页）。34 门课 ≈ 69 个请求，
/// 因此仓库层做并发池 + Hive 缓存，见 `chaoxing_repository.dart`。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_progress_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_work_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_work_paper_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_attachment_downloader.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';

/// 课程 / 作业远端数据源。
class ChaoxingMoocRemoteDataSource {
  ChaoxingMoocRemoteDataSource(this._http);

  final ChaoxingHttpClient _http;

  /// 教学班键 → 作业入口 query（`classId=…&courseId=…&ut=s&enc=…&cpi=…&openc=…`）。
  ///
  /// **只在内存里**（进程生命周期）：做题页 URL 要 `enc`/`openc`/`cpi`，而它们来自课程详情页。
  /// 刷新时 [worksOf] 顺手把它记下来，于是「查看题目」不必再为签名多打一次课程页；
  /// ⚠ **不落 Hive**：签名值不进快照（只读纪律 + 隐私闸门口径）。
  final Map<String, String> _entryQueryByCourse = {};

  /// 教学班键 → 做题页要的签名（`enc` / `openc`）。
  ///
  /// ⚠ **与 [_entryQueryByCourse] 不是同一份值**：实测同一张作业列表页里，作业入口那个
  /// query 的 `enc` 与页内 `doHomeWorkNew` 模板里的 `enc` **不一样**，做题页只认后者
  /// （拿前者去请求 → 2332 B 的拒页，2026-10-17 用生产代码真机跑出来的）。
  final Map<String, ({String enc, String openc})> _paperSignsByCourse = {};

  /// 课程 id → 课程页里的 **`enc`**（学习记录那个 `stuenc` 就用它；只存内存、不落盘）。
  ///
  /// 来源 = 章节页（`studentcourse`）的隐藏域 `#enc` —— 那一页**不需要任何签名**就能取，
  /// 所以它是我们唯一能稳定拿到的「课程页 enc」。
  final Map<String, String> _stuencByCourse = {};

  /// 课程清单（「学生端」）。
  ///
  /// ⚠ **解析出 0 门 = 失败，不是「这个学生没课」**：实测 5/5 次都是 35 门，
  /// 而唯一能给出 0 门的情形是风控挑战页（`202`，正文无课程锚点）。
  /// 首版返回空列表 → 整个快照连课程带作业一起空掉（用户报「课程也刷新没」）。
  Future<List<ChaoxingCourse>> courses(ChaoxingSession session) async {
    final response = await _http.get(
      'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCoursesPath}',
      jar: session.jar,
      referer: ChaoxingEndpoints.spaceBase,
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    final courses = parseChaoxingCourses(body);
    if (courses.isEmpty) {
      throw ChaoxingPageException(
        '学习通课程清单里一门课都没有（页面 ${body.length} B）——'
        '多半是取到了验证页，本次取数作废',
      );
    }
    return courses;
  }

  /// 某门课的作业列表（**正常 2 个请求：课程详情 → 作业页；有签名缓存时 1 个**）。
  ///
  /// 三种结果**必须区分开**（首版把它们混成「空列表」，于是刷新会静默丢作业）：
  /// - 该课确实没作业 → **空列表**（作业页明确写着「暂无内容」）；
  /// - 课程页里没有作业入口 → **抛 [ChaoxingPageException]**（实测：真课程页
  ///   `getAllWork` 命中数恒为 1；抠不出必然是拿到了 `202` 验证页，见
  ///   `reverse_engineering/学习通接口.md`）；
  /// - 作业页拿到了但一条都解析不出、也没写「暂无内容」→ 同样是**失败**。
  ///
  /// ⚠ **快路径（2026-10-17 实测加）**：课程详情页（55 KB）**只是为了抠 `enc`/`openc` 签名**——
  /// 实测「逐课作业」是整轮刷新最贵的一段（12 门 24 个请求 6.06 s，占总耗时 64%）。
  /// 所以签名进内存缓存后，下一轮**直接拿它打作业列表**（每门课省 1 个请求 + 55 KB）；
  /// 签名过期时列表页解析不出作业条目 → 这里**回落**到完整路径（重取课程页）再试一次，
  /// 所以「省请求」不会变成「丢作业」。
  Future<List<ChaoxingWork>> worksOf(
    ChaoxingSession session,
    ChaoxingCourse course,
  ) async {
    final cached = _entryQueryByCourse[course.key];
    if (cached != null && cached.isNotEmpty) {
      try {
        return await _workListOf(session, course, cached);
      } on ChaoxingPageException {
        // 签名可能过期（学习通按会话轮换）：落回完整路径，别再往上抛。
      }
    }
    final middle = await _http.get(
      'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCourseMiddlePath}',
      jar: session.jar,
      query: {
        'courseid': course.courseId,
        'clazzid': course.classId,
        'vc': '1',
        'cpi': course.cpi,
      },
      referer:
          'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCoursesPath}',
      // ⚠ 真实服务端对课程详情页先给一个 302（带会话 token 再回跳）；
      // 不跟跳转就会拿到 0 字节 → 所有课都被判成「没有作业」（冒烟实测）。
      followRedirects: true,
      throttle: true,
    );
    final middleBody = _body(middle);
    ChaoxingHttpClient.ensureUsable(middle, middleBody);

    final query = chaoxingWorkEntryQuery(middleBody);
    if (query == null) {
      throw ChaoxingPageException(
        '课程 ${course.key} 的课程页里没有作业入口（页面 ${middleBody.length} B）'
        '——真课程页必然带 getAllWork 链接，抠不出说明这页不是业务页',
      );
    }
    // 记下签名 query（做题页 URL 要用 + 下次刷新可直接复用），见 [_entryQueryByCourse]。
    _entryQueryByCourse[course.key] = query;
    return _workListOf(session, course, query);
  }

  /// 用给定签名取作业列表（[worksOf] 的快路径与完整路径都走它）。
  Future<List<ChaoxingWork>> _workListOf(
    ChaoxingSession session,
    ChaoxingCourse course,
    String query,
  ) async {

    // ⚠ query 原样拼进 URL（`enc`/`openc` 已是 URL 安全值）：走 `queryParameters`
    // 会被再编码一次，签名对不上会直接拿不到列表。
    final list = await _http.get(
      'https://${ChaoxingEndpoints.moocHost}'
      '${ChaoxingEndpoints.moocWorkListPath}?$query',
      jar: session.jar,
      referer:
          'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCourseMiddlePath}',
      followRedirects: true,
      throttle: true,
    );
    final html = _body(list);
    ChaoxingHttpClient.ensureUsable(list, html);

    // 顺手记下**做题页模板里那对签名**（见 [_paperSignsByCourse] 的警告：与入口 query 不同）。
    final signs = chaoxingWorkPaperSigns(html);
    if (signs != null) _paperSignsByCourse[course.key] = signs;

    if (chaoxingWorkPageIsEmpty(html)) return const [];
    final works = parseChaoxingWorks(
      html,
      courseId: course.courseId,
      courseName: course.name,
    );
    if (works.isEmpty) {
      throw ChaoxingPageException(
        '课程 ${course.key} 的作业页解析不出任何条目、也没写「暂无内容」'
        '（页面 ${html.length} B）——多半是取到了验证页',
      );
    }
    return works;
  }

  /// **提交 / 暂存作业**（2026-10-17 · 本模块**唯一**的写操作，抓包实证见接口档 §12.9）。
  ///
  /// ⚠ 两个端点**只允许这两个**（源码守卫钉着；字面量唯一出处 =
  /// `domain/chaoxing_work_submit.dart` 的 `buildChaoxingWorkSubmitRequest`）：
  /// - `draft: true` → 暂存端点（`pyFlag=1`，`saveStatus=1`，**不正式提交**）
  /// - `draft: false` → 提交端点（`pyFlag=3`，**不可撤回**）
  ///
  /// 请求体 = 做题页 `<form id="form1">` 的隐藏域 + 每题作答（见
  /// `buildChaoxingWorkSubmitRequest`）。成功后学习通回 `{"msg":"success!","stuStatus":3,…}`。
  ///
  /// ⚠ **不重试**：非会话类错误一律原样抛出 —— 提交不能自动重试（可能重复提交）。
  Future<ChaoxingWorkSubmitResult> submitWork(
    ChaoxingSession session, {
    required ChaoxingWorkSubmitRequest request,
    required String referer,
    void Function()? beforeSend,
  }) async {
    final response = await _http.post(
      'https://${ChaoxingEndpoints.moocHost}${request.urlPath}',
      jar: session.jar,
      form: request.body,
      referer: referer,
      throttle: true,
      beforeSend: beforeSend,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    final status = response.statusCode ?? 0;
    return ChaoxingWorkSubmitResult.fromJson(
      status >= 200 && status < 300 ? _tryJson(body) : null,
      draft: request.draft,
    );
  }

  /// 课程页的**学习记录**（页面壳 + 4 个真实统计请求）。
  ///
  /// 页面HTML里的数字是空占位，必须请求其脚本登记的 `/stat2/study-data/*`。
  /// 每个统计接口独立容错；四个接口均失败时抛错，绝不把静态HTML占位画成数据。
  Future<ChaoxingCourseStudy> courseStudy(
    ChaoxingSession session,
    ChaoxingCourse course,
  ) async {
    var stuenc = _stuencByCourse[course.courseId] ?? '';
    var stuencRequests = 0;
    if (stuenc.isEmpty) {
      await courseProgress(session, course);
      stuenc = _stuencByCourse[course.courseId] ?? '';
      stuencRequests = 1;
    }
    final t = DateTime.now().millisecondsSinceEpoch;
    final page = await _http.get(
      'https://${ChaoxingEndpoints.studyRecordHost}'
      '${ChaoxingEndpoints.studyRecordPath}'
      '?courseid=${course.courseId}&clazzid=${course.classId}'
      '&cpi=${course.cpi}&ut=s&t=$t&stuenc=$stuenc',
      jar: session.jar,
      referer: 'https://${ChaoxingEndpoints.mooc2AnsHost}/mooc2-ans/mycourse/stu',
      followRedirects: true,
      throttle: true,
    );
    final pageBody = _body(page);
    ChaoxingHttpClient.ensureUsable(page, pageBody);
    final pageReferer = page.realUri.toString();
    final ctx = parseChaoxingStudyContext(pageBody);

    var requests = 1 + stuencRequests;
    final cards = <ChaoxingStudyCard>[];
    final unavailableCards = <ChaoxingUnavailableStudyCard>[];
    if (ctx.usable) {
      final common = {
        'clazzid': course.classId,
        'courseid': course.courseId,
        'cpi': course.cpi,
        'ut': 's',
        'pEnc': ctx.pEnc,
      };
      final contextPath = _studyContextPath(ctx.contextPath);
      final base = 'https://${ChaoxingEndpoints.studyRecordHost}$contextPath';
      final q = common.entries.map((e) => '${e.key}=${e.value}').join('&');
      // Each card is independent; session expiry/challenge still abort the course read.
      for (final spec in const [
        (name: 'job', card: ChaoxingUnavailableStudyCard('chapter-tasks', '章节任务点')),
        (name: 'weekPv', card: ChaoxingUnavailableStudyCard('online-study', '在线学习')),
        (name: 'point', card: ChaoxingUnavailableStudyCard('course-points', '课程积分')),
        (name: 'sign', card: ChaoxingUnavailableStudyCard('attendance', '签到')),
      ]) {
        ChaoxingStudyCard? card;
        try {
          final url = '$base/study-data/${spec.name}';
          final r = switch (spec.name) {
            'point' || 'sign' => await _http.post(
              url, jar: session.jar, form: common, referer: pageReferer,
              throttle: true,
            ),
            _ => await _http.get(
              '$url?$q', jar: session.jar,
              referer: pageReferer, followRedirects: true, throttle: true,
            ),
          };
          requests++;
          final body = _body(r);
          ChaoxingHttpClient.ensureUsable(r, body);
          final status = r.statusCode ?? 0;
          if (status >= 200 && status < 300) {
            final json = _tryJson(body);
            card = spec.name == 'weekPv'
                ? chaoxingStudyWeekPvCard(json, title: spec.card.title)
                : chaoxingStudyCardFromJson(spec.card.title, json: json);
          }
        } on ChaoxingChallengedException {
          rethrow;
        } on ChaoxingSessionExpiredException {
          rethrow;
        } on ChaoxingSessionException {
          // Only this card is unavailable; other cards may still have data.
        }
        if (card == null) {
          unavailableCards.add(spec.card);
        } else {
          cards.add(card);
        }
      }
    }

    if (cards.isEmpty) {
      throw ChaoxingPageException(
        '学习记录统计接口没有返回可用数据，页面空占位不作为学习数据',
      );
    }
    return ChaoxingCourseStudy(
      courseId: course.courseId,
      headerText: parseChaoxingCourseStudy(pageBody).headerText,
      cards: cards,
      unavailableCards: List.unmodifiable(unavailableCards),
      remindText: ctx.remindText,
      requests: requests,
    );
  }

  /// 课程页的**资料清单**（**1 个请求**，HTML 表格，服务端渲染）。
  ///
  /// `GET /mooc2-ans/coursedata/stu-datalist?courseid=&clazzid=&cpi=&ut=s` →
  /// 表头 `dataHead_*` + 行 `ul.dataBody_td`（文件名 / 大小 / 上传者 / 时间 / 类型图标）。
  /// ⚠ 只读：页面里的「移动 / 删除」（`popMove*`）对应的接口**永不调用**。
  Future<ChaoxingCourseMaterial> courseMaterial(
    ChaoxingSession session,
    ChaoxingCourse course, {
    ChaoxingCourseMaterial? current,
    ChaoxingMaterialRow? folder,
  }) async {
    if ((current == null) != (folder == null) ||
        (folder != null && !folder.canOpenFolder)) {
      throw ChaoxingPageException('资料目录参数无效');
    }
    final uri = folder == null
        ? Uri.https(ChaoxingEndpoints.mooc2AnsHost,
            ChaoxingEndpoints.moocMaterialPath, {
            'courseid': course.courseId,
            'clazzid': course.classId,
            'cpi': course.cpi,
            'ut': 's',
          })
        : Uri.https(ChaoxingEndpoints.mooc2AnsHost,
            ChaoxingEndpoints.moocMaterialPath, {
            'courseid': course.courseId,
            'dataName': folder.name,
            'dataId': folder.dataId,
            'type': '1',
            'parent': current!.parentIds.join(','),
            'flag': '0',
            'clazzid': course.classId,
            'enc': current.enc,
            'ut': 's',
            'cpi': course.cpi,
            't': current.timeToken,
            'microTopicId': current.microTopicId,
          });
    final response = await _http.get(
      uri.toString(),
      jar: session.jar,
      referer: current?.pageUrl.isNotEmpty == true
          ? current!.pageUrl
          : 'https://${ChaoxingEndpoints.mooc2AnsHost}/mooc2-ans/mycourse/stu',
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    if (response.statusCode != 200) {
      throw ChaoxingSessionException('学习通课程资料请求失败');
    }
    try {
      return parseChaoxingCourseMaterial(
        body, courseId: course.courseId, pageUrl: response.realUri.toString());
    } on FormatException catch (error) {
      throw ChaoxingSessionException(error.message);
    }
  }

  Future<ChaoxingAttachmentFile> downloadCourseMaterial(
    ChaoxingSession session, {
    required ChaoxingCourse course,
    required ChaoxingCourseMaterial material,
    required ChaoxingMaterialRow row,
  }) async {
    if (!row.canDownload) {
      throw ChaoxingPageException('该课程资料不允许下载或缺少资料标识');
    }
    final uri = Uri.https(ChaoxingEndpoints.materialDownloadHost,
        ChaoxingEndpoints.materialDownloadPath, {
      'dataId': row.dataId,
      'classId': course.classId,
      'cpi': course.cpi,
      'courseId': course.courseId,
      'ut': 's',
    });
    final referer = material.pageUrl.isNotEmpty
        ? material.pageUrl
        : 'https://${ChaoxingEndpoints.mooc2AnsHost}${ChaoxingEndpoints.moocMaterialPath}';
    return await ChaoxingAttachmentDownloader(_http).download(
      session: session,
      url: uri.toString(),
      fileName: row.name,
      referer: referer,
      allowTrustedChaoxingCookie: true,
    );
  }

  /// Download one numbered page from a slide reader through the normal
  /// Chaoxing attachment trust checks and current session cookie jar.
  Future<ChaoxingAttachmentFile> downloadTeachingMaterialPage(
    ChaoxingSession session, {
    required String url,
    required String referer,
    required int pageNumber,
  }) => ChaoxingAttachmentDownloader(_http).download(
    session: session,
    url: url,
    fileName: 'teaching-page-$pageNumber.png',
    referer: referer,
    allowTrustedChaoxingCookie: true,
  );

  /// 课程页的**章节与任务点进度**（**1 个请求**，HTML，服务端渲染）。
  ///
  /// 2026-10-17 立：用户给了「每个课程都有的那个页面」（mooc2 课程页壳），从它页内登记的
  /// 10 个 tab 里挑了「章节」这条 —— 它给出的「已完成任务点 X/Y + 每节 N 个待完成任务点」
  /// 正好解释**作业为什么被门控**（`/work/isExpire` 的「章节任务点未完成 N%」）。
  ///
  /// ⚠ 实测这一页**一次只返回一章**（带 `searchKeyFlag=1` 也一样）；
  /// ⚠ **不需要 `enc`**（带 `courseid/clazzid/cpi/ut=s` 就够）。
  Future<ChaoxingCourseProgress> courseProgress(
    ChaoxingSession session,
    ChaoxingCourse course,
  ) async {
    final response = await _http.get(
      'https://${ChaoxingEndpoints.mooc2AnsHost}${ChaoxingEndpoints.moocChapterPath}'
      '?courseid=${course.courseId}&clazzid=${course.classId}'
      '&cpi=${course.cpi}&ut=s&searchKeyFlag=1',
      jar: session.jar,
      referer: 'https://${ChaoxingEndpoints.mooc2AnsHost}/mooc2-ans/mycourse/stu',
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    // 顺手记下这一页的 `#enc`（学习记录的 `stuenc` 要用它，见 [_stuencByCourse]）。
    final enc = RegExp(r'id="enc"[^>]*value="([^"]+)"').firstMatch(body)?.group(1);
    if (enc != null && enc.isNotEmpty) {
      _stuencByCourse[course.courseId] = enc;
    }
    return parseChaoxingCourseProgress(
      body,
      courseId: course.courseId,
      courseName: course.name,
    );
  }

  /// 作业「能不能做」+ 做题页要的 `standardEnc`（**1 个请求**，JSON）。
  ///
  /// 2026-10-17 从作业列表页的 JS 里挖出来（原页面点作业时先打它）：
  /// `GET /mooc-ans/work/isExpire?classId=&workRelationId=&cpi=&courseId=`
  /// → `{"status":0|1,"standardEnc":"…","finishStandard":N,"notShowLastAnswer":0}`。
  ///
  /// ⚠ **这是唯一判据**：`status == 1`（章节任务点没达标）时服务端**不给 `standardEnc`**，
  /// 做题页 URL 就拼不出来 —— 硬打只会拿到一张 1150 B 的门控页（实测）。
  Future<ChaoxingWorkGate> workGate(
    ChaoxingSession session, {
    required ChaoxingCourse course,
    required String workId,
  }) async {
    final response = await _http.get(
      'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocWorkGatePath}',
      jar: session.jar,
      query: {
        'classId': course.classId,
        'workRelationId': workId,
        'cpi': course.cpi,
        'courseId': course.courseId,
      },
      referer:
          'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocWorkListPath}',
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    // 故意**不抛**「解析不出」：门控与「没任务点要求」都是正常业务态，
    // 解析不出时按「不能做」处理（界面据此如实说，而不是报错）。
    return parseChaoxingWorkGate(_tryJson(body));
  }

  /// 作业**做题页**（题干在这里；缓存命中 2 个请求，冷启动最多 4 个）。
  ///
  /// 只读：拿到 HTML 解析题干/附件/我的作答，**绝不调用任何提交接口**。
  /// [work] 里的 [ChaoxingWork.answerId] / [ChaoxingWork.redit] 决定 `workAnswerId` 与 `reEdit`。
  Future<ChaoxingWorkPaper> workPaper(
    ChaoxingSession session, {
    required ChaoxingCourse course,
    required ChaoxingWork work,
  }) async {
    final gate = await workGate(
      session,
      course: course,
      workId: work.workId,
    );
    if (!gate.open) return ChaoxingWorkPaper.blocked(gate);

    var query = _entryQueryByCourse[course.key] ?? '';
    if (query.isEmpty) {
      final middle = await _http.get(
        'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCourseMiddlePath}',
        jar: session.jar,
        query: {
          'courseid': course.courseId,
          'clazzid': course.classId,
          'vc': '1',
          'cpi': course.cpi,
        },
        referer:
            'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCoursesPath}',
        followRedirects: true,
        throttle: true,
      );
      final middleBody = _body(middle);
      ChaoxingHttpClient.ensureUsable(middle, middleBody);
      query = chaoxingWorkEntryQuery(middleBody) ?? '';
      if (query.isNotEmpty) _entryQueryByCourse[course.key] = query;
    }
    if (query.isEmpty) {
      throw ChaoxingPageException(
        '课程 ${course.key} 的课程页里没有可用的作业入口签名'
        '（无法安全请求作业内容）',
      );
    }
    var signs = _paperSignsByCourse[course.key];
    if (signs == null) {
      // 课程入口 query 的 enc/openc 与做题页模板签名不同。冷启动时内存缓存为空，
      // 因此先请求作业列表页，从模板中提取做题页真正认可的签名。
      final list = await _http.get(
        'https://${ChaoxingEndpoints.moocHost}'
        '${ChaoxingEndpoints.moocWorkListPath}?$query',
        jar: session.jar,
        referer:
            'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCourseMiddlePath}',
        followRedirects: true,
        throttle: true,
      );
      final listBody = _body(list);
      ChaoxingHttpClient.ensureUsable(list, listBody);
      signs = chaoxingWorkPaperSigns(listBody);
      if (signs == null) {
        throw ChaoxingPageException(
          '作业列表页里找不到做题页签名（页面 ${listBody.length} B）'
          '——本次没有用可能错误的课程入口签名继续请求',
        );
      }
      _paperSignsByCourse[course.key] = signs;
    }
    // 做题页认的是**列表页模板里**那对签名，不能回落到课程入口 query。
    final enc = signs.enc;
    final openc = signs.openc;

    // ⚠ query **原样拼进 URL**（与 worksOf 同一口径）：走 `queryParameters` 会被 dio
    // 再编码一次，签名就对不上了（实测拿错 enc 会被回一张 2332 B 的拒页）。
    final rawQuery = [
      'courseId=${course.courseId}',
      'classId=${course.classId}',
      'workId=${work.workId}',
      'workAnswerId=${work.answerId.isEmpty ? '0' : work.answerId}',
      'isdisplaytable=2',
      'mooc=1',
      'enc=$enc',
      'workSystem=0',
      'cpi=${course.cpi}',
      'openc=$openc',
      'standardEnc=${gate.standardEnc}',
      if (work.redit == '1') 'reEdit=1',
    ].join('&');

    final response = await _http.get(
      'https://${ChaoxingEndpoints.moocHost}'
      '${ChaoxingEndpoints.moocWorkPaperPath}?$rawQuery',
      jar: session.jar,
      referer:
          'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocWorkListPath}',
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    final paper = parseChaoxingWorkPaper(
      body,
      gate: gate,
      baseUrl: response.realUri.toString(),
    );
    if (!paper.hasQuestions) {
      throw ChaoxingPageException(
        '这份作业的做题页里解析不出题目（页面 ${body.length} B）——'
        '多半是门控页或页面结构变了；本次查看作废',
      );
    }
    // 记下做题页 URL：提交时要当 Referer（抓包实测原页面就是这么发的）。
    return ChaoxingWorkPaper(
      title: paper.title,
      scoreText: paper.scoreText,
      questions: paper.questions,
      attachments: paper.attachments,
      attachmentFiles: paper.attachmentFiles,
      gate: paper.gate,
      formFields: paper.formFields,
      answerUrlDraft: paper.answerUrlDraft,
      answerUrlSubmit: paper.answerUrlSubmit,
      pageUrl: 'https://${ChaoxingEndpoints.moocHost}'
          '${ChaoxingEndpoints.moocWorkPaperPath}?$rawQuery',
    );
  }

  /// 用户点击时下载作业题页附件；严格按HTTPS受信任域名校验并使用当前登录Cookie。
  Future<ChaoxingAttachmentFile> downloadWorkAttachment(
    ChaoxingSession session, {
    required ChaoxingWorkAttachment attachment,
    required String referer,
  }) => ChaoxingAttachmentDownloader(_http).download(
    session: session,
    url: attachment.url,
    fileName: attachment.name,
    referer: referer,
    allowTrustedChaoxingCookie: true,
  );

  static String _studyContextPath(String value) {
    final path = value.trim();
    if (path.isEmpty || path == '/') return '/stat2';
    if (!path.startsWith('/') || path.startsWith('//') ||
        path.split('/').any((part) => part == '..') ||
        path.contains('\\') || path.contains('?') || path.contains('#')) {
      throw ChaoxingPageException('学习记录页面返回了无效上下文路径');
    }
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  /// 尽力解析 JSON（不是 JSON 就返回 null，由调用方按「不能做」处理）。
  static Object? _tryJson(String body) {
    final t = body.trim();
    if (!t.startsWith('{') && !t.startsWith('[')) return null;
    try {
      return jsonDecode(t);
    } catch (_) {
      return null;
    }
  }

  static String _body(Response<dynamic> response) =>
      response.data?.toString() ?? '';
}
