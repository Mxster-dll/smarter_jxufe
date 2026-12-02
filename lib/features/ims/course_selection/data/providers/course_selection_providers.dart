/// 教务「选课」的 providers —— 数据源 / 仓库 / 各查询与写操作。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_session_provider.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_repository.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart' show SelectionChannel;
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_write_check.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// GUI 跟踪账号，选课仓库与 CLI 共享内核装配。
final courseSelectionRepositoryProvider =
    FutureProvider<CourseSelectionRepository>((ref) {
      final session = ref.watch(imsSessionProvider);
      return AppKernel.instance.courseSelectionRepository(
        account: session.account,
      );
    });

/// 选课请求里的学号 `xh` —— **优先用教务选课模块自己给的值**
/// （`getWsxkTimeRange.action` 响应里的 `xh`）。
///
/// ⚠ 2026-09-15 实测（用户点「选择」→「当前选课操作的用户不是选课学生本人！」）：
/// - 教务选课页的 `xh` 输入框由 `getWsxkTimeRange` 的 `xh` 字段填充，提交时原样回传
///   （`wsxk.zx_promt.jsp` 的提交 JS 只做「serialize → 去掉 electiveCourseForm.
///   前缀 → `getEncParams`」，**没有第二层加密**；被注释掉的 RSA/DES 两种方式已废弃），
///   本机该值 = `201600000000`（= 学籍 `<xh>` = `serialNo`）；
/// - **写操作**（`saveElectiveCourse.action`）拿表单里的 `xh` 与「本人」比对 →
///   传学籍 `<yhxh>`（旧 getter 取的那个 `2000000000`）会被拒；
/// - **只读端点对此完全不敏感**（实测：`isSelectableSkbjdm` / 确认页 / 额度 /
///   课表接口，传 `<xh>`、`<yhxh>`、空串结果逐字节一致），所以只有提交会暴露差异。
///
/// 因此这里以「教务给的值」为准，取不到才回退学籍。
final selectionStudentIdProvider = FutureProvider<String>((ref) async {
  final account = ref.watch(imsSessionProvider).account;
  final session = await ref.watch(
    selectionSessionProvider(SelectionChannel.plan).future,
  );
  return (await AppKernel.instance.courseSelectionApplication(
    account: account,
  )).studentId(session);
});

/// 当前学生姓名（退选表单要回传 `zymc` 之外的展示信息，可空）。
final selectionStudentNameProvider = FutureProvider<String>((ref) async {
  final repository = await ref.watch(studentInfoRepositoryProvider.future);
  return repository.getCachedStudentInfo().fold((_) => '', (info) {
    return info?.name ?? '';
  });
});

/// 选课会话元信息（轮次 / 时间区段 / 课程范围 / 学籍年级专业）。
final selectionSessionProvider =
    FutureProvider.family<SelectionSession, SelectionChannel>((
      ref,
      channel,
    ) async {
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).session(channel);
    });

/// 已选学分 / 门数额度。
final selectionQuotaProvider =
    FutureProvider.family<SelectionQuota, SelectionChannel>((
      ref,
      channel,
    ) async {
      final session = await ref.watch(selectionSessionProvider(channel).future);
      final account = ref.watch(imsSessionProvider).account;
      return await (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).quota(session) ?? SelectionQuota.empty;
    });

/// 课程范围下拉（`MsKcfw`）。
///
/// ⚠️ 原页面 `wsxk.zx.html` 里这一项的**最终选项**不是这个下拉，而是
/// `getWsxkTimeRange` 返回的 `kcfw`/`kcfwmc`（页面 `$("kcfw").length=0` 后重建）
/// → 界面层优先用 `SelectionSession.scopeCodes/scopeNames`，取不到才回退到这里。
final selectionScopeOptionsProvider =
    FutureProvider.family<List<CourseScope>, SelectionChannel>((
      ref,
      channel,
    ) async {
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).scopes(channel);
    });

/// 院(系)/部下拉（原页面 `sel_yxb` ← `MsDepartmentYXB`；只在「跨学期」范围显示）。
final selectionDepartmentOptionsProvider =
    FutureProvider.family<List<CourseScope>, SelectionChannel>((
      ref,
      channel,
    ) async {
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).departments();
    });

/// 年级/专业下拉（原页面 `njzy` ← `STUD_preElcGradeSpecialty` 级联）。
///
/// 实测：没有学生上下文时该端点回空 `<root></root>`（选项为空），
/// 界面按「无选项」处理即可 —— 「跨学期」范围下若为空，点「检索」会像原页面
/// 一样提示「需选定年级/专业！」。
final selectionGradeMajorOptionsProvider =
    FutureProvider.family<List<CourseScope>, GradeMajorQuery>((
      ref,
      query,
    ) async {
      final session = await ref.watch(
        selectionSessionProvider(query.channel).future,
      );
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).gradeMajors(
        session: session,
        query: query,
      );
    });

/// 可选课程列表。
final optionalCoursesProvider =
    FutureProvider.family<
      ({List<OptionalCourse> courses, int? total}),
      OptionalCourseQuery
    >((ref, query) async {
      final session = await ref.watch(
        selectionSessionProvider(query.channel).future,
      );
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).optionalCourses(
        session: session,
        query: query,
      );
    });

