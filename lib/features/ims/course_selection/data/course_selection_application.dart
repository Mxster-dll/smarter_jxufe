/// GUI 与 CLI 共用的选课用例。
///
/// 负责把账号、选课会话与本人学号组合成可复用的查询流程；调用方只负责
/// 生命周期适配或参数/输出投影。写入结果由最新教务列表对账。
library;

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_repository.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart'
    show CourseSection, SelectionReportException;
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_queries.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_write_check.dart';

typedef CourseSelectionStudentIdResolver =
    Future<String> Function(SelectionSession session);

/// 缺少查询前提，不等于教务返回了空列表。
class SelectionQueryUnavailable extends AppException {
  const SelectionQueryUnavailable.invalidSession()
      : missingStudentId = false,
        super('未取得有效的选课轮次信息。');

  const SelectionQueryUnavailable.noStudentId()
      : missingStudentId = true,
        super('未找到本账号的教务学号，请先同步学籍信息。');

  final bool missingStudentId;
}

class SelectionSubmitOutcome {
  const SelectionSubmitOutcome({
    required this.message,
    this.writeAttempted = false,
    this.freshReadFailed = false,
    this.check,
  });

  final String message;
  final bool writeAttempted;
  final bool freshReadFailed;
  final SelectionSubmitCheck? check;
}

typedef _VerifiedSubmitTarget = ({
  SelectionSession session,
  String studentId,
  String scope,
  OptionalCourse course,
  CourseSection section,
});

/// Fresh selection details for confirmation, without internal identifiers.
/// Submit always prepares again and checks the confirmed round reference.
class SelectionSubmitPreparation {
  const SelectionSubmitPreparation._rejected(this.message, {this.freshReadFailed = false})
      : _target = null;
  const SelectionSubmitPreparation._verified(this._target)
      : message = '', freshReadFailed = false;

  final _VerifiedSubmitTarget? _target;
  final String message;
  final bool freshReadFailed;

  OptionalCourse? get course => _target?.course;
  CourseSection? get section => _target?.section;
  String? get termLabel => _target?.session.xnxqDesc.trim();
  String? get roundName => _target?.session.lcmc;
  String? get roundRef => _target?.session.roundRef;
  String? get scope => _target?.scope;
}

class CourseSelectionApplication {
  const CourseSelectionApplication({
    required CourseSelectionRepository repository,
    required CourseSelectionStudentIdResolver resolveStudentId,
    required Future<String> Function() resolveRegisteredStudentId,
  }) : _repository = repository,
       _resolveStudentId = resolveStudentId,
       _resolveRegisteredStudentId = resolveRegisteredStudentId;

  final CourseSelectionRepository _repository;
  final CourseSelectionStudentIdResolver _resolveStudentId;
  final Future<String> Function() _resolveRegisteredStudentId;

  Future<SelectionSession> session(SelectionChannel channel) =>
      _repository.fetchSession(channel);

  Future<String> studentId(SelectionSession session) =>
      _resolveStudentId(session);

  Future<SelectionResult> result() => _repository.fetchResult();