/// 某门课的教学班列表（选课确认用）。
final courseSectionsProvider =
    FutureProvider.family<List<CourseSection>, CourseSectionQuery>((
      ref,
      query,
    ) async {
      final session = await ref.watch(
        selectionSessionProvider(query.channel).future,
      );
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).sections(
        session: session,
        query: query,
      );
    });

/// 本学期选课结果（服务端渲染页）。
final selectionResultProvider = FutureProvider<SelectionResult>((ref) async {
  final account = ref.watch(imsSessionProvider).account;
  return (await AppKernel.instance.courseSelectionApplication(
    account: account,
  )).result();
});

/// 入学以来正选结果。
final allSelectionResultProvider = FutureProvider<SelectionResult>((ref) async {
  final account = ref.watch(imsSessionProvider).account;
  final session = await ref.watch(
    selectionSessionProvider(SelectionChannel.plan).future,
  );
  return await (await AppKernel.instance.courseSelectionApplication(
    account: account,
  )).history(planSession: session) ?? SelectionResult.empty;
});

/// 被取消课程。
final cancelledCoursesProvider = FutureProvider<List<CancelledCourse>>((
  ref,
) async {
  final account = ref.watch(imsSessionProvider).account;
  return (await AppKernel.instance.courseSelectionApplication(
    account: account,
  )).cancelledCourses();
});

/// 查询课表（`tableId=5327042` 的通用列表行）。
final selectionTimetableProvider =
    FutureProvider.family<
      ({List<Map<String, String>> rows, int? total}),
      SelectionChannel
    >((ref, channel) async {
      final session = await ref.watch(selectionSessionProvider(channel).future);
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).timetable(session: session);
    });

/// 申请扩容列表（`tableId=5929098`）。
final selectionExpandProvider =
    FutureProvider.family<
      ({List<Map<String, String>> rows, int? total}),
      SelectionChannel
    >((ref, channel) async {
      final session = await ref.watch(selectionSessionProvider(channel).future);
      final account = ref.watch(imsSessionProvider).account;
      return (await AppKernel.instance.courseSelectionApplication(
        account: account,
      )).expansion(session: session);
    });

/// 写操作门面（提交选课 / 退选），成功后自动刷新相关列表。
final courseSelectionActionsProvider = Provider<CourseSelectionActions>(
  (ref) => CourseSelectionActions(ref),
);

class CourseSelectionActions {
  CourseSelectionActions(this._ref);

  final Ref _ref;

  /// 提交与对账由共享用例负责，GUI 只绑定已确认的账号并刷新列表。
  Future<SelectionSubmitOutcome> submitAndVerify({
    required OptionalCourseQuery query,
    required SelectionSession confirmedSession,
    required String expectedAccount,
    required OptionalCourse course,
    required CourseSection section,
    required bool buyBook,
    required bool isCx,
    required bool isYxtj,
    required bool allowTimeConflict,
  }) async {
    void checkAccount() {
      if (expectedAccount.isEmpty ||
          _ref.read(imsSessionProvider).account != expectedAccount) {
        throw StateError('账号已变化，请重新确认选课。');
      }
    }

    try {
      checkAccount();
      final application = await AppKernel.instance.courseSelectionApplication(
        account: expectedAccount,
      );
      return await application.submitChecked(
        query: query,
        expectedTerm: confirmedSession.xnxqDesc.trim(),
        expectedRound: confirmedSession.lcid,
        internalCode: course.internalCode,
        courseCode: course.courseCode,
        courseName: course.name,
        classCode: section.classCode,
        buyBook: buyBook,
        isCx: isCx,
        isYxtj: isYxtj,
        allowTimeConflict: allowTimeConflict,
        beforeSend: checkAccount,
      );
    } finally {
      _invalidateAfterWrite();
    }
  }

  /// 退选确认弹窗只读，核对不过就让界面刷新列表。
  Future<SelectionCancelPreparation> prepareCancel({
    required String itemCode,
    required String courseName,
  }) async {
    final account = _ref.read(imsSessionProvider).account;
    try {
      final application = await AppKernel.instance.courseSelectionApplication(
        account: account,
      );
      final result = await application.prepareCancel(
        itemCode: itemCode,
        courseName: courseName,
      );
      if (!result.ok) _invalidateAfterWrite();
      return result;
    } catch (_) {
      _invalidateAfterWrite();
      rethrow;
    }
  }

  /// 再次核对后提交，任何结果都刷新关联的界面数据。
  Future<SelectionCancelOutcome> cancelChecked({
    required String itemCode,
    required String courseName,
    required String expectedTerm,
    required String expectedAccount,
  }) async {
    void checkAccount() {
      if (expectedAccount.isEmpty ||
          _ref.read(imsSessionProvider).account != expectedAccount) {
        throw StateError('账号已变化，请重新确认退选。');
      }
    }

    try {
      checkAccount();
      final application = await AppKernel.instance.courseSelectionApplication(
        account: expectedAccount,
      );
      return await application.cancelChecked(
        itemCode: itemCode,
        courseName: courseName,
        expectedTerm: expectedTerm,
        beforeSend: checkAccount,
      );
    } finally {
      _invalidateAfterWrite();
    }
  }

  void _invalidateAfterWrite() {
    _ref.invalidate(selectionResultProvider);
    _ref.invalidate(allSelectionResultProvider);
    _ref.invalidate(selectionQuotaProvider);
    _ref.invalidate(optionalCoursesProvider);
    _ref.invalidate(cancelledCoursesProvider);
  }
}