  /// Read-only identity and window check; does not call the school's precheck
  /// or send a selection request. The result is not permission to submit.
  Future<SelectionSubmitPreparation> prepareSubmit({
    required OptionalCourseQuery query,
    required String expectedTerm,
    String? expectedRoundRef,
    required String internalCode,
    required String courseCode,
    required String courseName,
    required String classCode,
  }) async {
    final current = await session(query.channel);
    final roundRef = current.roundRef;
    if (!current.open || current.xnxqDesc.trim() != expectedTerm ||
        roundRef == null ||
        (expectedRoundRef != null && roundRef != expectedRoundRef)) {
      return const SelectionSubmitPreparation._rejected(
        '选课窗口未开放，或当前学期/轮次与确认时不一致，未发送选课请求。',
      );
    }
    final id = await _resolveRegisteredStudentId();
    if (id.isEmpty) {
      return const SelectionSubmitPreparation._rejected(
        '没有本账号的教务学籍序号，请先同步学籍信息；未发送选课请求。',
      );
    }
    final scope = query.scope.isNotEmpty
        ? query.scope
        : current.scopeCodes.isEmpty ? 'zxbnj' : current.scopeCodes.first;
    if (current.scopeCodes.isNotEmpty && !current.scopeCodes.contains(scope)) {
      return const SelectionSubmitPreparation._rejected('当前轮次不提供已指定的课程范围，未发送选课请求。');
    }
    final options = await _repository.fetchOptionalCourses(
      session: current,
      studentId: id,
      query: query.copyWith(scope: scope, keyword: courseName, onlyWithVacancy: false),
    );
    final matching = options.courses.where((course) => course.internalCode == internalCode).toList();
    if (matching.length != 1 || matching.single.courseCode != courseCode ||
        matching.single.name != courseName) {
      return const SelectionSubmitPreparation._rejected(
        '最新可选课程中未能唯一核对课程代码和名称，未发送选课请求。',
      );
    }
    final course = matching.single;
    final List<CourseSection> sections;
    try {
      sections = await _repository.fetchSections(
        session: current,
        studentId: id,
        query: CourseSectionQuery(
          channel: query.channel,
          internalCode: internalCode,
          courseName: courseName,
          scope: scope,
        ),
      );
    } on SelectionReportException catch (error) {
      return SelectionSubmitPreparation._rejected(
        '${error.message} 未发送选课请求。',
        freshReadFailed: true,
      );
    }
    final matchingSections = sections.where((section) => section.classCode == classCode).toList();
    if (classCode.isEmpty || matchingSections.length != 1 ||
        matchingSections.single.classGroupCode.isEmpty) {
      return const SelectionSubmitPreparation._rejected(
        '最新教学班列表中未能唯一核对目标班级，未发送选课请求。',
      );
    }
    final before = await _readVerificationResult();
    if (before == null || before.termLabel != expectedTerm) {
      return SelectionSubmitPreparation._rejected(
        '无法核对当前学期的完整选课结果，未发送选课请求。',
        freshReadFailed: before == null,
      );
    }
    if (before.courses.any((row) => row.courseCode == courseCode && !row.dropped)) {
      return const SelectionSubmitPreparation._rejected(
        '选课结果已列出这门课；本命令不会重复提交或自动换班。',
      );
    }
    return SelectionSubmitPreparation._verified((
      session: current, studentId: id, scope: scope,
      course: course, section: matchingSections.single,
    ));
  }

  /// Re-resolve the displayed target and submit it once. A receipt (even a
  /// failure receipt) is not evidence of what the portal actually recorded.
  Future<SelectionSubmitOutcome> submitChecked({
    required OptionalCourseQuery query,
    required String expectedTerm,
    required String expectedRoundRef,
    required String internalCode,
    required String courseCode,
    required String courseName,
    required String classCode,
    required bool buyBook,
    bool isCx = false,
    bool isYxtj = false,
    bool allowTimeConflict = false,
    void Function()? beforeSend,
  }) async {
    final preparation = await prepareSubmit(
      query: query, expectedTerm: expectedTerm, expectedRoundRef: expectedRoundRef,
      internalCode: internalCode, courseCode: courseCode, courseName: courseName,
      classCode: classCode,
    );
    final target = preparation._target;
    if (target == null) {
      return SelectionSubmitOutcome(
        message: preparation.message, freshReadFailed: preparation.freshReadFailed,
      );
    }
    final (session: current, studentId: id, :scope, :course, :section) = target;
    final allowed = await _repository.checkSelectable(
      session: current,
      studentId: id,
      internalCode: internalCode,
    );
    if (!allowed.ok) {
      return SelectionSubmitOutcome(
        freshReadFailed: identical(allowed, SelectionWriteResult.networkFailure),
        message: allowed.message.isEmpty ? '教务预检未通过，未发送选课请求。' : allowed.message,
      );
    }

    var sent = false;
    try {
      await _repository.submit(
        session: current,
        studentId: id,
        internalCode: internalCode,
        section: section,
        credits: course.credits?.toStringAsFixed(1) ?? '',
        nj: current.nj,
        zydm: current.zydm,
        kclb1: course.kclb1,
        kclb2: course.kclb2,
        kclb3: course.kclb3,
        khfs: course.examMode,
        buyBook: buyBook,
        isCx: isCx,
        isYxtj: isYxtj,
        allowTimeConflict: allowTimeConflict,
        scope: scope,
        beforeSend: () {
          beforeSend?.call();
          sent = true;
        },
      );
    } catch (_) {
      if (!sent) rethrow;
    }
    if (!sent) {
      return const SelectionSubmitOutcome(
        freshReadFailed: true,
        message: '无法准备教务选课请求，未提交。',
      );
    }
    final after = await _readVerificationResult();
    final check = after != null && after.termLabel == expectedTerm
        ? verifySubmission(after: after, courseCode: courseCode, courseName: courseName, classCode: classCode)
        : null;
    return SelectionSubmitOutcome(
      writeAttempted: true,
      check: check,
      message: check?.message ?? '选课请求可能已到达教务，但无法核对结果；请先查看选课结果，不要直接重试。',
    );
  }

  /// Read-only preflight for a GUI confirmation dialog.
  Future<SelectionCancelPreparation> prepareCancel({
    required String itemCode,
    required String courseName,
  }) async {
    final result = await _readVerificationResult();
    if (result == null) {
      return const SelectionCancelPreparation(
        fresh: null,
        readFailed: true,
        message: '无法读取最新选课结果，已阻止本次退选，请刷新后重试。',
      );
    }
    final check = checkFreshCancelTarget(
      fresh: result,
      itemCode: itemCode,
      courseName: courseName,
    );
    return SelectionCancelPreparation(
      fresh: check,
      message: check.message,
      termLabel: result.termLabel,
    );
  }

  /// Resolve the round first, re-read the target, send once, then reconcile
  /// against a complete report from the same term, even if the write threw.
  Future<SelectionCancelOutcome> cancelChecked({
    required String itemCode,
    required String courseName,
    required String expectedTerm,
    void Function()? beforeSend,
  }) async {
    final current = await session(SelectionChannel.plan);
    final id = current.open ? await studentId(current) : '';
    if (id.isEmpty || current.xn.isEmpty || current.xqM.isEmpty) {
      return const SelectionCancelOutcome(
        message: '没有可用的教务退选轮次或本人学号，未发送退选请求。',
      );
    }
    final before = await _readVerificationResult();
    if (before == null) {
      return const SelectionCancelOutcome(
        freshReadFailed: true,
        message: '无法读取最新选课结果，已阻止本次退选，请刷新后重试。',
      );
    }
    if (before.termLabel != expectedTerm ||
        before.termLabel != current.xnxqDesc.trim()) {
      return const SelectionCancelOutcome(
        message: '最新选课结果、当前轮次和确认的学期不一致，未发送退选请求。',
      );
    }
    final fresh = checkFreshCancelTarget(
      fresh: before,
      itemCode: itemCode,
      courseName: courseName,
    );
    if (!fresh.ok) {
      return SelectionCancelOutcome(fresh: fresh, message: fresh.message);
    }
    final targetCode = fresh.course!.itemCode;
    SelectionWriteResult? write;
    var sent = false;
    try {
      write = await _repository.cancel(
        studentId: id,
        xn: current.xn,
        xqM: current.xqM,
        nj: current.nj,
        zydm: current.zydm,
        zymc: current.zymc,
        itemCodes: [targetCode],
        withinWindow: true,
        beforeSend: () {
          beforeSend?.call();
          sent = true;
        },
      );
    } catch (_) {
      if (!sent) rethrow;
    }
    final after = await _readVerificationResult();
    final sameTerm = after != null && after.termLabel == before.termLabel;
    final check = sameTerm
        ? verifyCancellation(
            before: before,
            after: after,
            requestedItemCode: targetCode,
          )
        : null;
    return SelectionCancelOutcome(
      fresh: fresh,
      write: write,
      check: check,
      refreshed: sameTerm,
      writeAttempted: sent,
      message: selectionCancelMessage(
        fresh: fresh,
        write: write,
        check: check,
        refreshed: sameTerm,
        freshReadFailed: false,
        writeAttempted: sent,
      ),
    );
  }

  Future<SelectionResult?> _readVerificationResult() async {
    try {
      return await _repository.fetchResultForVerification();
    } catch (_) {
      return null;
    }
  }

  Future<SelectionResult> history({SelectionSession? planSession}) async {
    final session = planSession ?? await this.session(SelectionChannel.plan);
    final id = await studentId(session);
    if (id.isEmpty) throw const SelectionQueryUnavailable.noStudentId();
    return _repository.fetchAllResult(
      studentId: id,
      nj: session.nj,
      zydm: session.zydm,
    );
  }

  Future<List<CancelledCourse>> cancelledCourses() =>
      _repository.fetchCancelled();

  Future<SelectionQuota?> quota(SelectionSession session) async {
    if (!session.ok) return null;
    final id = await studentId(session);
    if (id.isEmpty) return null;
    return _repository.fetchQuota(session, id);
  }

  Future<List<CourseScope>> scopes(SelectionChannel channel) =>
      _repository.fetchScopes(channel);

  Future<List<CourseScope>> departments() => _repository.fetchDepartments();

  Future<List<CourseScope>> gradeMajors({
    required SelectionSession session,
    required GradeMajorQuery query,
  }) async {
    final id = await studentId(session);
    if (id.isEmpty) return const [];
    return _repository.fetchGradeMajors(
      session: session,
      studentId: id,
      query: query,
    );
  }

  Future<({List<OptionalCourse> courses, int? total})> optionalCourses({
    required SelectionSession session,
    required OptionalCourseQuery query,
  }) async {
    if (!session.ok) {
      return (courses: const <OptionalCourse>[], total: 0);
    }
    final id = await studentId(session);
    if (id.isEmpty) {
      return (courses: const <OptionalCourse>[], total: 0);
    }
    return _repository.fetchOptionalCourses(
      session: session,
      studentId: id,
      query: query,
    );
  }

  Future<List<CourseSection>> sections({
    required SelectionSession session,
    required CourseSectionQuery query,
  }) async {
    final id = await _requireStudentId(session);
    return _repository.fetchSections(
      session: session,
      studentId: id,
      query: query,
    );
  }

  Future<SelectionExtraRows> timetable({
    required SelectionSession session,
  }) async {
    final id = await _requireStudentId(session);
    final page = await _repository.fetchTimetable(
      session: session,
      studentId: id,
      gradeMajor: '${session.nj}/${session.zydm}',
    );
    return (
      rows: [
        for (final row in page.rows)
          SelectionExtraRow.fromCells(row, timetable: true),
      ],
      total: page.total,
    );
  }

  Future<SelectionExtraRows> expansion({
    required SelectionSession session,
  }) async {
    final id = await _requireStudentId(session);
    final page = await _repository.fetchExpand(
      session: session,
      studentId: id,
      gradeMajor: '${session.nj}/${session.zydm}',
    );
    return (
      rows: [
        for (final row in page.rows)
          SelectionExtraRow.fromCells(row, timetable: false),
      ],
      total: page.total,
    );
  }

  Future<String> _requireStudentId(SelectionSession session) async {
    if (!session.ok) throw const SelectionQueryUnavailable.invalidSession();
    final id = await studentId(session);
    if (id.isEmpty) throw const SelectionQueryUnavailable.noStudentId();
    return id;
  }
}
