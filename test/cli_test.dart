/// CLI 入口的守卫测试（2026-11-04 · CLI 第一批）。
///
/// 只跑本地路径和合成 HTTP 响应：不连接校园服务。覆盖三件事：
/// 1. 输出契约（JSON 信封的键、退出码）；
/// 2. 参数解析（`--k v` / `--k=v` / `--` / 子命令）；
/// 3. 未登录 / 未知命令 / 用法错误各自退出码不同（agent 靠它分流）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartz/dartz.dart' show Right;
import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:riverpod/riverpod.dart';

import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_capabilities.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/cli/commands/overview_commands.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';
import 'package:smarter_jxufe/features/aa/data/aa_providers.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_models.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_storage.dart';
import 'package:smarter_jxufe/features/ai/data/ai_chat_store.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_store.dart'
    show aiSettingsStoreProvider;
import 'package:smarter_jxufe/features/ai/data/ai_providers.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/home/data/home_grid_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/account_local_datasource.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_dependencies.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_state_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_local_datasource.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_record.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_standard.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_catalog.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_crypto.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_balance_application_service.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/features/ims/auth/data/datasource/ims_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_session_provider.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/assessment_method.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_nature.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/credit_hour.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_browse.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_report.dart';
import 'package:smarter_jxufe/features/ims/grades/presentation/grades_state.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/presentation/graduation_requirements_screen.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_store.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_time.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_application_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_local_datasource.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/features/materials/data/images_to_pdf.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/data/network_usage_snapshot.dart';
import 'package:smarter_jxufe/features/platform_guid/data/platform_guid_store.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/recommendation/data/recommendation_store.dart';
import 'package:smarter_jxufe/features/recommendation/domain/bonus_catalog.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_item.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/calendar_prefs_providers.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/providers/class_reminder_providers.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_calendar_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_providers.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_memo.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_models.dart';
import 'package:smarter_jxufe/features/site_nav/data/site_favorites.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_prefs.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/library_edu/data/providers/tsgxs_providers.dart'
    show tsgxsAnswerBankProvider;
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs.dart'
    show tsgxsExamPrefsProvider;
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_answer_bank.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart'
    show TsgxsAnswerMode, TsgxsBankEntry;
import 'package:smarter_jxufe/features/zongce/domain/zc_activity.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_engine.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';

class _SspTestAdapter implements HttpClientAdapter {
  _SspTestAdapter(this.respond, {this.encode, this.location, this.setCookie, this.statusCode = 200, this.statusFor, this.contentType = 'text/html; charset=utf-8', this.contentTypeFor});

  final FutureOr<String> Function(RequestOptions) respond;
  final List<int> Function(RequestOptions, String)? encode;
  final String? Function(RequestOptions)? location;
  final String? Function(RequestOptions)? setCookie;
  final int statusCode;
  final int Function(RequestOptions)? statusFor;
  final String contentType;
  final String Function(RequestOptions)? contentTypeFor;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    final body = await respond(options);
    final redirect = location?.call(options);
    final cookie = setCookie?.call(options);
    return ResponseBody.fromBytes(
      encode?.call(options, body) ?? utf8.encode(body),
      redirect == null ? (statusFor?.call(options) ?? statusCode) : 302,
      headers: {
        Headers.contentTypeHeader: [contentTypeFor?.call(options) ?? contentType],
        if (redirect != null) 'location': [redirect],
        if (cookie != null) 'set-cookie': [cookie],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _AiStreamTestAdapter implements HttpClientAdapter {
  _AiStreamTestAdapter(this.chunks);

  final Stream<Uint8List> Function() chunks;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody(chunks(), 200, headers: {
    Headers.contentTypeHeader: ['text/event-stream'],
  });

  @override
  void close({bool force = false}) {}
}

class _ElectricityTestAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  FutureOr<(int, Object)> Function()? bindResponse;
  (int, Object)? balanceResponse;
  (int, Object)? chargingRecordsResponse;
  bool failBalanceConnection = false;
  Future<void> Function()? beforeRooms;
  String rechargeAccount = '2202500001';
  String rechargeCardPath = '/pay/cardPay';
  FutureOr<(int, Object)> Function()? rechargePaymentResponse;
  (int, Object) rechargeRoomResponse = (200, {
    'success': true, 'result': {'id': 987, 'longName': '示例房间', 'min_money': 15},
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final action = options.uri.pathSegments.last;
    if (action == 'findRoomBalance' && failBalanceConnection) {
      throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
    }
    final (status, body) = switch (action) {
      'checkAppAuth' => (200, {'code': 200, 'result': {
        'username': 'SYNTHETIC_ENCRYPTED_ID', 'pageUrl': '/dfcz?openId=SYNTHETIC_OPEN_ID',
      }}),
      'account' => (200, {'code': 'E00', 'username': rechargeAccount}),
      'findUserBindedRoom' => rechargeRoomResponse,
      'findPayTypeList' => (200, {'code': 1, 'result': [
        {'dictKey': 'card', 'dictValue': rechargeCardPath, 'memo': '校园卡支付'},
        {'dictKey': 'weixin', 'dictValue': '/pay/miniAppPay', 'memo': '微信支付'},
      ]}),
      'bindUserRoom' => await bindResponse!(),
      'cardPay' => await rechargePaymentResponse!(),
      'findCampusList' => (200, {'code': 1, 'result': [
        {'id': 1, 'campus': '示例校区'},
      ]}),
      'findBuildingList' => (200, {'code': 1, 'result': [
        {'id': 2, 'name': '示例楼栋'},
      ]}),
      'findFloorListByBuilding' => (200, {'code': 1, 'result': [
        {'id': 3, 'name': '示例楼层'},
      ]}),
      'findRoomListByFloor' => await _rooms(),
      'findRoomBalance' => balanceResponse ?? (200, {'code': 1, 'result': {
        'roomNo': 'A004', 'balance': '18.0', 'unit': 'kWh',
      }}),
      'findRoomChargesRecord' => chargingRecordsResponse!,
      _ => throw StateError('Unexpected electricity action: $action'),
    };
    return ResponseBody.fromString(jsonEncode(body), status,
        isRedirect: status == 302, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  Future<(int, Object)> _rooms() async {
    await beforeRooms?.call();
    return (200, {'code': 1, 'result': [
      {'id': 4, 'name': '示例房间', 'roomManuCode': 'A004'},
    ]});
  }

  @override
  void close({bool force = false}) {}
}

class _ChaoxingKernel implements AppKernel {
  _ChaoxingKernel(this.shared, this.repository, {
    this.onRepository, this.onStore, this.keepOpen = false,
  });

  final AppKernel shared;
  final ChaoxingRepository repository;
  final void Function()? onRepository;
  final void Function()? onStore;
  final bool keepOpen;

  @override
  String get dataDir => shared.dataDir;
  @override
  Future<String> resolveAccount({String? explicit}) =>
      shared.resolveAccount(explicit: explicit);
  @override
  Future<Account?> savedAccount(String account) => shared.savedAccount(account);
  @override
  Future<HomeworkDeadlinePrefs> homeworkDeadlinePrefs() => shared.homeworkDeadlinePrefs();
  @override
  ChaoxingNoticePushStateStore desktopNoticePushStateStore() =>
      shared.desktopNoticePushStateStore();
  @override
  Future<List<WxSemesterArrangement>> wxcalArrangements() => shared.wxcalArrangements();
  @override
  Future<ChaoxingStore> chaoxingStore(String account) {
    onStore?.call();
    return shared.chaoxingStore(account);
  }
  @override
  Future<ChaoxingRepository> chaoxingRepository({required String account}) async {
    onRepository?.call();
    return repository;
  }
  @override
  Future<void> close() async {
    if (!keepOpen) await shared.close();
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlideRepository extends _SignRefreshRepository {
  _SlideRepository(this.progress);

  final ChaoxingCourseProgress progress;

  @override
  Future<ChaoxingCourseProgress> courseProgress(ChaoxingCourse course) async => progress;
}

class _SlideKernel extends _ChaoxingKernel {
  _SlideKernel(AppKernel shared, this.pages) : super(shared, _SlideRepository(
    const ChaoxingCourseProgress(enc: 'synthetic-enc', chapters: [
      ChaoxingChapter(index: '1', sections: [
        ChaoxingChapterSection(code: '1.1', name: '示例课件', knowledgeId: 'demo-section'),
      ]),
    ]),
  ));

  final List<int> pages;

  @override
  Future<int> chaoxingTeachingMaterialPageCount({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
  }) async {
    expect(course.key, 'course-a/class-a');
    expect(section.knowledgeId, 'demo-section');
    return 2;
  }

  @override
  Future<({ChaoxingAttachmentFile file, int pageCount})> exportChaoxingTeachingMaterialPage({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
    required int pageNumber,
  }) async {
    expect(course.key, 'course-a/class-a');
    expect(section.knowledgeId, 'demo-section');
    pages.add(pageNumber);
    if (pageNumber > 2) throw TeachingMaterialPageOutOfRange(2);
    return (
      file: ChaoxingAttachmentFile(fileName: 'page.png', mimeType: 'image/png',
        bytes: Uint8List.fromList([1, 2, 3])),
      pageCount: 2,
    );
  }
}

class _SignRefreshRepository implements ChaoxingRepository {
  final requests = <(String?, bool)>[];
  final detailRequests = <String>[];
  final detailClasses = <String>[];
  bool throttled = false;
  bool failed = false;
  bool detailUnconfirmed = false;
  bool detailFailed = false;

  @override
  Future<ChaoxingSignRefreshResult> refreshSignStatistics(
    ChaoxingSnapshot current, {
    bool allCourses = false,
    ChaoxingCourse? course,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async {
    requests.add((course?.key, allCourses));
    return (
      snapshot: current,
      updatedCourseKeys: throttled ? <String>[] : ['course-a/class-a'],
      failedCourseKeys: throttled ? ['course-a/class-a'] : <String>[],
      pendingCourseKeys: throttled && allCourses ? ['course-b/class-b'] : <String>[],
      throttled: throttled,
    );
  }

  @override
  Future<ChaoxingSnapshot> refreshSignDetail(
    ChaoxingSnapshot current,
    ChaoxingSign sign,
  ) async {
    detailRequests.add(sign.key);
    detailClasses.add(sign.classId);
    if (detailFailed) throw StateError('private-synthetic-detail-diagnostic');
    return current.copyWith(signs: [
      for (final item in current.signs)
        if (item.key == sign.key && item.classId == sign.classId && !detailUnconfirmed)
          item.copyWith(status: ChaoxingSignStatus.signed, statusLoaded: true)
        else
          item,
    ]);
  }

  @override
  Future<ChaoxingSnapshot> refreshSignsFull(ChaoxingSnapshot current, {
    bool allCourses = false,
    ChaoxingCourse? course,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async {
    requests.add((course?.key, allCourses));
    return current.copyWith(
      signs: [for (final sign in current.signs)
        if (!throttled && !failed && sign.classId == 'class-a') sign.copyWith(
          statusLoaded: true, status: ChaoxingSignStatus.signed,
        ) else sign],
      failedSignCourseKeys: [if (throttled || failed) 'course-a/class-a', 'course-a/class-b'],
      throttled: throttled,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoticeCheckRepository implements ChaoxingRepository {
  _NoticeCheckRepository(this.result);

  List<ChaoxingNotice>? result;
  Object? error;
  int calls = 0;

  @override
  Future<List<ChaoxingNotice>?> fetchNoticesOnly() async {
    calls++;
    final failure = error;
    if (failure != null) throw failure;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CourseMaterialRepository implements ChaoxingRepository {
  _CourseMaterialRepository(this.pages);

  final Map<ChaoxingMaterialRow?, ChaoxingCourseMaterial> pages;
  final listings = <(String, ChaoxingCourseMaterial?, ChaoxingMaterialRow?)>[];
  final downloads = <(String, ChaoxingCourseMaterial, ChaoxingMaterialRow)>[];
  final noticeDownloads = <(String, String)>[];
  final noticeImageDownloads = <(String, String)>[];
  Future<void> Function()? beforeDownload;

  @override
  Future<ChaoxingCourseMaterial> courseMaterial(
    ChaoxingCourse course, {ChaoxingCourseMaterial? current, ChaoxingMaterialRow? folder,
  }) async {
    listings.add((course.key, current, folder));
    return pages[folder]!;
  }

  @override
  Future<ChaoxingAttachmentFile> downloadCourseMaterial(
    ChaoxingCourse course, {
    required ChaoxingCourseMaterial material,
    required ChaoxingMaterialRow row,
  }) async {
    downloads.add((course.key, material, row));
    await beforeDownload?.call();
    return ChaoxingAttachmentFile(
      fileName: row.name, mimeType: 'application/pdf', bytes: Uint8List.fromList([12, 34]),
    );
  }

  @override
  Future<ChaoxingAttachmentFile> downloadNoticeAttachment(
    ChaoxingNotice notice, ChaoxingNoticeAttachment attachment,
  ) async {
    noticeDownloads.add((notice.id, attachment.cloudObjectId));
    await beforeDownload?.call();
    return ChaoxingAttachmentFile(
      fileName: attachment.title, mimeType: 'application/pdf', bytes: Uint8List.fromList([56, 78]),
    );
  }

  @override
  Future<ChaoxingAttachmentFile> downloadNoticeImage(
    ChaoxingNotice notice, ChaoxingNoticeImage image,
  ) async {
    noticeImageDownloads.add((notice.id, image.url));
    return ChaoxingAttachmentFile(
      fileName: '学习通通知图片.png', mimeType: 'image/png', bytes: Uint8List.fromList([12, 34]),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WorkPaperRepository implements ChaoxingRepository {
  _WorkPaperRepository(this.paper);

  final ChaoxingWorkPaper paper;
  final lookups = <(String, String)>[];
  final downloads = <(ChaoxingWorkAttachment, String)>[];
  Object? downloadError;
  final writes = <ChaoxingWorkSubmitRequest>[];
  bool loseWriteReceipt = false;
  ChaoxingWorkSubmitResult? writeReceipt;
  Future<void> Function()? waitToSend;

  @override
  Future<ChaoxingWorkPaper> workPaper(ChaoxingCourse course, ChaoxingWork work) async {
    lookups.add((course.key, work.key));
    return paper;
  }

  @override
  Future<ChaoxingAttachmentFile> downloadWorkAttachment(
    ChaoxingWorkAttachment attachment, {required String referer,
  }) async {
    downloads.add((attachment, referer));
    final error = downloadError;
    if (error != null) throw error;
    return ChaoxingAttachmentFile(
      fileName: attachment.name,
      mimeType: 'application/pdf',
      bytes: Uint8List.fromList([12, 34]),
    );
  }

  @override
  Future<ChaoxingWorkSubmitResult> submitWork({
    required ChaoxingWorkSubmitRequest request,
    required String referer,
    void Function()? beforeSend,
  }) async {
    await waitToSend?.call();
    beforeSend?.call();
    writes.add(request);
    if (loseWriteReceipt) {
      throw DioException(requestOptions: RequestOptions(path: referer));
    }
    return writeReceipt ?? ChaoxingWorkSubmitResult(
      ok: true, draft: request.draft, stuStatus: request.draft ? 0 : 3,
      acknowledged: true,
      redirectUrl: 'https://example.invalid/synthetic-private-redirect',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LeaveProofAdapter implements HttpClientAdapter {
  _LeaveProofAdapter({this.status = '同意', this.isPdf = true, this.pdfBytes});

  final String status;
  final bool isPdf;
  final List<int>? pdfBytes;
  final requests = <RequestOptions>[];
  static final pdf = [...ascii.encode('%PDF-1.7\n'), 0, 128, 255];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.uri.path;
    if (path.startsWith('/signPdf/studentLeaveCertificate/')) {
      return ResponseBody.fromBytes(
        isPdf ? (pdfBytes ?? pdf) : ascii.encode('<html>'),
        200,
      );
    }
    final data = switch (path) {
      '/platForm/api/littleProgram/application/checkAppAuth' => {
        'code': 200,
        'result': {'username': 'synthetic-platform-user'},
      },
      '/proxy/interface/api/auth/token' => {
        'code': 1,
        'result': {'access_token': 'synthetic-token', 'expires_in': 3600},
      },
      '/proxy/interface/api/guard/handshake' => {
        'code': 1,
        'keyId': 'synthetic-key-id',
        'signKey': 'synthetic-sign-key',
      },
      '/proxy/interface/api/interface/getApplicationForLeaveInfo' => {
        'code': 1,
        'result': {
          'statusCode': 200,
          'result': {
            'result': [
              {
                'instanceId': 'synthetic-leave',
                'leave_status_name': status,
                'apply_username': '2202500002',
                'apply_cnname': '同学甲',
                'create_date': '2026-11-04',
              },
            ],
          },
        },
      },
      _ => throw StateError('unexpected leave request: ' + path),
    };
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _LeaveApplicationAdapter implements HttpClientAdapter {
  _LeaveApplicationAdapter(this.fixture, {this.onSubmit});
  final Map<String, dynamic> fixture;
  final Future<Object?> Function(RequestOptions)? onSubmit;
  final requests = <RequestOptions>[];
  final submissions = <Map<String, dynamic>>[];
  var flowRequests = 0;
  var uploads = 0;

  Future<Object?> _flow(RequestOptions options) async {
    final outer = options.data as Map<String, dynamic>;
    final inner = jsonDecode(outer['dataMap'] as String) as Map<String, dynamic>;
    if (inner['forwardUrl'] == '/management/workFlow/instance/submitInstance.htm') {
      submissions.add(inner);
      return onSubmit == null ? fixture['submit'] : await onSubmit!(options);
    }
    return [fixture['applyNew'], fixture['selector']][flowRequests++];
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.uri.path;
    if (path.endsWith('/getImage')) {
      expect(options.queryParameters['filePath'], '/synthetic/path.png');
      return ResponseBody.fromBytes([1, 2, 3, 4], 200);
    }
    if (path.endsWith('/file/upload')) {
      uploads++;
      final payload = options.data as FormData;
      expect(Map<String, String>.fromEntries(payload.fields)['username'], '2202500001');
      expect(payload.files.single.value.filename, 'leave-material.png');
    }
    final Object? response = switch (path) {
      '/platForm/api/littleProgram/application/checkAppAuth' =>
        fixture['checkAppAuth'],
      '/proxy/interface/api/auth/token' => {
        'code': 1,
        'result': {'access_token': 'synthetic-token', 'expires_in': 3600},
      },
      '/proxy/interface/api/guard/handshake' => {
        'code': 1,
        'keyId': 'synthetic-key',
        'signKey': 'synthetic-sign-key',
      },
      _ => switch (path.split('/').last) {
        'verifyInitiationPermission' => fixture['permission'],
        'getFlowUserInfo' => fixture['flowUser'],
        'getUserInfoData' => fixture['platformProfile'],
        'getRespData' => fixture['formDefaults'],
        'getForm' => fixture['formSchema'],
        'publicInterfaceFlow' => await _flow(options),
        'upload' => fixture['upload'],
        _ => throw StateError('Unexpected leave endpoint: $path'),
      },
    };
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CampusNetworkAdapter implements HttpClientAdapter {
  _CampusNetworkAdapter(this.account);

  final String account;
  final paths = <String>[];
  int dashboardStatus = 200;
  double dashboardFlow = 1536.25;
  final dashboardDetails = <String, Object?>{};
  final packageWrites = <RequestOptions>[];
  final statusWrites = <RequestOptions>[];
  final passwordWrites = <RequestOptions>[];
  final profileWrites = <RequestOptions>[];
  String profileReply = '{"state":"success","message":"private-profile-reply"}';
  String profileToken = 'private-profile-token';
  String passwordReply = '{"state":"success","message":"private-password-reply"}';
  String passwordToken = 'private-password-token';
  final deviceWrites = <RequestOptions>[];
  bool sessionOnline = true;
  bool sessionRemovalTakesEffect = true;
  bool malformedSessionReadback = false;
  int disconnectStatus = 200;
  String sessionLoginTime = '2026-11-29 10:00:00';
  bool deviceBound = true;
  bool incompleteDeviceReadback = false;
  Object? useFlag = 1;
  Object? useFlagAfterWrite;
  String statusToken = 'private-status-token';
  ({int status, String body}) statusReply =
      (status: 200, body: '{"state":"success","message":"private-write-message"}');
  String packageHtml = '<input name="csrftoken" value="private-csrf">'
      '<a class="pick-card" data-package="private-plan-id">套餐：可选套餐 描述：可选说明</a>';
  ({int status, String body}) packageReply =
      (status: 200, body: '{"state":"success","message":"private-write-message"}');
  bool addsPackageLog = false;
  bool brokenPackageLog = false;
  bool hasOldMatchingPackageLog = false;
  Future<void> Function()? beforePackagePage;
  Future<void> Function()? afterPackageDispatch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    paths.add(path);
    if (path.endsWith('/setting/updateUserSecurity')) {
      expect(options.method, 'POST');
      profileWrites.add(options);
      return ResponseBody.fromString(profileReply, 200);
    }
    if (path.endsWith('/setting/personList')) {
      expect(options.method, 'GET');
      return ResponseBody.fromString(
        '<input name="csrftoken" value="$profileToken">', 200,
      );
    }
    if (path.endsWith('/setting/changePasswordMethod')) {
      expect(options.method, 'POST');
      passwordWrites.add(options);
      return ResponseBody.fromString(passwordReply, 200);
    }
    if (path.endsWith('/setting/changePassword')) {
      return ResponseBody.fromString('<input name="csrftoken" value="$passwordToken">', 200);
    }
    if (path.endsWith('/service/stop') || path.endsWith('/service/reOpen')) {
      expect(options.method, 'POST');
      statusWrites.add(options);
      return ResponseBody.fromString(statusReply.body, statusReply.status);
    }
    if (path.endsWith('/service/doPackage')) {
      expect(options.method, 'POST');
      packageWrites.add(options);
      await afterPackageDispatch?.call();
      return ResponseBody.fromString(packageReply.body, packageReply.status);
    }
    expect(options.method, 'GET');
    if (path.endsWith('/dashboard/tooffline')) {
      deviceWrites.add(options);
      if (sessionRemovalTakesEffect) sessionOnline = false;
      return ResponseBody.fromString('', disconnectStatus);
    }
    if (path.endsWith('/service/myMac')) {
      return ResponseBody.fromString(
        "<script>var AJAXCSRFTOKEN = 'private-device-token';</script>", 200,
      );
    }
    if (path.endsWith('/service/unbindmac')) {
      deviceWrites.add(options);
      deviceBound = false;
      return ResponseBody.fromString('', 200);
    }
    if (path.endsWith('/service/goStop') || path.endsWith('/service/goReopen')) {
      return ResponseBody.fromString(
        "<script>var AJAXCSRFTOKEN = '$statusToken';</script>", 200,
      );
    }
    if (path.endsWith('/checkAppAuth')) {
      expect(options.queryParameters['platformUsername'], 'synthetic-guid');
      return ResponseBody.fromString(
        jsonEncode({
          'result': {
            'username': 'synthetic-enc',
            'pageUrl': 'https://wxcourse.jxufe.cn/1575336885141/verifyByWeChat',
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/verifyByWeChat')) {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'set-cookie': ['JSESSIONID=synthetic-private-cookie'],
        },
      );
    }
    if (path.endsWith('/bill/getMonthPay')) {
      expect(options.queryParameters['year'], 2026);
      final start = DateTime(2026, 9, 1).millisecondsSinceEpoch;
      final end = DateTime(2026, 10, 1).millisecondsSinceEpoch;
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            [start, end, '示例学生套餐', 12.5, 2.5, 60, 1024, end],
          ],
          'summary': {'USEBASEMONEY': 12.5, 'USEDMONEY': 2.5},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/bill/getPayMent')) {
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            ['2026-09-01 10:00:00', '在线充值', 20, '示例终端', '示例备注'],
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/dashboard/getOnlineList')) {
      return ResponseBody.fromString(
        jsonEncode([
          if (deviceWrites.isNotEmpty && malformedSessionReadback) 'invalid',
          if (sessionOnline) {
            'sessionId': 'secret-session',
            'ip': '192.0.2.10',
            'mac': 'AA:BB:CC:DD:EE:FF',
            'loginTime': sessionLoginTime,
            'useTime': 60,
            'upFlow': 1024,
            'downFlow': 2048,
            'terminalType': '#PC',
          },
        ]),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/dashboard/getLoginHistory')) {
      return ResponseBody.fromString(
        jsonEncode([
          [
            1795946400000,
            null,
            '192.0.2.10',
            'AA:BB:CC:DD:EE:FF',
            10,
            20.5,
            3,
            0,
            'private-host',
            '#PC',
          ],
        ]),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/bill/getUserOnlineLog')) {
      expect(options.queryParameters['startTime'], '2026-11-01');
      expect(options.queryParameters['endTime'], '2026-11-29');
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            {
              'loginTime': 1793520000000,
              'logoutTime': 1793523600000,
              'time': 60,
              'flow': 12.5,
              'costMoney': 0.2,
              'internetUpFlow': 1,
              'internetDownFlow': 2,
              'chinanetUpFlow': 3,
              'chinanetDownFlow': 4,
              'userIp': '192.0.2.10',
              'macAddress': 'AA:BB:CC:DD:EE:FF',
              'nasIp': '198.51.100.1',
              'nasPort': 3,
              'userRealName': '同学甲',
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/getMacList')) {
      return ResponseBody.fromString(
        jsonEncode({
          'total': deviceBound || incompleteDeviceReadback ? 1 : 0,
          'rows': [
            if (deviceBound) [
              '1',
              'AA:BB:CC:DD:EE:FF',
              '#PC',
              '2026-11-29 10:00:00',
              '192.0.2.10',
            ],
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/getUserGroups')) {
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            {'id': 'internal-plan-id', 'defaultName': '示例套餐', 'extend': '套餐说明'},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/bill/getOperatorLog')) {
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            [
              '2026-11-29 10:00:00',
              '套餐办理',
              'private-terminal',
              null,
              'private-memo',
            ],
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/getStopLog')) {
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            {
              'fldoperatedate': 1795946400000,
              'fldadminid': 'private-admin',
              'fldmemo': 'private-stop-memo',
              'fldoperateobject': 'private-subject',
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/goReopenLog')) {
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            {
              'fldoperatedate': 1795946400000,
              'fldadminid': 'private-admin',
              'fldmemo': 'private-reopen-memo',
              'fldoldvalue': 'private-old',
              'fldnewvalue': 'private-new',
              'fldoperateobject': 'private-subject',
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/packageLog')) {
      if (brokenPackageLog) return ResponseBody.fromString('invalid', 200);
      return ResponseBody.fromString(
        jsonEncode({
          'rows': [
            {
              'fldchangedate': 1795946400000,
              'fldexcutedate': 1796032800000,
              'flddefaultname1': '旧套餐',
              'flddefaultname2': hasOldMatchingPackageLog ? '可选套餐' : '新套餐',
              'fldstate': '预约中',
              'fldextend': 'private-package-memo',
            },
            if (addsPackageLog && packageWrites.isNotEmpty)
              {
                'fldchangedate': 1795946401000,
                'fldexcutedate': 1796032800000,
                'flddefaultname1': '示例学生套餐',
                'flddefaultname2': '可选套餐',
                'fldstate': '预约中',
                'fldextend': 'private-package-memo',
              },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/service/package')) {
      await beforePackagePage?.call();
      return ResponseBody.fromString(
        packageHtml,
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );
    }
    expect(path, endsWith('/dashboard'));
    if (dashboardStatus != 200) return ResponseBody.fromString('', dashboardStatus);
    final accountJson = jsonEncode({
      'accessGrant': 1,
      'userName': account,
      'useFlag': statusWrites.isEmpty ? useFlag : useFlagAfterWrite,
      'leftMoney': 42.5,
      'useFlow': dashboardFlow,
      'useTime': 73,
      'userIdNumber': '110101200001010010',
      'userPassword': 'Test123456',
      'serviceDefault': {'defaultName': '示例学生套餐'},
      ...dashboardDetails,
    });
    return ResponseBody.fromString(
      '})($accountJson);',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MyMailAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    expect(options.method, 'GET');
    expect(options.uri.path, '/platForm/api/wx/email/getPwd');
    expect(options.queryParameters['username'], 'synthetic-guid');
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'result': {'email': '2202500001@stu.jxufe.edu.cn', 'pwd': 'Test123456'},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _TranscriptAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Map<String, dynamic>? sentForm;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.uri.path;
    late final Map<String, dynamic> response;
    if (path.endsWith('/checkAppAuth')) {
      expect(options.queryParameters['appid'], '1741570971384');
      expect(options.queryParameters['platformUsername'], 'synthetic-guid');
      response = {
        'code': 200,
        'result': {'username': 'synthetic-enc'},
      };
    } else if (path.endsWith('/score/verifySecondMajor')) {
      expect(options.data, containsPair('userId', 'synthetic-enc'));
      response = {'status': true, 'message': ',1'};
    } else {
      expect(path, endsWith('/score/bkscj'));
      expect(options.data, isA<Map>());
      sentForm = Map<String, dynamic>.from(options.data as Map);
      response = {'status': true, 'message': '成绩单已发送，请注意查收'};
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 抓输出的小工具。
class _Buf implements StringSink {
  _Buf({this.onLine});

  final void Function(Object?)? onLine;
  final _sb = StringBuffer();
  @override
  void write(Object? obj) => _sb.write(obj);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _sb.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _sb.writeCharCode(charCode);
  @override
  void writeln([Object? obj = '']) {
    _sb.writeln(obj);
    onLine?.call(obj);
  }
  @override
  String toString() => _sb.toString();
}

void main() {
  late Directory tmp;
  KernelOpener opener() =>
      ({String? dataDir, String? account}) =>
          AppKernel.open(dataDir: dataDir ?? tmp.path, account: account);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('sjxufe_cli_test');
  });

  tearDown(() async {
    try {
      await AppKernel.current?.close();
    } catch (_) {}
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('GUI and kernel share the same IMS session per account', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    expect(gui.read(imsSessionProvider).account, isEmpty);
    expect(gui.read(schoolCalendarDioProvider), same(kernel.schoolCalendarDio));
    expect(gui.read(electricityRemoteDataSourceProvider), same(kernel.electricityDataSource));
    expect(
      gui.read(schoolCalendarRepositoryProvider),
      same(kernel.schoolCalendarRepository),
    );

    const first = '2202500001';
    const second = '2202500002';
    final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
    await store.write(first, 'synthetic-first-session');
    await store.write(second, 'synthetic-second-session');
    final selected = gui.read(currentAccountProvider.notifier);

    selected.state = first;
    final firstSession = gui.read(imsSessionProvider);
    expect(firstSession, same(await kernel.imsSession(account: first)));
    expect(gui.read(currentImsDioProvider), same(firstSession.dio));
    expect(await firstSession.peek(), 'synthetic-first-session');
    final firstSelection = await gui.read(
      courseSelectionRepositoryProvider.future,
    );
    expect(
      firstSelection,
      same(await kernel.courseSelectionRepository(account: first)),
    );

    selected.state = second;
    final secondSession = gui.read(imsSessionProvider);
    expect(secondSession, same(await kernel.imsSession(account: second)));
    expect(secondSession.dio, isNot(same(firstSession.dio)));
    expect(await secondSession.peek(), 'synthetic-second-session');
    final secondSelection = await gui.read(
      courseSelectionRepositoryProvider.future,
    );
    expect(
      secondSelection,
      same(await kernel.courseSelectionRepository(account: second)),
    );
    expect(secondSelection, isNot(same(firstSelection)));
    expect(firstSession.hasSession, isFalse);
    expect(await store.read(first), 'synthetic-first-session');

    selected.state = first;
    expect(gui.read(imsSessionProvider), same(firstSession));
    expect(await firstSession.peek(), 'synthetic-first-session');
  });

  Future<({int code, String out, String err})> run(
    List<String> argv, {
    bool stdoutIsTerminal = false,
    KernelOpener? kernelOpener,
    Future<String?> Function()? readInputLine,
    Future<String?> Function()? readSecretLine,
    Stream<String>? inputLines,
    bool inputIsTerminal = false,
    void Function(Object?)? onDiagnostic,
    DateTime? now,
  }) async {
    final out = _Buf();
    final err = _Buf(onLine: onDiagnostic);
    final code = await runCli(
      argv,
      out: out,
      err: err,
      openKernel: kernelOpener ?? opener(),
      now: now ?? DateTime(2026, 11, 4, 10, 0),
      stdoutIsTerminal: stdoutIsTerminal,
      readInputLine: readInputLine,
      readSecretLine: readSecretLine,
      inputLines: inputLines,
      inputIsTerminal: inputIsTerminal,
    );
    return (code: code, out: out.toString(), err: err.toString());
  }

  test('fill-form export accepts manual field values from stdin safely', () async {
    const sourcePath = 'test/fixtures/volunteer_form_2026.docx';
    final inspect = await run(['fill-form', 'inspect', '--file', sourcePath]);
    expect(inspect.code, 0, reason: inspect.out);
    final fields = (jsonDecode(inspect.out)['data']['fields'] as List);
    expect(fields, isNotEmpty);
    final fieldId = fields.first['id'] as String;
    const answer = 'CLI stdin synthetic answer';
    final outputPath = tmp.uri.resolve('filled.docx').toFilePath();
    final exported = await run(
      [
        'fill-form',
        'export',
        '--file',
        sourcePath,
        '--output',
        outputPath,
        '--values-stdin',
      ],
      readInputLine: () async => jsonEncode({fieldId: answer}),
    );
    expect(exported.code, 0, reason: exported.out);
    expect(exported.err, isEmpty);
    expect(jsonDecode(exported.out)['data']['filledFieldIds'], contains(fieldId));
    expect(exported.out, isNot(contains(answer)));

    const secret = 'synthetic-fill-form-private-input';
    final malformed = await run(
      [
        'fill-form',
        'export',
        '--file',
        sourcePath,
        '--output',
        tmp.uri.resolve('invalid.docx').toFilePath(),
        '--values-stdin',
      ],
      readInputLine: () async => '{"synthetic-fill-form-private-input":',
    );
    expect(malformed.code, CliErrorCode.usage.exitCode);
    expect(malformed.out, isNot(contains(secret)));
    expect(malformed.err, isNot(contains(secret)));
  });

  /// 在临时数据目录里「造一个已保存的账号」（不登录、不联网）。
  ///
  /// 用来测「登录了但缺某块本地数据」这类分支：`--cached` 该报 cache_miss、
  /// 电费该报「没绑定」、培养方案该报「没学籍」。
  Future<void> seedAccount({
    String cardNumber = '2202500001',
    String displayName = '',
  }) async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final repo = await kernel.accountRepository();
    await repo.saveAccount(
      Account(
        cardNumber: cardNumber,
        password: 'Test123456',
        displayName: displayName,
      ),
    );
    await kernel.setCurrentAccount(cardNumber);
  }

  KernelOpener electricityOpener(_ElectricityTestAdapter adapter) =>
      ({String? dataDir, String? account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      };

  Future<RoomBindingRecord?> rememberedElectricityRoom() async {
    final kernel = await opener()();
    return kernel.electricityBinding('2202500001');
  }

  test(
    'network-only commands reject --cached before opening the kernel',
    () async {
      for (final name in [
        'login',
        'auth-qr',
        'terms',
        'timetable',
        'free-classroom',
        'course-selection',
        'volunteer',
        'second-class',
        'competition',
        'jh-read',
        'cxstar',
        'tice',
      ]) {
        final out = StringBuffer();
        final code = await runCli(
          ['--cached', name, '--json'],
          out: out,
          err: StringBuffer(),
          openKernel: ({dataDir, account}) async =>
              fail('$name opened the kernel'),
        );
        expect(code, 5, reason: name);
        expect(jsonDecode(out.toString())['error']['code'], 'cache_miss');
      }
    },
  );

  test('ai chat explicitly continues only the selected visible transcript', () async {
    const target = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    AiChatMessage message(AiRole role, String content, {List<AiToolCall> calls = const []}) =>
        AiChatMessage(id: role.name, role: role, content: content,
          toolCalls: calls, createdAt: DateTime.utc(2026, 11, 4));
    await saveAiChat(target, [
      message(AiRole.user, '上一问'),
      message(AiRole.assistant, '上次回答', calls: const [
        AiToolCall(id: 'old-call', name: 'private-args', arguments: '{}'),
      ]),
      message(AiRole.tool, '旧工具原始结果'),
    ]);
    await saveAiChat(other, [message(AiRole.user, '另一个账号的历史')]);
    final kernel = AppKernel.instance;
    const config = AiConfig(id: 'continue-profile', name: '示例 AI', presetId: 'custom',
      baseUrl: 'https://models.example.invalid/v1', model: 'sample-model',
      apiKey: 'synthetic-chat-secret', stream: false);
    await (await kernel.box(aiSettingsBoxName)).put(aiSettingsStorageKey,
      jsonEncode(AiSettings(profiles: const [config], activeId: config.id).toJson()));
    final adapter = _SspTestAdapter((request) {
      final body = request.data is String ? jsonDecode(request.data as String) : request.data;
      final messages = (body['messages'] as List).where((m) => m['role'] != 'system').toList();
      expect(messages.map((item) => item['content']), ['上一问', '上次回答', '继续说']);
      expect(jsonEncode(messages), isNot(contains('tool_calls')));
      return jsonEncode({'choices': [{
        'message': {'role': 'assistant', 'content': '本次回答'}, 'finish_reason': 'stop',
      }]});
    });
    kernel.aiDio.httpClientAdapter = adapter;
    final result = await run(['ai', 'chat', '--account', target, '--continue', '继续说']);
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'];
    expect(data['reply'], '本次回答');
    expect(data['historySaved'], true);
    expect(adapter.requests, 1);

    await AppKernel.open(dataDir: tmp.path);
    expect((await loadAiChat(target)).map((m) => m.content),
        ['上一问', '上次回答', '旧工具原始结果', '继续说', '本次回答']);
    expect((await loadAiChat(other)).single.content, '另一个账号的历史');
    expect((await run(['ai', 'chat', '--continue', '继续说'])).code, CliErrorCode.usage.exitCode);
  });

  test('ai clear-history only deletes the explicitly confirmed local account history', () async {
    const target = '2202500001';
    const other = '2202500002';
    for (final account in [target, other, '']) {
      if (account.isNotEmpty) await seedAccount(cardNumber: account);
      await saveAiChat(account, [AiChatMessage(id: 'sample', role: AiRole.user,
        content: '示例对话 $account', createdAt: DateTime.utc(2026, 11, 4))]);
    }
    const clear = ['ai', 'clear-history', '--account', target];
    for (final args in [clear, [...clear, '--force=false'],
      ['ai', 'clear-history', '--force'], [...clear, '--force', '--cached'],
      [...clear, '--force', '--all']]) {
      expect((await run(args)).code, CliErrorCode.usage.exitCode);
    }
    expect((await run(['ai', 'history', '--account', target])).out, contains('示例对话 $target'));

    final cleared = await HttpOverrides.runZoned(
      () => run([...clear, '--force']),
      createHttpClient: (_) => fail('clear-history must not use HTTP'),
    );
    expect(cleared.code, 0, reason: cleared.out);
    expect(jsonDecode(cleared.out)['data'], {'account': target, 'cleared': true});
    final empty = await run(['ai', 'history', '--account', target]);
    expect(jsonDecode(empty.out)['data']['messages'], isEmpty);
    expect((await run(['ai', 'history', '--account', other])).out, contains('示例对话 $other'));
    await AppKernel.open(dataDir: tmp.path);
    expect((await loadAiChat('')).single.content, '示例对话 ');
    expect((await run([...clear, '--force'])).code, 0);
  });

  test('ai history only reads the selected account visible messages', () async {
    const target = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    final now = DateTime.utc(2026, 11, 4);
    AiChatMessage message(AiRole role, String content, {List<AiToolCall> calls = const []}) =>
        AiChatMessage(id: role.name, role: role, content: content, toolCalls: calls, createdAt: now);
    await saveAiChat(target, [
      message(AiRole.user, '示例提问'),
      message(AiRole.assistant, ' ', calls: const [AiToolCall(id: 'internal-id', name: 'internal-tool')]),
      message(AiRole.tool, '原始工具响应'),
      message(AiRole.assistant, '示例回答', calls: const [AiToolCall(id: 'hidden-id', name: 'hidden-tool')]),
    ]);
    await saveAiChat(other, [message(AiRole.user, '另一个账号的提问')]);

    final result = await HttpOverrides.runZoned(
      () => run(['ai', 'history', '--account', target, '--cached']),
      createHttpClient: (_) => fail('history must not use HTTP'),
    );
    expect(result.code, 0, reason: result.out);
    final envelope = jsonDecode(result.out);
    expect(envelope['meta']['source'], 'local');
    expect(envelope['data']['account'], target);
    expect(envelope['data']['messages'], [
      {'role': 'user', 'content': '示例提问', 'createdAt': now.toIso8601String(), 'isError': false},
      {'role': 'assistant', 'content': '示例回答', 'createdAt': now.toIso8601String(), 'isError': false},
    ]);
    expect(result.out, isNot(contains('另一个账号的提问')));
    expect((await run(['ai', 'history'])).code, CliErrorCode.usage.exitCode);
    expect((await run(['ai', 'history', '--account', '2202500003'])).code,
        CliErrorCode.notLoggedIn.exitCode);
  });

  test(
    'ai profiles share GUI settings without revealing keys and ai use updates them',
    () async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      const key = 'synthetic-private-ai-key';
      const first = AiConfig(
        id: 'profile-one',
        name: '示例配置一',
        presetId: 'custom',
        baseUrl:
            'https://models.example.invalid/private/path?token=synthetic-endpoint-token',
        model: 'demo-model-one',
        apiKey: key,
      );
      const second = AiConfig(
        id: 'profile-two',
        name: '示例配置二',
        presetId: 'custom',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'demo-model-two',
        apiKey: 'another-synthetic-key',
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(
            profiles: const [first, second],
            activeId: first.id,
          ).toJson(),
        ),
      );

      final listed = await run(['ai', 'profiles']);
      expect(listed.code, 0, reason: listed.out);
      final profiles = (jsonDecode(listed.out)['data']['profiles'] as List);
      expect(profiles, hasLength(2));
      expect(profiles.first['active'], isTrue);
      expect(profiles.first['apiKeyConfigured'], isTrue);
      expect(
        profiles.first['endpointOrigin'],
        'https://models.example.invalid',
      );
      expect(listed.out, isNot(contains(key)));
      expect(listed.out, isNot(contains('synthetic-endpoint-token')));
      expect(listed.out, isNot(contains('/private/path')));

      final selected = await run(['ai', 'use', second.id]);
      expect(selected.code, 0, reason: selected.out);
      expect(jsonDecode(selected.out)['data']['activeProfileId'], second.id);
      final reopened = await AppKernel.open(dataDir: tmp.path);
      expect((await reopened.aiSettings()).active?.id, second.id);
    },
  );

  test('CLI AI profile management shares GUI profiles without leaking stdin', () async {
    const secret = 'synthetic-stdin-private-key';
    const prompt = 'synthetic-private-system-prompt';
    final kernel = await AppKernel.open(dataDir: tmp.path);
    const original = AiConfig(
      id: 'gui-profile', name: '示例 GUI 档', presetId: 'custom',
      baseUrl: 'https://models.example.invalid/v1', model: 'gui-model',
    );
    final gui = ProviderContainer();
    final guiStore = gui.read(aiSettingsStoreProvider);
    await guiStore.upsertProfile(original);
    gui.dispose();
    await kernel.close();

    final created = await run(['ai', 'create', '--stdin', '--verbose'],
        readInputLine: () async => jsonEncode({
          'presetId': 'ollama', 'name': '合成配置', 'apiKey': secret,
          'temperature': 0.7, 'extraSystemPrompt': prompt, 'stream': false,
        }));
    expect(created.code, 0, reason: created.out);
    final createdData = jsonDecode(created.out)['data'];
    final id = createdData['activeProfileId'] as String;
    expect(id, isNot(original.id));
    expect(createdData['profiles'].first['id'], original.id);
    expect(createdData['profiles'].last['temperature'], 0.7);
    expect(createdData['profiles'].last['extraSystemPromptConfigured'], isTrue);
    expect(created.out + created.err, allOf(isNot(contains(secret)), isNot(contains(prompt))));

    final edited = await run(['ai', 'edit', id, '--stdin'],
        readInputLine: () async => '{"model":"edited-model","includeSnapshot":false}');
    expect(edited.code, 0, reason: edited.out);
    expect(jsonDecode(edited.out)['data']['profiles'].last['apiKeyConfigured'], isTrue);

    final reopened = await AppKernel.open(dataDir: tmp.path);
    final reloadedGui = ProviderContainer();
    final reloadedStore = reloadedGui.read(aiSettingsStoreProvider);
    await reloadedStore.ensureLoaded();
    final config = reloadedStore.settings.active!;
    expect(reloadedStore.settings.profiles.first.id, original.id);
    expect(config.model, 'edited-model');
    expect(config.apiKey, secret);
    expect(config.extraSystemPrompt, prompt);
    expect(config.includeSnapshot, isFalse);
    expect(config.stream, isFalse);
    reloadedGui.dispose();
    await reopened.close();

    final malformed = await run(['ai', 'edit', id, '--stdin', '--verbose'],
        readInputLine: () async => '{"apiKey":"$secret",');
    expect(malformed.code, 2);
    expect(malformed.out + malformed.err, isNot(contains(secret)));
    final deniedClear = await run(['ai', 'edit', id, '--stdin'],
        readInputLine: () async => '{"apiKey":""}');
    expect(deniedClear.code, 2);
    final deniedDelete = await run(['ai', 'delete', id]);
    expect(deniedDelete.code, 2);
    final offline = await run(['ai', 'edit', id, '--stdin', '--cached'],
        readInputLine: () async => fail('offline mode read stdin'));
    expect(offline.code, 2);
    final beforeDelete = await run(['ai', 'profiles', '--cached']);
    expect(jsonDecode(beforeDelete.out)['data']['profiles'].last['apiKeyConfigured'], isTrue);
    final cleared = await run(['ai', 'edit', id, '--stdin', '--force'],
        readInputLine: () async => '{"apiKey":""}');
    expect(cleared.code, 0, reason: cleared.out);
    expect(jsonDecode(cleared.out)['data']['profiles'].last['apiKeyConfigured'], isFalse);
    final deleted = await run(['ai', 'delete', id, '--force']);
    expect(deleted.code, 0, reason: deleted.out);
    final deletedData = jsonDecode(deleted.out)['data'];
    expect(deletedData['activeProfileId'], original.id);
    expect(deletedData['profiles'], hasLength(1));
  });

  test('ai models returns the same live-first candidates as GUI settings', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final store = gui.read(aiSettingsStoreProvider);
    const config = AiConfig(
      id: 'models-profile', name: '示例模型配置', presetId: 'deepseek',
      baseUrl: 'https://models.example.invalid/custom/v1', model: '',
      apiKey: 'synthetic-model-discovery-key',
    );
    await store.upsertProfile(config);
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      expect(request.uri.toString(), 'https://models.example.invalid/custom/v1/models');
      expect(request.headers['Authorization'], 'Bearer synthetic-model-discovery-key');
      expect(request.headers.keys.map((key) => key.toLowerCase()), isNot(contains('cookie')));
      return '{"data":[{"id":" campus-demo "},{"id":"deepseek-chat"},{"id":"campus-demo"}]}';
    });
    kernel.aiDio.httpClientAdapter = adapter;

    final guiCheck = await gui.read(aiClientProvider).testConnection(config);
    final result = await run(['ai', 'models', config.id]);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    const expected = ['campus-demo', 'deepseek-chat', 'deepseek-reasoner'];
    expect(aiModelOptions(live: guiCheck.models, suggested: aiPresetOf(config.presetId).models), expected);
    expect(data['models'], expected);
    expect(data['connected'], isTrue);
    expect(result.out + result.err, isNot(contains(config.apiKey)));
    expect(adapter.requests, 2);

    final cached = await run(['ai', 'models', '--cached']);
    expect(cached.code, 0, reason: cached.out);
    expect(jsonDecode(cached.out)['data'], {
      'profileId': config.id, 'presetId': 'deepseek', 'connected': null,
      'models': ['deepseek-chat', 'deepseek-reasoner'],
    });
    expect(adapter.requests, 2);
  });

  test('ai test probes a selected profile without changing active settings', () async {
    const active = AiConfig(
      id: 'active-profile', name: '示例主配置', presetId: 'deepseek',
      baseUrl: 'https://models.example.invalid/v1', model: '',
    );
    final target = active.copyWith(id: 'probe-profile', apiKey: 'synthetic-connection-key');
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      expect(request.uri.toString(), target.modelsUrl);
      expect(request.headers['Authorization'], 'Bearer ${target.apiKey}');
      return '{"data":[]}';
    });
    final noProfile = await run(['ai', 'test']);
    expect(jsonDecode(noProfile.out)['error']['code'], 'unavailable');
    final reopened = await AppKernel.open(dataDir: tmp.path);
    await reopened.updateAiSettings((_) => AiSettings(
      profiles: [active, target], activeId: active.id,
    ));
    final noKey = await run(['ai', 'test']);
    expect(jsonDecode(noKey.out)['error']['code'], 'unavailable');
    for (final flag in ['--cached', '--no-refresh']) {
      final offline = await run(['ai', 'test', target.id, flag],
        kernelOpener: ({dataDir, account}) async => fail('opened kernel offline'));
      expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    }
    expect(adapter.requests, 0);

    final result = await run(['ai', 'test', target.id],
      kernelOpener: ({dataDir, account}) async {
        final current = await AppKernel.open(dataDir: tmp.path);
        current.aiDio.httpClientAdapter = adapter;
        return current;
      });
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {
      'profileId': target.id, 'connected': true, 'models': [],
    });
    expect(adapter.requests, 1);
    final stored = await AppKernel.open(dataDir: tmp.path);
    expect((await stored.aiSettings()).active?.id, active.id);
  });

  test('ai test redacts server errors while ai models falls back to preset', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    const config = AiConfig(
      id: 'unreachable-profile', name: '示例配置', presetId: 'deepseek',
      baseUrl: 'https://models.example.invalid/private/v1', model: '',
      apiKey: 'synthetic-unreachable-key',
    );
    await kernel.updateAiSettings((_) => AiSettings(
      profiles: const [config], activeId: config.id,
    ));
    final adapter = _SspTestAdapter((_) => jsonEncode({
      'error': {'message': '${config.baseUrl} rejected ${config.apiKey}'},
    }), statusCode: 401);
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final current = await AppKernel.open(dataDir: tmp.path);
      current.aiDio.httpClientAdapter = adapter;
      return current;
    }

    final failed = await run(['ai', 'test', '--verbose'], kernelOpener: openWithAdapter);
    expect(failed.code, 4, reason: failed.out);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(failed.out + failed.err, isNot(contains(config.baseUrl)));
    expect(failed.out + failed.err, isNot(contains(config.apiKey)));

    final fallback = await run(['ai', 'models', '--verbose'], kernelOpener: openWithAdapter);
    expect(fallback.code, 0, reason: fallback.out);
    expect(jsonDecode(fallback.out)['data']['connected'], isFalse);
    expect(jsonDecode(fallback.out)['data']['models'], aiPresetOf(config.presetId).models);
    expect(fallback.out + fallback.err, isNot(contains(config.apiKey)));
    expect(adapter.requests, 2);
  });

  test(
    'ai chat live emits answer deltas before the response finishes',
    () async {
      final kernel = await opener()();
      const config = AiConfig(
        id: 'live-chat-profile', name: '合成聊天配置', presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1', model: 'chat-model',
        apiKey: 'synthetic-live-chat-key', stream: true, useTools: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(aiSettingsStorageKey,
        jsonEncode(AiSettings(profiles: const [config], activeId: config.id).toJson()));

      Uint8List frame(Map<String, String> delta) => Uint8List.fromList(utf8.encode(
        'data: ${jsonEncode({'choices': [{'delta': delta}]})}\n\n',
      ));
      final first = Completer<void>();
      const firstText = '答案\x1b\u009b';
      var waitForLive = true;
      final adapter = _AiStreamTestAdapter(() async* {
        yield frame({'reasoning_content': '合成隐藏推理'});
        yield frame({'content': firstText});
        if (waitForLive) await first.future.timeout(const Duration(seconds: 3));
        yield frame({'content': '：第二段'});
      });
      final openWithStream = ({String? dataDir, String? account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.aiDio.httpClientAdapter = adapter;
        return opened;
      };

      final live = await run(['ai', 'chat', '--live', '合成问题'],
        kernelOpener: openWithStream,
        onDiagnostic: (line) {
          if (line.toString().contains('答案') && !first.isCompleted) first.complete();
        },
      );
      expect(live.code, 0, reason: live.out + live.err);
      expect(first.isCompleted, isTrue);
      expect(jsonDecode(live.out)['data']['reply'], '$firstText：第二段');
      expect(live.err.trim().split('\n').map(jsonDecode).toList(), [
        {'event': 'ai.text', 'delta': firstText},
        {'event': 'ai.text', 'delta': '：第二段'},
      ]);
      expect(live.err, isNot(contains(RegExp(r'[\x1b\x9b]'))));
      expect(live.out + live.err, isNot(contains('合成隐藏推理')));
      expect(live.out + live.err, isNot(contains(config.apiKey)));

      waitForLive = false;
      final quiet = await run(['ai', 'chat', '合成问题'], kernelOpener: openWithStream);
      expect(quiet.code, 0, reason: quiet.out);
      expect(quiet.err, isEmpty);
      expect(jsonDecode(quiet.out)['data']['reply'], '$firstText：第二段');

      for (final args in [
        ['ai', 'chat', '--live=maybe', '合成问题'],
        ['ai', 'profiles', '--live'],
      ]) {
        final invalid = await run(args);
        expect(jsonDecode(invalid.out)['error']['code'], 'usage');
      }
    },
  );

  test(
    'ai chat uses the GUI client and exposes only lazy read-only CLI tools',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      expect(gui.read(aiDioProvider), same(kernel.aiDio));
      expect(gui.read(aiClientProvider), same(kernel.aiClient));
      const config = AiConfig(
        id: 'chat-profile',
        name: '合成聊天配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'plain-chat-model',
        apiKey: 'synthetic-chat-secret',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      RequestOptions? sent;
      final adapter = _SspTestAdapter((request) {
        sent = request;
        return jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': '点积衡量两个向量的方向与大小关系。'},
              'finish_reason': 'stop',
            },
          ],
          'usage': {
            'prompt_tokens': 8,
            'completion_tokens': 10,
            'total_tokens': 18,
          },
        });
      });
      kernel.aiDio.httpClientAdapter = adapter;

      final result = await run(['ai', 'chat', '解释向量点积']);

      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'];
      final request = sent!;
      expect(
        request.uri.toString(),
        'https://models.example.invalid/v1/chat/completions',
      );
      expect(
        request.headers['Authorization'] ?? request.headers['authorization'],
        'Bearer synthetic-chat-secret',
      );
      expect(
        request.headers.keys.any((key) => key.toLowerCase() == 'cookie'),
        isFalse,
      );
      final body = request.data is String
          ? jsonDecode(request.data as String) as Map<String, dynamic>
          : Map<String, dynamic>.from(request.data as Map);
      expect(body['model'], 'plain-chat-model');
      final tools = body['tools'] as List;
      final registeredToolNames = tools
          .map((tool) => tool['function']['name'])
          .toSet();
      expect(
        registeredToolNames,
        containsAll([
          'get_student_info',
          'get_grades',
          'search_rules',
          'read_rule',
          'get_my_schedule',
          'get_school_calendar',
          'get_score_estimate',
          'get_deadlines',
          'get_graduation_credits',
          'get_zongce',
          'list_materials',
          'get_volunteer_hours',
          'get_energy',
          'get_app_settings',
          'query_timetable',
        ]),
      );
      expect(registeredToolNames, isNot(contains('update_app_setting')));
      expect(registeredToolNames, isNot(contains('open_page')));
      final messages = body['messages'] as List;
      expect(messages, hasLength(2));
      expect(messages.last['content'], '解释向量点积');
      expect(messages.first['content'], contains('涉及个人校园数据或校务事实时'));
      expect(messages.first['content'], contains('当前可用工具'));
      expect(messages.first['content'], isNot(contains('open_page')));
      expect(messages.first['content'], isNot(contains('update_app_setting')));
      expect(jsonEncode(messages), isNot(contains('2202500001')));
      expect(data['reply'], '点积衡量两个向量的方向与大小关系。');
      expect(data['usage']['totalTokens'], 18);
      expect(data['context'], 'account-tools-enabled');
      expect(result.out, isNot(contains('synthetic-chat-secret')));
      expect(adapter.requests, 1);

      final offline = await run(['ai', 'chat', '解释向量点积', '--cached']);
      expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
      expect(
        adapter.requests,
        1,
        reason: 'cached AI chat must not send another request',
      );
    },
  );

  test(
    'ai chat tool calls execute through the same kernel-backed CLI read command',
    () async {
      const account = '2202500001';
      const studentId = 'synthetic-student-profile-id';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final local = StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      );
      await local.saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2024</rxnj>'
          '<xm>同学甲</xm><yxb>示例学院</yxb><zymc>示例专业</zymc>'
          '<sfzjh>110101200001010010</sfzjh></data>',
        ),
      );
      final imsAdapter = _SspTestAdapter(
        (_) => fail('cached AI student tool attempted IMS HTTP'),
      );
      (await kernel.imsDio(account: account)).httpClientAdapter = imsAdapter;
      const config = AiConfig(
        id: 'tool-profile',
        name: '工具测试配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'tool-test-model',
        apiKey: 'synthetic-tool-secret',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final requests = <RequestOptions>[];
      final adapter = _SspTestAdapter((request) {
        requests.add(request);
        if (requests.length == 1) {
          return jsonEncode({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': '先查询专业。',
                  'tool_calls': [
                    {
                      'id': 'synthetic-call-1',
                      'type': 'function',
                      'function': {
                        'name': 'get_student_info',
                        'arguments': '{"field":"basic","with-data-center":true,'
                            '"show-sensitive":true,"force":true}',
                      },
                    },
                  ],
                },
                'finish_reason': 'tool_calls',
              },
            ],
          });
        }
        return jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': '你是示例专业的同学。'},
              'finish_reason': 'stop',
            },
          ],
        });
      });
      kernel.aiDio.httpClientAdapter = adapter;

      final result = await run(['ai', 'chat', '--live', '我是什么专业？']);

      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'];
      expect(data['reply'], '你是示例专业的同学。');
      expect(data['toolsUsed'], ['get_student_info']);
      expect(result.err.trim().split('\n').map(jsonDecode).toList(), [
        {'event': 'ai.text', 'delta': '先查询专业。'},
        {'event': 'ai.reset'},
        {'event': 'ai.text', 'delta': '你是示例专业的同学。'},
      ]);
      expect(requests, hasLength(2));
      final secondBody = requests.last.data as Map;
      final messages = secondBody['messages'] as List;
      expect(messages.map((message) => message['role']), [
        'system',
        'user',
        'assistant',
        'tool',
      ]);
      expect(messages.last['tool_call_id'], 'synthetic-call-1');
      expect(messages.last['content'], contains('示例专业'));
      expect(messages.last['content'], isNot(contains('110101200001010010')));
      expect(messages.last['content'], isNot(contains('dataCenter')));
      expect(result.out, isNot(contains(studentId)));
      expect(
        imsAdapter.requests,
        0,
        reason: 'the AI adapter must preserve student --cached semantics',
      );
    },
  );

  test(
    'AI deadline tool maps to the local score-estimate command and shared deadline projection',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      const config = AiConfig(
        id: 'deadline-profile',
        name: '截止日期工具配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'deadline-tool-model',
        apiKey: 'synthetic-deadline-key',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final adapter = _SspTestAdapter((request) {
        final body = request.data is String
            ? jsonDecode(request.data as String) as Map<String, dynamic>
            : Map<String, dynamic>.from(request.data as Map);
        final messages = body['messages'] as List;
        if (messages.any((message) => message['role'] == 'tool')) {
          return jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '近期没有已保存的截止事项。'},
                'finish_reason': 'stop',
              },
            ],
          });
        }
        return jsonEncode({
          'choices': [
            {
              'message': {
                'role': 'assistant',
                'content': null,
                'tool_calls': [
                  {
                    'id': 'deadline-call',
                    'type': 'function',
                    'function': {
                      'name': 'get_deadlines',
                      'arguments': '{"days":30}',
                    },
                  },
                ],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        });
      });
      kernel.aiDio.httpClientAdapter = adapter;

      final result = await run(['ai', 'chat', '我近期有什么要交？']);

      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'];
      expect(data['toolsUsed'], ['get_deadlines']);
      expect(data['reply'], '近期没有已保存的截止事项。');
      expect(adapter.requests, 2);
    },
  );

  test(
    'AI public timetable resolves a unique display name through public-options and dispatcher',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      await ImsAuthLocalDataSource(
        await kernel.box(imsAuthBoxName),
      ).write(account, 'synthetic-public-query-session');
      const config = AiConfig(
        id: 'public-query-profile',
        name: '公共查询配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'public-query-model',
        apiKey: 'synthetic-public-query-key',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final paths = <String>[];
      final adapter = _SspTestAdapter((request) {
        paths.add(request.uri.path);
        if (request.uri.path == '/taglib/CombBoxServlet.jsp') {
          expect(request.data, contains('className=jbxx_EmployeeAndTeacher'));
          return '<data><info><value>TEACHER01</value><name>[TEACHER01]示例教师</name></info></data>';
        }
        if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
        if (request.uri.path == '/kbbp/dykb.GS1.jsp') {
          expect(request.data, contains('selJS=TEACHER01'));
          return '没有检索到记录！';
        }
        throw StateError('unexpected public-query path: ${request.uri.path}');
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;
      final aiRequests = <RequestOptions>[];
      kernel.aiDio.httpClientAdapter = _SspTestAdapter((request) {
        aiRequests.add(request);
        final rawBody = request.data;
        final body = rawBody is String
            ? jsonDecode(rawBody) as Map<String, dynamic>
            : Map<String, dynamic>.from(rawBody as Map);
        final messages = body['messages'] as List;
        if (messages.any((message) => message['role'] == 'tool')) {
          return jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '示例教师本学期没有可展示的排课。'},
                'finish_reason': 'stop',
              },
            ],
          });
        }
        final toolNames = ((body['tools'] as List).cast<Map>())
            .map((tool) => (tool['function'] as Map)['name'])
            .toSet();
        expect(toolNames, contains('query_timetable'));
        return jsonEncode({
          'choices': [
            {
              'message': {
                'role': 'assistant',
                'content': null,
                'tool_calls': [
                  {
                    'id': 'timetable-call',
                    'type': 'function',
                    'function': {
                      'name': 'query_timetable',
                      'arguments': '{"kind":"teacher","names":["示例教师"]}',
                    },
                  },
                ],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        });
      });

      final result = await run(['ai', 'chat', '查示例教师课表']);

      expect(result.code, 0, reason: result.out + result.err);
      expect(jsonDecode(result.out)['data']['toolsUsed'], ['query_timetable']);
      final secondBody = aiRequests.last.data is String
          ? jsonDecode(aiRequests.last.data as String) as Map<String, dynamic>
          : Map<String, dynamic>.from(aiRequests.last.data as Map);
      expect(
        (secondBody['messages'] as List).last['content'],
        isNot(contains('cache_miss')),
        reason: jsonEncode(secondBody['messages']),
      );
      expect(paths, [
        '/taglib/CombBoxServlet.jsp',
        '/KB_ExpTeacherSchedualAction.do',
        '/kbbp/dykb.GS1.jsp',
      ], reason: result.out + result.err);
    },
  );

  test(
    'AI classroom timetable requires and resolves a unique campus and room',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      await ImsAuthLocalDataSource(
        await kernel.box(imsAuthBoxName),
      ).write(account, 'synthetic-classroom-query-session');
      const config = AiConfig(
        id: 'classroom-query-profile',
        name: '教室课表配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'classroom-model',
        apiKey: 'synthetic-classroom-key',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final imsRequests = <RequestOptions>[];
      (await kernel.imsDio(
        account: account,
      )).httpClientAdapter = _SspTestAdapter((request) {
        imsRequests.add(request);
        if (request.uri.path == '/frame/droplist/getDropLists.action') {
          final form = Uri.splitQueryString(request.data.toString());
          if (form['comboBoxName'] == 'MsSchoolArea') {
            return '[{"code":"CAMPUS01","name":"示例校区"}]';
          }
          expect(form['comboBoxName'], 'MsSchoolArea_LF_JS');
          expect(form['paramValue'], 'xq_m=CAMPUS01&jslx_m=&lf_m=');
          return '[{"code":"ROOM01","name":"示例教学楼101[40][一般教室]"}]';
        }
        if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
        if (request.uri.path == '/kbbp/dykb.GS1.jsp') {
          expect(request.data.toString(), contains('hidFJBH=ROOM01'));
          expect(request.data.toString(), contains('selXQ=CAMPUS01'));
          return '没有检索到记录！';
        }
        throw StateError(
          'unexpected classroom selector/report request: ${request.uri.path}',
        );
      });
      final aiRequests = <RequestOptions>[];
      kernel.aiDio.httpClientAdapter = _SspTestAdapter((request) {
        aiRequests.add(request);
        final raw = request.data;
        final body = raw is String
            ? jsonDecode(raw) as Map<String, dynamic>
            : Map<String, dynamic>.from(raw as Map);
        final messages = body['messages'] as List;
        if (messages.any((message) => message['role'] == 'tool')) {
          return jsonEncode({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': '示例校区教学楼101本学期没有排课。',
                },
                'finish_reason': 'stop',
              },
            ],
          });
        }
        final tools = (body['tools'] as List).cast<Map>();
        final schema =
            tools.firstWhere(
                  (tool) =>
                      (tool['function'] as Map)['name'] == 'query_timetable',
                )['function']
                as Map;
        expect((schema['parameters'] as Map)['properties'], contains('campus'));
        return jsonEncode({
          'choices': [
            {
              'message': {
                'role': 'assistant',
                'content': null,
                'tool_calls': [
                  {
                    'id': 'classroom-call',
                    'type': 'function',
                    'function': {
                      'name': 'query_timetable',
                      'arguments':
                          '{"kind":"classroom","campus":"示例校区","names":["示例教学楼101"]}',
                    },
                  },
                ],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        });
      });

      final result = await run(['ai', 'chat', '查示例校区教学楼101的课表']);

      expect(result.code, 0, reason: result.out + result.err);
      expect(jsonDecode(result.out)['data']['toolsUsed'], ['query_timetable']);
      final classroomFinalBody = aiRequests.last.data is String
          ? jsonDecode(aiRequests.last.data as String) as Map<String, dynamic>
          : Map<String, dynamic>.from(aiRequests.last.data as Map);
      expect(
        (classroomFinalBody['messages'] as List).last['content'],
        contains('timetables'),
        reason: jsonEncode(classroomFinalBody['messages']),
      );
      expect(
        imsRequests.map((request) => request.uri.path),
        [
          '/frame/droplist/getDropLists.action',
          '/frame/droplist/getDropLists.action',
          '/KB_ExpTeacherSchedualAction.do',
          '/kbbp/dykb.GS1.jsp',
        ],
        reason: result.out + result.err,
      );
    },
  );

  test(
    'AI common free-time maps class names through selector and shared CLI algorithm',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      await ImsAuthLocalDataSource(
        await kernel.box(imsAuthBoxName),
      ).write(account, 'synthetic-free-time-session');
      const config = AiConfig(
        id: 'free-time-profile',
        name: '无课查询配置',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'free-time-model',
        apiKey: 'synthetic-free-time-key',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final imsRequests = <RequestOptions>[];
      final imsAdapter = _SspTestAdapter((request) {
        imsRequests.add(request);
        return switch (request.uri.path) {
          '/taglib/CombBoxServlet.jsp' =>
            request.data.toString().contains('jbxx_EmployeeAndTeacher')
                ? '<data><info><value>TEACHER01</value><name>[TEACHER01]示例教师</name></info></data>'
                : '<data>'
                      '<info><value>CLASS01</value><name>[CLASS01]示例班级甲</name></info>'
                      '<info><value>CLASS02</value><name>[CLASS02]示例班级乙</name></info>'
                      '</data>',
          '/KB_ExpTeacherSchedualAction.do' => '7',
          '/kbbp/dykb.GS1.jsp' => File(
            request.uri.queryParameters['kblx'] == 'jskb'
                ? 'test/fixtures/public_jskb_teacher.html'
                : 'test/fixtures/public_bjkb_class.html',
          ).readAsStringSync(),
          _ => throw StateError(
            'unexpected public-query path: ${request.uri.path}',
          ),
        };
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = imsAdapter;
      kernel.aiDio.httpClientAdapter = _SspTestAdapter((request) {
        final rawBody = request.data;
        final body = rawBody is String
            ? jsonDecode(rawBody) as Map<String, dynamic>
            : Map<String, dynamic>.from(rawBody as Map);
        final messages = body['messages'] as List;
        if (messages.any((message) => message['role'] == 'tool')) {
          final toolMessage = messages.lastWhere(
            (message) => message['role'] == 'tool',
          );
          expect(toolMessage['content'], contains('CLASS01'));
          expect(toolMessage['content'], contains('CLASS02'));
          expect(toolMessage['content'], contains('TEACHER01'));
          final toolData = jsonDecode(toolMessage['content'] as String);
          expect(toolData['complete'], isTrue);
          expect(toolData['occupancy'].first, contains('periods'));
          expect(toolData['occupancy'].first, isNot(contains('ownersByPeriod')));
          return jsonEncode({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': '我已按两个班级计算本周共同空闲时段。',
                },
                'finish_reason': 'stop',
              },
            ],
          });
        }
        return jsonEncode({
          'choices': [
            {
              'message': {
                'role': 'assistant',
                'content': null,
                'tool_calls': [
                  {
                    'id': 'free-time-call',
                    'type': 'function',
                    'function': {
                      'name': 'find_free_time',
                      'arguments':
                          '{"classes":["示例班级甲","示例班级乙"],"teachers":["示例教师"],"scope":"week","week":2}',
                    },
                  },
                ],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        });
      });

      final result = await run(['ai', 'chat', '查这两个班本周共同空闲时间']);

      expect(result.code, 0, reason: result.out + result.err);
      expect(jsonDecode(result.out)['data']['toolsUsed'], ['find_free_time']);
      expect(imsRequests.map((request) => request.uri.path), [
        '/taglib/CombBoxServlet.jsp',
        '/taglib/CombBoxServlet.jsp',
        '/KB_ExpTeacherSchedualAction.do',
        '/kbbp/dykb.GS1.jsp',
        '/KB_ExpTeacherSchedualAction.do',
        '/kbbp/dykb.GS1.jsp',
        '/KB_ExpTeacherSchedualAction.do',
        '/kbbp/dykb.GS1.jsp',
      ]);
    },
  );

  test('ai chat does not echo endpoint errors or API credentials', () async {
    await seedAccount();
    final kernel = AppKernel.instance;
    const secret = 'synthetic-ai-secret';
    const config = AiConfig(
      id: 'error-profile',
      name: '错误测试配置',
      presetId: 'custom',
      baseUrl:
          'https://models.example.invalid/v1?token=synthetic-endpoint-secret',
      model: 'error-test-model',
      apiKey: secret,
      stream: false,
    );
    await (await kernel.box(aiSettingsBoxName)).put(
      aiSettingsStorageKey,
      jsonEncode(
        AiSettings(profiles: const [config], activeId: config.id).toJson(),
      ),
    );
    kernel.aiDio.httpClientAdapter = _SspTestAdapter(
      (_) => jsonEncode({
        'error': {'message': 'rejected synthetic-endpoint-secret'},
      }),
    );

    final result = await run(['ai', 'chat', 'hello', '--verbose']);

    expect(jsonDecode(result.out)['error']['code'], 'network_failed');
    expect(result.out + result.err, isNot(contains(secret)));
    expect(
      result.out + result.err,
      isNot(contains('synthetic-endpoint-secret')),
    );
  });

  test(
    'materials scan uses the active vision model and returns an unsaved draft',
    () async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      const config = AiConfig(
        id: 'vision-profile',
        name: '识图测试',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'text-test-model',
        visionModel: 'vision-test-model',
        apiKey: 'synthetic-vision-key',
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final image = await File('${tmp.path}/certificate.png').writeAsBytes(
        img.encodePng(img.Image(width: 1700, height: 20, numChannels: 4)),
      );
      final invalid = await File(
        '${tmp.path}/corrupt.png',
      ).writeAsString('not an image');
      var endpointError = false;
      RequestOptions? sent;
      final adapter = _SspTestAdapter((request) {
        sent = request;
        if (endpointError) {
          return jsonEncode({
            'error': {'message': 'synthetic-endpoint-secret'},
          });
        }
        return jsonEncode({
          'choices': [
            {
              'message': {
                'role': 'assistant',
                'content': jsonEncode({
                  'type': 'contest',
                  'name': '示例竞赛',
                  'date': '2025年6月1日',
                  'confidence': 'low',
                  'reason': '示例依据',
                }),
              },
              'finish_reason': 'stop',
            },
          ],
        });
      });
      Future<({int code, String out, String err})> runScan(List<String> args) =>
          run(
            ['materials', 'scan', ...args],
            kernelOpener: ({dataDir, account}) async {
              final current = await opener()(
                dataDir: dataDir,
                account: account,
              );
              current.aiDio.httpClientAdapter = adapter;
              return current;
            },
          );

      for (final flag in ['--cached', '--no-refresh']) {
        final offline = await runScan([image.path, flag]);
        expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
      }
      final bad = await runScan([invalid.path]);
      expect(jsonDecode(bad.out)['error']['code'], 'usage');
      expect(adapter.requests, 0);

      final result = await runScan([image.path]);
      expect(adapter.requests, 1, reason: result.out + result.err);
      expect(result.code, 0, reason: result.out + result.err);
      expect(jsonDecode(result.out)['data'], {
        'draft': {
          'typeId': 'contest',
          'name': '示例竞赛',
          'dateIso': '2025-06-01',
          'org': '',
          'level': 0,
          'opt': 0,
          'note': 'AI 识别，请核对；示例依据；（模型自评把握不大）',
        },
        'confidence': 'low',
        'recognizedLevelIndex': null,
        'recognizedOptionIndex': null,
        'saved': false,
      });
      final request = sent!;
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      final body = request.data is String
          ? jsonDecode(request.data as String)
          : request.data;
      expect(body['model'], 'vision-test-model');
      expect(body['stream'], false);
      expect(body['tools'], isNull);
      final content = (body['messages'] as List).last['content'] as List;
      final url =
          content.singleWhere(
                (part) => part['type'] == 'image_url',
              )['image_url']['url']
              as String;
      expect(url, startsWith('data:image/jpeg;base64,'));
      final jpeg = img.decodeJpg(base64Decode(url.split(',').last));
      expect(jpeg!.width, 1600);
      expect(jpeg.getPixel(0, 0).r, greaterThan(240));
      await seedAccount();
      final ledger = await run(['materials', '--cached']);
      expect(jsonDecode(ledger.out)['data']['items'], isEmpty);

      endpointError = true;
      final failure = await runScan([image.path, '--verbose']);
      expect(jsonDecode(failure.out)['error']['code'], 'network_failed');
      expect(
        failure.out + failure.err,
        isNot(contains('synthetic-vision-key')),
      );
      expect(
        failure.out + failure.err,
        isNot(contains('synthetic-endpoint-secret')),
      );
    },
  );

  test('materials images-to-pdf exports locally without an account', () async {
    final image = File('${tmp.path}/image.png');
    await image.writeAsBytes(img.encodePng(img.Image(width: 12, height: 20)));
    final invalid = await File(
      '${tmp.path}/invalid.png',
    ).writeAsString('invalid');
    final output = File('${tmp.path}/export.pdf');
    Future<({int code, String out, String err})> export(List<String> paths) =>
        run(['materials', 'images-to-pdf', ...paths, '--output', output.path]);

    final bad = await export([image.path, invalid.path]);
    final error = jsonDecode(bad.out)['error'];
    expect(error['code'], 'usage');
    expect(error['message'], contains('第 2 张'));
    expect(await output.exists(), isFalse);

    final result = await export([image.path, image.path]);
    expect(result.code, 0, reason: result.out + result.err);
    final saved = await output.readAsBytes();
    expect(ascii.decode(saved.take(5).toList()), '%PDF-');
    expect(jsonDecode(result.out)['data'], {
      'path': output.absolute.path,
      'pageCount': 2,
      'bytes': saved.length,
    });

    final duplicate = await export([image.path]);
    expect(jsonDecode(duplicate.out)['error']['code'], 'usage');
    expect(await output.readAsBytes(), saved);
  });

  test('AI personal tools stay hidden without a saved account', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    const config = AiConfig(
      id: 'public-only-profile',
      name: '公共模式',
      presetId: 'custom',
      baseUrl: 'https://models.example.invalid/v1',
      model: 'public-only-model',
      apiKey: 'synthetic-public-key',
      stream: false,
    );
    await (await kernel.box(aiSettingsBoxName)).put(
      aiSettingsStorageKey,
      jsonEncode(
        AiSettings(profiles: const [config], activeId: config.id).toJson(),
      ),
    );
    RequestOptions? sent;
    kernel.aiDio.httpClientAdapter = _SspTestAdapter((request) {
      sent = request;
      return jsonEncode({
        'choices': [
          {
            'message': {'role': 'assistant', 'content': '通用回答。'},
            'finish_reason': 'stop',
          },
        ],
      });
    });

    final result = await run(['ai', 'chat', '你好']);

    expect(result.code, 0, reason: result.out + result.err);
    final body = sent!.data is String
        ? jsonDecode(sent!.data as String) as Map<String, dynamic>
        : Map<String, dynamic>.from(sent!.data as Map);
    final toolNames = ((body['tools'] as List).cast<Map>())
        .map((tool) => (tool['function'] as Map)['name'])
        .toSet();
    expect(
      toolNames,
      containsAll(['search_rules', 'read_rule', 'get_school_calendar']),
    );
    expect(toolNames, isNot(contains('get_student_info')));
    expect(toolNames, isNot(contains('get_grades')));
    expect(jsonDecode(result.out)['data']['context'], 'public-tools-only');
  });

  test(
    'explicit unsaved AI account does not fall back to another account',
    () async {
      await seedAccount(cardNumber: '2202500001');
      final kernel = AppKernel.instance;
      const config = AiConfig(
        id: 'account-profile',
        name: '账号绑定测试',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        model: 'account-model',
        apiKey: 'synthetic-account-key',
        stream: false,
      );
      await (await kernel.box(aiSettingsBoxName)).put(
        aiSettingsStorageKey,
        jsonEncode(
          AiSettings(profiles: const [config], activeId: config.id).toJson(),
        ),
      );
      final adapter = _SspTestAdapter((_) => fail('AI request must not start'));
      kernel.aiDio.httpClientAdapter = adapter;

      final result = await run([
        'ai',
        'chat',
        '我的成绩如何？',
        '--account',
        '2202500002',
      ]);

      expect(jsonDecode(result.out)['error']['code'], 'not_logged_in');
      expect(adapter.requests, 0);
    },
  );

  test(
    'settings command reads and updates the GUI preference stores',
    () async {
      final initial = await run(['settings', 'show']);
      expect(initial.code, 0, reason: initial.out);
      expect(jsonDecode(initial.out)['data']['themeMode'], 'system');
      expect(jsonDecode(initial.out)['data']['themeAccent'], 'campusRed');
      expect(jsonDecode(initial.out)['data']['homeLayout'], 'grid');
      expect(jsonDecode(initial.out)['data']['campusMapStyle'], isNull);
      expect(jsonDecode(initial.out)['data']['scheduleDisplay'], {
        'showSaturday': true,
        'showSunday': true,
        'showGridLines': true,
      });
      expect(jsonDecode(initial.out)['data']['homeworkDeadline'], {
        'thresholdDays': 3,
        'beforeThreshold': 'daysAndHours',
        'afterThreshold': 'days',
      });
      final human = await run(['--human', 'settings', 'show']);
      expect(human.out, contains('主题色 campusRed'));
      final initialData =
          jsonDecode(initial.out)['data'] as Map<String, dynamic>;
      expect(initialData['alertsAnyEnabled'], isFalse);
      expect(initialData['alerts']['electricityEnabled'], isFalse);
      expect(initialData['chaoxingNoticePush'], {
        'enabled': false,
        'intervalMinutes': 15,
      });

      final theme = await run(['settings', 'set', 'theme_mode', 'dark']);
      expect(theme.code, 0, reason: theme.out);
      expect(jsonDecode(theme.out)['data']['themeMode'], 'dark');
      final accent = await run([
        'settings',
        'set',
        'theme_accent',
        'stoneBlue',
      ]);
      expect(accent.code, 0, reason: accent.out);
      expect(jsonDecode(accent.out)['data']['themeAccent'], 'stoneBlue');

      final mapStyle = await run([
        'settings',
        'set',
        'campus_map_style',
        'dark',
      ]);
      expect(mapStyle.code, 0, reason: mapStyle.out);
      expect(jsonDecode(mapStyle.out)['data']['campusMapStyle'], 'dark');
      final followMapTheme = await run([
        'settings',
        'set',
        'campus_map_style',
        'follow-theme',
      ]);
      expect(followMapTheme.code, 0, reason: followMapTheme.out);
      expect(jsonDecode(followMapTheme.out)['data']['campusMapStyle'], isNull);
      final invalidMapStyle = await run([
        'settings',
        'set',
        'campus_map_style',
        'auto',
      ]);
      expect(jsonDecode(invalidMapStyle.out)['error']['code'], 'usage');

      final layout = await run(['settings', 'set', 'home_layout', 'sidebar']);
      expect(layout.code, 0, reason: layout.out);
      expect(jsonDecode(layout.out)['data']['homeLayout'], 'sidebar');

      final campus = await run(['settings', 'set', 'my_campus', 'mailu']);
      expect(campus.code, 0, reason: campus.out);
      expect(jsonDecode(campus.out)['data']['myCampus'], 'mailu');

      for (final pair in const [
        ('alerts_electricity_enabled', 'true'),
        ('alerts_electricity_mode', 'c'),
        ('alerts_electricity_threshold', '18.5'),
        ('alerts_electricity_days_threshold', '3'),
        ('alerts_net_fee_enabled', 'true'),
        ('alerts_net_fee_days', '5'),
        ('alerts_net_fee_manual_expire_on', '2026-12-31'),
        ('alerts_grade_enabled', 'true'),
        ('alerts_grade_score_enabled', 'true'),
        ('alerts_rank_enabled', 'true'),
        ('alerts_tice_enabled', 'true'),
        ('alerts_volunteer_enabled', 'true'),
        ('chaoxing_notice_push_enabled', 'true'),
        ('chaoxing_notice_push_interval_minutes', '30'),
        ('schedule_show_saturday', 'false'),
        ('schedule_show_sunday', 'false'),
        ('schedule_show_grid_lines', 'false'),
        ('homework_deadline_threshold_days', '5'),
        ('homework_deadline_before_threshold', 'hours'),
        ('homework_deadline_after_threshold', 'daysAndHours'),
      ]) {
        final changed = await run(['settings', 'set', pair.$1, pair.$2]);
        expect(changed.code, 0, reason: '${pair.$1}: ${changed.out}');
      }
      final configured = await run(['settings', 'show']);
      final configuredData =
          jsonDecode(configured.out)['data'] as Map<String, dynamic>;
      expect(configuredData['alertsAnyEnabled'], isTrue);
      expect(configuredData['alerts'], containsPair('electricityMode', 'c'));
      expect(
        configuredData['alerts'],
        containsPair('electricityThreshold', 18.5),
      );
      expect(configuredData['alerts'], containsPair('netFeeDays', 5));
      expect(
        configuredData['alerts'],
        containsPair('netFeeManualExpireOn', '2026-12-31'),
      );
      expect(configuredData['alerts'], containsPair('gradeScoreEnabled', true));
      expect(configuredData['alerts'], containsPair('volunteerEnabled', true));
      expect(configuredData['chaoxingNoticePush'], {
        'enabled': true,
        'intervalMinutes': 30,
      });
      expect(configuredData['scheduleDisplay'], {
        'showSaturday': false,
        'showSunday': false,
        'showGridLines': false,
      });
      expect(configuredData['homeworkDeadline'], {
        'thresholdDays': 5,
        'beforeThreshold': 'hours',
        'afterThreshold': 'daysAndHours',
      });

      final guiAlerts = AlertPrefsStore();
      addTearDown(guiAlerts.dispose);
      await guiAlerts.ensureLoaded();
      expect(guiAlerts.prefs.electricityThreshold, 18.5);
      expect(guiAlerts.prefs.netFeeManualExpireOn, DateTime(2026, 12, 31));
      final guiPush = ChaoxingNoticePushPrefsStore();
      addTearDown(guiPush.dispose);
      await guiPush.ensureLoaded();
      expect(guiPush.config.enabled, isTrue);
      expect(guiPush.config.safeIntervalMinutes, 30);
      final guiSchedule = ScheduleDisplayPrefsStore();
      addTearDown(guiSchedule.dispose);
      await guiSchedule.ensureLoaded();
      expect(guiSchedule.prefs.showSaturday, isFalse);
      expect(guiSchedule.prefs.showSunday, isFalse);
      expect(guiSchedule.prefs.showGridLines, isFalse);
      final guiDeadline = HomeworkDeadlinePrefsStore();
      addTearDown(guiDeadline.dispose);
      await guiDeadline.ensureLoaded();
      expect(guiDeadline.value.thresholdDays, 5);
      expect(guiDeadline.value.beforeThreshold, HomeworkDeadlineFormat.hours);
      expect(
        guiDeadline.value.afterThreshold,
        HomeworkDeadlineFormat.daysAndHours,
      );
      await guiSchedule.save(guiSchedule.prefs.copyWith(showSunday: true));
      await guiDeadline.save(guiDeadline.value.copyWith(thresholdDays: 7));

      final invalidThreshold = await run([
        'settings',
        'set',
        'alerts_electricity_threshold',
        '100001',
      ]);
      expect(jsonDecode(invalidThreshold.out)['error']['code'], 'usage');
      final invalidInterval = await run([
        'settings',
        'set',
        'chaoxing_notice_push_interval_minutes',
        '20',
      ]);
      expect(jsonDecode(invalidInterval.out)['error']['code'], 'usage');
      final clearManualDate = await run([
        'settings',
        'set',
        'alerts_net_fee_manual_expire_on',
        'none',
      ]);
      expect(clearManualDate.code, 0, reason: clearManualDate.out);
      expect(
        jsonDecode(
          clearManualDate.out,
        )['data']['alerts']['netFeeManualExpireOn'],
        '',
      );

      final invalid = await run(['settings', 'set', 'theme_mode', 'neon']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
      final invalidAccent = await run([
        'settings',
        'set',
        'theme_accent',
        'neon',
      ]);
      expect(jsonDecode(invalidAccent.out)['error']['code'], 'usage');
      for (final pair in const [
        ('schedule_show_saturday', 'on'),
        ('homework_deadline_threshold_days', '31'),
        ('homework_deadline_before_threshold', 'minutes'),
      ]) {
        final rejected = await run(['settings', 'set', pair.$1, pair.$2]);
        expect(
          jsonDecode(rejected.out)['error']['code'],
          'usage',
          reason: pair.$1,
        );
      }
      final persisted = await run(['settings', 'show', '--cached']);
      expect(persisted.code, 0, reason: persisted.out);
      final persistedData = jsonDecode(persisted.out)['data'];
      expect(persistedData['scheduleDisplay'], {
        'showSaturday': false,
        'showSunday': true,
        'showGridLines': false,
      });
      expect(persistedData['homeworkDeadline'], {
        'thresholdDays': 7,
        'beforeThreshold': 'hours',
        'afterThreshold': 'daysAndHours',
      });
    },
  );

  test('settings GUID management shares storage and never echoes the identifier', () async {
    const guid = '00000000-0000-4000-8000-000000000000';
    var kernelOpened = false;
    final cachedWrite = await run([
      'settings',
      'guid',
      'set',
      '--stdin',
      '--cached',
    ], kernelOpener: ({dataDir, account}) async {
      kernelOpened = true;
      throw StateError('cached write must be rejected before opening the kernel');
    });
    expect(cachedWrite.code, CliErrorCode.usage.exitCode);
    expect(jsonDecode(cachedWrite.out)['error']['code'], 'usage');
    expect(kernelOpened, isFalse);

    final unset = await run(['settings', 'guid', 'status', '--cached']);
    expect(unset.code, 0, reason: unset.out);
    expect(jsonDecode(unset.out)['data'], {'configured': false});

    final saved = await run(
      ['settings', 'guid', 'set', '--stdin'],
      readInputLine: () async => jsonEncode({'guid': 'https://example.test/?platformUsername=$guid'}),
    );
    expect(saved.code, 0, reason: saved.out);
    expect(saved.out, isNot(contains(guid)));
    expect(jsonDecode(saved.out)['data'], {'configured': true, 'updated': true});

    final status = await run(['settings', 'guid', 'status']);
    expect(status.code, 0, reason: status.out);
    expect(jsonDecode(status.out)['data'], {
      'configured': true,
      'masked': '00000000…',
    });
    expect(status.out, isNot(contains(guid)));

    final invalid = await run(
      ['settings', 'guid', 'set', '--stdin'],
      readInputLine: () async => jsonEncode({'guid': 'not-a-guid'}),
    );
    expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    expect(invalid.out, isNot(contains('not-a-guid')));

    final unconfirmed = await run(['settings', 'guid', 'clear']);
    expect(jsonDecode(unconfirmed.out)['error']['code'], 'usage');
    final cleared = await run(['settings', 'guid', 'clear', '--force']);
    expect(cleared.code, 0, reason: cleared.out);
    expect(jsonDecode(cleared.out)['data'], {'configured': false, 'updated': true});
  });

  test('settings home-grid reads GUI layouts and GUI reads imports and resets', () async {
    final initial = await run(['settings', 'home-grid', '--cols', '2', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    final data = jsonDecode(initial.out)['data'];
    expect(data['savedLayout'], isNull);
    expect(data['services'], homeServiceTitles);
    final defaultTiles = data['displayLayout']['tiles'] as List;
    expect(defaultTiles, hasLength(homeServiceTitles.length));
    expect(defaultTiles.take(3), [
      {'titles': ['AI助手'], 'cells': [[0, 0]]},
      {'titles': ['填表助手'], 'cells': [[1, 0]]},
      {'titles': ['培养方案'], 'cells': [[0, 1]]},
    ]);

    const guiLayout = {
      'v': 1, 'cols': 4,
      'tiles': [{
        'titles': ['AI助手', '填表助手'],
        'cells': [[1, 0], [2, 0]],
      }],
    };
    await opener()();
    final initialStore = HomeGridStore();
    try {
      await initialStore.save(HomeGridLayout.parse(guiLayout)!);
    } finally {
      initialStore.dispose();
    }
    final show = await run(['settings', 'home-grid', 'show', '--cols', '2']);
    expect(show.code, 0, reason: show.out);
    final shown = jsonDecode(show.out)['data'];
    expect(shown['savedLayout'], guiLayout);
    final previewTiles = shown['displayLayout']['tiles'] as List;
    expect(previewTiles.first, {
      'titles': ['培养方案'], 'cells': [[0, 0]],
    });
    expect(previewTiles.where((tile) => tile['titles'].contains('AI助手')).single, {
      'titles': ['AI助手', '填表助手'], 'cells': [[0, 1], [1, 1]],
    });

    const imported = {
      'v': 1, 'cols': 4,
      'tiles': [{
        'titles': ['课表', '成绩'],
        'cells': [[2, 0], [2, 1]],
      }],
    };
    final applied = await run(
      ['settings', 'home-grid', 'apply', '--stdin'],
      readInputLine: () async => jsonEncode(imported),
    );
    expect(applied.code, 0, reason: applied.out);
    expect(jsonDecode(applied.out)['data']['savedLayout'], imported);

    Future<HomeGridLayout?> loadFromGui() async {
      await opener()();
      final store = HomeGridStore();
      try {
        await store.ensureLoaded();
        return store.layout;
      } finally {
        store.dispose();
      }
    }

    expect((await loadFromGui())?.toJson(), imported);
    final noForce = await run(['settings', 'home-grid', 'reset']);
    expect(noForce.code, CliErrorCode.usage.exitCode);
    expect((await loadFromGui())?.toJson(), imported);
    final reset = await run(['settings', 'home-grid', 'reset', '--force']);
    expect(reset.code, 0, reason: reset.out);
    expect(await loadFromGui(), isNull);
  });

  test('settings home-grid rejects malformed imports and offline writes', () async {
    const saved = {
      'v': 1, 'cols': 4,
      'tiles': [{'titles': ['AI助手'], 'cells': [[1, 0]]}],
    };
    Future<({int code, String out, String err})> apply(Object? raw) => run(
      ['settings', 'home-grid', 'apply', '--stdin'],
      readInputLine: () async => jsonEncode(raw),
    );
    final initial = await apply(saved);
    expect(initial.code, 0, reason: initial.out);
    for (final invalid in [
      {...saved, 'v': 2},
      {...saved, 'cols': '4'},
      {...saved, 'tiles': [...saved['tiles'] as List, null]},
      {...saved, 'tiles': [{'titles': ['未知入口'], 'cells': [[0, 0]]}]},
      {...saved, 'tiles': [{'titles': ['AI助手'], 'cells': [[0.5, 0]]}]},
      {...saved, 'tiles': [{'titles': ['AI助手'], 'cells': [[4, 0]]}]},
      {...saved, 'tiles': [
        {'titles': ['AI助手'], 'cells': [[1, 0]]},
        {'titles': ['填表助手'], 'cells': [[1, 0]]},
      ]},
      {...saved, 'tiles': [
        {'titles': ['AI助手', '填表助手'], 'cells': [[0, 0], [2, 0]]},
      ]},
    ]) {
      final result = await apply(invalid);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
    }
    for (final flags in [['apply', '--stdin', '--no-refresh'],
        ['reset', '--force', '--cached']]) {
      final result = await run(
        ['settings', 'home-grid', ...flags],
        readInputLine: () async => fail('offline write must not read stdin'),
        kernelOpener: ({dataDir, account}) async =>
            fail('offline write must not open the kernel'),
      );
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
    }
    final shown = await run(['settings', 'home-grid', 'show', '--no-refresh']);
    expect(jsonDecode(shown.out)['data']['savedLayout'], saved);
  });

  test('settings and the GUI share the three calendar display preferences', () async {
    const style = 'calendar_badge_style';
    const military = 'calendar_always_show_military';
    const category = 'calendar_filter_by_category';
    Object? display(String out) => jsonDecode(out)['data']['calendarDisplay'];

    final initial = await run(['settings', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(display(initial.out), {
      'badgeStyle': 'underNumber',
      'alwaysShowMilitary': false,
      'filterByCategory': true,
    });

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final store = gui.read(calendarPrefsStoreProvider);
    await store.ensureLoaded();
    await store.save(store.prefs.copyWith(
      badgeStyle: CalendarBadgeStyle.cornerTag,
      alwaysShowMilitary: true,
      filterByCategory: false,
    ));
    final readback = await run(['settings', 'show', '--cached']);
    expect(readback.code, 0, reason: readback.out);
    expect(display(readback.out), {
      'badgeStyle': 'cornerTag',
      'alwaysShowMilitary': true,
      'filterByCategory': false,
    });

    for (final pair in [
      (style, 'filledCell'),
      (military, 'false'),
      (category, 'true'),
    ]) {
      final changed = await run(['settings', 'set', pair.$1, pair.$2]);
      expect(changed.code, 0, reason: changed.out);
    }
    await AppKernel.open(dataDir: tmp.path);
    final reloadedGui = ProviderContainer();
    addTearDown(reloadedGui.dispose);
    final reloaded = reloadedGui.read(calendarPrefsStoreProvider);
    await reloaded.ensureLoaded();
    final expected = {
      'badgeStyle': 'filledCell',
      'alwaysShowMilitary': false,
      'filterByCategory': true,
    };
    expect(reloaded.prefs.toJson(), expected);

    for (final args in [
      ['settings', 'set', style, 'unknown'],
      ['settings', 'set', military, 'yes'],
      ['settings', 'set', category, 'off'],
      ['--cached', 'settings', 'set', category, 'false'],
    ]) {
      final rejected = await run(args);
      expect(rejected.code, 2, reason: rejected.out);
      expect(jsonDecode(rejected.out)['error']['code'], 'usage');
    }
    expect(display((await run(['settings', '--cached'])).out), expected);
  });

  test('settings and the GUI share class reminder preferences', () async {
    const enabled = 'class_reminder_enabled';
    const lead = 'class_reminder_lead_minutes';
    Object? prefs(String out) => jsonDecode(out)['data']['classReminder'];

    final initial = await run(['settings', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(prefs(initial.out), {'enabled': true, 'leadMinutes': 30});

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final store = gui.read(classReminderPrefsStoreProvider);
    await store.ensureLoaded();
    await store.save(store.prefs.copyWith(enabled: false, leadMinutes: 45));
    final readback = await run(['settings', '--cached']);
    expect(readback.code, 0, reason: readback.out);
    expect(prefs(readback.out), {'enabled': false, 'leadMinutes': 45});

    final toggle = await run(['settings', 'set', enabled, 'true']);
    expect(toggle.code, 0, reason: toggle.out);
    expect(prefs(toggle.out), {'enabled': true, 'leadMinutes': 45});
    final advance = await run(['settings', 'set', lead, '10']);
    expect(advance.code, 0, reason: advance.out);

    await AppKernel.open(dataDir: tmp.path);
    final reopenedGui = ProviderContainer();
    addTearDown(reopenedGui.dispose);
    final reopened = reopenedGui.read(classReminderPrefsStoreProvider);
    await reopened.ensureLoaded();
    final expected = {'enabled': true, 'leadMinutes': 10};
    expect(reopened.prefs.toJson(), expected);

    for (final args in [
      ['settings', 'set', enabled, 'yes'],
      ['settings', 'set', lead, '12'],
      ['settings', 'set', lead, '61'],
      ['settings', 'set', lead, '20', '--cached'],
    ]) {
      final result = await run(args);
      expect(result.code, 2, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    }
    expect(prefs((await run(['settings', '--cached'])).out), expected);
  });

  test('settings alert status only reads the selected account desktop ledger', () async {
    const owner = '2202500001';
    const active = '2202500002';
    await seedAccount(cardNumber: owner);
    await seedAccount(cardNumber: active);
    final checkedAt = DateTime.utc(2026, 9, 22, 8);
    final ledger = AlertState(
      account: owner,
      lastCheckAt: checkedAt,
      lastResult: '检查完成',
      electricityStatus: '电费状态示例',
      gradeStatus: '成绩状态示例',
      gradeNames: const ['不应输出的内部课程样本'],
    );
    await const AlertStateStore().write(ledger);
    final offline = await run([
      'settings', 'alerts-status', '--cached', '--account', owner,
    ]);
    expect(offline.code, 0, reason: offline.out);
    final payload = jsonDecode(offline.out);
    expect(payload['meta']['source'], 'desktop-alert-ledger');
    expect(payload['data']['lastCheckAt'], checkedAt.toIso8601String());
    expect(payload['data']['lastResult'], '检查完成');
    expect(payload['data']['statuses'], {
      'electricity': '电费状态示例', 'netFee': null, 'grade': '成绩状态示例',
      'gradeScore': null, 'rank': null, 'tice': null, 'volunteer': null,
    });
    expect(offline.out, isNot(contains('不应输出的内部课程样本')));

    final other = await run(['settings', 'alerts-status']);
    expect(other.code, 0, reason: other.out);
    final otherData = jsonDecode(other.out)['data'];
    expect(otherData['account'], active);
    expect(otherData['lastCheckAt'], isNull);
    expect(otherData['lastResult'], isNull);
    expect((otherData['statuses'] as Map).values, everyElement(isNull));
    expect(other.out, isNot(contains(owner)));
    await opener()();
    expect((await const AlertStateStore().read()).toJson(), ledger.toJson());

    final unknown = await run([
      'settings', 'alerts-status', '--account', '2202500003',
    ]);
    expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');
    final invalid = await run(['settings', 'alerts-status', '--force']);
    expect(jsonDecode(invalid.out)['error']['code'], 'usage');
  });

  test('settings alerts-check reports when every alert is disabled', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final ledger = AlertState(account: account, netFeeAlertedFor: '2026-11-05');
    await AppKernel.instance.desktopAlertStateStore().write(ledger);

    final preview = await run(['settings', 'alerts-check', '--account', account]);
    expect(preview.code, 0, reason: preview.out);
    final data = jsonDecode(preview.out)['data'];
    expect(data['preview'], isTrue);
    expect(data['checkStatus'], 'disabled');
    expect(data['checkedAt'], isNull);
    expect((data['statuses'] as Map).values, everyElement(isNull));
    expect(data['candidates'], isEmpty);
    await opener()();
    expect((await const AlertStateStore().read()).toJson(), ledger.toJson());
  });

  test('settings alerts-check previews desktop alerts without consuming them', () async {
    const account = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: account);
    await seedAccount(cardNumber: other);
    final kernel = AppKernel.instance;
    final ledger = AlertState(account: other, netFeeAlertedFor: '2026-11-05');
    await kernel.desktopAlertStateStore().write(ledger);
    for (final (key, value) in [
      ('alerts_electricity_enabled', 'true'),
      ('alerts_net_fee_enabled', 'true'),
      ('alerts_net_fee_manual_expire_on', '2026-11-05'),
      ('alerts_grade_enabled', 'true'),
      ('alerts_grade_score_enabled', 'true'),
    ]) {
      expect((await run(['settings', 'set', key, value])).code, 0);
    }
    var ticeRequests = 0;
    kernel.ticeDio.httpClientAdapter = _SspTestAdapter((_) {
      ticeRequests++;
      return '{}';
    });
    const args = ['settings', 'alerts-check', '--account', account];
    for (final flag in ['--cached', '--no-refresh']) {
      final rejected = await run([...args, flag]);
      expect(jsonDecode(rejected.out)['error']['code'], 'usage');
    }
    final unknown = await run([
      'settings', 'alerts-check', '--account', '2202500003',
    ]);
    expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');

    for (var i = 0; i < 2; i++) {
      final preview = await run(args);
      expect(preview.code, 0, reason: preview.out);
      final data = jsonDecode(preview.out)['data'];
      expect(data['account'], account);
      expect(data['preview'], isTrue);
      expect(data['checkStatus'], 'checked');
      expect(data['checkedAt'], '2026-11-04T10:00:00.000');
      expect(data['statuses']['electricity'], contains('未绑定'));
      expect(data['statuses']['grade'], contains('没取到'));
      expect(data['statuses']['gradeScore'], contains('没取到'));
      expect(data['statuses']['tice'], contains('未开启'));
      expect(data['candidates'], [containsPair('id', 970001)]);
    }
    expect(ticeRequests, 0);
    await opener()();
    expect((await const AlertStateStore().read()).toJson(), ledger.toJson());
  });

  test('settings alerts-check uses one IMS response without refreshing the grades cache', () async {
    const account = '2202500001';
    const course = '示例课程';
    await seedAccount(cardNumber: account);
    for (final key in ['alerts_grade_enabled', 'alerts_grade_score_enabled']) {
      expect((await run(['settings', 'set', key, 'true'])).code, 0);
    }
    final kernel = await opener()();
    await (await kernel.imsSessionStore()).write(account, '<REDACTED>');
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><yhxh>$account</yhxh><rxnj>2025</rxnj></data>',
    ));
    final cache = GradesLocalDataSource(
      await kernel.accountBox(gradesCacheBoxName, account: account),
    );
    const query = GradesQueryParams(
      enrollYear: '2025', timeLimit: TimeLimit.sinceEnrollment,
    );
    await cache.saveGrades(query, GradesResult(grades: [Grade.fromMap({
      'courseName': course, 'score': '80',
    })]));
    final ledger = AlertState(
      account: account, gradeSeeded: true, gradeScoreSeeded: true,
      gradeNames: const [course], gradeScores: const {course: '80'},
    );
    await kernel.desktopAlertStateStore().write(ledger);
    final requests = <RequestOptions>[];
    final remote = _SspTestAdapter((request) {
      requests.add(request);
      return '<table style="border:none"><tr><td>学年学期：2025-2026学年第一学期</td></tr></table>'
          '<table><tbody><tr><td>1</td><td>[DEMO1] $course</td><td>2</td>'
          '<td>选修课</td><td>初修</td><td>考试</td><td>85</td>'
          '<td>0</td><td>0</td><td>0</td></tr></tbody></table>';
    });
    final preview = await run(['settings', 'alerts-check'],
      kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        (await opened.imsDio(account: account)).httpClientAdapter = remote;
        return opened;
      },
    );
    expect(preview.code, 0, reason: preview.out);
    expect(requests, hasLength(1));
    expect(requests.single.uri.path, '/student/xscj.stuckcj_data10421.jsp');
    final body = Uri.splitQueryString(requests.single.data as String, encoding: latin1);
    expect(body, containsPair('rxnj', '2025'));
    expect(body, containsPair('sjxz', TimeLimit.sinceEnrollment.value));
    final data = jsonDecode(preview.out)['data'];
    expect(data['statuses']['grade'], contains('没有新增 / 撤回'));
    expect(data['statuses']['gradeScore'], '1 门课程分数变了');
    expect(data['candidates'], [containsPair('body', contains('80 → 85'))]);
    final reopened = await opener()();
    final saved = await reopened.gradesRepository(account: account);
    expect(saved.getCachedGrades(query)?.grades.single.score, '80');
    expect((await const AlertStateStore().read()).toJson(), ledger.toJson());
  });

  test('settings notice push status reads only the selected account ledger', () async {
    const owner = '2202500001';
    const active = '2202500002';
    await seedAccount(cardNumber: owner);
    await seedAccount(cardNumber: active);
    final kernel = AppKernel.current!;
    final box = await kernel.typedBox<String>('chaoxingPrefs');
    const raw = '{"account":"$owner","lastCheckAt":"2026-09-22T08:00:00.000Z",'
        '"lastResult":"通知检查示例","lastNewCount":3,"seenIds":["internal-notice-id"]}';
    await box.put('noticePushState', raw);

    final offline = await run([
      'settings', 'notice-push-status', '--cached', '--account', owner,
    ]);
    expect(offline.code, 0, reason: offline.out);
    expect(jsonDecode(offline.out)['data'], {
      'account': owner,
      'lastCheckAt': '2026-09-22T08:00:00.000Z',
      'lastResult': '通知检查示例',
      'lastNewCount': 3,
      'challengeUntil': null,
      'sessionBlockedUntil': null,
    });
    expect(offline.out, isNot(contains('internal-notice-id')));
    final other = await run(['settings', 'notice-push-status']);
    expect(other.code, 0, reason: other.out);
    expect(jsonDecode(other.out)['data']['account'], active);
    expect(jsonDecode(other.out)['data']['lastNewCount'], isNull);
    expect(other.out, isNot(contains(owner)));
    final reopened = await opener()();
    expect((await reopened.typedBox<String>('chaoxingPrefs')).get('noticePushState'), raw);
  });

  test('settings IMS status is local; refresh keeps a healthy session', () async {
    const account = '2202500001';
    const other = '2202500002';
    const sessionSecret = 'synthetic-ims-session-token';
    await seedAccount(cardNumber: account);
    await seedAccount(cardNumber: other);
    await (await AppKernel.current!.imsSessionStore()).write(account, sessionSecret);
    final probe = _SspTestAdapter((request) {
      expect(request.uri.path, '/jw/common/getStuGradeSpeciatyInfo.action');
      expect(request.headers['Cookie'], 'JSESSIONID=$sessionSecret');
      return '{"status":"200"}';
    });
    final cas = _SspTestAdapter((_) => throw StateError('CAS must not run'));
    const target = account;
    Future<AppKernel> open({String? dataDir, String? account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.loginDio.httpClientAdapter = cas;
      kernel.imsSessionForAccount(target).dio.httpClientAdapter = probe;
      return kernel;
    }

    final offline = await run([
      'settings', 'ims-session', '--account', account, '--cached',
    ], kernelOpener: open);
    expect(offline.code, 0, reason: offline.out);
    final status = jsonDecode(offline.out)['data'];
    expect(status['account'], account);
    expect(status['hasSession'], isTrue);
    expect(status['phase'], 'ready');
    expect(status['issuedAt'], isNull);
    expect(offline.out, isNot(contains(sessionSecret)));
    expect(probe.requests, 0);

    final refreshed = await run([
      'settings', 'ims-session', 'refresh', '--account', account,
    ], kernelOpener: open);
    expect(refreshed.code, 0, reason: refreshed.out);
    final data = jsonDecode(refreshed.out)['data'];
    expect(data['probe'], 'alive');
    expect(data['renewed'], isFalse);
    expect(refreshed.out, isNot(contains(sessionSecret)));
    expect(probe.requests, 1);
    expect(cas.requests, 0);
    final reopened = await opener()();
    expect((await reopened.currentAccountRecord())?.cardNumber, other);
  });

  test('settings IMS refresh renews an expired session and persists it', () async {
    const target = '2202500001';
    const other = '2202500002';
    const oldToken = 'synthetic-expired-ims';
    const newToken = 'synthetic-fresh-ims';
    const otherToken = 'synthetic-other-ims';
    const tgc = 'synthetic-ims-tgc';
    const ticket = 'synthetic-ims-ticket';
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    final initial = AppKernel.current!;
    final initialStore = await initial.imsSessionStore();
    await initialStore.write(target, oldToken);
    await initialStore.write(other, otherToken);
    await AuthLocalDataSource(await initial.box(authBoxName)).saveTgc(target, tgc);

    final calls = <String>[];
    final cas = _SspTestAdapter((request) {
      calls.add('cas');
      expect(request.uri.path, '/cas/login');
      expect(request.headers['Cookie'], contains(tgc));
      return '';
    }, location: (_) =>
        'https://jwxt.jxufe.edu.cn/jxcjcaslogin?ticket=$ticket&gid_=synthetic-gid');
    final ims = _SspTestAdapter((request) {
      if (request.uri.path.endsWith('getStuGradeSpeciatyInfo.action')) {
        calls.add('probe');
        expect(request.headers['Cookie'], 'JSESSIONID=$oldToken');
        return "<script>alert('温馨提示：凭证已失效，请重新登录!');</script>";
      }
      expect(request.uri.path, '/jxcjcaslogin');
      if (request.uri.queryParameters.containsKey('ticket')) {
        calls.add('activate');
        expect(request.uri.queryParameters['ticket'], ticket);
        expect(request.headers['Cookie'], 'JSESSIONID=$newToken');
      } else {
        calls.add('issue');
        expect(request.uri.queryParameters['gid_'], 'synthetic-gid');
      }
      return '';
    }, setCookie: (request) => request.uri.path == '/jxcjcaslogin' &&
        !request.uri.queryParameters.containsKey('ticket')
        ? 'JSESSIONID=$newToken; Path=/' : null);

    final refreshed = await run([
      'settings', 'ims-session', 'refresh', '--account', target, '--verbose',
    ], kernelOpener: ({dataDir, account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.loginDio.httpClientAdapter = cas;
      kernel.imsSessionForAccount(target).dio.httpClientAdapter = ims;
      return kernel;
    });
    expect(refreshed.code, 0, reason: refreshed.out);
    expect(calls, ['probe', 'cas', 'issue', 'activate']);
    final data = jsonDecode(refreshed.out)['data'];
    expect(data['hasSession'], isTrue);
    expect(data['phase'], 'ready');
    expect(data['issuedAt'], isA<String>());
    expect(data['probe'], 'expired');
    expect(data['renewed'], isTrue);
    for (final secret in [oldToken, newToken, otherToken, tgc, ticket]) {
      expect(refreshed.out + refreshed.err, isNot(contains(secret)));
    }
    final reopened = await opener()();
    final store = await reopened.imsSessionStore();
    expect(await store.read(target), newToken);
    expect(await store.read(other), otherToken);
    expect((await reopened.currentAccountRecord())?.cardNumber, other);
  });

  test('settings IMS refresh reports a sanitized CAS failure', () async {
    const target = '2202500001';
    const tgc = 'synthetic-tgc-not-for-output';
    const upstream = 'synthetic-upstream-not-for-output';
    await seedAccount(cardNumber: target);
    final initial = AppKernel.current!;
    await AuthLocalDataSource(await initial.box(authBoxName)).saveTgc(target, tgc);
    final cas = _SspTestAdapter((_) => '$tgc $upstream', statusCode: 502);
    final ims = _SspTestAdapter((_) => throw StateError('IMS must not run'));

    final rejected = await run([
      'settings', 'ims-session', 'refresh', '--verbose',
    ], kernelOpener: ({dataDir, account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.loginDio.httpClientAdapter = cas;
      kernel.imsSessionForAccount(target).dio.httpClientAdapter = ims;
      return kernel;
    });
    expect(rejected.code, 4, reason: 'CAS failures map to auth_failed');
    final error = jsonDecode(rejected.out)['error'];
    expect(error['code'], 'auth_failed');
    expect(error['details'], {'probe': 'noSession'});
    for (final secret in [tgc, upstream]) {
      expect(rejected.out + rejected.err, isNot(contains(secret)));
    }
    expect(cas.requests, 1);
    expect(ims.requests, 0);
  });

  test('settings IMS rejects offline refresh and unknown accounts', () async {
    final offline = await run([
      'settings', 'ims-session', 'refresh', '--cached',
    ], kernelOpener: ({dataDir, account}) async {
      fail('offline refresh must be rejected before opening the kernel');
    });
    expect(offline.code, 2, reason: offline.out);
    expect(jsonDecode(offline.out)['error']['code'], 'usage');

    await seedAccount();
    final unknown = await run([
      'settings', 'ims-session', 'status', '--account', '2202500002', '--cached',
    ]);
    expect(unknown.code, 3, reason: unknown.out);
    expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');
  });

  test('settings and GUI share library education answer mode', () async {
    dynamic payload(String out) => jsonDecode(out)['data'];
    final initial = await run(['settings', 'show', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(payload(initial.out)['libraryEducationAnswerMode'], 'normal');

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final prefs = gui.read(tsgxsExamPrefsProvider);
    await prefs.ensureLoaded();
    await prefs.save(TsgxsAnswerMode.backdoor);
    final fromGui = await run(['settings', 'show', '--cached']);
    expect(payload(fromGui.out)['libraryEducationAnswerMode'], 'backdoor');

    final fromCli = await run([
      'settings', 'set', 'library_edu_answer_mode', 'normal',
    ]);
    expect(fromCli.code, 0, reason: fromCli.out);
    expect(payload(fromCli.out)['libraryEducationAnswerMode'], 'normal');

    await AppKernel.open(dataDir: tmp.path);
    final reopenedGui = ProviderContainer();
    addTearDown(reopenedGui.dispose);
    final reopenedPrefs = reopenedGui.read(tsgxsExamPrefsProvider);
    await reopenedPrefs.ensureLoaded();
    expect(reopenedPrefs.mode, TsgxsAnswerMode.normal);

    final invalid = await run([
      'settings', 'set', 'library_edu_answer_mode', 'unknown',
    ]);
    expect(invalid.code, 2, reason: invalid.out);
    expect(
      payload((await run(['settings', '--cached'])).out)[
        'libraryEducationAnswerMode'
      ],
      'normal',
    );
  });

  test('settings and the GUI share window and tray preferences', () async {
    Object? window(String out) => jsonDecode(out)['data']['windowBar'];
    final initial = await run(['settings', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(window(initial.out), {
      'buttonsStyle': 'windows', 'swapSides': false,
      'buttonsOnLeft': false, 'closeToTray': true,
    });

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final prefs = gui.read(windowBarPrefsProvider);
    await prefs.saveStyle(WindowButtonsStyle.mac);
    await prefs.saveCloseToTray(false);
    final saved = await run(['settings', '--cached']);
    expect(window(saved.out), {
      'buttonsStyle': 'mac', 'swapSides': false,
      'buttonsOnLeft': true, 'closeToTray': false,
    });

    final swapped = await run(['settings', 'set', 'window_swap_sides', 'true']);
    expect(swapped.code, 0, reason: swapped.out);
    expect(window(swapped.out), {
      'buttonsStyle': 'mac', 'swapSides': true,
      'buttonsOnLeft': false, 'closeToTray': false,
    });
    final style = await run(['settings', 'set', 'window_buttons_style', 'windows']);
    expect(style.code, 0, reason: style.out);
    final tray = await run(['settings', 'set', 'window_close_to_tray', 'true']);
    expect(tray.code, 0, reason: tray.out);

    for (final args in [
      ['settings', 'set', 'window_buttons_style', 'classic'],
      ['settings', 'set', 'window_close_to_tray', 'yes'],
      ['settings', 'set', 'window_swap_sides', 'false', '--cached'],
    ]) {
      final rejected = await run(args);
      expect(rejected.code, 2, reason: rejected.out);
    }
    await AppKernel.open(dataDir: tmp.path);
    final reopened = ProviderContainer();
    addTearDown(reopened.dispose);
    final after = reopened.read(windowBarPrefsProvider);
    await after.ensureLoaded();
    expect(after.style, WindowButtonsStyle.windows);
    expect(after.swapSides, isTrue);
    expect(after.buttonsOnLeft, isTrue);
    expect(after.closeToTray, isTrue);
  });

  test('settings and the GUI share background preferences without leaking paths', () async {
    final app = File('${tmp.path}${Platform.pathSeparator}example background.png');
    await app.writeAsBytes(img.encodePng(img.Image(width: 1, height: 1)));
    dynamic data(String out) => jsonDecode(out)['data'];
    final initial = await run(['settings', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(data(initial.out)['background'], {
      'hasAppImage': false, 'hasSplashImage': false,
      'overlayAlpha': null, 'lightOverlayAlpha': 0.85,
      'darkOverlayAlpha': 0.88, 'blur': 0,
    });

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final prefs = gui.read(appBackgroundStoreProvider);
    await prefs.saveAppImage(app.path);
    await prefs.saveOverlayAlpha(0.72);
    final read = await run(['settings', 'show', '--cached']);
    expect(read.code, 0, reason: read.out);
    expect(data(read.out)['background']['hasAppImage'], isTrue);
    expect(data(read.out)['background']['overlayAlpha'], 0.72);
    expect(read.out, isNot(contains('example background.png')));
    final explicit = await run(['settings', 'background', '--cached']);
    expect(explicit.code, 0, reason: explicit.out);
    expect(data(explicit.out)['appImagePath'], app.path);
    expect(data(explicit.out)['splashImagePath'], isNull);

    for (final (key, value) in [
      ('background_splash_image', app.path),
      ('background_overlay_alpha', 'default'),
      ('background_blur', '12'),
      ('background_app_image', 'none'),
    ]) {
      final result = await run(['settings', 'set', key, value]);
      expect(result.code, 0, reason: result.out);
      expect(result.out, isNot(contains('example background.png')));
    }
    for (final (key, value) in [
      ('background_splash_image', tmp.path),
      ('background_app_image', '${app.path}.missing'),
      ('background_overlay_alpha', 'NaN'),
      ('background_overlay_alpha', '0.64'),
      ('background_blur', '12.5'),
      ('background_blur', '31'),
    ]) {
      final rejected = await run(['settings', 'set', key, value]);
      expect(rejected.code, 2, reason: rejected.out);
    }
    final offline = await run(['settings', 'set', 'background_blur', '0', '--cached']);
    expect(offline.code, 2, reason: offline.out);

    await AppKernel.open(dataDir: tmp.path);
    final reopened = ProviderContainer();
    addTearDown(reopened.dispose);
    final after = reopened.read(appBackgroundStoreProvider);
    await after.ensureLoaded();
    expect(after.appImagePath, isNull);
    expect(after.splashImagePath, app.path);
    expect(after.overlayAlpha, isNull);
    expect(after.blur, 12);
    expect(await app.exists(), isTrue);
  });

  test('settings and the GUI share sidebar and region card preferences', () async {
    final initial = await run(['settings', 'show', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    Map<String, dynamic> home(String out) =>
        jsonDecode(out)['data']['homeAppearance'] as Map<String, dynamic>;
    expect(home(initial.out), {
      'sidebarSide': 'left', 'autoCollapseSidebar': true,
      'cardStyle': 'none', 'cardGap': 8, 'cardRadius': 8,
      'sidebarCardShadow': false, 'contentCardShadow': false,
      'sidebarCardGlass': false, 'contentCardGlass': false, 'cardGlassBlur': 12,
    });

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final prefs = gui.read(homeLayoutStoreProvider);
    await prefs.saveSidebarSide(HomeSidebarSide.bottom);
    await prefs.saveAutoCollapseSidebar(false);
    await prefs.saveCardStyle(HomeCardStyle.content);
    await prefs.saveCardGap(23);
    await prefs.saveCardRadius(0);
    await prefs.saveSidebarCardShadow(true);
    await prefs.saveContentCardGlass(true);
    await prefs.saveCardGlassBlur(5);
    final read = await run(['settings', 'show', '--cached']);
    expect(read.code, 0, reason: read.out);
    expect(home(read.out), {
      'sidebarSide': 'bottom', 'autoCollapseSidebar': false,
      'cardStyle': 'content', 'cardGap': 23, 'cardRadius': 0,
      'sidebarCardShadow': true, 'contentCardShadow': false,
      'sidebarCardGlass': false, 'contentCardGlass': true, 'cardGlassBlur': 5,
    });

    for (final (key, value) in [
      ('home_sidebar_side', 'right'),
      ('home_auto_collapse_sidebar', 'true'),
      ('home_card_style', 'both'),
      ('home_card_gap', '2'),
      ('home_card_radius', '28'),
      ('home_sidebar_card_shadow', 'false'),
      ('home_content_card_shadow', 'true'),
      ('home_sidebar_card_glass', 'true'),
      ('home_content_card_glass', 'false'),
      ('home_card_glass_blur', '30'),
    ]) {
      final result = await run(['settings', 'set', key, value]);
      expect(result.code, 0, reason: result.out);
    }
    for (final (key, value) in [
      ('home_sidebar_side', 'center'), ('home_card_style', 'default'),
      ('home_auto_collapse_sidebar', 'maybe'), ('home_card_gap', '1'),
      ('home_card_radius', '8.5'), ('home_card_glass_blur', '31'),
    ]) {
      final rejected = await run(['settings', 'set', key, value]);
      expect(rejected.code, 2, reason: rejected.out);
    }
    final offline = await run(['settings', 'set', 'home_card_gap', '8', '--cached']);
    expect(offline.code, 2, reason: offline.out);

    await AppKernel.open(dataDir: tmp.path);
    final reopened = ProviderContainer();
    addTearDown(reopened.dispose);
    final after = reopened.read(homeLayoutStoreProvider);
    await after.ensureLoaded();
    expect(after.sidebarSide, HomeSidebarSide.right);
    expect(after.autoCollapseSidebar, isTrue);
    expect(after.cardStyle, HomeCardStyle.both);
    expect(after.cardGap, 2);
    expect(after.cardRadius, 28);
    expect(after.sidebarCardShadow, isFalse);
    expect(after.contentCardShadow, isTrue);
    expect(after.effectiveSidebarGlassBlur, 30);
    expect(after.effectiveContentGlassBlur, 0);
  });

  test('settings and the GUI share bottom navigation preferences', () async {
    const items = 'bottom_nav_items';
    const left = 'bottom_nav_left';
    const right = 'bottom_nav_right';
    dynamic data(String out) => jsonDecode(out)['data'];

    final initial = await run(['settings', '--cached']);
    expect(initial.code, 0, reason: initial.out);
    expect(data(initial.out)['bottomNav'], {
      'items': ['home', 'grades', 'ehall'],
      'sides': {'left': 'ai', 'right': 'settings'},
    });
    expect(data(initial.out)['bottomNavMaxItems'], 6);
    expect(data(initial.out)['bottomNavOptions'], containsAll([
      {'id': 'home', 'label': '主页'},
      {'id': 'studentInfo', 'label': '我的'},
    ]));

    await AppKernel.open(dataDir: tmp.path);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    final store = gui.read(bottomNavPrefsProvider);
    await store.ensureLoaded();
    await store.save(store.config.copyWith(items: ['grades', 'home'], left: null));
    final readback = await run(['settings', '--cached']);
    expect(readback.code, 0, reason: readback.out);
    expect(data(readback.out)['bottomNav'], {
      'items': ['grades', 'home'],
      'sides': {'left': null, 'right': 'settings'},
    });

    for (final (key, value) in [(items, 'schedule,ehall,home'), (left, 'ai'), (right, 'none')]) {
      final result = await run(['settings', 'set', key, value]);
      expect(result.code, 0, reason: result.out);
    }

    await AppKernel.open(dataDir: tmp.path);
    final reopenedGui = ProviderContainer();
    addTearDown(reopenedGui.dispose);
    final reopened = reopenedGui.read(bottomNavPrefsProvider);
    await reopened.ensureLoaded();
    expect(reopened.config.items, ['schedule', 'ehall', 'home']);
    expect(reopened.config.left, 'ai');
    expect(reopened.config.right, isNull);

    for (final args in [
      ['settings', 'set', items, 'home,home'],
      ['settings', 'set', items, 'home,'],
      ['settings', 'set', items, 'home,grades,ehall,schedule,materials,studentInfo,ai'],
      ['settings', 'set', left, 'unknown'],
      ['settings', 'set', items, 'none', '--cached'],
    ]) {
      final result = await run(args);
      expect(result.code, 2, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    }
    expect(data((await run(['settings', '--cached'])).out)['bottomNav'],
      jsonDecode(reopened.config.encode()));
    final clear = await run(['settings', 'set', items, 'none']);
    expect(clear.code, 0, reason: clear.out);
    expect(data(clear.out)['bottomNav'], {
      'items': [],
      'sides': {'left': 'ai', 'right': null},
    });
  });

  test('settings and GUI share the public-query default building', () async {
    const key = 'public_query_default_building';
    const field = 'publicQueryDefaultBuilding';
    const codes = '{"campusCode":"3","buildingCode":"35"}';
    Map<String, dynamic> payload(String out) => jsonDecode(out)['data'];

    final initial = await run(['--cached', 'settings']);
    expect(initial.code, 0, reason: initial.out);
    expect(payload(initial.out), containsPair(field, null));

    final configured = await run(['settings', 'set', key, codes]);
    expect(configured.code, 0, reason: configured.out);
    expect(payload(configured.out)[field], {
      'campusCode': '3',
      'campusName': '',
      'buildingCode': '35',
      'buildingName': '',
    });
    final gui = PublicQueryPrefsStore();
    addTearDown(gui.dispose);
    await gui.ensureLoaded();
    expect(gui.defaultBuilding?.label, '3 · 35');

    const selectedInGui = PublicQueryBuilding(
      campusCode: '1',
      campusName: '示例校区',
      buildingCode: '35',
      buildingName: '示例教学楼',
    );
    await gui.saveBuilding(selectedInGui);
    final readback = await run(['--cached', 'settings', 'show']);
    expect(readback.code, 0, reason: readback.out);
    expect(payload(readback.out)[field], selectedInGui.toJson());

    for (final invalid in [
      '{',
      '{"buildingCode":"35"}',
      '{"campusCode":"3","buildingCode":35}',
    ]) {
      final rejected = await run(['settings', 'set', key, invalid]);
      expect(jsonDecode(rejected.out)['error']['code'], 'usage');
    }
    final offlineWrite = await run([
      '--cached',
      'settings',
      'set',
      key,
      'none',
    ]);
    expect(jsonDecode(offlineWrite.out)['error']['code'], 'usage');
    final unchanged = await run(['settings', 'show']);
    expect(payload(unchanged.out)[field], selectedInGui.toJson());

    final cleared = await run(['settings', 'set', key, 'none']);
    expect(cleared.code, 0, reason: cleared.out);
    expect(payload(cleared.out)[field], isNull);
    final reloaded = PublicQueryPrefsStore();
    addTearDown(reloaded.dispose);
    await reloaded.ensureLoaded();
    expect(reloaded.defaultBuilding, isNull);
  });

  test(
    'net-fee --cached reads the GUI snapshot without making requests',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
      final adapter = _SspTestAdapter((_) {
        throw StateError('cached net-fee attempted HTTP');
      });
      kernel.wxCourseDio.httpClientAdapter = adapter;
      await const NetFeeSummaryCache().write(
        '2202500001',
        'synthetic-guid',
        const NetFeeSummary(
          source: NetFeeSource.wxLive,
          hasGuid: true,
          balance: 31,
          username: '2202500001',
        ),
      );

      final result = await run(['net-fee', '--cached']);

      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['balance'], 31);
      expect(data, contains('balanceChange'));
      expect(data['balanceChange'], isNull);
      expect(jsonDecode(result.out)['meta']['source'], 'cache');
      expect(adapter.requests, 0);
    },
  );

  dynamic netFeePayload(String out) => jsonDecode(out)['data'];

  test('net-fee campus-card pays only the confirmed owner and hides credentials', () async {
    await seedAccount();
    var charges = 0;
    final adapter = _SspTestAdapter((request) {
      return switch (request.uri.path) {
        '/platForm/api/littleProgram/application/checkAppAuth' =>
          '{"code":200,"result":{"username":"synthetic-enc","pageUrl":"/view?openId=synthetic+oid="}}',
        '/1585799510593/pay/account' => () {
          expect(request.queryParameters['username'], 'synthetic-enc');
          return '{"code":"E00","username":"2202500001","balance":10}';
        }(),
        '/interface/api/interface/getWfczPayType' =>
          '{"result":{"result":{"result":[{"dict_key":"card","dict_value":"https://wxcourse.jxufe.cn/1585799510593/pay/cardPay"}]}}}',
        '/1585799510593/pay/cardPay' => () {
          charges++;
          expect(request.method, 'POST');
          expect(request.data, {
            'username': 'synthetic-enc',
            'openId': 'synthetic+oid=',
            'total_fee': '12.5',
          });
          expect(request.followRedirects, false);
          return '{"code":0}';
        }(),
        _ => fail('Unexpected campus card request'),
      };
    }, contentType: Headers.jsonContentType);
    final result = await run([
      'net-fee', 'campus-card', '2202500001', '--amount', '12.50', '--force',
    ], kernelOpener: ({dataDir, account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
      kernel.wxCourseDio.httpClientAdapter = adapter;
      return kernel;
    });
    expect(result.code, 0, reason: result.out);
    expect(netFeePayload(result.out), {'paymentStatus': 'paid', 'amountYuan': 12.5});
    expect(charges, 1);
    expect(result.out, isNot(contains('synthetic')));
  });

  for (final scenario in [
    (name: 'without confirmation', args: <String>[], error: 'usage', requests: 0),
    (name: 'offline', args: ['--force', '--cached'], error: 'usage', requests: 0),
    (name: 'different recipient', args: ['--force'], error: 'auth_failed', requests: 0),
    (name: 'different billing owner', args: ['--force'], error: 'auth_failed', requests: 2),
    (name: 'foreign payment channel', args: ['--force'], error: 'unavailable', requests: 3),
    (name: 'missing receipt code', args: ['--force'], error: 'outcome_unknown', requests: 4),
    (name: 'redirected receipt', args: ['--force'], error: 'outcome_unknown', requests: 4),
  ]) {
    test('net-fee campus-card rejects ${scenario.name} safely', () async {
      await seedAccount();
      var charges = 0;
      final adapter = _SspTestAdapter((request) {
        switch (request.uri.path) {
          case '/platForm/api/littleProgram/application/checkAppAuth':
            return '{"code":200,"result":{"username":"synthetic-enc","pageUrl":"/view?openId=synthetic-oid"}}';
          case '/1585799510593/pay/account':
            final owner = scenario.name == 'different billing owner' ? '2202500002' : '2202500001';
            return jsonEncode({'code': 'E00', 'username': owner, 'balance': 10});
          case '/interface/api/interface/getWfczPayType':
            final host = scenario.name == 'foreign payment channel' ? 'example.invalid' : 'wxcourse.jxufe.cn';
            return '{"result":{"result":{"result":[{"dict_key":"card","dict_value":"https://$host/1585799510593/pay/cardPay"}]}}}';
          case '/1585799510593/pay/cardPay':
            charges++;
            expect(request.uri.host, 'wxcourse.jxufe.cn');
            expect(request.followRedirects, false);
            return scenario.name == 'redirected receipt' ? '{"code":0}' : '{}';
          default:
            fail('Unexpected campus card request');
        }
      }, location: (request) => scenario.name == 'redirected receipt' &&
          request.uri.path.endsWith('/pay/cardPay') ? 'https://example.invalid/' : null,
          contentType: Headers.jsonContentType);
      final result = await run([
        'net-fee', 'campus-card',
        scenario.name == 'different recipient' ? '2202500002' : '2202500001',
        '--amount', '12.50', ...scenario.args,
      ], kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      });
      expect(jsonDecode(result.out)['error']['code'], scenario.error);
      if (scenario.error == 'outcome_unknown') expect(result.code, 7);
      expect(adapter.requests, scenario.requests);
      expect(charges, scenario.requests == 4 ? 1 : 0);
      expect(result.out, isNot(contains('synthetic')));
    });
  }

  test('net-fee docs are public and reuse the last good document offline', () async {
    KernelOpener withAdapter(_SspTestAdapter adapter) =>
        ({String? dataDir, String? account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.wxCourseDio.httpClientAdapter = adapter;
          return kernel;
        };
    final live = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      expect(request.path, '/course_consumer/imageFile/charge02.html');
      return '<p>问题1：如何充值？</p><p>答复：请阅读须知。</p>';
    });
    final fetched = await run(['net-fee', 'docs', 'faq'], kernelOpener: withAdapter(live));
    expect(fetched.code, 0, reason: fetched.out);
    expect(netFeePayload(fetched.out)['items'].single['question'], '如何充值？');
    expect(netFeePayload(fetched.out)['cached'], false);
    expect(live.requests, 1);

    final failure = _SspTestAdapter((_) => '<p>internal upstream body</p>',
        statusCode: 502);
    final offlineOpener = withAdapter(failure);
    final cached = await run(['net-fee', 'docs', 'faq', '--cached'], kernelOpener: offlineOpener);
    expect(cached.code, 0, reason: cached.out);
    expect(netFeePayload(cached.out)['cached'], true);
    expect(netFeePayload(cached.out)['items'], netFeePayload(fetched.out)['items']);
    final missing = await run(['net-fee', 'docs', 'notice', '--cached'], kernelOpener: offlineOpener);
    expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
    expect(failure.requests, 0);

    final fallback = await run(['net-fee', 'docs', 'faq'], kernelOpener: offlineOpener);
    expect(netFeePayload(fallback.out)['items'], netFeePayload(fetched.out)['items']);
    expect(netFeePayload(fallback.out)['cached'], true);
    expect(fallback.out, isNot(contains('internal upstream body')));
    expect(failure.requests, 1);
  });

  test('net-fee recharge-options exposes the offline recharge form choices', () async {
    final result = await run(['net-fee', 'recharge-options', '--cached']);
    expect(result.code, 0, reason: result.out);
    expect(netFeePayload(result.out), {
      'quickAmountsYuan': [10, 12.5, 20, 50, 100, 200],
      'targetBalancesYuan': [20, 50, 100, 200],
      'defaultAmountYuan': 10,
      'defaultPaymentMethod': 'weixin',
      'paymentMethods': [
        {'key': 'weixin', 'label': '微信支付'},
        {'key': 'card', 'label': '校园卡支付'},
      ],
    });
  });

  test('net-fee recharge-preview calculates without dispatching a payment', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final adapter = _SspTestAdapter((_) => fail('preview must not use HTTP'));
    kernel.wxCourseDio.httpClientAdapter = adapter;
    final preview = await run([
      'net-fee', 'recharge-preview', 'sample-user', '--target', '50',
      '--balance', '12.49', '--cached',
    ]);
    expect(preview.code, 0, reason: preview.out);
    expect(netFeePayload(preview.out)['amountYuan'], 37.51);
    expect(netFeePayload(preview.out)['balanceBeforeYuan'], 12.49);
    expect(netFeePayload(preview.out)['estimatedBalanceAfterYuan'], 50);
    expect(netFeePayload(preview.out)['orderCreated'], false);
    for (final amount in ['NaN', 'Infinity', '1e308', '0.001']) {
      final invalid = await run([
        'net-fee', 'recharge-preview', 'sample-user', '--amount', amount,
      ]);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    }
    expect(adapter.requests, 0);
  });

  test('net-fee recharge-preview estimates post-recharge balance in amount mode', () async {
    final base = ['net-fee', 'recharge-preview', 'sample-user', '--amount', '12.505'];
    final withoutBalance = await run(base);
    expect(netFeePayload(withoutBalance.out), {
      'mode': 'amount', 'amountYuan': 12.51, 'orderCreated': false,
    });
    final withBalance = await run([...base, '--balance=-2.02', '--cached']);
    expect(withBalance.code, 0, reason: withBalance.out);
    expect(netFeePayload(withBalance.out), {
      'mode': 'amount', 'amountYuan': 12.51, 'orderCreated': false,
      'balanceBeforeYuan': -2.02, 'estimatedBalanceAfterYuan': 10.49,
    });
    for (final balance in ['oops', 'NaN', 'Infinity', '1e308', '']) {
      final invalid = await run([...base, '--balance=$balance']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    }
  });

  test('net-fee checkout requires explicit confirmation to create an order', () async {
    final output = File('${tmp.path}/pay.jpg');
    final result = await run([
      'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
      '--qr-out', output.path,
    ]);
    expect(jsonDecode(result.out)['error']['code'], 'usage');
    expect(jsonDecode(result.out)['error']['message'], '创建充值订单须显式指定 --force。');
    expect(await output.exists(), false);
  });

  KernelOpener webPayOpener(_SspTestAdapter adapter) =>
      ({String? dataDir, String? account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.netFeeWebPayDio.httpClientAdapter = adapter;
        return kernel;
      };

  test('net-fee checkout exports one order QR and checks payment in its own session', () async {
    final output = File('${tmp.path}/pay.jpg');
    final qr = [0xff, 0xd8, 0xff, 0xd9];
    var submissions = 0;
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      expect(request.uri.host, 'self.jxufe.cn');
      if (path == '/WebPay/toRecharge') {
        expect(request.uri.queryParameters['amount'], '12.5');
        return '<input name="csrftoken" value="form-token">';
      }
      final headers = request.headers.map((key, value) => MapEntry(key.toLowerCase(), value));
      expect(headers['cookie'], 'JSESSIONID=synthetic-session');
      expect(headers['referer'], contains('/WebPay/toRecharge?'));
      if (path == '/WebPay/submitRecharge') {
        expect(request.method, 'POST');
        submissions++;
        expect(request.data, containsPair('account', 'sample-user'));
        return '';
      }
      if (path == '/WebPay/wxPaySaoma') {
        return '<input id="orderno" value="demo-order">'
            '<script>window.AJAXCSRFTOKEN="status-token";</script>';
      }
      if (path == '/WebPay/resource/qrcode/demo-order.jpg') return '';
      expect(path, '/WebPay/checkOrder');
      expect(request.uri.queryParameters['ajaxCsrfToken'], 'status-token');
      expect(request.uri.queryParameters['orderno'], 'demo-order');
      expect(output.readAsBytesSync(), qr);
      return '{"result":1,"order":{"orderno":"demo-order","paystate":"3"}}';
    },
      setCookie: (r) => r.uri.path.endsWith('/toRecharge')
          ? 'JSESSIONID=synthetic-session; Path=/WebPay' : null,
      location: (r) => r.uri.path.endsWith('/submitRecharge') ? 'wxPaySaoma' : null,
      encode: (r, body) => r.uri.path.endsWith('.jpg') ? qr : utf8.encode(body),
    );
    final args = [
      'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
      '--qr-out', output.path, '--force', '--wait-seconds', '2',
    ];
    final result = await run(args, kernelOpener: webPayOpener(adapter));
    expect(result.code, 0, reason: result.out);
    expect(netFeePayload(result.out), {
      'orderCreated': true, 'orderNo': 'demo-order', 'amountYuan': 12.5,
      'qrPath': output.absolute.path, 'paymentStatus': 'paid',
    });
    expect(result.out, isNot(contains('synthetic-session')));
    expect(result.out, isNot(contains('status-token')));
    expect(submissions, 1);

    final existing = await run(args, kernelOpener: webPayOpener(adapter));
    expect(existing.code, 2);
    expect(await output.readAsBytes(), qr);
    final offline = await run([...args, '--cached'], kernelOpener: webPayOpener(adapter));
    expect(offline.code, 2);
    expect(adapter.requests, 5);
  });

  test('net-fee interactive checkout can retry the QR and check the same order', () async {
    final output = File('${tmp.path}/pay.jpg');
    final second = File('${tmp.path}/second.jpg');
    final protected = File('${tmp.path}/protected.jpg');
    await protected.writeAsString('keep');
    final qr = [0xff, 0xd8, 0xff, 0xd9];
    var submits = 0;
    var qrReads = 0;
    var checks = 0;
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/WebPay/toRecharge':
          return '<input name="csrftoken" value="form-token">';
        case '/WebPay/submitRecharge':
          submits++;
          return '<input id="orderno" value="demo-order">'
              '<script>window.AJAXCSRFTOKEN="status-token";</script>';
        case '/WebPay/resource/qrcode/demo-order.jpg':
          qrReads++;
          return qrReads == 1 ? 'not a payment image' : '';
        case '/WebPay/checkOrder':
          expect(request.uri.queryParameters['orderno'], 'demo-order');
          expect(request.uri.queryParameters['ajaxCsrfToken'], 'status-token');
          final headers = request.headers.map((key, value) => MapEntry(key.toLowerCase(), value));
          expect(headers['cookie'], 'JSESSIONID=synthetic-session');
          checks++;
          return checks == 1
              ? '{"result":1,"order":{"orderno":"demo-order","paystate":"0"}}'
              : '{"result":1,"order":{"orderno":"demo-order","paystate":"3"}}';
        default:
          fail('unexpected cashier request');
      }
    }, setCookie: (r) => r.uri.path.endsWith('/toRecharge')
        ? 'JSESSIONID=synthetic-session; Path=/WebPay' : null,
      encode: (r, body) => r.uri.path.endsWith('.jpg') && body.isEmpty
          ? qr : utf8.encode(body),
    );
    final result = await run([
      'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
      '--qr-out', output.path, '--force', '--interactive',
    ], kernelOpener: webPayOpener(adapter), inputLines: Stream.fromIterable([
      'check', 'qr', 'qr ${protected.path}', 'qr ${second.path}', 'check',
    ]));
    expect(result.code, 0, reason: result.out);
    expect(netFeePayload(result.out), {
      'orderCreated': true, 'orderNo': 'demo-order', 'amountYuan': 12.5,
      'qrPath': second.absolute.path, 'paymentStatus': 'paid',
    });
    expect(result.err, contains('not_confirmed'));
    expect(result.err, contains('未能导出'));
    expect(result.out + result.err, isNot(contains('status-token')));
    expect(result.out + result.err, isNot(contains('synthetic-session')));
    expect(submits, 1);
    expect(qrReads, 3);
    expect(checks, 2);
    expect(await output.readAsBytes(), qr);
    expect(await second.readAsBytes(), qr);
    expect(await protected.readAsString(), 'keep');
  });

  _SspTestAdapter interactiveCashier({String status = 'unreadable receipt'}) =>
      _SspTestAdapter((request) => switch (request.uri.path) {
        '/WebPay/toRecharge' => '<input name="csrftoken" value="form-token">',
        '/WebPay/submitRecharge' => '<input id="orderno" value="demo-order">'
            '<script>window.AJAXCSRFTOKEN="status-token";</script>',
        '/WebPay/resource/qrcode/demo-order.jpg' => '',
        '/WebPay/checkOrder' => status,
        _ => fail('unexpected cashier request'),
      }, encode: (request, body) => request.uri.path.endsWith('.jpg')
          ? [0xff, 0xd8, 0xff, 0xd9] : utf8.encode(body));

  List<String> interactiveCashierArgs(File output) => [
    'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
    '--qr-out', output.path, '--force', '--interactive',
  ];

  test('net-fee interactive checkout validates stdin and wait mode before side effects', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = interactiveCashier();
    final open = webPayOpener(adapter);
    final args = interactiveCashierArgs(output);
    final missing = await run(args, kernelOpener: open);
    final conflict = await run([...args, '--wait-seconds', '2'],
      kernelOpener: open, inputLines: const Stream.empty());
    for (final result in [missing, conflict]) {
      expect(result.code, 2, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    }
    expect(adapter.requests, 0);
    expect(await output.exists(), false);
  });

  test('net-fee interactive checkout reports an unreadable status as unknown', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = interactiveCashier();
    final result = await run(interactiveCashierArgs(output),
      kernelOpener: webPayOpener(adapter), inputLines: Stream.value('check'));
    expect(result.code, 0, reason: result.out);
    expect(netFeePayload(result.out)['paymentStatus'], 'unknown');
    expect(result.err, contains('paymentStatus: unknown'));
    expect(adapter.requests, 4);
  });

  test('net-fee interactive checkout preserves order data on timeout waiting for stdin', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = interactiveCashier();
    final cancelled = Completer<void>();
    final lines = StreamController<String>(onCancel: cancelled.complete);
    addTearDown(lines.close);
    final result = await run([...interactiveCashierArgs(output), '--timeout', '1'],
      kernelOpener: webPayOpener(adapter), inputLines: lines.stream);
    expect(result.code, 4, reason: result.out);
    final error = jsonDecode(result.out)['error'];
    expect(error['code'], 'network_failed');
    expect(error['details'], {
      'orderCreated': true, 'orderNo': 'demo-order', 'amountYuan': 12.5,
      'qrPath': output.absolute.path, 'paymentStatus': 'not_checked',
    });
    await cancelled.future.timeout(const Duration(seconds: 2));
    expect(adapter.requests, 3);
    expect(await output.exists(), true);
  });

  test('net-fee interactive checkout preserves the receipt when stdin fails', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = interactiveCashier();
    final result = await run([...interactiveCashierArgs(output), '--verbose'],
      kernelOpener: webPayOpener(adapter), inputLines: Stream<String>.multi((lines) {
        lines.addError(StateError('private input error'));
        lines.close();
      }));
    expect(result.code, 4, reason: result.out);
    final error = jsonDecode(result.out)['error'];
    expect(error['code'], 'network_failed');
    expect(error['details'], containsPair('orderNo', 'demo-order'));
    expect(error['details'], containsPair('qrPath', output.absolute.path));
    expect(result.out + result.err, isNot(contains('private input error')));
    expect(adapter.requests, 3);
  });

  test('net-fee checkout does not resubmit when a receipt redirects off-site', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.host, 'self.jxufe.cn');
      return '<input name="csrftoken" value="form-token">';
    }, location: (r) => r.method == 'POST' ? 'https://example.invalid/receipt' : null);
    final result = await run([
      'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
      '--qr-out', output.path, '--force',
    ], kernelOpener: webPayOpener(adapter));
    expect(result.code, 7, reason: result.out);
    expect(jsonDecode(result.out)['error']['code'], 'outcome_unknown');
    expect(result.out, isNot(contains('example.invalid')));
    expect(adapter.requests, 2);
    expect(await output.exists(), false);
  });

  test('net-fee checkout keeps the order number when QR export fails', () async {
    final output = File('${tmp.path}/pay.jpg');
    final adapter = _SspTestAdapter((request) => switch (request.uri.path) {
      '/WebPay/toRecharge' => '<input name="csrftoken" value="form-token">',
      '/WebPay/submitRecharge' => '<input id="orderno" value="demo-order">',
      '/WebPay/resource/qrcode/demo-order.jpg' => '<html>not a QR image</html>',
      _ => fail('unexpected cashier request'),
    });
    final result = await run([
      'net-fee', 'checkout', 'sample-user', '--amount', '12.50',
      '--qr-out', output.path, '--force',
    ], kernelOpener: webPayOpener(adapter));
    expect(result.code, 4, reason: result.out);
    expect(jsonDecode(result.out)['error']['details'], containsPair('orderNo', 'demo-order'));
    expect(adapter.requests, 3);
    expect(await output.exists(), false);
  });

  test('electricity checks the verified recharge room without changing the local binding', () async {
    const account = '2202500001';
    await seedAccount();
    await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
    await AppKernel.instance.rememberElectricityRoom(account, const RoomBindingRecord(
      campusId: 1, campusName: '示例校区', buildingId: 2, buildingName: '示例楼栋',
      floorId: 3, floorName: '示例楼层', roomId: 4, roomName: '示例房间',
    ));
    final adapter = _ElectricityTestAdapter();
    final open = electricityOpener(adapter);
    const args = ['electricity', 'check', '--recharge-room'];

    expect((await run([...args, '4'], kernelOpener: open)).code, 2);
    final cached = await run([...args, '--cached'], kernelOpener: open);
    expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
    expect(adapter.requests, isEmpty);

    final result = await run(args, kernelOpener: open);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['roomId'], 987);
    expect(data['roomSource'], 'recharge');
    expect(data['balance'], {'roomNo': 'A004', 'value': '18.0', 'unit': 'kWh'});
    expect(result.out, isNot(contains('SYNTHETIC_')));
    expect(adapter.requests.map((r) => r.uri.pathSegments.last),
        ['checkAppAuth', 'account', 'findUserBindedRoom', 'findRoomBalance']);
    expect(adapter.requests.last.method, 'GET');
    expect(adapter.requests.last.uri.queryParameters, {'username': account, 'roomId': '987'});
    expect((await rememberedElectricityRoom())?.roomId, 4);

    final requests = adapter.requests.length;
    adapter.rechargeAccount = '2202500002';
    final wrongOwner = await run(args, kernelOpener: open);
    expect(jsonDecode(wrongOwner.out)['error']['code'], 'auth_failed');
    expect(adapter.requests.skip(requests).map((r) => r.uri.pathSegments.last),
        ['checkAppAuth', 'account']);
  });

  group('electricity screen', () {
    const args = ['electricity', 'screen'];
    const account = '2202500001';
    final binding = const RoomBindingRecord(
      campusId: 1, campusName: '示例校区', buildingId: 2, buildingName: '示例楼栋',
      floorId: 3, floorName: '示例楼层', roomId: 4, roomName: '示例房间',
    );

    test('uses the verified recharge room for both reads, without changing local state', () async {
      await seedAccount();
      await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
      await AppKernel.instance.rememberElectricityRoom(account, binding);
      final adapter = _ElectricityTestAdapter()
        ..chargingRecordsResponse = (200, {'code': 1, 'result': {'allCount': 0, 'data': []}});
      final open = electricityOpener(adapter);

      final cached = await run([...args, '--cached'], kernelOpener: open);
      expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
      expect(adapter.requests, isEmpty);

      final result = await run(args, kernelOpener: open);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['rememberedRoom']['roomId'], 4);
      expect(data['roomId'], 987);
      expect(data['roomSource'], 'recharge');
      expect(data['balance']['value'], '18.0');
      expect(data['recordsStatus'], 'ok');
      expect(data['records'], isEmpty);
      expect(data['recordsTotal'], 0);
      expect(result.out, isNot(contains('SYNTHETIC_')));
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), [
        'checkAppAuth', 'account', 'findUserBindedRoom', 'findRoomBalance', 'findRoomChargesRecord',
      ]);
      expect(adapter.requests[3].uri.queryParameters, {'username': account, 'roomId': '987'});
      final form = adapter.requests.last.data as FormData;
      expect(Map.fromEntries(form.fields), {
        'username': account, 'roomId': '987', 'pageNum': '1', 'pageSize': '20',
      });
      expect((await rememberedElectricityRoom())?.roomId, 4);
      expect(await AppKernel.instance.cachedElectricityBalance(account, 987), isNull);

      adapter.requests.clear();
      adapter.rechargeRoomResponse = (200, {'success': false, 'message': '未绑定'});
      final unbound = await run(args, kernelOpener: open);
      expect(jsonDecode(unbound.out)['error']['code'], 'unavailable');
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), [
        'checkAppAuth', 'account', 'findUserBindedRoom',
      ]);

      adapter.requests.clear();
      adapter.rechargeAccount = '2202500002';
      final mismatch = await run(args, kernelOpener: open);
      expect(jsonDecode(mismatch.out)['error']['code'], 'auth_failed');
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), ['checkAppAuth', 'account']);
    });

    test('uses the remembered room without a GUID and preserves a partial result', () async {
      await seedAccount();
      final adapter = _ElectricityTestAdapter()
        ..chargingRecordsResponse = (200, {'code': 0, 'message': '记录暂不可用'});
      final open = electricityOpener(adapter);

      final unbound = await run(args, kernelOpener: open);
      expect(jsonDecode(unbound.out)['error']['code'], 'unavailable');
      expect(adapter.requests, isEmpty);

      await AppKernel.instance.rememberElectricityRoom(account, binding);
      final result = await run(args, kernelOpener: open);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['roomId'], 4);
      expect(data['roomSource'], 'local');
      expect(data['balance']['value'], '18.0');
      expect(data['recordsStatus'], 'error');
      expect(data['records'], isNull);
      expect(data['recordsTotal'], isNull);
      expect(data['recordsError']['code'], 'unavailable');
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), [
        'findRoomBalance', 'findRoomChargesRecord',
      ]);
    });
  });

  test('electricity records reconcile the verified recharge room without a balance read', () async {
    await seedAccount();
    await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
    final adapter = _ElectricityTestAdapter()
      ..chargingRecordsResponse = (200, {
        'code': 1,
        'result': {'allCount': 5, 'data': [
          {'money': '1850', 'remark': '示例充值', 'payTypeName': '校园卡'},
        ]},
      });
    const args = ['electricity', 'records', '--recharge-room', '--page', '2', '--record-count', '2'];
    final result = await run(args, kernelOpener: electricityOpener(adapter));
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data, {
      'roomId': 987, 'roomSource': 'recharge', 'page': 2, 'pageSize': 2, 'total': 5,
      'records': [{'amountYuan': 18.5, 'remark': '示例充值', 'payType': '校园卡', 'paidAt': null}],
    });
    expect(adapter.requests.map((request) => request.uri.pathSegments.last),
        ['checkAppAuth', 'account', 'findUserBindedRoom', 'findRoomChargesRecord']);
    final form = adapter.requests.last.data as FormData;
    expect(Map.fromEntries(form.fields), {
      'username': '2202500001', 'roomId': '987', 'pageNum': '2', 'pageSize': '2',
    });
    expect(result.out, isNot(contains('SYNTHETIC_')));
    expect(await rememberedElectricityRoom(), isNull);

    final requests = adapter.requests.length;
    final cached = await run([...args, '--cached'], kernelOpener: electricityOpener(adapter));
    expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
    expect(adapter.requests, hasLength(requests));

    adapter.rechargeAccount = '2202500002';
    final wrongOwner = await run(args, kernelOpener: electricityOpener(adapter));
    expect(jsonDecode(wrongOwner.out)['error']['code'], 'auth_failed');
    expect(adapter.requests.skip(requests).map((r) => r.uri.pathSegments.last),
        ['checkAppAuth', 'account']);
  });

  test('electricity distinguishes an empty recharge page from a failed record read', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    await AppKernel.instance.rememberElectricityRoom(account, const RoomBindingRecord(
      campusId: 1, campusName: '示例校区', buildingId: 2, buildingName: '示例楼栋',
      floorId: 3, floorName: '示例楼层', roomId: 4, roomName: '示例房间',
    ));
    final adapter = _ElectricityTestAdapter()
      ..chargingRecordsResponse = (200, {'code': 1, 'result': {'allCount': 0, 'data': []}});
    final open = electricityOpener(adapter);
    final empty = await run(['electricity', 'records'], kernelOpener: open);
    expect(empty.code, 0, reason: empty.out);
    final emptyData = jsonDecode(empty.out)['data'];
    expect(emptyData['roomSource'], 'local');
    expect(emptyData['total'], 0);
    expect(emptyData['records'], isEmpty);

    adapter.chargingRecordsResponse = (200, {'code': 1, 'result': {'allCount': 5}});
    final malformed = await run(['electricity', 'records'], kernelOpener: open);
    expect(jsonDecode(malformed.out)['error']['code'], 'network_failed');

    adapter.chargingRecordsResponse = (200, {'code': 0, 'message': '记录暂不可用'});
    final balance = await run(['electricity', '--records'], kernelOpener: open);
    expect(balance.code, 0, reason: balance.out);
    final data = jsonDecode(balance.out)['data'];
    expect(data['balance']['value'], '18.0');
    expect(data['recordsStatus'], 'error');
    expect(data['records'], isNull);
    expect(data['recordsTotal'], isNull);
    expect(data['recordsError']['code'], 'unavailable');
  });

  test('electricity lists a building by floor without changing the binding', () async {
    var unavailableFloor = false;
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      final params = request.uri.queryParameters;
      final List<Map<String, Object>> rows;
      switch (request.uri.pathSegments.last) {
        case 'findFloorListByBuilding':
          expect(params['buildingId'], '2');
          rows = [{'id': 7, 'name': '示例二层'}, {'id': 3, 'name': '示例一层'}];
        case 'findRoomListByFloor':
          if (unavailableFloor && params['floorId'] == '3') {
            return jsonEncode({'code': 0, 'message': '楼层目录暂不可用'});
          }
          rows = switch (params['floorId']) {
            '7' => [{'id': 41, 'name': '示例房间', 'roomManuCode': 'A041'}],
            '3' => [],
            _ => fail('unexpected floor: $params'),
          };
        default:
          fail('unexpected electricity endpoint: ${request.uri.path}');
      }
      return jsonEncode({'code': 1, 'result': rows});
    }, contentType: 'application/json');
    Future<({int code, String out, String err})> query(List<String> args) => run(
      ['electricity', 'building-rooms', ...args],
      kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      },
    );

    final result = await query(['2']);
    expect(result.code, 0, reason: result.out + result.err);
    expect(jsonDecode(result.out)['data'], {
      'buildingId': 2,
      'roomCount': 1,
      'floors': [
        {'id': 7, 'name': '示例二层', 'rooms': [
          {'id': 41, 'name': '示例房间', 'code': 'A041'},
        ]},
        {'id': 3, 'name': '示例一层', 'rooms': []},
      ],
    });
    expect(adapter.requests, 3);
    expect(await rememberedElectricityRoom(), isNull);
    final cached = await query(['2', '--cached']);
    expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
    expect(adapter.requests, 3);

    unavailableFloor = true;
    final unavailable = await query(['2']);
    final envelope = jsonDecode(unavailable.out);
    expect(envelope['error']['code'], 'unavailable');
    expect(envelope['data'], isNull);
  });

  test('electricity buildings uses the selected account campus before the shared campus preference', () async {
    const account = '2202500001';
    const otherAccount = '2202500002';
    await seedAccount(cardNumber: otherAccount);
    await seedAccount(cardNumber: account);
    await AppKernel.instance.setMyCampusPreference(MyCampus.mailu);
    await AppKernel.instance.rememberElectricityRoom(account, const RoomBindingRecord(
      campusId: 3, campusName: '示例校区', buildingId: 2, buildingName: '示例楼栋',
      floorId: 3, floorName: '示例楼层', roomId: 4, roomName: '示例房间',
    ));

    final adapter = _ElectricityTestAdapter();
    final open = electricityOpener(adapter);
    for (final (args, expected) in <(List<String>, int)>[
      ([], 3),
      (['--account', otherAccount], 2),
      (['1'], 1),
    ]) {
      final result = await run(['electricity', 'buildings', ...args], kernelOpener: open);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['campusId'], expected);
      expect(adapter.requests.last.uri.queryParameters['campusId'], '$expected');
    }
    expect((await rememberedElectricityRoom())?.campusId, 3);
    expect(adapter.requests.map((request) => request.uri.pathSegments.last),
        everyElement('findBuildingList'));

    await AppKernel.instance.setMyCampusPreference(MyCampus.qingshan);
    final requests = adapter.requests.length;
    final unsupported = await run(['electricity', 'buildings', '--account', otherAccount],
        kernelOpener: open);
    expect(jsonDecode(unsupported.out)['error']['code'], 'unavailable');
    expect(adapter.requests, hasLength(requests));
  });

  test('electricity browses rooms and selects one locally', () async {
    await seedAccount();
    final adapter = _ElectricityTestAdapter();
    final open = electricityOpener(adapter);
    for (final (args, key, id, parent) in <(List<String>, String, int, String?)>[
      (['campuses'], 'campuses', 1, null),
      (['buildings', '1'], 'buildings', 2, 'campusId'),
      (['floors', '2'], 'floors', 3, 'buildingId'),
      (['rooms', '3'], 'rooms', 4, 'floorId'),
    ]) {
      final result = await run(['electricity', ...args], kernelOpener: open);
      expect(result.code, 0, reason: result.out);
      final node = jsonDecode(result.out)['data'][key][0];
      expect(node['id'], id, reason: result.out);
      if (key == 'rooms') expect(node['code'], 'A004');
      if (parent != null) {
        expect(adapter.requests.last.uri.queryParameters[parent], args.last);
      }
    }
    final invalid = await run(
      ['electricity', 'select', '1', '2', '3', '99'], kernelOpener: open,
    );
    expect(invalid.code, 2, reason: invalid.out);
    expect(await rememberedElectricityRoom(), isNull);

    final check = await run(['electricity', 'check', '4'], kernelOpener: open);
    expect(check.code, 0, reason: check.out);
    expect(jsonDecode(check.out)['data']['balance']['roomNo'], 'A004');
    expect(await rememberedElectricityRoom(), isNull);

    final result = await run(
      ['electricity', 'select', '1', '2', '3', '4'], kernelOpener: open,
    );
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data']['remoteBindingChanged'], isFalse);
    final room = await rememberedElectricityRoom();
    expect(room?.display, '示例校区 · 示例楼栋 · 示例楼层 · 示例房间');
    expect(adapter.requests.map((r) => r.uri.path),
        everyElement(isNot(endsWith('/bindUserRoom'))));

    final before = adapter.requests.length;
    final local = await run(['electricity', 'binding', '--cached'], kernelOpener: open);
    expect(local.code, 0, reason: local.out);
    expect(jsonDecode(local.out)['data']['room']['roomId'], 4);
    expect(adapter.requests, hasLength(before));
  });

  group('electricity recharge-options', () {
    const args = ['electricity', 'recharge-options'];

    Future<void> seedGuid() async =>
        writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');

    test('returns server room and GUI-supported methods without a payment', () async {
      await seedAccount();
      await seedGuid();
      final adapter = _ElectricityTestAdapter();
      final result = await run(args, kernelOpener: electricityOpener(adapter));
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'room': {'roomId': 987, 'displayName': '示例房间'},
        'minAmountYuan': 15,
        'maxAmountYuan': 500,
        'quickAmountsYuan': [10, 20, 50, 100, 200, 500],
        'methods': [{'key': 'card', 'label': '校园卡支付'}],
      });
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), [
        'checkAppAuth', 'account', 'findUserBindedRoom', 'findPayTypeList',
      ]);
      expect(result.out, isNot(contains('SYNTHETIC_')));
      expect(result.out, isNot(contains('/pay/')));
      expect(await rememberedElectricityRoom(), isNull);
    });

    test('rejects a GUID for another account before looking up a room', () async {
      await seedAccount();
      await seedGuid();
      final adapter = _ElectricityTestAdapter()..rechargeAccount = '2202500002';
      final result = await run(args, kernelOpener: electricityOpener(adapter));
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(result.out, isNot(contains(adapter.rechargeAccount)));
      expect(adapter.requests.map((r) => r.uri.pathSegments.last), ['checkAppAuth', 'account']);
    });

    test('requires a saved account and a GUID; cached mode never goes online', () async {
      await seedAccount();
      final adapter = _ElectricityTestAdapter();
      final open = electricityOpener(adapter);
      final unsaved = await run([...args, '--account', '2202500002'], kernelOpener: open);
      expect(jsonDecode(unsaved.out)['error']['code'], 'not_logged_in');
      final missing = await run(args, kernelOpener: open);
      expect(jsonDecode(missing.out)['error']['code'], 'unavailable');
      final cached = await run([...args, '--cached'], kernelOpener: open);
      expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
      expect(adapter.requests, isEmpty);
    });

    test('does not copy raw remote error messages into the envelope', () async {
      await seedAccount();
      await seedGuid();
      final adapter = _ElectricityTestAdapter()
        ..rechargeRoomResponse = (200, {'message': 'SYNTHETIC_ENCRYPTED_ID'});
      final result = await run(args, kernelOpener: electricityOpener(adapter));
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(result.out, isNot(contains('SYNTHETIC_ENCRYPTED_ID')));
    });
  });

  test('electricity recharge-preview confirms the room and debit without paying', () async {
    await seedAccount();
    await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
    final adapter = _ElectricityTestAdapter();
    final open = electricityOpener(adapter);
    const args = ['electricity', 'recharge-preview', '987', '--amount', '18.50'];

    final result = await run(args, kernelOpener: open);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {
      'room': {'roomId': 987, 'displayName': '示例房间'},
      'amountYuan': 18.5,
      'method': {'key': 'card', 'label': '校园卡支付'},
      'paymentSubmitted': false,
    });
    expect(result.out, isNot(contains('SYNTHETIC_')));
    expect(adapter.requests.where((r) => r.uri.path.endsWith('/cardPay')), isEmpty);
    expect(await rememberedElectricityRoom(), isNull);
  });

  test('electricity recharge-preview rejects unverified payment details', () async {
    await seedAccount();
    await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
    final invalidChannel = _ElectricityTestAdapter()
      ..rechargeCardPath = 'https://example.invalid/pay/cardPay';
    final wrongAccount = _ElectricityTestAdapter()..rechargeAccount = '2202500002';
    for (final (room, amount, adapter, code) in [
      ('4', '18.50', _ElectricityTestAdapter(), 'unavailable'),
      ('987', '14.99', _ElectricityTestAdapter(), 'usage'),
      ('987', '18.50', invalidChannel, 'unavailable'),
      ('987', '18.50', wrongAccount, 'auth_failed'),
    ]) {
      final result = await run(
        ['electricity', 'recharge-preview', room, '--amount', amount],
        kernelOpener: electricityOpener(adapter),
      );
      expect(jsonDecode(result.out)['error']['code'], code, reason: result.out);
      expect(adapter.requests.where((r) => r.uri.path.endsWith('/cardPay')), isEmpty);
    }

    final offline = _ElectricityTestAdapter();
    final cached = await run(
      ['electricity', 'recharge-preview', '987', '--amount', '18.50', '--cached'],
      kernelOpener: electricityOpener(offline),
    );
    expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
    expect(offline.requests, isEmpty);
  });

  group('electricity campus-card', () {
    const args = ['electricity', 'campus-card', '987', '--amount', '18.50'];

    setUp(() async {
      await seedAccount();
      await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
    });

    test('requires confirmation and pays the explicitly matched bound room once', () async {
      final adapter = _ElectricityTestAdapter()..rechargePaymentResponse = () =>
          (200, {'code': 0, 'success': true, 'result': {'remark': 'SYNTHETIC_RECEIPT'}});
      final open = electricityOpener(adapter);
      expect((await run(args, kernelOpener: open)).code, 2);
      expect((await run([...args, '--force', '--cached'], kernelOpener: open)).code, 2);
      expect(adapter.requests, isEmpty);

      final result = await run([...args, '--force'], kernelOpener: open);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'roomId': 987, 'amountYuan': 18.5, 'paymentStatus': 'accepted',
      });
      final writes = adapter.requests.where((r) => r.uri.path.endsWith('/cardPay'));
      expect(writes, hasLength(1));
      expect(writes.single.data, {
        'username': 'SYNTHETIC_ENCRYPTED_ID', 'openId': 'SYNTHETIC_OPEN_ID',
        'roomId': 987, 'money': '18.50',
      });
      expect(writes.single.followRedirects, false);
      expect(result.out, isNot(contains('SYNTHETIC_')));
      expect(await rememberedElectricityRoom(), isNull);
    });

    test('never pays a different account, room, low amount or offsite channel', () async {
      final wrongAccount = _ElectricityTestAdapter()..rechargeAccount = '2202500002';
      final wrongChannel = _ElectricityTestAdapter()
        ..rechargeCardPath = 'https://example.invalid/pay/cardPay';
      for (final (parameters, adapter, error) in [
        (args, wrongAccount, 'auth_failed'),
        (['electricity', 'campus-card', '4', '--amount', '18.50'], _ElectricityTestAdapter(), 'unavailable'),
        (['electricity', 'campus-card', '987', '--amount', '14.99'], _ElectricityTestAdapter(), 'usage'),
        (args, wrongChannel, 'unavailable'),
      ]) {
        final result = await run([...parameters, '--force'], kernelOpener: electricityOpener(adapter));
        expect(jsonDecode(result.out)['error']['code'], error);
        expect(adapter.requests.where((r) => r.uri.path.endsWith('/cardPay')), isEmpty);
      }
    });

    test('redirect and missing receipt result are uncertain writes, never retried', () async {
      for (final status in [200, 302]) {
        final adapter = _ElectricityTestAdapter()..rechargePaymentResponse = () =>
            (status, {'code': 0, 'success': true});
        final result = await run([...args, '--force'], kernelOpener: electricityOpener(adapter));
        expect(result.code, 7, reason: result.out);
        expect(jsonDecode(result.out)['error']['code'], 'outcome_unknown');
        expect(adapter.requests.where((r) => r.uri.path.endsWith('/cardPay')), hasLength(1));
      }
    });
  });

  test('electricity bind confirms, checks the saved account and sends once', () async {
    await seedAccount();
    final adapter = _ElectricityTestAdapter()..bindResponse = () => (200, {'code': 1});
    final open = electricityOpener(adapter);
    const args = ['electricity', 'bind', '1', '2', '3', '4'];
    expect((await run(args, kernelOpener: open)).code, 2);
    expect((await run([...args, '--force', '--cached'], kernelOpener: open)).code, 2);
    expect((await run([...args, '--force', '--account', '2202500002'],
        kernelOpener: open)).code, 3);
    expect(adapter.requests, isEmpty);

    final result = await run([...args, '--force'], kernelOpener: open);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data']['remoteBindingChanged'], isTrue);
    final writes = adapter.requests.where((r) => r.uri.path.endsWith('/bindUserRoom'));
    expect(writes, hasLength(1));
    expect(writes.single.uri.queryParameters, {'username': '2202500001', 'roomId': '4'});
    expect(writes.single.followRedirects, isFalse);
    expect((await rememberedElectricityRoom())?.roomId, 4);
  });

  test('electricity bind does not remember or replay an unconfirmed write', () async {
    await seedAccount();
    final adapter = _ElectricityTestAdapter();
    final open = electricityOpener(adapter);
    const args = ['electricity', 'bind', '1', '2', '3', '4', '--force'];
    for (final (receipt, errorCode) in <((int, Object), String)>[
      ((200, {'code': -1}), 'unavailable'),
      ((502, {'code': 1}), 'outcome_unknown'),
      ((200, {'message': 'no receipt'}), 'outcome_unknown'),
    ]) {
      adapter.requests.clear();
      adapter.bindResponse = () => receipt;
      final result = await run(args, kernelOpener: open);
      expect(jsonDecode(result.out)['error']['code'], errorCode);
      expect(adapter.requests.where((r) => r.uri.path.endsWith('/bindUserRoom')),
          hasLength(1));
      expect(await rememberedElectricityRoom(), isNull);
    }
  });

  test('electricity bind does not send or remember after a lookup timeout', () async {
    await seedAccount();
    final enteredLookup = Completer<void>();
    final releaseLookup = Completer<void>();
    final adapter = _ElectricityTestAdapter()
      ..beforeRooms = () {
        enteredLookup.complete();
        return releaseLookup.future;
      }
      ..bindResponse = () => (200, {'code': 1});
    final pending = run([
      'electricity', 'bind', '1', '2', '3', '4', '--force', '--timeout', '1',
    ], kernelOpener: electricityOpener(adapter));
    try {
      await enteredLookup.future.timeout(const Duration(seconds: 3));
      final result = await pending;
      expect(jsonDecode(result.out)['error']['code'], 'network_failed');
    } finally {
      releaseLookup.complete();
    }
    await Future<void>.delayed(Duration.zero);
    expect(adapter.requests.last.uri.path, endsWith('/findRoomListByFloor'));
    expect(await rememberedElectricityRoom(), isNull);
  });

  test(
    'electricity --cached reads the GUI card snapshot without making requests',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      const binding = RoomBindingRecord(
        campusId: 1,
        buildingId: 2,
        floorId: 3,
        roomId: 4321,
        campusName: '合成校区',
        buildingName: '合成楼栋',
        floorName: '合成楼层',
        roomName: '合成房间',
      );
      await (await kernel.box(
        'electricityBinding',
      )).put('2202500001', jsonEncode(binding.toJson()));
      const cache = ElectricityBalanceApplicationService();
      await cache.store.write(
        electricityBalanceSnapshotKey('2202500001', binding.roomId),
        (roomNo: '4321', balance: '18.0', unit: 'kWh'),
        DateTime.now(),
      );
      final adapter = _SspTestAdapter((_) {
        throw StateError('cached electricity attempted HTTP');
      });
      kernel.wxCourseDio.httpClientAdapter = adapter;

      final result = await run(['electricity', '--cached']);

      expect(result.code, 0, reason: result.out + result.err);
      expect(jsonDecode(result.out)['data']['balance']['value'], '18.0');
      expect(jsonDecode(result.out)['meta']['source'], 'cache');
      expect(jsonDecode(result.out)['meta']['fetchedAt'], isA<String>());
      expect(adapter.requests, 0);
    },
  );

  test('electricity live query returns shared snapshot time and GUI balance change', () async {
    await seedAccount();
    final kernel = AppKernel.instance;
    const binding = RoomBindingRecord(
      campusId: 1,
      buildingId: 2,
      floorId: 3,
      roomId: 4321,
      campusName: '合成校区',
      buildingName: '合成楼栋',
      floorName: '合成楼层',
      roomName: '合成房间',
    );
    await (await kernel.box('electricityBinding'))
        .put('2202500001', jsonEncode(binding.toJson()));
    final adapter = _ElectricityTestAdapter();

    final result = await run(
      ['electricity'],
      kernelOpener: electricityOpener(adapter),
    );

    expect(result.code, 0, reason: result.out + result.err);
    final envelope = jsonDecode(result.out);
    expect(envelope['data']['balance']['value'], '18.0');
    expect(envelope['data'], containsPair('balanceChange', null));
    expect(envelope['data'], containsPair('balanceChangeText', null));
    expect(envelope['meta']['source'], 'network');
    expect(envelope['meta']['fetchedAt'], isA<String>());

    adapter.balanceResponse = (200, {'code': 1, 'result': {
      'roomNo': 'A004', 'balance': '15.5', 'unit': 'kWh',
    }});
    final open = electricityOpener(adapter);
    final refreshed = await run(['electricity'], kernelOpener: open);
    final data = jsonDecode(refreshed.out)['data'];
    expect(data['balanceChange'], -2.5);
    expect(data['balanceChangeText'], '较上次减少 2.5 kWh');

    final cached = await run(['electricity', '--cached'], kernelOpener: open);
    expect(jsonDecode(cached.out)['data'], containsPair('balanceChange', null));
    expect(jsonDecode(cached.out)['meta']['fetchedAt'], jsonDecode(refreshed.out)['meta']['fetchedAt']);
    final same = await run(['electricity'], kernelOpener: open);
    expect(jsonDecode(same.out)['data'], containsPair('balanceChange', null));
    for (final (roomNo, balance, unit) in [
      ('A004', '12.5', 'Wh'),
      ('A005', '10.5', 'Wh'),
    ]) {
      adapter.balanceResponse = (200, {'code': 1, 'result': {
        'roomNo': roomNo, 'balance': balance, 'unit': unit,
      }});
      final changedQuery = await run(['electricity'], kernelOpener: open);
      expect(jsonDecode(changedQuery.out)['data'], containsPair('balanceChange', null));
    }
  });

  test('overview reports electricity refresh failure with only a valid selected-room cache', () async {
    const account = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: account);
    await seedAccount(cardNumber: other);
    const binding = RoomBindingRecord(
      campusId: 1, buildingId: 2, floorId: 3, roomId: 4321,
      campusName: '合成校区', buildingName: '合成楼栋',
      floorName: '合成楼层', roomName: '合成房间',
    );
    final kernel = AppKernel.instance;
    final box = await kernel.box('electricityBinding');
    for (final id in [account, other]) {
      await box.put(id, jsonEncode(binding.toJson()));
    }
    const cache = ElectricityBalanceApplicationService();
    Future<void> write(String id, int roomId, String value, DateTime at) =>
        cache.store.write(electricityBalanceSnapshotKey(id, roomId),
          (roomNo: 'A004', balance: value, unit: 'kWh'), at);
    final savedAt = DateTime.now().subtract(const Duration(minutes: 10));
    await write(account, binding.roomId, '20.0', savedAt);
    await write(other, binding.roomId, '99.0', savedAt);
    await write(account, binding.roomId + 1, '98.0', savedAt);
    final adapter = _ElectricityTestAdapter()
      ..balanceResponse = (200, {'code': -1, 'message': '示例服务暂不可用'});
    final open = electricityOpener(adapter);
    Future<dynamic> overviewElectricity() async {
      final result = await HttpOverrides.runZoned(
        () => run(['overview', '--account', account], kernelOpener: open),
        createHttpClient: (_) => throw StateError('Unexpected overview HTTP'),
      );
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data']['cards']['electricity'];
    }

    final fallback = await overviewElectricity();
    expect(fallback['status'], 'ok');
    expect(fallback['data']['balance']['value'], '20.0');
    expect(fallback['meta'], containsPair('source', 'cache'));
    expect(fallback['meta'], containsPair('fetchedAt', savedAt.toIso8601String()));
    expect(fallback['meta']['refreshError']['code'], 'unavailable');
    expect(adapter.requests.firstWhere((request) =>
      request.uri.path.endsWith('/findRoomBalance')).queryParameters['username'], account);

    final direct = await run(['electricity', '--account', account], kernelOpener: open);
    expect(jsonDecode(direct.out)['error']['code'], 'unavailable');

    adapter.failBalanceConnection = true;
    final disconnected = await overviewElectricity();
    expect(disconnected['data']['balance']['value'], '20.0');
    expect(disconnected['meta']['refreshError']['code'], 'network_failed');
    adapter.failBalanceConnection = false;

    adapter.balanceResponse = (200, {'code': 1, 'result': {
      'roomNo': 'A004', 'balance': '--', 'unit': 'kWh',
    }});
    final invalid = await overviewElectricity();
    expect(invalid['data']['balance']['value'], '20.0');
    expect(invalid['meta']['fetchedAt'], savedAt.toIso8601String());

    adapter.balanceResponse = (200, {'code': -1, 'message': '示例服务暂不可用'});
    await write(account, binding.roomId, '20.0',
      savedAt.subtract(const Duration(hours: 24)));
    final expired = await overviewElectricity();
    expect(expired['status'], 'error');
    expect(expired['error']['code'], 'unavailable');
  });

  test(
    'overview --cached returns per-card state without making requests',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      final wxAdapter = _SspTestAdapter((_) {
        throw StateError('cached overview attempted platform HTTP');
      });
      final imsAdapter = _SspTestAdapter((_) {
        throw StateError('cached overview attempted IMS HTTP');
      });
      kernel.wxCourseDio.httpClientAdapter = wxAdapter;
      (await kernel.imsDio(account: '2202500001')).httpClientAdapter =
          imsAdapter;

      final result = await run(['overview', '--cached']);

      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'];
      expect(data['status'], 'partial');
      expect(
        data['cards'].keys,
        containsAll([
          'today',
          'calendar',
          'electricity',
          'net-fee',
          'networkUsage',
          'grades',
          'homework',
          'weighted',
          'volunteer',
        ]),
      );
      expect(data['cards']['electricity']['status'], 'error');
      expect(data['cards']['electricity']['error']['code'], 'unavailable');
      expect(data['cards']['weighted']['status'], 'unavailable');
      expect(data['cards']['weighted']['error']['code'], 'cache_miss');
      expect(data['cards']['volunteer']['status'], 'unavailable');
      expect(data['cards']['volunteer']['error']['code'], 'cache_miss');
      expect(data['cards']['homework']['status'], 'unavailable');
      expect(data['cards']['homework']['error']['code'], 'cache_miss');
      expect(wxAdapter.requests, 0);
      expect(imsAdapter.requests, 0);
    },
  );

  test('overview keeps the net-fee card independent of a failed electricity card', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    final kernel = AppKernel.instance;
    const binding = RoomBindingRecord(
      campusId: 1, buildingId: 2, floorId: 3, roomId: 4321,
      campusName: '示例校区', buildingName: '示例楼栋',
      floorName: '示例楼层', roomName: '示例房间',
    );
    await (await kernel.box('electricityBinding')).put(savedAccount, jsonEncode(binding.toJson()));
    await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');

    var electricityReads = 0;
    var netFeeOffline = false;
    final adapter = _SspTestAdapter((request) {
      final action = request.uri.pathSegments.last;
      if (action == 'findRoomBalance') electricityReads++;
      return switch (action) {
        'checkAppAuth' => '{"code":200,"result":{"username":"synthetic-enc"}}',
        'account' when !netFeeOffline => '{"code":"E00","balance":31.25}',
        'detail' when !netFeeOffline => '{"code":200,"list":[]}',
        _ => throw DioException(requestOptions: request, type: DioExceptionType.connectionError),
      };
    }, contentType: 'application/json');
    Future<Map<String, dynamic>> readOverview({bool cached = false}) async {
      electricityReads = 0;
      final result = await HttpOverrides.runZoned(
        () => run(['overview', if (cached) '--cached'], kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          opened.wxCourseDio.httpClientAdapter = adapter;
          return opened;
        }),
        createHttpClient: (_) => throw StateError('Unexpected overview HTTP'),
      );
      expect(result.code, 0, reason: result.out + result.err);
      final cards = jsonDecode(result.out)['data']['cards'] as Map<String, dynamic>;
      expect(cards['electricity']['status'], 'error');
      expect(electricityReads, cached ? 0 : 1);
      return cards['net-fee'] as Map<String, dynamic>;
    }

    final absent = await readOverview(cached: true);
    expect(absent['status'], 'unavailable');
    expect(absent['error']['code'], 'cache_miss');

    final fresh = await readOverview();
    expect(fresh['status'], 'ok');
    expect(fresh['data'], containsPair('balance', 31.25));
    expect(fresh['data'], isNot(contains('electricity')));
    final fetchedAt = fresh['data']['fetchedAt'];
    expect(fetchedAt, isA<String>());

    netFeeOffline = true;
    final fallback = await readOverview();
    expect(fallback['status'], 'ok');
    expect(fallback['data'], containsPair('balance', 31.25));
    expect(fallback['data'], containsPair('cached', true));
    expect(fallback['data'], containsPair('fetchedAt', fetchedAt));
    expect(fallback['data']['refreshError'], isNotNull);
    expect(fallback['meta'], containsPair('source', 'cache'));

    final reopened = await opener()();
    await (await reopened.box('wxPlatform')).put('guid', 'another-synthetic-guid');
    final unverified = await readOverview();
    expect(unverified['status'], 'unavailable');
    expect(unverified['error']['code'], 'unavailable');
  });

  test('overview volunteer projection includes previous-year comparison', () {
    final data = overviewVolunteerHoursData(
      const VolunteerHoursStats(
        total: 12.5,
        currentYear: 3.5,
        previousYear: 4,
        xn: 2026,
        yearKnown: true,
      ),
    );

    expect(data, {
      'totalHours': 12.5,
      'currentYearHours': 3.5,
      'previousYearHours': 4,
      'year': '2026-2027学年',
      'previousYear': '2025-2026学年',
      'yearKnown': true,
    });
  });

  test('overview volunteer projection keeps unknown school-year hours null', () {
    final data = overviewVolunteerHoursData(
      const VolunteerHoursStats(
        total: 12.5,
        currentYear: 0,
        previousYear: 0,
        xn: 2026,
        yearKnown: false,
      ),
    );

    expect(data['currentYearHours'], isNull);
    expect(data['previousYearHours'], isNull);
    expect(data['yearKnown'], isFalse);
  });

  test('overview projects cached Chaoxing homework without refreshing it', () async {
    await seedAccount();
    final now = DateTime(2026, 11, 4, 10);
    final deadlinePrefs = HomeworkDeadlinePrefsStore();
    addTearDown(deadlinePrefs.dispose);
    await deadlinePrefs.save(const HomeworkDeadlinePrefs(
      beforeThreshold: HomeworkDeadlineFormat.hours,
    ));
    await (await AppKernel.instance.chaoxingStore('2202500001')).save(
      ChaoxingSnapshot(
        fetchedAt: now,
        works: [
          ChaoxingWork(
            workId: 'work-1',
            title: '线性代数作业',
            courseId: 'course-1',
            courseName: '线性代数',
            status: ChaoxingWorkStatus.todo,
            dueAt: DateTime(2020, 1, 1),
          ),
          ChaoxingWork(
            workId: 'work-2',
            title: '概率论作业',
            courseId: 'course-2',
            courseName: '概率论',
            status: ChaoxingWorkStatus.todo,
            dueAt: DateTime(2026, 11, 5, 12),
          ),
          const ChaoxingWork(
            workId: 'done-1',
            title: '已完成',
            courseId: 'course-1',
            courseName: '线性代数',
            status: ChaoxingWorkStatus.done,
          ),
        ],
        pendingCourseKeys: const ['course-2/class-2'],
      ),
    );

    final result = await run(['overview', '--cached']);

    expect(result.code, 0, reason: result.out + result.err);
    final card = jsonDecode(result.out)['data']['cards']['homework'];
    expect(card['status'], 'ok');
    expect(card['data']['todoCount'], 2);
    expect(card['data']['warning'], '部分课程尚未扫描');
    expect(card['data']['warningCode'], 'pendingCourses');
    final byKey = {
      for (final work in card['data']['works'] as List) work['key']: work,
    };
    expect(byKey['course-1/work-1'], {
      'key': 'course-1/work-1',
      'title': '线性代数作业',
      'courseName': '线性代数',
      'dueAt': DateTime(2020, 1, 1).toIso8601String(),
      'overdue': true,
      'remainingText': '已截止',
    });
    expect(byKey['course-2/work-2']['remainingText'], '还剩 26 小时');

    final human = await run(['overview', '--cached', '--human']);
    expect(human.code, 0, reason: human.out + human.err);
    expect(human.out, contains('作业：2 项待交（部分课程尚未扫描）'));

    final snapshotStore = await AppKernel.instance.chaoxingStore('2202500001');
    final cached = (await snapshotStore.load())!;
    await snapshotStore.save(ChaoxingSnapshot(
      works: cached.works,
      failedCourseKeys: const ['course-2/class-2'],
    ));
    final partial = await run(['overview', '--cached']);
    expect(partial.code, 0, reason: partial.out + partial.err);
    final partialCard = jsonDecode(partial.out)['data']['cards']['homework'];
    expect(partialCard['status'], 'ok');
    expect(partialCard['data']['todoCount'], 2);
    expect(partialCard['data']['fetchedAt'], isNull);
    expect(partialCard['data']['warningCode'], 'failedCourses');
  });

  test('chaoxing space reads the signed-in menu, inbox and courses without a snapshot or leaking credentials', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    final store = await kernel.chaoxingStore(account);
    const passport = 'synthetic-space-passport';
    const signedLink = '0123456789abcdef0123456789abcdef';
    const redirectToken = 'synthetic-space-redirect';
    final base = File('test/fixtures/chaoxing_space_base.html').readAsStringSync();
    const hiddenLabel = 'synthetic-hidden-menu-text';
    var badgeResponse = '{"status":true,"msg":true}';
    var inboxResponse = '''{"status":true,"notices":{"list":[
      {"uuid":"synthetic-notice","title":"课堂提醒","isread":false}
    ]}}''';
    var spacePage = base.replaceFirst('</body>', '''
      <div class="label-item" hidden><div role="menuitem">$hiddenLabel</div></div>
      <div class="label-item"><div role="menuitem"><script>$hiddenLabel</script></div></div>
      </body>''');
    bool isSpaceRoot(RequestOptions request) => request.uri.host == 'i.chaoxing.com' &&
        (request.uri.path.isEmpty || request.uri.path == '/');
    final adapter = _SspTestAdapter((request) {
      final uri = request.uri;
      if (uri.path.endsWith('/cas/jxufe/index')) {
        return File('test/fixtures/chaoxing_gateway_page.html').readAsStringSync();
      }
      if (uri.path.endsWith('/cas/jxufe/login')) return '{"status":true}';
      if (isSpaceRoot(request)) return '';
      if (uri.host == 'i.chaoxing.com' && uri.path == '/base' &&
          request.headers['Cookie'] == 'UID=$passport') {
        return spacePage;
      }
      if (request.method == 'GET' && request.headers['Cookie'] == 'UID=$passport') {
        if (uri.host == 'i.chaoxing.com' && uri.path == '/base/getNoticeCount') {
          return badgeResponse;
        }
        if (uri.host == 'notice.chaoxing.com' &&
            uri.path == '/pc/notice/getNoticeList' && uri.queryParameters['s'] == signedLink) {
          return inboxResponse;
        }
        if (uri.host == 'mooc1.chaoxing.com' && uri.path == '/visit/courses') {
          return File('test/fixtures/chaoxing_courses.html').readAsStringSync();
        }
      }
      throw StateError('Unexpected learning-space request');
    },
      setCookie: (request) => request.uri.path.endsWith('/cas/jxufe/login')
          ? 'UID=$passport; Path=/; Domain=.chaoxing.com' : null,
      location: (request) => isSpaceRoot(request) ? '/base?t=$redirectToken' : null,
      statusFor: (request) => isSpaceRoot(request) ? 302 : 200,
    );
    final dio = Dio(BaseOptions(followRedirects: false, validateStatus: (_) => true))
        ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final http = ChaoxingHttpClient(dio, minRequestInterval: Duration.zero);
    final repository = ChaoxingRepository(
      auth: ChaoxingAuthRemoteDataSource(http),
      mooc: ChaoxingMoocRemoteDataSource(http),
      notice: ChaoxingNoticeRemoteDataSource(http),
      sign: ChaoxingSignRemoteDataSource(http),
      fetchTicket: (_) async => const Right(
        'https://unified-auth.chaoxing.com/login_auth/cas/jxufe/index?ticket=ST-fake',
      ),
      store: store,
    );
    Future<({int code, String out, String err})> space(List<String> args) =>
        run(['chaoxing', 'space', ...args],
          kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
            kernel, repository, keepOpen: true,
            onStore: () => fail('learning-space entry does not read the snapshot'),
          ),
        );

    final result = await space(['--account', account]);
    expect(result.code, 0, reason: result.out + result.err);
    expect(jsonDecode(result.out)['data'], {
      'title': '个人空间',
      'url': 'https://i.chaoxing.com/base',
      'menu': ['收件箱', '课程'],
    });
    for (final secret in [passport, signedLink, redirectToken, 'ST-fake', hiddenLabel]) {
      expect(result.out + result.err, isNot(contains(secret)));
    }

    final inbox = await space(['inbox']);
    expect(inbox.code, 0, reason: inbox.out + inbox.err);
    final inboxData = jsonDecode(inbox.out)['data'];
    expect(inboxData['hasNew'], isTrue);
    expect(inboxData['noticeCount'], 1);
    expect(inboxData['notices'].single['title'], '课堂提醒');
    expect(inboxData['notices'].single['read'], isFalse);
    for (final secret in [passport, signedLink, redirectToken, 'ST-fake']) {
      expect(inbox.out + inbox.err, isNot(contains(secret)));
    }

    badgeResponse = '{"status":true,"msg":false}';
    final noBadge = await space(['inbox']);
    expect(jsonDecode(noBadge.out)['data']['hasNew'], isFalse);
    badgeResponse = '{"status":true,"msg":"synthetic-private-response"}';
    final unknownBadge = await space(['inbox']);
    expect(jsonDecode(unknownBadge.out)['data']['hasNew'], isNull);
    expect(jsonDecode(unknownBadge.out)['data']['noticeCount'], 1);
    expect(unknownBadge.out + unknownBadge.err, isNot(contains('synthetic-private-response')));

    inboxResponse = '{"status":false}';
    final badInbox = await space(['inbox']);
    expect(jsonDecode(badInbox.out)['error']['code'], 'unavailable');

    final courses = await space(['courses']);
    expect(courses.code, 0, reason: courses.out + courses.err);
    final courseData = jsonDecode(courses.out)['data'];
    expect(courseData['courses'], hasLength(4));
    expect(courseData['courses'].first['key'], '100000001/200000001');
    expect(courseData['courses'].first['name'], '计算机组成原理');
    expect(courseData['courses'].first['termCode'], '261');
    expect(courses.out + courses.err, isNot(contains(passport)));
    expect(courses.out, isNot(contains('/visit/stucoursemiddle')));
    expect(await store.load(), isNull);

    final requests = adapter.requests;
    final offline = await space(['--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    final offlineInbox = await space(['inbox', '--cached']);
    expect(jsonDecode(offlineInbox.out)['error']['code'], 'cache_miss');
    final offlineCourses = await space(['courses', '--cached']);
    expect(jsonDecode(offlineCourses.out)['error']['code'], 'cache_miss');
    final unknown = await space(['--account', '2202500002']);
    expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');
    expect(adapter.requests, requests);

    repository.invalidateSession();
    spacePage = '<title>个人空间</title><p>页面暂不可用</p>';
    final missing = await space([]);
    expect(jsonDecode(missing.out)['error']['code'], 'unavailable');

    repository.invalidateSession();
    spacePage = base.replaceFirst('</body>', '<p>请输入图片中的验证码</p></body>');
    final challenged = await space([]);
    expect(jsonDecode(challenged.out)['error']['code'], 'unavailable');
    expect(challenged.out + challenged.err, isNot(contains(signedLink)));
    expect(repository.hasSession, isTrue, reason: 'a missing menu must not invalidate the shared passport');
  });

  test('overview refresh explicitly updates the shared homework snapshot', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    final store = await kernel.chaoxingStore(account);
    final now = DateTime(2026, 11, 4, 10);
    var challenged = false;
    String fixture(String name) => File('test/fixtures/chaoxing_$name').readAsStringSync();
    final adapter = _SspTestAdapter(
      (request) {
        final path = request.uri.path;
        if (path.endsWith('/cas/jxufe/index')) return fixture('gateway_page.html');
        if (path.endsWith('/cas/jxufe/login')) return '{"status":true}';
        if (request.uri.host == 'i.chaoxing.com') return fixture('space_base.html');
        if (path.endsWith('/visit/courses')) {
          return challenged ? 'synthetic-private-response' : fixture('courses.html');
        }
        if (path.endsWith('/stucoursemiddle')) {
          return fixture(request.uri.queryParameters['courseid'] == '100000002'
              ? 'course_middle_lin.html' : 'course_middle.html');
        }
        if (path.endsWith('/work/getAllWork')) {
          return fixture(request.uri.queryParameters['courseId'] == '100000002'
              ? 'work_list.html' : 'work_empty.html');
        }
        if (path.endsWith('/signStat/getActiveList')) return fixture('sign_statistics.json');
        if (path.endsWith('/notice/getNoticeList')) return fixture('notices.json');
        throw StateError('Unexpected learning-platform test request');
      },
      setCookie: (request) => request.uri.path.endsWith('/cas/jxufe/login')
          ? 'UID=synthetic-uid; Path=/; Domain=.chaoxing.com' : null,
      statusFor: (request) => challenged && request.uri.path.endsWith('/visit/courses')
          ? 202 : 200,
    );
    final dio = Dio(BaseOptions(followRedirects: false, validateStatus: (_) => true))
        ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final http = ChaoxingHttpClient(dio, minRequestInterval: Duration.zero);
    final repository = ChaoxingRepository(
      auth: ChaoxingAuthRemoteDataSource(http),
      mooc: ChaoxingMoocRemoteDataSource(http),
      notice: ChaoxingNoticeRemoteDataSource(http),
      sign: ChaoxingSignRemoteDataSource(http),
      fetchTicket: (_) async => const Right(
        'https://unified-auth.chaoxing.com/login_auth/cas/jxufe/index?ticket=ST-fake',
      ),
      store: store,
      now: () => now,
    );
    Future<({int code, String out, String err})> query(List<String> flags) =>
        HttpOverrides.runZoned(
          () => run(['overview', ...flags], kernelOpener: ({dataDir, account}) async =>
              _ChaoxingKernel(kernel, repository, keepOpen: true)),
          createHttpClient: (_) => throw StateError('Unexpected test HTTP'),
        );
    Map<String, dynamic> cards(({int code, String out, String err}) result) {
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data']['cards'] as Map<String, dynamic>;
    }

    expect(cards(await query([]))['homework']['error']['code'], 'cache_miss');
    expect(adapter.requests, 0);
    for (final offline in ['--cached', '--no-refresh']) {
      final conflict = await query(['--refresh', offline]);
      expect(conflict.code, 2, reason: conflict.out);
      expect(jsonDecode(conflict.out)['error']['code'], 'usage');
    }
    final unknown = cards(await query(['--refresh', '--account', '2202500002']));
    expect(unknown['homework']['error']['code'], 'not_logged_in');
    expect(adapter.requests, 0);

    final freshResult = await query(['--refresh', '--verbose']);
    final fresh = cards(freshResult)['homework'];
    expect(fresh['status'], 'ok', reason: '$fresh ${freshResult.err}');
    expect(fresh['meta']['source'], 'live');
    expect(fresh['data']['todoCount'], 1);
    final afterRefresh = adapter.requests;
    expect(afterRefresh, greaterThan(0));
    final cached = cards(await query(['--cached']))['homework'];
    expect(cached['data'], fresh['data']);
    expect(cached['meta']['source'], 'cache');
    expect(adapter.requests, afterRefresh);

    challenged = true;
    final result = await query(['--refresh', '--verbose']);
    final failed = cards(result);
    expect(failed['homework']['status'], 'ok');
    expect(failed['homework']['meta']['source'], 'cache');
    expect(failed['homework']['meta']['refreshError']['code'], 'network_failed');
    expect(failed['homework']['data'], fresh['data']);
    expect(failed['calendar']['status'], 'ok');
    expect(result.out + result.err, isNot(contains('synthetic-private-response')));
    final afterChallenge = adapter.requests;
    expect(afterChallenge, greaterThan(afterRefresh));

    // An explicit dashboard refresh must still respect the repository cooldown.
    final cooling = cards(await query(['--refresh']))['homework'];
    expect(cooling['meta']['refreshError']['code'], 'network_failed');
    expect(adapter.requests, afterChallenge);

    await store.clear();
    final noFallback = cards(await query(['--refresh']));
    expect(noFallback['homework']['status'], 'error');
    expect(noFallback['homework']['error']['code'], 'network_failed');
    expect(noFallback['calendar']['status'], 'ok');
    expect(adapter.requests, afterChallenge);
  });

  test(
    'aa uses the GUI ledger and settlement without crossing accounts',
    () async {
      await seedAccount();
      const first = '2202500001';
      const second = '2202500002';
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = first;
      final store = await gui.read(aaStoreProvider.future);
      await store.saveMembers(const [
        AaMember(id: 'a', name: '同学甲'),
        AaMember(id: 'b', name: '同学乙'),
      ]);
      final date = DateTime(2026, 11, 4);
      await store.saveExpenses([
        AaExpense(
          id: 'meal',
          title: '聚餐',
          amount: 10.01,
          payerId: 'a',
          participantIds: const ['a', 'b'],
          date: date,
          createdAt: date,
        ),
      ]);
      final shared = await gui.read(aaDataProvider.future);

      final result = await run(['aa', '--cached']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['members'].length, 2);
      expect(data['expenses'].single['amountCents'], 1001);
      expect(data['settlement']['totalCents'], shared.settlement.totalCents);
      expect(data['settlement']['transfers'].single, {
        'fromId': 'b',
        'toId': 'a',
        'cents': 500,
      });

      final unknown = await run(['aa', '--account', second]);
      expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');
      await seedAccount(cardNumber: second);
      final other = await run(['aa']);
      expect(other.code, 0, reason: other.out);
      expect(jsonDecode(other.out)['data']['members'], isEmpty);
    },
  );

  test(
    'aa CLI mutations use the shared application rules and ledger',
    () async {
      await seedAccount();
      final firstResult = await run(['aa', 'members', 'add', '--name', '同学甲']);
      expect(firstResult.code, 0, reason: firstResult.out);
      final first = jsonDecode(firstResult.out)['data']['member'];
      final secondResult = await run([
        'aa',
        'members',
        'add',
        '--name',
        '同学乙',
        '--student-no',
        '2202500002',
      ]);
      expect(secondResult.code, 0, reason: secondResult.out);
      final second = jsonDecode(secondResult.out)['data']['member'];
      final editMember = await run([
        'aa',
        'members',
        'edit',
        second['id'],
        '--class',
        '25示例1班',
      ]);
      expect(editMember.code, 0, reason: editMember.out);
      expect(
        jsonDecode(editMember.out)['data']['member']['className'],
        '25示例1班',
      );

      final expenseResult = await run([
        'aa',
        'expenses',
        'add',
        '--title',
        '聚餐',
        '--cents',
        '1001',
        '--payer',
        first['id'],
        '--participants',
        '${first['id']},${second['id']}',
        '--date',
        '2026-11-04',
      ]);
      expect(expenseResult.code, 0, reason: expenseResult.out);
      final expense = jsonDecode(expenseResult.out)['data']['expense'];
      expect(expense['amountCents'], 1001);
      final editExpense = await run([
        'aa',
        'expenses',
        'edit',
        expense['id'],
        '--title',
        '聚餐补记',
        '--cents',
        '1205',
      ]);
      expect(editExpense.code, 0, reason: editExpense.out);
      expect(jsonDecode(editExpense.out)['data']['expense']['title'], '聚餐补记');
      expect(
        jsonDecode(editExpense.out)['data']['expense']['amountCents'],
        1205,
      );

      final shared = await (await AppKernel.instance.aaStore(
        '2202500001',
      )).loadLedger();
      expect(shared.members, hasLength(2));
      expect(shared.expenses, hasLength(1));
      expect(shared.settlement.totalCents, 1205);

      final blockedDelete = await run(['aa', 'members', 'delete', first['id']]);
      expect(blockedDelete.code, 2);
      expect(jsonDecode(blockedDelete.out)['error']['code'], 'usage');

      final offlineWrite = await run([
        'aa',
        'members',
        'add',
        '--name',
        '离线写入',
        '--cached',
      ]);
      expect(offlineWrite.code, 2);
      final deleteExpense = await run([
        'aa',
        'expenses',
        'delete',
        expense['id'],
      ]);
      expect(deleteExpense.code, 0, reason: deleteExpense.out);
      final deleteMember = await run(['aa', 'members', 'delete', first['id']]);
      expect(deleteMember.code, 0, reason: deleteMember.out);
      final finalLedger = await (await AppKernel.instance.aaStore(
        '2202500001',
      )).loadLedger();
      expect(finalLedger.members, hasLength(1));
      expect(finalLedger.expenses, isEmpty);
    },
  );

  test(
    'aa members self imports the locally saved account name without network',
    () async {
      await seedAccount(displayName: '  同学甲  ');

      final result = await run(['aa', 'members', 'self']);

      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['action'], 'added');
      expect(data['self']['name'], '同学甲');
      expect(data['self']['member']['name'], '同学甲');
      expect(data['members'], hasLength(1));
      expect(data['summary'], contains('已添加你自己'));
    },
  );

  test(
    'network usage shares dashboard details and the usage cache',
    () async {
      await seedAccount();
      const own = '2202500001';
      final kernel = AppKernel.instance;
      await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      final networkAdapter = _CampusNetworkAdapter(own);
      gui.read(wxcourseDioProvider).httpClientAdapter = networkAdapter;
      gui.read(currentAccountProvider.notifier).state = own;
      expect(
        gui.read(networkServiceDataSourceProvider),
        same(kernel.networkService(own)),
      );
      final guiOverview = await gui.read(networkAccountProvider.future);
      await networkUsageSnapshotStore.write(
        networkUsageSnapshotKey(own, 'synthetic-guid'),
        (mb: 10, start: null, end: null),
        DateTime.now(),
      );

      final usage = await run(['network', 'usage']);
      expect(usage.code, 0, reason: '${usage.out}${usage.err} ${networkAdapter.paths}');
      final usageEnvelope = jsonDecode(usage.out);
      expect(usageEnvelope['data']['usedFlowMb'], guiOverview.useFlow);
      expect(usageEnvelope['data']['planName'], guiOverview.planName);
      expect(usageEnvelope['data']['usedMinutes'], guiOverview.useTime);
      expect(usageEnvelope['data']['change'], {
        'kind': 'updated',
        'text': '流量已更新',
      });
      final savedUsage = await kernel.cachedNetworkUsage(
        own, 'synthetic-guid',
      );
      expect(
        usageEnvelope['meta']['fetchedAt'],
        savedUsage!.savedAt.toIso8601String(),
      );
      expect(networkAdapter.paths.where((path) => path.endsWith('/dashboard')), hasLength(2));

      for (final secret in [
        'Test123456',
        '110101200001010010',
        'synthetic-guid',
        'synthetic-private-cookie',
      ]) {
        expect(usage.out + usage.err, isNot(contains(secret)));
      }

      final offline = await run(['network', 'usage', '--no-refresh']);
      expect(offline.code, 0, reason: offline.out);
      expect(jsonDecode(offline.out)['data']['usedFlowMb'], 1536.25);
      expect(jsonDecode(offline.out)['meta']['source'], 'cache');

      const other = '2202500002';
      await seedAccount(cardNumber: other);
      final missing = await run(['network', 'usage', '--cached']);
      expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
      await AppKernel.open(dataDir: tmp.path);
      final otherGui = ProviderContainer();
      addTearDown(otherGui.dispose);
      otherGui.read(wxcourseDioProvider).httpClientAdapter =
          _CampusNetworkAdapter(own);
      final mismatched = await run(['network']);
      expect(
        jsonDecode(mismatched.out)['error']['code'],
        'unavailable',
        reason: mismatched.out,
      );
      expect(mismatched.out + mismatched.err, isNot(contains('1536.25')));
    },
  );

  test('network profile shares GUI account details and guards sensitive output', () async {
    const own = '2202500001';
    const other = '2202500002';
    const guid = 'synthetic-guid';
    await seedAccount(cardNumber: own);
    await seedAccount(cardNumber: other);
    final kernel = AppKernel.instance;
    await (await kernel.box('wxPlatform')).put('guid', guid);
    final adapter = _CampusNetworkAdapter(own)
      ..dashboardDetails.addAll({
        'userRealName': '同学甲',
        'startDate': DateTime(2026, 11, 15).millisecondsSinceEpoch,
        'stopDate': DateTime(2026, 12, 14).millisecondsSinceEpoch,
        'ipCount': 2,
        'multiLogin': 1,
        'userGroup': {'ipMaxCount': 3},
        'userId': 'private-user-id',
        'phone': '13800000001',
      });
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(wxcourseDioProvider).httpClientAdapter = adapter;
    gui.read(currentAccountProvider.notifier).state = own;
    final account = await gui.read(networkAccountProvider.future);

    Future<({int code, String out, String err})> profileRun(List<String> args) =>
        run(['network', 'profile', ...args], kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          opened.wxCourseDio.httpClientAdapter = adapter;
          return opened;
        });

    final beforeInvalid = adapter.paths.length;
    final unconfirmed = await profileRun(['--account', own, '--show-password']);
    expect(jsonDecode(unconfirmed.out)['error']['code'], 'usage');
    final offline = await profileRun(['--account', own, '--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    expect(adapter.paths, hasLength(beforeInvalid));

    final profile = await profileRun(['--account', own]);
    expect(profile.code, 0, reason: '${profile.out}${profile.err} ${adapter.paths}');
    expect(jsonDecode(profile.out)['data'], {
      'userName': account.userName,
      'realName': account.realName,
      'maskedIdNumber': '110****0010',
      'planName': account.planName,
      'cycleStartsAt': account.startAt!.toIso8601String(),
      'cycleEndsAt': account.expireAt!.toIso8601String(),
      'onlineIpCount': account.ipCount,
      'maxOnlineIpCount': account.ipMaxCount,
      'multiLogin': account.multiLogin,
      'password': '**********',
      'passwordRevealed': false,
    });

    final revealed = await profileRun(['--account', own, '--show-password', '--force']);
    expect(revealed.code, 0, reason: revealed.out);
    expect(jsonDecode(revealed.out)['data']['password'], 'Test123456');
    expect(jsonDecode(revealed.out)['data']['passwordRevealed'], isTrue);
    final mismatch = await profileRun(['--account', other, '--show-password', '--force']);
    expect(jsonDecode(mismatch.out)['error']['code'], 'unavailable');
    expect(mismatch.out + mismatch.err, isNot(contains('同学甲')));
    expect(profile.out + profile.err + mismatch.out + mismatch.err + revealed.err,
        isNot(contains('Test123456')));
    for (final secret in [
      '110101200001010010', '13800000001', 'private-user-id', guid,
      'synthetic-private-cookie',
    ]) {
      expect(profile.out + profile.err + revealed.out + revealed.err +
          mismatch.out + mismatch.err, isNot(contains(secret)));
    }
    expect(adapter.profileWrites, isEmpty);
    expect(adapter.passwordWrites, isEmpty);
    expect(await (await opener()()).cachedNetworkUsage(own, guid), isNull);
  });

  test('overview keeps only a valid selected campus network usage snapshot on failure', () async {
    const account = '2202500001';
    const other = '2202500002';
    const guid = 'synthetic-guid';
    await seedAccount(cardNumber: account);
    await seedAccount(cardNumber: other);
    final box = await AppKernel.instance.box('wxPlatform');
    await box.put('guid', guid);
    final now = DateTime.now();
    final savedAt = now.subtract(const Duration(minutes: 10));
    final cycleStart = DateTime(now.year, now.month, now.day - 7);
    final today = DateTime(now.year, now.month, now.day);
    Future<void> write(String id, String key, double mb, DateTime at, DateTime end) =>
        networkUsageSnapshotStore.write(networkUsageSnapshotKey(id, key),
          (mb: mb, start: cycleStart.millisecondsSinceEpoch, end: end.millisecondsSinceEpoch), at);
    await write(other, guid, 99, savedAt, today);
    await write(account, 'synthetic-other-guid', 98, savedAt, today);
    final adapter = _CampusNetworkAdapter(account)..dashboardStatus = 503;
    var networkAdapter = adapter;
    Future<AppKernel> open({String? dataDir, String? account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.wxCourseDio.httpClientAdapter = networkAdapter;
      return kernel;
    }

    Future<dynamic> overviewUsage() async {
      final result = await HttpOverrides.runZoned(
        () => run(['overview', '--account', account], kernelOpener: open, now: now),
        createHttpClient: (_) => throw StateError('Unexpected overview HTTP'),
      );
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data']['cards']['networkUsage'];
    }

    final missing = await overviewUsage();
    expect(missing['status'], 'error');
    expect(missing['error']['code'], 'network_failed');

    await write(account, guid, 20, savedAt, today);
    final fallback = await overviewUsage();
    expect(fallback['status'], 'ok');
    expect(fallback['data'], {
      'usedFlowMb': 20,
      'cycleStartsAt': cycleStart.toIso8601String(),
      'cycleEndsAt': today.toIso8601String(),
    });
    expect(fallback['meta'], containsPair('source', 'cache'));
    expect(fallback['meta'], containsPair('fetchedAt', savedAt.toIso8601String()));
    expect(fallback['meta']['refreshError']['code'], 'network_failed');

    final direct = await run(['network', 'usage', '--account', account], kernelOpener: open);
    expect(direct.code, CliErrorCode.network.exitCode);
    expect(jsonDecode(direct.out)['error']['code'], 'network_failed');

    adapter.dashboardStatus = 200;
    adapter.dashboardFlow = -1;
    final invalid = await overviewUsage();
    expect(invalid['data']['usedFlowMb'], 20);
    expect(invalid['meta']['refreshError']['code'], 'network_failed');

    networkAdapter = _CampusNetworkAdapter(other);
    final mismatch = await overviewUsage();
    expect(mismatch['data']['usedFlowMb'], 20);
    expect(mismatch['meta']['refreshError']['code'], 'unavailable');

    networkAdapter = adapter..dashboardStatus = 503;
    await write(account, guid, 20, savedAt.subtract(const Duration(hours: 24)), today);
    expect((await overviewUsage())['status'], 'error');
    await write(account, guid, 20, savedAt, DateTime(now.year, now.month, now.day - 1));
    final closedCycle = await overviewUsage();
    expect(closedCycle['status'], 'error');
    expect(closedCycle['error']['code'], 'network_failed');
  });

  test(
    'materials and zongce read the same ledger and calculate with GUI rules',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final kernel = AppKernel.instance;
      final attachmentDir =
          '${tmp.path}${Platform.pathSeparator}shared-attachments';
      await Directory(attachmentDir).create(recursive: true);
      final attachmentPath =
          '$attachmentDir${Platform.pathSeparator}certificate.pdf';
      await File(attachmentPath).writeAsBytes([1, 2, 3, 4]);
      final store = await kernel.zcStore(own, filesDir: attachmentDir);
      const materials = [
        ZcMaterial(
          id: 'example',
          typeId: ZcTypeId.eduPart,
          name: '示例活动',
          qty: 2,
          dateIso: '2024-10-01',
          files: ['certificate.pdf'],
        ),
      ];
      const manual = ZcManual(weight: 86, volunteerHours: 12, deyuPingyi: 16);
      await store.saveMaterials(materials);
      await store.saveManual(2026, manual);

      final listed = await run(['materials', '--account', own, '--cached']);
      expect(listed.code, 0, reason: listed.out);
      final listedData = jsonDecode(listed.out)['data'];
      final item = listedData['items'].single;
      expect(item['name'], '示例活动');
      expect(item['attachmentCount'], 1);
      expect(listedData['groups'], [
        {
          'typeId': 'eduPart',
          'label': zcTypeSpecOf[ZcTypeId.eduPart]!.label,
          'count': 1,
          'materialIds': ['example'],
        },
      ]);
      expect(listed.out, isNot(contains('certificate.pdf')));
      expect(listed.out, isNot(contains(attachmentPath)));
      final attachments = await run([
        'materials',
        'attachments',
        'example',
        '--account',
        own,
        '--cached',
      ]);
      expect(attachments.code, 0, reason: attachments.out);
      final attachment = jsonDecode(
        attachments.out,
      )['data']['attachments'].single;
      expect(attachment['name'], 'certificate.pdf');
      expect(attachment['path'], attachmentPath);
      expect(attachment['exists'], isTrue);
      expect(attachment['bytes'], 4);
      final empty = await run(['materials', '--account', other]);
      expect(jsonDecode(empty.out)['data']['items'], isEmpty);

      final result = await run([
        'zongce',
        '--year-end',
        '2026',
        '--account',
        own,
        '--no-refresh',
      ]);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      final expected = zcCalculate(materials, manual: manual);
      expect(data['total'], expected.total);
      expect(data['weight']['value'], expected.weightUsed);
      expect(data['volunteer']['value'], expected.volunteerUsed);
      expect(data['materialCount'], 1);
      expect(data['contributingMaterialIds'], {
        'deyu': ['example'],
        'zhiyuContests': [],
      });
      final reopenedKernel = await AppKernel.open(dataDir: tmp.path);
      final reopenedStore = await reopenedKernel.zcStore(own);
      await reopenedStore.saveMaterials([
        materials.single.copyWith(files: const ['../outside.pdf']),
      ]);
      final blockedAttachment = await run([
        'materials',
        'attachments',
        'example',
        '--account',
        own,
      ]);
      expect(jsonDecode(blockedAttachment.out)['error']['code'], 'unavailable');
      expect(blockedAttachment.out, isNot(contains('outside.pdf')));
    },
  );

  Future<void> seedExampleGrade(String account) async {
    final box = await AppKernel.instance.accountBox(
      gradesCacheBoxName,
      account: account,
    );
    await box.put(
      'grades|fixture',
      jsonEncode({
        'grades': [
          {
            'courseCode': 'DEMO1',
            'courseName': '已出成绩课程',
            'score': '90',
            'credit': '3',
            'semester': '251',
          },
        ],
      }),
    );
  }

  test(
    'score estimate reads the GUI ledger and counts actual grades once',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      await seedExampleGrade(own);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = own;
      final store = await gui.read(geStoreProvider.future);
      await store.saveCourses(const [
        GeCourse(id: 'a', name: '已出成绩课程', dailyPercent: 0, finalScore: 60),
        GeCourse(
          id: 'b',
          name: '估计课程',
          dailyPercent: 0,
          finalScore: 80,
          credits: 2,
          memo: GeMemo(
            text: '示例备忘',
            images: [GeMemoImage(fileName: 'example.png')],
          ),
        ),
        GeCourse(id: 'c', name: '未填期末课程'),
      ]);

      final result = await run([
        'score-estimate',
        '--account',
        own,
        '--no-refresh',
      ]);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['weighted']['average'], 86);
      expect(data['weighted']['gradesCount'], 1);
      expect(data['weighted']['estimateCount'], 1);
      expect(data['weighted']['pendingCount'], 1);
      expect(data['courses'][0]['score']['source'], 'grades');
      expect(data['courses'][0]['score']['value'], 90);
      expect(data['courses'][1]['memo'], {'text': '示例备忘', 'imageCount': 1});
      expect(data['courses'][2]['score']['value'], isNull);
      expect(result.out, isNot(contains('example.png')));

      Future<dynamic> readCourse(String id) async {
        final detail = await run([
          'score-estimate', '--account', own, '--course-id', id, '--cached',
        ]);
        expect(detail.code, 0, reason: detail.out + detail.err);
        final data = jsonDecode(detail.out)['data'];
        expect(data['courses'].single['id'], id);
        return data['courseImpact'];
      }

      expect(await readCourse('b'), {
        'courseId': 'b', 'withCourseAverage': 86,
        'withoutCourseAverage': 90, 'delta': -4, 'exclusionReason': null,
      });
      expect(await readCourse('a'), {
        'courseId': 'a', 'withCourseAverage': 86,
        'withoutCourseAverage': null, 'delta': null, 'exclusionReason': 'actualGrade',
      });
      expect((await readCourse('c'))['exclusionReason'], 'noFinal');

      final empty = await run(['score-estimate', '--account', other]);
      expect(empty.code, 0, reason: empty.out);
      expect(jsonDecode(empty.out)['data']['courses'], isEmpty);
      expect(jsonDecode(empty.out)['data']['weighted']['average'], isNull);
    },
  );

  test('score estimate separates plan credits from entered and actual credits', () async {
    const own = '2202500001';
    const college = '示例学院';
    const major = '示例专业';
    await seedAccount(cardNumber: own);
    await seedExampleGrade(own);
    final kernel = AppKernel.instance;
    final student = StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: own),
    );
    await student.saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj><yxb>$college</yxb><zymc>$major</zymc></data>',
    ));
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(College('DEMO', college, 'DEMO'));
    await MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    ).saveMajor(Major(
      id: 'DEMO', name: major, code: 'DEMO', year: 2025, collegeName: college,
    ));
    await CurriculumLocalDataSource(
      await kernel.typedBox<Curriculum>(curriculumBoxName),
    ).saveCurriculum(
      year: 2025, collegeName: college, majorName: major,
      curriculum: const Curriculum(
        year: 2025, collegeName: college, majorName: major,
        courses: [Course(
          code: 'DEMO1', name: '已出成绩课程', credit: 4,
          creditHour: CreditHour(total: 32, lecture: 32, weekly: 2),
          mainCategory: '', subCategory: '', tertiaryCategory: null,
          requirement: CourseRequirement.compulsory,
          nature: CourseNature.theory, importance: CourseImportance.core,
          assessmentMethod: AssessmentMethod.exam, identification: '',
        )],
      ),
    );
    await (await kernel.geStore(own)).saveCourses(const [
      GeCourse(id: 'actual', courseCode: 'DEMO1', name: '已出成绩课程',
        credits: 2, dailyPercent: 0, finalScore: 60),
      GeCourse(id: 'unmatched', name: '未匹配课程'),
    ]);

    final overview = await run(['score-estimate', '--cached']);
    expect(overview.code, 0, reason: overview.out);
    final courses = jsonDecode(overview.out)['data']['courses'] as List;
    expect(courses[1], containsPair('planCredits', null));
    final detail = await run(['score-estimate', '--course-id', 'actual', '--cached']);
    expect(detail.code, 0, reason: detail.out);
    final course = (jsonDecode(detail.out)['data']['courses'] as List).single;
    expect(course, courses.first);
    expect(course['recordedCredits'], 2);
    expect(course['planCredits'], 4);
    expect(course['score']['credits'], 3);
    expect(course['score']['creditsSource'], 'grades');
    expect(course['score']['value'], 90);
    expect(course['score']['estimatedTotal'], 60);
    expect(course['score']['finalContribution'], 60);
  });

  test('score estimate opts into missing theory and practice tables together', () async {
    const account = '2202500001';
    const college = '示例学院';
    const major = '示例专业';
    const theoryCode = '1000000002';
    const practiceCode = '1000000003';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    final grades = await kernel.accountBox(gradesCacheBoxName, account: account);
    await grades.put('grades|fixture', jsonEncode({
      'grades': [{
        'courseCode': practiceCode, 'courseName': '已出成绩课程',
        'score': '90', 'credit': '3', 'semester': '251',
      }],
    }));
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj><yxb>$college</yxb><zymc>$major</zymc></data>',
    ));
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(College('DEMO', college, 'DEMO'));
    await MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    ).saveMajor(Major(
      id: 'DEMO', name: major, code: 'DEMO', year: 2025, collegeName: college,
    ));
    await (await kernel.geStore(account)).saveCourses(const [
      GeCourse(id: 'theory', courseCode: theoryCode, name: '示例理论课程',
        credits: 2, dailyPercent: 0, finalScore: 80),
    ]);
    await (await kernel.imsSessionStore()).write(account, '<REDACTED>');
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.queryParameters['tableId']) {
        case '2508':
          const headers = ['序号', '学年学期', '课程', '学分', '课程类别',
            '课程地位', '考核方式', '总学时', '讲授学时', '实验学时', '实践学时',
            '其它学时', '周学时', '标识'];
          const row = ['1', '2025-2026学年第一学期', '[$theoryCode]培养方案理论课程', '4',
            '2024专业教育课/学科基础课/必修课', '主干课程', '考试', '32', '32',
            '0', '0', '0', '2', ''];
          return '<table><tbody><tr>${headers.map((h) => '<th>$h</th>').join()}'
              '</tr><tr>${row.map((v) => '<td>$v</td>').join()}</tr></tbody></table>';
        case '2509':
          return '<table><tbody id="sdTable_tbody"><tr><td>1</td>'
              '<td name="hj">[$practiceCode]示例实践</td><td name="xf">3</td>'
              '</tr></tbody></table>';
        default:
          fail('unexpected IMS request: ${request.uri.path}');
      }
    });
    final noCas = _SspTestAdapter((_) => fail('unexpected CAS request'));
    const targetAccount = account;
    Future<AppKernel> openWithCurriculum({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.loginDio.httpClientAdapter = noCas;
      (await opened.imsDio(account: targetAccount)).httpClientAdapter = adapter;
      return opened;
    }
    Future<dynamic> report(List<String> flags) async {
      final result = await run(['score-estimate', ...flags], kernelOpener: openWithCurriculum);
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data'];
    }

    for (final flags in <List<String>>[[], ['--cached'], ['--no-refresh']]) {
      final offline = await report(flags);
      expect(offline['courses'].single['planCredits'], isNull);
      expect(offline['weighted']['gradesCount'], 1);
      if (flags.isNotEmpty) {
        final conflict = await run(['score-estimate', ...flags, '--refresh-curriculum'],
          kernelOpener: openWithCurriculum);
        expect(conflict.code, CliErrorCode.usage.exitCode, reason: conflict.out);
      }
    }
    expect(adapter.requests, 0);

    Future<dynamic> zongce(List<String> flags) async {
      final result = await run(['zongce', '--year-end', '2026', ...flags],
        kernelOpener: openWithCurriculum);
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data']['weight'];
    }
    expect(await zongce(['--cached']), {'value': 90, 'source': 'cache'});
    for (final offline in ['--cached', '--no-refresh']) {
      final conflict = await run(['zongce', offline, '--refresh-curriculum'],
        kernelOpener: openWithCurriculum);
      expect(conflict.code, CliErrorCode.usage.exitCode, reason: conflict.out);
    }
    expect(adapter.requests, 0);
    expect(await zongce(['--refresh-curriculum']), {'value': null, 'source': 'unavailable'});
    expect(adapter.requests, 1); // Only practice, never the theory or grades table.
    expect(await zongce(['--cached']), {'value': null, 'source': 'unavailable'});
    expect(adapter.requests, 1);

    final enriched = await report(['--refresh-curriculum']);
    expect(adapter.requests, 2);
    expect(noCas.requests, 0);
    expect(enriched['courses'].single['planCredits'], 4);
    expect(enriched['weighted']['gradesCount'], 0);
    expect(enriched['weighted']['average'], 80);
    expect(await report(['--cached']), enriched);
    expect(await report(['--refresh-curriculum']), enriched);
    expect(adapter.requests, 2);
    expect(noCas.requests, 0);
  });

  test('score estimate CLI exposes the GUI target-grade projection', () async {
    const own = '2202500001';
    await seedAccount(cardNumber: own);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = own;
    final store = await gui.read(geStoreProvider.future);
    await store.saveCourses(const [
      GeCourse(
        id: 'target-course',
        name: '目标课程',
        dailyPercent: 30,
        parts: [
          GePart(
            id: 'exam',
            name: '期中',
            mode: GePartMode.score,
            target: 100,
            score: 80,
            cap: 30,
          ),
        ],
      ),
    ]);

    final result = await run([
      'score-estimate',
      '--account',
      own,
      '--goal',
      '85',
      '--cached',
    ]);

    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['goal'], 85);
    final score = data['courses'][0]['score'];
    expect(score['dailyEarnedPoints'], 24);
    expect(score['dailyMaxPoints'], 30);
    expect(score['estimatedTotal'], isNull);
    expect(score['finalContribution'], isNull);
    expect(data['courses'][0]['goalProjection'], {
      'status': 'ok',
      'requiredFinal': closeTo(87.14285714285714, 1e-9),
      'dailyGap': 0,
      'maxTotal': 0,
    });
  });

  test('score estimate reports composition and the visible grade state', () async {
    await seedAccount(cardNumber: '2202500001');
    await (await AppKernel.instance.geStore('2202500001')).saveCourses(const [
      GeCourse(id: 'range', name: '未填期末', dailyPercent: 40, parts: [
        GePart(id: 'zero', name: '不计分', cap: 0),
        GePart(id: 'first', name: '分项甲', cap: 5, current: 1),
        GePart(id: 'second', name: '分项乙', cap: 15),
      ]),
      GeCourse(id: 'pending', name: '待设分项', dailyPercent: 100,
        finalScore: 80, parts: [GePart(id: 'zero', name: '不计分')]),
      GeCourse(id: 'final', name: '只计期末', dailyPercent: 0, finalScore: 60,
        parts: [GePart(id: 'ignored', name: '不计入', cap: 10)]),
    ]);

    final result = await run(['score-estimate', '--cached']);
    expect(result.code, 0, reason: result.out + result.err);
    final courses = jsonDecode(result.out)['data']['courses'] as List;
    final range = courses[0];
    final pending = courses[1];
    final finalOnly = courses[2];
    expect(range['composition'], [
      {'kind': 'part', 'partId': 'first', 'fraction': closeTo(0.1, 1e-9),
        'pending': false, 'label': '分项甲 5'},
      {'kind': 'part', 'partId': 'second', 'fraction': closeTo(0.3, 1e-9),
        'pending': false, 'label': '分项乙 15'},
      {'kind': 'finalScore', 'partId': null, 'fraction': 0.6,
        'pending': false, 'label': '期末 60%'},
    ]);
    expect(range['score']['estimatedTotalRange'], {'min': 10, 'max': 70});
    expect(range['score']['finalContributionRange'], {'min': 0, 'max': 60});
    expect(range['score']['pointsToPass'], isNull);
    expect(range['score']['displayValue'], 10);
    expect(range['parts'].map((part) => part['earnedRatio']), [0, 1, 0]);
    expect(pending['composition'], [
      {'kind': 'part', 'partId': null, 'fraction': 1, 'pending': true,
        'label': '平时 100% · 待配置分项'},
    ]);
    expect(pending['score']['estimatedTotalRange'], isNull);
    expect(pending['score']['finalContributionRange'], isNull);
    expect(pending['score']['pointsToPass'], 60);
    expect(finalOnly['composition'], [
      {'kind': 'finalScore', 'partId': null, 'fraction': 1,
        'pending': false, 'label': '期末 100%'},
    ]);
    expect(finalOnly['score']['pointsToPass'], 0);
  });

  test('score estimate exposes the scoring guide without an account', () async {
    final result = await run(['score-estimate', 'model', '--cached']);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    final sections = data['sections'] as List;
    expect(sections.map((row) => row['id']), [
      'weights', 'dailyParts', 'up', 'down', 'score', 'goal',
    ]);
    expect(sections.first['title'], '构成占比');
    expect(sections.first['description'], contains('平时 30% + 期末 70%'));
    expect(sections.last['description'], contains('负计数损失不回'));
  });

  test('score estimate lists GUI part presets without an account', () async {
    await seedAccount(cardNumber: '2202500001');
    final result = await run([
      'score-estimate', 'part', 'presets', '--cached', '--account', '2202500001',
    ]);
    expect(result.code, 0, reason: result.out);
    final payload = jsonDecode(result.out);
    expect(payload['meta'], containsPair('account', null));
    final rows = payload['data']['presets'] as List<dynamic>;
    expect(rows.map((row) => row['id']), [
      'homework', 'attendance', 'participation', 'midterm', 'lab-report', 'custom',
    ]);
    expect(rows.first, containsPair('source', 'chaoxing'));
    expect(rows[1], containsPair('current', 16));
  });

  test(
    'score estimate writes courses, parts and deadlines to the GUI ledger',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);

      Future<Map<String, dynamic>> command(List<String> args) async {
        final result = await run(['score-estimate', '--account', own, ...args]);
        expect(result.code, 0, reason: result.out);
        return jsonDecode(result.out)['data'] as Map<String, dynamic>;
      }

      final course = await command([
        'course',
        'add',
        '--name',
        '示例课程',
        '--code',
        'demo',
        '--daily-percent',
        '40',
        '--credits',
        '2.5',
        '--final-score',
        '85',
        '--note',
        '原备注',
      ]);
      final courseId = course['id'] as String;
      expect(course, containsPair('finalScore', 85));
      final updated = await command([
        'course',
        'update',
        '--clear-final-score',
        courseId,
        '--note=',
      ]);
      expect(updated, containsPair('note', ''));
      expect(updated, containsPair('finalScore', null));
      expect(updated, containsPair('recordedCredits', 2.5));

      final part = await command([
        'part',
        'add',
        courseId,
        '--preset',
        'attendance',
        '--target',
        '10',
      ]);
      final partId = part['id'] as String;
      expect(part, containsPair('name', '考勤'));
      expect(part, containsPair('current', 10));
      expect(part, containsPair('earnedPoints', 5));
      final updatedPart = await command([
        'part',
        'update',
        courseId,
        partId,
        '--current',
        '8',
        '--source',
        'manual',
      ]);
      expect(updatedPart, containsPair('earnedPoints', 4));
      expect(updatedPart, containsPair('source', 'manual'));
      Future<Map<String, dynamic>> bump(String id, String delta) =>
          command(['part', 'bump', courseId, id, '--delta=$delta']);
      expect(await bump(partId, '-20'), containsPair('current', 0));
      expect(await bump(partId, '20'), containsPair('current', 10));
      expect(await bump(partId, '-1'), containsPair('current', 9));
      final countedPart = await bump(partId, '-1');
      expect(countedPart, updatedPart);

      final participation = await command([
        'part', 'add', courseId, '--preset', 'participation', '--target', '1',
      ]);
      final participationId = participation['id'] as String;
      final extra = await bump(participationId, '2');
      expect(extra, containsPair('current', 2));
      expect(extra, containsPair('earnedPoints', 5));
      await command(['part', 'delete', courseId, participationId]);

      final homework = await command(['part', 'add', courseId, '--preset', 'homework']);
      final homeworkId = homework['id'] as String;
      expect(homework, containsPair('mode', 'score'));
      expect(homework, containsPair('source', 'chaoxing'));
      final noBump = await run([
        'score-estimate', '--account', own, 'part', 'bump', courseId, homeworkId,
        '--delta=-1',
      ]);
      expect(noBump.code, 6, reason: noBump.out);
      expect(jsonDecode(noBump.out)['error']['code'], 'unavailable');
      await command(['part', 'delete', courseId, homeworkId]);

      final deadline = await command([
        'deadline',
        'add',
        courseId,
        '--title',
        '示例作业',
        '--due-at',
        '2026-11-08T23:59:00',
        '--repeat',
        'weekly',
        '--remind',
        'false',
      ]);
      final deadlineId = deadline['id'] as String;
      expect(deadline, containsPair('repeat', 'weekly'));
      expect(deadline, containsPair('remind', false));
      final updatedDeadline = await command([
        'deadline',
        'update',
        courseId,
        deadlineId,
        '--kind',
        'exam',
      ]);
      expect(updatedDeadline, containsPair('kind', 'exam'));
      final done = await command(['deadline', 'done', courseId, deadlineId]);
      expect(done['doneAt'], DateTime(2026, 11, 4, 10).toIso8601String());
      Future<dynamic> readDeadlineAt(DateTime now) async {
        final report = await run(['score-estimate', '--account', own, '--cached'], now: now);
        expect(report.code, 0, reason: report.out);
        return jsonDecode(report.out)['data']['courses'].single['deadlines'].single;
      }

      final currentDeadline = await readDeadlineAt(DateTime(2026, 11, 4, 10));
      expect(currentDeadline['status'], 'done');
      expect(currentDeadline['doneThisPeriod'], true);
      final nextDeadline = await readDeadlineAt(DateTime(2026, 11, 14, 10));
      expect(nextDeadline['status'], 'soon');
      expect(nextDeadline['doneThisPeriod'], false);
      expect(nextDeadline['doneAt'], done['doneAt']);
      expect(nextDeadline['dueAt'], deadline['dueAt']);
      expect(nextDeadline['effectiveDueAt'], DateTime(2026, 11, 15, 23, 59).toIso8601String());
      final undone = await command([
        'deadline',
        'undone',
        courseId,
        deadlineId,
      ]);
      expect(undone, containsPair('doneAt', null));

      final report = await command(['--cached', '--query', 'demo']);
      final rows = report['courses'] as List<dynamic>;
      expect(
        rows.single,
        containsPair('parts', [
          {...updatedPart}..remove('courseId'),
        ]),
      );
      expect(
        rows.single,
        containsPair('deadlines', [
          {
            ...({...undone}..remove('courseId')),
            'effectiveDueAt': deadline['dueAt'],
            'doneThisPeriod': false,
            'status': 'upcoming',
          },
        ]),
      );
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = own;
      final guiStore = await gui.read(geStoreProvider.future);
      final guiCourse = (await guiStore.loadCourses()).single;
      expect(guiCourse.id, courseId);
      expect(guiCourse.parts.single.current, 8);
      expect(guiCourse.deadlines.single.kind.name, 'exam');

      final isolated = await run([
        'score-estimate',
        '--account',
        other,
        'course',
        'delete',
        courseId,
      ]);
      expect(isolated.code, 6);
      expect(jsonDecode(isolated.out)['error']['code'], 'unavailable');

      expect(
        await command(['part', 'delete', courseId, partId]),
        containsPair('deleted', true),
      );
      expect(
        await command(['deadline', 'delete', courseId, deadlineId]),
        containsPair('deleted', true),
      );
      final afterDelete =
          ((await command(['--cached']))['courses'] as List).single;
      expect(afterDelete, containsPair('parts', isEmpty));
      expect(afterDelete, containsPair('deadlines', isEmpty));
      expect(
        await command(['course', 'delete', courseId]),
        containsPair('deleted', true),
      );
      expect((await command(['--cached']))['courses'], isEmpty);
    },
  );

  test('score estimate previews the same deadline reminders as the GUI', () async {
    await seedAccount();
    Future<Map<String, dynamic>> command(List<String> args) async {
      final result = await run(['score-estimate', ...args]);
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data'] as Map<String, dynamic>;
    }

    final a = (await command(['course', 'add', '--name', '示例甲']))['id'] as String;
    final b = (await command(['course', 'add', '--name', '示例乙']))['id'] as String;
    final first = await command([
      'deadline', 'add', a, '--title', '实验报告', '--due-at', '2026-11-05T12:00:00',
    ]);
    final weekly = await command([
      'deadline', 'add', b, '--title', '例行作业', '--due-at', '2026-11-04T09:00:00',
      '--repeat', 'weekly',
    ]);
    final done = await command([
      'deadline', 'add', b, '--title', '已完成', '--due-at', '2026-11-05T13:00:00',
    ]);
    await command(['deadline', 'done', b, done['id'] as String]);
    await command([
      'deadline', 'add', b, '--title', '无需提醒', '--due-at', '2026-11-05T14:00:00',
      '--remind', 'false',
    ]);

    final plan = await command(['deadline', 'reminders', '--cached']);
    expect(plan['scheduled'], false);
    final reminders = plan['reminders'] as List<dynamic>;
    expect(reminders, hasLength(10));
    expect(reminders.first, {
      'id': 920000, 'courseId': a, 'deadlineId': first['id'],
      'title': '作业明天截止', 'body': '示例甲 · 实验报告 · 11-05 12:00 截止',
      'when': '2026-11-04T12:00:00.000',
    });
    final scoped = await command(['deadline', 'reminders', '--course-id', b, '--cached']);
    expect(scoped['reminders'], reminders.skip(2).toList());
    final next = (scoped['reminders'] as List<dynamic>).first;
    expect(next['deadlineId'], weekly['id']);
    expect(next['when'], '2026-11-10T09:00:00.000');
  });

  test(
    'score estimate syncs Chaoxing cache through the CLI without network',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      var kernel = AppKernel.instance;
      await (await kernel.geStore(own)).saveCourses(const [
        GeCourse(
          id: 'count-course',
          name: '示例计数课程',
          parts: [
            GePart(id: 'homework', name: '作业', target: 5, current: 2, cap: 20),
          ],
        ),
        GeCourse(
          id: 'score-course',
          name: '示例直接分课程',
          parts: [
            GePart(
              id: 'homework',
              name: '作业',
              mode: GePartMode.score,
              target: 100,
              score: 70,
              cap: 30,
            ),
          ],
        ),
      ]);
      await (await kernel.geStore(other)).saveCourses(const [
        GeCourse(
          id: 'count-course',
          name: '示例计数课程',
          parts: [
            GePart(id: 'homework', name: '作业', target: 5, current: 2, cap: 20),
          ],
        ),
      ]);
      await (await kernel.chaoxingStore(own)).save(
        ChaoxingSnapshot(
          courses: const [
            ChaoxingCourse(
              courseId: 'cx1',
              classId: 'class1',
              cpi: 'cpi',
              name: '示例计数课程',
            ),
            ChaoxingCourse(
              courseId: 'cx2',
              classId: 'class2',
              cpi: 'cpi',
              name: '示例直接分课程',
            ),
          ],
          fetchedAt: DateTime(2026, 11, 4, 9),
          works: const [
            ChaoxingWork(
              workId: 'w1',
              title: '示例作业',
              courseId: 'cx1',
              courseName: '示例计数课程',
              status: ChaoxingWorkStatus.done,
              score: 92,
            ),
            ChaoxingWork(
              workId: 'w2',
              title: '示例作业',
              courseId: 'cx2',
              courseName: '示例直接分课程',
              status: ChaoxingWorkStatus.done,
              score: 88,
            ),
          ],
        ),
      );

      expect(
        kernel
            .scoreEstimateChaoxing(own)
            .syncCourse('score-course', expectedPartId: 'stale-part-id'),
        throwsStateError,
      );
      expect(
        (await kernel.loadScoreEstimateCourses(own)).last.parts.single.score,
        70,
      );

      var httpClients = 0;
      await HttpOverrides.runZoned(
        () async {
          Future<({int code, String out, String err})> sync(List<String> args) =>
              run(['score-estimate', '--account', own, 'sync-chaoxing', ...args]);
          const scope = ['--course-id', 'count-course'];
          final preview = await sync(['preview', ...scope, '--cached']);
          expect(preview.code, 0, reason: preview.out);
          final previewData = jsonDecode(preview.out)['data'];
          expect(previewData['applied'], false);
          final homework = previewData['homeworkSync'];
          expect(homework['state'], 'requiresConsent');
          expect(homework['courseId'], 'count-course');
          expect(homework['part']['id'], 'homework');
          expect(homework['part']['mode'], 'up');
          expect(homework['homework'], {
            'average': 92,
            'workCount': 1,
            'fetchedAt': DateTime(2026, 11, 4, 9).toIso8601String(),
          });
          final detail = await run(['score-estimate', '--account', own, ...scope, '--cached']);
          expect(detail.code, 0, reason: detail.out);
          expect(jsonDecode(detail.out)['data']['homeworkSync'], homework);

          final scorePreview = await sync(['preview', '--course-id', 'score-course']);
          expect(scorePreview.code, 0, reason: scorePreview.out);
          expect(jsonDecode(scorePreview.out)['data']['homeworkSync']['state'], 'wouldUpdate');
          final missingConfirmation = await sync([...scope, '--force']);
          expect(missingConfirmation.code, 2, reason: missingConfirmation.out);
          final stale = await sync([...scope, '--force', '--part-id', 'stale-part-id']);
          expect(stale.code, 6, reason: stale.out);
          expect(jsonDecode(stale.out)['error']['code'], 'unavailable');
          kernel = await AppKernel.open(dataDir: tmp.path);
          var ownCourses = await kernel.loadScoreEstimateCourses(own);
          expect(ownCourses.first.parts.single.mode, GePartMode.up);
          expect(ownCourses.last.parts.single.score, 70);

          final confirmed = await sync([...scope, '--force', '--part-id', 'homework']);
          expect(confirmed.code, 0, reason: confirmed.out);
          final confirmedData = jsonDecode(confirmed.out)['data'];
          expect(confirmedData['changes'].single['courseId'], 'count-course');
          expect(confirmedData['homeworkSync']['state'], 'updated');
          kernel = await AppKernel.open(dataDir: tmp.path);
          ownCourses = await kernel.loadScoreEstimateCourses(own);
          expect(ownCourses.first.parts.single.mode, GePartMode.score);
          expect(ownCourses.first.parts.single.score, 92);
          expect(ownCourses.first.parts.single.cap, 20);
          expect(ownCourses.last.parts.single.score, 70);
          await (await kernel.geStore(own)).saveCourses([
            ownCourses.first.copyWith(parts: const [
              GePart(id: 'homework', name: '作业', target: 5, current: 2, cap: 20),
            ]),
            ownCourses.last,
          ]);

          final synced = await run([
            'score-estimate',
            '--account',
            own,
            'sync-chaoxing',
          ]);
          expect(synced.code, 0, reason: synced.out);
          final data = jsonDecode(synced.out)['data'];
          expect(data['count'], 1);
          expect(data['skipped']['requiresConsent'], 1);
          expect(data['changes'].single['courseId'], 'score-course');
          kernel = await AppKernel.open(dataDir: tmp.path);
          ownCourses = await kernel.loadScoreEstimateCourses(own);
          expect(ownCourses.first.parts.single.mode, GePartMode.up);
          expect(ownCourses.last.parts.single.score, 88);

          final forced = await run([
            'score-estimate',
            '--account',
            own,
            'sync-chaoxing',
            '--force',
          ]);
          expect(forced.code, 0, reason: forced.out);
          final forcedData = jsonDecode(forced.out)['data'];
          expect(forcedData['count'], 1);
          expect(forcedData['changes'].single['courseId'], 'count-course');
          kernel = await AppKernel.open(dataDir: tmp.path);
          ownCourses = await kernel.loadScoreEstimateCourses(own);
          expect(ownCourses.first.parts.single.mode, GePartMode.score);
          expect(ownCourses.first.parts.single.score, 92);

          final repeated = await run([
            'score-estimate',
            '--account',
            own,
            'sync-chaoxing',
            '--force',
          ]);
          expect(repeated.code, 0, reason: repeated.out);
          final repeatedData = jsonDecode(repeated.out)['data'];
          expect(repeatedData['count'], 0);
          expect(repeatedData['skipped']['unchanged'], 2);

          final otherResult = await run([
            'score-estimate',
            '--account',
            other,
            'sync-chaoxing',
          ]);
          expect(otherResult.code, 0, reason: otherResult.out);
          final otherData = jsonDecode(otherResult.out)['data'];
          expect(otherData['count'], 0);
          expect(otherData['skipped']['noSnapshot'], 1);
          kernel = await AppKernel.open(dataDir: tmp.path);
          expect(
            (await kernel.loadScoreEstimateCourses(
              other,
            )).single.parts.single.mode,
            GePartMode.up,
          );
        },
        createHttpClient: (_) {
          httpClients++;
          throw StateError('学习通分数同步必须只读本地快照');
        },
      );
      expect(httpClients, 0);
    },
  );

  test(
    'score estimate imports only own cached schedule into the GUI ledger',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: other);
      await seedAccount(cardNumber: own);
      final kernel = AppKernel.instance;
      final schedule = await kernel.box(scheduleCacheBoxName);
      await schedule.put(
        'schedule|2026|0|$own',
        jsonEncode({
          'entries': [
            {'courseName': '课程', 'courseCode': 'HEADER'},
            {'courseName': '无课时占位'},
            {'courseName': '示例已有课', 'courseCode': 'OLD'},
            {
              'courseName': ' 示例新课 ',
              'courseCode': ' NEW ',
              'credits': 2.5,
              'teacherName': ' 教师甲 ',
            },
            {'courseName': '示例新课', 'courseCode': 'DUPLICATE', 'credits': 5},
            {
              'courseName': '示例无代码课',
              'classTimes': [
                {
                  'startWeek': 1,
                  'endWeek': 18,
                  'startPeriod': 1,
                  'endPeriod': 2,
                  'dayOfWeek': 'monday',
                  'classroom': '示例教室',
                },
              ],
            },
          ],
        }),
      );
      await kernel.addScoreEstimateCourse(
        account: own,
        name: '示例已有课',
        note: '保留手填备注',
      );

      Future<dynamic> command(List<String> args, {String account = own}) async {
        final result = await run([
          'score-estimate',
          '--account',
          account,
          ...args,
        ]);
        expect(result.code, 0, reason: result.out);
        return jsonDecode(result.out);
      }

      var httpClients = 0;
      await HttpOverrides.runZoned(
        () async {
          final preview = await command([
            'import-schedule',
            'preview',
            '--cached',
          ]);
          expect(preview['meta']['source'], 'cache');
          expect(preview['data'], containsPair('term', {'xn': 2026, 'xq': 0}));
          expect(preview['data'], containsPair('applied', false));
          expect(preview['data'], containsPair('skipped', 1));
          expect(preview['data']['courses'], [
            {
              'name': '示例新课',
              'courseCode': 'NEW',
              'credits': 2.5,
              'teacher': '教师甲',
              'note': '教师：教师甲 · 学分 2.5',
            },
            {
              'name': '示例无代码课',
              'courseCode': '',
              'credits': 1,
              'teacher': '',
              'note': '',
            },
          ]);
          expect(
            (await command(['--cached']))['data']['courses'],
            hasLength(1),
          );

          for (final args in [
            ['preview', '--cached'],
            ['apply', '--from-cache'],
          ]) {
            final miss = await run([
              'score-estimate',
              'import-schedule',
              ...args,
              '--account',
              other,
            ]);
            expect(
              miss.code,
              CliErrorCode.cacheMiss.exitCode,
              reason: miss.out,
            );
            expect(jsonDecode(miss.out)['error']['code'], 'cache_miss');
          }

          for (final flag in ['--cached', '--no-refresh']) {
            final denied = await run([
              'score-estimate',
              'import-schedule',
              'apply',
              flag,
            ]);
            expect(
              denied.code,
              CliErrorCode.usage.exitCode,
              reason: denied.out,
            );
          }
          final applied = (await command([
            'import-schedule',
            'apply',
            '--from-cache',
          ]))['data'];
          expect(applied, containsPair('applied', true));
          expect(applied, containsPair('count', 2));
          expect(applied['courses'].first, containsPair('dailyPercent', 30));
          final repeat = (await command([
            'import-schedule',
            'apply',
            '--from-cache',
          ]))['data'];
          expect(repeat, containsPair('count', 0));
          expect(repeat, containsPair('skipped', 3));
          expect(
            (await command(['--cached'], account: other))['data']['courses'],
            isEmpty,
          );
        },
        createHttpClient: (_) {
          httpClients++;
          throw StateError('离线课表导入不应创建 HTTP 客户端');
        },
      );
      expect(httpClients, 0);

      await AppKernel.open(dataDir: tmp.path);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = own;
      final saved = await (await gui.read(
        geStoreProvider.future,
      )).loadCourses();
      expect(saved.map((course) => course.name), ['示例已有课', '示例新课', '示例无代码课']);
      expect(saved.first.note, '保留手填备注');
      expect(saved[1].createdAt + 1, saved[2].createdAt);
    },
  );

  test(
    'score estimate schedule confirmation preserves newer ledger entries',
    () async {
      const account = '2202500001';
      await seedAccount();
      final kernel = AppKernel.instance;
      await (await kernel.box(scheduleCacheBoxName)).put(
        'schedule|2026|0|$account',
        jsonEncode({
          'entries': [
            {'courseName': '示例甲', 'courseCode': 'A', 'credits': 2},
            {'courseName': '示例乙', 'courseCode': 'B', 'credits': 3},
          ],
        }),
      );
      final now = DateTime(2026, 11, 4);
      final importer = kernel.scoreEstimateScheduleImport(account);
      final preview = (await importer.preview(now: now, cachedOnly: true))!;
      expect(preview.candidates.map((item) => item.name), ['示例甲', '示例乙']);
      final manual = await kernel.addScoreEstimateCourse(
        account: account,
        name: '示例甲',
        note: '确认前手动新增',
      );
      expect(
        kernel
            .scoreEstimateScheduleImport('2202500002')
            .apply(preview, now: now),
        throwsArgumentError,
      );
      final added = await importer.apply(preview, now: now);
      expect(added.single.name, '示例乙');
      final ledger = await kernel.loadScoreEstimateCourses(account);
      expect(ledger.map((course) => course.id), [manual.id, added.single.id]);
      expect(ledger.first.note, '确认前手动新增');
    },
  );

  test(
    'score estimate rejects invalid writes without changing the ledger',
    () async {
      await seedAccount();
      final result = await run([
        'score-estimate',
        'course',
        'add',
        '--name',
        '示例',
      ]);
      expect(result.code, 0, reason: result.out);
      final id = jsonDecode(result.out)['data']['id'] as String;
      for (final args in [
        ['--unknown'],
        ['course', 'add', '--note', '没有名称'],
        ['course', 'update', id],
        ['course', 'update', id, '--credits', 'NaN'],
        ['course', 'update', id, '--final-score=101'],
        ['course', 'update', id, '--final-score=80', '--clear-final-score'],
        ['course', 'delete', id, '--name', '不能修改'],
        ['part', 'add', id, '--name', '缺勤', '--target', '0'],
        ['part', 'add', id, '--name', '缺勤', '--mode', 'invalid'],
        ['part', 'add', id, '--preset', 'absent'],
        ['part', 'add', id, '--preset', 'custom'],
        ['part', 'bump', id, 'absent'],
        ['part', 'bump', id, 'absent', '--delta=0'],
        ['part', 'bump', id, 'absent', '--delta=-1', '--cached'],
        ['deadline', 'add', id, '--title', '作业', '--due-at', 'tomorrow'],
        [
          'deadline',
          'add',
          id,
          '--title',
          '作业',
          '--due-at',
          '2026-11-08T23:59',
          '--remind',
          'invalid',
        ],
        ['course', 'delete', id, '--cached'],
        ['course', 'delete', id, '--no-refresh'],
      ]) {
        final rejected = await run(['score-estimate', ...args]);
        expect(rejected.code, 2, reason: rejected.out);
        expect(jsonDecode(rejected.out)['error']['code'], 'usage');
      }
      for (final args in [
        ['course', 'delete', 'absent'],
        ['part', 'update', id, 'absent', '--current', '1'],
        ['part', 'bump', id, 'absent', '--delta=-1'],
        ['deadline', 'done', id, 'absent'],
      ]) {
        final missing = await run(['score-estimate', ...args]);
        expect(missing.code, 6, reason: missing.out);
        expect(jsonDecode(missing.out)['error']['code'], 'unavailable');
      }
      final ledger = await run(['score-estimate', '--cached']);
      expect(ledger.code, 0, reason: ledger.out);
      final rows = jsonDecode(ledger.out)['data']['courses'] as List<dynamic>;
      expect(rows.single, containsPair('id', id));
      expect(rows.single, containsPair('parts', isEmpty));
      expect(rows.single, containsPair('deadlines', isEmpty));
    },
  );

  test('zongce rules exposes linked GUI tips and tables without an account', () async {
    await HttpOverrides.runZoned(() async {
      final catalog = await run(['zongce', 'rules', '--cached']);
      expect(catalog.code, 0, reason: catalog.out + catalog.err);
      final envelope = jsonDecode(catalog.out);
      expect(envelope['meta'], containsPair('account', null));
      final data = envelope['data'];
      expect(data['sections']['z-2-3'], ['r44']);
      expect(data['rules'], contains(equals({'id': 'r44', 'title': '③ 外语能力 · 表10'})));
      final ids = (data['rules'] as List).map((rule) => rule['id']);
      for (final refs in (data['sections'] as Map).values) {
        expect(ids, containsAll(refs as List));
      }

      final section = await run(['zongce', 'rules', 'z-2-3', '--no-refresh']);
      final direct = await run(['zongce', 'rules', 'r44', '--cached']);
      expect(section.code, 0, reason: section.out + section.err);
      expect(direct.code, 0, reason: direct.out + direct.err);
      final fromSection = jsonDecode(section.out)['data'];
      final fromId = jsonDecode(direct.out)['data'];
      expect(fromSection['section'], 'z-2-3');
      expect(fromSection['rules'], fromId['rules']);
      final parts = fromId['rules'].single['parts'] as List;
      expect(parts.first, allOf(
        containsPair('kind', 'table'),
        containsPair('head', ['类别', '水平', '分值']),
        containsPair('rows', contains(equals(['雅思', '≥6.5 / 6≤x<6.5', '2 / 1']))),
      ));
      expect(parts[1], {
        'kind': 'row', 'label': '上限', 'value': '外语类加分上限 4 分；单项取最高',
      });

      final unknown = await run(['zongce', 'rules', 'nonexistent', '--cached']);
      expect(unknown.code, CliErrorCode.unavailable.exitCode, reason: unknown.out);
      final refresh = await run(['zongce', 'rules', '--refresh-tice']);
      expect(refresh.code, CliErrorCode.usage.exitCode, reason: refresh.out);
    }, createHttpClient: (_) => fail('zongce rules attempted network'));
  });

  test('zongce options exposes GUI years and weight presets offline', () async {
    await HttpOverrides.runZoned(() async {
      final result = await run(['zongce', 'options', '--cached']);
      expect(result.code, 0, reason: result.out + result.err);
      final envelope = jsonDecode(result.out);
      expect(envelope['meta']['account'], isNull);
      final data = envelope['data'];
      expect(data['defaultYearEnd'], 2026);
      final years = data['years'] as List;
      expect(years.map((year) => year['yearEnd']), [2022, 2023, 2024, 2025, 2026, 2027]);
      expect(years.last, {'yearEnd': 2027, 'label': '2026-2027 学年'});
      expect(data['weightPresets']['default'], {'d': 20, 'z': 35, 't': 15, 'm': 15, 'l': 15});
      expect(data['weightPresets']['even'], {'d': 20, 'z': 20, 't': 20, 'm': 20, 'l': 20});
      expect(data['ranks'].last, {'id': 'unknown', 'label': '不确定'});
      final bad = await run(['zongce', 'options', '--year-end', '2024']);
      expect(bad.code, CliErrorCode.usage.exitCode, reason: bad.out);
    }, createHttpClient: (_) => fail('zongce options attempted network'));
  });

  test(
    'zongce distinguishes cached weight from unavailable automatic sources',
    () async {
      const own = '2202500001';
      await seedAccount(cardNumber: own);
      await seedExampleGrade(own);
      final cached = await run(['zongce', '--year-end', '2026', '--cached']);
      expect(cached.code, 0, reason: cached.out);
      final data = jsonDecode(cached.out)['data'];
      expect(data['weight'], {'value': 90, 'source': 'cache'});
      expect(data['volunteer'], {'value': null, 'source': 'unavailable'});
      final missing = await run(['zongce', '--year-end', '2025', '--cached']);
      expect(missing.code, 0, reason: missing.out);
      expect(jsonDecode(missing.out)['data']['weight'], {
        'value': null,
        'source': 'unavailable',
      });
    },
  );

  test(
    'materials delete removes only the selected account record and attachments',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final attachmentDir =
          '${tmp.path}${Platform.pathSeparator}delete-attachments';
      await Directory(attachmentDir).create(recursive: true);
      final attachmentPath = '$attachmentDir${Platform.pathSeparator}proof.pdf';
      await File(attachmentPath).writeAsBytes([1, 2, 3]);
      final ownStore = await AppKernel.instance.zcStore(
        own,
        filesDir: attachmentDir,
      );
      const material = ZcMaterial(
        id: 'delete-me',
        typeId: ZcTypeId.eduPart,
        name: '示例材料',
        files: ['proof.pdf'],
      );
      await ownStore.saveMaterials(const [material]);
      final otherStore = await AppKernel.instance.zcStore(other);
      await otherStore.saveMaterials(const [material]);

      final deleted = await run([
        'materials',
        'delete',
        material.id,
        '--account',
        own,
      ]);
      expect(deleted.code, 0, reason: deleted.out);
      expect(jsonDecode(deleted.out)['data'], {
        'deleted': true,
        'materialId': material.id,
        'attachmentCount': 1,
      });
      expect(await File(attachmentPath).exists(), isFalse);
      final reopenedOwn = await AppKernel.instance.zcStore(
        own,
        filesDir: attachmentDir,
      );
      final reopenedOther = await AppKernel.instance.zcStore(other);
      expect(await reopenedOwn.loadMaterials(), isEmpty);
      expect((await reopenedOther.loadMaterials()).single.id, material.id);

      final cachedWrite = await run([
        'materials',
        'delete',
        material.id,
        '--account',
        other,
        '--cached',
      ]);
      expect(cachedWrite.code, CliErrorCode.usage.exitCode);
      expect((await reopenedOther.loadMaterials()).single.id, material.id);
      final missing = await run([
        'materials',
        'delete',
        'missing',
        '--account',
        own,
      ]);
      expect(jsonDecode(missing.out)['error']['code'], 'unavailable');
    },
  );

  test(
    'materials types returns the shared scoring catalog without opening an account',
    () async {
      final result = await run(['materials', 'types']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      final items = data['items'] as List<dynamic>;
      expect(items, hasLength(zcTypeSpecs.length));
      final contest = items.firstWhere((item) => item['id'] == 'contest');
      expect(contest['label'], zcTypeSpecOf[ZcTypeId.contest]!.label);
      expect(contest['levels'], zcTypeSpecOf[ZcTypeId.contest]!.levels);
      expect(contest['needCategory'], isTrue);
      expect(contest['dateRequired'], isFalse);
      expect(contest['showsOrganization'], isFalse);
      expect(jsonDecode(result.out)['meta']['source'], 'catalog');
    },
  );

  test(
    'materials activities returns the shared wizard catalog without an account',
    () async {
      final result = await run([
        'materials',
        'activities',
        'contest',
        '--cached',
      ]);
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out);
      expect(envelope['meta']['source'], 'catalog');
      final data = envelope['data'];
      expect(data['typeId'], 'contest');
      final items = data['items'] as List;
      final expected = zcActivityItems(zcTypeSpecOf[ZcTypeId.contest]!);
      expect(
        items.map((item) => item['title']),
        expected.map((item) => item.title),
      );
      expect(items.first['group'], expected.first.group);
      expect(items.first['draft'], {
        'typeId': 'contest',
        'name': expected.first.namePrefill,
        'cat': expected.first.cat,
      });
      expect(items.last, containsPair('other', true));
      expect(items.last['draft'], {'typeId': 'contest'});

      final alias = await run(['materials', 'activities', 'contest', '大数据挑战赛']);
      expect(alias.code, 0, reason: alias.out);
      final hit = (jsonDecode(alias.out)['data']['items'] as List).single;
      expect(hit['title'], '中国高校计算机大赛');
      expect(hit['draft']['cat'], isNotNull);

      final honor = await run(['materials', 'activities', 'honorP']);
      expect(honor.code, 0, reason: honor.out);
      final honors = jsonDecode(honor.out)['data']['items'] as List;
      final graded = honors.firstWhere(
        (item) => item['draft']['level'] != null,
      );
      expect(graded['draft']['name'], graded['title']);
      expect(graded['draft']['level'], isA<int>());

      final empty = await run(['materials', 'activities', 'contest', '不存在的比赛']);
      expect(empty.code, 0, reason: empty.out);
      expect(jsonDecode(empty.out)['data']['items'], isEmpty);
    },
  );

  test('materials activities rejects invalid type and arity', () async {
    for (final args in [
      ['unknown'],
      <String>[],
      ['contest', 'one', 'two'],
    ]) {
      final result = await run(['materials', 'activities', ...args]);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    }
  });

  test(
    'materials add and edit share the ledger, rules and account isolation',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final ledger = await AppKernel.instance.zcStore(own);
      await ledger.saveMaterials(const [
        ZcMaterial(
          id: 'legacy',
          typeId: ZcTypeId.contest,
          cat: 'c3',
          name: '示例竞赛',
          note: '共 3 人',
          files: ['legacy.pdf'],
        ),
      ]);
      final added = await run([
        'materials',
        'add',
        '--account',
        own,
        '--record-json',
        jsonEncode({
          'typeId': 'contest',
          'name': '全国大学生数学建模竞赛',
          'level': 1,
          'opt': 2,
        }),
      ]);
      expect(added.code, 0, reason: added.out);
      final material = jsonDecode(added.out)['data']['material'];
      expect(material['cat'], 'c2');
      expect(material['isTeam'], isFalse);
      expect(material['dateIso'], isEmpty);
      expect(material['id'], isNotEmpty);

      final edited = await run([
        'materials',
        'edit',
        'legacy',
        '--account',
        own,
        '--record-json',
        jsonEncode({'dateIso': '2026-10-13', 'note': '共 4 人'}),
      ]);
      expect(edited.code, 0, reason: edited.out);
      final editedLedger = await AppKernel.instance.zcStore(own);
      final current = (await editedLedger.loadMaterials()).singleWhere(
        (m) => m.id == 'legacy',
      );
      expect(current.dateIso, '2026-10-13');
      expect(current.name, '示例竞赛');
      expect(current.isTeam, isNull);
      expect(current.files, ['legacy.pdf']);

      for (final invalid in [
        {'dateIso': '2026-02-30'},
        {'opt': 99},
        {'typeId': 'unknown'},
        {'id': 'fake'},
        {
          'files': ['fake.pdf'],
        },
        {'isTeam': true, 'teamSize': 1},
      ]) {
        final result = await run([
          'materials',
          'edit',
          'legacy',
          '--account',
          own,
          '--record-json',
          jsonEncode(invalid),
        ]);
        expect(
          jsonDecode(result.out)['error']['code'],
          'usage',
          reason: result.out,
        );
      }
      final checkedLedger = await AppKernel.instance.zcStore(own);
      expect(
        (await checkedLedger.loadMaterials()).first.toJson(),
        current.toJson(),
      );
      final wrongAccount = await run([
        'materials',
        'edit',
        'legacy',
        '--account',
        other,
        '--record-json',
        '{"note":"不可见"}',
      ]);
      expect(jsonDecode(wrongAccount.out)['error']['code'], 'unavailable');
      expect(
        await (await AppKernel.instance.zcStore(other)).loadMaterials(),
        isEmpty,
      );
    },
  );

  test(
    'materials attachments persist across frontends and roll back partial imports',
    () async {
      const own = '2202500001';
      await seedAccount(cardNumber: own);
      final ledger = await AppKernel.instance.zcStore(own);
      await ledger.saveMaterials(const [
        ZcMaterial(
          id: 'target',
          typeId: ZcTypeId.eduPart,
          name: '示例活动',
          qty: 2,
        ),
      ]);
      final proof = File([tmp.path, 'source.pdf'].join(Platform.pathSeparator));
      await proof.writeAsBytes([1, 2, 3]);
      final sharedPath = ledger.filesDir;
      final attached = await run([
        'materials',
        'attach',
        'target',
        proof.path,
        '--account',
        own,
      ]);
      expect(attached.code, 0, reason: attached.out);
      final preferredGuiPath = [
        tmp.path,
        'legacy-gui-files',
      ].join(Platform.pathSeparator);
      final guiLedger = await AppKernel.instance.zcStore(
        own,
        filesDir: preferredGuiPath,
      );
      expect(guiLedger.filesDir, sharedPath);
      final saved = (await guiLedger.loadMaterials()).single;
      final attachment = File(guiLedger.fileAbsPath(saved.files.single));
      expect(await attachment.readAsBytes(), [1, 2, 3]);
      final missing = [tmp.path, 'missing.pdf'].join(Platform.pathSeparator);
      final failed = await run([
        'materials',
        'attach',
        'target',
        proof.path,
        missing,
        '--account',
        own,
      ]);
      expect(jsonDecode(failed.out)['error']['code'], 'unavailable');
      final rolledBackLedger = await AppKernel.instance.zcStore(own);
      expect(
        (await rolledBackLedger.loadMaterials()).single.files,
        saved.files,
      );
      expect(
        await Directory(
          sharedPath,
        ).list().map((entity) => entity.path).toList(),
        [attachment.path],
      );

      for (final args in [
        ['add', '--record-json', '{"typeId":"dorm"}'],
        ['edit', 'target', '--record-json', '{"note":"不可写"}'],
        ['attach', 'target', proof.path],
        ['detach', 'target', '0'],
        ['delete', 'target'],
      ]) {
        final result = await run([
          'materials',
          ...args,
          '--account',
          own,
          '--no-refresh',
        ]);
        expect(jsonDecode(result.out)['error']['code'], 'usage');
      }
      final badIndex = await run([
        'materials',
        'detach',
        'target',
        '9',
        '--account',
        own,
      ]);
      expect(jsonDecode(badIndex.out)['error']['code'], 'usage');
      final detached = await run([
        'materials',
        'detach',
        'target',
        '0',
        '--account',
        own,
      ]);
      expect(detached.code, 0, reason: detached.out);
      final detachedLedger = await AppKernel.instance.zcStore(own);
      expect((await detachedLedger.loadMaterials()).single.files, isEmpty);
      expect(await attachment.exists(), isFalse);
      expect(await proof.exists(), isTrue);
    },
  );

  test(
    'zongce keeps explicit volunteer refresh out of strict cached mode',
    () async {
      final result = await run(['zongce', '--cached', '--refresh-volunteer']);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    },
  );

  test('zongce refreshes the matching fitness year without saving it', () async {
    const account = '2202500001';
    const studentId = '2500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(
      const StudentInfoXmlParser().parse(
        '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2025</rxnj></data>',
      ),
    );
    kernel.ticeDio.httpClientAdapter = _SspTestAdapter((request) {
      expect(request.data['stuNum'], studentId);
      expect(request.data['StartTestDate'], '2025-11-01');
      return jsonEncode({
        'result': 1,
        'data': {
          'stuInfo': {'stuNum': studentId},
          'stuResult': [
            {'year': 2025, 'totalResult': {'totalScore': 85}},
            {'year': 2026, 'totalResult': {'totalScore': 95}},
          ],
        },
      });
    });
    const args = ['zongce', '--year-end', '2026'];
    final live = await run([...args, '--refresh-tice']);
    expect(live.code, 0, reason: live.out);
    final liveData = jsonDecode(live.out)['data'];
    expect(liveData['tice'], {'value': 85, 'source': 'live'});
    expect(liveData['scores']['tiyu']['score'], 85);
    expect(liveData['manual']['tScore'], 60);

    final offline = await run([...args, '--cached']);
    final offlineData = jsonDecode(offline.out)['data'];
    expect(offlineData['manual']['tScore'], 60);
    expect(offlineData['scores']['tiyu']['score'], 60);
    final conflict = await run([...args, '--cached', '--refresh-tice']);
    expect(conflict.code, CliErrorCode.usage.exitCode, reason: conflict.out);
  });

  test(
    'zongce tice save shares the manual ledger and protects exemptions',
    () async {
      const account = '2202500001';
      const other = '2202500002';
      const studentId = '2500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      Future<ZcStore> openLedger(String owner) async =>
          (await opener()()).zcStore(owner);
      final ledger = await kernel.zcStore(account);
      final otherLedger = await kernel.zcStore(other);
      await ledger.saveManual(2026, const ZcManual(tScore: 71, kouQk: 2));
      await ledger.saveManual(2025, const ZcManual(tScore: 72));
      await otherLedger.saveManual(2026, const ZcManual(tScore: 73));
      await StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      ).saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2025</rxnj></data>',
        ),
      );

      var returnedYear = 2025;
      var exemptDuringRequest = false;
      var failRequest = false;
      final adapter = _SspTestAdapter((request) async {
        expect(request.data['stuNum'], studentId);
        expect(request.data['StartTestDate'], '2025-11-01');
        if (failRequest) return '<invalid response>';
        if (exemptDuringRequest) {
          await (await openLedger(account)).patchManual(2026, {'tMian': true});
        } else {
          await (await openLedger(account)).patchManual(2026, {'kouHd': 3});
        }
        return jsonEncode({
          'result': 1,
          'data': {
            'stuInfo': {'stuNum': studentId},
            'stuResult': [
              {'year': returnedYear, 'totalResult': {'totalScore': 85}},
            ],
          },
        });
      });
      const args = ['zongce', 'tice', 'save', '--account', account];
      Future<({int code, String out, String err})> invoke(List<String> flags) => run(
        [...args, ...flags],
        kernelOpener: ({dataDir, account}) async {
          final current = await opener()(dataDir: dataDir, account: account);
          current.ticeDio.httpClientAdapter = adapter;
          return current;
        },
      );
      for (final invalid in [
        ['--year-end', '2026', '--cached'],
        ['--year-end', '2026', '--no-refresh'],
        ['--year-end', '2026', '--refresh-tice'],
        ['--year-end', 'not-a-year'],
      ]) {
        final rejected = await invoke(invalid);
        expect(rejected.code, CliErrorCode.usage.exitCode, reason: rejected.out);
      }
      expect(adapter.requests, 0);

      const save = ['--year-end', '2026'];
      final applied = await invoke(save);
      expect(applied.code, 0, reason: applied.out);
      expect(jsonDecode(applied.out)['data'], {
        'yearEnd': 2026, 'status': 'saved', 'score': 85,
      });
      final reopened = await openLedger(account);
      final persisted = await reopened.loadManual(2026);
      expect(persisted.tScore, 85);
      expect(persisted.kouQk, 2);
      expect(persisted.kouHd, 3);
      expect((await reopened.loadManual(2025)).tScore, 72);
      expect((await (await openLedger(other)).loadManual(2026)).tScore, 73);
      final offline = await run(['zongce', '--year-end', '2026', '--cached']);
      expect(offline.code, 0, reason: offline.out);
      expect(jsonDecode(offline.out)['data']['tice'], {'value': 85, 'source': 'local'});

      await (await openLedger(account)).patchManual(2026, {'tScore': 74});
      returnedYear = 2026;
      final missing = await invoke(save);
      expect(missing.code, CliErrorCode.unavailable.exitCode, reason: missing.out);
      expect((await (await openLedger(account)).loadManual(2026)).tScore, 74);

      returnedYear = 2025;
      failRequest = true;
      final failed = await invoke(save);
      expect(failed.code, CliErrorCode.network.exitCode, reason: failed.out);
      expect(failed.out, isNot(contains('<invalid response>')));
      expect((await (await openLedger(account)).loadManual(2026)).tScore, 74);

      failRequest = false;
      exemptDuringRequest = true;
      final exempt = await invoke(save);
      expect(exempt.code, 0, reason: exempt.out);
      expect(jsonDecode(exempt.out)['data'], {
        'yearEnd': 2026, 'status': 'exempt', 'score': null,
      });
      final requests = adapter.requests;
      final alreadyExempt = await invoke(save);
      expect(alreadyExempt.code, 0, reason: alreadyExempt.out);
      expect(jsonDecode(alreadyExempt.out)['data']['status'], 'exempt');
      expect(adapter.requests, requests);
      expect((await (await openLedger(account)).loadManual(2026)).tScore, 74);
    },
  );

  test(
    'zongce manual set updates only supplied fields in the GUI ledger',
    () async {
      const own = '2202500001';
      const weights = {'d': 25, 'z': 30, 't': 15, 'm': 15, 'l': 15};
      await seedAccount(cardNumber: own);
      final ledger = await AppKernel.instance.zcStore(own);
      await ledger.saveManual(2026, const ZcManual(kouQk: 2, weight: 88));
      await ledger.saveManual(2025, const ZcManual(deyuPingyi: 7));
      final result = await HttpOverrides.runZoned(
        () => run([
          'zongce',
          'manual',
          'set',
          '--account',
          own,
          '--year-end',
          '2026',
          '--values',
          jsonEncode({'deyuPingyi': 15.5, 'weight': null, 'weights': weights}),
        ]),
        createHttpClient: (_) => fail('zongce attempted network'),
      );
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['updatedFields'], ['deyuPingyi', 'weight', 'weights']);
      expect(data['manual']['deyuPingyi'], 15.5);
      expect(data['manual']['weight'], isNull);
      expect(data['manual']['weights'], weights);
      expect(data['manual']['kouQk'], 2);
      final read = await run([
        'zongce',
        '--account',
        own,
        '--year-end',
        '2026',
        '--cached',
      ]);
      expect(read.code, 0, reason: read.out);
      expect(jsonDecode(read.out)['data']['manual'], data['manual']);
      final previous = await run([
        'zongce',
        '--account',
        own,
        '--year-end',
        '2025',
        '--cached',
      ]);
      expect(previous.code, 0, reason: previous.out);
      expect(jsonDecode(previous.out)['data']['manual']['deyuPingyi'], 7);
    },
  );

  test('zongce manual set rejects unknown fields and cached writes', () async {
    const own = '2202500001';
    await seedAccount(cardNumber: own);
    final invalid = await run([
      'zongce',
      'manual',
      'set',
      '--account',
      own,
      '--year-end',
      '2026',
      '--values',
      jsonEncode({'unknown': true}),
    ]);
    expect(invalid.code, CliErrorCode.usage.exitCode, reason: invalid.out);
    for (final values in [
      {'deyuPingyi': 20.1},
      {'kouQk': 1.5},
      {'vetoD': 'true'},
      {
        'deyuPingyi': 12,
        'weights': {'d': 20, 'z': 35, 't': 15, 'm': 15, 'l': 14},
      },
    ]) {
      final rejected = await run([
        'zongce',
        'manual',
        'set',
        '--account',
        own,
        '--year-end',
        '2026',
        '--values',
        jsonEncode(values),
      ]);
      expect(rejected.code, CliErrorCode.usage.exitCode, reason: rejected.out);
      expect(jsonDecode(rejected.out)['error']['code'], 'usage');
    }
    final out = StringBuffer();
    final code = await runCli(
      [
        'zongce',
        'manual',
        'set',
        '--account',
        own,
        '--year-end',
        '2026',
        '--cached',
        '--values',
        jsonEncode({'deyuPingyi': 15}),
      ],
      out: out,
      err: StringBuffer(),
      openKernel: ({dataDir, account}) =>
          fail('cached write opened the kernel'),
    );
    expect(code, CliErrorCode.usage.exitCode, reason: out.toString());
    final read = await run([
      'zongce',
      '--account',
      own,
      '--year-end',
      '2026',
      '--cached',
    ]);
    expect(read.code, 0, reason: read.out);
    expect(jsonDecode(read.out)['data']['manual']['deyuPingyi'], 0);
  });

  test(
    'chaoxing consumes GUI snapshots, reports staleness and omits cpi',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = own;
      final store = await gui.read(chaoxingStoreProvider.future);
      await store.save(
        ChaoxingSnapshot(
          courses: const [
            ChaoxingCourse(
              courseId: 'sample-course',
              classId: 'sample-class',
              cpi: 'synthetic-cpi',
              name: '示例课程',
            ),
          ],
          fetchedAt: DateTime(2026, 10, 1),
          pendingCourseKeys: const ['sample-course/sample-class'],
        ),
      );
      final cached = await run(['chaoxing', '--account', own]);
      expect(cached.code, 0, reason: cached.out);
      final envelope = jsonDecode(cached.out);
      expect(envelope['meta']['source'], 'cache');
      expect(envelope['meta']['fetchedAt'], startsWith('2026-10-01'));
      expect(envelope['data']['courses'].single['name'], '示例课程');
      expect(envelope['data']['pendingCourseKeys'], [
        'sample-course/sample-class',
      ]);
      expect(cached.out, isNot(contains('synthetic-cpi')));
      final missing = await run(['chaoxing', '--account', other, '--cached']);
      expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
    },
  );

  test('chaoxing today exposes the offline workspace instead of a raw snapshot', () async {
    const own = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: own);
    await seedAccount(cardNumber: other);
    final now = DateTime(2026, 11, 4, 12);
    final store = await AppKernel.instance.chaoxingStore(own);
    ChaoxingWork work(String id, ChaoxingWorkStatus status, int dueIn) =>
        ChaoxingWork(workId: id, title: id, courseId: 'sample', courseName: '示例课', status: status,
          dueAt: now.add(Duration(days: dueIn)));
    await store.save(ChaoxingSnapshot(
      fetchedAt: now.subtract(const Duration(hours: 1)),
      noticesAvailable: false,
      pendingCourseKeys: const ['sample/class'],
      failedSignCourseKeys: const ['sample/class'],
      works: [
        work('later', ChaoxingWorkStatus.todo, 5),
        work('soon', ChaoxingWorkStatus.todo, 1),
        work('middle', ChaoxingWorkStatus.todo, 2),
        work('third', ChaoxingWorkStatus.todo, 3),
        work('finished', ChaoxingWorkStatus.done, -1),
        work('review', ChaoxingWorkStatus.pendingReview, -2),
      ],
      signs: [
        ChaoxingSign(activeId: 'active', courseId: 'sample', classId: 'class',
          startAt: now.subtract(const Duration(minutes: 5)), activityStatus: 1),
        ChaoxingSign(activeId: 'closed', courseId: 'sample', classId: 'class',
          startAt: now.subtract(const Duration(days: 1)), activityStatus: 2),
      ],
      notices: const [
        ChaoxingNotice(id: 'covered', title: '作业：《示例课》soon', content: '', sender: '', courseId: 'sample'),
        ChaoxingNotice(id: 'hint', title: '作业：《示例课》尚未扫描', content: '', sender: '', courseId: 'sample', read: true),
        ChaoxingNotice(id: 'regular', title: '普通通知', content: '', sender: ''),
      ],
    ));
    Future<({int code, String out, String err})> today(List<String> args) =>
        run(['chaoxing', 'today', ...args], now: now,
          kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
            await AppKernel.open(dataDir: tmp.path), _SignRefreshRepository(),
            onRepository: () => fail('today must not open the remote repository'),
          ));

    final result = await today(['--account', own, '--cached']);
    expect(result.code, 0, reason: result.out);
    final envelope = jsonDecode(result.out);
    final data = envelope['data'];
    expect(envelope['meta']['source'], 'cache');
    expect(envelope['meta']['fetchedAt'], now.subtract(const Duration(hours: 1)).toIso8601String());
    expect(data['asOf'], now.toIso8601String());
    expect(data['immediateCount'], 5);
    expect(data['openSignCount'], 1);
    expect(data['openSigns'].single['key'], 'sample/active');
    expect(data['todoCount'], 4);
    expect((data['openWorks'] as List).map((row) => row['key']),
      ['sample/soon', 'sample/middle', 'sample/third']);
    expect(data['finishedWorks'].single['key'], 'sample/finished');
    expect(data['noticeWorkHints'].single['id'], 'hint');
    expect((data['unreadNotices'] as List).map((row) => row['id']), ['covered', 'regular']);
    expect(data['noticesAvailable'], isFalse);
    expect(data['unreadNoticeCount'], isNull);
    expect(data['pendingCourseKeys'], ['sample/class']);
    expect(data['failedSignCourseKeys'], ['sample/class']);

    final defaultMode = await today(['--account', own]);
    expect(jsonDecode(defaultMode.out)['data'], data);
    final missing = await today(['--account', other, '--cached']);
    expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
    final invalid = await today(['--account', own, '--force']);
    expect(jsonDecode(invalid.out)['error']['code'], 'usage');
  });

  test('chaoxing lists apply GUI search and filters to the saved snapshot', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = account;
    final store = await gui.read(chaoxingStoreProvider.future);
    await store.save(ChaoxingSnapshot(
      fetchedAt: DateTime(2026, 10, 1),
      noticesAvailable: false,
      courses: const [
        ChaoxingCourse(courseId: 'sample', classId: 'current', cpi: 'private-cpi',
          name: '261学期 数据分析'),
        ChaoxingCourse(courseId: 'old', classId: 'archived', cpi: 'private-cpi',
          name: '252学期 数据分析基础'),
        ChaoxingCourse(courseId: 'other', classId: 'other-class', cpi: 'private-cpi',
          name: '261学期 英语'),
      ],
      works: const [
        ChaoxingWork(workId: 'draft', title: 'REPORT', courseId: 'sample',
          courseName: '数据分析', status: ChaoxingWorkStatus.todo),
        ChaoxingWork(workId: 'review', title: 'Report', courseId: 'sample',
          courseName: '数据分析', status: ChaoxingWorkStatus.pendingReview),
        ChaoxingWork(workId: 'other', title: 'Quiz', courseId: 'sample',
          courseName: '数据分析', status: ChaoxingWorkStatus.pendingReview),
      ],
      notices: const [
        ChaoxingNotice(id: 'new', title: '课程安排', content: '请带 REPORT', sender: '老师甲'),
        ChaoxingNotice(id: 'pinned', title: '课程安排', content: '请带报告',
          sender: '老师甲', read: true, top: true),
      ],
    ));

    final works = await run([
      'chaoxing', 'works', '--cached', '--filter', 'pending-review',
      '--query', 'report  数据分析',
    ]);
    expect(works.code, 0, reason: works.out);
    final workEnvelope = jsonDecode(works.out);
    expect(workEnvelope['meta']['source'], 'cache');
    expect(workEnvelope['data']['works'].single['key'], 'sample/review');

    final courses = await run([
      'chaoxing', 'courses', '--cached', '--term', '261学期', '--query', '数据 分析',
    ]);
    expect(courses.code, 0, reason: courses.out);
    final courseEnvelope = jsonDecode(courses.out);
    expect(courseEnvelope['meta']['source'], 'cache');
    expect(courseEnvelope['data']['totalCount'], 3);
    expect(courseEnvelope['data']['availableTerms'], ['261学期', '252学期']);
    expect(courseEnvelope['data']['courses'].single['key'], 'sample/current');
    expect(courseEnvelope['data']['courses'].single['works'], hasLength(3));
    expect(courses.out, isNot(contains('private-cpi')));
    final invalidCourseFilter = await run([
      'chaoxing', 'courses', '--filter', 'todo',
    ]);
    expect(invalidCourseFilter.code, CliErrorCode.usage.exitCode,
      reason: invalidCourseFilter.out);

    final notices = await run([
      'chaoxing', 'notices', '--filter', 'unread', '--query', '老师甲 report',
    ]);
    expect(notices.code, 0, reason: notices.out);
    final noticeEnvelope = jsonDecode(notices.out);
    expect(noticeEnvelope['data']['notices'].single['id'], 'new');
    expect(noticeEnvelope['data']['noticesAvailable'], isFalse);
    final pinned = await run(['chaoxing', 'notices', '--filter', 'pinned']);
    expect(jsonDecode(pinned.out)['data']['notices'].single['id'], 'pinned');
    final unreadAgain = await run(['chaoxing', 'notices', '--filter', 'unread']);
    expect(jsonDecode(unreadAgain.out)['data']['notices'].single['id'], 'new');

    final invalid = await run(['chaoxing', 'works', '--filter', 'pinned']);
    expect(invalid.code, CliErrorCode.usage.exitCode, reason: invalid.out);
  });

  test(
    'chaoxing detail validates scope and keeps cached mode offline',
    () async {
      const own = '2202500001';
      await seedAccount(cardNumber: own);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = own;
      final store = await gui.read(chaoxingStoreProvider.future);
      await store.save(
        const ChaoxingSnapshot(
          courses: [
            ChaoxingCourse(
              courseId: 'sample-course',
              classId: 'sample-class',
              cpi: '',
              name: '示例课程',
            ),
          ],
        ),
      );

      final unknown = await run([
        'chaoxing',
        'detail',
        'missing-course',
        '--section',
        'progress',
      ]);
      expect(jsonDecode(unknown.out)['error']['code'], 'cache_miss');

      final offline = await run([
        'chaoxing',
        '--cached',
        'detail',
        'sample-course/sample-class',
        '--section',
        'progress',
      ]);
      expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
      expect(jsonDecode(offline.out)['error']['message'], contains('--cached'));

      final invalidSection = await run([
        'chaoxing',
        'detail',
        'sample-course/sample-class',
        '--section',
        'secret',
      ]);
      expect(jsonDecode(invalidSection.out)['error']['code'], 'usage');
    },
  );

  test('chaoxing course study distinguishes unread cards from real zeroes', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    final store = await kernel.chaoxingStore(account);
    await store.save(const ChaoxingSnapshot(courses: [
      ChaoxingCourse(courseId: 'sample-course', classId: 'sample-class',
          cpi: 'sample-cpi', name: '示例课程'),
    ]));
    var failAll = false;
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      if (path.endsWith('/cas/jxufe/index')) {
        return File('test/fixtures/chaoxing_gateway_page.html').readAsStringSync();
      }
      if (path.endsWith('/cas/jxufe/login')) return '{"status":true}';
      if (request.uri.host == 'i.chaoxing.com') {
        return File('test/fixtures/chaoxing_space_base.html').readAsStringSync();
      }
      if (path.endsWith('/studentcourse')) return '<input id="enc" value="synthetic-enc"/>';
      if (path.endsWith('/study-data/index')) {
        return '<input id="pEnc" value="synthetic-penc"/>'
            '<input id="contextPath" value="/stat2"/>'
            '<div class="userInfo">学习记录 · 同学甲</div>';
      }
      if (path.startsWith('/stat2/study-data/')) {
        if (!failAll && path.endsWith('/job')) {
          return '{"status":true,"data":{"job":0,"publishJobNum":3}}';
        }
        return '{"status":false}';
      }
      throw StateError('Unexpected course-study request: $path');
    }, setCookie: (request) => request.uri.path.endsWith('/cas/jxufe/login')
        ? 'UID=synthetic-uid; Path=/; Domain=.chaoxing.com' : null);
    final dio = Dio(BaseOptions(followRedirects: false, validateStatus: (_) => true))
        ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final http = ChaoxingHttpClient(dio, minRequestInterval: Duration.zero);
    final repository = ChaoxingRepository(
      auth: ChaoxingAuthRemoteDataSource(http),
      mooc: ChaoxingMoocRemoteDataSource(http),
      notice: ChaoxingNoticeRemoteDataSource(http),
      sign: ChaoxingSignRemoteDataSource(http),
      fetchTicket: (_) async => const Right(
        'https://unified-auth.chaoxing.com/login_auth/cas/jxufe/index?ticket=ST-fake',
      ),
      store: store,
    );
    Future<({int code, String out, String err})> read([
      List<String> options = const [],
    ]) => run(
      ['chaoxing', 'detail', 'sample-course/sample-class', '--section', 'study', ...options],
      kernelOpener: ({dataDir, account}) async =>
          _ChaoxingKernel(kernel, repository, keepOpen: true),
    );

    final result = await read();
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'];
    expect(data['cards'].single['title'], '章节任务点');
    expect(data['cards'].single['metrics'].first['value'], '0');
    expect(data['unavailableCards'], [
      {'id': 'online-study', 'title': '在线学习'},
      {'id': 'course-points', 'title': '课程积分'},
      {'id': 'attendance', 'title': '签到'},
    ]);
    expect(result.out + result.err, isNot(contains('同学甲')));
    expect(result.out + result.err, isNot(contains('synthetic-penc')));
    expect(data, isNot(contains('headerText')));

    final unconfirmed = await read(['--show-sensitive']);
    expect(unconfirmed.code, CliErrorCode.usage.exitCode);
    expect(unconfirmed.out + unconfirmed.err, isNot(contains('同学甲')));

    final confirmed = await read(['--show-sensitive', '--force']);
    expect(confirmed.code, 0, reason: confirmed.err);
    expect(jsonDecode(confirmed.out)['data']['headerText'], '学习记录 · 同学甲');
    expect(confirmed.err, isNot(contains('同学甲')));
    expect(confirmed.out + confirmed.err, isNot(contains('synthetic-penc')));

    failAll = true;
    final failed = await read();
    expect(failed.code, CliErrorCode.unavailable.exitCode, reason: failed.out + failed.err);
    final failure = jsonDecode(failed.out);
    expect(failure['ok'], isFalse);
    expect(failure['error']['code'], 'unavailable');
    expect(failed.out + failed.err, isNot(contains('synthetic-penc')));
  });

  test('chaoxing progress distinguishes no chapters and only offers usable slide entries', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.chaoxingStore(account)).save(const ChaoxingSnapshot(
      courses: [ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: 'synthetic-cpi', name: '示例课程')],
    ));
    const target = 'course-a/class-a';
    Future<({int code, String out, String err})> query(
      List<String> args, ChaoxingCourseProgress progress,
    ) => run(
      ['chaoxing', ...args],
      kernelOpener: ({dataDir, account}) async =>
          _ChaoxingKernel(kernel, _SlideRepository(progress), keepOpen: true),
    );
    const detail = ['detail', target, '--section', 'progress'];
    final missing = await query(detail, const ChaoxingCourseProgress());
    expect(missing.code, 0, reason: missing.out + missing.err);
    final empty = jsonDecode(missing.out)['data'];
    expect(empty['hasData'], isFalse);
    expect(empty['chapters'], isEmpty);

    const chapters = [ChaoxingChapter(index: '1', name: '示例章节', totalPoints: 2,
      sections: [ChaoxingChapterSection(code: '1.1', name: '示例课件',
        pendingPoints: 2, knowledgeId: 'synthetic-section')],
    )];
    final result = await query(detail,
      const ChaoxingCourseProgress(chapters: chapters, enc: 'synthetic-enc'));
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'];
    expect(data['hasData'], isTrue);
    expect(data['percent'], 0);
    expect(data['pendingSectionCount'], 1);
    final chapter = data['chapters'].single;
    expect(chapter['complete'], isFalse);
    expect(chapter['display'], '1. 示例章节');
    expect(chapter['sections'].single['display'], '1.1 示例课件');
    final key = chapter['sections'].single['entryKey'];
    expect(key, isA<String>());
    expect(result.out + result.err, isNot(contains('synthetic-')));

    const noSignature = ChaoxingCourseProgress(chapters: chapters);
    final withoutSignature = await query(detail, noSignature);
    expect(withoutSignature.code, 0, reason: withoutSignature.out + withoutSignature.err);
    expect(jsonDecode(withoutSignature.out)['data']['chapters'].single['sections']
        .single['entryKey'], isNull);
    final slide = await query(['slides', target, key as String], noSignature);
    expect(slide.code, CliErrorCode.unavailable.exitCode, reason: slide.out + slide.err);
  });

  test('chaoxing slides inspects without exporting and only writes a requested page', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.chaoxingStore(account)).save(const ChaoxingSnapshot(
      courses: [ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: 'synthetic-cpi', name: '示例课程')],
    ));
    final pages = <int>[];
    Future<({int code, String out, String err})> query(List<String> args) => run(
      ['chaoxing', ...args],
      kernelOpener: ({dataDir, account}) async => _SlideKernel(
        await AppKernel.open(dataDir: tmp.path), pages,
      ),
    );
    final progress = await query(['detail', 'course-a/class-a', '--section', 'progress']);
    expect(progress.code, 0, reason: progress.out);
    final key = jsonDecode(progress.out)['data']['chapters'].single['sections'].single['entryKey'] as String;
    final output = File(p.join(tmp.path, 'page.png'));
    final args = ['slides', 'course-a/class-a', key];
    final info = await query(args);
    expect(info.code, 0, reason: info.out);
    expect(jsonDecode(info.out)['data'], {'title': '示例课件', 'pageCount': 2});
    expect(info.out + info.err, isNot(contains('synthetic-enc')));
    expect(pages, isEmpty);
    expect(await output.exists(), isFalse);
    expect((await query([...args, '--cached'])).code, CliErrorCode.cacheMiss.exitCode);
    expect((await query([...args, '--page', '2'])).code, CliErrorCode.usage.exitCode);

    final result = await query([...args, '--page', '2', '--output', output.path]);
    expect(result.code, 0, reason: result.out);
    final envelope = jsonDecode(result.out);
    expect(envelope['data']['page'], 2);
    expect(envelope['data']['pageCount'], 2);
    expect(envelope['data']['mimeType'], 'image/png');
    expect(envelope['meta']['scope'], 'teaching-material-page');
    expect(await output.readAsBytes(), [1, 2, 3]);

    final existing = await query([...args, '--page', '1', '--output', output.path]);
    expect(existing.code, CliErrorCode.usage.exitCode, reason: existing.out);
    expect(pages, [2]);
    expect(await output.readAsBytes(), [1, 2, 3]);

    final absent = File(p.join(tmp.path, 'outside.png'));
    final outOfRange = await query([...args, '--page', '3', '--output', absent.path]);
    expect(outOfRange.code, CliErrorCode.usage.exitCode, reason: outOfRange.out);
    expect(outOfRange.out, contains('课件只有 2 页'));
    expect(await absent.exists(), isFalse);
  });

  test('chaoxing clear-cache requires confirmation and only clears the selected account', () async {
    const target = '2202500001';
    const other = '2202500002';
    for (final account in [other, target]) {
      await seedAccount(cardNumber: account);
      await (await AppKernel.instance.chaoxingStore(account)).save(ChaoxingSnapshot(
        courses: [ChaoxingCourse(courseId: 'course-$account', classId: 'class-a', cpi: '', name: '示例课程')],
      ));
    }

    Future<({int code, String out, String err})> query(List<String> args) => run(
      ['chaoxing', ...args],
      kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
        await AppKernel.open(dataDir: tmp.path), _SignRefreshRepository(),
        onRepository: () => fail('local cache maintenance must not open the remote repository'),
      ),
    );
    const clear = ['clear-cache', '--account', target];
    expect((await query(clear)).code, CliErrorCode.usage.exitCode);
    expect((await query(['clear-cache', '--force'])).code, CliErrorCode.usage.exitCode);
    expect((await query([...clear, '--force=false'])).code, CliErrorCode.usage.exitCode);
    expect((await query([...clear, '--force', '--cached'])).code, CliErrorCode.usage.exitCode);
    expect((await query([...clear, '--force', '--all'])).code, CliErrorCode.usage.exitCode);
    expect((await query(['courses', '--account', target, '--cached'])).code, 0);

    final result = await query([...clear, '--force']);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {'account': target, 'cleared': true});
    expect((await query(['courses', '--account', target, '--cached'])).code,
        CliErrorCode.cacheMiss.exitCode);
    final preserved = await query(['courses', '--account', other, '--cached']);
    expect(preserved.code, 0, reason: preserved.out);
    expect(jsonDecode(preserved.out)['data']['courses'].single['courseId'], 'course-$other');
    expect((await query([...clear, '--force'])).code, 0, reason: 'clearing twice is safe');
  });

  test('chaoxing refresh-signs requires confirmation and reports unattempted courses', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.chaoxingStore(account)).save(const ChaoxingSnapshot(
      courses: [
        ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: 'synthetic-cpi', name: '示例课程'),
        ChaoxingCourse(courseId: 'course-b', classId: 'class-b', cpi: '', name: '示例往期课程'),
      ],
    ));
    final repository = _SignRefreshRepository();
    var opens = 0;
    Future<({int code, String out, String err})> query(List<String> args) => run(
      ['chaoxing', 'refresh-signs', ...args],
      kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
        await AppKernel.open(dataDir: tmp.path), repository, onRepository: () => opens++,
      ),
    );
    expect((await query([])).code, CliErrorCode.usage.exitCode);
    expect((await query(['--force', '--cached'])).code, CliErrorCode.cacheMiss.exitCode);
    expect((await query(['--force', '--filter', 'known'])).code, CliErrorCode.usage.exitCode);
    expect(opens, 0);

    final current = await query(['--force']);
    expect(current.code, 0, reason: current.out);
    final data = jsonDecode(current.out)['data'];
    expect(data['scope'], 'current-term');
    expect(data['status'], 'ok');
    expect(data['updatedCourseKeys'], ['course-a/class-a']);

    repository.throttled = true;
    final all = await query(['--force', '--all']);
    expect(all.code, 0, reason: all.out);
    final envelope = jsonDecode(all.out);
    expect(envelope['data']['scope'], 'all-terms');
    expect(envelope['data']['status'], 'throttled');
    expect(envelope['data']['failedCourseKeys'], ['course-a/class-a']);
    expect(envelope['data']['pendingCourseKeys'], ['course-b/class-b']);
    expect(envelope['meta']['source'], 'cache');
    expect(all.out, isNot(contains('synthetic-cpi')));
    expect(repository.requests, [(null, false), (null, true)]);
  });

  test('chaoxing signs searches and filters the snapshot without fetching statuses', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final now = DateTime(2026, 11, 4, 12);
    await (await AppKernel.instance.chaoxingStore(account)).save(ChaoxingSnapshot(
      fetchedAt: now,
      courses: const [
        ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: 'synthetic-cpi', name: '示例甲班'),
        ChaoxingCourse(courseId: 'course-a', classId: 'class-b', cpi: '', name: '示例乙班'),
      ],
      signs: [
        ChaoxingSign(activeId: 'known', courseId: 'course-a', classId: 'class-a',
          typeName: '手势签到', startAt: now, activityStatus: 2,
          status: ChaoxingSignStatus.signed, statusLoaded: true),
        ChaoxingSign(activeId: 'other', courseId: 'course-a', classId: 'class-b',
          typeName: '手势签到', startAt: now, activityStatus: 2,
          status: ChaoxingSignStatus.signed, statusLoaded: true),
        ChaoxingSign(activeId: 'active', courseId: 'course-a', classId: 'class-a',
          typeName: '普通签到', startAt: now.subtract(const Duration(minutes: 5)),
          activityStatus: 1, statusLoaded: true),
      ],
      failedSignCourseKeys: const ['course-a/class-b', 'course-a/class-a'],
    ));
    Future<dynamic> query(List<String> args) async {
      final result = await run(['chaoxing', 'signs', ...args], now: now,
        kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
          await AppKernel.open(dataDir: tmp.path), _SignRefreshRepository(),
          onRepository: () => fail('sign list must not open the remote repository'),
        ));
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out);
      expect(envelope['meta']['source'], 'cache');
      expect(result.out, isNot(contains('synthetic-cpi')));
      return envelope['data'];
    }

    final all = await query([]);
    expect((all['signs'] as List).first['key'], 'course-a/active');
    expect(all['totalCount'], 3);
    final active = await query(['--filter', 'ongoing']);
    expect(active['signs'].single['activeId'], 'active');
    expect(active['signs'].single['ongoing'], isTrue);

    final unknown = await query(['--filter', 'unknown', '--query', '状态未知', '--cached']);
    expect(unknown['signs'].single['activeId'], 'active');
    final scoped = await query(['course-a/class-a', '--filter', 'known', '--query', '示例甲班 手势']);
    expect(scoped['totalCount'], 2);
    expect(scoped['matchedCount'], 1);
    expect(scoped['signs'].single['activeId'], 'known');
    expect(scoped['failedSignCourseKeys'], ['course-a/class-a']);

    final invalid = await run(['chaoxing', 'signs', '--filter', 'unread']);
    expect(invalid.code, CliErrorCode.usage.exitCode, reason: invalid.out);
  });

  test('chaoxing course overview reads only the chosen course snapshot', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final store = await AppKernel.instance.chaoxingStore(account);
    await store.save(ChaoxingSnapshot(
      fetchedAt: DateTime(2026, 11, 4),
      courses: const [
        ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: 'private-cpi', name: '示例甲班'),
        ChaoxingCourse(courseId: 'course-a', classId: 'class-b', cpi: '', name: '示例乙班'),
      ],
      works: const [
        ChaoxingWork(workId: 'draft', title: '示例作业', courseId: 'course-a',
          courseName: '示例甲班', status: ChaoxingWorkStatus.todo),
        ChaoxingWork(workId: 'other', title: '别课作业', courseId: 'course-b',
          courseName: '示例别课', status: ChaoxingWorkStatus.todo),
      ],
      signs: const [
        ChaoxingSign(activeId: 'activity-a', courseId: 'course-a', classId: 'class-a'),
        ChaoxingSign(activeId: 'activity-b', courseId: 'course-a', classId: 'class-b'),
      ],
      notices: const [
        ChaoxingNotice(id: 'notice-a', title: '示例通知', content: '', sender: '', courseId: 'course-a'),
        ChaoxingNotice(id: 'notice-b', title: '别课通知', content: '', sender: '', courseId: 'course-b'),
      ],
      failedCourseKeys: const ['course-a/class-a'],
      failedSignCourseKeys: const ['course-a/class-a'],
      noticesAvailable: false,
    ));
    for (final flags in <List<String>>[[], ['--cached']]) {
      final result = await run([
        'chaoxing', 'detail', 'course-a/class-a', '--section', 'overview', ...flags,
      ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
        await AppKernel.open(dataDir: tmp.path), _SignRefreshRepository(),
        onRepository: () => fail('overview must not open the remote repository'),
      ));
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out);
      expect(envelope['meta'], containsPair('source', 'cache'));
      final data = envelope['data'];
      expect(data['course']['key'], 'course-a/class-a');
      expect(data['section'], 'overview');
      expect(data['workCount'], 1);
      expect(data['openWorkCount'], 1);
      expect(data['works'].single['key'], 'course-a/draft');
      expect(data['signs'].single['activeId'], 'activity-a');
      expect(data['signCount'], 1);
      expect(data['scanNote'], '本轮扫描失败，显示的是上次数据');
      expect(data['signCoverage'], '本轮没取到，显示上次记录');
      expect(data['noticesAvailable'], isFalse);
      expect(data['notices'].single['id'], 'notice-a');
      expect(result.out, isNot(contains('private-cpi')));
    }
  });

  test('chaoxing course detail refreshes only the chosen class signs and labels stale data', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = account;
    final store = await gui.read(chaoxingStoreProvider.future);
    await store.save(const ChaoxingSnapshot(
      courses: [
        ChaoxingCourse(courseId: 'course-a', classId: 'class-a', cpi: '', name: '示例甲班'),
        ChaoxingCourse(courseId: 'course-a', classId: 'class-b', cpi: '', name: '示例乙班'),
      ],
      signs: [
        ChaoxingSign(activeId: 'activity-a', courseId: 'course-a', classId: 'class-a'),
        ChaoxingSign(activeId: 'activity-b', courseId: 'course-a', classId: 'class-b'),
      ],
    ));
    final repository = _SignRefreshRepository();
    Future<({int code, String out, String err})> query(List<String> extra) => run([
      'chaoxing', 'detail', 'course-a/class-a', '--section', 'signs', ...extra,
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository,
    ));

    final offline = await query(['--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    expect(repository.requests, isEmpty);
    final live = await query([]);
    expect(live.code, 0, reason: live.out);
    expect(repository.requests, [('course-a/class-a', false)]);
    final liveEnvelope = jsonDecode(live.out);
    expect(liveEnvelope['meta']['source'], 'live');
    expect(liveEnvelope['data']['signs'].single['status'], 'signed');
    expect(liveEnvelope['data']['refreshStatus'], 'ok');
    expect(live.out, isNot(contains('activity-b')));

    repository.throttled = true;
    final stale = await query([]);
    final staleEnvelope = jsonDecode(stale.out);
    expect(staleEnvelope['meta']['source'], 'cache');
    expect(staleEnvelope['data']['refreshStatus'], 'throttled');
    expect(staleEnvelope['data']['signs'].single['activeId'], 'activity-a');

    repository.throttled = false;
    repository.failed = true;
    final failed = await query([]);
    expect(failed.code, 0, reason: failed.out);
    final failedEnvelope = jsonDecode(failed.out);
    expect(failedEnvelope['meta']['source'], 'cache');
    expect(failedEnvelope['data']['refreshStatus'], 'failed');
    expect(failedEnvelope['data']['signs'].single['activeId'], 'activity-a');

    final cachedDetail = await run([
      'chaoxing', 'sign', 'course-a/activity-a', '--cached',
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository,
    ));
    expect(cachedDetail.code, 0, reason: cachedDetail.out);
    final cachedEnvelope = jsonDecode(cachedDetail.out);
    expect(cachedEnvelope['meta']['source'], 'cache');
    expect(cachedEnvelope['data']['sign']['status'], 'unknown');
    expect(cachedEnvelope['data']['refreshStatus'], 'not_requested');
    expect(repository.detailRequests, isEmpty);
    final detail = await run([
      'chaoxing', 'sign', 'course-a/activity-a',
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository,
    ));
    expect(detail.code, 0, reason: detail.out);
    expect(repository.detailRequests, ['course-a/activity-a']);
    expect(jsonDecode(detail.out)['data']['sign']['status'], 'signed');
  });

  test('chaoxing sign selects the exact class and reports an unconfirmed read', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = account;
    final store = await gui.read(chaoxingStoreProvider.future);
    final start = DateTime(2026, 11, 4, 9, 55);
    final end = DateTime(2026, 11, 4, 10, 5);
    final signed = DateTime(2026, 11, 4, 9, 58);
    await store.save(ChaoxingSnapshot(signs: [
      ChaoxingSign(activeId: 'activity-a', courseId: 'course-a', classId: 'class-a',
        courseName: ' 示例课 ', startAt: start, endAt: end, signedAt: signed,
        attendCount: 28, status: ChaoxingSignStatus.late, statusLoaded: true),
      const ChaoxingSign(activeId: 'activity-a', courseId: 'course-a', classId: 'class-b',
        typeName: '二维码签到'),
    ]));
    final repository = _SignRefreshRepository()..detailUnconfirmed = true;
    Future<({int code, String out, String err})> query(List<String> extra) => run([
      'chaoxing', 'sign', 'course-a/activity-a', ...extra,
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository,
    ));

    final ambiguous = await query([]);
    expect(jsonDecode(ambiguous.out)['error']['code'], 'unavailable');
    final invalid = await query(['--class-id']);
    expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    final missing = await query(['--class-id', 'class-c']);
    expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
    final cached = await query(['--class-id', 'class-a', '--cached']);
    expect(cached.code, 0, reason: cached.out);
    final cachedData = jsonDecode(cached.out)['data'];
    final cachedSign = cachedData['sign'];
    expect(cachedData['refreshStatus'], 'not_requested');
    expect(cachedSign['status'], 'late');
    expect(cachedSign['key'], 'course-a/activity-a');
    expect(cachedSign['ongoing'], isTrue);
    expect(cachedSign['typeName'], '');
    expect(cachedSign['startAt'], start.toIso8601String());
    expect(cachedSign['endAt'], end.toIso8601String());
    expect(cachedSign['signedAt'], signed.toIso8601String());
    expect(cachedSign['attendCount'], 28);
    expect(cachedSign['display'], {
      'statusText': '迟到', 'methodText': '签到', 'courseName': '示例课',
      'startAtText': '2026-11-04 09:55', 'endAtText': '2026-11-04 10:05',
      'signedAtText': '2026-11-04 09:58', 'durationText': '10 分钟',
      'openText': '进行中', 'attendCountText': '28 人',
    });
    expect(repository.detailRequests, isEmpty);

    final live = await query(['--class-id', 'class-b']);
    expect(live.code, 0, reason: live.out);
    final liveEnvelope = jsonDecode(live.out);
    expect(liveEnvelope['meta']['source'], 'live');
    expect(liveEnvelope['data']['sign']['classId'], 'class-b');
    expect(liveEnvelope['data']['sign']['status'], 'unknown');
    expect(liveEnvelope['data']['refreshStatus'], 'unconfirmed');
    expect(liveEnvelope['data']['sign']['ongoing'], isFalse);
    expect(liveEnvelope['data']['sign']['display'], {
      'statusText': '状态未知', 'methodText': '二维码签到', 'courseName': null,
      'startAtText': '—', 'endAtText': '—', 'signedAtText': null,
      'durationText': null, 'openText': '已结束', 'attendCountText': null,
    });
    expect(repository.detailClasses, ['class-b']);

    repository.detailUnconfirmed = false;
    final confirmed = await query(['--class-id', 'class-b']);
    expect(confirmed.code, 0, reason: confirmed.out);
    expect(jsonDecode(confirmed.out)['data']['refreshStatus'], 'ok');
    expect(jsonDecode(confirmed.out)['data']['sign']['status'], 'signed');
    expect(jsonDecode(confirmed.out)['data']['sign']['display']['statusText'], '已签');

    repository.detailFailed = true;
    final failed = await query(['--class-id', 'class-a']);
    expect(failed.code, 0, reason: failed.out);
    final failedEnvelope = jsonDecode(failed.out);
    expect(failedEnvelope['meta']['source'], 'cache');
    expect(failedEnvelope['data']['refreshStatus'], 'failed');
    expect(failedEnvelope['data']['sign'], cachedSign);
    expect(failed.out + failed.err, isNot(contains('private-synthetic-detail-diagnostic')));
  });

  test('chaoxing notice details are cached and only platform-permitted attachments export', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const notice = ChaoxingNotice(
      id: 'sample-notice', title: '示例通知', content: '纯文本备用段落', sender: '',
      courseId: 'sample-course',
      recipientNames: ['同学甲'], recipientClasses: ['示例教学班'],
      receiverCount: 3, readCount: 2,
      rtfContent: '<p>通知格式正文</p><img src="https://example.invalid/private-image">',
      attachments: [
        ChaoxingNoticeAttachment(title: '说明.pdf', cloudObjectId: 'private-object', cloudResid: 'private-resid'),
        ChaoxingNoticeAttachment(title: '限制.pdf', cloudObjectId: 'private-locked',
          cloudResid: 'private-resid', cloudDownloadForbidden: true),
        ChaoxingNoticeAttachment(title: '示例作业', kind: '作业', url: 'https://example.invalid/private-work'),
        ChaoxingNoticeAttachment(title: '说明.pdf', cloudObjectId: 'private-other',
          cloudResid: 'private-resid', cloudDownloadForbidden: true),
      ],
    );
    const work = ChaoxingWork(courseId: 'sample-course', workId: 'sample-work',
      title: '示例作业', courseName: '示例课');
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.chaoxingStore(account)).save(const ChaoxingSnapshot(
      notices: [notice], works: [work], courses: [
        ChaoxingCourse(courseId: 'sample-course', classId: 'sample-class',
          cpi: '', name: '261学期 示例课'),
      ],
    ));
    final output = File.fromUri(tmp.uri.resolve('notice-attachment.pdf'));
    final repository = _CourseMaterialRepository({});
    var repositoryOpens = 0;
    Future<({int code, String out, String err})> read(List<String> extra) => run([
      'chaoxing', 'notice', notice.id, ...extra,
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository, onRepository: () => repositoryOpens++,
    ));
    List<String> export(String title) => ['attachment', title, '--output', output.path];

    final details = await read(['--cached']);
    expect(details.code, 0, reason: details.out);
    final data = jsonDecode(details.out)['data'];
    expect(data['read'], isFalse);
    expect(data['courseName'], '261学期 示例课');
    expect(data['senderDisplay'], '学习通');
    expect(data['recipientText'], '已读 2/3');
    expect(details.out, isNot(contains('同学甲')));
    expect(details.out, isNot(contains('示例教学班')));
    final disclosed = await read(['--cached', '--show-sensitive']);
    expect(disclosed.code, 0, reason: disclosed.out);
    expect(jsonDecode(disclosed.out)['data']['recipientText'],
      '同学甲 · 示例教学班 · 已读 2/3');
    expect(data['body'], [{'type': 'text', 'text': '通知格式正文'}, {'type': 'image'}]);
    expect(data['attachments'][0]['downloadAllowed'], isTrue);
    expect(data['attachments'][1]['downloadAllowed'], isFalse);
    expect(data['attachments'][2]['workKey'], work.key);
    expect(data['attachments'][2]['downloadAllowed'], isFalse);
    expect([
      for (final attachment in data['attachments'])
        attachment['senderForbidsDownload'],
    ], [false, true, false, true]);
    expect(details.out + details.err, isNot(contains('private-')));
    final cachedExport = await read([...export('说明.pdf'), '--cached']);
    expect(jsonDecode(cachedExport.out)['error']['code'], 'cache_miss');
    final denied = await read(export('限制.pdf'));
    expect(jsonDecode(denied.out)['error']['code'], 'unavailable');
    expect(repositoryOpens, 0);
    expect(repository.noticeDownloads, isEmpty);
    expect(await output.exists(), isFalse);

    final ambiguous = await read(export('说明.pdf'));
    expect(jsonDecode(ambiguous.out)['error']['code'], 'unavailable');
    final blockedKey = data['attachments'][3]['entryKey'] as String;
    final blocked = await read(export(blockedKey));
    expect(jsonDecode(blocked.out)['error']['code'], 'unavailable');
    expect(repositoryOpens, 0);
    final result = await read(export(data['attachments'][0]['entryKey'] as String));
    expect(result.code, 0, reason: result.out);
    expect(repositoryOpens, 1);
    expect(repository.noticeDownloads, [(notice.id, 'private-object')]);
    expect(await output.readAsBytes(), [56, 78]);
    expect(result.out + result.err, isNot(contains('private-')));
    expect(jsonDecode(result.out)['meta']['scope'], 'notice-attachment');
  });

  test('chaoxing notice exports only an explicitly selected trusted inline image', () async {
    const account = '2202500001';
    const trusted = 'https://files.chaoxing.com/image?signature=private-synthetic';
    const notice = ChaoxingNotice(
      id: 'sample-media', title: '示例通知', content: '', sender: '示例老师',
      rtfContent: '<img src="$trusted"><img src="https://files.chaoxing.com.example.invalid/image">'
          '<iframe src="https://files.chaoxing.com/embed?signature=private-synthetic"></iframe>'
          '<img src="$trusted">',
    );
    await seedAccount(cardNumber: account);
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.chaoxingStore(account)).save(const ChaoxingSnapshot(notices: [notice]));
    final repository = _CourseMaterialRepository({});
    var repositoryOpens = 0;
    Future<({int code, String out, String err})> read(List<String> extra) => run([
      'chaoxing', 'notice', notice.id, ...extra,
    ], kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(
      await AppKernel.open(dataDir: tmp.path), repository, onRepository: () => repositoryOpens++,
    ));
    final output = File.fromUri(tmp.uri.resolve('notice-image.png'));
    List<String> export(String selector) => ['media', selector, '--output', output.path];

    final details = await read(['--cached']);
    expect(details.code, 0, reason: details.out);
    final body = jsonDecode(details.out)['data']['body'] as List;
    final key = body[0]['entryKey'] as String;
    expect(body[1], {'type': 'image'});
    expect(body[2], {'type': 'embed'});
    expect(body[3]['entryKey'], key, reason: '重复展示同一张图片仍指向同一资源');
    expect(details.out + details.err, isNot(contains('private-synthetic')));

    for (final (extra, error) in [
      ([...export(key), '--cached'], 'cache_miss'),
      (export(trusted), 'unavailable'),
      (export('cx-notice-image:' + List.filled(64, '0').join()), 'unavailable'),
    ]) {
      final result = await read(extra);
      expect(jsonDecode(result.out)['error']['code'], error);
      expect(result.out + result.err, isNot(contains('private-synthetic')));
    }
    expect(repositoryOpens, 0);
    expect(await output.exists(), isFalse);

    final exported = await read(export(key));
    expect(exported.code, 0, reason: exported.out);
    expect(jsonDecode(exported.out)['meta']['scope'], 'notice-image');
    expect(jsonDecode(exported.out)['data']['mimeType'], 'image/png');
    expect(exported.out + exported.err, isNot(contains('private-synthetic')));
    expect(repository.noticeImageDownloads, [(notice.id, trusted)]);
    expect(await output.readAsBytes(), [12, 34]);
    expect(jsonDecode((await read(export(key))).out)['error']['code'], 'usage');
    expect(repositoryOpens, 1);
  });

  test('chaoxing materials follows exact visible names and exports only the selected file', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const course = ChaoxingCourse(
      courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课',
    );
    const folder = ChaoxingMaterialRow(name: '课件 / 第一章', dataId: 'private-folder', type: 'afolder');
    const nested = ChaoxingMaterialRow(name: '讲义', dataId: 'private-nested', type: 'afolder');
    const allowed = ChaoxingMaterialRow(name: '讲义.pdf', dataId: 'private-pdf', downloadAllowed: true);
    const root = ChaoxingCourseMaterial(rows: [folder], enc: 'private-root-enc');
    const chapter = ChaoxingCourseMaterial(rows: [nested], enc: 'private-chapter-enc');
    const notes = ChaoxingCourseMaterial(folderName: '讲义', enc: 'private-notes-enc', rows: [
      allowed,
      ChaoxingMaterialRow(name: '不可下载.pdf', dataId: 'private-locked'),
      ChaoxingMaterialRow(name: '重名.pdf', dataId: 'private-duplicate-a', downloadAllowed: true),
      ChaoxingMaterialRow(name: '重名.pdf', dataId: 'private-duplicate-b'),
    ]);
    final repository = _CourseMaterialRepository({null: root, folder: chapter, nested: notes});
    Future<void> saveCourses(List<ChaoxingCourse> courses) async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      await (await kernel.chaoxingStore(account)).save(ChaoxingSnapshot(courses: courses));
    }
    await saveCourses([course]);
    final output = File.fromUri(tmp.uri.resolve('course-material.pdf'));
    Future<({int code, String out, String err})> materials(List<String> extra) => run([
      'chaoxing', 'detail', course.key, '--section', 'materials', ...extra,
    ], kernelOpener: ({dataDir, account}) async =>
        _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository));
    final path = [folder.name, nested.name];
    List<String> export(String name) => [...path, '--file', name, '--output', output.path];

    final offline = await materials([...export(allowed.name), '--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    final missingOutput = await materials([...path, '--file', allowed.name]);
    expect(jsonDecode(missingOutput.out)['error']['code'], 'usage');
    await output.writeAsString('preserve me');
    final collision = await materials(export(allowed.name));
    expect(jsonDecode(collision.out)['error']['code'], 'usage');
    expect(await output.readAsString(), 'preserve me');
    await output.delete();
    expect(repository.listings, isEmpty);

    await saveCourses([course, course]);
    final duplicateCourse = await materials(path);
    expect(jsonDecode(duplicateCourse.out)['error']['code'], 'unavailable');
    expect(repository.listings, isEmpty);
    await saveCourses([course]);

    final listing = await materials(path);
    expect(listing.code, 0, reason: listing.out);
    final data = jsonDecode(listing.out)['data'];
    expect(data['folderPath'], path);
    expect(data['rows'].first['name'], allowed.name);
    expect(data['rows'].first['downloadAllowed'], isTrue);
    expect(data['rows'][1]['downloadAllowed'], isFalse);
    expect(listing.out + listing.err, isNot(contains('private-')));
    expect(repository.listings, [
      (course.key, null, null), (course.key, root, folder), (course.key, chapter, nested),
    ]);

    final missingFolder = await materials(['不存在']);
    expect(jsonDecode(missingFolder.out)['error']['code'], 'unavailable');
    for (final name in ['不可下载.pdf', '重名.pdf', '不存在']) {
      final rejected = await materials(export(name));
      expect(jsonDecode(rejected.out)['error']['code'], 'unavailable');
    }
    expect(repository.downloads, isEmpty);

    repository.beforeDownload = () async => throw DioException(
      requestOptions: RequestOptions(path: 'https://example.invalid/private-download'),
    );
    final failed = await materials([...export(allowed.name), '--verbose']);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(failed.out + failed.err, isNot(contains('private-')));
    expect(await output.exists(), isFalse);

    repository.beforeDownload = () async { await output.writeAsString('created while downloading'); };
    final race = await materials(export(allowed.name));
    expect(jsonDecode(race.out)['error']['code'], 'usage');
    expect(await output.readAsString(), 'created while downloading');
    await output.delete();

    repository.beforeDownload = null;
    repository.downloads.clear();
    final exported = await materials(export(allowed.name));
    expect(exported.code, 0, reason: exported.out);
    expect(repository.downloads, [(course.key, notes, allowed)]);
    expect(await output.readAsBytes(), [12, 34]);
    expect(jsonDecode(exported.out)['data'], {
      'name': allowed.name, 'path': output.absolute.path, 'mimeType': 'application/pdf', 'byteCount': 2,
    });
    expect(jsonDecode(exported.out)['meta']['scope'], 'course-material');
  });

  test('chaoxing material keys select same-name folders and survive list reordering', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const course = ChaoxingCourse(
      courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课',
    );
    const otherFolder = ChaoxingMaterialRow(name: '讲义', dataId: 'private-other', type: 'afolder');
    const folder = ChaoxingMaterialRow(name: '讲义', dataId: 'private-folder', type: 'afolder');
    const blocked = ChaoxingMaterialRow(name: '讲义.pdf', dataId: 'private-blocked');
    const file = ChaoxingMaterialRow(name: '讲义.pdf', dataId: 'private-file', downloadAllowed: true);
    final repository = _CourseMaterialRepository({
      null: const ChaoxingCourseMaterial(rows: [otherFolder, folder]),
      folder: const ChaoxingCourseMaterial(rows: [blocked, file]),
    });
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.chaoxingStore(account)).save(const ChaoxingSnapshot(courses: [course]));
    Future<({int code, String out, String err})> materials(List<String> extra) => run([
      'chaoxing', 'detail', course.key, '--section', 'materials', ...extra,
    ], kernelOpener: ({dataDir, account}) async =>
        _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository));

    final root = await materials([]);
    final rows = jsonDecode(root.out)['data']['rows'] as List;
    final folderKey = rows[1]['entryKey'] as String;
    expect(folderKey, isNot(rows[0]['entryKey']));
    expect(root.out, isNot(contains('private-')));
    final directory = await materials([folderKey]);
    expect(directory.code, 0, reason: directory.out);
    final files = jsonDecode(directory.out)['data']['rows'] as List;
    final output = File.fromUri(tmp.uri.resolve('same-name.pdf'));
    Future<({int code, String out, String err})> download(Map file) =>
        materials([folderKey, '--file', file['entryKey'] as String, '--output', output.path]);

    final denied = await download(files[0] as Map);
    expect(jsonDecode(denied.out)['error']['code'], 'unavailable');
    expect(await output.exists(), isFalse);
    repository.pages[null] = const ChaoxingCourseMaterial(rows: [folder, otherFolder]);
    repository.pages[folder] = const ChaoxingCourseMaterial(rows: [file, blocked]);
    final exported = await download(files[1] as Map);
    expect(exported.code, 0, reason: exported.out);
    expect(await output.readAsBytes(), [12, 34]);
    expect(repository.downloads.single.$3, file);
    expect(exported.out + exported.err, isNot(contains('private-')));

    await output.delete();
    repository.pages[folder] = const ChaoxingCourseMaterial(rows: [blocked]);
    final removed = await download(files[1] as Map);
    expect(jsonDecode(removed.out)['error']['code'], 'unavailable');
    expect(await output.exists(), isFalse);
  });

  test(
    'chaoxing work paper requires a unique saved course and work and stays offline with --cached',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      gui.read(currentAccountProvider.notifier).state = account;
      final store = await gui.read(chaoxingStoreProvider.future);
      const course = ChaoxingCourse(
        courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课程',
      );
      const work = ChaoxingWork(
        courseId: 'sample-course', workId: 'sample-work',
        title: '示例作业', courseName: '示例课程',
      );
      await store.save(const ChaoxingSnapshot(courses: [course], works: [work]));

      final snapshot = await run(['chaoxing', '--account', account, '--cached']);
      expect(jsonDecode(snapshot.out)['data']['works'].single['key'], work.key);
      final cached = await run(['chaoxing', 'work', work.key, '--cached']);
      expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
      expect(jsonDecode(cached.out)['error']['message'], contains('--cached'));
      final missing = await run(['chaoxing', 'work', 'sample-course/missing']);
      expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
      final invalid = await run(['chaoxing', 'work', 'sample-work']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');

      final current = await AppKernel.open(dataDir: tmp.path);
      final sameStore = await current.chaoxingStore(account);
      await sameStore.save(const ChaoxingSnapshot(
        courses: [course, ChaoxingCourse(
          courseId: 'sample-course', classId: 'other-class', cpi: '', name: '另一班',
        )],
        works: [work],
      ));
      final ambiguous = await run(['chaoxing', 'work', work.key]);
      expect(jsonDecode(ambiguous.out)['error']['code'], 'unavailable');
    },
  );

  test(
    'chaoxing work paper returns only visible content without signed data',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      const course = ChaoxingCourse(
        courseId: 'sample-course', classId: 'sample-class', cpi: 'synthetic-cpi', name: '示例课',
      );
      const work = ChaoxingWork(
        courseId: 'sample-course', workId: 'sample-work', answerId: 'synthetic-answer-id',
        title: '示例作业', courseName: '示例课',
      );
      const attachmentName = '示例附件';
      final repository = _WorkPaperRepository(const ChaoxingWorkPaper(
        gate: ChaoxingWorkGate(open: true, standardEnc: 'synthetic-gate', notShowLastAnswer: true),
        questions: [ChaoxingWorkQuestion(
          id: 'sample-question', index: 1, stems: ['示例题干'],
          options: ['示例选项'], myAnswer: 'synthetic-hidden-answer',
        )],
        attachments: [attachmentName],
        attachmentFiles: [ChaoxingWorkAttachment(
          name: attachmentName, url: 'https://example.invalid/synthetic-signed-attachment',
        )],
        formFields: {'enc_work': 'synthetic-form'},
      ));
      final kernel = await AppKernel.open(dataDir: tmp.path);
      await (await kernel.chaoxingStore(account)).save(
        const ChaoxingSnapshot(courses: [course], works: [work]),
      );
      final result = await run(['chaoxing', 'work', work.key, '--account', account],
        kernelOpener: ({dataDir, account}) async => _ChaoxingKernel(kernel, repository),
      );
      expect(result.code, 0, reason: result.out);
      expect(repository.lookups, [(course.key, work.key)]);
      final envelope = jsonDecode(result.out);
      expect(envelope['meta']['scope'], 'single-work');
      expect(envelope['data']['gate']['open'], isTrue);
      expect(envelope['data']['questions'].single['stems'], ['示例题干']);
      expect(envelope['data']['attachments'].single, containsPair('name', attachmentName));
      expect(envelope['data']['attachments'].single, containsPair('hasFile', true));
      expect(result.out, isNot(contains('synthetic-')));
      expect(result.out, isNot(contains('myAnswer')));
    },
  );

  test('chaoxing work attachment exports only a unique file without overwriting', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const course = ChaoxingCourse(
      courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课',
    );
    const work = ChaoxingWork(
      courseId: 'sample-course', workId: 'sample-work', title: '示例作业', courseName: '示例课',
    );
    const attachment = ChaoxingWorkAttachment(
      name: '讲义.pdf', url: 'https://example.invalid/synthetic-signed-file',
    );
    const pageUrl = 'https://example.invalid/synthetic-signed-paper';
    final repository = _WorkPaperRepository(const ChaoxingWorkPaper(
      pageUrl: pageUrl,
      gate: ChaoxingWorkGate(open: true),
      attachments: ['无链接', '重名.pdf', '讲义.pdf'],
      attachmentFiles: [
        attachment,
        ChaoxingWorkAttachment(name: '重名.pdf', url: 'https://example.invalid/first'),
        ChaoxingWorkAttachment(name: '重名.pdf', url: 'https://example.invalid/second'),
      ],
    ));
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.chaoxingStore(account)).save(
      const ChaoxingSnapshot(courses: [course], works: [work]),
    );
    final output = File.fromUri(tmp.uri.resolve('export.pdf'));
    Future<({int code, String out, String err})> export(
      String name, {List<String>? options,
    }) => run([
      'chaoxing', 'work', work.key, 'attachment', name,
      ...(options ?? ['--output', output.path]),
    ], kernelOpener: ({dataDir, account}) async {
      return _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository);
    });

    final missingOutput = await export(attachment.name, options: []);
    expect(jsonDecode(missingOutput.out)['error']['code'], 'usage');
    final offline = await export(attachment.name, options: ['--output', output.path, '--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    await output.writeAsString('preserve me');
    final collision = await export(attachment.name);
    expect(jsonDecode(collision.out)['error']['code'], 'usage');
    expect(await output.readAsString(), 'preserve me');
    expect(repository.lookups, isEmpty);
    await output.delete();

    for (final name in ['无链接', '重名.pdf', '不存在']) {
      final rejected = await export(name);
      expect(jsonDecode(rejected.out)['error']['code'], 'unavailable');
    }
    expect(repository.downloads, isEmpty);
    expect(await output.exists(), isFalse);

    repository.downloadError = DioException(
      requestOptions: RequestOptions(path: attachment.url),
      message: pageUrl,
    );
    final failed = await export(attachment.name, options: ['--output', output.path, '--verbose']);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(failed.out + failed.err, isNot(contains('synthetic-signed-')));
    expect(await output.exists(), isFalse);

    repository.downloadError = null;
    repository.downloads.clear();
    final exported = await export(attachment.name);
    expect(exported.code, 0, reason: exported.out);
    expect(await output.readAsBytes(), [12, 34]);
    expect(repository.downloads, [(attachment, pageUrl)]);
    expect(jsonDecode(exported.out)['data'], {
      'name': attachment.name,
      'path': output.absolute.path,
      'mimeType': 'application/pdf',
      'byteCount': 2,
    });
    expect(exported.out, isNot(contains('synthetic-signed-')));

    await output.delete();
    final listing = await run(['chaoxing', 'work', work.key],
      kernelOpener: ({dataDir, account}) async =>
          _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository));
    expect(listing.code, 0, reason: listing.out);
    final duplicates = (jsonDecode(listing.out)['data']['attachments'] as List)
        .where((item) => item['name'] == '重名.pdf').toList();
    expect(duplicates, hasLength(2));
    expect(duplicates[0]['entryKey'], isNot(duplicates[1]['entryKey']));
    final selected = await export(duplicates[1]['entryKey'] as String);
    expect(selected.code, 0, reason: selected.out);
    expect(repository.downloads.last.$1.url, 'https://example.invalid/second');
    expect(listing.out + selected.out, isNot(contains('https://example.invalid')));
  });

  test('chaoxing work writes only confirmed explicit answers and never retries a lost receipt', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const course = ChaoxingCourse(
      courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课',
    );
    const work = ChaoxingWork(
      courseId: 'sample-course', workId: 'sample-work', title: '示例作业', courseName: '示例课',
    );
    final repository = _WorkPaperRepository(const ChaoxingWorkPaper(
      pageUrl: 'https://example.invalid/synthetic-private-paper',
      gate: ChaoxingWorkGate(open: true),
      questions: [ChaoxingWorkQuestion(id: 'q1'), ChaoxingWorkQuestion(id: 'q2')],
      formFields: {
        'workRelationId': 'sample-work', 'courseId': 'sample-course', 'classId': 'sample-class',
        'enc_work': 'synthetic-private-token', 'totalQuestionNum': 'synthetic-total',
        'answertypeq1': '4', 'answertypeq2': '4',
      },
    ));
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.chaoxingStore(account)).save(
      const ChaoxingSnapshot(courses: [course], works: [work]),
    );
    final values = File.fromUri(tmp.uri.resolve('answers.json'));
    await values.writeAsString(jsonEncode({'q1': '示例 & 内容', 'q2': ''}));
    Future<({int code, String out, String err})> write(String action, List<String> flags) => run(
      ['chaoxing', 'work', work.key, action, '--account', account, '--values', values.path, ...flags],
      kernelOpener: ({dataDir, account}) async =>
          _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository),
    );

    final unconfirmed = await write('submit', []);
    expect(jsonDecode(unconfirmed.out)['error']['code'], 'usage');
    final offline = await write('draft', ['--force', '--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    expect(repository.lookups, isEmpty);
    for (final invalidValues in <Map<String, Object>>[
      {'q1': '答案', 'unrelated': '无关题目'},
      {'q1': '缺少第二题'},
      {'q1': '答案', 'q2': 42},
    ]) {
      await values.writeAsString(jsonEncode(invalidValues));
      final invalid = await write('submit', ['--force']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    }
    expect(repository.writes, isEmpty);

    await values.writeAsString(jsonEncode({'q1': '<示例 & 内容>', 'q2': ''}));
    for (final (action, pyFlag) in [('draft', '1'), ('submit', '3')]) {
      final saved = await write(action, ['--force']);
      expect(saved.code, 0, reason: saved.out);
      expect(jsonDecode(saved.out)['data']['action'], action);
      expect(saved.out, isNot(contains('synthetic-private-')));
      expect(repository.writes.last.body, containsPair('pyFlag', pyFlag));
      expect(repository.writes.last.body, containsPair('answerq1', '<p>&lt;示例 &amp; 内容&gt;</p>'));
      expect(repository.writes.last.body, containsPair('answerq2', ''));
    }
    repository.loseWriteReceipt = true;
    final uncertain = await write('submit', ['--force', '--verbose']);
    expect(jsonDecode(uncertain.out)['error']['code'], 'outcome_unknown');
    expect(uncertain.out + uncertain.err, isNot(contains('synthetic-private-')));
    expect(repository.writes, hasLength(3));
    repository.loseWriteReceipt = false;
    for (final (receipt, expected) in [
      (null, 'outcome_unknown'),
      ({'msg': 1}, 'outcome_unknown'),
      ({'msg': 'synthetic-private-rejection'}, 'unavailable'),
    ]) {
      repository.writeReceipt = ChaoxingWorkSubmitResult.fromJson(receipt, draft: false);
      final response = await write('submit', ['--force']);
      expect(jsonDecode(response.out)['error']['code'], expected);
      expect(response.out + response.err, isNot(contains('synthetic-private-')));
    }
    expect(repository.writes, hasLength(6));
    final enteredThrottle = Completer<void>();
    final releaseThrottle = Completer<void>();
    repository.waitToSend = () {
      enteredThrottle.complete();
      return releaseThrottle.future;
    };
    final pending = write('submit', ['--force', '--timeout', '1']);
    await enteredThrottle.future.timeout(const Duration(seconds: 3));
    final timedOut = await pending;
    expect(jsonDecode(timedOut.out)['error']['code'], 'network_failed');
    releaseThrottle.complete();
    await Future<void>.delayed(Duration.zero);
    expect(repository.writes, hasLength(6));
  });

  test(
    'chaoxing refresh refuses cached mode without touching the network',
    () async {
      final result = await run(['chaoxing', '--cached', 'refresh']);
      expect(result.code, CliErrorCode.cacheMiss.exitCode, reason: result.out);
      final envelope = jsonDecode(result.out);
      expect(envelope['error']['code'], 'cache_miss');
      expect(envelope['error']['message'], contains('--cached'));
    },
  );

  test('chaoxing check-now returns a live notification check without touching the snapshot', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    const notice = ChaoxingNotice(
      id: 'synthetic-notice',
      title: '示例通知',
      content: '示例正文',
      sender: '同学甲',
      recipientNames: ['同学乙'],
    );
    final repository = _NoticeCheckRepository([notice]);
    var storeReads = 0;
    Future<({int code, String out, String err})> check(List<String> extra) => run(
      ['chaoxing', 'check-now', ...extra],
      kernelOpener: ({dataDir, account}) async {
        final shared = await AppKernel.open(dataDir: tmp.path);
        return _ChaoxingKernel(
          shared,
          repository,
          onStore: () => storeReads++,
        );
      },
    );

    final live = await check([]);
    expect(live.code, 0, reason: live.out);
    final data = jsonDecode(live.out)['data'];
    expect(data['checked'], isTrue);
    expect(data['noticeCount'], 1);
    expect(data['notices'].single['id'], notice.id);
    expect(data['notices'].single, isNot(contains('recipientNames')));
    expect(jsonDecode(live.out)['meta'], containsPair('source', 'live'));
    expect(jsonDecode(live.out)['meta'], containsPair('scope', 'notice-check'));
    expect(repository.calls, 1);
    expect(storeReads, 0);

    repository.result = [];
    final empty = await check([]);
    expect(empty.code, 0, reason: empty.out);
    expect(jsonDecode(empty.out)['data']['checked'], isTrue);
    expect(jsonDecode(empty.out)['data']['noticeCount'], 0);
    expect(repository.calls, 2);

    final offline = await check(['--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    expect(repository.calls, 2);
    expect(storeReads, 0);

    repository.result = null;
    final failed = await check([]);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(jsonDecode(failed.out)['error']['message'], contains('结果未知'));
    expect(repository.calls, 3);
    expect(storeReads, 0);
  });

  test('chaoxing push preview applies the desktop ledger without marking notices seen', () async {
    const owner = '2202500001';
    const other = '2202500002';
    await seedAccount(cardNumber: owner);
    await seedAccount(cardNumber: other);
    const raw = '{"account":"$owner","seeded":true,"seenIds":["known","ledger-only"]}';
    await (await AppKernel.current!.typedBox<String>('chaoxingPrefs'))
        .put('noticePushState', raw);
    final repository = _NoticeCheckRepository([
      const ChaoxingNotice(id: 'known', title: '已读通知', content: '', sender: ''),
      for (var i = 6; i >= 1; i--)
        ChaoxingNotice(id: 'new-$i', title: '示例通知 $i', content: '示例正文', sender: ''),
    ]);
    Future<({int code, String out, String err})> check(List<String> flags) => run(
      ['chaoxing', 'check-now', '--push-preview', ...flags],
      kernelOpener: ({dataDir, account}) async =>
          _ChaoxingKernel(await AppKernel.open(dataDir: tmp.path), repository),
    );

    final preview = await check(['--account', owner]);
    expect(preview.code, 0, reason: preview.out);
    final plan = jsonDecode(preview.out)['data']['pushPreview'];
    expect(plan['firstRun'], isFalse);
    expect(plan['newCount'], 6);
    expect(plan['overflowCount'], 1);
    expect(plan['messages'].map((dynamic item) => item['title']), [
      for (var i = 1; i <= 5; i++) '示例通知 $i',
      '学习通还有 1 条新通知',
    ]);
    expect(preview.out, isNot(contains('ledger-only')));

    final first = await check(['--account', other]);
    expect(first.code, 0, reason: first.out);
    expect(jsonDecode(first.out)['data']['pushPreview'], {
      'firstRun': true, 'newCount': 0, 'overflowCount': 0, 'messages': [],
    });
    final offline = await check(['--cached']);
    expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
    expect(repository.calls, 2);
    final reopened = await opener()();
    expect((await reopened.typedBox<String>('chaoxingPrefs')).get('noticePushState'), raw);
  });

  test(
    'read-credit exposes score and detail commands while cached mode stays offline',
    () async {
      final cached = await run(['read-credit', '--cached']);
      expect(jsonDecode(cached.out)['error']['code'], 'cache_miss');
      final invalid = await run(['read-credit', 'detail', 'culture']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
      final progress = await run(['read-credit', 'progress']);
      expect(jsonDecode(progress.out)['error']['code'], 'not_logged_in');
    },
  );

  test(
    'read-credit rules exposes the GUI explanation offline without an account',
    () async {
      final result = await run(['read-credit', 'rules', '--cached']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'rules': [
          for (final rule in readCreditRules)
            {'title': rule.title, 'body': rule.body},
        ],
        'notice': readCreditNotice,
        'updateHint': readCreditUpdateHint,
      });
    },
  );

  test(
    'read-credit detail only returns the GUI identity card on explicit request',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final box = await AppKernel.instance.box(ReadCreditAuthLocalDataSource.boxName);
      const cookie = 'uid=synthetic-reader; token=<REDACTED>';
      await ReadCreditAuthLocalDataSource(box).saveCookie(account, cookie);
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/Web/Read/Index/pt');
        expect(request.headers['Cookie'], cookie);
        return '<table><thead><tr><th>一卡通号</th><th>姓名</th><th>学院</th>'
            '<th>书名</th></tr></thead><tbody>'
            '<tr><td>$account</td><td>同学甲</td><td></td><td>示例书甲</td>'
            '<td>未标注字段</td></tr>'
            '<tr><td>$account</td><td>同学甲</td><td>学院甲</td><td>示例书乙</td></tr>'
            '</tbody></table>';
      });
      Future<({int code, String out, String err})> detail(List<String> flags) =>
          run(['read-credit', 'detail', 'ordinary', ...flags],
              kernelOpener: ({dataDir, account}) async {
                final opened = await opener()(dataDir: dataDir, account: account);
                opened.readCreditDio.httpClientAdapter = adapter;
                return opened;
              });
      final masked = await detail([]);
      expect(masked.code, 0, reason: masked.out);
      final maskedData = jsonDecode(masked.out)['data'] as Map<String, dynamic>;
      expect(maskedData['headers'], ['书名']);
      expect(maskedData['rows'], [['示例书甲'], ['示例书乙']]);
      expect(maskedData.containsKey('identity'), isFalse);
      expect(jsonEncode(maskedData), isNot(contains(account)));

      final visible = await detail(['--show-sensitive']);
      expect(visible.code, 0, reason: visible.out);
      expect(jsonDecode(visible.out)['data'], {
        ...maskedData,
        'identity': [
          {'label': '一卡通号', 'value': account},
          {'label': '姓名', 'value': '同学甲'},
        ],
      });
      expect(visible.out, isNot(contains('<REDACTED>')));
      expect(adapter.requests, 2);
    },
  );

  test(
    'read-credit progress JSON projection preserves both progress sources',
    () {
      const bundle = ReadCreditProgressBundle(
        parts: [
          ReadCreditPartProgress(
            kind: ReadCreditKind.classic,
            requirementText: '经典阅读 10 册',
            actualMet: true,
            remoteMet: false,
            remoteStatusText: '未通过 · 更新于 2026年11月01日',
            actualSourceNote: '畅想之星个人计数',
            lines: ['畅想之星：已读 12 册'],
            bars: [
              ReadCreditProgressBar(
                label: '已读册数',
                actual: 12,
                remote: 8,
                target: 10,
                unit: '册',
                actualNote: '个人计数',
                remoteNote: '平台明细',
              ),
            ],
          ),
          ReadCreditPartProgress(
            kind: ReadCreditKind.libraryEdu,
            requirementText: '通过入馆教育平台测试',
            actualMet: null,
            remoteMet: null,
          ),
        ],
        actualMetCount: 1,
        remoteMetCount: 0,
        completedCount: 1,
        creditGranted: false,
        creditText: '未获得学分',
      );

      final json = readCreditProgressJson(bundle);
      expect(json['actualMetCount'], 1);
      expect(json['remoteMetCount'], 0);
      final parts = (json['parts'] as List).cast<Map>();
      expect(parts.first['actualMet'], isTrue);
      expect(parts.first['remoteMet'], isFalse);
      expect(parts.first['remoteStatus'], contains('2026年11月01日'));
      expect(parts.first['lines'], ['畅想之星：已读 12 册']);
      expect(parts.first['bars'].single, containsPair('actual', 12));
      expect(parts.first['bars'].single, containsPair('remote', 8));
      expect(parts.first['bars'].single, containsPair('target', 10));
      expect(parts.last['actualMet'], isNull);
      expect(parts.last['bars'], isEmpty);
    },
  );

  test(
    'network billing shares account verification and includes the last billing day',
    () async {
      await seedAccount();
      const own = '2202500001';
      Future<_CampusNetworkAdapter> install(String account) async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        final adapter = _CampusNetworkAdapter(account);
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return adapter;
      }

      await install(own);
      final bills = await run(['network', 'bills', '--year', '2026']);
      expect(bills.code, 0, reason: bills.out);
      final year = jsonDecode(bills.out)['data'];
      expect(year['summary']['totalYuan'], 15);
      expect(year['items'].single['cycleEndDay'], '2026-09-30');

      await install(own);
      final payments = await run(['network', 'payments']);
      expect(payments.code, 0, reason: payments.out);
      final paid = jsonDecode(payments.out)['data'];
      expect(paid['items'].single['amountYuan'], 20);

      final wrong = await install('2202500002');
      final mismatch = await run(['network', 'payments']);
      expect(jsonDecode(mismatch.out)['error']['code'], 'unavailable');
      expect(
        wrong.paths.any((path) => path.endsWith('/bill/getPayMent')),
        isFalse,
      );

      final invalid = await run(['network', 'bills', '--year', 'not-a-year']);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
      final requestCount = wrong.paths.length;
      final offline = await run(['network', 'bills', '--cached']);
      expect(jsonDecode(offline.out)['error']['code'], 'cache_miss');
      expect(wrong.paths, hasLength(requestCount));
    },
  );

  test(
    'network exposes GUI read views while omitting personal device and memo fields',
    () async {
      await seedAccount();
      const own = '2202500001';
      Future<void> install() async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = _CampusNetworkAdapter(own);
      }

      await install();
      final sessions = await run(['network', 'sessions']);
      expect(sessions.code, 0, reason: sessions.out);
      expect(
        jsonDecode(sessions.out)['data']['items'].single['terminalType'],
        'PC',
      );
      for (final privateValue in [
        'AA:BB:CC:DD:EE:FF',
        '192.0.2.10',
        'secret-session',
      ]) {
        expect(sessions.out, isNot(contains(privateValue)));
      }

      await install();
      final history = await run(['network', 'history']);
      expect(history.code, 0, reason: history.out);
      expect(jsonDecode(history.out)['data']['items'].single['flowMb'], 20.5);
      expect(history.out, isNot(contains('private-host')));

      await install();
      final records = await run([
        'network',
        'records',
        '--from',
        '2026-11-01',
        '--to',
        '2026-11-29',
      ]);
      expect(records.code, 0, reason: records.out);
      expect(jsonDecode(records.out)['data']['items'].single['costYuan'], 0.2);
      for (final privateValue in ['AA:BB:CC:DD:EE:FF', '192.0.2.10', '同学甲']) {
        expect(records.out, isNot(contains(privateValue)));
      }

      await install();
      final devices = await run(['network', 'devices']);
      expect(devices.code, 0, reason: devices.out);
      expect(jsonDecode(devices.out)['data']['items'].single['online'], isTrue);
      expect(devices.out, isNot(contains('AA:BB:CC:DD:EE:FF')));

      await install();
      final plans = await run(['network', 'plans']);
      expect(jsonDecode(plans.out)['data']['items'].single['name'], '示例套餐');
      expect(plans.out, isNot(contains('internal-plan-id')));

      await install();
      final operations = await run(['network', 'operations']);
      expect(
        jsonDecode(operations.out)['data']['items'].single['description'],
        '套餐办理',
      );
      expect(operations.out, isNot(contains('private-memo')));
      expect(operations.out, isNot(contains('private-terminal')));

      final invalid = await run([
        'network',
        'records',
        '--from',
        '2026-11-30',
        '--to',
        '2026-11-01',
      ]);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    },
  );

  group('network password change', () {
    const own = '2202500001';
    const input = '{"oldPassword":"OldTest123","newPassword":"NewTest456"}';
    const flags = ['change-password', '--stdin', '--force'];
    Future<({int code, String out, String err})> command(
      _CampusNetworkAdapter adapter, {
      List<String> args = flags, Future<String?> Function()? reader,
    }) => run(['network', ...args, '--verbose'],
      readInputLine: reader,
      kernelOpener: ({dataDir, account}) async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      });

    void expectRedacted(({int code, String out, String err}) result) {
      for (final value in ['OldTest123', 'NewTest456', 'private-password-reply', 'private-password-token']) {
        expect(result.out + result.err, isNot(contains(value)));
      }
    }

    test('consumes stdin and reports only server acceptance', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      final result = await command(adapter, reader: () async => input);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {'status': 'accepted'});
      expect(adapter.passwordWrites.single.followRedirects, isFalse);
      expectRedacted(result);
    });

    test('rejects missing confirmation, offline mode, argv secrets and invalid stdin', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      for (final args in [
        ['change-password', '--stdin'], ['change-password', '--force'],
        [...flags, '--cached'], [...flags, 'OldTest123'],
        [...flags, '--old-password', 'OldTest123'], ['overview', '--stdin'],
      ]) {
        final result = await command(adapter, args: args, reader: () async {
          fail('Invalid arguments must not read stdin');
        });
        expect(jsonDecode(result.out)['error']['code'], 'usage');
        expectRedacted(result);
      }
      final missingReader = await command(adapter);
      expect(jsonDecode(missingReader.out)['error']['code'], 'usage');
      for (final value in [null, 'OldTest123', '[]', '{"oldPassword":"OldTest123"}',
        '{"oldPassword":"","newPassword":"NewTest456"}',
        '{"oldPassword":"OldTest123","newPassword":"123 45"}',
        '{"oldPassword":"OldTest123","newPassword":"NewTest456","extra":true}',
      ]) {
        final result = await command(adapter, reader: () async => value);
        expect(jsonDecode(result.out)['error']['code'], 'usage');
        expectRedacted(result);
      }
      expect(adapter.paths, isEmpty);
    });

    test('account mismatch or missing form token prevents dispatch', () async {
      await seedAccount();
      final foreign = _CampusNetworkAdapter('2202500002');
      final mismatch = await command(foreign, reader: () async => input);
      expect(jsonDecode(mismatch.out)['error']['code'], 'unavailable');
      expect(foreign.passwordWrites, isEmpty);
      expect(foreign.paths.any((path) => path.endsWith('/setting/changePassword')), isFalse);

      final noToken = _CampusNetworkAdapter(own)..passwordToken = '';
      final result = await command(noToken, reader: () async => input);
      expect(jsonDecode(result.out)['error']['code'], 'network_failed');
      expect(noToken.passwordWrites, isEmpty);
      expectRedacted(result);
    });

    test('redacts explicit rejection and ambiguous replies without retrying', () async {
      await seedAccount();
      for (final (reply, code) in [
        ('{"state":"error","message":"private-password-reply OldTest123"}', 'network_failed'),
        ('{"message":"private-password-reply NewTest456"}', 'outcome_unknown'),
        ('private-password-reply', 'outcome_unknown'),
      ]) {
        final adapter = _CampusNetworkAdapter(own)..passwordReply = reply;
        final result = await command(adapter, reader: () async => input);
        expect(jsonDecode(result.out)['error']['code'], code);
        expect(adapter.passwordWrites.single.followRedirects, isFalse);
        expectRedacted(result);
      }
    });
  });

  group('network profile update', () {
    const own = '2202500001';
    const args = ['network', 'update-profile', '--stdin', '--force'];
    Future<({int code, String out, String err})> command(
      _CampusNetworkAdapter adapter, {
      List<String> flags = const [],
      Future<String?> Function()? reader,
    }) => run([...args, ...flags],
      readInputLine: reader,
      kernelOpener: ({dataDir, account}) async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      });

    test('updates selected fields once without echoing personal data', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      final result = await command(
        adapter,
        reader: () async => '{"phone":"13800000001","email":"student@example.test","address":"synthetic address","company":"示例单位"}',
      );
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {'status': 'accepted'});
      expect(adapter.profileWrites, hasLength(1));
      expect(adapter.profileWrites.single.data, {
        'csrftoken': 'private-profile-token',
        'checkCode': '',
        'userCompany': '示例单位',
        'userPhone': '13800000001',
        'userEmail': 'student@example.test',
        'userAddress': 'synthetic address',
      });
      expect(result.out + result.err, isNot(contains('student@example.test')));
      expect(result.out + result.err, isNot(contains('synthetic address')));
    });

    test('requires confirmation and valid non-empty JSON before network writes', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      for (final flags in [
        ['network', 'update-profile', '--stdin'],
        ['network', 'update-profile', '--force'],
        [...args, '--cached'],
        [...args, '--email', 'student@example.test'],
      ]) {
        final result = await run(flags, readInputLine: () async {
          fail('Invalid arguments must not read stdin');
        });
        expect(jsonDecode(result.out)['error']['code'], 'usage');
      }
      for (final value in [null, 'not-json', '[]', '{}',
        '{"email":""}', '{"email":"x","unknown":"y"}',
        '{"email":42}',
        '{"phone":"13800000001","email":"student@example.test","address":"synthetic address","company":" "}',
      ]) {
        final result = await command(adapter, reader: () async => value);
        expect(jsonDecode(result.out)['error']['code'], 'usage');
      }
      expect(adapter.paths, isEmpty);
      expect(adapter.profileWrites, isEmpty);
    });

    test('validates identity and token; ambiguous acceptance is not retried', () async {
      await seedAccount();
      final input = () async => '{"phone":"13800000001","email":"student@example.test","address":"synthetic address","company":"示例单位"}';
      final foreign = _CampusNetworkAdapter('2202500002');
      final mismatch = await command(foreign, reader: input);
      expect(jsonDecode(mismatch.out)['error']['code'], 'unavailable');
      expect(foreign.profileWrites, isEmpty);

      final noToken = _CampusNetworkAdapter(own)..profileToken = '';
      final rejectedBeforeWrite = await command(noToken, reader: input);
      expect(jsonDecode(rejectedBeforeWrite.out)['error']['code'], 'network_failed');
      expect(noToken.profileWrites, isEmpty);

      final uncertain = _CampusNetworkAdapter(own)..profileReply = 'not-json';
      final result = await command(uncertain, reader: input);
      expect(jsonDecode(result.out)['error']['code'], 'outcome_unknown');
      expect(uncertain.profileWrites, hasLength(1));
      expect(result.out + result.err, isNot(contains('13800000001')));
    });
  });

  group('network device management', () {
    const own = '2202500001';
    Future<({int code, String out, String err})> command(
      _CampusNetworkAdapter adapter, List<String> args,
    ) => run(['network', ...args], kernelOpener: ({dataDir, account}) async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
      kernel.wxCourseDio.httpClientAdapter = adapter;
      return kernel;
    });

    test('disconnects a selected session once and confirms readback', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      final listed = await command(adapter, ['sessions']);
      final key = jsonDecode(listed.out)['data']['items'].single['key'] as String?;
      expect(key, matches(r'^session_[a-f0-9]{64}$'));
      final result = await command(adapter, ['disconnect', key!, '--force']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['status'], 'confirmed');
      expect(adapter.deviceWrites.single.queryParameters['sessionid'], 'secret-session');
      expect(adapter.deviceWrites.single.followRedirects, isFalse);
      expect(adapter.paths.last, endsWith('/dashboard/getOnlineList'));
      expect(listed.out + result.out + result.err, isNot(contains('secret-session')));
    });

    test('unbinds only a listed device and omits identifiers and token', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      final listed = await command(adapter, ['devices']);
      final key = jsonDecode(listed.out)['data']['items'].single['key'] as String;
      expect(key, matches(r'^device_[a-f0-9]{64}$'));
      final before = adapter.paths.length;
      for (final args in [
        ['unbind', key], ['unbind', key, '--force', '--cached'],
        ['unbind', 'AA:BB:CC:DD:EE:FF', '--force'],
      ]) {
        expect(jsonDecode((await command(adapter, args)).out)['error']['code'], 'usage');
      }
      expect(adapter.paths, hasLength(before));
      final result = await command(adapter, ['unbind', key, '--force']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['status'], 'confirmed');
      expect(adapter.deviceWrites.single.queryParameters, {
        'mac': 'AA:BB:CC:DD:EE:FF', 'ajaxCsrfToken': 'private-device-token',
      });
      expect(adapter.paths.last, endsWith('/service/getMacList'));
      for (final value in ['AA:BB:CC:DD:EE:FF', 'private-device-token']) {
        expect(listed.out + result.out + result.err, isNot(contains(value)));
      }
    });

    test('rejects a reused session id and a foreign verified identity before dispatch', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      final listed = await command(adapter, ['sessions']);
      final key = jsonDecode(listed.out)['data']['items'].single['key'] as String;
      adapter.sessionLoginTime = '2026-11-29 11:00:00';
      final stale = await command(adapter, ['disconnect', key, '--force']);
      expect(jsonDecode(stale.out)['error']['code'], 'unavailable');
      expect(adapter.deviceWrites, isEmpty);
      final foreign = _CampusNetworkAdapter('2202500002');
      final wrong = await command(foreign, ['disconnect', key, '--force']);
      expect(jsonDecode(wrong.out)['error']['code'], 'unavailable');
      expect(jsonDecode(wrong.out)['error']['message'], contains('账号不一致'));
      expect(foreign.deviceWrites, isEmpty);
      expect(foreign.paths.last, endsWith('/dashboard'));
    });

    test('uncertain results do not replay writes or infer success from bad lists', () async {
      await seedAccount();
      for (final adapter in [
        _CampusNetworkAdapter(own)..sessionRemovalTakesEffect = false,
        _CampusNetworkAdapter(own)..malformedSessionReadback = true,
        _CampusNetworkAdapter(own)..disconnectStatus = 302,
        _CampusNetworkAdapter(own)..incompleteDeviceReadback = true,
      ]) {
        final unbind = adapter.incompleteDeviceReadback;
        final listed = await command(adapter, [unbind ? 'devices' : 'sessions']);
        final key = jsonDecode(listed.out)['data']['items'].single['key'] as String;
        adapter.paths.clear();
        final result = await command(adapter, [unbind ? 'unbind' : 'disconnect', key, '--force']);
        expect(jsonDecode(result.out)['error']['code'], 'outcome_unknown', reason: result.out);
        expect(adapter.deviceWrites, hasLength(1));
        expect(adapter.paths.where((path) => path.endsWith('/checkAppAuth')), hasLength(1));
      }
    });
  });

  test(
    'network exposes service logs and package choices without internal fields',
    () async {
      await seedAccount();
      const own = '2202500001';
      Future<void> install() async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = _CampusNetworkAdapter(own);
      }

      await install();
      final stops = await run(['network', 'stop-logs']);
      expect(stops.code, 0, reason: stops.out);
      expect(
        jsonDecode(stops.out)['data']['items'].single['operatedAt'],
        isNotNull,
      );

      await install();
      final reopens = await run(['network', 'reopen-logs']);
      expect(reopens.code, 0, reason: reopens.out);
      expect(jsonDecode(reopens.out)['data']['items'].single.keys, [
        'operatedAt',
      ]);

      await install();
      final packages = await run(['network', 'package-logs']);
      expect(packages.code, 0, reason: packages.out);
      final package = jsonDecode(packages.out)['data']['items'].single;
      expect(package['fromPlan'], '旧套餐');
      expect(package['toPlan'], '新套餐');
      expect(package['state'], '预约中');

      await install();
      final options = await run(['network', 'package-options']);
      expect(options.code, 0, reason: options.out);
      expect(jsonDecode(options.out)['data']['items'].single, {
        'name': '可选套餐',
        'description': '可选说明',
      });
      for (final privateValue in [
        'private-admin',
        'private-stop-memo',
        'private-reopen-memo',
        'private-old',
        'private-new',
        'private-subject',
        'private-package-memo',
        'private-csrf',
        'private-plan-id',
      ]) {
        expect(
          stops.out + reopens.out + packages.out + options.out,
          isNot(contains(privateValue)),
        );
      }
    },
  );

  group('network package reservation', () {
    const own = '2202500001';
    const args = ['network', 'reserve-package', '可选套餐'];

    Future<({int code, String out, String err})> reserve(
      _CampusNetworkAdapter adapter, List<String> flags,
    ) async {
      return run([...args, ...flags], kernelOpener: ({dataDir, account}) async {
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
        kernel.wxCourseDio.httpClientAdapter = adapter;
        return kernel;
      });
    }

    test('requires confirmation and online mode before making requests', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      for (final flags in <List<String>>[[], ['--force=false'], ['--force', '--cached'],
        ['--force', '--no-refresh'], ['--force', '--year', '2026']]) {
        expect((await reserve(adapter, flags)).code, 2);
      }
      expect(adapter.paths, isEmpty);
    });

    test('requires own account, unique current choice, token and baseline', () async {
      await seedAccount();
      final foreign = _CampusNetworkAdapter('2202500002');
      final wrong = await reserve(foreign, ['--force']);
      expect(jsonDecode(wrong.out)['error']['code'], 'unavailable');
      expect(foreign.packageWrites, isEmpty);
      for (final adapter in [
        _CampusNetworkAdapter(own)..packageHtml = '<input name="csrftoken" value="private-csrf">',
        _CampusNetworkAdapter(own)..packageHtml += '<a data-package="other-id">套餐：可选套餐</a>',
        _CampusNetworkAdapter(own)..packageHtml = '<a data-package="private-plan-id">套餐：可选套餐</a>',
        _CampusNetworkAdapter(own)..brokenPackageLog = true,
      ]) {
        final result = await reserve(adapter, ['--force']);
        expect(result.code, isIn([4, 6]), reason: result.out);
        expect(adapter.packageWrites, isEmpty);
      }
    });

    test('writes once and reports only the new matching log', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own)..addsPackageLog = true;
      final result = await reserve(adapter, ['--force', '--verbose']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['toPlan'], '可选套餐');
      expect(adapter.packageWrites.single.data, {
        'csrftoken': 'private-csrf', 'serid': 'private-plan-id',
      });
      expect(adapter.packageWrites.single.followRedirects, isFalse);
      expect(adapter.paths.where((path) => path.endsWith('/service/packageLog')), hasLength(2));
      expect(result.out + result.err, isNot(contains('private-')));
    });

    test('does not count old logs or retry uncertain writes', () async {
      await seedAccount();
      for (final (status, body, code) in [
        (200, '{"state":"success"}', 'outcome_unknown'),
        (302, '用户自助服务系统 <input name="password">', 'outcome_unknown'),
        (200, '{"state":"fail","message":"private-rejection"}', 'network_failed'),
      ]) {
        final adapter = _CampusNetworkAdapter(own)
          ..packageReply = (status: status, body: body)
          ..hasOldMatchingPackageLog = true;
        final result = await reserve(adapter, ['--force', '--verbose']);
        expect(jsonDecode(result.out)['error']['code'], code, reason: result.out);
        expect(adapter.packageWrites, hasLength(1));
        expect(result.out + result.err, isNot(contains('private-')));
      }
    });

    test('a timeout prevents dispatch or reports an uncertain outcome', () async {
      await seedAccount();
      for (final dispatched in [false, true]) {
        final entered = Completer<void>();
        final release = Completer<void>();
        Future<void> pause() {
          entered.complete();
          return release.future;
        }
        final adapter = _CampusNetworkAdapter(own);
        if (dispatched) {
          adapter.afterPackageDispatch = pause;
        } else {
          adapter.beforePackagePage = pause;
        }
        final pending = reserve(adapter, ['--force', '--timeout', '1']);
        try {
          await entered.future.timeout(const Duration(seconds: 3));
          final result = await pending;
          expect(jsonDecode(result.out)['error']['code'],
              dispatched ? 'outcome_unknown' : 'network_failed', reason: result.out);
        } finally {
          release.complete();
        }
        await Future<void>.delayed(Duration.zero);
        expect(adapter.packageWrites, hasLength(dispatched ? 1 : 0));
      }
    });
  });

  group('campus network account status writes', () {
    const own = '2202500001';

    Future<({int code, String out, String err})> execute(
      _CampusNetworkAdapter adapter, List<String> args,
    ) => run(['network', ...args], kernelOpener: ({dataDir, account}) async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
      kernel.wxCourseDio.httpClientAdapter = adapter;
      return kernel;
    });

    test('stops once and confirms the new account status', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own)..useFlagAfterWrite = 0;
      final result = await execute(adapter, ['stop', 'now', '--force', '--verbose']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'action': 'stop', 'mode': 'now', 'status': 'effective', 'active': false,
      });
      final write = adapter.statusWrites.single;
      expect(write.data, {'flag': '1', 'ajaxCsrfToken': 'private-status-token'});
      expect(write.followRedirects, isFalse);
      expect(result.out + result.err, isNot(contains('private-')));
    });

    test('reopens immediately, or reports a scheduled request as accepted only', () async {
      await seedAccount();
      for (final (action, mode, date, path, flag) in [
        ('reopen', 'now', null, 'reOpen', '1'),
        ('reopen', 'scheduled', '2026-11-05', 'reOpen', '2'),
        ('stop', 'scheduled', null, 'stop', '2'),
      ]) {
        final adapter = _CampusNetworkAdapter(own)
          ..useFlag = action == 'stop' ? 1 : 0
          ..useFlagAfterWrite = mode == 'now' ? 1 : null;
        final result = await execute(adapter, [
          action, mode, '--force', if (date != null) ...['--date', date],
        ]);
        expect(result.code, 0, reason: result.out);
        expect(jsonDecode(result.out)['data'], {
          'action': action, 'mode': mode,
          'status': mode == 'now' ? 'effective' : 'accepted',
          if (mode == 'now') 'active': true,
          if (date != null) 'date': date,
        });
        final write = adapter.statusWrites.single;
        expect(write.path, endsWith('/service/$path'));
        expect(write.data, {
          'flag': flag, 'ajaxCsrfToken': 'private-status-token',
          if (date != null) 'date': date,
        });
      }
    });

    test('rejects missing confirmation, offline mode and invalid dates before networking', () async {
      await seedAccount();
      final adapter = _CampusNetworkAdapter(own);
      for (final args in [
        ['stop', 'now'],
        ['stop', 'now', '--force=false'],
        ['stop', 'now', '--force', '--cached'],
        ['stop', 'later', '--force'],
        ['stop', 'scheduled', '--date', '2026-11-05', '--force'],
        ['reopen', 'now', '--date', '2026-11-05', '--force'],
        ['reopen', 'scheduled', '--force'],
        ['reopen', 'scheduled', '--force', '--date', '2026-11-04'],
        ['reopen', 'scheduled', '--force', '--date', '2026-11-31'],
      ]) {
        expect((await execute(adapter, args)).code, 2, reason: args.join(' '));
      }
      expect(adapter.paths, isEmpty);
    });

    test('does not dispatch for foreign accounts, missing tokens or unverified baseline', () async {
      await seedAccount();
      for (final adapter in [
        _CampusNetworkAdapter('2202500002'),
        _CampusNetworkAdapter(own)..useFlag = 0,
        _CampusNetworkAdapter(own)..useFlag = null,
        _CampusNetworkAdapter(own)..statusToken = '',
      ]) {
        final result = await execute(adapter, ['stop', 'now', '--force']);
        expect(result.code, isIn([4, 6]), reason: result.out);
        expect(adapter.statusWrites, isEmpty);
      }
    });

    test('uses explicit refusal and never retries or guesses from an ambiguous reply', () async {
      await seedAccount();
      for (final (mode, status, body, after, code) in [
        ('now', 200, '{"state":"success"}', null, 'outcome_unknown'),
        ('now', 200, '{"state":"success"}', 1, 'outcome_unknown'),
        ('now', 302, '', null, 'outcome_unknown'),
        ('scheduled', 200, '', 0, 'outcome_unknown'),
        ('scheduled', 200, '{"state":"error","message":"private-reply"}', null, 'network_failed'),
      ]) {
        final adapter = _CampusNetworkAdapter(own)
          ..statusReply = (status: status, body: body)
          ..useFlagAfterWrite = after;
        final result = await execute(adapter, ['stop', mode, '--force', '--verbose']);
        expect(jsonDecode(result.out)['error']['code'], code, reason: result.out);
        expect(adapter.statusWrites, hasLength(1));
        expect(adapter.paths.where((path) => path.endsWith('/verifyByWeChat')), hasLength(1));
        expect(result.out + result.err, isNot(contains('private-')));
      }
    });
  });

  test(
    'free-classroom can include rooms without any scheduled classes',
    () async {
      var termOptions = '[{"code":"2025,1","name":"示例上学期"},'
          '{"code":"2026,0","name":"示例当前学期"}]';
      await seedAccount();
      const account = '2202500001';
      final kernel = AppKernel.current!;
      final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await store.write(account, '<REDACTED>');
      final adapter = _SspTestAdapter(
        (request) => switch (request.uri.path) {
          '/KB_ExpTeacherSchedualAction.do' => '3',
          '/kbbp/dykb.GS1.jsp' => '<html>没有检索到记录！</html>',
          '/frame/droplist/getDropLists.action' => switch (
            Uri.splitQueryString(request.data as String)['comboBoxName']
          ) {
            'MsSchoolArea' => '[{"code":"1","name":"蛟桥园校区"}]',
            'Ms_KBBP_FBXQLLJXAP' => termOptions,
            'MsSchoolArea_LF' => '[{"code":"B1","name":"示例教学楼"}]',
            'MsSchoolArea_LF_JS' =>
              '[{"code":"example-room","name":"示例教室101[40]"}]',
            final selector => throw StateError('unexpected selector: $selector'),
          },
          _ => throw StateError('unexpected IMS request: ${request.uri.path}'),
        },
      );
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

      final result = await run([
        'free-classroom',
        '--campus',
        '1',
        '--term',
        '2025,0',
        '--week',
        '2',
        '--json',
      ]);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['teachingWeek'], 2);
      expect(data['classroomSource'], 'report+directory');
      expect(data['classrooms'], 1);
      expect(data['free'].single['room'], '示例教室101');
      expect(data['free'].single['allFree'], isTrue);
      expect(data['allFreeCount'], 1);
      expect(data['periods'], [{'start': 1, 'end': 12}]);
      expect(adapter.requests, 3);

      final prefs = PublicQueryPrefsStore();
      addTearDown(prefs.dispose);
      await prefs.saveBuilding(
        const PublicQueryBuilding(
          campusCode: '1', campusName: '', buildingCode: 'B1', buildingName: '',
        ),
      );
      final periodTerms = <String?>[];
      final periodAdapter = _SspTestAdapter((request) {
        if (request.uri.path.endsWith('SchoolTimetable.show.jsp')) {
          periodTerms.add(Uri.splitQueryString(request.data as String)['sel_xn_xq']);
        }
        return '<html></html>';
      }, setCookie: (_) => 'JSESSIONID=<REDACTED>; Path=/');
      Future<({int code, String out, String err})> withDefaults(
        List<String> args, {
        MyCampus? campus,
      }) => run(
        ['free-classroom', '--use-defaults', '--account', account, ...args, '--json'],
        kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          if (campus != null) await opened.setMyCampusPreference(campus);
          final session = await opened.imsSession(account: account!);
          await session.adopt('<REDACTED>');
          session.dio.httpClientAdapter = adapter;
          opened.schoolCalendarDio.httpClientAdapter = periodAdapter;
          return opened;
        },
      );
      final unset = await withDefaults([]);
      expect(jsonDecode(unset.out)['error']['code'], 'usage');
      expect(adapter.requests, 3, reason: 'do not infer campus from building');

      final defaults = await withDefaults(['--term=2025,0'], campus: MyCampus.jiaoqiao);
      expect(defaults.code, 0, reason: defaults.out);
      final preset = jsonDecode(defaults.out)['data'];
      expect(preset['term']['code'], '2025,0');
      expect(preset['teachingWeek'], 9, reason: 'GUI keeps the current week');
      expect(preset['campus'], '1');
      expect(preset['building'], 'B1');
      expect(preset['classroomSource'], 'report');
      expect(preset['weekdays'], [DateTime.wednesday]);
      expect(preset['periods'], [{'start': 3, 'end': 5}]);
      expect(periodTerms, ['2026-0']);

      final override = await withDefaults(['--campus=1', '--building=', '--periods=8-9']);
      expect(override.code, 0, reason: override.out);
      final explicit = jsonDecode(override.out)['data'];
      expect(explicit['term'], {'code': '2026,0', 'name': '示例当前学期'});
      expect(explicit['building'], isEmpty);
      expect(explicit['classroomSource'], 'report+directory');
      expect(explicit['periods'], [{'start': 8, 'end': 9}]);
      expect(periodTerms, ['2026-0'], reason: 'explicit periods need no timetable');

      termOptions = '[{"code":"2025,1","name":"示例最后发布"}]';
      final fallback = await withDefaults(['--campus=1', '--building=', '--periods=8-9']);
      expect(fallback.code, 0, reason: fallback.out);
      expect(jsonDecode(fallback.out)['data']['term'],
          {'code': '2025,1', 'name': '示例最后发布'});

      termOptions = '[]';
      final before = adapter.requests;
      final unpublished = await withDefaults(['--campus=1', '--building=', '--periods=8-9']);
      expect(jsonDecode(unpublished.out)['error']['code'], 'unavailable');
      expect(adapter.requests - before, 1, reason: 'no report for an unpublished term');
    },
  );

  test('free-classroom rooms searches and groups the live campus directory', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    await AppKernel.instance.setMyCampusPreference(MyCampus.mailu);
    final requestedCampuses = <String>[];
    var campusLookups = 0;
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/frame/droplist/getDropLists.action');
      final form = Uri.splitQueryString(request.data as String);
      if (form['comboBoxName'] == 'MsSchoolArea') {
        campusLookups++;
        return '[{"code":"3","name":"麦庐园校区"}]';
      }
      expect(form['comboBoxName'], 'MsSchoolArea_LF_JS');
      final filters = Uri.splitQueryString(form['paramValue']!);
      expect(filters['lf_m'], isEmpty);
      requestedCampuses.add(filters['xq_m']!);
      return jsonEncode([
        {'code': 'ROOM01', 'name': '示例楼101[40][一般教室]'},
        {'code': 'ROOM02', 'name': '示例楼201[30][公共机房]'},
        {'code': 'ROOM03', 'name': '示例楼201[30][公共机房]'},
        {'code': 'ROOM04', 'name': '示例楼102'},
      ]);
    });
    Future<Map<String, dynamic>> query(List<String> args) async {
      final result = await run(['free-classroom', 'rooms', ...args],
        kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          final session = await kernel.imsSession(account: savedAccount);
          await session.adopt('synthetic-room-directory-session');
          session.dio.httpClientAdapter = adapter;
          return kernel;
        },
      );
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data'] as Map<String, dynamic>;
    }

    final byKind = await query(['--use-defaults', '--query', '机 房']);
    expect(byKind['campus'], '3');
    expect(byKind['count'], 2);
    expect(byKind['rooms'], [
      {
        'code': 'ROOM02', 'name': '示例楼201', 'kind': '公共机房',
        'capacity': 30, 'label': '示例楼201 · 30 座 · 公共机房',
      },
      {
        'code': 'ROOM03', 'name': '示例楼201', 'kind': '公共机房',
        'capacity': 30, 'label': '示例楼201 · 30 座 · 公共机房',
      },
    ]);
    expect(byKind['floorGroups'], [
      {'building': '示例楼', 'floor': 2, 'label': '示例楼 · 2 楼',
       'count': 2, 'roomCodes': ['ROOM02', 'ROOM03']},
    ]);
    final byName = await query(['--use-defaults', '--campus=1', '--query=例楼10']);
    expect(byName['count'], 2);
    expect(byName['floorGroups'].single['floor'], 1);
    expect(byName['rooms'].last['capacity'], 0);
    final noMatch = await query(['--campus=1', '--query=ROOM01']);
    expect(noMatch['rooms'], isEmpty, reason: 'GUI searches labels, not internal codes');
    expect(noMatch['floorGroups'], isEmpty);
    final all = await query(['--campus=1']);
    expect(all['count'], 4);
    expect(requestedCampuses, ['3', '1', '1', '1']);
    expect(campusLookups, 1);
  });

  test('free-classroom rooms rejects incomplete and irrelevant selectors', () async {
    for (final flags in [
      <String>[],
      ['--campus='],
      ['--campus=1', '--query'],
      ['--campus=1', '--building=B1'],
      ['--campus=1', '--term=2026,0'],
      ['--campus=1', '--room=R1'],
      ['--campus=1', '--periods=1-2'],
      ['--campus=1', 'extra'],
    ]) {
      final result = await run(['free-classroom', 'rooms', ...flags]);
      expect(jsonDecode(result.out)['error']['code'], 'usage', reason: flags.join(' '));
    }
  });

  test('free-classroom building hits carry only uniquely matched live room codes', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    final report = File('test/fixtures/public_jsikb_rooms.html').readAsStringSync();
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/KB_ExpTeacherSchedualAction.do':
          return '7';
        case '/frame/droplist/getDropLists.action':
          return jsonEncode([
            {'code': 'ROOM01', 'name': '博雅艺术中心B01[30]'},
            {'code': 'ROOM02', 'name': '蛟北区G301[69]'},
            {'code': 'ROOM03', 'name': '蛟北区G301[69]'},
            {'code': 'UNRELATED', 'name': '其他楼的示例教室101[40]'},
          ]);
        case '/kbbp/dykb.GS1.jsp':
          final filters = Uri.splitQueryString(request.data as String);
          if (filters['hidFJBH'] == 'ROOM01') return '<html>没有检索到记录！</html>';
          expect(filters['selLF'], 'DEMO-BUILDING');
          return report;
        default:
          fail('Unexpected request: ${request.uri.path}');
      }
    });
    Future<Map<String, dynamic>> query(List<String> flags) async {
      final result = await run([
        'free-classroom', '--campus', '1', '--term', '2026,0', '--week', '1', ...flags,
      ], kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        final session = await kernel.imsSession(account: savedAccount);
        await session.adopt('synthetic-free-classroom-session');
        session.dio.httpClientAdapter = adapter;
        return kernel;
      });
      expect(result.code, 0, reason: result.out);
      return (jsonDecode(result.out)['data'] as Map<String, dynamic>);
    }

    final building = await query([
      '--building', 'DEMO-BUILDING', '--weekdays', '5', '--periods', '1-2',
    ]);
    final free = building['free'] as List;
    final identified = free.singleWhere((item) => item['room'] == '博雅艺术中心B01');
    expect(identified['roomCode'], 'ROOM01');
    expect(identified['capacity'], 30);
    expect(free.singleWhere((item) => item['room'] == '蛟北区G301')['roomCode'], isNull);
    expect(free.any((item) => item['room'] == '其他楼的示例教室101'), isFalse);
    final room = await query(['--room', identified['roomCode'] as String]);
    expect(room['room']['code'], 'ROOM01');
  });

  test('free-classroom does not infer availability from unrecognized reports', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    for (final (report, status) in [
      ('<html></html>', 200),
      ('<html><p>服务暂不可用</p></html>', 200),
      ('<html>没有检索到记录！</html>', 502),
    ]) {
      for (final room in [false, true]) {
        var directoryRequests = 0;
        final result = await run([
          'free-classroom', '--campus', '1', '--term', '2026,0',
          if (room) ...['--room', 'ROOM01'],
        ], kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          final session = await kernel.imsSession(account: savedAccount);
          await session.adopt('synthetic-free-classroom-session');
          session.dio.httpClientAdapter = _SspTestAdapter((request) {
            if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
            if (request.uri.path == '/kbbp/dykb.GS1.jsp') return report;
            expect(request.uri.path, '/frame/droplist/getDropLists.action');
            directoryRequests++;
            return '[{"code":"ROOM01","name":"示例教室101[40]"}]';
          }, statusFor: (request) => request.uri.path == '/kbbp/dykb.GS1.jsp' ? status : 200);
          return kernel;
        });
        final envelope = jsonDecode(result.out);
        expect(envelope['ok'], isFalse, reason: result.out);
        expect(envelope['error']['code'], 'network_failed');
        expect(envelope['data'], isNull);
        expect(directoryRequests, room ? 1 : 0);
      }
    }
  });

  test(
    'free-classroom resolves names and GUI-shared aliases to live room codes',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final adapter = _SspTestAdapter((request) => switch (request.uri.path) {
        '/KB_ExpTeacherSchedualAction.do' => '3',
        '/kbbp/dykb.GS1.jsp' => '<html>没有检索到记录！</html>',
        '/frame/droplist/getDropLists.action' =>
          '[{"code":"example-room","name":"示例教室101[40]"}]',
        _ => throw StateError('unexpected IMS request'),
      });
      final aliases = ClassroomAliasStore();
      addTearDown(aliases.dispose);
      await aliases.remember(
        room: const ClassroomInfo(
          code: 'example-room',
          name: '教室旧称',
          capacity: 40,
        ),
        alias: '我的实验室',
        source: classroomAliasUserSource,
      );

      for (final query in ['示例教室101', '我的实验室']) {
        final result = await run(
          [
            'free-classroom',
            '--campus',
            '1',
            '--term',
            '2025,0',
            '--room',
            query,
            '--account',
            account,
            '--json',
          ],
          kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            final session = await opened.imsSession(account: account ?? '');
            await session.adopt('<REDACTED>');
            session.dio.httpClientAdapter = adapter;
            return opened;
          },
        );
        expect(result.code, 0, reason: result.out);
        final data = jsonDecode(result.out)['data'];
        expect(data['mode'], 'by-room');
        expect(data['room']['code'], 'example-room');
        expect(data['room']['name'], '示例教室101');
        expect(data['weeklyLongestFreePeriods'], greaterThan(0));
        expect(
          data['weeklyLongestFreePeriods'],
          (data['weeklyFree'] as List).map((w) => w['periods'] as int)
              .reduce((a, b) => a > b ? a : b),
        );
      }
    },
  );

  test(
    'free-classroom rejects malformed time filters instead of defaulting',
    () async {
      for (final args in <List<String>>[
        ['--week'],
        ['--weekday=abc'],
        ['--weekday=8'],
        ['--weekdays=1,1'],
        ['--weekdays=1,8'],
        ['--weekday=1', '--weekdays=2'],
        ['--period=0'],
        ['--period'],
        ['--use-defaults', '--periods'],
        ['--period=13'],
        ['--periods=1-3,3-4'],
        ['--periods=4-2'],
        ['--periods=0,2'],
        ['--period=2', '--periods=3-4'],
        ['--room=R101', '--building=B1'],
      ]) {
        final result = await run(['free-classroom', '--campus', '1', ...args]);
        expect(
          jsonDecode(result.out)['error']['code'],
          'usage',
          reason: args.join(' '),
        );
      }
    },
  );

  test('free-time validates class count and time filters', () async {
    for (final args in [
      <String>['free-time'],
      <String>['free-time', '--classes', 'A,A', '--campus', '1'],
      <String>['free-time', '--classes', 'A,B,C,D', '--teachers', 'E,F,G'],
      <String>[
        'free-time',
        '--classes',
        'A,B',
        '--campus',
        '1',
        '--week',
        '21',
      ],
      <String>[
        'free-time',
        '--classes',
        'A,B',
        '--campus',
        '1',
        '--min-periods',
        '0',
      ],
    ]) {
      final result = await run(args);
      expect(result.code, 2, reason: args.join(' '));
      expect(
        jsonDecode(result.out)['error']['code'],
        'usage',
        reason: args.join(' '),
      );
    }
  });

  test('free-time accepts a single class with GUI report filters', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await ImsAuthLocalDataSource(
      await kernel.box(imsAuthBoxName),
    ).write(account, 'synthetic-free-time-session');
    final adapter = _SspTestAdapter((request) {
      if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
      expect(request.uri.path, '/kbbp/dykb.GS1.jsp');
      final filters = Uri.splitQueryString(request.data as String);
      expect(filters, containsPair('selBJ', 'CLASS01'));
      expect(filters, containsPair('selXQ', '1'));
      expect(filters, containsPair('selYXB', 'DEPT01'));
      expect(filters, containsPair('selZY', 'MAJOR01'));
      return File('test/fixtures/public_bjkb_class.html').readAsStringSync();
    });
    (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

    final result = await run([
      'free-time',
      '--classes', 'CLASS01',
      '--campus', '1',
      '--department', 'DEPT01',
      '--major', 'MAJOR01',
      '--week', '2',
    ]);

    expect(result.code, 0, reason: result.out + result.err);
    final envelope = jsonDecode(result.out);
    expect(envelope['meta']['source'], 'network');
    expect(envelope['data']['classes'].single, containsPair('kind', 'class'));
    expect(envelope['data']['classes'].single, containsPair('slotCount', 5));
    expect(envelope['data']['free'], isNotEmpty);
    expect(envelope['data']['longestFreePeriods'],
        envelope['data']['free'].first['periods']);
    expect(adapter.requests, 2);
  });

  test('free-time GUI defaults keep the current week with a fallback published term', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName))
        .write(account, 'synthetic-free-time-session');
    final reportTerms = <String?>[];
    var published = '[{"code":"2025,1","name":"示例已发布学期"}]';
    final adapter = _SspTestAdapter((request) {
      if (request.uri.path == '/frame/droplist/getDropLists.action') {
        expect(Uri.splitQueryString(request.data as String)['comboBoxName'],
            'Ms_KBBP_FBXQLLJXAP');
        return published;
      }
      if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
      expect(request.uri.path, '/kbbp/dykb.GS1.jsp');
      reportTerms.add(Uri.splitQueryString(request.data as String)['xnxq']);
      return File('test/fixtures/public_bjkb_class.html').readAsStringSync();
    });
    final args = ['free-time', '--use-defaults', '--classes', 'CLASS01', '--campus', '1'];
    Future<({int code, String out, String err})> query([List<String> flags = const []]) =>
        run([...args, ...flags], kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          final session = await opened.imsSession(account: '2202500001');
          await session.adopt('synthetic-free-time-session');
          session.dio.httpClientAdapter = adapter;
          return opened;
        });
    final result = await query();
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'];
    expect(data['term']['code'], '2025,1');
    expect(data['week'], 9);
    expect(reportTerms, ['2025,1']);

    published = '[]';
    final unpublished = await query();
    expect(jsonDecode(unpublished.out)['error']['code'], 'unavailable');
    expect(reportTerms, hasLength(1));

    final explicit = await query(['--term', '2026,0', '--week', '3']);
    expect(explicit.code, 0, reason: explicit.out + explicit.err);
    expect(jsonDecode(explicit.out)['data']['week'], 3);
    expect(reportTerms, ['2025,1', '2026,0']);
  });

  test('free-time identifies who occupies each period, even with shared codes', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName))
        .write(account, 'synthetic-free-time-session');
    final fixture = File('test/fixtures/public_bjkb_class.html').readAsStringSync();
    (await kernel.imsDio(account: account)).httpClientAdapter = _SspTestAdapter((request) {
      if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
      expect(request.uri.path, '/kbbp/dykb.GS1.jsp');
      final filters = Uri.splitQueryString(request.data as String);
      return filters['selJS'] == 'SHARED'
          ? fixture.replaceFirst('班级：26会计学S2班[80]', '教师：示例教师')
          : fixture.replaceFirst('班级：26会计学S2班[80]', '班级：示例班级');
    });

    final result = await run([
      'free-time', '--classes', 'SHARED', '--teachers', 'SHARED', '--week', '2',
    ]);
    expect(result.code, 0, reason: result.out + result.err);
    final rows = jsonDecode(result.out)['data']['occupancy'] as List;
    final tuesday = rows.singleWhere((row) => row['weekday'] == 2);
    final owners = [
      {'kind': 'class', 'code': 'SHARED', 'name': '示例班级'},
      {'kind': 'teacher', 'code': 'SHARED', 'name': '示例教师'},
    ];
    expect(tuesday['periods'].take(3), [2, 2, 0]);
    expect(tuesday['ownersByPeriod'].take(3), [owners, owners, []]);
  });

  test('free-time keeps known occupancy but does not confirm gaps for unresolved targets', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName))
        .write(account, 'synthetic-free-time-session');
    final adapter = _SspTestAdapter((request) {
      if (request.uri.path == '/KB_ExpTeacherSchedualAction.do') return '7';
      expect(request.uri.path, '/kbbp/dykb.GS1.jsp');
      final code = Uri.splitQueryString(request.data as String)['selBJ'];
      return switch (code) {
        'FAIL' => throw DioException(
            requestOptions: request, type: DioExceptionType.receiveTimeout,
          ),
        'EMPTY' => '<html></html>',
        'CLASS01' => File('test/fixtures/public_bjkb_class.html').readAsStringSync(),
        _ => throw StateError('Unexpected class: $code'),
      };
    });
    (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

    final result = await run([
      'free-time', '--classes', 'FAIL,EMPTY,CLASS01', '--campus', '1', '--week', '2',
    ]);
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'];
    expect(data['complete'], isFalse);
    expect(data['unresolvedTargets'], [
      {'kind': 'class', 'code': 'FAIL', 'status': 'network_failed'},
      {'kind': 'class', 'code': 'EMPTY', 'status': 'no_report'},
    ]);
    expect(data['classes'].single, containsPair('slotCount', 5));
    expect(data['occupancy'], isNotEmpty);
    final tuesday = (data['occupancy'] as List).singleWhere((row) => row['weekday'] == 2);
    expect(tuesday['ownersByPeriod'][0].single, containsPair('code', 'CLASS01'));
    expect(tuesday['ownersByPeriod'][2], isEmpty);
    expect(data['freeCount'], isNull);
    expect(data['longestFreePeriods'], isNull);
    expect(data['free'], isNull);
  });

  test(
    'free-time self cached reads personal schedule without requesting IMS',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      var requests = 0;
      (await kernel.imsDio(
        account: '2202500001',
      )).httpClientAdapter = _SspTestAdapter((_) {
        requests++;
        throw StateError('cached self free-time attempted network');
      });

      final result = await run(['free-time', '--self', '--cached']);

      expect(jsonDecode(result.out)['error']['code'], 'cache_miss');
      await (await kernel.box(scheduleCacheBoxName)).put(
        'schedule|2026|0|2202500001',
        jsonEncode({
          'entries': [
            {
              'courseCode': 'SYNTHETIC',
              'courseName': '合成课程',
              'classTimes': [
                {
                  'startWeek': 1,
                  'endWeek': 18,
                  'startPeriod': 1,
                  'endPeriod': 2,
                  'dayOfWeek': 'monday',
                  'classroom': '合成教室',
                },
              ],
            },
          ],
        }),
      );
      final cached = await run([
        'free-time', '--self', '--cached', '--term', '2026,0',
      ]);
      expect(cached.code, 0, reason: cached.out + cached.err);
      final envelope = jsonDecode(cached.out);
      expect(envelope['meta']['source'], 'cache');
      expect(envelope['data']['classes'].single, containsPair('slotCount', 1));
      expect(requests, 0);
    },
  );

  test(
    'classroom-aliases reads and changes the same persisted table as GUI',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final auth = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await auth.write(account, '<REDACTED>');
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/frame/droplist/getDropLists.action');
        if (request.data.toString().contains('xq_m%3D1')) {
          return '[{"code":"example-room","name":"示例教室101[60][一般教室]"}]';
        }
        expect(request.data.toString(), contains('xq_m%3D3'));
        return '[{"code":"other-room","name":"示例教室101[40][一般教室]"}]';
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;
      final gui = ClassroomAliasStore();
      addTearDown(gui.dispose);
      await gui.remember(
        room: const ClassroomInfo(
          code: 'example-room',
          name: '示例教室101',
          capacity: 40,
        ),
        alias: '旧 教室',
        source: classroomAliasUserSource,
      );

      final list = await run(['classroom-aliases', '--cached']);
      expect(list.code, 0, reason: list.out);
      final saved = jsonDecode(list.out)['data'];
      expect(saved['count'], 2);
      expect(saved['entries'].last['aliasKey'], '旧教室');
      for (final args in [
        ['forget', '旧教室'],
        ['remember', '新教室', '--campus', '1', '--room', 'example-room'],
        ['undo', 'invalid-token'],
      ]) {
        final result = await run(['classroom-aliases', ...args, '--cached']);
        expect(jsonDecode(result.out)['error']['code'], 'usage');
      }
      expect(adapter.requests, 0);

      Future<({int code, String out, String err})> runOnline(
        List<String> args,
      ) async {
        final opened = await AppKernel.open(
          dataDir: tmp.path,
          account: account,
        );
        await (await opened.imsSession(account: account)).adopt('<REDACTED>');
        (await opened.imsDio(account: account)).httpClientAdapter = adapter;
        return run(args);
      }

      Future<ClassroomAliasTable> readAliases() async {
        final opened = await AppKernel.open(dataDir: tmp.path);
        return opened.classroomAliases();
      }

      Future<({int code, String out, String err})> rememberOnline(
        String campus,
      ) => runOnline([
        'classroom-aliases',
        'remember',
        '新 教室',
        '--campus',
        campus,
        '--room',
        'example-room',
      ]);

      final wrongCampus = await rememberOnline('3');
      expect(
        jsonDecode(wrongCampus.out)['error']['code'],
        'usage',
        reason: wrongCampus.out,
      );
      expect((await readAliases()).toJson(), saved['entries']);
      final remembered = await rememberOnline('1');
      expect(remembered.code, 0, reason: remembered.out);
      final entry = jsonDecode(remembered.out)['data']['entry'];
      expect(entry['aliasKey'], '新教室');
      expect(entry['room']['capacity'], 60);
      expect(adapter.requests, 2);

      final reloadedGui = ClassroomAliasStore();
      addTearDown(reloadedGui.dispose);
      await reloadedGui.ensureLoaded();
      expect(reloadedGui.table.resolve('新教室')?.capacity, 60);
      expect(reloadedGui.table.resolve('示例教室101')?.capacity, 60);
      expect(reloadedGui.table.resolve('旧教室')?.code, 'example-room');

      final token = jsonDecode(remembered.out)['data']['undoToken'] as String;
      await reloadedGui.remember(
        room: const ClassroomInfo(code: 'independent-room', name: '示例教室202'),
        alias: '另一间教室',
      );
      final undone = await run(['classroom-aliases', 'undo', token]);
      expect(undone.code, 0, reason: undone.out);
      expect(jsonDecode(undone.out)['data']['status'], 'undone');
      final restored = await readAliases();
      expect(restored.resolve('新教室'), isNull);
      expect(restored.resolve('示例教室101')?.capacity, 40);
      expect(restored.resolve('另一间教室')?.code, 'independent-room');

      final repeated = await run(['classroom-aliases', 'undo', token]);
      expect(repeated.code, 0, reason: repeated.out);
      expect(jsonDecode(repeated.out)['data']['status'], 'conflict');
      final malformed = await run(['classroom-aliases', 'undo', 'v1.invalid!']);
      expect(jsonDecode(malformed.out)['error']['code'], 'usage');

      final next = await rememberOnline('1');
      expect(next.code, 0, reason: next.out);
      final nextToken = jsonDecode(next.out)['data']['undoToken'] as String;
      final unchanged = await rememberOnline('1');
      expect(unchanged.code, 0, reason: unchanged.out);
      expect(jsonDecode(unchanged.out)['data']['undoToken'], isNull);
      final forgotten = await run(['classroom-aliases', 'forget', '新 教室']);
      expect(forgotten.code, 0, reason: forgotten.out);
      expect(jsonDecode(forgotten.out)['data']['changed'], isTrue);
      final conflict = await run(['classroom-aliases', 'undo', nextToken]);
      expect(jsonDecode(conflict.out)['data']['status'], 'conflict');
      final remaining = await readAliases();
      expect(remaining.resolve('新教室'), isNull);
      expect(remaining.resolve('示例教室101')?.capacity, 60);
      expect(remaining.resolve('旧教室')?.code, 'example-room');
      expect(remaining.resolve('另一间教室')?.code, 'independent-room');
      expect(adapter.requests, 4);
    },
  );

  test('timetable account defaults reuse the matched class and its campus', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    final kernel = AppKernel.instance;
    await kernel.setMyCampusPreference(MyCampus.jiaoqiao);
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: savedAccount),
    ).saveStudentInfo(
      const StudentInfoXmlParser().parse('''
        <data><yhxh>$savedAccount</yhxh><rxnj>2025</rxnj><yxb>示例学院</yxb>
        <zymc>示例专业</zymc><bjmc>示例班级</bjmc></data>
      '''),
    );

    var classCampus = '3';
    final selectors = <String>[];
    final comboCampuses = <String?>[];
    final reports = <Map<String, String>>[];
    final adapter = _SspTestAdapter((request) {
      final form = Uri.splitQueryString(request.data as String);
      switch (request.uri.path) {
        case '/frame/droplist/getDropLists.action':
          final selector = form['comboBoxName']!;
          selectors.add(selector);
          return switch (selector) {
            'Ms_KBBP_FBXQLLJXAP' => '[{"code":"2026,0","name":"示例学期"}]',
            'MsSchoolArea' => '[{"code":"1","name":"蛟桥园校区"},'
                '{"code":"3","name":"麦庐园校区"}]',
            'MsYXB' => '[{"code":"05","name":"示例学院"}]',
            'MsYXB_Specialty' => '[{"code":"0901","name":"示例专业"}]',
            _ => fail('Unexpected selector: $selector'),
          };
        case '/taglib/CombBoxServlet.jsp':
          comboCampuses.add(form['xqdm']);
          expect(form['nj'], '2025');
          expect(form['yxb'], '05');
          expect(form['zy'], '0901');
          return form['xqdm'] == classCampus
              ? '<data><info><value>CLASS01</value><name>示例班级</name></info></data>'
              : '<data><info><value>CLASS02</value><name>另一示例班级</name></info></data>';
        case '/KB_ExpTeacherSchedualAction.do':
          return '7';
        case '/kbbp/dykb.GS1.jsp':
          reports.add(form);
          return File('test/fixtures/public_bjkb_class.html').readAsStringSync();
        default:
          fail('Unexpected public query request: ${request.uri.path}');
      }
    });
    Future<Map<String, dynamic>> query(List<String> flags, {bool candidates = false}) async {
      selectors.clear();
      comboCampuses.clear();
      reports.clear();
      final result = await run([
        if (candidates) ...['public-options', 'classes'] else 'timetable',
        '--account-defaults', ...flags,
      ], kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        final session = await opened.imsSession(account: savedAccount);
        await session.adopt('synthetic-public-query-session');
        session.dio.httpClientAdapter = adapter;
        return opened;
      });
      return jsonDecode(result.out) as Map<String, dynamic>;
    }

    final automatic = await query([]);
    expect(automatic['ok'], isTrue, reason: '$automatic');
    expect(automatic['data']['filters'], {
      'campus': '3', 'department': '05', 'major': '0901',
      'class': 'CLASS01', 'grade': '2025',
    });
    expect(reports.single, containsPair('hidBJDM', 'CLASS01'));
    expect(reports.single, containsPair('hidXQ', '3'));
    expect(selectors.first, 'Ms_KBBP_FBXQLLJXAP');

    final candidates = await query([], candidates: true);
    expect(candidates['ok'], isTrue, reason: '$candidates');
    expect(candidates['data']['filters'], {
      'campus': '1', 'department': '05', 'major': '0901', 'grade': '2025',
    });
    expect(candidates['data']['items'].single['code'], 'CLASS02');
    expect(comboCampuses, ['1'], reason: 'candidate mode must not look for my class across campuses');
    expect(reports, isEmpty, reason: 'listing must not select a class or run its report');

    final manual = await query(['--campus', '1', '--term', '2026,0']);
    expect(manual['ok'], isTrue, reason: '$manual');
    expect(selectors, isEmpty);
    expect(reports.single, containsPair('hidXQ', '1'));
    expect(reports.single, containsPair('hidBJDM', ''));

    final room = await query(['--kind', 'classroom', '--room', 'ROOM01']);
    expect(room['ok'], isTrue, reason: '$room');
    expect(room['data']['filters'], {'campus': '3', 'room': 'ROOM01'});
    expect(reports.single, containsPair('hidFJBH', 'ROOM01'));

    classCampus = '';
    final unscopedMatch = await query([]);
    expect(unscopedMatch['ok'], isTrue, reason: '$unscopedMatch');
    expect(reports.single, containsPair('hidXQ', ''));
    expect(reports.single, containsPair('hidBJDM', 'CLASS01'));

    classCampus = 'missing';
    final missing = await query([]);
    expect(missing['error']['code'], 'unavailable');
    expect(reports, isEmpty, reason: 'must not downgrade to a campus/college report');
  });

  test('public query GUI defaults use only published terms when needed', () async {
    const savedAccount = '2202500001';
    await seedAccount(cardNumber: savedAccount);
    var published = '[{"code":"2025,1","name":"示例历史学期"},'
        '{"code":"2026,0","name":"示例当前学期"}]';
    final requests = <String>[];
    final adapter = _SspTestAdapter((request) {
      final form = Uri.splitQueryString(request.data as String);
      switch (request.uri.path) {
        case '/frame/droplist/getDropLists.action':
          final selector = form['comboBoxName']!;
          requests.add(selector);
          return switch (selector) {
            'Ms_KBBP_FBXQLLJXAP' => published,
            'MsSchoolArea' || 'MsYXB' || 'MsYXB_Specialty' ||
                'MsSchoolArea_LF_JS' => '[]',
            _ => fail('Unexpected selector: $selector'),
          };
        case '/KB_ExpTeacherSchedualAction.do':
          requests.add('pkts');
          return '7';
        case '/kbbp/dykb.GS1.jsp':
          requests.add('report:${form['xnxq']}');
          return File('test/fixtures/public_bjkb_class.html').readAsStringSync();
        case '/taglib/CombBoxServlet.jsp':
          requests.add('combo:${form['xn']},${form['xq_m']}');
          return '<data><info><value>CLASS01</value><name>示例候选</name></info></data>';
        default:
          fail('Unexpected public query request: ${request.uri.path}');
      }
    });
    Future<Map<String, dynamic>> query(List<String> args) async {
      requests.clear();
      final result = await run(args, kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        final session = await kernel.imsSession(account: savedAccount);
        await session.adopt('synthetic-public-query-session');
        session.dio.httpClientAdapter = adapter;
        return kernel;
      });
      return jsonDecode(result.out) as Map<String, dynamic>;
    }

    const timetable = ['timetable', '--class', 'CLASS01'];
    const classes = ['public-options', 'classes'];
    const listTerms = 'Ms_KBBP_FBXQLLJXAP';
    final current = await query([...timetable, '--use-defaults']);
    expect(current['data'], isNotNull, reason: '$current; requests: $requests');
    expect(current['data']['term'], {'code': '2026,0', 'name': '示例当前学期'});
    final cells = current['data']['timetables'][0]['cells'] as List;
    final firstCell = cells.first;
    expect(firstCell['periodIndex'], 1);
    expect(firstCell['primaryText'], '会计学原理');
    expect(firstCell['parts'], containsAllInOrder(['会计学原理', '4', '[2-17]周', '1-2节']));
    expect(requests, [listTerms, 'pkts', 'report:2026,0']);

    for (final kind in ['klass', 'SB03']) {
      final explicitKind = await query([...timetable, '--kind', kind]);
      expect(explicitKind['data']['kind'], 'klass');
      expect(requests, ['pkts', 'report:2026,0']);
    }

    published = '[{"code":"2025,1","name":"示例历史学期"}]';
    final fallback = await query([...timetable, '--use-defaults']);
    expect(fallback['data']['term']['code'], '2025,1');
    expect(requests, [listTerms, 'pkts', 'report:2025,1']);

    for (final selector in ['classes', 'teachers', 'courses']) {
      final options = await query(['public-options', selector, '--use-defaults']);
      expect(options['data']['count'], 1);
      expect(options['data']['term'], {'code': '2025,1', 'name': '示例历史学期'});
      expect(requests, [listTerms, 'combo:2025,1']);
    }

    published = '[]';
    for (final args in [timetable, classes]) {
      final unavailable = await query([...args, '--use-defaults']);
      expect(unavailable['error']['code'], 'unavailable');
      expect(requests, [listTerms]);

      final explicit = await query([...args, '--use-defaults', '--term', '2024-0']);
      expect(explicit['data']['term']['code'], '2024,0');
      expect(requests, args == timetable ? ['pkts', 'report:2024,0'] : ['combo:2024,0']);

      final legacy = await query(args);
      expect(legacy['data'], isNotNull);
      expect(requests, args == timetable ? ['pkts', 'report:2026,0'] : ['combo:2026,0']);
    }

    for (final (selector, request, flags) in [
      ('campuses', 'MsSchoolArea', <String>[]),
      ('colleges', 'MsYXB', ['--year', '2024']),
      ('majors', 'MsYXB_Specialty', ['--college', '05']),
      ('classrooms', 'MsSchoolArea_LF_JS', ['--campus', '1']),
    ]) {
      final options = await query(['public-options', selector, '--use-defaults', ...flags]);
      expect(options['data']['items'], isEmpty);
      expect(options['data'], isNot(contains('term')));
      expect(requests, [request]);
    }
  });

  test(
    'public-options exposes GUI selector candidates through shared service',
    () async {
      const savedAccount = '2202500001';
      await seedAccount(cardNumber: savedAccount);
      final seen = <RequestOptions>[];
      final adapter = _SspTestAdapter((request) {
        seen.add(request);
        if (request.uri.path == '/taglib/CombBoxServlet.jsp') {
          return '<data>'
              '<info><value>CLASS01</value><name>[DISPLAY01]示例班级</name></info>'
              '<info><value>CLASS02</value><name>示例班级二</name></info>'
              '<info><value>CLASS03</value><name>另一个班级</name></info>'
              '</data>';
        }
        throw StateError('unexpected selector request');
      });
      Future<({int code, String out, String err})> queryOptions(List<String> args) =>
          run(args, kernelOpener: ({dataDir, account}) async {
            final kernel = await opener()(dataDir: dataDir, account: account);
            final session = await kernel.imsSession(account: savedAccount);
            await session.adopt('synthetic-public-options-session');
            session.dio.httpClientAdapter = adapter;
            return kernel;
          });

      const scope = [
        'public-options',
        'classes',
        '--term',
        '2026,0',
        '--campus',
        '1',
        '--department',
        '05',
        '--major',
        '0901',
        '--grade',
        '2024',
      ];
      final classes = await queryOptions(scope);
      expect(classes.code, 0, reason: classes.out);
      final allItems = jsonDecode(classes.out)['data']['items'] as List;
      expect(allItems.map((item) => item['code']), ['CLASS01', 'CLASS02', 'CLASS03']);
      final classItem = allItems.first;
      expect(classItem['code'], 'CLASS01');
      expect(classItem['displayName'], '示例班级');
      final combo = seen.last;
      expect(combo.data, contains('className=kbbp_dykb_SpecialClassComb'));
      expect(combo.data, contains('nj=2024'));
      expect(combo.data, contains('yxb=05'));
      expect(combo.data, contains('zy=0901'));
      expect(combo.data, contains('xqdm=1'));

      for (final (query, expected) in [
        (' 示例班级 ', ['CLASS01', 'CLASS02']),
        (' clASS02 ', ['CLASS02']),
        ('display01', ['CLASS01']),
        ('示例 班级', <String>[]),
        (' ', ['CLASS01', 'CLASS02', 'CLASS03']),
      ]) {
        final result = await queryOptions([...scope, '--query', query]);
        expect(result.code, 0, reason: result.out);
        final data = jsonDecode(result.out)['data'];
        expect(data['count'], expected.length, reason: query);
        expect((data['items'] as List).map((item) => item['code']), expected);
        expect(seen.last.data, combo.data, reason: 'search does not widen the query');
      }
    },
  );

  test(
    'course-selection drop confirms the target against a fresh result',
    () async {
      const savedAccount = '2202500001';
      const term = '2026-2027学年第一学期';
      await seedAccount(cardNumber: savedAccount);
      var dropped = false;
      var replyLost = false;
      var reportBroken = false;
      var preflightReportBroken = false;
      var duplicateTarget = false;
      var dropWrongCourse = false;
      var writes = 0;
      const target = '<tr><td>[DEMO101]示例课程</td><td>DEMO101-001</td></tr>';
      const other = '<tr><td>[DEMO102]另一门示例课程</td><td>DEMO102-001</td></tr>';
      final adapter = _SspTestAdapter((request) {
        switch (request.uri.path) {
          case '/jw/common/getWsxkTimeRange.action':
            return jsonEncode({
              'status': '200',
              'result': {
                'xh': 'synthetic-student', 'xn': '2026', 'xqM': '0',
                'isValidTimerange': '1', 'xnxqDesc': term,
              },
            });
          case '/student/wsxk.zxjg.jsp':
            if (preflightReportBroken || (dropped && reportBroken)) {
              return '<p>教务暂不可用</p>';
            }
            final rows = [
              if (!dropped || dropWrongCourse) target,
              if (duplicateTarget) target,
              if (!dropped || !dropWrongCourse) other,
            ];
            return '''<meta charset="utf-8">
<p>学年学期：$term 选课总门数：${rows.length}</p>
<table id="reportArea">${rows.join()}</table>''';
          case '/STU_ElectCourseResultAction.do':
            writes++;
            expect(dropped, isFalse, reason: 'must not resend the write');
            expect(Uri.splitQueryString(request.data as String)['items'],
                'DEMO101-001|');
            dropped = true;
            if (replyLost) throw const SocketException('response lost');
            return '{"status":"200","message":"received"}';
          default:
            fail('Unexpected course selection request: ${request.uri.path}');
        }
      });

      Future<({int code, String out, String err})> drop({
        String name = '示例课程',
        String label = term,
        bool force = true,
        bool preview = false,
      }) => HttpOverrides.runZoned(
        () => run([
          'course-selection', preview ? 'drop-preview' : 'drop',
          '--item-code', 'DEMO101-001', '--course-name', name,
          if (!preview) ...['--term', label], if (force) '--force',
        ], kernelOpener: ({dataDir, account}) async {
          final kernel = await AppKernel.open(
            dataDir: dataDir ?? tmp.path,
            account: account,
          );
          final session = await kernel.imsSession(account: savedAccount);
          await session.adopt('synthetic-course-selection-session');
          session.dio.httpClientAdapter = adapter;
          return kernel;
        }),
        createHttpClient: (_) => fail('drop must use only the synthetic adapter'),
      );

      final preview = await drop(preview: true, force: false);
      expect(preview.code, 0, reason: preview.out);
      final previewData = jsonDecode(preview.out)['data'];
      expect(previewData['termLabel'], term);
      expect(previewData['course']['name'], '示例课程');
      expect(previewData['course']['itemCode'], 'DEMO101-001');
      expect(previewData['writeAttempted'], isFalse);
      expect((await drop(preview: true)).code, CliErrorCode.usage.exitCode);
      expect((await drop(preview: true, force: false, name: '另一门示例课程')).code,
          CliErrorCode.unavailable.exitCode);
      duplicateTarget = true;
      expect((await drop(preview: true, force: false)).code, CliErrorCode.unavailable.exitCode);
      duplicateTarget = false;
      preflightReportBroken = true;
      expect((await drop(preview: true, force: false)).code, CliErrorCode.network.exitCode);
      preflightReportBroken = false;
      expect(writes, 0);

      expect((await drop(force: false)).code, CliErrorCode.usage.exitCode);
      expect((await drop(name: '另一门示例课程')).code, CliErrorCode.unavailable.exitCode);
      expect((await drop(label: '2026-2027学年第二学期')).code, CliErrorCode.unavailable.exitCode);
      duplicateTarget = true;
      expect((await drop()).code, CliErrorCode.unavailable.exitCode);
      duplicateTarget = false;
      expect(writes, 0);

      replyLost = true;
      final result = await drop();
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['verdict'], 'confirmed');
      expect(dropped, isTrue);
      expect((await drop()).code, CliErrorCode.unavailable.exitCode);
      expect(writes, 1);

      replyLost = false;
      dropped = false;
      reportBroken = true;
      final unknown = await drop();
      expect(unknown.code, CliErrorCode.outcomeUnknown.exitCode);
      expect(jsonDecode(unknown.out)['error']['code'], 'outcome_unknown');
      expect(writes, 2);

      dropped = false;
      reportBroken = false;
      dropWrongCourse = true;
      final wrong = await drop();
      expect(wrong.code, CliErrorCode.outcomeUnknown.exitCode);
      final details = jsonDecode(wrong.out)['error']['details'] as Map;
      expect(details['verdict'], 'wrongCourseDropped');
      expect(details['extraDroppedNames'], ['另一门示例课程']);
      expect(writes, 3);
    },
  );

  test('course-selection submit confirms the exact teaching section', () async {
    const account = '2202500001';
    const serial = '201600000000';
    const term = '2026-2027学年第一学期';
    await seedAccount(cardNumber: account);
    final student = StudentInfoLocalDataSource(
      await AppKernel.instance.accountBox('studentInfo', account: account),
    );
    await student.saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><yhxh>$account</yhxh><xh>$serial</xh><bz>0000000</bz></data>',
    ));

    var writes = 0;
    var selectedClass = '';
    var echoClass = 'DEMO101-001';
    var allowed = true;
    var lostReceipt = true;
    var preflights = 0;
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/jw/common/getWsxkTimeRange.action':
          return jsonEncode({'status': '200', 'result': {
            'xh': 'synthetic-template-id', 'xn': '2026', 'xqM': '0',
            'xnxqDesc': term, 'lcid': 'synthetic-round',
            'isValidTimerange': '1', 'kcfw': 'zxbnj',
          }});
        case '/taglib/DataTable.jsp':
          expect(request.data.toString(), contains(serial));
          return switch (request.uri.queryParameters['tableId']) {
            '2568' => '''<meta charset="utf-8"><table><tr id="tr0">
<td name="kc">[DEMO101]示例课程</td><td name="kcdm">D101</td><td name="xf">3.0</td>
</tr></table>''',
            '6142' => '''<meta charset="utf-8"><table><tr id="tr0">
<td name="skbjdm">DEMO101-001</td><td name="skbjmc">示例教学班</td>
<td name="skbzdm">DEMO101-011</td><td name="xqdm">3</td></tr></table>''',
            _ => fail('Unexpected synthetic table: ${request.uri}'),
          };
        case '/jw/common/isSelectableSkbjdm.action':
          preflights++;
          expect(Uri.splitQueryString(request.data as String)['xh'], serial);
          return allowed ? '{"status":"200"}' : '{"status":"500"}';
        case '/student/wsxk.zxjg.jsp':
          final row = selectedClass.isEmpty ? '' : '<tr><td>[DEMO101]示例课程</td>'
              '<td>$selectedClass</td><td>选中</td><td>DEMO101-011</td></tr>';
          return '<meta charset="utf-8"><p>学年学期：$term '
              '选课总门数：${row.isEmpty ? 0 : 1}</p><table id="reportArea">$row</table>';
        case '/frame/homepage':
          return request.uri.queryParameters['method'] == 'getTempDeskey'
              ? '12345678' : '2026-09-02 09:00:00';
        case '/jw/common/saveElectiveCourse.action':
          writes++;
          selectedClass = echoClass;
          if (lostReceipt) throw const SocketException('response lost');
          return '{"status":"200"}';
        default:
          fail('Unexpected course selection request: ${request.uri.path}');
      }
    }, encode: (request, body) => switch (request.uri.path) {
      '/taglib/DataTable.jsp' || '/student/wsxk.zxjg.jsp' => gbk.encode(body),
      _ => utf8.encode(body),
    });

    Future<({int code, String out, String err})> submit({
      bool force = true,
      bool preview = false,
      String classCode = 'DEMO101-001',
    }) =>
        HttpOverrides.runZoned(
          () => run([
            'course-selection', preview ? 'submit-preview' : 'submit', '--internal-code', 'D101',
            '--course-code', 'DEMO101', '--course-name', '示例课程',
            '--class-code', classCode, '--term', term, '--buy-book', 'false',
            if (force) '--force',
          ], kernelOpener: ({dataDir, account}) async {
            final kernel = await AppKernel.open(dataDir: dataDir ?? tmp.path, account: account);
            final session = await kernel.imsSession(account: '2202500001');
            await session.adopt('synthetic-course-selection-session');
            session.dio.httpClientAdapter = adapter;
            return kernel;
          }),
          createHttpClient: (_) => fail('submit must use only the synthetic adapter'),
        );

    expect((await submit(force: false)).code, CliErrorCode.usage.exitCode);
    allowed = false;
    final preview = await submit(preview: true, force: false);
    expect(preview.code, 0, reason: preview.out);
    final data = jsonDecode(preview.out)['data'];
    expect(data['course']['name'], '示例课程');
    expect(data['section']['classCode'], 'DEMO101-001');
    expect(data['term'], term);
    expect(data['options']['buyBook'], isFalse);
    expect(data['writeAttempted'], isFalse);
    expect(preview.out, isNot(contains('synthetic-round')));
    expect(preview.out, isNot(contains(serial)));
    expect((await submit(preview: true, force: false, classCode: 'DEMO101-002')).code,
        CliErrorCode.unavailable.exitCode);
    expect((await submit(preview: true)).code, CliErrorCode.usage.exitCode);
    expect(preflights, 0);
    expect(writes, 0);

    expect((await submit()).code, CliErrorCode.unavailable.exitCode);
    expect(preflights, 1);
    expect(writes, 0);
    allowed = true;
    final success = await submit();
    expect(success.code, 0, reason: success.out);
    expect(jsonDecode(success.out)['data']['classCode'], 'DEMO101-001');
    expect(writes, 1);
    final existing = await submit();
    expect(existing.code, CliErrorCode.unavailable.exitCode);
    expect(writes, 1);
    selectedClass = '';
    echoClass = 'DEMO101-002';
    lostReceipt = false;
    final wrong = await submit();
    expect(wrong.code, CliErrorCode.outcomeUnknown.exitCode, reason: wrong.out);
    expect(writes, 2);
  });

  test(
    'course-selection reads the current-term result as structured data',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await store.write(account, 'synthetic-course-selection-session');
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/student/wsxk.zxjg.jsp');
        expect(request.uri.queryParameters['menucode'], 'S2020302');
        return '''<html><head><meta charset="utf-8"></head><body>
<p>学年学期：2026-2027学年第一学期 学分上限：26 选课总学分数：2.5 选课总门数：1</p>
<p>姓名：同学甲</p>
<table><tr><td>已选</td><td>2.5</td><td>0</td></tr></table>
<table id="reportArea"><tr><td>[EX001]示例课程</td><td>2.5</td><td>教师甲</td>
<td>EX001-01</td><td>选中</td></tr></table></body></html>''';
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

      final result = await run(['course-selection', 'result', '--json']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data['termLabel'], '2026-2027学年第一学期');
      expect(data['creditLimit'], 26.0);
      expect(data['remainingCredits'], 23.5);
      expect(data['totalCredits'], 2.5);
      expect(data['totalCount'], 1);
      expect(data['categoryCredits'], {'已选': 2.5});
      final course = (data['courses'] as List).single as Map;
      expect(course['courseCode'], 'EX001');
      expect(course['name'], '示例课程');
      expect(course['credits'], 2.5);
      expect(course.containsKey('cells'), isFalse);
      expect(result.out, isNot(contains('synthetic-course-selection-session')));
      expect(result.out, isNot(contains('同学甲')));
      expect(result.err, isEmpty);
      expect(adapter.requests, 1);
    },
  );

  test(
    'course-selection reads cancelled courses without raw report cells',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await store.write(account, 'synthetic-course-selection-session');
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/student/wsxk.qxbxkc.jsp');
        expect(request.method, 'GET');
        return '''<html><head><meta charset="utf-8"></head><body>
<table><tr><td>[EX002]示例取消课程</td><td>1.5</td><td>教师乙</td>
<td>EX002-01</td><td>人数不足</td><td>内部备注</td></tr></table></body></html>''';
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

      final result = await run(['course-selection', 'cancelled']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data['count'], 1);
      final course = (data['courses'] as List).single as Map;
      expect(course['courseCode'], 'EX002');
      expect(course['name'], '示例取消课程');
      expect(course['reason'], '人数不足');
      expect(result.out, isNot(contains('内部备注')));
      expect(adapter.requests, 1);
    },
  );

  test(
    'course-selection exposes safe read-only session and filter metadata',
    () async {
      const account = '2202500001';
      const privateStudentId = 'synthetic-private-student-id';
      await seedAccount(cardNumber: account);
      final adapter = _SspTestAdapter((request) {
        switch (request.uri.path) {
          case '/jw/common/getWsxkTimeRange.action':
            if (request.uri.queryParameters['xktype'] == '88') {
              return jsonEncode({
                'status': '500',
                'message': 'private-upstream-diagnostic',
              });
            }
            return jsonEncode({
              'status': '200',
              'result': jsonEncode({
                'xh': privateStudentId,
                'xn': '2026',
                'xqM': '0',
                'xnxqDesc': '2026-2027学年第一学期',
                'lcmc': '示例第一轮',
                'lcid': 'private-round-token',
                'qssj': '2026-09-01 09:00',
                'jssj': '2026-09-03 17:00',
                'isValidTimerange': '1',
                'isValidRxksj': '1',
                'rxksjqs': '09:00',
                'rxksjjs': '17:00',
                'nj': '2025',
                'zydm': 'DEMO',
                'zymc': '示例专业',
                'kcfw': 'zxbnj,zxggrx,fx,zxknj',
                'kcfwmc': '本年级,,辅修',
              }),
            });
          case '/jw/common/getSelectLessonScoreKcsInfo.action':
            expect(request.uri.queryParameters['xh'], privateStudentId);
            return jsonEncode({
              'status': '200',
              'result': jsonEncode({
                'zdxf': '25.5',
                'zdms': '10',
                'yxxf': '12.0',
                'yxms': '4',
                'zxf': '26',
                'zms': '10',
                'feetotal': '示例费用说明',
              }),
            });
          case '/frame/droplist/getDropLists.action':
            return jsonEncode([
              {'code': 'zxbnj', 'name': '本年级'},
              {'code': 'fx', 'name': '辅修'},
            ]);
          case '/taglib/DroplistControl.jsp':
            expect(request.uri.queryParameters['xh'], privateStudentId);
            return '<root><item><key>2025|DEMO</key><value>2025|示例专业</value></item></root>';
          default:
            fail('Unexpected course-selection endpoint: ${request.uri}');
        }
      });
      Future<({int code, String out, String err})> runWithAdapter(
        List<String> args,
      ) async {
        final kernel = await AppKernel.open(
          dataDir: tmp.path,
          account: account,
        );
        await (await kernel.imsSession(
          account: account,
        )).adopt('synthetic-course-selection-session');
        (await kernel.imsDio(account: account)).httpClientAdapter = adapter;
        return run(args);
      }

      final sessionResult = await runWithAdapter([
        'course-selection',
        'session',
      ]);
      expect(sessionResult.code, 0, reason: sessionResult.out);
      final sessionEnvelope = jsonDecode(sessionResult.out) as Map;
      expect(sessionEnvelope['data']['round'], '示例第一轮');
      expect(sessionEnvelope['data']['window']['label'],
          '2026-09-01 09:00 → 2026-09-03 17:00');
      expect(sessionEnvelope['data']['window']['dailyLabel'], '09:00 → 17:00');
      expect(sessionEnvelope['data']['scopeLabel'], '本年级,,辅修');
      final sessionScopes = [
        {'code': 'zxbnj', 'name': '本年级'},
        {'code': 'zxggrx', 'name': 'zxggrx'},
        {'code': 'fx', 'name': '辅修'},
        {'code': 'zxknj', 'name': 'zxknj'},
      ];
      expect(sessionEnvelope['data']['scopeOptions'], sessionScopes);
      expect(sessionResult.out, isNot(contains(privateStudentId)));
      expect(sessionResult.out, isNot(contains('private-round-token')));

      final unavailable = await runWithAdapter([
        'course-selection', 'session', '--channel', 'cross-grade',
      ]);
      expect(unavailable.code, 0, reason: unavailable.out);
      expect(jsonDecode(unavailable.out)['data']['ok'], false);
      expect(jsonDecode(unavailable.out)['data']['unavailableReason'],
          'session_not_available');
      expect(unavailable.out, isNot(contains('private-upstream-diagnostic')));

      final quotaResult = await runWithAdapter(['course-selection', 'quota']);
      expect(quotaResult.code, 0, reason: quotaResult.out);
      final quota = jsonDecode(quotaResult.out)['data'];
      expect(quota['usedCredits'], 12.0);
      expect(quota['totalCredits'], 26.0);
      expect(quota['creditSummary'], {
        'selectedCredits': 12.0,
        'requiredCredits': 25.5,
        'progress': closeTo(12 / 25.5, 1e-9),
      });
      expect(quotaResult.out, isNot(contains(privateStudentId)));

      final scopesResult = await runWithAdapter(['course-selection', 'scopes']);
      expect(jsonDecode(scopesResult.out)['data'], {
        'options': sessionScopes,
        'source': 'session',
      });
      final dropdownResult = await runWithAdapter([
        'course-selection', 'scopes', '--channel', 'cross-grade',
      ]);
      expect(jsonDecode(dropdownResult.out)['data']['source'], 'dropdown');
      expect(jsonDecode(dropdownResult.out)['data']['options'], [
        {'code': 'zxbnj', 'name': '本年级'},
        {'code': 'fx', 'name': '辅修'},
      ]);
      final departmentsResult = await runWithAdapter([
        'course-selection',
        'departments',
      ]);
      expect(departmentsResult.code, 0, reason: departmentsResult.out);
      final majorsResult = await runWithAdapter([
        'course-selection',
        'grade-majors',
        '--scope',
        'zxknj',
        '--department',
        'DEMO',
      ]);
      expect(majorsResult.code, 0, reason: majorsResult.out);
      expect(jsonDecode(majorsResult.out)['data']['options'], [
        {'code': '2025|DEMO', 'name': '2025|示例专业'},
      ]);
      expect(majorsResult.out, isNot(contains(privateStudentId)));
    },
  );

  test(
    'course-selection exposes optional courses and sections as safe read-only data',
    () async {
      const account = '2202500001';
      const privateStudentId = 'synthetic-selection-private-id';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final sessionStore = ImsAuthLocalDataSource(
        await kernel.box(imsAuthBoxName),
      );
      await sessionStore.write(account, 'synthetic-course-selection-session');
      final requests = <RequestOptions>[];
      final adapter = _SspTestAdapter((request) {
        requests.add(request);
        if (request.uri.path == '/jw/common/getWsxkTimeRange.action') {
          return jsonEncode({
            'status': '200',
            'result': jsonEncode({
              'xh': privateStudentId,
              'xn': '2026',
              'xqM': '0',
              'xnxqDesc': '2026-2027学年第一学期',
              'lcmc': '示例第一轮',
              'lcid': 'private-selection-round',
              'qssj': '2026-09-01 09:00',
              'jssj': '2026-09-03 17:00',
              'isValidTimerange': '1',
              'isValidRxksj': '1',
              'nj': '2025',
              'zydm': 'DEMO',
              'zymc': '示例专业',
              'kcfw': 'zxbnj,zxknj',
              'kcfwmc': '本年级,跨学期',
            }),
          });
        }
        if (request.uri.path == '/taglib/DroplistControl.jsp') {
          if (request.uri.queryParameters['kcfw'] == 'zxknj') {
            return '<root></root>';
          }
          return '<root><item><key>2025|DEMO</key><value>2025|示例专业</value></item></root>';
        }
        if (request.uri.path == '/taglib/DataTable.jsp') {
          if (request.uri.queryParameters['tableId'] == '6033') {
            return '<table><tbody id="sdTable_tbody">'
                '<tr><td>1</td><td>2025美育选修2学分</td><td>2</td></tr>'
                '<tr><td>2</td><td>合计</td><td>2</td></tr></tbody></table>';
          }
          expect(request.uri.queryParameters['tableId'], anyOf('2568', '6142'));
          if (request.uri.queryParameters['tableId'] == '2568') {
            expect(request.data.toString(), contains('kcfw=zxbnj'));
            expect(request.data.toString(), contains('xwxmkc=on'));
            expect(request.data.toString(), contains('njzy=2025%7CDEMO'));
            return File(
              'test/fixtures/course_selection_optional.html',
            ).readAsStringSync();
          }
          expect(request.uri.queryParameters['kcdm'], '000160');
          expect(
            request.data.toString(),
            contains('electiveCourseForm.kcdm=000160'),
          );
          return File(
            'test/fixtures/course_selection_sections.html',
          ).readAsStringSync();
        }
        if (request.uri.path == '/student/xscj.stuckcj_data10421.jsp') {
          return '<html>没有检索到记录！</html>';
        }
        fail('Unexpected course-selection endpoint: ${request.uri}');
      });
      Future<({int code, String out, String err})> runWithAdapter(
        List<String> args,
      ) async {
        final opened = await AppKernel.open(
          dataDir: tmp.path,
          account: account,
        );
        await (await opened.imsSession(
          account: account,
        )).adopt('synthetic-course-selection-session');
        (await opened.imsDio(account: account)).httpClientAdapter = adapter;
        return run(args);
      }

      final optional = await runWithAdapter([
        'course-selection',
        'optional',
        '--category-key',
        '2302_04',
        '--attribute',
        '理论课',
      ]);
      expect(optional.code, 0, reason: '${optional.out} ${optional.err}');
      final optionalData =
          jsonDecode(optional.out)['data'] as Map<String, dynamic>;
      expect(optionalData['scope'], 'zxbnj');
      expect(optionalData['njzy'], '2025|DEMO');
      expect(optionalData['onlyWithVacancy'], isTrue);
      expect(optionalData['count'], greaterThan(0));
      expect(
        optionalData['courses'],
        everyElement(containsPair('categoryKey', '2302_04')),
      );
      expect(
        optionalData['courses'],
        everyElement(containsPair('attribute', '理论课')),
      );
      expect(optional.out, isNot(contains(privateStudentId)));
      expect(optional.out, isNot(contains('private-selection-round')));
      expect(optional.out, isNot(contains('cells')));

      final annotated = await runWithAdapter([
        'course-selection', 'optional', '--with-credit-targets',
        '--category-key', '2302_04', '--attribute', '理论课',
      ]);
      expect(annotated.code, 0, reason: annotated.out + annotated.err);
      final annotatedData = jsonDecode(annotated.out)['data'];
      expect(annotatedData['creditGap'], isA<Map>());
      expect(annotatedData['creditGap'], allOf(
        containsPair('ready', false), containsPair('remaining', null),
      ));
      expect(annotatedData['creditTargetsReady'], isFalse);
      expect(annotatedData['courses'], optionalData['courses']);

      const college = '示例学院';
      const major = '示例专业';
      final seeded = await AppKernel.open(dataDir: tmp.path);
      await StudentInfoLocalDataSource(
        await seeded.accountBox('studentInfo', account: account),
      ).saveStudentInfo(const StudentInfoXmlParser().parse(
        '<data><rxnj>2025</rxnj><yxb>$college</yxb><zymc>$major</zymc></data>',
      ));
      await CollegeLocalDataSource(
        await seeded.typedBox<College>(collegeBoxName),
      ).saveCollege(College('DEMO', college, 'DEMO'));
      await MajorLocalDataSource(
        await seeded.typedBox<Major>(majorBoxName),
      ).saveMajor(Major(
        id: 'DEMO', name: major, code: 'DEMO', year: 2025, collegeName: college,
      ));
      await CurriculumLocalDataSource(
        await seeded.typedBox<Curriculum>(curriculumBoxName),
      ).saveCurriculum(
        year: 2025, collegeName: college, majorName: major,
        curriculum: const Curriculum(
          year: 2025, collegeName: college, majorName: major,
          courses: [Course(
            code: '1004001943', name: '会计学', credit: 4,
            creditHour: CreditHour(total: 32, lecture: 32, weekly: 2),
            mainCategory: '', subCategory: '', tertiaryCategory: null,
            requirement: CourseRequirement.compulsory, nature: CourseNature.theory,
            importance: CourseImportance.core, assessmentMethod: AssessmentMethod.exam,
            identification: '',
          )],
        ),
      );
      await PracticeCurriculumLocalDataSource(
        await seeded.box(practiceCurriculumBoxName),
      ).save(year: 2025, collegeName: college, majorName: major,
        curriculum: const PracticeCurriculum(
          year: 2025, collegeName: college, majorName: major,
          stages: [PracticeStage(
            index: 1, code: 'DEMO-PRACTICE', name: '示例实训', credit: 1, category: '实训',
          )],
        ),
      );
      final complete = await runWithAdapter([
        'course-selection', 'optional', '--with-credit-targets',
      ]);
      expect(complete.code, 0, reason: complete.out + complete.err);
      final completeData = jsonDecode(complete.out)['data'];
      expect(completeData['creditTargetsReady'], isTrue);
      expect(completeData['creditGap']['ready'], isTrue);
      expect(completeData['creditGap']['pendingCompulsory'].single['code'], '1004001943');
      final courses = completeData['courses'] as List;
      expect(courses.firstWhere((row) => row['courseCode'] == '1004001943')['creditTarget'], {
        'kind': 'compulsory', 'recognized': true, 'itemTitle': '必修课',
        'itemLabel': '必修课', 'itemSatisfied': false, 'itemRemaining': 4,
      });
      final unknown = courses.firstWhere((row) => row['creditTarget']['kind'] == 'unknown');
      expect(unknown['creditTarget']['recognized'], isFalse);
      expect(unknown['creditTarget'], isNot(contains('itemRemaining')));

      final requestsBeforeCreditGap = requests.length;
      final standaloneGap = await HttpOverrides.runZoned(
        () => runWithAdapter(['course-selection', 'credit-gap', '--cached']),
        createHttpClient: (_) => fail('cached credit-gap attempted HTTP'),
      );
      expect(standaloneGap.code, 0, reason: standaloneGap.out);
      final gapEnvelope = jsonDecode(standaloneGap.out);
      expect(gapEnvelope['meta']['source'], 'cache');
      expect(gapEnvelope['data'], completeData['creditGap']);
      expect(gapEnvelope['data']['pendingCompulsoryCredits'], 4);
      expect(gapEnvelope['data']['pendingCompulsory'].single, containsPair('category', ''));
      expect(gapEnvelope['data']['lines'].first, containsPair('poolCount', 0));
      expect(requests, hasLength(requestsBeforeCreditGap));

      final otherGap = await run(['course-selection', 'credit-gap', '--cached',
        '--account', '2202500002']);
      expect(otherGap.code, 0, reason: otherGap.out);
      final missingGap = jsonDecode(otherGap.out)['data'];
      expect(missingGap['ready'], isFalse);
      expect(missingGap, containsPair('remaining', null));
      expect(missingGap, isNot(contains('pendingCompulsory')));

      final offlineOptional = await run(['course-selection', 'optional', '--cached']);
      expect(jsonDecode(offlineOptional.out)['error']['code'], 'cache_miss');

      final missingCrossTermMajor = await runWithAdapter([
        'course-selection',
        'optional',
        '--scope',
        'zxknj',
      ]);
      expect(missingCrossTermMajor.code, 2, reason: missingCrossTermMajor.out);
      expect(jsonDecode(missingCrossTermMajor.out)['error']['code'], 'usage');

      final sections = await runWithAdapter([
        'course-selection',
        'sections',
        '--internal-code',
        '000160',
        '--course-name',
        '示例课程',
      ]);
      expect(sections.code, 0, reason: '${sections.out} ${sections.err}');
      final sectionData =
          jsonDecode(sections.out)['data'] as Map<String, dynamic>;
      expect(sectionData['count'], greaterThan(0));
      expect(sectionData['sections'].first, contains('classCode'));
      expect(sections.out, isNot(contains(privateStudentId)));
      expect(sections.out, isNot(contains('cells')));
      expect(
        requests.where(
          (request) => request.uri.path == '/taglib/DataTable.jsp' &&
              request.uri.queryParameters['tableId'] != '6033',
        ),
        hasLength(4),
      );
    },
  );

  test('course-selection reads timetable and expansion through IMS', () async {
    const testAccount = '2202500001';
    const studentId = 'synthetic-table-private-id';
    await seedAccount(cardNumber: testAccount);
    var status = '200';
    var hasStudentId = true;
    var empty = false;
    final tables = <String>[];
    final adapter = _SspTestAdapter((request) {
      if (request.uri.path == '/jw/common/getWsxkTimeRange.action') {
        return jsonEncode({
          'status': status,
          'result': {
            'xh': hasStudentId ? studentId : '',
            'xn': '2026',
            'xqM': '0',
            'xnxqDesc': '示例学期',
            'nj': '2025',
            'zydm': 'DEMO',
            'lcid': 'synthetic-table-round',
          },
        });
      }
      expect(request.uri.path, '/taglib/DataTable.jsp');
      final table = request.uri.queryParameters['tableId']!;
      tables.add(table);
      final body = Uri.splitQueryString(request.data as String);
      expect(body['njzy'], '2025/DEMO');
      if (table == '5327042') {
        expect(body['xktype'], '2');
        expect(body.containsKey('xh'), isFalse);
      } else {
        expect(table, '5929098');
        expect(body['xktype'], '88');
        expect(body['xh'], studentId);
      }
      if (empty)
        return "<script>parent.showTotalRecord('5327042','0')</script>";
      return '''
        <script>parent.showTotalRecord('$table','5')</script>
        <table><tr id="tr1">
          <td name="kc">[DEMO101] Demo Course</td>
          <td name="skbjdm">DEMO01</td><td name="rkjs">Demo Teacher</td>
          <td name="sksj">Mon 1-2</td><td name="skdd">Demo Room</td>
          <td name="xkrs">28</td><td name="xf">2.50</td>
          <td name="qdrs">2（待审核）</td><td name="zongxs">32</td>
          <td name="kclb">Demo Category</td><td name="cddw">Demo Department</td>
          <td name="xqmc">Demo Campus</td><td name="qsz">1-16</td>
          <td name="xkrssx">暂未公布</td><td name="shzt">Reviewed</td>
          <td name="hfyj">Demo Opinion</td><td name="xh">$studentId</td>
          <td name="lcid">synthetic-table-round</td>
        </tr></table>
      ''';
    });
    // runCli closes the kernel after every command, like a standalone process.
    Future<({int code, String out, String err})> runWithAdapter(
      List<String> args,
    ) => run(
      args,
      kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        final session = await kernel.imsSession(account: testAccount);
        await session.adopt('synthetic-ims');
        session.dio.httpClientAdapter = adapter;
        return kernel;
      },
    );

    const common = {
      'courseCode': 'DEMO101',
      'name': 'Demo Course',
      'classCode': 'DEMO01',
      'teacher': 'Demo Teacher',
      'time': 'Mon 1-2',
      'place': 'Demo Room',
      'enrolled': 28,
    };
    final timetable = await runWithAdapter(['course-selection', 'timetable']);
    expect(timetable.code, 0, reason: timetable.out);
    expect(jsonDecode(timetable.out)['data'], {
      'channel': 'plan',
      'term': '示例学期',
      'total': 5,
      'count': 1,
      'rows': [
        {
          ...common,
          'credits': 2.5,
          'available': null,
          'category': 'Demo Category',
          'department': 'Demo Department',
          'campus': 'Demo Campus',
          'weeks': '1-16',
          'totalHours': '32',
          'displayValues': {
            'enrolled': '28',
            'credits': '2.50',
            'available': '2（待审核）',
          },
        },
      ],
    });

    final expansion = await runWithAdapter([
      'course-selection',
      'expansion',
      '--channel',
      'cross-grade',
    ]);
    expect(expansion.code, 0, reason: expansion.out);
    expect(jsonDecode(expansion.out)['data'], {
      'channel': 'cross-grade',
      'term': '示例学期',
      'total': 5,
      'count': 1,
      'rows': [
        {
          ...common,
          'limit': null,
          'reviewStatus': 'Reviewed',
          'reviewOpinion': 'Demo Opinion',
          'displayValues': {'enrolled': '28', 'limit': '暂未公布'},
        },
      ],
    });
    for (final result in [timetable, expansion]) {
      expect(result.out, isNot(contains(studentId)));
      expect(result.out, isNot(contains('synthetic-table-round')));
    }

    empty = true;
    final emptyResult = await runWithAdapter(['course-selection', 'timetable']);
    expect(emptyResult.code, 0, reason: emptyResult.out);
    expect(jsonDecode(emptyResult.out)['data'], {
      'channel': 'plan',
      'term': '示例学期',
      'total': 0,
      'count': 0,
      'rows': [],
    });
    status = '400';
    final invalid = await runWithAdapter(['course-selection', 'timetable']);
    expect(
      invalid.code,
      CliErrorCode.unavailable.exitCode,
      reason: invalid.out,
    );
    status = '200';
    hasStudentId = false;
    final noId = await runWithAdapter(['course-selection', 'expansion']);
    expect(noId.code, CliErrorCode.unavailable.exitCode, reason: noId.out);

    final beforeOffline = adapter.requests;
    final offline = await runWithAdapter([
      'course-selection',
      'expansion',
      '--cached',
    ]);
    expect(offline.code, CliErrorCode.cacheMiss.exitCode, reason: offline.out);
    expect(adapter.requests, beforeOffline);
    expect(tables, ['5327042', '5929098', '5327042']);
  });

  test(
    'course-selection all reads through the saved academic serial number',
    () async {
      const account = '2202500001';
      const serialNo = '201600000000';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await store.write(account, 'synthetic-course-selection-session');
      final student = StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      );
      await student.saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$account</yhxh><xh>$serialNo</xh><bz>0000000</bz>'
          '<nj>2025</nj><zydm>DEMO</zydm></data>',
        ),
      );
      final adapter = _SspTestAdapter((request) {
        if (request.uri.path == '/jw/common/getWsxkTimeRange.action') {
          expect(request.uri.queryParameters['xktype'], '2');
          return jsonEncode({
            'status': '200',
            'result': jsonEncode({
              'xn': '2026',
              'xqM': '0',
              'xh': 'undefined',
              'nj': '2025',
              'zydm': 'DEMO',
            }),
          });
        }
        expect(request.uri.path, '/student/wsxk.zxjg_all.jsp');
        expect(request.uri.queryParameters['xh'], serialNo);
        expect(request.uri.queryParameters['nj'], '2025');
        expect(request.uri.queryParameters['zydm'], 'DEMO');
        return '''<html><head><meta charset="utf-8"></head><body>
<p>学年学期：2026-2027学年第一学期 学号：$account 姓名：同学甲</p>
<table id="reportArea"><tr><td>[EX003]入学以来示例课程</td><td>3.0</td>
<td>教师丙</td><td>EX003-01</td><td>选中</td></tr></table></body></html>''';
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

      final result = await run(['course-selection', 'all']);
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out) as Map;
      final data = envelope['data'] as Map;
      expect(data['termLabel'], '2026-2027学年第一学期');
      expect((data['courses'] as List).single['courseCode'], 'EX003');
      expect((data['courses'] as List).single, isNot(contains('cells')));
      expect(result.out, isNot(contains(serialNo)));
      expect(jsonEncode(data), isNot(contains(account)));
      expect(envelope['meta']['account'], account);
      expect(result.out, isNot(contains('同学甲')));
      expect(adapter.requests, 2);
    },
  );

  for (final hasSessionId in [false, true]) {
    final scenario = hasSessionId
        ? 'prefers the session ID'
        : 'rejects migrated data for another account';
    test('course-selection all $scenario', () async {
      const account = '2202500001';
      const otherAccount = '2202500002';
      const sessionId = '201600000000';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final store = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
      await store.write(account, 'synthetic-course-selection-session');
      final student = StudentInfoLocalDataSource(
        await kernel.box('studentInfo'),
      );
      await student.saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$otherAccount</yhxh><xh>201600000001</xh></data>',
        ),
      );
      final adapter = _SspTestAdapter((request) {
        if (request.uri.path == '/jw/common/getWsxkTimeRange.action') {
          return jsonEncode({
            'status': '200',
            'result': jsonEncode({
              'xh': hasSessionId ? sessionId : 'undefined',
            }),
          });
        }
        expect(hasSessionId, isTrue);
        expect(request.uri.path, '/student/wsxk.zxjg_all.jsp');
        expect(request.uri.queryParameters['xh'], sessionId);
        return '<html><body>没有相关数据！</body></html>';
      });
      (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

      final result = await run(['course-selection', 'all']);
      expect(result.code, hasSessionId ? 0 : 6, reason: result.out);
      final envelope = jsonDecode(result.out) as Map;
      if (hasSessionId) {
        expect(envelope['data']['courses'], isEmpty);
      } else {
        expect(envelope['error']['code'], 'unavailable');
      }
      expect(adapter.requests, hasSessionId ? 2 : 1);
    });
  }

  test('tice standard exposes both GUI year columns offline without an account', () async {
    final result = await run([
      'tice', 'standard', '--sex', 'female', '--kind', 'enduranceRun', '--cached',
    ]);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    final item = (data['items'] as List).single;
    expect(item['label'], '800 米跑');
    expect(item['weightPercent'], TiceItemKind.enduranceRun.weightPercent);
    expect(item['comparison'], 'at_most');
    final levels = item['levels'] as List;
    expect(levels.map((level) => level['id']), ['lower', 'upper']);
    for (var index = 0; index < levels.length; index++) {
      final standard = ticeItemStandardOf(
        TiceItemKind.enduranceRun, TiceSex.female, TiceYearLevel.values[index],
      )!;
      expect(levels[index]['bands'], [
        for (final band in standard.bands) {
          'score': band.score,
          'value': band.value,
          'displayValue': formatTiceRunSeconds(band.value),
        },
      ]);
    }

    final all = await run(['tice', 'standard', '--sex', 'male']);
    expect(all.code, 0, reason: all.out);
    final items = jsonDecode(all.out)['data']['items'] as List;
    expect(items, hasLength(7));
    expect(items.first['bands'], [
      for (final band in ticeBmiBands(TiceSex.male)) {
        'score': band.score, 'label': band.label, 'range': band.range,
      },
    ]);
    final invalid = await run(['tice', 'standard', '--sex', 'unknown']);
    expect(invalid.code, CliErrorCode.usage.exitCode);
  });

  test('tice original returns bundled content and the same section as the GUI', () async {
    final full = await run(['tice', 'original', '--cached']);
    expect(full.code, 0, reason: full.out);
    final envelope = jsonDecode(full.out);
    final data = envelope['data'];
    expect(envelope['meta']['source'], 'assets');
    expect((data['blocks'] as List).where((b) => b['type'] == 'table'), hasLength(33));
    expect((data['sections'] as List).map((s) => s['id']), [
      'intro', 'weights', 'scoring', 'appendix',
    ]);

    final section = await run(['tice', 'original', '--section', 'weights']);
    expect(section.code, 0, reason: section.out);
    final selected = jsonDecode(section.out)['data'];
    final blocks = data['blocks'] as List;
    expect(selected['blocks'], blocks.sublist(
      blocks.indexWhere((b) => b['text'] == '二、单项指标与权重'),
      blocks.indexWhere((b) => b['text'] == '三、评分表'),
    ));
    expect(selected['source'], data['source']);

    final missing = await run(['tice', 'original', '--assets-dir', tmp.path]);
    expect(missing.code, CliErrorCode.unavailable.exitCode);
    expect(jsonDecode(missing.out)['error']['code'], 'unavailable');
    final invalid = await run(['tice', 'original', '--section', 'unknown']);
    expect(invalid.code, CliErrorCode.usage.exitCode);
  });

  test(
    'tice reads the saved account profile, not a caller-supplied student ID',
    () async {
      const account = '2202500001';
      const studentId = '2500001';
      await seedAccount();
      final kernel = AppKernel.instance;
      final local = StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      );
      await local.saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2025</rxnj></data>',
        ),
      );
      final adapter = _SspTestAdapter((request) {
        expect(request.data['stuNum'], studentId);
        expect(request.data['StartTestDate'], '2025-11-01');
        return jsonEncode({
          'result': 1,
          'data': {
            'stuInfo': {'stuNum': studentId, 'stuName': '同学甲'},
            'stuResult': [
              {
                'year': 2025,
                'totalResult': {'totalScore': 85},
              },
            ],
          },
        });
      });
      kernel.ticeDio.httpClientAdapter = adapter;

      final result = await run(['tice', '--year', '2025']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['kind'], 'ok');
      expect(data['years'].single['totalScore'], 85);
      expect(result.out, isNot(contains('同学甲')));
      expect(result.out, isNot(contains('"stuNum"')));
      expect(adapter.requests, 1);

      final arbitrary = await run(['tice', '--student-id', studentId]);
      expect(jsonDecode(arbitrary.out)['error']['code'], 'usage');
      final unknown = await run(['tice', '--account', '2202500002']);
      expect(jsonDecode(unknown.out)['error']['code'], 'not_logged_in');
    },
  );

  test(
    'tice overall uses the shared graduation weighting and saved GUI estimates',
    () async {
      const account = '2202500001';
      const studentId = '2500001';
      await seedAccount();
      final kernel = AppKernel.instance;
      await StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      ).saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2023</rxnj><xz>4</xz></data>',
        ),
      );
      await (await kernel.box(ticeEstimateBoxName)).put(
        ticeEstimateStateKey,
        jsonEncode({
          ticeEstimateEntryKey(studentId, 2026, TiceItemKind.bmi): {
            'r': 24,
            's': 90,
          },
        }),
      );
      final adapter = _SspTestAdapter((request) {
        expect(request.data['stuNum'], studentId);
        expect(request.data['StartTestDate'], '2026-11-01');
        return jsonEncode({
          'result': 1,
          'data': {
            'stuInfo': {'stuNum': studentId},
            'stuResult': [
              for (final entry in {
                2023: 60,
                2024: 70,
                2025: 80,
                2026: 50,
              }.entries)
                {
                  'year': entry.key,
                  'totalResult': {
                    'totalScore': entry.value,
                    'totalClass': '及格',
                  },
                  'Result': {
                    'whScore': {
                      'testItem': '身高体重',
                      'result': '24',
                      'score': entry.value.toString(),
                      'testclass': '及格',
                    },
                  },
                },
            ],
          },
        });
      });
      kernel.ticeDio.httpClientAdapter = adapter;

      final result = await run(['tice', 'overall']);

      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data['overall'], 80, reason: result.out);
      expect(data['passed'], isTrue);
      expect(data['years'].last['year'], 2026);
      expect(data['years'].last['actualTotal'], 50);
      expect(data['years'].last['projectedTotal'], 90);
      expect(data['years'].last['effective'], 90);
      expect(data['years'].last['source'], '估分');
      expect(data['years'].last['estimatedItems'], 1);
      expect(jsonEncode(data), isNot(contains(studentId)));
      expect(adapter.requests, 1);

      final year = await run(['tice', '--year', '2026'],
        kernelOpener: ({dataDir, account}) async {
          final reopened = await AppKernel.open(dataDir: dataDir ?? tmp.path, account: account);
          reopened.ticeDio.httpClientAdapter = adapter;
          return reopened;
        },
      );
      expect(year.code, 0, reason: year.out);
      final report = jsonDecode(year.out)['data']['yearReport'];
      expect(report['effective'], 90);
      final items = report['items'] as List;
      expect(items, hasLength(7));
      expect(items.first, containsPair('actualScore', 50));
      expect(items.first, containsPair('score', 90));
      expect(items.first, containsPair('estimated', true));
      expect(items[1]['score'], isNull);
      expect(adapter.requests, 2);
    },
  );

  test('tice can estimate the future graduation test year without networking', () async {
    const account = '2202500001';
    const studentId = '2500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(
      const StudentInfoXmlParser().parse(
        '<data><yhxh>$account</yhxh><bz>$studentId</bz><rxnj>2025</rxnj><xz>5</xz><xb>女</xb></data>',
      ),
    );
    final adapter = _SspTestAdapter((_) => fail('future estimates do not query scores'));
    kernel.ticeDio.httpClientAdapter = adapter;
    final estimate = await run([
      'tice', 'estimate', 'put', '--year', '2029', '--kind', 'enduranceRun', '--raw', '3:40',
    ]);
    expect(estimate.code, 0, reason: estimate.out);
    final expected = ticeItemStandardOf(
      TiceItemKind.enduranceRun, TiceSex.female, TiceYearLevel.upper,
    )!.scoreForValue(220);
    expect(jsonDecode(estimate.out)['data'], containsPair('score', expected));
    final year = await run(['tice', '--year', '2029'],
      kernelOpener: ({dataDir, account}) async {
        final reopened = await AppKernel.open(dataDir: dataDir ?? tmp.path, account: account);
        reopened.ticeDio.httpClientAdapter = adapter;
        return reopened;
      },
    );
    expect(year.code, 0, reason: year.out);
    final data = jsonDecode(year.out)['data'];
    expect(data['years'], isEmpty);
    final report = data['yearReport'];
    expect(report['effective'], closeTo(expected, 1e-8));
    expect(report['items'].last, containsPair('raw', 220));
    expect(report['items'].last, containsPair('actualRaw', null));
    expect(adapter.requests, 0);

    final unscheduled = await run(['tice', 'estimate', 'list', '--year', '2028', '--cached']);
    expect(unscheduled.code, CliErrorCode.usage.exitCode);
  });

  test(
    'tice does not query an account with a mismatched student profile',
    () async {
      const account = '2202500001';
      await seedAccount();
      final kernel = AppKernel.instance;
      await StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      ).saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>2202500002</yhxh><bz>2500002</bz></data>',
        ),
      );
      final adapter = _SspTestAdapter(
        (_) => throw StateError('unexpected query'),
      );
      kernel.ticeDio.httpClientAdapter = adapter;

      final result = await run(['tice']);
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(adapter.requests, 0);
    },
  );

  test(
    'tice estimate CLI and GUI store share reads, writes, conversion, and isolation',
    () async {
      const firstAccount = '2202500001';
      const firstStudentId = '2500001';
      const secondAccount = '2202500002';
      const secondStudentId = '2500002';
      await seedAccount(cardNumber: firstAccount);
      final kernel = AppKernel.instance;
      await (await kernel.accountRepository()).saveAccount(
        const Account(
          cardNumber: secondAccount,
          password: 'Test123456',
          displayName: '',
        ),
      );
      Future<void> saveProfile(String account, String studentId) async {
        await StudentInfoLocalDataSource(
          await kernel.accountBox('studentInfo', account: account),
        ).saveStudentInfo(
          const StudentInfoXmlParser().parse(
            '<data><yhxh>ACCOUNT</yhxh><bz>STUDENT</bz><rxnj>2023</rxnj><xz>4</xz><xb>男</xb></data>'
                .replaceFirst('ACCOUNT', account)
                .replaceFirst('STUDENT', studentId),
          ),
        );
      }

      await saveProfile(firstAccount, firstStudentId);
      await saveProfile(secondAccount, secondStudentId);

      final guiStore = TiceEstimateStore();
      addTearDown(guiStore.dispose);
      await guiStore.ensureLoaded();
      await guiStore.put(
        firstStudentId,
        2026,
        TiceItemKind.bmi,
        const TiceEstimate(raw: 24, score: 90),
      );

      final fromGui = await run([
        'tice',
        'estimate',
        'list',
        '--year',
        '2026',
        '--account',
        firstAccount,
        '--cached',
      ]);
      expect(fromGui.code, 0, reason: fromGui.out + fromGui.err);
      final fromGuiData = jsonDecode(fromGui.out)['data'] as Map;
      expect(fromGuiData['count'], 1);
      expect(fromGuiData['estimates'].single['kind'], 'bmi');
      expect(fromGuiData['estimates'].single['raw'], 24);
      expect(fromGuiData['estimates'].single['score'], 90);

      final putRaw = await run([
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'vitalCapacity',
        '--raw',
        '4000',
        '--account',
        firstAccount,
      ]);
      expect(putRaw.code, 0, reason: putRaw.out + putRaw.err);
      final putRawData = jsonDecode(putRaw.out)['data'] as Map;
      expect(putRawData['kind'], 'vitalCapacity');
      expect(putRawData['raw'], 4000);
      expect(putRawData['score'], isA<num>());
      final guiAfterRaw = TiceEstimateStore();
      addTearDown(guiAfterRaw.dispose);
      await guiAfterRaw.ensureLoaded();
      expect(
        guiAfterRaw.of(firstStudentId, 2026, TiceItemKind.vitalCapacity)?.raw,
        4000,
      );
      expect(
        guiAfterRaw.of(firstStudentId, 2026, TiceItemKind.vitalCapacity)?.score,
        (putRawData['score'] as num).toDouble(),
      );

      final putScore = await run([
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'sitReach',
        '--score',
        '90',
        '--account',
        firstAccount,
      ]);
      expect(putScore.code, 0, reason: putScore.out + putScore.err);
      final putScoreData = jsonDecode(putScore.out)['data'] as Map;
      expect(putScoreData['kind'], 'sitReach');
      expect(putScoreData['score'], 90);
      expect(putScoreData['raw'], isA<num>());
      final guiAfterScore = TiceEstimateStore();
      addTearDown(guiAfterScore.dispose);
      await guiAfterScore.ensureLoaded();
      expect(
        guiAfterScore.of(firstStudentId, 2026, TiceItemKind.sitReach)?.score,
        90,
      );

      final overwrite = await run([
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'bmi',
        '--raw',
        '25',
        '--score',
        '88',
        '--account',
        firstAccount,
      ]);
      expect(overwrite.code, 0, reason: overwrite.out + overwrite.err);
      final guiAfterOverwrite = TiceEstimateStore();
      addTearDown(guiAfterOverwrite.dispose);
      await guiAfterOverwrite.ensureLoaded();
      expect(
        guiAfterOverwrite.of(firstStudentId, 2026, TiceItemKind.bmi),
        const TiceEstimate(raw: 25, score: 88),
      );

      final secondAccountList = await run([
        'tice',
        'estimate',
        'list',
        '--year',
        '2026',
        '--account',
        secondAccount,
        '--cached',
      ]);
      expect(secondAccountList.code, 0, reason: secondAccountList.out);
      expect(jsonDecode(secondAccountList.out)['data']['count'], 0);

      final removeOne = await run([
        'tice',
        'estimate',
        'remove',
        '--year',
        '2026',
        '--kind',
        'sitReach',
        '--account',
        firstAccount,
      ]);
      expect(removeOne.code, 0, reason: removeOne.out + removeOne.err);
      expect(jsonDecode(removeOne.out)['data']['removed'], isTrue);
      final guiAfterRemove = TiceEstimateStore();
      addTearDown(guiAfterRemove.dispose);
      await guiAfterRemove.ensureLoaded();
      expect(
        guiAfterRemove.of(firstStudentId, 2026, TiceItemKind.sitReach),
        isNull,
      );

      final removeYear = await run([
        'tice',
        'estimate',
        'remove-year',
        '--year',
        '2026',
        '--account',
        firstAccount,
      ]);
      expect(removeYear.code, 0, reason: removeYear.out + removeYear.err);
      expect(jsonDecode(removeYear.out)['data']['removed'], isTrue);
      final guiAfterRemoveYear = TiceEstimateStore();
      addTearDown(guiAfterRemoveYear.dispose);
      await guiAfterRemoveYear.ensureLoaded();
      expect(guiAfterRemoveYear.forYear(firstStudentId, 2026), isEmpty);
    },
  );

  test(
    'tice estimate reports unavailable without profile or gender and usage for invalid input',
    () async {
      const account = '2202500001';
      await seedAccount();
      final kernel = AppKernel.instance;
      await StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: account),
      ).saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><yhxh>2202500001</yhxh><bz>2500001</bz><rxnj>2023</rxnj><xz>4</xz></data>',
        ),
      );

      final noGender = await run([
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'bmi',
        '--raw',
        '24',
      ]);
      expect(noGender.code, 6, reason: noGender.out + noGender.err);
      expect(jsonDecode(noGender.out)['error']['code'], 'unavailable');

      final invalidKind = await run([
        'tice',
        'estimate',
        'remove',
        '--year',
        '2026',
        '--kind',
        'not-a-kind',
      ]);
      expect(invalidKind.code, 2, reason: invalidKind.out + invalidKind.err);
      expect(jsonDecode(invalidKind.out)['error']['code'], 'usage');

      final invalidNumber = await run([
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'bmi',
        '--raw',
        'not-a-number',
      ]);
      expect(
        invalidNumber.code,
        2,
        reason: invalidNumber.out + invalidNumber.err,
      );
      expect(jsonDecode(invalidNumber.out)['error']['code'], 'usage');

      final invalidYear = await run([
        'tice',
        'estimate',
        'list',
        '--year',
        '2030',
        '--cached',
      ]);
      expect(invalidYear.code, 2, reason: invalidYear.out + invalidYear.err);
      expect(jsonDecode(invalidYear.out)['error']['code'], 'usage');

      final cachedWrite = await run([
        '--cached',
        'tice',
        'estimate',
        'put',
        '--year',
        '2026',
        '--kind',
        'bmi',
        '--raw',
        '24',
      ]);
      expect(cachedWrite.code, 5, reason: cachedWrite.out + cachedWrite.err);
      expect(jsonDecode(cachedWrite.out)['error']['code'], 'cache_miss');
    },
  );

  test('student --refresh replaces stale cached school data', () async {
    const account = '2202500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    final local = StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    );
    final sessions = ImsAuthLocalDataSource(await kernel.box(imsAuthBoxName));
    await sessions.write(account, '<REDACTED>');
    await local.saveStudentInfo(
      const StudentInfoXmlParser().parse(
        '<data><yhxh>$account</yhxh><zymc>示例旧专业</zymc></data>',
      ),
    );
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/STU_BaseInfoAction.do');
      return '<data><yhxh>$account</yhxh><zymc>示例新专业</zymc></data>';
    });
    (await kernel.imsDio(account: account)).httpClientAdapter = adapter;

    final result = await run(['student', '--refresh']);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data']['major'], '示例新专业');
    expect(adapter.requests, 1);

    final cached = await run(['student', '--cached']);
    expect(jsonDecode(cached.out)['data']['major'], '示例新专业');
  });

  test('student rejects another account’s cached and refreshed records', () async {
    const account = '2202500001';
    const other = '2202500002';
    await seedAccount();
    final kernel = AppKernel.instance;
    final local = StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    );
    const parser = StudentInfoXmlParser();
    const wrongXml = '<data><yhxh>$other</yhxh><xm>同学乙</xm></data>';
    await local.saveStudentInfo(parser.parse(wrongXml));

    final cached = await run(['student', '--cached']);
    expect(jsonDecode(cached.out)['error']?['code'], 'unavailable');
    expect(cached.out + cached.err, isNot(contains('同学乙')));

    final reopened = await AppKernel.open(dataDir: tmp.path);
    final reopenedLocal = StudentInfoLocalDataSource(
      await reopened.accountBox('studentInfo', account: account),
    );
    await reopenedLocal.saveStudentInfo(parser.parse(
      '<data><yhxh>$account</yhxh><xm>同学甲</xm></data>',
    ));
    final sessions = ImsAuthLocalDataSource(await reopened.box(imsAuthBoxName));
    await sessions.write(account, '<REDACTED>');
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/STU_BaseInfoAction.do');
      return wrongXml;
    });
    (await reopened.imsDio(account: account)).httpClientAdapter = adapter;
    final refreshed = await run(['student', '--refresh']);
    expect(jsonDecode(refreshed.out)['error']?['code'], 'unavailable');
    expect(refreshed.out + refreshed.err, isNot(contains('同学乙')));
    expect(adapter.requests, 1);

    final retained = await run(['student', '--cached']);
    expect(jsonDecode(retained.out)['data']['name'], '同学甲');
  });

  test('student requires a matching account to disclose sensitive fields', () async {
    const account = '2202500001';
    await seedAccount();
    final local = StudentInfoLocalDataSource(
      await AppKernel.instance.accountBox('studentInfo', account: account),
    );
    await local.saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><xm>同学甲</xm><sfzjh>110101200001010010</sfzjh></data>',
    ));

    final legacy = await run(['student', '--cached']);
    expect(jsonDecode(legacy.out)['data']['name'], '同学甲');
    final sensitive = await run([
      'student', '--cached', '--show-sensitive', '--force',
    ]);
    expect(jsonDecode(sensitive.out)['error']?['code'], 'unavailable');
    expect(sensitive.out + sensitive.err, isNot(contains('110101200001010010')));
  });

  test('student --full exposes additional GUI-visible non-sensitive fields', () async {
    const account = '2202500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    final local = StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    );
    await local.saveStudentInfo(
      const StudentInfoXmlParser().parse('''
        <data><yhxh>$account</yhxh><xmpy>Tongxue Jia</xmpy>
        <cym>同学甲曾用名</cym><csd>江西示例市</csd><pyfs>普通</pyfs>
        <xkml>工学</xkml><wyyz>英语</wyyz><sfzjh>110101200001010010</sfzjh>
        <lqzy>示例录取专业</lqzy><pydx>示例培养对象</pydx>
        <jtlxr>同学乙</jtlxr><nzsr>100000</nzsr><gkzs>600</gkzs></data>
      '''),
    );

    final result = await run(['student', '--full', '--cached']);
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'] as Map<String, dynamic>;
    expect(data['additional']['namePinyin'], 'Tongxue Jia');
    expect(data['additional']['formerName'], '同学甲曾用名');
    expect(data['additional']['birthPlace'], '江西示例市');
    expect(data['additional']['trainingMode'], '普通');
    expect(data['additional']['admittedMajor'], '示例录取专业');
    expect(data['additional']['trainTarget'], '示例培养对象');
    expect(data['additional']['disciplineCategory'], '工学');
    expect(data['additional']['foreignLanguage'], '英语');
    expect(data['additional'].containsKey('idCardNo'), isFalse);
    expect(data['omittedFields'], contains(contains('证件号码')));
    expect(result.out, isNot(contains('110101200001010010')));
    expect(result.out, isNot(contains('同学乙')));
    expect(result.out, isNot(contains('100000')));
    expect(result.out, isNot(contains('600')));
  });

  test('student merges data-center fields without overwriting school data', () async {
    const account = '2202500001';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount();
    final kernel = AppKernel.instance;
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse('''
      <data><yhxh>$account</yhxh><xm>同学甲</xm><xb>男</xb>
      <zymc>教务示例专业</zymc></data>
    '''));
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    var formAccount = account;
    var homeAccount = account;
    final adapter = _SspTestAdapter((request) {
      final body = jsonDecode(DzjCrypto.decrypt(request.data as String, salt));
      final Object data;
      if (request.uri.path == '/api/app/component/tsa/getFormData') {
        data = {'data': [
          {'fieldName': '一卡通号', 'value': formAccount},
          {'fieldName': '姓名', 'value': '表单示例姓名'},
          {'fieldName': '性别', 'value': '男性'},
          {'fieldName': '所属专业', 'value': '学工示例专业'},
          {'fieldName': '学生类型', 'value': '示例类型'},
          {'fieldName': '学制', 'value': '示例学工学制'},
          {'fieldName': '录取成绩', 'value': '示例录取成绩'},
          {'fieldName': '银行账号', 'value': '示例银行账号'},
        ]};
      } else {
        expect(request.uri.path, '/api/app/component/data/get');
        data = switch (body['componentId']) {
          'u:97019a44a735' => {'username': '首页示例姓名'},
          'u:6e8a5f94005d' => {'userid': homeAccount},
          'u:ee1581a17fe0' => {'bzrxm': '同学乙'},
          'u:3acfa51c6b45' => {'bzrsjh': '13800000001'},
          _ => <String, String>{},
        };
      }
      return jsonEncode({'success': true, 'data': data});
    }, contentType: 'application/json');
    Future<AppKernel> openWithProfile({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.dataCenterDio.httpClientAdapter = adapter;
      return opened;
    }

    for (final flag in ['--cached', '--no-refresh']) {
      final refuseOffline = await run([
        'student', flag, '--with-data-center',
      ], kernelOpener: openWithProfile);
      expect(refuseOffline.code, CliErrorCode.usage.exitCode);
    }
    expect(adapter.requests, 0);

    final profile = await run(['student', '--with-data-center'], kernelOpener: openWithProfile);
    expect(profile.code, 0, reason: profile.out + profile.err);
    final data = jsonDecode(profile.out)['data'];
    expect(data['major'], '教务示例专业');
    final merged = data['dataCenter'];
    final fields = merged['fields'] as Map;
    expect(fields['所属专业'], {
      'value': '教务示例专业', 'local': '教务示例专业',
      'remote': '学工示例专业', 'source': '学工系统', 'state': 'conflict',
    });
    expect(fields['姓名']['remote'], '表单示例姓名');
    expect(fields['姓名']['source'], '学工系统');
    expect(fields['性别']['state'], 'same');
    expect(fields['学生类型']['state'], 'fromCenter');
    expect(fields['班主任']['value'], '同学乙');
    expect(merged['unavailableSources'], isEmpty);
    expect(fields.containsKey('学制'), isFalse);
    expect(profile.out, isNot(contains('示例录取成绩')));
    expect(profile.out, isNot(contains('示例银行账号')));
    expect(profile.out, isNot(contains('13800000001')));

    final previousRequests = adapter.requests;
    final needsConfirmation = await run([
      'student', '--with-data-center', '--show-sensitive',
    ], kernelOpener: openWithProfile);
    expect(needsConfirmation.code, CliErrorCode.usage.exitCode);
    expect(adapter.requests, previousRequests);

    final confirmed = await run([
      'student', '--with-data-center', '--show-sensitive', '--force',
    ], kernelOpener: openWithProfile);
    expect(confirmed.code, 0, reason: confirmed.out + confirmed.err);
    final confirmedFields = jsonDecode(confirmed.out)['data']['dataCenter']['fields'];
    expect(confirmedFields['录取成绩']['value'], '示例录取成绩');
    expect(confirmedFields['银行账号']['value'], '示例银行账号');
    expect(confirmedFields['银行账号']['source'], '学工系统');
    expect(confirmedFields['班主任电话']['value'], '13800000001');
    expect(confirmedFields['班主任电话']['source'], '个人首页');

    final human = await run([
      'student', '--with-data-center', '--human',
    ], kernelOpener: openWithProfile);
    expect(human.code, 0);
    expect(human.out, contains('所属专业：教务示例专业（冲突：学工系统为 学工示例专业）'));
    expect(human.out, isNot(contains('示例录取成绩')));
    expect(human.out, isNot(contains('示例银行账号')));
    expect(human.out, isNot(contains('13800000001')));

    formAccount = '';
    homeAccount = '';
    final unverified = await run([
      'student', '--with-data-center', '--show-sensitive', '--force',
    ], kernelOpener: openWithProfile);
    expect(unverified.code, 0, reason: unverified.out + unverified.err);
    final partial = jsonDecode(unverified.out)['data']['dataCenter'];
    expect(partial['unavailableSources'], ['basicInfo']);
    expect(partial['fields']['所属专业']['value'], '教务示例专业');
    expect(partial['fields']['班主任']['value'], '同学乙');
    expect(unverified.out, isNot(contains('表单示例姓名')));
    expect(unverified.out, isNot(contains('示例银行账号')));
    expect(unverified.out, isNot(contains('13800000001')));

    formAccount = account;
    homeAccount = '2202500002';
    final differentHome = await run([
      'student', '--with-data-center', '--show-sensitive', '--force',
    ], kernelOpener: openWithProfile);
    expect(differentHome.code, 0, reason: differentHome.out);
    final withoutHome = jsonDecode(differentHome.out)['data']['dataCenter'];
    expect(withoutHome['unavailableSources'], ['myFields']);
    expect(withoutHome['fields']['姓名']['remote'], '表单示例姓名');
    expect(withoutHome['fields'].containsKey('班主任'), isFalse);
    expect(differentHome.out, isNot(contains(homeAccount)));
    expect(differentHome.out, isNot(contains('13800000001')));

    formAccount = '2202500002';
    homeAccount = account;
    final differentForm = await run([
      'student', '--with-data-center', '--show-sensitive', '--force',
    ], kernelOpener: openWithProfile);
    expect(differentForm.code, 0, reason: differentForm.out + differentForm.err);
    final withoutForm = jsonDecode(differentForm.out)['data']['dataCenter'];
    expect(withoutForm['unavailableSources'], ['basicInfo']);
    expect(withoutForm['fields']['班主任电话']['value'], '13800000001');
    expect(differentForm.out, isNot(contains('示例银行账号')));
  });

  test('student sensitive fields require explicit confirmation', () async {
    const account = '2202500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    final local = StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    );
    await local.saveStudentInfo(
      const StudentInfoXmlParser().parse('''
        <data><yhxh>$account</yhxh><sfzjh>110101200001010010</sfzjh>
        <sfzzp>示例证件照路径</sfzzp><sfzzm>示例证件照正面</sfzzm>
        <rxh>示例入学号</rxh><xjkbh>示例学籍卡编号</xjkbh>
        <rdtsj>示例入党团时间</rdtsj><kslb>示例考生类别</kslb>
        <syzy>示例生源专业</syzy><zzsqlx>示例招生省市类型</zzsqlx>
        <srly>示例生源来源</srly>
        <jtlxr>同学乙</jtlxr><jtlxrfs>13800000001</jtlxrfs>
        <nzsr>示例年收入</nzsr><gkzs>示例高考分</gkzs></data>
      '''),
    );

    final defaultResult = await run(['student', '--cached']);
    expect(defaultResult.code, 0, reason: defaultResult.out);
    expect(defaultResult.out, isNot(contains('110101200001010010')));
    expect(defaultResult.out, isNot(contains('同学乙')));
    expect(defaultResult.out, isNot(contains('示例年收入')));
    expect(defaultResult.out, isNot(contains('示例高考分')));

    const extraSensitive = {
      'enrollNo': '示例入学号',
      'registryNo': '示例学籍卡编号',
      'partyJoinDate': '示例入党团时间',
      'examineeType': '示例考生类别',
      'originMajor': '示例生源专业',
      'admissionType': '示例招生省市类型',
      'originSource': '示例生源来源',
    };
    final full = await run(['student', '--cached', '--full']);
    expect(full.code, 0, reason: full.out + full.err);
    for (final entry in extraSensitive.entries) {
      expect(full.out, isNot(contains(entry.value)), reason: entry.key);
    }

    final missingConfirmation = await run([
      'student', '--cached', '--show-sensitive',
    ]);
    expect(missingConfirmation.code, CliErrorCode.usage.exitCode);
    expect(missingConfirmation.out, isNot(contains('110101200001010010')));

    final confirmed = await run([
      'student', '--cached', '--show-sensitive', '--force',
    ]);
    expect(confirmed.code, 0, reason: confirmed.out + confirmed.err);
    final data = jsonDecode(confirmed.out)['data'] as Map<String, dynamic>;
    expect(data['sensitive']['idCardNo'], '110101200001010010');
    expect(data['sensitive']['familyContact'], '同学乙');
    expect(data['sensitive']['familyContactPhone'], '13800000001');
    expect(data['sensitive']['annualIncome'], '示例年收入');
    expect(data['sensitive']['gaokaoScore'], '示例高考分');
    for (final entry in extraSensitive.entries) {
      expect(data['sensitive'], containsPair(entry.key, entry.value));
    }
    expect(confirmed.out, isNot(contains('示例证件照')));
    expect(data['omittedFields'], contains(contains('照片')));
  });

  Future<_SspTestAdapter> seedSsp(
    String Function(RequestOptions) respond,
  ) async {
    await seedAccount();
    final kernel = AppKernel.current!;
    final sessions = SspAuthLocalDataSource(await kernel.box(sspAuthBoxName));
    await sessions.saveSessionId('2202500001', '<REDACTED>');
    final adapter = _SspTestAdapter((request) {
      expect(request.headers['Cookie'], 'JSESSIONID=<REDACTED>');
      return respond(request);
    });
    kernel.sspDio.httpClientAdapter = adapter;
    return adapter;
  }

  test(
    'competition reads my applications and the filtered game directory',
    () async {
      String response(RequestOptions request) {
        final query = request.uri.queryParameters;
        switch (request.uri.path) {
          case '/admin/tzz/dektSubjectGame/apply_list.html':
            expect(query['pageInit'], 'yes');
            return '''
            <table id="listTable"><tr><th>比赛年份</th><th>审批状态</th></tr>
            <tr><td>1</td><td>2026</td>
              <td>2202500001</td><td>同学甲</td><td>示例比赛</td><td>团队</td>
              <td>2026-09-01</td><td></td><td>通过</td>
              <td><a onclick="showDetail(42)">查看</a></td></tr></table>''';
          case '/admin/tzz/dektSubjectGame/find_game.do':
            expect(query['pageNumber'], '2');
            expect(query['pageInit'], isNull);
            expect(query['search_eq_year'], '2026');
            expect(query['search_like_gameName'], '示例');
            return r'''
            <table id="listTable"><tr><th>比赛名称</th><th>校内对接单位</th></tr>
            <tr><td><input name="ids" value="7" data-level="校赛"></td>
              <td>2026</td><td>示例比赛</td><td>学院甲</td><td>2026</td><td></td>
            </tr></table><a onclick="$.pageSkip(4)">4</a>''';
          default:
            throw StateError(
              'unexpected competition request: ${request.uri.path}',
            );
        }
      }

      final applyAdapter = await seedSsp(response);
      final applications = await run(['competition']);
      expect(applications.code, 0, reason: applications.out);
      final application = jsonDecode(applications.out)['data']['items'].single;
      expect(application['id'], 42);
      expect(application['type'], 'team');
      expect(application['status'], '通过');
      expect(application.containsKey('studentId'), isFalse);

      final gamesAdapter = await seedSsp(response);
      final games = await run([
        'competition',
        'games',
        '--page',
        '2',
        '--year',
        '2026',
        '--name',
        '示例',
      ]);
      expect(games.code, 0, reason: games.out);
      final directory = jsonDecode(games.out)['data'];
      expect(directory['page'], 2);
      expect(directory['totalPages'], 4);
      expect(directory['items'].single['level'], '校赛');

      for (final args in [
        ['competition', '--page', '0'],
        ['competition', 'games', '--year'],
        ['competition', 'publicity-detail', '0'],
        ['competition', 'publicity-detail', 'not-an-id'],
      ]) {
        final invalid = await run(args);
        expect(
          jsonDecode(invalid.out)['error']['code'],
          'usage',
          reason: invalid.out,
        );
      }
      expect(applyAdapter.requests, 1);
      expect(gamesAdapter.requests, 1);
    },
  );

  String competitionDeletePage({String? name, String type = '个人', String studentId = '2202500001'}) {
    final row = name == null ? '' : '''
      <tr><td>1</td><td>2026</td><td>$studentId</td><td>同学甲</td>
        <td>$name</td><td>$type</td><td>2026-09-01</td><td></td><td>未审批</td>
        <td><a onclick="showDetail(42)">查看</a></td></tr>''';
    return '''
      <table id="listTable"><tr><th>比赛年份</th><th>审批状态</th></tr>$row</table>
      <input type="hidden" id="pageNumber" value="1">
      <input type="hidden" id="pageSize" value="20">
      共 <strong>${name == null ? 0 : 1}</strong>条记录''';
  }

  test('competition applies only once and requires read-back confirmation', () async {
    final image = File('${tmp.path}/certificate.png');
    await image.writeAsBytes(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aF9sAAAAASUVORK5CYII=',
    ));
    final draft = File('${tmp.path}/competition.json');
    final individual = {
      'gameId': 7584, 'year': '2026', 'gameName': '示例比赛',
      'award': '三等奖', 'type': 'individual', 'attachments': [image.path],
    };
    await draft.writeAsString(jsonEncode(individual));
    final paths = <String>[];
    var persisted = false;
    var successfulWrite = true;
    var team = false;
    const applicant = '201600000000';
    const teammate = '201600000001';
    String respond(RequestOptions request) {
      final path = request.uri.path.split('/').last;
      paths.add(path);
      switch (path) {
        case 'find_game.do':
          return '''<table id="listTable"><tr><th>比赛名称</th></tr>
            <tr><td><input name="ids" value="7584" data-level="国赛"></td>
              <td>2026</td><td>示例比赛</td><td>学院甲</td><td>2026</td><td></td>
            </tr></table>''';
        case 'getCredit.do':
          return '[{"name":"三等奖","score":5,"parentId":7584}]';
        case 'apply_list.html':
          return competitionDeletePage(name: persisted ? '示例比赛' : null,
            type: team ? '团队' : '个人', studentId: team ? applicant : '2202500001');
        case 'find_student.do':
          final id = request.uri.queryParameters['search_like_studentId'];
          expect(id, anyOf(applicant, teammate));
          return '''<table id="listTable"><tr><th>姓名</th><th>成员排名</th></tr>
            <tr><td><input type="radio" name="ids" value="${ id == applicant ? 47 : 48}"></td>
            <td>$id</td><td>同学甲</td><td>示例学院</td><td>示例班</td></tr></table>''';
        case 'upload.do':
          expect(request.method, 'POST');
          expect(request.data, isA<FormData>());
          return '{"type":"success","data":[{"id":91}]}';
        case 'add.do':
          expect(request.method, 'POST');
          expect(request.data, {
            'gameId': '7584', 'remark': '【国赛】三等奖', 'type': team ? '1' : '0',
            'team': team ? '48;47' : '', 'enclosure': '91',
          });
          persisted = successfulWrite;
          return '{"type":"success","content":"申请成功"}';
        case 'xd_detail.html':
          expect(request.uri.queryParameters['id'], '42');
          expect(request.uri.queryParameters['team'], team ? '团队' : '个人');
          return '''<form id="inputForm"><div><label>学生提交的奖项</label>
            <input readonly value="【国赛】三等奖"></div></form>''';
        default:
          fail('unexpected request: $path');
      }
    }
    final args = ['competition', 'apply', '--values', draft.path];
    final adapter = await seedSsp(respond);
    final noForce = await run(args);
    expect(jsonDecode(noForce.out)['error']['code'], 'usage');
    expect(adapter.requests, 0);

    await seedSsp(respond);
    final confirmed = await run([...args, '--force']);
    expect(confirmed.code, 0, reason: confirmed.out);
    expect(jsonDecode(confirmed.out)['data'], containsPair('id', 42));
    expect(paths, [
      'find_game.do', 'getCredit.do', 'apply_list.html', 'upload.do',
      'add.do', 'apply_list.html', 'xd_detail.html',
    ]);

    paths.clear();
    persisted = false;
    successfulWrite = false;
    await seedSsp(respond);
    final falseReceipt = await run([...args, '--force']);
    expect(jsonDecode(falseReceipt.out)['error']['code'], 'outcome_unknown');
    expect(paths.where((path) => path == 'add.do'), hasLength(1));

    paths.clear();
    successfulWrite = true;
    team = true;
    Future<void> seedApplicant(String owner) async {
      await seedSsp(respond);
      final student = StudentInfoLocalDataSource(
        await AppKernel.instance.accountBox('studentInfo', account: '2202500001'),
      );
      await student.saveStudentInfo(const StudentInfoXmlParser().parse(
        '<data><yhxh>$owner</yhxh><xh>$applicant</xh></data>',
      ));
    }
    Future<void> setTeam(List<String> members) => draft.writeAsString(jsonEncode({
      ...individual, 'type': 'team', 'memberStudentIds': members,
    }));

    await setTeam([teammate, applicant]);
    await seedApplicant('2202500002');
    final foreignProfile = await run([...args, '--force']);
    expect(jsonDecode(foreignProfile.out)['error']['code'], 'unavailable');
    expect(paths, ['find_game.do', 'getCredit.do']);

    paths.clear();
    await setTeam([teammate, '201600000002']);
    await seedApplicant('2202500001');
    final noApplicant = await run([...args, '--force']);
    expect(jsonDecode(noApplicant.out)['error']['code'], 'usage');
    expect(paths, ['find_game.do', 'getCredit.do', 'find_student.do']);

    paths.clear();
    await setTeam([teammate, applicant]);
    await seedApplicant('2202500001');
    final teamResult = await run([...args, '--force']);
    expect(teamResult.code, 0, reason: teamResult.out);
    expect(jsonDecode(teamResult.out)['data'], containsPair('type', 'team'));
    expect(paths.where((path) => path == 'add.do'), hasLength(1));
  });

  test('competition confirms deletion from the refreshed personal list', () async {
    var deleted = false;
    var writes = 0;
    String response(RequestOptions request) {
      final path = request.uri.path.split('/').last;
      if (path == 'delete.do') {
        writes++;
        expect(request.method, 'POST');
        expect((request.data as Map)['ids[]'], ['42']);
        deleted = true;
        return '<main>回执不可用</main>';
      }
      expect(path, 'apply_list.html');
      expect(request.uri.queryParameters['search_eq_parent.year'], '2026');
      expect(request.uri.queryParameters['search_like_parent.gameName'], '示例比赛');
      return competitionDeletePage(name: deleted ? null : '示例比赛');
    }
    const args = ['competition', 'delete', '42', '--year', '2026', '--name', '示例比赛'];
    final adapter = await seedSsp(response);
    final unconfirmed = await run(args);
    expect(jsonDecode(unconfirmed.out)['error']['code'], 'usage');
    expect(adapter.requests, 0);

    final invalidAdapter = await seedSsp(response);
    final invalid = await run([...args, '--force', '--page', '1']);
    expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    expect(invalidAdapter.requests, 0);

    await seedSsp(response);
    final result = await run([...args, '--force']);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data']['deleted'], isTrue);
    expect(writes, 1);
  });

  test('competition does not delete a partial match or retry an uncertain write', () async {
    const args = [
      'competition', 'delete', '42', '--year', '2026', '--name', '示例比赛', '--force',
    ];
    final mismatchAdapter = await seedSsp((request) {
      expect(request.method, 'GET');
      return competitionDeletePage(name: '示例比赛复赛');
    });
    final mismatch = await run(args);
    expect(jsonDecode(mismatch.out)['error']['code'], 'unavailable');
    expect(mismatchAdapter.requests, 1);

    var writes = 0;
    final brokenListAdapter = await seedSsp((request) {
      if (request.method == 'POST') {
        writes++;
        return '{"type":"success"}';
      }
      return writes > 0
          ? '<main>列表暂不可用</main>'
          : competitionDeletePage(name: '示例比赛');
    });
    final uncertain = await run(args);
    expect(jsonDecode(uncertain.out)['error']['code'], 'outcome_unknown');
    expect(writes, 1);
    expect(brokenListAdapter.requests, 3);
  });

  test('competition reads detail only for an application in my list', () async {
    String response(RequestOptions request) {
      final query = request.uri.queryParameters;
      switch (request.uri.path.split('/').last) {
        case 'apply_list.html':
          expect(query['pageNumber'], '2');
          expect(query['search_eq_parent.year'], '2026');
          return '''
          <table id="listTable"><tr><th>比赛年份</th><th>审批状态</th></tr>
          <tr><td>1</td><td>2026</td>
            <td>2202500001</td><td>同学甲</td><td>示例比赛</td><td>团队</td>
            <td>2026-09-01</td><td></td><td>通过</td>
            <td><a onclick="showDetail(42)">查看</a></td></tr></table>''';
        case 'detail.html':
          expect(query['id'], '42');
          return '<main>出错了</main>';
        case 'xd_detail.html':
          expect(query['id'], '42');
          expect(query['team'], '团队');
          return File('test/fixtures/_competition_publicity_team_detail.html')
              .readAsStringSync();
        default:
          fail('unexpected competition request');
      }
    }

    await seedSsp(response);
    final detail = await run([
      'competition', 'application-detail', '42', '--page', '2', '--year', '2026',
    ]);
    expect(detail.code, 0, reason: detail.out);
    final data = jsonDecode(detail.out)['data'] as Map;
    expect(data['type'], 'team');
    expect(data['fields'], isNotEmpty);

    final missingAdapter = await seedSsp(response);
    final missing = await run([
      'competition', 'application-detail', '43', '--page', '2', '--year', '2026',
    ]);
    expect(jsonDecode(missing.out)['error']['code'], 'unavailable');
    expect(missingAdapter.requests, 1);
  });

  test('competition exposes award tiers for an application in my list', () async {
    await seedSsp((request) => switch (request.uri.path.split('/').last) {
      'apply_list.html' => '''
        <table id="listTable"><tr><th>比赛年份</th><th>审批状态</th></tr>
        <tr><td>1</td><td>2026</td><td>2202500001</td><td>同学甲</td>
          <td>示例比赛</td><td>个人</td><td>2026-09-01</td><td></td><td>通过</td>
          <td><a onclick="showDetail(42)">查看</a></td></tr></table>''',
      'xd_detail.html' => File('test/fixtures/_competition_xd_detail.html')
          .readAsStringSync(),
      _ => fail('unexpected competition request'),
    });
    final result = await run(['competition', 'application-award', '42']);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'] as Map;
    expect(data['submitted'], {'level': '国赛', 'award': '三等奖'});
    expect(data['score'], 5);
    expect(data['scored'], isFalse);
    expect(data['tiers'].map((item) => item['score']), [5, 8, 10, 15]);
  });

  test('competition lists awards available for a catalog game', () async {
    await seedSsp((request) {
      expect(request.uri.path, endsWith('/getCredit.do'));
      expect(request.uri.queryParameters['gameId'], '7584');
      return File('test/fixtures/_competition_awards.json').readAsStringSync();
    });
    final result = await run(['competition', 'awards', '7584']);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'] as Map;
    expect(data['gameId'], 7584);
    expect(data['items'].first, {'name': '三等奖', 'score': 2});
  });

  test('competition searches the team directory and distinguishes both IDs', () async {
    final unfiltered = await run(['competition', 'members']);
    expect(jsonDecode(unfiltered.out)['error']['code'], 'usage');

    await seedSsp((request) {
      final query = request.uri.queryParameters;
      expect(request.method, 'GET');
      expect(request.uri.path, endsWith('/find_student.do'));
      expect(query['search_like_name'], '同学甲');
      expect(query['search_like_studentId'], '2202500001');
      expect(query['pageNumber'], '2');
      expect(query, isNot(contains('pageInit')));
      return '''
        <table id="listTable"><tr><th>姓名</th><th>成员排名</th></tr>
        <tr><td><input type="radio" name="ids" value="47"></td>
          <td>2202500001</td><td>同学甲</td><td>示例学院</td><td>示例班</td>
        </tr></table><a onclick="\$.pageSkip(3)">3</a>''';
    });
    final result = await run([
      'competition', 'members', '--name', '同学甲',
      '--student-id', '2202500001', '--page', '2',
    ]);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {
      'view': 'members', 'page': 2, 'totalPages': 3,
      'items': [
        {'memberId': 47, 'studentId': '2202500001', 'name': '同学甲',
          'college': '示例学院', 'className': '示例班'},
      ],
    });
  });

  test('competition exposes filtered publicity and read-only detail', () async {
    final listAdapter = await seedSsp((request) {
      final query = request.uri.queryParameters;
      expect(request.uri.path, '/admin/tzz/dektSubjectGame/gs_list.html');
      expect(query['pageNumber'], '2');
      expect(query['search_like_applyStudent.studentId'], '2202500003');
      expect(query['search_like_applyStudent.name'], '同学甲');
      expect(
        query['search_like_applyStudent.adminClassInformation.className'],
        '25计算机4班',
      );
      return File('test/fixtures/_competition_gs_list.html').readAsStringSync();
    });
    final list = await run([
      'competition',
      'publicity',
      '--page',
      '2',
      '--student-id',
      '2202500003',
      '--name',
      '同学甲',
      '--class',
      '25计算机4班',
    ]);
    expect(list.code, 0, reason: list.out);
    final page = jsonDecode(list.out)['data'] as Map;
    expect(page['view'], 'publicity');
    expect(page['items'], isNotEmpty);
    expect((page['items'] as List).first['studentId'], '2202500003');
    expect((page['items'] as List).first['type'], 'team');
    expect(listAdapter.requests, 1);

    final detailAdapter = await seedSsp((request) {
      expect(request.uri.path, '/admin/tzz/dektSubjectGame/xd_detail.html');
      expect(request.uri.queryParameters['id'], '202354');
      expect(request.uri.queryParameters['team'], '团队');
      return File(
        'test/fixtures/_competition_publicity_detail.html',
      ).readAsStringSync();
    });
    final detail = await run([
      'competition',
      'publicity-detail',
      '202354',
      '--type',
      'team',
    ]);
    expect(detail.code, 0, reason: detail.out);
    final detailData = jsonDecode(detail.out)['data'] as Map;
    expect(detailData['view'], 'publicity-detail');
    expect(detailData['type'], 'team');
    expect(detailData['fields'], isNotEmpty);
    expect(detailAdapter.requests, 1);
  });

  test('overview reads the GUI volunteer snapshot without HTTP', () async {
    var listHtml = '''
      <table id="listTable"><tbody><tr>
        <td>1</td><td>社区服务</td><td>同学甲</td><td>同学乙</td><td>学院甲</td>
        <td>社区服务</td><td>2.5</td><td>已通过</td><td>已认定</td><td></td>
      </tr></tbody></table>''';
    final ssp = await seedSsp((request) => switch (request.uri.path) {
      '/admin/tzz/StuVolWork/stu_list.html' => listHtml,
      '/admin/tzz/StuVolWork/downloadInfo.do' => '无登记表',
      _ => throw StateError('unexpected SSP request: ${request.uri.path}'),
    });
    final kernel = AppKernel.instance;
    final calendar = _SspTestAdapter((_) => '<html></html>');
    kernel.schoolCalendarDio.httpClientAdapter = calendar;
    const account = '2202500001';
    final now = DateTime(2026, 11, 4, 10);

    Future<dynamic> cachedCard([List<String> options = const []]) async {
      final result = await run(['overview', '--cached', ...options]);
      expect(result.code, 0, reason: result.out + result.err);
      return jsonDecode(result.out)['data']['cards']['volunteer'];
    }

    final online = await kernel.dashboardVolunteerHours(account: account, now: now);
    expect(online.total, 2.5);
    expect(online.yearKnown, isFalse);
    expect(ssp.requests, 2);
    final calendarRequests = calendar.requests;

    listHtml = '<html><body>服务暂不可用</body></html>';
    await expectLater(
      kernel.dashboardVolunteerHours(account: account, now: now),
      throwsA(isA<SspApiException>()),
    );
    expect(ssp.requests, 3);
    expect(
      await kernel.cachedDashboardVolunteerHours(
        account: account,
        now: DateTime(2027, 11, 4, 10),
      ),
      isNull,
    );

    final card = await cachedCard();
    expect(card['status'], 'ok');
    expect(card['data'], overviewVolunteerHoursData(online));
    expect(card['data']['currentYearHours'], isNull);
    expect(card['meta']['source'], 'cache');
    expect(card['meta']['fetchedAt'], isA<String>());

    await seedAccount(cardNumber: '2202500002');
    final otherCard = await cachedCard(['--account', '2202500002']);
    expect(otherCard['status'], 'unavailable');
    expect(otherCard['error']['code'], 'cache_miss');
    expect(ssp.requests, 3);
    expect(calendar.requests, calendarRequests);
  });

  test(
    'volunteer returns recognized hours and the shared activity details',
    () async {
      final adapter = await seedSsp(
        (request) => switch (request.uri.path) {
          '/admin/tzz/StuVolWork/stu_list.html' =>
            '''
        <table id="listTable"><tbody><tr>
          <td>1</td><td>校园迎新</td><td>同学甲</td><td>同学乙</td><td>学院甲</td>
          <td>校园服务</td><td>2.5</td><td>已通过</td><td>已认定</td><td></td>
        </tr><tr>
          <td>2</td><td>社区服务</td><td>同学甲</td><td>同学乙</td><td>学院甲</td>
          <td>社区服务</td><td>28</td><td>已通过</td><td>已认定</td><td></td>
        </tr></tbody></table>''',
          '/admin/tzz/StuVolWork/downloadInfo.do' => '无登记表',
          _ => throw StateError(
            'unexpected volunteer request: ${request.uri.path}',
          ),
        },
      );
      final result = await run(['volunteer']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['totalHours'], 30.5);
      expect(data['score'], 1.5);
      expect(data['progressFraction'], 0.305);
      expect(data['milestones'], [
        {'hours': 0, 'score': 0, 'reached': true},
        {'hours': 20, 'score': 1, 'reached': true},
        {'hours': 30, 'score': 1.5, 'reached': true},
        {'hours': 50, 'score': 2, 'reached': false},
        {'hours': 100, 'score': 4, 'reached': false},
      ]);
      final activity = (data['activities'] as List).first;
      expect(activity['index'], 1);
      expect(activity['name'], '校园迎新');
      expect(activity['hours'], 2.5);
      expect(activity['recognizedHours'], '2.5');
      expect(activity['recognitionStatus'], '已认定');
      expect(activity['activityTimeText'], '');
      expect(result.out, isNot(contains('<REDACTED>')));
      expect(adapter.requests, 2);
    },
  );

  test(
    'volunteer export saves the shared original without overwriting',
    () async {
      const document = 'SYNTHETIC-WORD-DOCUMENT';
      final adapter = await seedSsp((request) {
        switch (request.uri.path) {
          case '/admin/tzz/StuVolWork/stu_list.html':
            return '''
            <table id="listTable"><tbody><tr>
              <td>1</td><td>校园迎新</td><td>同学甲</td><td>同学乙</td><td>学院甲</td>
              <td>校园服务</td><td>2.5</td><td>已通过</td><td>已认定</td><td></td>
            </tr></tbody></table>''';
          case '/admin/tzz/StuVolWork/downloadInfo.do':
            return document;
          default:
            throw StateError(
              'unexpected volunteer request: ${request.uri.path}',
            );
        }
      });
      final outputPath =
          '${tmp.path}${Platform.pathSeparator}volunteer-export'
          '${Platform.pathSeparator}recognition.doc';

      final result = await run(['volunteer', 'export', '--output', outputPath]);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['path'], outputPath);
      expect(data['fileName'], '志愿服务时长认定登记表.doc');
      expect(data['sizeInBytes'], utf8.encode(document).length);
      expect(await File(outputPath).readAsString(), document);
      expect(adapter.requests, 3); // list, date form, and explicit export.

      final overwrite = await run([
        'volunteer',
        'export',
        '--output',
        outputPath,
      ]);
      expect(overwrite.code, CliErrorCode.usage.exitCode);
      expect(jsonDecode(overwrite.out)['error']['code'], 'usage');
      expect(await File(outputPath).readAsString(), document);
      expect(adapter.requests, 3);
    },
  );

  group('leave draft', () {
    const account = '2202500001';
    const other = '2202500002';
    const values = {
      'type': 'classLeave',
      'leavesNanchang': false,
      'start': '2026-11-04',
      'end': '2026-11-05',
      'reason': '',
      'promised': false,
      'classHours': '',
    };

    Future<File> writeValues([Map<String, Object?> changes = const {}]) =>
        File.fromUri(
          tmp.uri.resolve('leave.json'),
        ).writeAsString(jsonEncode({...values, ...changes}));

    Future<Map<String, dynamic>> fixture() async => jsonDecode(
      await File('test/fixtures/leave/application_protocol.json').readAsString(),
    ) as Map<String, dynamic>;

    KernelOpener withAdapter(_LeaveApplicationAdapter adapter) =>
        ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          await writePlatformGuid(await openPlatformGuidBox(), 'synthetic-guid');
          kernel.leaveDio.httpClientAdapter = adapter;
          return kernel;
        };

    Future<void> saveValidDraft({String type = 'personal'}) async {
      final file = await writeValues({
        'type': type,
        'reason': '示例事由',
        'promised': true,
      });
      final result = await run(['leave', 'draft', 'save', '--values', file.path]);
      expect(result.code, 0, reason: result.out);
    }

    setUp(() async => seedAccount());

    test(
      'shares the GUI store, preserves attachments and isolates accounts',
      () async {
        final gui = ProviderContainer();
        final store = await gui.read(leaveApplicationDraftStoreProvider.future);
        await store.save(
          account,
          LeaveSavedDraft(
            type: LeaveApplicationType.sick,
            leavesNanchang: false,
            start: DateTime(2026, 11, 4),
            end: DateTime(2026, 11, 4),
            reason: '示例事由',
            promised: true,
            classHours: '',
            material: const LeaveMaterial(
              fileName: '示例材料.png',
              filePath: 'synthetic-reference',
              sizeBytes: 42,
            ),
          ),
        );
        gui.dispose();
        final show = await run(['leave', 'draft', 'show', '--cached']);
        expect(show.code, 0, reason: show.out);
        expect(jsonDecode(show.out)['data']['attachment'], {
          'fileName': '示例材料.png',
          'sizeBytes': 42,
        });
        expect(show.out, isNot(contains('synthetic-reference')));

        final file = await writeValues();
        final save = await run([
          'leave',
          'draft',
          'save',
          '--values',
          file.path,
        ]);
        expect(save.code, 0, reason: save.out);
        expect(jsonDecode(save.out)['data']['values'], values);

        await opener()(dataDir: tmp.path, account: null);
        final reopenedGui = ProviderContainer();
        final reopened = await reopenedGui.read(
          leaveApplicationDraftStoreProvider.future,
        );
        expect(reopened.read(account)?.type, LeaveApplicationType.classLeave);
        expect(
          reopened.read(account)?.material?.filePath,
          'synthetic-reference',
        );
        reopenedGui.dispose();

        final otherDraft = await run([
          'leave',
          'draft',
          'show',
          '--cached',
          '--account',
          other,
        ]);
        expect(jsonDecode(otherDraft.out)['data']['values'], isNull);
        final unconfirmed = await run(['leave', 'draft', 'clear']);
        expect(unconfirmed.code, CliErrorCode.usage.exitCode);
        final cleared = await run(['leave', 'draft', 'clear', '--force']);
        expect(cleared.code, 0, reason: cleared.out);
        expect(jsonDecode(cleared.out)['data']['cleared'], isTrue);
        final empty = await run(['leave', 'draft', 'show']);
        expect(jsonDecode(empty.out)['data']['values'], isNull);
      },
    );

    test('rejects invalid wire values and writes with --cached', () async {
      for (final invalid in <Map<String, Object?>>[
        {'start': '2026-02-31'},
        {'promised': 'true'},
        {'type': 'unknown'},
        {
          'material': {'filePath': 'synthetic-reference'},
        },
      ]) {
        final file = await writeValues(invalid);
        final result = await run([
          'leave',
          'draft',
          'save',
          '--values',
          file.path,
        ]);
        expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
      }
      final file = await writeValues();
      final write = await run([
        'leave',
        'draft',
        'save',
        '--values',
        file.path,
        '--cached',
      ]);
      expect(write.code, CliErrorCode.usage.exitCode, reason: write.out);
      final read = await run(['leave', 'draft', 'show']);
      expect(jsonDecode(read.out)['data']['values'], isNull);
    });

    test(
      'preview reuses school defaults and validation without saving or submitting',
      () async {
        final file = await writeValues();
        final args = ['leave', 'draft', 'preview', '--values', file.path];
        final offline = await run([...args, '--cached']);
        expect(offline.code, CliErrorCode.cacheMiss.exitCode);
        final noGuid = await run(args);
        expect(
          noGuid.code,
          CliErrorCode.unavailable.exitCode,
          reason: noGuid.out,
        );

        final protocol = await fixture();
        final adapters = <_LeaveApplicationAdapter>[];
        Future<({int code, String out, String err})> preview(
          List<String> flags,
        ) => run(
          [...args, ...flags],
          kernelOpener: ({dataDir, account}) async {
            final adapter = _LeaveApplicationAdapter(protocol);
            adapters.add(adapter);
            return withAdapter(adapter)(dataDir: dataDir, account: account);
          },
        );
        final result = await preview([]);
        expect(result.code, 0, reason: result.out);
        final data = jsonDecode(result.out)['data'];
        expect(data['days'], 2);
        expect(data['formValid'], isFalse);
        expect(
          data['validationErrors'],
          containsAll(['请填写请假事由', '课假必须填写请假节次', '请阅读并勾选请假承诺']),
        );
        expect(data['applicant']['dormitory'], '示例宿舍1栋101');
        expect(data['applicant']['phone'], isNull);
        expect(data['approvers'], [
          {'username': 'teacher001', 'name': '老师甲'},
        ]);
        expect(
          adapters.first.requests.where(
            (r) => r.uri.path.endsWith('/publicInterfaceFlow'),
          ),
          hasLength(2),
        );
        expect(
          result.out,
          isNot(contains('00000000-0000-4000-8000-000000000001')),
        );
        expect(result.out, isNot(contains('synthetic-token')));

        await writeValues({
          'reason': '示例事由',
          'promised': true,
          'classHours': '第 1 节',
        });
        final sensitive = await preview(['--show-sensitive']);
        expect(sensitive.code, 0, reason: sensitive.out);
        final valid = jsonDecode(sensitive.out)['data'];
        expect(valid['formValid'], isTrue);
        expect(valid['applicant']['phone'], '13800000001');
        final saved = await run(['leave', 'draft', 'show']);
        expect(jsonDecode(saved.out)['data']['values'], isNull);
      },
    );

    test('writes require confirmation, fresh data and a matching identity', () async {
      await saveValidDraft();
      final protocol = await fixture();
      final local = _LeaveApplicationAdapter(protocol);
      for (final args in <List<String>>[
        ['submit', '--approver', 'teacher001'],
        ['submit', '--approver', 'teacher001', '--force', '--no-refresh'],
        ['draft', 'upload', '--file', 'unused.png'],
        ['draft', 'upload', '--file', 'unused.png', '--force', '--cached'],
      ]) {
        final result = await run(['leave', ...args], kernelOpener: withAdapter(local));
        expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
      }
      expect(local.requests, isEmpty);

      final wrongApprover = _LeaveApplicationAdapter(protocol);
      final rejected = await run(
        ['leave', 'submit', '--approver', 'wrong-teacher', '--force'],
        kernelOpener: withAdapter(wrongApprover),
      );
      expect(rejected.code, CliErrorCode.usage.exitCode, reason: rejected.out);
      expect(wrongApprover.flowRequests, 2);
      expect(wrongApprover.submissions, isEmpty);

      final wrongAccount = _LeaveApplicationAdapter(protocol);
      final file = await writeValues({'type': 'personal', 'reason': '示例事由', 'promised': true});
      final mismatch = await run(
        ['leave', 'submit', '--account', other, '--values', file.path,
          '--approver', 'teacher001', '--force'],
        kernelOpener: withAdapter(wrongAccount),
      );
      expect(mismatch.code, CliErrorCode.network.exitCode, reason: mismatch.out);
      expect(mismatch.out, contains('账号不一致'));
      expect(wrongAccount.submissions, isEmpty);
    });

    test('attaches, exports and submits via the shared gateway', () async {
      await saveValidDraft(type: 'sick');
      final protocol = await fixture();
      final input = await File.fromUri(tmp.uri.resolve('leave-material.png'))
          .writeAsBytes([1, 2, 3, 4]);
      final uploader = _LeaveApplicationAdapter(protocol);
      final upload = await run(
        ['leave', 'draft', 'upload', '--file', input.path, '--force'],
        kernelOpener: withAdapter(uploader),
      );
      expect(upload.code, 0, reason: upload.out);
      expect(jsonDecode(upload.out)['data']['draftSaved'], isTrue);
      expect(uploader.uploads, 1);
      final saved = await run(['leave', 'draft', 'show']);
      expect(jsonDecode(saved.out)['data']['attachment']['sizeBytes'], 4);
      expect(saved.out, isNot(contains('/synthetic/path.png')));

      final output = File.fromUri(tmp.uri.resolve('leave-export.png'));
      final exporter = _LeaveApplicationAdapter(protocol);
      final exportArgs = ['leave', 'draft', 'attachment', '--output', output.path];
      final export = await run(exportArgs, kernelOpener: withAdapter(exporter));
      expect(export.code, 0, reason: export.out);
      expect(await output.readAsBytes(), [1, 2, 3, 4]);
      final overwrite = await run(exportArgs, kernelOpener: withAdapter(exporter));
      expect(overwrite.code, CliErrorCode.usage.exitCode, reason: overwrite.out);

      final prefill = await File.fromUri(tmp.uri.resolve('leave-prefill.json'))
          .writeAsString(jsonEncode({'dormitory': '示例宿舍2栋202', 'phone': '13800000003'}));
      final previewer = _LeaveApplicationAdapter(protocol);
      final preview = await run(
        ['leave', 'draft', 'preview', '--prefill', prefill.path],
        kernelOpener: withAdapter(previewer),
      );
      expect(preview.code, 0, reason: preview.out);
      final applicant = jsonDecode(preview.out)['data']['applicant'];
      expect(applicant['dormitory'], '示例宿舍2栋202');
      expect(applicant['phone'], isNull);

      final submitter = _LeaveApplicationAdapter(protocol);
      final submit = await run(
        ['leave', 'submit', '--approver', 'teacher001', '--force', '--prefill', prefill.path],
        kernelOpener: withAdapter(submitter),
      );
      expect(submit.code, 0, reason: submit.out);
      expect(jsonDecode(submit.out)['data']['draftCleared'], isTrue);
      final request = submitter.submissions.single;
      expect(request['actorLookup.nextActorUsername'], 'teacher001');
      expect(request['building_dormitory'], '示例宿舍2栋202');
      expect(request['my_phone'], '13800000003');
      expect(request['leave_file'], startsWith('/synthetic/path.png|'));
      expect(submit.out, isNot(contains('13800000003')));
      final cleared = await run(['leave', 'draft', 'show']);
      expect(jsonDecode(cleared.out)['data']['values'], isNull);
    });

    test('ambiguous responses do not retry or clear the draft', () async {
      await saveValidDraft();
      final protocol = await fixture();
      final delayed = Completer<Object?>();
      for (final (respond, flags) in <(Future<Object?> Function(RequestOptions), List<String>)>[
        ((options) async => throw DioException(
          requestOptions: options, type: DioExceptionType.connectionError,
        ), []),
        ((_) async => {'code': 1, 'result': {}}, []),
        ((_) => delayed.future, ['--timeout', '1']),
      ]) {
        final adapter = _LeaveApplicationAdapter(protocol, onSubmit: respond);
        final result = await run(
          ['leave', 'submit', '--force', '--approver', 'teacher001', ...flags],
          kernelOpener: withAdapter(adapter),
        );
        expect(result.code, CliErrorCode.outcomeUnknown.exitCode, reason: result.out);
        expect(jsonDecode(result.out)['error']['code'], 'outcome_unknown');
        expect(adapter.submissions, hasLength(1));
        final saved = await run(['leave', 'draft', 'show']);
        expect(jsonDecode(saved.out)['data']['values']['reason'], '示例事由');
      }
      delayed.complete({'code': 1, 'result': {}});
    });
  });

  group('leave proof', () {
    Future<({int code, String out, String err})> download(
      File output,
      _LeaveProofAdapter adapter, {
      bool withGuid = true,
      List<String> extra = const [],
    }) => run(
      ['leave', 'proof', 'synthetic-leave', '--output', output.path, ...extra],
      kernelOpener: ({String? dataDir, String? account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        if (withGuid) {
          await writePlatformGuid(
            await openPlatformGuidBox(),
            'synthetic-guid',
          );
        }
        kernel.leaveDio.httpClientAdapter = adapter;
        return kernel;
      },
    );

    File proofFile() =>
        File([tmp.path, 'proof', 'signed.pdf'].join(Platform.pathSeparator));

    setUp(() async => seedAccount());

    test(
      'rejects an invalid output format before the school request',
      () async {
        final adapter = _LeaveProofAdapter();
        final result = await download(
          proofFile(),
          adapter,
          extra: ['--format', 'jpeg'],
        );
        expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
        expect(adapter.requests, isEmpty);
      },
    );

    final pdfiumPath = Platform.environment['PDFIUM_PATH'];
    final hasPdfium = pdfiumPath != null && File(pdfiumPath).existsSync();

    test(
      'PNG reports unavailable without a local PDFium library',
      () async {
        final output = proofFile();
        final adapter = _LeaveProofAdapter();
        final result = await download(
          output,
          adapter,
          extra: ['--format', 'png'],
        );
        expect(
          result.code,
          CliErrorCode.unavailable.exitCode,
          reason: result.out,
        );
        expect(
          jsonDecode(result.out)['error']['hint'],
          contains('PDFIUM_PATH'),
        );
        expect(adapter.requests, isEmpty);
        expect(await output.parent.exists(), isFalse);
      },
      skip: !hasPdfium && pdfiumPath != null
          ? false
          : 'Set PDFIUM_PATH to a missing file.',
    );

    test(
      'PNG renders both pages of the same official proof in order',
      () async {
        Uint8List page(img.Color color) => img.encodePng(
          img.fill(img.Image(width: 20, height: 9), color: color),
        );
        final adapter = _LeaveProofAdapter(
          pdfBytes: await imagesToPdf([
            page(img.ColorRgb8(255, 0, 0)),
            page(img.ColorRgb8(0, 0, 255)),
          ]),
        );
        final output = File.fromUri(
          proofFile().parent.uri.resolve('signed.png'),
        );
        final result = await download(output, adapter, extra: ['--format=png']);
        expect(result.code, 0, reason: result.out);
        final bytes = await output.readAsBytes();
        expect(jsonDecode(result.out)['data'], {
          'path': output.path,
          'fileName': '同学甲2026-11-04申请的学生请假证明.png',
          'mimeType': 'image/png',
          'sizeInBytes': bytes.length,
        });
        final png = img.decodePng(bytes)!;
        final top = png.getPixel(png.width ~/ 2, png.height ~/ 4);
        final bottom = png.getPixel(png.width ~/ 2, png.height * 3 ~/ 4);
        expect(top.r, greaterThan(230));
        expect(top.b, lessThan(25));
        expect(bottom.r, lessThan(25));
        expect(bottom.b, greaterThan(230));
        expect(adapter.requests, hasLength(5));
      },
      skip: hasPdfium ? false : 'Set PDFIUM_PATH to a local PDFium library.',
    );

    test('saves the original bytes using the detail applicant', () async {
      final output = proofFile();
      final adapter = _LeaveProofAdapter();
      final result = await download(output, adapter);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'path': output.path,
        'fileName': '同学甲2026-11-04申请的学生请假证明.pdf',
        'mimeType': 'application/pdf',
        'sizeInBytes': _LeaveProofAdapter.pdf.length,
      });
      expect(await output.readAsBytes(), _LeaveProofAdapter.pdf);
      expect(adapter.requests, hasLength(5));
      expect(adapter.requests[3].data['wxUsername'], '2202500001');
      expect(adapter.requests.last.uri.pathSegments, [
        'signPdf',
        'studentLeaveCertificate',
        '2202500002',
        'synthetic-leave',
        '同学甲2026-11-04申请的学生请假证明.pdf',
      ]);
    });

    test('refuses an existing output without contacting the school', () async {
      final output = await proofFile().create(recursive: true);
      await output.writeAsString('keep this file');
      final adapter = _LeaveProofAdapter();
      final result = await download(output, adapter);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
      expect(adapter.requests, isEmpty);
      expect(await output.readAsString(), 'keep this file');
    });

    test('reports the missing GUID without making a request', () async {
      final output = proofFile();
      final adapter = _LeaveProofAdapter();
      final result = await download(output, adapter, withGuid: false);
      expect(
        result.code,
        CliErrorCode.unavailable.exitCode,
        reason: result.out,
      );
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(adapter.requests, isEmpty);
      expect(await output.parent.exists(), isFalse);
    });

    test('does not write a non-PDF response to disk', () async {
      final output = proofFile();
      final adapter = _LeaveProofAdapter(isPdf: false);
      final result = await download(output, adapter);
      expect(result.code, CliErrorCode.network.exitCode, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'network_failed');
      expect(adapter.requests, hasLength(5));
      expect(await output.parent.exists(), isFalse);
    });

    test('does not request a proof for a rejected application', () async {
      final output = proofFile();
      final adapter = _LeaveProofAdapter(status: '不同意');
      final result = await download(output, adapter);
      expect(
        result.code,
        CliErrorCode.unavailable.exitCode,
        reason: result.out,
      );
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(adapter.requests, hasLength(4));
      expect(
        adapter.requests.last.uri.path,
        endsWith('getApplicationForLeaveInfo'),
      );
      expect(await output.parent.exists(), isFalse);
    });
  });

  test(
    'second-class combines the report and the credit warning board',
    () async {
      var reportStudentId = '2202500001';
      String respond(RequestOptions request) => switch (request.uri.path) {
          '/admin/tzz/dektRecordSummary/schoolReport.html' =>
            '''
        <table>
          <tr><td>姓名</td><td>同学甲</td><td>学号</td><td>$reportStudentId</td><td>学院</td><td>学院甲</td></tr>
          <tr><td>性别</td><td>男</td><td>班级</td><td>班级甲</td><td>专业</td><td>专业甲</td></tr>
          <tr><td>获奖年份</td><td>项目</td><td>学分</td><td>平台</td></tr>
          <tr><td>2026</td><td>校园迎新</td><td>1.5</td><td>志愿服务</td></tr>
          <tr><td>总学分</td><td>1.5</td><td>有效学分</td><td>1.25</td></tr>
        </table>''',
          '/admin/common/index.html' =>
            '''
        <table>
          <tr><th>板块名称</th><th>已获学分</th><th>应获学分</th><th>标准</th><th>是否达标</th></tr>
          <tr><td>志愿服务</td><td>1.25</td><td>2</td><td>示例标准</td><td>未达标</td></tr>
          <tr><td>校园文化</td><td>0.25</td><td></td><td></td><td></td></tr>
          <tr><td>总计</td><td>1.25</td><td>5</td><td></td><td>未达标</td></tr>
        </table>''',
          _ => throw StateError(
            'unexpected second-class request: ${request.uri.path}',
          ),
      };
      final adapter = await seedSsp(respond);
      final result = await run(['second-class']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['totalCredit'], 1.5);
      expect(data['validCredit'], 1.25);
      expect((data['records'] as List).single['project'], '校园迎新');
      expect(data['board']['totalRequired'], 5);
      expect(data['board']['totalPassed'], isFalse);
      expect(data['board']['progressFraction'], 0.3);
      final rows = data['board']['rows'] as List;
      expect(rows.first['earned'], 1.25);
      expect(rows.first['progressFraction'], 0.625);
      expect(rows.last, containsPair('progressFraction', null));
      expect(data, isNot(contains('student')));
      expect(result.out, isNot(contains('同学甲')));
      expect(result.out, isNot(contains('<REDACTED>')));
      expect(adapter.requests, 2);

      final unconfirmedAdapter = await seedSsp(respond);
      final unconfirmed = await run(['second-class', '--show-sensitive']);
      expect(jsonDecode(unconfirmed.out)['error']['code'], 'usage');
      expect(unconfirmedAdapter.requests, 0);

      final confirmedAdapter = await seedSsp(respond);
      final confirmed = await run(['second-class', '--show-sensitive', '--force']);
      expect(confirmed.code, 0, reason: confirmed.out);
      expect(jsonDecode(confirmed.out)['data']['student'], {
        'name': '同学甲',
        'studentId': '2202500001',
        'className': '班级甲',
        'major': '专业甲',
        'college': '学院甲',
      });
      expect(confirmedAdapter.requests, 2);

      reportStudentId = '2202500002';
      final mismatchedAdapter = await seedSsp(respond);
      final mismatched = await run(['second-class', '--show-sensitive', '--force']);
      expect(jsonDecode(mismatched.out)['error']['code'], 'unavailable');
      expect(mismatched.out, isNot(contains('同学甲')));
      expect(mismatched.out, isNot(contains(reportStudentId)));
      expect(mismatchedAdapter.requests, 2);
    },
  );

  test(
    'jh-read reuses the saved SSP session and excludes same-name students',
    () async {
      const account = '2202500001';
      const other = '2202500002';
      final kernel = await AppKernel.open(dataDir: tmp.path);
      final accounts = await kernel.accountRepository();
      await accounts.saveAccount(
        const Account(
          cardNumber: account,
          password: 'Test123456',
          displayName: '同学甲',
        ),
      );
      await kernel.setCurrentAccount(account);
      final sessions = SspAuthLocalDataSource(await kernel.box(sspAuthBoxName));
      await sessions.saveSessionId(account, '<REDACTED>');
      String row(String id, String credit) =>
          '<tr><td></td><td>1</td>'
          '<td>$id</td><td>同学甲</td><td>学院甲</td><td>班级甲</td>'
          '<td>蛟湖阅读学分</td><td>是</td><td>是</td><td>$credit</td><td></td></tr>';
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/admin/tzz/puVolunteer/read_list.html');
        expect(request.queryParameters['search_like_studentInfo.name'], '同学甲');
        expect(request.headers['Cookie'], 'JSESSIONID=<REDACTED>');
        return '<table id="listTable"><tbody>'
            '${row(other, '0')}${row(account, '1')}</tbody></table>';
      });
      Future<({int code, String out, String err})> jhRead(List<String> args) =>
          run(['jh-read', ...args], kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.sspDio.httpClientAdapter = adapter;
            return opened;
          });

      final result = await jhRead([]);
      expect(result.code, 0, reason: result.out);
      final records = jsonDecode(result.out)['data']['records'] as List;
      expect(records, hasLength(1));
      expect(records.single['credit'], '1');
      expect(records.single.keys,
          unorderedEquals(['bonusName', 'entryLearning', 'borrowQualified', 'credit']));
      expect(result.out, isNot(contains(other)));
      expect(result.out, isNot(contains('<REDACTED>')));
      expect(adapter.requests, 1);

      final sensitive = await jhRead(['--show-sensitive']);
      expect(sensitive.code, 0, reason: sensitive.out);
      final fullRecords = jsonDecode(sensitive.out)['data']['records'] as List;
      expect(fullRecords, [
        {
          ...records.single,
          'studentId': account,
          'name': '同学甲',
          'college': '学院甲',
          'className': '班级甲',
        },
      ]);
      expect(sensitive.out, isNot(contains(other)));
      expect(sensitive.out, isNot(contains('<REDACTED>')));
      expect(adapter.requests, 2);
    },
  );

  test('cxstar session manages the shared fallback token offline without disclosure', () async {
    const token = 'synthetic-cxstar-manual-secret';
    final noNetwork = _SspTestAdapter((_) => fail('unexpected network request'));
    Future<AppKernel> local({String? dataDir, String? account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.loginDio.httpClientAdapter = noNetwork;
      kernel.cxstarDio.httpClientAdapter = noNetwork;
      kernel.cxstarAuthDio.httpClientAdapter = noNetwork;
      return kernel;
    }

    Future<void> status(bool configured) async {
      final result = await run(['cxstar', 'session', 'status', '--cached'],
          kernelOpener: local);
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out);
      expect(envelope['data'], {
        'manualTokenConfigured': configured,
        'scope': 'installation',
      });
      expect(envelope['meta']['account'], isNull);
      expect(result.out + result.err, isNot(contains(token)));
    }

    await status(false);
    final changed = await run(['cxstar', 'session', 'set-token', '--verbose'],
        kernelOpener: local, readInputLine: () async => '  $token  ');
    expect(changed.code, 0, reason: changed.out);
    expect(changed.out + changed.err, isNot(contains(token)));
    final kernel = await opener()();
    expect(await kernel.cxstarManualTokenConfigured(), isTrue);
    expect((await kernel.box('cxstar')).get('token'), token);
    await status(true);

    final cleared = await run(['cxstar', 'session', 'clear-token'], kernelOpener: local);
    expect(cleared.code, 0, reason: cleared.out);
    await status(false);
    final reopened = await opener()();
    await reopened.setCxstarManualToken(token);
    await status(true);
    expect(noNetwork.requests, 0);
  });

  test('cxstar session rejects scoped fallback and cached writes without reading input', () async {
    const token = 'synthetic-stdin-only-secret';
    for (final args in [
      ['set-token', '--account', '2202500001'],
      ['clear-token', '--account', '2202500001'],
      ['status', '--account', '2202500001'],
      ['set-token', token],
      ['set-token', '--token', token],
      ['set-token', '--cached'],
      ['clear-token', '--cached'],
      ['renew', '--cached'],
    ]) {
      final result = await run(['cxstar', 'session', ...args, '--verbose'],
          readInputLine: () async => fail('must not read stdin'));
      expect(result.code, 2, reason: result.out);
      expect(result.out + result.err, isNot(contains(token)));
    }
    final blank = await run(['cxstar', 'session', 'set-token'],
        readInputLine: () async => '  ');
    expect(blank.code, 2);
    final failure = await run(['cxstar', 'session', 'set-token', '--verbose'],
        readInputLine: () async => throw StateError(token));
    expect(failure.code, 2);
    expect(failure.out + failure.err, isNot(contains(token)));

    final terminal = await run(['cxstar', 'session', 'set-token'],
        inputIsTerminal: true,
        readInputLine: () async => fail('must not use an echoing reader'),
        readSecretLine: () async => token);
    expect(terminal.code, 0, reason: terminal.out);
    expect(terminal.err, contains('输入不回显'));
    expect(terminal.out + terminal.err, isNot(contains(token)));
  });

  test('cxstar session renew replaces only the selected account on success', () async {
    const target = '2202500001';
    const other = '2202500002';
    const oldToken = 'synthetic-cxstar-old-token';
    const otherToken = 'synthetic-cxstar-other-token';
    const tgc = 'synthetic-cxstar-tgc';
    const ticket = 'synthetic-cxstar-ticket';
    const fresh = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    final kernel = AppKernel.instance;
    await AuthLocalDataSource(await kernel.box(authBoxName)).saveTgc(target, tgc);
    final box = await kernel.box('cxstar');
    await box.put('cxstar_tk_$target', oldToken);
    await box.put('cxstar_tk_$other', otherToken);
    await kernel.setCxstarManualToken('synthetic-cxstar-manual-token');

    var reject = true;
    final cas = _SspTestAdapter((request) {
      expect(request.uri.path, '/cas/login');
      expect(request.headers['Cookie'], contains(tgc));
      return '';
    }, location: (_) => 'https://ua.cxstar.com/uniauth/outLogin/login517?ticket=$ticket');
    final platform = _SspTestAdapter((request) {
      expect(request.uri.queryParameters['ticket'], ticket);
      if (reject) throw StateError('synthetic error containing $ticket and $fresh');
      return '';
    }, setCookie: (_) => 'mtoken=$fresh; Path=/');
    Future<({int code, String out, String err})> renew() async {
      final result = await run([
        'cxstar', 'session', 'renew', '--account', target, '--verbose',
      ], kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.loginDio.httpClientAdapter = cas;
        opened.cxstarAuthDio.httpClientAdapter = platform;
        return opened;
      });
      for (final secret in [oldToken, otherToken, fresh, tgc, ticket]) {
        expect(result.out + result.err, isNot(contains(secret)));
      }
      return result;
    }

    expect((await renew()).code, CliErrorCode.auth.exitCode);
    expect((await (await opener()()).box('cxstar')).get('cxstar_tk_$target'), oldToken);
    reject = false;
    final renewed = await renew();
    expect(renewed.code, 0, reason: renewed.out);
    expect(jsonDecode(renewed.out)['data'], {'renewed': true});
    final reopened = await opener()();
    final tokens = await reopened.box('cxstar');
    expect(tokens.get('cxstar_tk_$target'), fresh);
    expect(tokens.get('cxstar_tk_$other'), otherToken);
    expect(await reopened.cxstarManualTokenConfigured(), isTrue);
    expect((await reopened.currentAccountRecord())?.cardNumber, other);
    expect(cas.requests, greaterThan(1));
    expect(platform.requests, greaterThan(1));
  });

  test('cxstar bookshelf uses the personal session and GUI search scope', () async {
    const account = '2202500001';
    const token = 'synthetic-manual-token';
    await seedAccount(cardNumber: account);
    final box = await AppKernel.instance.box('cxstar');
    // A valid-shaped local token prevents this test from reaching CAS.
    const cached = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    await box.put('cxstar_tk_$account', cached);
    await box.put('token', token);
    var shared = false;
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      final path = request.uri.path;
      final query = request.uri.queryParameters;
      if (path == '/api/user') {
        final auth = request.headers['Authorization'];
        expect(auth, anyOf('Bearer $cached', 'Bearer $token'));
        return jsonEncode({
          'schoolId': 'test-institution',
          'userName': shared || auth == 'Bearer $cached' ? 'IPUSER-test' : '同学甲',
        });
      }
      expect(query['pinst'], 'test-institution');
      if (path == '/api/system/categories') {
        expect(request.headers['Authorization'], 'Bearer $token');
        return '{"total":45,"collegeName":"示例书架","clc":['
            '{"id":"A","name":"分类甲","children":[{"id":"A1","name":"子分类"}]}]}';
      }
      if (path == '/api/system/hotSearch') return '{"data":["测试词"]}';
      expect(path, anyOf('/api/categories/0/books', '/api/categories/A1/books'));
      expect(request.headers['Authorization'], 'Bearer $token');
      expect(query['page'], '2');
      expect(query['size'], '20');
      expect(query['keyword'], path.contains('/0/') ? '测试词' : '');
      return '{"total":45,"data":[{"id":"book-1","title":"<em>测试词</em>"}]}';
    });
    Future<({int code, String out, String err})> cxstar(List<String> args) =>
        run(['cxstar', ...args], kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.cxstarDio.httpClientAdapter = adapter;
          return kernel;
        });

    final categories = await cxstar(['categories']);
    expect(categories.code, 0, reason: categories.out);
    final group = (jsonDecode(categories.out)['data']['groups'] as List).single;
    expect(group['roots'][0]['children'][0]['id'], 'A1');
    final hot = await cxstar(['hot-search']);
    expect(hot.code, 0, reason: hot.out);
    expect(jsonDecode(hot.out)['data']['keywords'], ['测试词']);
    for (final args in [['books', 'A1'], ['search', '测试词']]) {
      final page = await cxstar([...args, '--page', '2']);
      expect(page.code, 0, reason: page.out);
      final data = jsonDecode(page.out)['data'];
      expect(data['books'][0]['title'], '测试词');
      expect(data['page'], 2);
      expect(data['hasMore'], isTrue);
      expect(page.out, isNot(contains(token)));
    }
    final requests = adapter.requests;
    expect((await cxstar(['books', 'A1', '--page', '0'])).code, 2);
    expect((await cxstar(['books', '../example'])).code, 2);
    expect(adapter.requests, requests);
    shared = true;
    final rejected = await cxstar(['categories']);
    expect(rejected.code, 4, reason: rejected.out);
    expect(jsonDecode(rejected.out)['error']['code'], 'auth_failed');
    expect(adapter.requests, requests + 2);
  });

  test('cxstar book metadata never opens or updates a reading session', () async {
    const account = '2202500001';
    const cached = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('cxstar')).put('cxstar_tk_$account', cached);
    var progress = '{"page":"13"}';
    var failProgress = false;
    final paths = <String>[];
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      paths.add(path);
      expect(request.method, 'GET');
      expect(request.headers['Authorization'], 'Bearer $cached');
      switch (path) {
        case '/api/user':
          return '{"schoolId":"test-institution","userName":"同学甲"}';
        case '/api/books/book-1/catalog':
          expect(request.uri.queryParameters['filetype'], '0');
          return '{"data":[{"title":"目录","children":[{"title":"第一章","page":5}]}]}';
        case '/api/books/book-1/read/progress':
          if (failProgress) return '<html>Unavailable</html>';
          return progress;
        case '/api/books/book-1/readreport':
          return '{"code":"0","data":{"bookRuid":"book-1","title":"示例书",'
              '"readMinutes":"14","isFinish":false,"finishReadTime":"2026年09月15日",'
              '"logId":"synthetic-private-log"}}';
        default:
          fail('Unexpected reader request: $path');
      }
    });
    Future<({int code, String out, String err})> cxstar(List<String> args) =>
        run(['cxstar', ...args], kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.cxstarDio.httpClientAdapter = adapter;
          return kernel;
        });

    final catalog = await cxstar(['catalog', 'book-1']);
    expect(catalog.code, 0, reason: catalog.out);
    final root = (jsonDecode(catalog.out)['data']['entries'] as List).single;
    expect(root['jumpable'], isFalse);
    expect(root['children'], [
      {'title': '第一章', 'page': 5, 'jumpable': true, 'children': []},
    ]);

    final resume = await cxstar(['progress', 'book-1']);
    expect(resume.code, 0, reason: resume.out);
    expect(jsonDecode(resume.out)['data']['page'], 13);
    progress = '{}';
    final empty = await cxstar(['progress', 'book-1']);
    expect(empty.code, 0, reason: empty.out);
    expect(jsonDecode(empty.out)['data']['page'], isNull);
    failProgress = true;
    final failed = await cxstar(['progress', 'book-1']);
    expect(failed.code, isNonZero, reason: failed.out);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');

    final result = await cxstar(['report', 'book-1']);
    expect(result.code, 0, reason: result.out);
    final report = jsonDecode(result.out)['data']['report'];
    expect(report['finished'], isTrue);
    expect(report['readMinutes'], 14);
    expect(result.out, isNot(contains(cached)));
    expect(result.out, isNot(contains('synthetic-private-log')));
    expect(paths, [
      '/api/user', '/api/books/book-1/catalog',
      for (var i = 0; i < 3; i++) ...['/api/user', '/api/books/book-1/read/progress'],
      '/api/user', '/api/books/book-1/readreport',
    ]);
    final requests = adapter.requests;
    expect((await cxstar(['report', '../example'])).code, 2);
    expect((await cxstar(['progress', 'book-1', '--page', '2'])).code, 2);
    expect(adapter.requests, requests);
  });

  test('cxstar explicitly saves a page that progress can read back', () async {
    const account = '2202500001';
    const cached = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    const logId = 'synthetic-private-log';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('cxstar')).put('cxstar_tk_$account', cached);
    var savedPage = 3;
    var ambiguousReceipt = false;
    final adapter = _SspTestAdapter((request) {
      expect(request.headers['Authorization'], 'Bearer $cached');
      switch (request.uri.path) {
        case '/api/user':
          return '{"schoolId":"test-institution","userName":"同学甲"}';
        case '/api/books/book-1/read':
          expect(request.uri.queryParameters['pinst'], 'test-institution');
          return '{"title":"示例书","totalPage":24,"logId":"$logId"}';
        case '/api/books/book-1/read/progress':
          if (request.method == 'GET') return '{"page":$savedPage}';
          expect(request.method, 'POST');
          final payload = request.data as Map;
          expect(payload['logId'], logId);
          savedPage = payload['page'] as int;
          return ambiguousReceipt ? '<html>$logId</html>' : '';
        default:
          fail('Unexpected reader request: ${request.uri.path}');
      }
    });
    Future<({int code, String out, String err})> cxstar(List<String> args) =>
        run(['cxstar', ...args], kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.cxstarDio.httpClientAdapter = adapter;
          return kernel;
        });

    final changed = await cxstar(['set-progress', 'book-1', '8', '--force', '--verbose']);
    expect(changed.code, 0, reason: changed.out);
    expect(jsonDecode(changed.out)['data'], {'bookId': 'book-1', 'page': 8, 'saved': true});
    expect(changed.out + changed.err, isNot(contains(cached)));
    expect(changed.out + changed.err, isNot(contains(logId)));
    final readBack = await cxstar(['progress', 'book-1']);
    expect(readBack.code, 0, reason: readBack.out);
    expect(jsonDecode(readBack.out)['data']['page'], 8);

    final beforeInvalid = adapter.requests;
    for (final args in [
      ['set-progress', 'book-1', '9'],
      ['set-progress', 'book-1', '9', '--force=false'],
      ['set-progress', 'book-1', '0', '--force'],
      ['set-progress', '../book-1', '9', '--force'],
      ['set-progress', 'book-1', '9', '--force', '--account'],
    ]) {
      final invalid = await cxstar(args);
      expect(invalid.code, 2, reason: invalid.out);
    }
    expect(adapter.requests, beforeInvalid);
    final outside = await cxstar(['set-progress', 'book-1', '25', '--force']);
    expect(outside.code, 2, reason: outside.out);
    expect(jsonDecode((await cxstar(['progress', 'book-1'])).out)['data']['page'], 8);

    ambiguousReceipt = true;
    final uncertain = await cxstar(['set-progress', 'book-1', '10', '--force', '--verbose']);
    expect(uncertain.code, 7, reason: uncertain.out);
    expect(jsonDecode(uncertain.out)['error']['code'], 'outcome_unknown');
    expect(uncertain.out + uncertain.err, isNot(contains(logId)));
    expect(jsonDecode((await cxstar(['progress', 'book-1'])).out)['data']['page'], 10);
  });

  group('cxstar page export', () {
    const account = '2202500001';
    const cached = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    late Uint8List pdf;
    late List<String> requests;

    setUp(() async {
      final fixture = await File('test/fixtures/cxstar_red_page.pdf.base64').readAsString();
      // Synthetic AES-128 PDF: a red 100×50 pt page encrypted for book-1, page 2.
      pdf = base64Decode(fixture.replaceAll(RegExp(r'\s+'), ''));
      requests = [];
      await seedAccount(cardNumber: account);
      await (await AppKernel.instance.box('cxstar')).put('cxstar_tk_$account', cached);
    });

    Future<({int code, String out, String err})> exportPage(
      File output, List<String> flags, {int page = 2}
    ) async {
      final adapter = _SspTestAdapter((request) {
        final path = request.uri.path;
        requests.add(path);
        switch (path) {
          case '/api/user':
            return '{"schoolId":"test-institution","userName":"同学甲"}';
          case '/api/books/book-1/read':
            return '{"title":"示例书","totalPage":24,"logId":"synthetic-log"}';
          case '/api/books/book-1/pdfContent':
            expect(request.uri.queryParameters['pageno'], '$page');
            return '';
          default:
            fail('Unexpected page export request: $path');
        }
      }, encode: (request, body) =>
          request.uri.path.endsWith('/pdfContent') ? pdf : utf8.encode(body),
        contentTypeFor: (request) => request.uri.path.endsWith('/pdfContent')
            ? 'application/pdf' : 'application/json',
      );
      return run([
        'cxstar', 'page', 'book-1', '$page', '--output', output.path, ...flags,
      ], kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.cxstarDio.httpClientAdapter = adapter;
        return kernel;
      });
    }

    const expectedRequests = [
      '/api/user', '/api/books/book-1/read', '/api/books/book-1/pdfContent',
    ];

    test('keeps the original encrypted PDF by default', () async {
      final output = File(p.join(tmp.path, 'page.pdf'));
      final result = await exportPage(output, ['--force']);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data['format'], 'pdf');
      expect(data['encrypted'], true);
      expect(data['openPassword'], matches(r'^[0-9a-f]{32}$'));
      expect(await output.readAsBytes(), pdf);
      expect(requests, expectedRequests);
    });

    test('rejects missing confirmation, unsupported formats and existing files before I/O', () async {
      final output = File(p.join(tmp.path, 'page.png'));
      expect((await exportPage(output, ['--format', 'png'])).code, 2);
      expect((await exportPage(output, ['--force', '--format', 'gif'])).code, 2);
      await output.writeAsString('keep');
      expect((await exportPage(output, ['--force', '--format', 'png'])).code, 2);
      expect(await output.readAsString(), 'keep');
      expect(requests, isEmpty);
    });

    final pdfiumPath = Platform.environment['PDFIUM_PATH'];
    final hasPdfium = pdfiumPath != null && File(pdfiumPath).existsSync();
    test('renders the fetched encrypted page without repeating the reading request', () async {
      final output = File(p.join(tmp.path, 'page.png'));
      final result = await exportPage(output, ['--force', '--format', 'png']);
      expect(result.code, 0, reason: result.out + result.err);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data['format'], 'png');
      expect(data['encrypted'], false);
      expect(data.containsKey('openPassword'), false);
      expect(data['heartbeatStarted'], false);
      expect(data['progressSaved'], false);
      final png = img.decodePng(await output.readAsBytes())!;
      expect((png.width, png.height), (2400, 1200));
      final pixel = png.getPixel(1200, 600);
      expect((pixel.r, pixel.g, pixel.b), (255, 0, 0));
      expect(requests, expectedRequests);
    }, skip: hasPdfium ? false : 'Set PDFIUM_PATH to a local PDFium library.');

    test('fails cleanly when the expected page password does not open the response', () async {
      final output = File(p.join(tmp.path, 'missing', 'page.png'));
      final result = await exportPage(output, ['--force', '--format', 'png'], page: 3);
      expect(result.code, 4, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'network_failed');
      expect(await output.parent.exists(), false);
      expect(requests, expectedRequests);
    }, skip: hasPdfium ? false : 'Set PDFIUM_PATH to a local PDFium library.');

    test('requires local PDFium before fetching a page for PNG', () async {
      final output = File(p.join(tmp.path, 'missing', 'page.png'));
      final result = await exportPage(output, ['--force', '--format', 'png']);
      expect(result.code, 6, reason: result.out);
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(await output.parent.exists(), false);
      expect(requests, isEmpty);
    }, skip: !hasPdfium && pdfiumPath != null ? false : 'Set PDFIUM_PATH to a missing file.');
  });

  test('cxstar foreground reader navigates, reports credited minutes and closes cleanly', () async {
    const account = '2202500001';
    const cached = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0'
        '.synthetic_signature_only';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('cxstar')).put('cxstar_tk_$account', cached);
    final input = StreamController<String>();
    final nextHeartbeat = Completer<void Function()>();
    final initialStats = Completer<void>();
    final failedRefresh = Completer<void>();
    final recoveredStats = Completer<void>();
    var savedPage = 2;
    var summaryRequests = 0;
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/api/user':
          return '{"schoolId":"test-institution","userName":"同学甲"}';
        case '/api/user/readsummary':
          expect(request.method, 'GET');
          expect(request.headers['Authorization'], 'Bearer ' + cached);
          return switch (++summaryRequests) {
            1 => '{"todayReadMinutes":17}',
            2 => 'temporarily unavailable',
            _ => '{"todayReadMinutes":21}',
          };
        case '/api/books/book-1/read':
          return '{"title":"示例书","totalPage":24,"logId":"synthetic-log"}';
        case '/api/books/book-1/catalog':
          return '{"data":[{"title":"目录","children":[{"title":"示例章","page":8}]}]}';
        case '/api/books/book-1/read/progress':
          if (request.method == 'GET') return '{"page":$savedPage}';
          savedPage = (request.data as Map)['page'] as int;
          return '';
        case '/api/books/book-1/pdfContent':
          return 'synthetic-pdf-' + request.uri.queryParameters['pageno']!;
        default:
          fail('Unexpected reader request: ' + request.uri.path);
      }
    }, contentType: 'application/pdf');
    final outputDir = Directory(tmp.path + Platform.pathSeparator + 'reading');
    final pending = runZoned(
      () => run([
        'cxstar', 'read', 'book-1', '--output-dir', outputDir.path, '--force',
        '--verbose',
      ], inputLines: input.stream, inputIsTerminal: true,
          onDiagnostic: (line) {
        final text = line.toString();
        if (text.contains('今日已计阅读 17 分钟')) initialStats.complete();
        if (text.contains('保留上次统计')) failedRefresh.complete();
        if (text.contains('今日已计阅读 21 分钟')) recoveredStats.complete();
      }, kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.cxstarDio.httpClientAdapter = adapter;
        return kernel;
      }),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createPeriodicTimer(zone, duration, callback);
          if (duration == const Duration(seconds: 60)) {
            nextHeartbeat.complete(() => zone.runUnary(callback, timer));
          }
          return timer;
        },
      ),
    );
    const testDeadline = Duration(seconds: 5);
    try {
      final tick = await nextHeartbeat.future.timeout(testDeadline);
      await initialStats.future.timeout(testDeadline);
      tick();
      await failedRefresh.future.timeout(testDeadline);
      input.add('next');
      input.add('prev');
      input.add('catalog');
      input.add('goto 8');
      input.add('goto 1');
      input.add('prev');
      input.add('goto 25');
      input.add('goto 2');
      tick();
      await recoveredStats.future.timeout(testDeadline);
    } finally {
      input.add('quit');
      unawaited(input.close());
    }
    final result = await pending;
    expect(result.code, 0, reason: result.out + result.err);
    final data = jsonDecode(result.out)['data'] as Map;
    expect(data['pages'], [2, 3, 8, 1]);
    expect(data['lastPage'], 2);
    expect(savedPage, 2);
    expect(result.err, contains('第 2/24 页（已导出）'));
    expect(result.err, contains('示例章（goto 8）'));
    expect(result.err, contains('已到第一页'));
    expect(result.err, contains('页码超出该书范围'));
    expect(data['progressSaved'], true);
    expect(data['todayReadMinutes'], 21);
    expect(DateTime.tryParse(data['readingStatsUpdatedAt'] as String), isNotNull);
    expect(result.err, contains('今日已计阅读 17 分钟'));
    expect(data['heartbeatStopped'], isTrue);
    for (final page in [2, 3, 8, 1]) {
      expect(await File(outputDir.path + Platform.pathSeparator + 'book-1-' + page.toString() + '.pdf').exists(), isTrue);
    }
  });

  test('cxstar cannot set progress using an unscoped manual token', () async {
    await seedAccount();
    await (await AppKernel.instance.box('cxstar')).put('token', 'synthetic-unbound-token');
    final noNetwork = _SspTestAdapter((_) => fail('an unscoped token must not be used'));
    final denied = await run(['cxstar', 'set-progress', 'book-1', '8', '--force'],
      kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.cxstarDio.httpClientAdapter = noNetwork;
        kernel.loginDio.httpClientAdapter = noNetwork;
        return kernel;
      });
    expect(denied.code, 4, reason: denied.out);
    expect(jsonDecode(denied.out)['error']['code'], 'auth_failed');
    expect(noNetwork.requests, 0);
  });

  test(
    'library-edu bank reports the GUI-visible local question count offline',
    () async {
      await AppKernel.open(dataDir: tmp.path);
      final gui = ProviderContainer();
      addTearDown(gui.dispose);
      final bank = await gui.read(tsgxsAnswerBankProvider.future);
      await bank.record(const TsgxsBankEntry(
        questionId: 'question-one',
        answer: 'option-one',
      ));
      await bank.record(const TsgxsBankEntry(
        questionId: 'question-two',
        answer: 'option-two',
      ));

      final result = await run(['library-edu', 'bank', '--cached']);

      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {'count': 2});
      expect(jsonDecode(result.out)['meta'], containsPair('source', 'local'));
      expect(jsonDecode(result.out)['meta'], containsPair('view', 'bank'));
    },
  );

  test(
    'library-edu profile reuses the GUI session and redacts account by default',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      await (await kernel.box('tsgxs')).put(
        'tsgxs_ck_$account',
        'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
      );
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/Web/Center/Info');
        expect(request.headers['Cookie'], contains('synthetic-uid'));
        return '<div>账号：$account</div><div>姓名：同学甲</div>'
            '<div>学院：学院甲</div>';
      });
      kernel.tsgxsDio.httpClientAdapter = adapter;
      Future<AppKernel> openWithAdapter({
        String? dataDir,
        String? account,
      }) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.tsgxsDio.httpClientAdapter = adapter;
        return opened;
      }

      final redacted = await run([
        'library-edu',
        'profile',
      ], kernelOpener: openWithAdapter);
      expect(redacted.code, 0, reason: redacted.out);
      final profile = jsonDecode(redacted.out)['data'];
      expect(profile['account'], '22******01');
      expect(profile['accountRedacted'], isTrue);
      expect(profile['name'], '同学甲');

      final explicit = await run([
        'library-edu',
        'profile',
        '--show-sensitive',
      ], kernelOpener: openWithAdapter);
      expect(explicit.code, 0, reason: explicit.out);
      expect(jsonDecode(explicit.out)['data']['account'], account);
      expect(adapter.requests, 2);
    },
  );

  test(
    'library-edu exam-status confirms access to the GUI exam page',
    () async {
      const account = '2202500001';
      const chapterId = '11111111-2222-4333-8444-555555555555';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      await (await kernel.box('tsgxs')).put(
        'tsgxs_ck_$account',
        'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
      );
      final adapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/Web/Exam');
        expect(request.uri.queryParameters['cid'], chapterId);
        return '<div>已通过本章节考试</div>';
      });
      Future<AppKernel> openWithAdapter({
        String? dataDir,
        String? account,
      }) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.tsgxsDio.httpClientAdapter = adapter;
        return opened;
      }

      final unconfirmed = await run([
        'library-edu', 'exam-status', chapterId,
      ], kernelOpener: openWithAdapter);
      expect(unconfirmed.code, 2);
      expect(adapter.requests, 0);

      final result = await run([
        'library-edu',
        'exam-status',
        chapterId,
        '--force',
      ], kernelOpener: openWithAdapter);

      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'];
      expect(data['state'], 'passed');
      expect(data['chapterId'], chapterId);
      expect(data['message'], contains('已通过'));
      expect(adapter.requests, 1);
    },
  );

  test('library-edu relogin renews only the selected account session', () async {
    const target = '2202500001';
    const other = '2202500002';
    const tgc = 'synthetic-tsgxs-tgc';
    const ticket = 'ST-synthetic-tsgxs';
    const renewedUid = 'synthetic-renewed-uid';
    const otherUid = 'synthetic-other-uid';
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    final kernel = AppKernel.instance;
    await AuthLocalDataSource(await kernel.box(authBoxName)).saveTgc(target, tgc);
    final box = await kernel.box('tsgxs');
    await box.put('tsgxs_ck_$target', 'uid=synthetic-old-uid');
    await box.put('tsgxs_ck_$other', 'uid=$otherUid');

    final cas = _SspTestAdapter((request) {
      expect(request.uri.path, '/cas/login');
      expect(request.headers['Cookie'], contains(tgc));
      return '';
    }, location: (_) => 'http://casapi.nczxst.com/Index/Login?ticket=$ticket');
    var rejectCallback = false;
    final tsgxs = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/Index/Login':
          expect(request.uri.queryParameters['ticket'], ticket);
          expect(request.headers['Cookie'], isNull);
          if (rejectCallback) {
            throw DioException.connectionError(
              requestOptions: request,
              reason: 'fixture: ${request.uri}',
            );
          }
          return '';
        case '/Web/User':
          return '';
        case '/Web/Center/Info':
          final cookie = request.headers['Cookie'] as String;
          if (cookie.contains(renewedUid)) return '<div>姓名：同学甲</div>';
          expect(cookie, contains(otherUid));
          return '<div>姓名：同学乙</div>';
        default:
          fail('Unexpected request: ${request.uri.path}');
      }
    },
      location: (request) => request.uri.path == '/Index/Login'
          ? 'http://tsgxs.jxufe.cn/Web/User' : null,
      setCookie: (request) => request.uri.path == '/Web/User'
          ? 'uid=$renewedUid' : null,
    );
    Future<AppKernel> openWithAdapters({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.loginDio.httpClientAdapter = cas;
      opened.tsgxsDio.httpClientAdapter = tsgxs;
      return opened;
    }

    for (final args in [<String>[], ['--cached', '--force']]) {
      final result = await run([
        'library-edu', 'relogin', '--account', target, ...args,
      ], kernelOpener: openWithAdapters);
      expect(result.code, 2, reason: result.out);
    }
    expect(cas.requests + tsgxs.requests, 0);

    final result = await run([
      'library-edu', 'relogin', '--force', '--account', target, '--verbose',
    ], kernelOpener: openWithAdapters);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {'renewed': true});
    for (final credential in [tgc, ticket, renewedUid, otherUid]) {
      expect(result.out + result.err, isNot(contains(credential)));
    }

    for (final (account, name) in [(target, '同学甲'), (other, '同学乙')]) {
      final profile = await run([
        'library-edu', 'profile', '--account', account,
      ], kernelOpener: openWithAdapters);
      expect(profile.code, 0, reason: profile.out);
      expect(jsonDecode(profile.out)['data']['name'], name);
    }
    expect(cas.requests, 1);
    expect((await AppKernel.instance.currentAccountRecord())?.cardNumber, other);

    rejectCallback = true;
    final failed = await run([
      'library-edu', 'relogin', '--force', '--account', target, '--verbose',
    ], kernelOpener: openWithAdapters);
    expect(failed.code, 4, reason: failed.out);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(failed.out + failed.err, isNot(contains(ticket)));
    expect(cas.requests, 2);
  });

  test('library-edu exam-probe requires explicit confirmation', () async {
    const account = '2202500001';
    const chapterId = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final adapter = _SspTestAdapter((request) {
      fail('unconfirmed probe must not issue a request: ${request.uri}');
    });
    Future<AppKernel> openWithAdapter({
      String? dataDir,
      String? account,
    }) async {
      final opened = await AppKernel.open(dataDir: tmp.path, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final unconfirmed = await run([
      'library-edu', 'exam-probe', chapterId,
    ], kernelOpener: openWithAdapter);

    expect(unconfirmed.code, 2);
    expect(unconfirmed.out, contains('请显式加 --force'));
    expect(adapter.requests, 0);
  });

  test('library-edu exam-pass requires explicit confirmation before requests', () async {
    const chapterId = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: '2202500001');
    var requests = 0;
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = _SspTestAdapter((request) {
        requests++;
        fail('Unexpected request');
      });
      return opened;
    }

    final result = await run(
      ['library-edu', 'exam-pass', chapterId],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 2);
    expect(result.out, contains('请显式加 --force'));
    expect(requests, 0);
  });

  test('library-edu exam-pass-all requires explicit confirmation before requests', () async {
    await seedAccount(cardNumber: '2202500001');
    var requests = 0;
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = _SspTestAdapter((request) {
        requests++;
        fail('Unexpected request');
      });
      return opened;
    }

    final result = await run(
      ['library-edu', 'exam-pass-all'],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 2);
    expect(result.out, contains('请显式加 --force'));
    expect(requests, 0);
  });

  test('library-edu exam-pass requires the shared backdoor answer mode', () async {
    const chapterId = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: '2202500001');
    var requests = 0;
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = _SspTestAdapter((request) {
        requests++;
        fail('Unexpected request');
      });
      return opened;
    }

    final result = await run(
      ['library-edu', 'exam-pass', chapterId, '--force'],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 6);
    expect(result.out, contains('后门模式'));
    expect(requests, 0);
  });

  test('library-edu exam-pass-all processes server chapters in order', () async {
    const account = '2202500001';
    const firstChapter = '11111111-2222-4333-8444-555555555555';
    const secondChapter = '66666666-2222-4333-8444-555555555555';
    const theme = '5d037bb3-12c5-4554-a3c2-d128766dd025';
    const question = '33333333-2222-4333-8444-555555555555';
    const option = '44444444-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    await (await kernel.box('tsgxsPrefs')).put('answerMode', 'backdoor');
    await TsgxsAnswerBank(await kernel.box('tsgxs')).record(
      const TsgxsBankEntry(
        questionId: question,
        answer: option,
        codes: ['A'],
        kind: 'single',
      ),
    );
    final chapterHtml = await File(
      'test/fixtures/tsgxs_chapter_0.html',
    ).readAsString();
    final content = await File(
      'test/fixtures/tsgxs_content.html',
    ).readAsString();
    final home = '<a href="/Web/Chapter/Index/$firstChapter?tid=$theme"></a>'
        '<a href="/Web/Chapter/Index/$secondChapter?tid=$theme"></a>';
    final chapterOrder = <String>[];
    var activeChapter = firstChapter;
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path.toLowerCase();
      if (path == '/web/user') return home;
      if (path.startsWith('/web/chapter/index/')) {
        final chapterId = path.split('/').last;
        chapterOrder.add(chapterId);
        activeChapter = chapterId;
        return chapterHtml;
      }
      if (path.startsWith('/web/chapter/content/')) return content;
      if (path == '/web/exam') {
        activeChapter = request.uri.queryParameters['cid']!;
        final record = activeChapter == firstChapter
            ? 'aaaaaaaa-2222-4333-8444-555555555555'
            : 'bbbbbbbb-2222-4333-8444-555555555555';
        return '<input id="examRecordDetailsId" value="$record">'
            '<input id="zid" value="$activeChapter">'
            '<input id="stIds" value="$question">'
            '<input id="eqLength" value="1">';
      }
      if (path == '/web/exam/getqueopt') {
        return jsonEncode({
          'examQuestion': {
            'id': question,
            'cid': activeChapter,
            'content': '合成测试题',
            'tid': '883881FA-6BC4-48C8-B5A8-DD84255F411D',
          },
          'examQuestionOptions': [
            {'id': option, 'code': 'A', 'optioncontent': '选项甲'},
          ],
        });
      }
      if (path == '/web/exam/getanswer') {
        expect((request.data as Map)['answer'], option);
        return jsonEncode({
          'Success': 1,
          'isCorrect': true,
          'examQuestion': {'answer': option},
        });
      }
      if (path == '/web/exam/getgamerole') return '{"Success":1}';
      fail('Unexpected request: \${request.uri}');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final result = await run(
      ['library-edu', 'exam-pass-all', '--force'],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'] as Map<String, dynamic>;
    expect(data['state'], 'passed');
    expect(data['chapterCount'], 2);
    expect(data['completedCount'], 2);
    expect(chapterOrder, [
      firstChapter,
      firstChapter, // Clue verification re-reads the current chapter before exam.
      secondChapter,
      secondChapter,
    ]);
  });

  test('library-edu exam-pass sweeps and verifies clues before probing the exam', () async {
    const account = '2202500001';
    const chapter = '11111111-2222-4333-8444-555555555555';
    const record = '22222222-2222-4333-8444-555555555555';
    const question = '33333333-2222-4333-8444-555555555555';
    const option = '44444444-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    await (await kernel.box('tsgxsPrefs')).put('answerMode', 'backdoor');
    await TsgxsAnswerBank(await kernel.box('tsgxs')).record(
      const TsgxsBankEntry(
        questionId: question,
        answer: option,
        codes: ['A'],
        kind: 'single',
      ),
    );
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final chapterHtml = await File('test/fixtures/tsgxs_chapter_0.html').readAsString();
    final content = await File('test/fixtures/tsgxs_content.html').readAsString();
    var chapterRequests = 0;
    final visited = <String>{};
    final events = <String>[];
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path.toLowerCase();
      if (path == '/web/user') {
        events.add('home');
        return home;
      }
      if (path == '/web/chapter/index/$chapter') {
        events.add('chapter');
        chapterRequests++;
        return chapterRequests <= 2
            ? chapterHtml.replaceFirst("exam('true'", "exam('false'")
            : chapterHtml;
      }
      if (path.startsWith('/web/chapter/content/')) {
        events.add('clue');
        visited.add(path.split('/').last);
        return content;
      }
      if (path == '/web/exam') {
        events.add('exam');
        return '<input id="examRecordDetailsId" value="$record">'
            '<input id="zid" value="$chapter">'
            '<input id="stIds" value="$question">'
            '<input id="eqLength" value="1">';
      }
      if (path == '/web/exam/getqueopt') {
        events.add('question');
        return jsonEncode({
          'examQuestion': {
            'id': question,
            'cid': chapter,
            'content': '合成测试题',
            'tid': '883881FA-6BC4-48C8-B5A8-DD84255F411D',
          },
          'examQuestionOptions': [
            {'id': option, 'code': 'A', 'optioncontent': '选项甲'},
          ],
        });
      }
      if (path == '/web/exam/getanswer') {
        events.add('answer');
        expect((request.data as Map)['answer'], option);
        return jsonEncode({
          'Success': 1,
          'isCorrect': true,
          'examQuestion': {'answer': option},
        });
      }
      if (path == '/web/exam/getgamerole') return '{"Success":1}';
      fail('Unexpected request: \${request.uri}');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final result = await run(
      ['library-edu', 'exam-pass', chapter, '--force'],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'] as Map<String, dynamic>;
    expect(data['state'], 'passed');
    expect(data['submittedCount'], 1);
    expect(data['learnedCount'], 1);
    expect(data['clues']['verified'], isTrue);
    expect(visited, hasLength(4));
    expect(events.indexOf('clue'), lessThan(events.indexOf('exam')));
    expect(events.indexOf('chapter', 2), lessThan(events.indexOf('exam')));
  });

  test('library-edu exam-pass does not replace another chapter checkpoint', () async {
    const account = '2202500001';
    const chapter = '11111111-2222-4333-8444-555555555555';
    const otherChapter = '66666666-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    await (await AppKernel.instance.box('tsgxsPrefs')).put('answerMode', 'backdoor');
    const otherRecord = '77777777-2222-4333-8444-555555555555';
    const otherQuestion = '88888888-2222-4333-8444-555555555555';
    final adapter = _SspTestAdapter((request) {
      if (request.uri.path.toLowerCase() == '/web/exam') {
        return '<input id="examRecordDetailsId" value="$otherRecord">'
            '<input id="zid" value="$otherChapter">'
            '<input id="stIds" value="$otherQuestion">'
            '<input id="eqLength" value="1">';
      }
      if (request.uri.path.toLowerCase() == '/web/exam/getqueopt') {
        return jsonEncode({
          'examQuestion': {
            'id': otherQuestion,
            'cid': otherChapter,
            'content': '合成测试题',
            'tid': '883881FA-6BC4-48C8-B5A8-DD84255F411D',
          },
          'examQuestionOptions': [],
        });
      }
      fail('exam-pass must not issue another request');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final opened = await run(
      ['library-edu', 'exam-start', otherChapter, '--force'],
      kernelOpener: openWithAdapter,
    );
    expect(opened.code, 0, reason: opened.out);
    final before = await AppKernel.instance.tsgxsExamRunStore(account: account);
    final checkpoint = before.load();
    expect(checkpoint?.chapterId, otherChapter);

    final result = await run(
      ['library-edu', 'exam-pass', chapter, '--force'],
      kernelOpener: openWithAdapter,
    );

    expect(result.code, 6, reason: result.out);
    expect(result.out, contains('未覆盖本地检查点'));
    final after = (await AppKernel.instance.tsgxsExamRunStore(account: account)).load();
    expect(after?.sameCheckpoint(checkpoint!), isTrue);
  });

  test('library-edu exam-probe submits bank IDs and learns answers through finish', () async {
    const account = '2202500001';
    const chapter = '11111111-2222-4333-8444-555555555555';
    const record = '22222222-2222-4333-8444-555555555555';
    const choiceQuestion = '33333333-2222-4333-8444-555555555555';
    const textQuestion = '44444444-2222-4333-8444-555555555555';
    const option = '55555555-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final bank = TsgxsAnswerBank(await kernel.box('tsgxs'));
    await bank.clear();
    await bank.record(const TsgxsBankEntry(
      questionId: choiceQuestion,
      answer: option,
      codes: ['A'],
      kind: 'single',
    ));
    final submitted = <String, Object?>{};
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path.toLowerCase();
      if (path == '/web/exam') {
        return '<input id="examRecordDetailsId" value="$record">'
            '<input id="zid" value="$chapter">'
            '<input id="stIds" value="$choiceQuestion,$textQuestion">'
            '<input id="eqLength" value="2">';
      }
      if (path == '/web/exam/getqueopt') {
        final id = request.uri.queryParameters['id']!;
        return jsonEncode({
          'examQuestion': {
            'id': id,
            'cid': chapter,
            'content': '合成测试题',
            'tid': id == choiceQuestion
                ? '883881FA-6BC4-48C8-B5A8-DD84255F411D'
                : 'C478855E-31EC-4E5B-9692-B9CFF77EDB8D',
          },
          'examQuestionOptions': [
            {'id': option, 'code': 'A', 'optioncontent': '选项甲'},
          ],
        });
      }
      if (path == '/web/exam/getanswer') {
        final id = (request.data as Map)['stid'] as String;
        final answer = (request.data as Map)['answer'] as String;
        submitted[id] = answer;
        return jsonEncode({
          'Success': 1,
          'isCorrect': false,
          'examQuestion': {
            'answer': id == choiceQuestion ? option : '合成文本答案',
          },
        });
      }
      if (path == '/web/exam/getgamerole') return '{"Success":1}';
      fail('Unexpected request');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final opened = await run(
      ['library-edu', 'exam-start', chapter, '--force'],
      kernelOpener: openWithAdapter,
    );
    expect(opened.code, 0, reason: opened.out);
    final probed = await run(
      ['library-edu', 'exam-probe', chapter, '--force'],
      kernelOpener: openWithAdapter,
    );

    expect(probed.code, 0, reason: probed.out);
    final data = jsonDecode(probed.out)['data'];
    expect(data['state'], 'passed');
    expect(data['submittedCount'], 2);
    expect(data['learnedCount'], 2);
    expect(submitted, {
      choiceQuestion: option,
      textQuestion: '探底',
    });
    final persistedKernel = await AppKernel.open(dataDir: tmp.path);
    final persistedBank = TsgxsAnswerBank(
      await persistedKernel.box('tsgxs'),
    );
    expect(persistedBank.entryFor(textQuestion)?.answer, '合成文本答案');
    await persistedKernel.close();
  });

  test('library-edu exam-probe reopens only explicit failures in backdoor mode', () async {
    const account = '2202500001';
    const chapter = '11111111-2222-4333-8444-555555555555';
    const firstRecord = '22222222-2222-4333-8444-555555555555';
    const secondRecord = '66666666-2222-4333-8444-555555555555';
    const question = '33333333-2222-4333-8444-555555555555';
    const option = '55555555-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    await (await kernel.box('tsgxsPrefs')).put('answerMode', 'backdoor');
    var opens = 0;
    var answers = 0;
    var alwaysRestart = false;
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path.toLowerCase();
      if (path == '/web/exam') {
        opens++;
        final record = opens == 1 ? firstRecord : secondRecord;
        return '<input id="examRecordDetailsId" value="$record">'
            '<input id="zid" value="$chapter">'
            '<input id="stIds" value="$question">'
            '<input id="eqLength" value="1">';
      }
      if (path == '/web/exam/getqueopt') {
        return jsonEncode({
          'examQuestion': {
            'id': question,
            'cid': chapter,
            'content': '合成探底题',
            'tid': '883881FA-6BC4-48C8-B5A8-DD84255F411D',
          },
          'examQuestionOptions': [
            {'id': option, 'code': 'A', 'optioncontent': '选项甲'},
          ],
        });
      }
      if (path == '/web/exam/getanswer') {
        answers++;
        expect(request.data, containsPair(
          'examRecordDetailsId',
          answers == 1 ? firstRecord : secondRecord,
        ));
        return jsonEncode({
          'Success': alwaysRestart || answers == 1 ? 1 : -1,
          'isRestart': alwaysRestart || answers == 1,
          'isCorrect': !alwaysRestart && answers > 1,
          'examQuestion': {'answer': option},
        });
      }
      fail('Unexpected request: ${request.uri}');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final opened = await run([
      'library-edu', 'exam-start', chapter, '--force',
    ], kernelOpener: openWithAdapter);
    expect(opened.code, 0, reason: opened.out);
    final checkpointKernel = await AppKernel.open(dataDir: tmp.path);
    final checkpoint = await checkpointKernel.tsgxsExamRunStore(
      account: account,
    );
    expect(
      checkpoint.load(),
      isNotNull,
      reason: opened.out,
    );
    await checkpointKernel.close();
    final probed = await run([
      'library-edu', 'exam-probe', chapter, '--force',
    ], kernelOpener: openWithAdapter);

    expect(probed.code, 0, reason: '${opened.out}\n${probed.out}');
    final data = jsonDecode(probed.out)['data'];
    expect(data['state'], 'passed');
    expect(data['submittedCount'], 2);
    expect(data['learnedCount'], 2);
    expect(opens, 2);
    expect(answers, 2);

    alwaysRestart = true;
    final nextOpen = await run([
      'library-edu', 'exam-start', chapter, '--force',
    ], kernelOpener: openWithAdapter);
    expect(nextOpen.code, 0, reason: nextOpen.out);
    final capped = await run([
      'library-edu', 'exam-probe', chapter, '--force',
    ], kernelOpener: openWithAdapter);
    expect(capped.code, 0, reason: capped.out);
    final cappedData = jsonDecode(capped.out)['data'];
    expect(cappedData['state'], 'restart_required');
    expect(cappedData['restartCount'], 10);
    expect(cappedData['submittedCount'], 11);

    await (await kernel.box('tsgxsPrefs')).put('answerMode', 'normal');
    final normalOpen = await run([
      'library-edu', 'exam-start', chapter, '--force',
    ], kernelOpener: openWithAdapter);
    expect(normalOpen.code, 0, reason: normalOpen.out);
    final normalProbe = await run([
      'library-edu', 'exam-probe', chapter, '--force',
    ], kernelOpener: openWithAdapter);
    expect(normalProbe.code, 0, reason: normalProbe.out);
    final normalData = jsonDecode(normalProbe.out)['data'];
    expect(normalData['restartCount'], 0);
    expect(normalData['submittedCount'], 1);
  });

  test('library-edu exam opens once and resumes the same ordered record', () async {
    const account = '2202500001';
    const other = '2202500002';
    const chapter = '11111111-2222-4333-8444-555555555555';
    const record = '22222222-2222-4333-8444-555555555555';
    const first = '33333333-2222-4333-8444-555555555555';
    const second = '44444444-2222-4333-8444-555555555555';
    const option = '55555555-2222-4333-8444-555555555555';
    const prop = '66666666-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: other);
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final requests = <String>[];
    var blocked = false;
    var loseAnswer = false;
    var incompleteAnswer = false;
    var loseFinish = false;
    String? offerRetryFor;
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      requests.add('${request.method} $path');
      if (path == '/Web/Exam') {
        expect(request.uri.queryParameters['cid'], chapter);
        return '<input id="examRecordDetailsId" value="$record">'
            '<input id="zid" value="$chapter">'
            '<input id="stIds" value="$first,$second">'
            '<input id="eqLength" value="2">';
      }
      if (path == '/web/Exam/GetQueOpt') {
        final id = request.uri.queryParameters['id'];
        return jsonEncode({
          'examQuestion': {
            'id': id, 'cid': chapter, 'content': '示例题',
            'tid': id == first ? '883881FA-6BC4-48C8-B5A8-DD84255F411D'
                : 'C478855E-31EC-4E5B-9692-B9CFF77EDB8D',
            'answer': 'synthetic-hidden-answer',
          },
          'examQuestionOptions': [
            {'id': option, 'code': 'A', 'optioncontent': '示例选项'},
          ],
        });
      }
      if (path.toLowerCase() == '/web/exam/getanswer') {
        expect(request.method, 'POST');
        expect(request.data, containsPair('examRecordDetailsId', record));
        expect(request.data, containsPair('zid', chapter));
        final id = (request.data as Map)['stid'];
        expect(id, anyOf(first, second));
        expect(request.data, containsPair('answer', id == first ? option : 'true'));
        if (incompleteAnswer) return '{"Success":1}';
        final usedProp = (request.data as Map)['helpId'];
        final wrong = id == offerRetryFor && usedProp != prop;
        return jsonEncode({
          'Success': 1, 'isCorrect': !wrong,
          'examQuestion': {'answer': id == first ? option : 'true', 'answeranalysis': '示例解析'},
          if (wrong) 'myPropsInfos': [
            {'id': prop, 'title': '示例道具', 'path': '/synthetic-private-image'},
          ],
        });
      }
      if (path.toLowerCase() == '/web/exam/getgamerole') {
        expect(request.method, 'POST');
        expect(request.data, containsPair('examRecordDetailsId', record));
        return loseFinish ? 'synthetic-unconfirmed-response' : '{"Success":1}';
      }
      fail('Unexpected request: $path');
    }, location: (request) {
      if (blocked && request.uri.path == '/Web/Exam') return '/html/401.html';
      if (loseAnswer && request.method == 'POST') return '/web/user/logout';
      return null;
    });
    Future<({int code, String out, String err})> exam(
      List<String> args, {String user = account}
    ) => run(['library-edu', ...args, '--account', user],
      kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.tsgxsDio.httpClientAdapter = adapter;
        return opened;
      },
    );

    expect((await exam(['exam-start', chapter])).code, 2);
    expect((await exam(['exam-start', chapter, '--force', '--cached'])).code, 5);
    expect(requests, isEmpty);
    blocked = true;
    final denied = await exam(['exam-start', chapter, '--force']);
    expect(denied.code, 0, reason: denied.out);
    expect(jsonDecode(denied.out)['data']['state'], 'blocked');
    expect(requests, ['GET /Web/Exam']);
    requests.clear();
    blocked = false;
    final opened = await exam(['exam-start', chapter, '--force']);
    expect(opened.code, 0, reason: opened.out);
    final data = jsonDecode(opened.out)['data'];
    expect(data['state'], 'in_progress');
    expect(data['question']['id'], first);
    expect(data['question']['options'], [{'code': 'A', 'content': '示例选项'}]);
    for (final secret in [record, second, option, 'synthetic-hidden-answer', 'synthetic-session']) {
      expect(opened.out + opened.err, isNot(contains(secret)));
    }
    expect((await exam(['exam-question', chapter], user: other)).code, 6);
    expect((await exam(['exam-start', chapter, '--force'])).code, 6);
    final resumed = await exam(['exam-question', chapter]);
    expect(resumed.code, 0, reason: resumed.out);
    expect(jsonDecode(resumed.out)['data']['question']['id'], first);
    expect(requests, ['GET /Web/Exam', 'GET /web/Exam/GetQueOpt', 'GET /web/Exam/GetQueOpt']);

    Future<({int code, String out, String err})> answer(String id, [String? value]) => exam([
      'exam-answer', chapter, '--question', id, value == null ? '--answer' : '--answer=$value', '--force',
    ]);
    Future<void> gradeAll() async {
      final graded = await answer(first, ' a ');
      expect(graded.code, 0, reason: graded.out);
      final result = jsonDecode(graded.out)['data'];
      expect(result['correct'], isTrue);
      expect(result['correctAnswer'], 'A');
      expect(graded.out, isNot(contains(record)));
      expect(graded.out, isNot(contains(option)));
      final next = await exam(['exam-question', chapter]);
      expect(jsonDecode(next.out)['data']['question']['id'], second);
      final missingText = await answer(second);
      expect(missingText.code, 2, reason: missingText.out);
      final last = await answer(second, 'true');
      expect(last.code, 0, reason: last.out);
      expect(jsonDecode(last.out)['data']['state'], 'ready_to_finish');
    }
    Future<({int code, String out, String err})> finish() => exam(['exam-finish', chapter, '--force']);
    int posts() => requests.where((r) => r.startsWith('POST ')).length;

    expect((await finish()).code, 2);
    expect((await answer(second, 'A')).code, 2);
    expect((await answer(first)).code, 2);
    expect((await answer(first, 'Z')).code, 2);
    expect((await exam(['exam-answer', chapter, '--question', first, '--answer=A'])).code, 2);
    expect(posts(), 0);
    await gradeAll();
    final settled = await finish();
    expect(settled.code, 0, reason: settled.out);
    expect(jsonDecode(settled.out)['data']['state'], 'passed');
    expect((await finish()).code, 6);
    expect(posts(), 3);
    expect(requests.where((r) => r == 'GET /Web/Exam'), hasLength(1));

    for (final redirect in [true, false]) {
      expect((await exam(['exam-start', chapter, '--force'])).code, 0);
      loseAnswer = redirect;
      incompleteAnswer = !redirect;
      final before = posts();
      final lost = await answer(first, 'A');
      expect(lost.code, 7, reason: lost.out);
      expect(jsonDecode(lost.out)['error']['code'], 'outcome_unknown');
      expect(lost.out + lost.err, isNot(contains(record)));
      expect((await answer(first, 'A')).code, 7);
      expect((await exam(['exam-question', chapter])).code, 7);
      expect((await exam(['exam-start', chapter, '--force'])).code, 7);
      expect(posts(), before + 1);
      final forgotten = await exam(['exam-forget', chapter, '--force']);
      expect(jsonDecode(forgotten.out)['data']['state'], 'forgotten');
      loseAnswer = incompleteAnswer = false;
    }

    expect((await exam(['exam-start', chapter, '--force'])).code, 0);
    await gradeAll();
    loseFinish = true;
    final before = posts();
    final unconfirmedFinish = await finish();
    expect(unconfirmedFinish.code, 7, reason: unconfirmedFinish.out);
    expect(unconfirmedFinish.out + unconfirmedFinish.err, isNot(contains('synthetic-unconfirmed-response')));
    expect((await finish()).code, 7);
    expect(posts(), before + 1);

    expect((await exam(['exam-forget', chapter, '--force'])).code, 0);
    loseFinish = false;
    offerRetryFor = first;
    expect((await exam(['exam-start', chapter, '--force'])).code, 0);
    final wrong = await answer(first, 'A');
    expect(wrong.code, 0, reason: wrong.out);
    final wrongData = jsonDecode(wrong.out)['data'];
    expect(wrongData['correct'], isFalse);
    final retry = wrongData['retry'];
    expect(retry, isA<Map>());
    expect(retry['questionId'], first);
    final choice = (retry['props'] as List).single;
    expect(choice['title'], '示例道具');
    final key = choice['key'] as String;
    for (final secret in [prop, record, 'synthetic-private-image']) {
      expect(wrong.out + wrong.err, isNot(contains(secret)));
    }
    final next = await exam(['exam-question', chapter]);
    expect(jsonDecode(next.out)['data']['question']['id'], second);
    expect(jsonDecode(next.out)['data']['retry'], retry);
    final previous = await exam(['exam-question', chapter, '--question', first]);
    expect(jsonDecode(previous.out)['data']['question']['id'], first);
    expect(jsonDecode(previous.out)['data']['retry'], retry);
    Future<({int code, String out, String err})> retryWith(String id, String key, [String input = 'A']) =>
        exam(['exam-answer', chapter, '--question', id, '--answer=$input', '--prop', key, '--force']);
    final beforeRetry = requests.length;
    expect((await retryWith(second, key)).code, 2);
    expect((await retryWith(first, prop)).code, 2);
    expect(requests, hasLength(beforeRetry));
    final retried = await retryWith(first, key);
    expect(retried.code, 0, reason: retried.out);
    final retriedData = jsonDecode(retried.out)['data'];
    expect(retriedData['correct'], isTrue);
    expect(retriedData['answeredCount'], 1);
    expect(retriedData['retry'], isNull);
    expect((await retryWith(first, key)).code, 2);
    expect((await answer(second, 'true')).code, 0);
    expect((await finish()).code, 0);

    offerRetryFor = second;
    expect((await exam(['exam-start', chapter, '--force'])).code, 0);
    expect((await answer(first, 'A')).code, 0);
    final wrongLast = await answer(second, 'true');
    final lastData = jsonDecode(wrongLast.out)['data'];
    expect(lastData['state'], 'ready_to_finish');
    final lastKey = (lastData['retry']['props'] as List).single['key'] as String;
    final lastQuestion = await exam(['exam-question', chapter, '--question', second]);
    expect(jsonDecode(lastQuestion.out)['data']['question']['id'], second);
    incompleteAnswer = true;
    final beforeLostRetry = posts();
    final lostRetry = await retryWith(second, lastKey, 'true');
    expect(jsonDecode(lostRetry.out)['error']['code'], 'outcome_unknown');
    expect((await retryWith(second, lastKey, 'true')).code, 7);
    expect((await finish()).code, 7);
    expect(posts(), beforeLostRetry + 1);
  });

  test('library-edu summary retains independently available GUI panels', () async {
    const account = '2202500001';
    const chapter = '7f6d456b-2372-4b80-8e5a-0f6bf8c979c4';
    const gradePath = '/Web/Center/MyGrades';
    const chapterPath = '/Web/Chapter/Index/$chapter';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final map = await File('test/fixtures/tsgxs_chapter_0.html').readAsString();
    const grade = {'examTime': '2026-01-02', 'elapsed': '5分钟', 'score': '90'};
    const pastGrade = {'examTime': '2026-01-01', 'elapsed': '4分钟', 'score': '100'};
    var failedPaths = <String>{};
    var hasGrade = true;
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      return switch (request.uri.path) {
        '/Web/User' => home,
        chapterPath => map,
        gradePath => hasGrade
            ? '<table><tr><td>2026-01-02</td><td>5分钟</td><td>90分</td></tr>'
                '<tr><td>2026-01-01</td><td>4分钟</td><td>100分</td></tr></table>'
            : '<p>暂无成绩记录</p>',
        _ => '',
      };
    }, statusFor: (request) => failedPaths.contains(request.uri.path) ? 503 : 200,
      location: (request) => request.uri.path.startsWith('/Web/Chapter/Index/') &&
          request.uri.path != chapterPath ? '/html/401.html' : null,
    );
    Future<({int code, String out, String err})> read(String view) =>
        run(['library-edu', view, '--account', account],
          kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.tsgxsDio.httpClientAdapter = adapter;
            return opened;
          });

    final complete = await read('summary');
    expect(complete.code, 0, reason: complete.out);
    final all = jsonDecode(complete.out)['data'] as Map;
    expect(all['unavailableSources'], isEmpty);
    expect(all['grades'], [grade, pastGrade]);
    expect(all['currentGrade'], grade);
    expect(all['chapters'], isNotEmpty);

    failedPaths = {chapterPath};
    final gradesOnly = await read('summary');
    expect(gradesOnly.code, 0, reason: gradesOnly.out);
    final grades = jsonDecode(gradesOnly.out)['data'] as Map;
    expect(grades['unavailableSources'], ['chapters']);
    expect(grades['currentGrade'], grade);
    expect(grades, isNot(contains('chapters')));
    expect(grades, isNot(contains('localProgress')));

    failedPaths = {gradePath};
    final chaptersOnly = await read('summary');
    expect(chaptersOnly.code, 0, reason: chaptersOnly.out);
    final chapters = jsonDecode(chaptersOnly.out)['data'] as Map;
    expect(chapters['unavailableSources'], ['grades']);
    expect(chapters['chapters'], all['chapters']);
    expect(chapters, isNot(contains('grades')));
    expect(chapters, isNot(contains('currentGrade')));

    failedPaths = {gradePath, chapterPath};
    final neither = await read('summary');
    expect(neither.code, isNonZero);
    expect(jsonDecode(neither.out), containsPair('ok', false));

    failedPaths = {};
    hasGrade = false;
    final emptyGrades = await read('grades');
    expect(emptyGrades.code, 0, reason: emptyGrades.out);
    expect(jsonDecode(emptyGrades.out)['data'], {'grades': [], 'currentGrade': null});
  });

  test('library-edu ranking exposes the same top rank as the GUI header', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    var html = '<table><tr><td>4</td><td>同学乙</td><td>90分</td><td>5分钟</td></tr>'
        '<tr><td>2</td><td>同学甲</td><td>95分</td><td>4分钟</td></tr></table>';
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/Web/Center/Top');
      return html;
    });
    Future<Map> readRanking() async {
      final result = await run(['library-edu', 'ranking', '--account', account],
        kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          opened.tsgxsDio.httpClientAdapter = adapter;
          return opened;
        });
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data'] as Map;
    }

    final ranking = await readRanking();
    expect(ranking['topRank'], 2);
    expect(ranking['totalRows'], 2);

    html = '<p>暂无排行数据</p>';
    final empty = await readRanking();
    expect(empty, containsPair('topRank', null));
    expect(empty['rows'], isEmpty);
  });

  test('library-edu chapter reads only the requested map and its local progress', () async {
    const account = '2202500001';
    const chapter = '7f6d456b-2372-4b80-8e5a-0f6bf8c979c4';
    const node = '4ae143eb-b16c-4ad4-bba9-0d27973fe99b';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final visited = await AppKernel.instance.tsgxsVisitedStore(account: account);
    await visited.markVisited(node);
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final page = await File('test/fixtures/tsgxs_chapter_0.html').readAsString();
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      if (request.uri.path == '/Web/User') return home;
      expect(request.uri.path, '/Web/Chapter/Index/$chapter');
      expect(request.uri.queryParameters['tid'], '5d037bb3-12c5-4554-a3c2-d128766dd025');
      return page;
    });
    Future<({int code, String out, String err})> chapterMap(List<String> args) =>
        run(['library-edu', 'chapter', ...args, '--account', account],
          kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.tsgxsDio.httpClientAdapter = adapter;
            return opened;
          });

    expect((await chapterMap([chapter, '--cached'])).code, 5);
    expect((await chapterMap(['invalid-id'])).code, 2);
    expect(adapter.requests, 0);
    final result = await chapterMap([chapter.toUpperCase()]);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['id'], chapter);
    expect(data['title'], '本馆概况');
    expect(data['locked'], isFalse);
    expect(data['previousChapterId'], isNull);
    expect(data['canStartExam'], isTrue);
    expect(data['visitedNodeCount'], 1);
    expect(data['nodes'], hasLength(4));
    expect(data['nodes'][0]['id'], node);
    expect(data['nodes'][0]['visitedLocally'], isTrue);
    expect(data['nodes'][1]['visitedLocally'], isFalse);
    expect(adapter.requests, 2);
    expect((await AppKernel.instance.tsgxsVisitedStore(account: account)).load(), {node});
  });

  test('library-edu chapter reports a locked map without following it or guessing IDs', () async {
    const account = '2202500001';
    const previous = '7f6d456b-2372-4b80-8e5a-0f6bf8c979c4';
    const locked = 'c26f7e15-3fd6-4fcc-a2ee-2d72ec4dc725';
    const unknown = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final paths = <String>[];
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      paths.add(path);
      if (path == '/Web/User') return home;
      expect(path, '/Web/Chapter/Index/$locked');
      expect(request.followRedirects, isFalse);
      return '';
    }, location: (request) => request.uri.path == '/Web/User' ? null : '/html/401.html');
    Future<({int code, String out, String err})> chapterMap(String id) =>
        run(['library-edu', 'chapter', id, '--account', account],
          kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.tsgxsDio.httpClientAdapter = adapter;
            return opened;
          });

    final absent = await chapterMap(unknown);
    expect(jsonDecode(absent.out)['error']['code'], 'unavailable');
    expect(paths, ['/Web/User']);
    paths.clear();
    final result = await chapterMap(locked);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['id'], locked);
    expect(data['title'], '第 2 章');
    expect(data['locked'], isTrue);
    expect(data['previousChapterId'], previous);
    expect(data['nodes'], isEmpty);
    expect(paths, ['/Web/User', '/Web/Chapter/Index/$locked']);
  });

  test('library-edu content confirms and updates the shared visited store', () async {
    const account = '2202500001';
    const node = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    await (await AppKernel.instance.box('tsgxs')).put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final page = await File('test/fixtures/tsgxs_content.html').readAsString();
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      final path = request.uri.path;
      if (path == '/Web/User') return home;
      expect(path, '/Web/Chapter/Content/$node');
      return page;
    });
    Future<({int code, String out, String err})> content(List<String> flags) =>
        run(['library-edu', 'content', node, '--account', account, ...flags],
          kernelOpener: ({dataDir, account}) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.tsgxsDio.httpClientAdapter = adapter;
            return opened;
          });
    expect((await content([])).code, 2);
    expect((await content(['--force', '--cached'])).code, 5);
    expect(adapter.requests, 0);
    final viewed = await content(['--force']);
    expect(viewed.code, 0, reason: viewed.out);
    final data = jsonDecode(viewed.out)['data'];
    expect(data['title'], '图书馆概况');
    expect(data['imageUrls'], ['/upload/image/48C778A821F5819FA93B483377210BDA.jpg']);
    expect(data['imageSources'], [
      'http://tsgxs.jxufe.cn/upload/image/48C778A821F5819FA93B483377210BDA.jpg',
    ]);
    expect(adapter.requests, 2);
    final store = await AppKernel.instance.tsgxsVisitedStore(account: account);
    expect(store.load(), {node});
  });

  test('library-edu image exports a public image without reopening content', () async {
    const url = 'http://tsgxs.jxufe.cn/upload/image/test-clue.png';
    final png = img.encodePng(img.Image(width: 1, height: 1));
    final output = File(tmp.uri.resolve('clue.png').toFilePath());
    final adapter = _SspTestAdapter((request) {
      expect(request.method, 'GET');
      expect(request.uri.toString(), url);
      expect(request.followRedirects, isFalse);
      expect(request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains(anyOf('cookie', 'authorization'))));
      return '';
    }, encode: (_, _) => png, contentType: 'application/octet-stream');
    final exported = await run(
      ['library-edu', 'image', url, '--output', output.path],
      kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.tsgxsDio.httpClientAdapter = adapter;
        return opened;
      },
    );
    expect(exported.code, 0, reason: exported.out);
    final data = jsonDecode(exported.out)['data'];
    expect(data['mimeType'], 'image/png');
    expect(data['byteCount'], png.length);
    expect(data['path'], output.path);
    expect(await output.readAsBytes(), png);
    expect(adapter.requests, 1);
  });

  test('library-edu image rejects unsupported sources and existing files before fetching', () async {
    const url = 'http://tsgxs.jxufe.cn/upload/image/test-clue.png';
    final target = File(tmp.uri.resolve('clue.png').toFilePath());
    final adapter = _SspTestAdapter((_) => fail('unexpected download'));
    Future<int> export(String source) async => (await run(
      ['library-edu', 'image', source, '--output', target.path],
      kernelOpener: ({dataDir, account}) async {
        final opened = await opener()(dataDir: dataDir, account: account);
        opened.tsgxsDio.httpClientAdapter = adapter;
        return opened;
      },
    )).code;

    for (final source in [
      'http://example.invalid/upload/image/test-clue.png',
      'http://tsgxs.jxufe.cn/Web/Chapter/Content/test.png',
      'http://tsgxs.jxufe.cn/upload/image/subdir/../test-clue.png',
      'http://tsgxs.jxufe.cn/upload/image/%74est-clue.png',
      '$url?token=synthetic',
    ]) {
      expect(await export(source), 2, reason: source);
    }
    expect(await target.exists(), isFalse);
    await target.writeAsString('keep this file');
    expect(await export(url), 2);
    expect(await target.readAsString(), 'keep this file');
    expect(adapter.requests, 0);
  });

  test('library-edu image refuses redirects, non-bitmaps and oversized responses', () async {
    const url = 'http://tsgxs.jxufe.cn/upload/image/test-clue.png';
    final target = File(tmp.uri.resolve('clue.png').toFilePath());
    for (final adapter in [
      _SspTestAdapter((_) => '', location: (_) => 'http://example.invalid/untrusted.png'),
      _SspTestAdapter((_) => '<html>not an image</html>', contentType: 'image/png'),
      _SspTestAdapter((_) => '', encode: (_, _) => Uint8List(16 * 1024 * 1024 + 1)),
    ]) {
      final exported = await run(
        ['library-edu', 'image', url, '--output', target.path],
        kernelOpener: ({dataDir, account}) async {
          final opened = await opener()(dataDir: dataDir, account: account);
          opened.tsgxsDio.httpClientAdapter = adapter;
          return opened;
        },
      );
      expect(exported.code, 4, reason: exported.out);
      expect(jsonDecode(exported.out)['error']['code'], 'network_failed');
      expect(exported.out, isNot(contains('example.invalid')));
      expect(await target.exists(), isFalse);
      expect(adapter.requests, 1);
    }
  });

  test('library-edu clue-sweep matches the GUI shared sweep and records progress', () async {
    const account = '2202500001';
    const chapter = '11111111-2222-4333-8444-555555555555';
    await seedAccount(cardNumber: account);
    final box = await AppKernel.instance.box('tsgxs');
    await box.put(
      'tsgxs_ck_$account',
      'uid=synthetic-uid; ASP.NET_SessionId=synthetic-session',
    );
    final home = await File('test/fixtures/tsgxs_home.html').readAsString();
    final chapterHtml = await File('test/fixtures/tsgxs_chapter_0.html').readAsString();
    final content = await File('test/fixtures/tsgxs_content.html').readAsString();
    var chapterRequests = 0;
    final fetchedNodes = <String>{};
    final adapter = _SspTestAdapter((request) {
      final path = request.uri.path;
      if (path == '/Web/User') return home;
      if (path == '/Web/Chapter/Index/$chapter') {
        chapterRequests++;
        return chapterRequests == 1
            ? chapterHtml.replaceFirst("exam('true'", "exam('false'")
            : chapterHtml;
      }
      if (path.startsWith('/Web/Chapter/Content/')) {
        fetchedNodes.add(path.split('/').last);
        return content;
      }
      fail('unexpected request');
    });
    Future<AppKernel> openWithAdapter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.tsgxsDio.httpClientAdapter = adapter;
      return opened;
    }

    final unconfirmed = await run(
      ['library-edu', 'clue-sweep', chapter, '--account', account],
      kernelOpener: openWithAdapter,
    );
    expect(unconfirmed.code, 2);
    expect(adapter.requests, 0);

    final result = await run(
      ['library-edu', 'clue-sweep', chapter, '--force', '--account', account],
      kernelOpener: openWithAdapter,
    );
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['verified'], isTrue);
    expect(data['fetched'], 4);
    expect(fetchedNodes, hasLength(4));
    final visited = await AppKernel.instance.tsgxsVisitedStore(account: account);
    expect(visited.load(), fetchedNodes);
  });

  test('--cached never switches or removes an account', () async {
    await seedAccount();
    for (final args in [
      ['accounts', 'use', '2202500002'],
      ['accounts', 'rm', '2202500001'],
      ['logout'],
    ]) {
      final r = await run([...args, '--cached']);
      expect(r.code, 2, reason: args.join(' '));
    }
    final result = await run(['accounts', '--cached']);
    expect(jsonDecode(result.out)['data']['currentAccount'], '2202500001');
    expect(jsonDecode(result.out)['data']['count'], 1);
  });

  test(
    'logout clears only the selected account session and preserves its record',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final auth = AuthLocalDataSource(await kernel.box(authBoxName));
      await auth.saveTgc(account, 'synthetic-tgc');
      await auth.saveCachedCredentials(account, 'Test123456');

      final result = await run(['logout']);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'loggedOut': true,
        'account': account,
        'purged': false,
      });
      final reopened = await AppKernel.open(dataDir: tmp.path);
      final reopenedAuth = AuthLocalDataSource(await reopened.box(authBoxName));
      expect(reopenedAuth.getTgc(account), isNull);
      expect(reopenedAuth.getCachedCredentials(account), (
        '2202500001',
        'Test123456',
      ));
      expect((await reopened.savedAccount(account))?.cardNumber, account);
    },
  );

  test(
    'logout --purge removes only target data and preserves the current index',
    () async {
      const target = '2202500001';
      const current = '2202500002';
      await seedAccount(cardNumber: target);
      final kernel = AppKernel.instance;
      final accounts = await kernel.accountRepository();
      await accounts.saveAccount(
        Account(cardNumber: current, password: 'Test123456'),
      );
      await kernel.setCurrentAccount(current);

      final auth = AuthLocalDataSource(await kernel.box(authBoxName));
      for (final account in [target, current]) {
        await auth.saveTgc(account, 'synthetic-tgc-$account');
        await auth.saveCachedCredentials(account, 'Test123456');
      }

      final result = await run(['logout', '--purge', '--account', target]);
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data']['purged'], isTrue);
      final reopened = await AppKernel.open(dataDir: tmp.path);
      final accountStore = AccountLocalDataSource(
        await reopened.box(accountBoxName),
      );
      expect(accountStore.getCurrentIndex(), 1);
      expect((await reopened.savedAccount(target)), isNull);
      expect((await reopened.savedAccount(current))?.cardNumber, current);
      expect((await reopened.currentAccountRecord()), isNull);
      final reopenedAuth = AuthLocalDataSource(await reopened.box(authBoxName));
      expect(reopenedAuth.getTgc(target), isNull);
      expect(reopenedAuth.getCachedCredentials(target), (null, null));
      expect(reopenedAuth.getTgc(current), 'synthetic-tgc-$current');
      expect(reopenedAuth.getCachedCredentials(current), (
        current,
        'Test123456',
      ));
    },
  );

  test(
    'campus uses the GUI preference and retains manual-over-center precedence',
    () async {
      await AppKernel.open(dataDir: tmp.path);
      final gui = MyCampusStore();
      await gui.fillIfEmpty(MyCampus.fenglin);
      gui.dispose();

      final listed = await run(['campus', '--cached']);
      expect(listed.code, 0, reason: listed.out);
      final data = jsonDecode(listed.out)['data'];
      expect(data['myCampus'], 'fenglin');
      expect(data['source'], 'center');
      expect(data['campuses'], hasLength(4));
      expect(data['campuses'].first['id'], 'fenglin');
      expect(data['campuses'].first['postcode'], isNotEmpty);

      final rejected = await run(['campus', 'set', 'mailu', '--cached']);
      expect(rejected.code, 2, reason: rejected.out);
      final saved = await run(['campus', 'set', 'mailu']);
      expect(saved.code, 0, reason: saved.out);
      await AppKernel.open(dataDir: tmp.path);
      final reopened = MyCampusStore();
      await reopened.fillIfEmpty(MyCampus.jiaoqiao);
      expect(reopened.campus, MyCampus.mailu);
      expect(reopened.source, MyCampusSource.manual);
      reopened.dispose();

      final cleared = await run(['campus', 'clear']);
      expect(cleared.code, 0, reason: cleared.out);
      expect(jsonDecode(cleared.out)['data']['myCampus'], isNull);
      final reread = await run(['campus', 'list']);
      expect(jsonDecode(reread.out)['data']['myCampus'], isNull);
    },
  );

  test('campus sync reads the data-center campus and only fills an empty preference', () async {
    const account = '2202500001';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    var campus = '示例校区';
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/api/app/component/tsa/getFormData');
      return jsonEncode({'success': true, 'data': {'data': [
        {'fieldName': '一卡通号', 'value': account},
        {'fieldName': '所属校区', 'value': campus},
        {'fieldName': '姓名', 'value': '同学甲'},
      ]}});
    }, contentType: 'application/json');
    Future<AppKernel> openWithCenter({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.dataCenterDio.httpClientAdapter = adapter;
      return opened;
    }
    Future<({int code, String out, String err})> campusRun(List<String> args) =>
        run(['campus', ...args], kernelOpener: openWithCenter);

    expect((await campusRun(['sync', '--cached'])).code, CliErrorCode.usage.exitCode);
    expect((await campusRun(['sync', '--account', '2202500002'])).code,
        CliErrorCode.usage.exitCode);
    expect(adapter.requests, 0);

    final unknown = await campusRun(['sync']);
    expect(unknown.code, 0, reason: unknown.out + unknown.err);
    expect(jsonDecode(unknown.out)['data']['centerCampus'], isNull);
    expect(jsonDecode(unknown.out)['data']['myCampus'], isNull);

    campus = '麦庐园校区';
    final filled = await campusRun(['sync']);
    expect(filled.code, 0, reason: filled.out + filled.err);
    final data = jsonDecode(filled.out)['data'];
    expect(data['centerCampus'], 'mailu');
    expect(data['filledFromCenter'], isTrue);
    expect(data['myCampus'], 'mailu');
    expect(data['source'], 'center');
    expect(data['campuses'].first['id'], 'mailu');
    expect(filled.out, isNot(contains('同学甲')));
    expect(jsonEncode(data), isNot(contains(account)));
    final reread = await run(['settings', 'show', '--cached']);
    expect(jsonDecode(reread.out)['data']['myCampus'], 'mailu');
    expect(jsonDecode(reread.out)['data']['myCampusSource'], 'center');

    expect((await campusRun(['set', 'fenglin'])).code, 0);
    final kept = await campusRun(['sync']);
    expect(kept.code, 0, reason: kept.out + kept.err);
    final keptData = jsonDecode(kept.out)['data'];
    expect(keptData['centerCampus'], 'mailu');
    expect(keptData['filledFromCenter'], isFalse);
    expect(keptData['myCampus'], 'fenglin');
    expect(keptData['source'], 'manual');
  });

  test(
    'cached schedule prefers own school serial, falls back to own login, never another account',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      const serial = '201600000000';
      await seedAccount(cardNumber: other);
      await seedAccount(cardNumber: own);
      var httpClients = 0;
      await HttpOverrides.runZoned(
        () async {
          final kernel = AppKernel.instance;
          final student = StudentInfoLocalDataSource(
            await kernel.accountBox('studentInfo', account: own),
          );
          await student.saveStudentInfo(
            const StudentInfoXmlParser().parse(
              '<data><xh>$serial</xh><rxnj>2025</rxnj></data>',
            ),
          );
          const prefix = 'schedule|2026|0|';
          final box = await kernel.box(scheduleCacheBoxName);
          for (final (id, course) in [
            (serial, 'SERIAL'),
            (own, 'LOGIN'),
            (other, 'OTHER'),
          ]) {
            await box.put(
              '$prefix$id',
              jsonEncode({
                'entries': [
                  {
                    'courseCode': course,
                    'courseName': '示例课程',
                    'classTimes': [
                      {
                        'startWeek': 1,
                        'endWeek': 18,
                        'startPeriod': 1,
                        'endPeriod': 2,
                        'dayOfWeek': 'monday',
                        'classroom': '示例教室',
                      },
                    ],
                  },
                ],
              }),
            );
          }
          final args = [
            'schedule',
            '--year',
            '2026',
            '--term',
            '0',
            '--week',
            '1',
            '--cached',
          ];
          Future<void> expectCourse(String code, {String account = own}) async {
            final result = await run([...args, '--account', account]);
            expect(result.code, 0, reason: result.out);
            final courses = jsonDecode(result.out)['data']['courses'] as List;
            expect(courses.map((row) => row['courseCode']), [code]);
          }

          await expectCourse('SERIAL');
          var reopened = await AppKernel.open(dataDir: tmp.path);
          await (await reopened.box(
            scheduleCacheBoxName,
          )).delete('$prefix$serial');
          await expectCourse('LOGIN');
          reopened = await AppKernel.open(dataDir: tmp.path);
          await (await reopened.box(
            scheduleCacheBoxName,
          )).delete('$prefix$own');
          final result = await run([...args, '--account', own]);
          expect(result.code, 5, reason: result.out);
          expect(jsonDecode(result.out)['error']['code'], 'cache_miss');
          await expectCourse('OTHER', account: other);
        },
        createHttpClient: (_) {
          httpClients++;
          throw StateError('Offline CLI attempted to create an HTTP client');
        },
      );
      expect(httpClients, 0);
    },
  );

  test(
    'schedule week projects holidays and makeup days without network in cached mode',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final box = await kernel.box(scheduleCacheBoxName);
      await box.put(
        'schedule|2026|0|$account',
        jsonEncode({
          'entries': [
            for (final (code, week, day) in [
              ('FRIDAY', 4, 'friday'),
              ('SATURDAY', 5, 'saturday'),
              ('MONDAY', 5, 'monday'),
            ])
              {
                'courseCode': code,
                'courseName': '示例课程 $code',
                'classTimes': [
                  {
                    'startWeek': week,
                    'endWeek': week,
                    'startPeriod': 1,
                    'endPeriod': 2,
                    'dayOfWeek': day,
                    'classroom': '示例教室',
                  },
                ],
              },
          ],
        }),
      );
      const args = ['schedule', '--year', '2026', '--term', '0', '--cached'];
      var httpClients = 0;
      await HttpOverrides.runZoned(
        () async {
          final holiday = await run([...args, '--week', '4']);
          expect(holiday.code, 0, reason: holiday.out);
          final holidayData = jsonDecode(holiday.out)['data'];
          expect(holidayData['courses'], isEmpty);
          expect(holidayData['days'][4], containsPair('effect', 'holiday'));

          final makeup = await run([...args, '--week', '5']);
          expect(makeup.code, 0, reason: makeup.out);
          final envelope = jsonDecode(makeup.out);
          final data = envelope['data'];
          expect(data['lastWeek'], 5);
          expect(envelope['meta']['lastWeekSource'], 'schedule');
          expect(data['count'], 1);
          expect(data['days'][5], containsPair('sourceWeek', 4));
          expect(data['days'][5], containsPair('sourceDayOfWeek', 'friday'));
          expect(data['days'][5]['sourceHint'], contains('第 4 周'));
          final course = (data['courses'] as List).single;
          expect(course['courseCode'], 'FRIDAY');
          final slot = (course['classTimes'] as List).single;
          expect(slot, containsPair('date', '2026-10-10'));
          expect(slot, containsPair('dayOfWeek', 'saturday'));
          expect(slot, containsPair('week', 5));

          final human = await run([...args, '--week', '5', '--human']);
          expect(human.code, 0, reason: human.err);
          expect(human.out, contains('｜1 门课'));
          expect(human.out, contains('可选教学周：1–5'));
          expect(human.out, contains('周六'));
          expect(human.out, contains('示例课程 FRIDAY'));
          expect(human.out, isNot(contains('示例课程 SATURDAY')));

          final outOfRange = await run([...args, '--week', '6']);
          expect(outOfRange.code, 2, reason: outOfRange.out);
          expect(jsonDecode(outOfRange.out)['error'], containsPair('code', 'usage'));
        },
        createHttpClient: (_) {
          httpClients++;
          throw StateError('Offline CLI attempted to create an HTTP client');
        },
      );
      expect(httpClients, 0);
    },
  );

  test(
    'schedule, today and live-class prefer live calendar effects and fall back offline',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      expect(
        await kernel.setPlatformGuid('00000000-0000-4000-8000-000000000001'),
        isTrue,
      );
      await (await kernel.box(scheduleCacheBoxName)).put(
        'schedule|2026|0|$account',
        jsonEncode({
          'entries': [
            {
              'courseCode': 'SYNTHETIC-FRIDAY',
              'courseName': '示例周五课程',
              'classTimes': [
                {
                  'dayOfWeek': 'friday',
                  'startWeek': 4,
                  'endWeek': 4,
                  'startPeriod': 1,
                  'endPeriod': 2,
                  'classroom': '示例教室',
                },
              ],
            },
          ],
        }),
      );
      var liveAvailable = true;
      final periodAdapter = _SspTestAdapter(
        (request) {
          if (liveAvailable && request.path == '/public/SchoolCalendar.show.jsp') {
            expect(request.data, contains('sel_xn_xq=2026-0'));
            return '''<table>
<tr><td>月份</td><td>2026-09</td></tr>
<tr><td>周次</td><td>一</td></tr>
<tr><td>第17周</td><td><span class="workday">5</span></td></tr>
</table>''';
          }
          return '<html></html>';
        },
        setCookie: (request) => request.path == '/public/SchoolCalendar.jsp'
            ? 'JSESSIONID=synthetic-calendar-session; Path=/'
            : null,
      );
      final imsAdapter = _SspTestAdapter((_) => '''
        <table><tr><td>示例班代码</td><td>示例班</td>
        <td>[SYNTHETIC-FRIDAY]示例周五课程</td><td>2</td><td>1</td>
        <td>选修</td><td>示例教师</td><td>已选</td><td>否</td><td>否</td>
        <td>4-4周 五[1-2] 示例教室</td><td></td></tr></table>
      ''');
      final wxCalendar = _SspTestAdapter(
        (_) => jsonEncode(liveAvailable
            ? {
                'code': 1,
                'result': {
                  'result': {
                    'result': [
                      {
                        'id': 1,
                        'term': '261',
                        'start_date': '2026-09-07',
                        'end_date': '2027-01-16',
                        'remark': '<p>10月1日 国庆节放假</p>',
                      },
                    ],
                  },
                },
              }
            : {'code': 0}),
        contentType: Headers.jsonContentType,
      );
      Future<({int code, String out, String err})> runFixture(List<String> args) =>
          run(args, now: DateTime(2026, 10, 2, 7), kernelOpener: ({
            dataDir,
            account,
          }) async {
            final opened = await opener()(dataDir: dataDir, account: account);
            opened.schoolCalendarDio.httpClientAdapter = periodAdapter;
            opened.wxcalDio.httpClientAdapter = wxCalendar;
            if (!args.contains('--cached')) {
              final session = await opened.imsSession(account: account);
              await session.adopt('synthetic-ims-session');
              session.dio.httpClientAdapter = imsAdapter;
            }
            return opened;
          });
      var attemptedExternalHttp = 0;
      await HttpOverrides.runZoned(
        () async {
          const args = ['schedule', '--week', '4'];
          final live = await runFixture(args);
          expect(live.code, 0, reason: live.out);
          final liveEnvelope = jsonDecode(live.out);
          final liveData = liveEnvelope['data'];
          expect(liveData['lastWeek'], 17);
          expect(liveEnvelope['meta']['lastWeekSource'], 'school-calendar');
          expect(liveData['days'][3], containsPair('effect', 'holiday'));
          expect(liveData['days'][4], containsPair('effect', 'normal'));
          expect(liveData['count'], 1);
          final today = await runFixture(['today']);
          expect(today.code, 0, reason: today.out);
          expect(jsonDecode(today.out)['data']['count'], 1);
          final liveClass = await runFixture(['live-class']);
          expect(liveClass.code, 0, reason: liveClass.out);
          expect(jsonDecode(liveClass.out)['data']['status'], 'upcoming');
          expect(wxCalendar.requests, 3);

          final ignored = await runFixture(['today', '--no-effects']);
          expect(ignored.code, 0, reason: ignored.out);
          expect(jsonDecode(ignored.out)['data']['count'], 1);
          final cachedToday = await runFixture(['today', '--cached']);
          expect(cachedToday.code, 0, reason: cachedToday.out);
          expect(jsonDecode(cachedToday.out)['data']['count'], 0);
          final cachedLive = await runFixture(['live-class', '--cached']);
          expect(cachedLive.code, 0, reason: cachedLive.out);
          expect(jsonDecode(cachedLive.out)['data']['status'], 'idle');
          expect(wxCalendar.requests, 3);
          expect(imsAdapter.requests, 4);
          expect(periodAdapter.requests, 4);

          final outOfRange = await runFixture(['schedule', '--week', '18']);
          expect(outOfRange.code, 2, reason: outOfRange.out);
          expect(jsonDecode(outOfRange.out)['error']['details'], {
            'lastWeek': 17,
            'lastWeekSource': 'school-calendar',
          });

          liveAvailable = false;
          final fallback = await runFixture(args);
          expect(fallback.code, 0, reason: fallback.out);
          final fallbackEnvelope = jsonDecode(fallback.out);
          final fallbackData = fallbackEnvelope['data'];
          expect(fallbackData['lastWeek'], 4);
          expect(fallbackEnvelope['meta']['lastWeekSource'], 'schedule');
          expect(fallbackData['days'][4], containsPair('effect', 'holiday'));
          expect(fallbackData['courses'], isEmpty);
          final fallbackToday = await runFixture(['today']);
          expect(fallbackToday.code, 0, reason: fallbackToday.out);
          expect(jsonDecode(fallbackToday.out)['data']['count'], 0);
          final fallbackLive = await runFixture(['live-class']);
          expect(fallbackLive.code, 0, reason: fallbackLive.out);
          expect(jsonDecode(fallbackLive.out)['data']['status'], 'idle');
        },
        createHttpClient: (_) {
          attemptedExternalHttp++;
          throw StateError('No unmocked HTTP requests allowed');
        },
      );
      // All HTTP is handled by in-memory adapters; never open a socket.
      expect(attemptedExternalHttp, 0);
      expect(wxCalendar.requests, 6);
    },
  );

  test(
    'schedule overlays account-scoped reschedules on a holiday and separates records by term',
    () async {
      const first = '2202500001';
      const second = '2202500002';
      await seedAccount(cardNumber: first);
      final kernel = AppKernel.instance;
      await (await kernel.accountRepository()).saveAccount(
        Account(cardNumber: second, password: 'Test123456'),
      );
      final schedules = await kernel.box(scheduleCacheBoxName);
      await schedules.put(
        'schedule|2026|0|$first',
        jsonEncode({
          'entries': [
            for (final (code, day, teacher) in [
              ('MOVE-101', 'monday', '原任教师'),
              ('STAY-101', 'friday', '常规教师'),
            ])
              {
                'courseCode': code,
                'courseName': '示例课程 $code',
                'teacherName': teacher,
                'classTimes': [
                  {
                    'startWeek': 4,
                    'endWeek': 4,
                    'startPeriod': 1,
                    'endPeriod': 2,
                    'dayOfWeek': day,
                    'classroom': '示例教室',
                  },
                ],
              },
          ],
        }),
      );
      await schedules.put(
        'schedule|2026|0|$second',
        schedules.get('schedule|2026|0|$first')!,
      );
      Reschedule move(String id, {DayOfWeek targetDay = DayOfWeek.friday}) => Reschedule(
        id: id,
        kind: RescheduleKind.move,
        scope: RescheduleScope.once,
        week: 4,
        courseCode: 'MOVE-101',
        courseName: '示例课程 MOVE-101',
        originDay: DayOfWeek.monday,
        originStartPeriod: 1,
        originEndPeriod: 2,
        originClassroom: '示例教室',
        targetDay: targetDay,
        targetStartPeriod: 3,
        targetEndPeriod: 4,
        targetClassroom: '示例教室',
        newTeacher: '调课教师',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: DateTime(2026, 9, 1),
      );
      await (await kernel.rescheduleRepository(account: first)).save(
        year: '2026',
        semester: '0',
        records: [move('move-current')],
      );
      await (await kernel.rescheduleRepository(account: first)).save(
        year: '2026',
        semester: '1',
        records: [move('move-other-term', targetDay: DayOfWeek.tuesday)],
      );
      await (await kernel.rescheduleRepository(account: second)).save(
        year: '2026',
        semester: '0',
        records: [move('move-other-account', targetDay: DayOfWeek.wednesday)],
      );

      Future<Map<String, dynamic>> read(String account, List<String> flags) async {
        final result = await run([
          'schedule',
          '--year', '2026', '--term', '0', '--cached',
          '--account', account,
          ...flags,
        ]);
        expect(result.code, 0, reason: result.out);
        return jsonDecode(result.out)['data'] as Map<String, dynamic>;
      }

      final data = await read(first, ['--week', '4']);
      final courses = data['courses'] as List;
      expect(courses.map((e) => e['courseCode']), ['MOVE-101']);
      final moved = (courses.single['classTimes'] as List).single;
      expect(moved, containsPair('mark', 'moved'));
      expect(moved, containsPair('teacher', '调课教师'));
      expect(moved, containsPair('rescheduleId', 'move-current'));
      expect(moved, containsPair('dayOfWeek', 'friday'));

      final all = await read(first, ['--week', '4', '--all']);
      final allSlots = (all['courses'] as List).single['classTimes'] as List;
      expect(allSlots.map((e) => e['mark']), ['movedAway', 'moved']);

      final template = await read(first, ['--template']);
      expect(template['week'], isNull);
      final templateSlots = (template['courses'] as List).first['classTimes'] as List;
      expect(templateSlots.single, containsPair('onceRescheduleCount', 1));
      expect(templateSlots.single, containsPair('mark', 'normal'));

      final otherAccount = await read(second, ['--week', '4']);
      final otherSlots = (otherAccount['courses'] as List).single['classTimes'] as List;
      expect(otherSlots.single, containsPair('rescheduleId', 'move-other-account'));
      expect(otherSlots.single, containsPair('dayOfWeek', 'wednesday'));
    },
  );

  test(
    'schedule exposes the same current-term period table as the GUI even for a historical template',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      final kernel = AppKernel.instance;
      final schedules = await kernel.box(scheduleCacheBoxName);
      await schedules.put('schedule|2025|0|$account', jsonEncode({
        'entries': [{
          'courseCode': 'SYNTHETIC-A',
          'courseName': '示例课程',
          'classTimes': [{
            'dayOfWeek': 'wednesday',
            'startWeek': 1,
            'endWeek': 18,
            'startPeriod': 1,
            'endPeriod': 2,
            'classroom': '示例教室',
          }],
        }],
      }));
      const args = ['schedule', '--year', '2025', '--term', '0', '--cached'];
      final noNetwork = _SspTestAdapter((_) => fail('cached schedule went online'));
      kernel.schoolCalendarDio.httpClientAdapter = noNetwork;
      final builtin = await run(args);
      expect(builtin.code, 0, reason: builtin.out);
      final builtinTable = jsonDecode(builtin.out)['data']['periodTable'];
      expect(builtinTable, containsPair('source', 'builtin'));
      expect(builtinTable['periods'], hasLength(12));

      final tables = await kernel.box(periodTableBoxName);
      for (final (termCode, firstStart) in [('2025-0', '08:05'), ('2026-0', '08:10')]) {
        await tables.put('periodTable|$termCode', jsonEncode({
          'termCode': termCode,
          'label': '示例作息表',
          'source': 'remote',
          'periods': [
            for (var i = 1; i <= 12; i++)
              {'index': i, 'start': i == 1 ? firstStart : '09:00', 'end': '10:00'},
          ],
        }));
      }
      final historical = await run(args);
      expect(historical.code, 0, reason: historical.out);
      final data = jsonDecode(historical.out)['data'];
      expect(data['term'], containsPair('xn', 2025));
      expect(data['week'], isNull);
      expect(data['days'][2]['date'], isNull);
      expect(data['periodTable'], containsPair('termCode', '2026-0'));
      expect(data['periodTable']['periods'][0], containsPair('start', '08:10'));

      final week = await run([...args, '--week', '1', '--human']);
      expect(week.code, 0, reason: week.err);
      expect(week.out, contains('第 1 教学周'));
      expect(week.out, contains('08:10–10:00'));
      final weekJson = await run([...args, '--week', '1']);
      final weekData = jsonDecode(weekJson.out)['data'];
      expect(weekData['week'], 1);
      expect(weekData['days'][2]['date'], isNull);

      for (final flags in [
        ['--week', '0'],
        ['--template', '--week', '1'],
      ]) {
        final bad = await run([...args, ...flags]);
        expect(bad.code, CliErrorCode.usage.exitCode, reason: bad.out);
      }
      expect(noNetwork.requests, 0);
    },
  );

  test(
    'reschedules reads the selected term from the account-scoped kernel repository',
    () async {
      await seedAccount();
      final kernel = await AppKernel.open(dataDir: tmp.path);
      const first = '2202500001';
      const second = '2202500002';
      await (await kernel.accountRepository()).saveAccount(
        Account(cardNumber: second, password: 'Test123456'),
      );
      final record = Reschedule(
        id: 'synthetic-reschedule-1',
        kind: RescheduleKind.move,
        scope: RescheduleScope.once,
        week: 3,
        courseCode: 'SYNTH-101',
        courseName: '示例课程',
        originDay: DayOfWeek.monday,
        originStartPeriod: 1,
        originEndPeriod: 2,
        originClassroom: '示例楼101',
        targetDay: DayOfWeek.wednesday,
        targetStartPeriod: 3,
        targetEndPeriod: 4,
        targetClassroom: '示例楼203',
        note: '合成测试记录',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: DateTime(2026, 9, 1),
      );
      await (await kernel.rescheduleRepository(
        account: first,
      )).save(year: '2026', semester: '0', records: [record]);
      await (await kernel.rescheduleRepository(
        account: first,
      )).save(year: '2026', semester: '1', records: const []);

      final result = await run([
        'reschedules',
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out) as Map<String, dynamic>;
      expect(envelope['ok'], isTrue);
      expect(envelope['meta']['source'], 'local');
      expect(envelope['data']['count'], 1);
      expect(envelope['data']['term']['xn'], 2026);
      expect(envelope['data']['term']['xq'], 0);
      final row = (envelope['data']['records'] as List).single;
      expect(row['id'], record.id);
      expect(row['summary'], record.summary);
      expect(row['scopeText'], record.scopeText);
      expect(row['note'], '合成测试记录');

      final otherTerm = await run([
        'reschedules',
        '--year',
        '2026',
        '--term',
        '1',
        '--account',
        first,
      ]);
      expect(jsonDecode(otherTerm.out)['data']['records'], isEmpty);
      final otherAccount = await run([
        'reschedules',
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        second,
      ]);
      expect(jsonDecode(otherAccount.out)['data']['records'], isEmpty);

      final addedRecord = Reschedule(
        id: 'synthetic-reschedule-added',
        kind: RescheduleKind.extra,
        scope: RescheduleScope.once,
        week: 4,
        courseCode: '',
        courseName: '示例补课',
        targetDay: DayOfWeek.friday,
        targetStartPeriod: 5,
        targetEndPeriod: 6,
        targetClassroom: '示例楼205',
        createdAt: DateTime(2026, 9, 2),
        updatedAt: DateTime(2026, 9, 2),
      );
      final added = await run([
        'reschedules',
        'add',
        '--record-json',
        jsonEncode(addedRecord.toJson()),
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(added.code, 0, reason: added.out);
      expect(jsonDecode(added.out)['data']['records'], hasLength(2));

      final invalidJson = await run([
        'reschedules',
        'add',
        '--record-json',
        '{bad',
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(invalidJson.code, 2, reason: invalidJson.out);
      expect(jsonDecode(invalidJson.out)['error']['code'], 'usage');

      final invalidRecord = await run([
        'reschedules',
        'add',
        '--record-json',
        jsonEncode({...addedRecord.toJson(), 'week': 25}),
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(invalidRecord.code, 2, reason: invalidRecord.out);
      expect(jsonDecode(invalidRecord.out)['error']['code'], 'usage');

      final cachedWrite = await run([
        'reschedules',
        'delete',
        record.id,
        '--cached',
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(cachedWrite.code, 2, reason: cachedWrite.out);
      expect(jsonDecode(cachedWrite.out)['error']['code'], 'usage');

      final missingDelete = await run([
        'reschedules',
        'delete',
        'synthetic-reschedule-missing',
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(missingDelete.code, 6, reason: missingDelete.out);
      expect(jsonDecode(missingDelete.out)['error']['code'], 'unavailable');

      final mismatch = await run([
        'reschedules',
        'edit',
        record.id,
        '--record-json',
        jsonEncode(addedRecord.toJson()),
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(mismatch.code, 2, reason: mismatch.out);
      expect(jsonDecode(mismatch.out)['error']['code'], 'usage');

      final editedRecord = Reschedule(
        id: addedRecord.id,
        kind: addedRecord.kind,
        scope: addedRecord.scope,
        week: addedRecord.week,
        courseCode: addedRecord.courseCode,
        courseName: '示例补课（已调整）',
        targetDay: addedRecord.targetDay,
        targetStartPeriod: addedRecord.targetStartPeriod,
        targetEndPeriod: addedRecord.targetEndPeriod,
        targetClassroom: addedRecord.targetClassroom,
        createdAt: addedRecord.createdAt,
        updatedAt: DateTime(2026, 9, 3),
      );
      final edited = await run([
        'reschedules',
        'edit',
        addedRecord.id,
        '--record-json',
        jsonEncode(editedRecord.toJson()),
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(edited.code, 0, reason: edited.out);
      expect(jsonDecode(edited.out)['data']['records'], hasLength(2));
      expect(
        (jsonDecode(edited.out)['data']['records'] as List)
            .cast<Map<String, dynamic>>()
            .singleWhere((row) => row['id'] == addedRecord.id)['courseName'],
        '示例补课（已调整）',
      );

      final deleted = await run([
        'reschedules',
        'delete',
        addedRecord.id,
        '--year',
        '2026',
        '--term',
        '0',
        '--account',
        first,
      ]);
      expect(deleted.code, 0, reason: deleted.out);
      expect(jsonDecode(deleted.out)['data']['records'], hasLength(1));
    },
  );

  test('reschedules clear requires confirmation and only clears the named account and term', () async {
    const first = '2202500001';
    const second = '2202500002';
    await seedAccount();
    final kernel = await AppKernel.open(dataDir: tmp.path);
    await (await kernel.accountRepository()).saveAccount(
      Account(cardNumber: second, password: 'Test123456'),
    );
    final record = Reschedule(
      id: 'synthetic-clear-reschedule',
      kind: RescheduleKind.extra,
      scope: RescheduleScope.once,
      week: 3,
      courseCode: '',
      courseName: '示例补课',
      targetDay: DayOfWeek.friday,
      targetStartPeriod: 5,
      targetEndPeriod: 6,
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
    );
    const scopes = [(first, '2'), (first, '1'), (second, '2')];
    for (final (account, semester) in scopes) {
      await (await kernel.rescheduleRepository(account: account)).save(
        year: '2026', semester: semester, records: [record],
      );
    }

    final noNetwork = _SspTestAdapter((_) => fail('reschedules went online'));
    kernel.loginDio.httpClientAdapter = noNetwork;
    List<String> scope(String account, String term) =>
        ['--account', account, '--year', '2026', '--term', term];
    Future<List<dynamic>> records(String account, String term) async {
      final result = await run(['reschedules', 'list', ...scope(account, term)]);
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data']['records'] as List<dynamic>;
    }

    const clear = ['reschedules', 'clear'];
    for (final flags in [
      scope(first, '2'),
      [...scope(first, '2'), '--force', '--cached'],
      [...scope(first, 'bad'), '--force'],
      ['--year', '2026', '--term', '2', '--force'],
    ]) {
      final refused = await run([...clear, ...flags]);
      expect(refused.code, CliErrorCode.usage.exitCode, reason: refused.out);
      expect(jsonDecode(refused.out)['error']['code'], 'usage');
    }
    expect(await records(first, '2'), hasLength(1));

    final result = await run([...clear, ...scope(first, '2'), '--force']);
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data']['records'], isEmpty);
    expect(await records(first, '2'), isEmpty);
    expect(await records(first, '1'), hasLength(1));
    expect(await records(second, '2'), hasLength(1));
    expect(noNetwork.requests, 0);
  });

  test('help --json 列出全部命令与版本', () async {
    final r = await run(['help', '--json']);
    expect(r.code, 0);
    expect(r.out, contains('"ok": true'));
    expect(r.out, contains('"command": "help"'));
    expect(r.out, contains('"version": "$kCliVersion"'));
    for (final name in [
      'status',
      'accounts',
      'login',
      'logout',
      'grades',
      'weighted',
      'schedule',
      'reschedules',
      'today',
      'student',
      'terms',
      'timetable',
      'free-classroom',
      'electricity',
      'curriculum',
      'data-center',
      'course-selection',
      'graduation',
      'rules',
      'sites',
      'campus',
      'campus-map',
      'wiki',
      'competition',
      'competition-award',
      'recommendation',
      'tice',
      'mail',
      'leave',
      'aa',
      'calendar',
      'ehall',
    ]) {
      expect(r.out, contains('"name": "$name"'), reason: 'help 里应列出 $name');
    }
  });

  test(
    'sites reads GUI favorites and writes the same local preference',
    () async {
      const library = 'https://lib.jxufe.edu.cn/';
      await AppKernel.open(dataDir: tmp.path);
      final gui = SiteFavoritesStore();
      await gui.add(library);
      gui.dispose();

      final list = await run([
        'sites',
        '--cached',
        '--favorites',
        '--query',
        '图书馆',
      ]);
      expect(list.code, 0, reason: list.out);
      final sections = jsonDecode(list.out)['data']['sections'] as List;
      expect(sections.single['id'], 'fav');
      expect((sections.single['sites'] as List).single['url'], library);

      final blocked = await run(['sites', 'unfavorite', library, '--cached']);
      expect(blocked.code, 2, reason: blocked.out);
      final remove = await run(['sites', 'unfavorite', library]);
      expect(remove.code, 0, reason: remove.out);
      expect(jsonDecode(remove.out)['data']['favorite'], isFalse);
      final add = await run(['sites', 'favorite', library]);
      expect(add.code, 0, reason: add.out);
      await AppKernel.open(dataDir: tmp.path);
      final reopened = SiteFavoritesStore();
      addTearDown(reopened.dispose);
      await reopened.ensureLoaded();
      expect(reopened.keys, {library});
    },
  );

  test(
    'campus-map exposes offline vector data and official map assets',
    () async {
      final list = await run(['--cached', 'campus-map']);
      expect(list.code, 0, reason: list.out);
      final catalog = jsonDecode(list.out)['data'];
      expect(catalog['vectorMaps'], hasLength(4));
      expect(catalog['officialMaps'], hasLength(7));
      expect(catalog['myCampus'], isNull);
      expect(catalog['defaultVectorCampus'], 'jiaoqiao');

      final set = await run(['campus', 'set', 'mailu']);
      expect(set.code, 0, reason: set.out);
      final preferred = await run(['campus-map', 'list', '--cached']);
      expect(preferred.code, 0, reason: preferred.out);
      final preferredData = jsonDecode(preferred.out)['data'];
      expect(preferredData['myCampus'], 'mailu');
      expect(preferredData['defaultVectorCampus'], 'mailu');
      final officialMaps = preferredData['officialMaps'] as List;
      expect(officialMaps.map((map) => map['id']),
          ['mlbq', 'mlnq', 'nt16_i1', 'jqbq', 'jqnq', 'fly', 'qsxq']);
      expect(officialMaps.where((map) => map['isMyCampus'] == true).map((map) => map['id']),
          ['mlbq', 'mlnq']);

      final defaultMap = await run(['campus-map', 'vector', '--cached']);
      expect(defaultMap.code, 0, reason: defaultMap.out);
      expect(jsonDecode(defaultMap.out)['data']['id'], 'mailu');

      final result = await run([
        'campus-map',
        'vector',
        'jiaoqiao',
        '--cached',
      ]);
      expect(result.code, 0, reason: result.out);
      final geometry = jsonDecode(result.out)['data'];
      expect(geometry['id'], 'jiaoqiao');
      expect(geometry['building'], isNotEmpty);
      expect(geometry['attribution'], contains('OpenStreetMap'));

      final original = await run(['campus-map', 'official', 'jqbq']);
      expect(original.code, 0, reason: original.out);
      final path = jsonDecode(original.out)['data']['path'] as String;
      expect(await File(path).exists(), isTrue);

      final invalid = await run(['campus-map', 'vector', '../rules']);
      expect(invalid.code, 2);
      final missing = await run([
        'campus-map',
        'official',
        'jqbq',
        '--assets-dir',
        tmp.path,
      ]);
      expect(missing.code, 6);
    },
  );

  test(
    'wiki searches and reads the bundled campus wiki without an account',
    () async {
      final result = await run([
        'wiki',
        'search',
        '新媒体',
        '--titles-only',
        '--cached',
      ]);
      expect(result.code, 0, reason: result.out);
      final hits = jsonDecode(result.out)['data']['titleHits'] as List;
      final site = hits.firstWhere((hit) => hit['title'] == '官方QQ频道及其他新媒体平台');
      final article = await run(['wiki', 'read', site['id'] as String]);
      expect(article.code, 0, reason: article.out);
      final data = jsonDecode(article.out)['data'];
      expect(data['title'], site['title']);
      expect(data['markdown'], isNotEmpty);
      final missing = await run(['wiki', 'read', '../meta/catalog.json']);
      expect(missing.code, 2, reason: missing.out);
    },
  );

  test('无参数：非终端（agent）默认 JSON 帮助', () async {
    final r = await run([]);
    expect(r.code, 0);
    expect(r.out, contains('"globalOptions"'));
  });

  test('无参数：终端里默认人读帮助', () async {
    final r = await run([], stdoutIsTerminal: true);
    expect(r.code, 0);
    expect(r.out, contains('用法：sjxufe <命令>'));
    expect(r.out, contains('退出码：0 成功'));
  });

  test('version 命令', () async {
    final r = await run(['version']);
    expect(r.code, 0);
    expect(r.out, contains('"cli": "$kCliVersion"'));
  });

  test('未知命令 → usage + 退出码 2', () async {
    final r = await run(['不存在的命令']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('"code": "usage"'));
    expect(r.out, contains('"ok": false'));
  });

  test('未登录时 grades → not_logged_in + 退出码 3', () async {
    final r = await run(['grades']);
    expect(r.code, CliErrorCode.notLoggedIn.exitCode);
    expect(r.out, contains('"code": "not_logged_in"'));
  });

  group('ehall request', () {
    test('帮助列出参数', () async {
      final r = await run(['ehall', 'request', '--help']);
      expect(r.code, 0);
      expect(r.out, contains('--max-body-bytes'));
    });

    test('用法错误先于账号检查', () async {
      for (final args in <List<String>>[
        [],
        ['request', 'https://example.com/'],
        ['request', 'https://ssl.jxufe.edu.cn/cas/login'],
        ['request', '--url'],
        [
          'request',
          'http://ehall.jxufe.edu.cn/',
          '--url=http://ehall.jxufe.edu.cn/',
        ],
        ['request', '--max-body-bytes'],
        ['request', '--max-body-bytes=-1'],
      ]) {
        final r = await run(['ehall', ...args]);
        expect(r.code, CliErrorCode.usage.exitCode, reason: '$args');
      }
    });

    test('默认 URL 需要已登录账号', () async {
      final r = await run(['ehall', 'request']);
      expect(r.code, CliErrorCode.notLoggedIn.exitCode);
    });

    test('--cached 不触发登录或网络请求', () async {
      final r = await run(['ehall', 'request', '--cached']);
      expect(r.code, CliErrorCode.cacheMiss.exitCode);
    });

    test('账号存在但没有统一认证会话时返回安全的认证错误', () async {
      await seedAccount();
      final r = await run(['ehall', 'request', '--verbose']);
      expect(r.code, CliErrorCode.auth.exitCode);
      expect(r.out, contains('"code": "auth_failed"'));
      expect(r.err, isEmpty);
    });
  });

  test('登录后但没有课表缓存：today --cached → cache_miss（退出码 5）', () async {
    await seedAccount();
    final r = await run(['today', '--cached']);
    expect(r.code, CliErrorCode.cacheMiss.exitCode);
    expect(r.out, contains('"code": "cache_miss"'));
  });

  test('class reminder preview distinguishes a plan from unavailable inputs', () async {
    await seedAccount();
    const account = '2202500001';
    const args = ['settings', 'class-reminder-plan', '--account', account];
    var networkAttempts = 0;

    Future<Map<String, dynamic>> preview(List<String> command, {DateTime? now}) async {
      final result = await HttpOverrides.runZoned(
        () => run(command, now: now),
        createHttpClient: (_) {
          networkAttempts++;
          throw StateError('reminder preview went online');
        },
      );
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data'] as Map<String, dynamic>;
    }

    Future<void> saveSchedule(String owner, String value) async {
      final kernel = await AppKernel.open(dataDir: tmp.path);
      await (await kernel.box(scheduleCacheBoxName)).put('schedule|2026|0|$owner', value);
    }

    String scheduleFor(int week, {String weekday = 'wednesday'}) => jsonEncode({
      'entries': [
        {
          'courseName': '示例课程',
          'classTimes': [
            {
              'startWeek': week, 'endWeek': week,
              'startPeriod': 6, 'endPeriod': 6,
              'dayOfWeek': weekday, 'classroom': '合成教室',
            },
          ],
        },
      ],
    });
    await saveSchedule('2202500002', scheduleFor(9));
    final missing = await preview(args);
    expect(missing['status'], 'schedule_unavailable');
    expect(missing['reminders'], isNull);
    final noCalendar = await preview(args, now: DateTime(2030, 9, 4));
    expect(noCalendar['status'], 'calendar_unavailable');
    expect(noCalendar['reminders'], isNull);

    await saveSchedule(account, scheduleFor(1));
    final empty = await preview([...args, '--cached']);
    expect(empty['status'], 'ready');
    expect(empty['reminders'], isEmpty);

    await saveSchedule(account, scheduleFor(9));
    final ready = await preview([...args, '--cached']);
    expect(await preview(args), ready);
    expect(ready['status'], 'ready');
    expect(ready['teachingWeek'], 9);
    expect(ready['leadMinutes'], 30);
    final reminder = (ready['reminders'] as List).single;
    expect(reminder['triggerAt'], '2026-11-04T13:30:00.000');
    expect(reminder['startAt'], '2026-11-04T14:00:00.000');
    expect(reminder['dismissAfterSeconds'], 1800);
    expect(reminder['title'], '即将上课 · 示例课程');
    expect(reminder['body'], contains('合成教室'));
    expect(ready['previewOnly'], isTrue);

    await saveSchedule(account, scheduleFor(4, weekday: 'friday'));
    final holiday = await preview(args, now: DateTime(2026, 10, 1, 10));
    expect(holiday['reminders'], isEmpty);
    final makeup = await preview(args, now: DateTime(2026, 10, 8, 10));
    expect((makeup['reminders'] as List).single['triggerAt'],
        '2026-10-10T13:30:00.000');

    final disabled = await run(['settings', 'set', 'class_reminder_enabled', 'false']);
    expect(disabled.code, 0, reason: disabled.out);
    expect(await preview(args), allOf(
      containsPair('status', 'disabled'), containsPair('reminders', isEmpty),
    ));
    expect(networkAttempts, 0);
  });

  test('live-class --cached shows current and next class without network', () async {
    await seedAccount();
    const account = '2202500001';
    final kernel = AppKernel.instance;
    final noNetwork = _SspTestAdapter((_) => fail('cached live class went online'));
    kernel.schoolCalendarDio.httpClientAdapter = noNetwork;
    (await kernel.imsDio(account: account)).httpClientAdapter = noNetwork;
    await (await kernel.box(scheduleCacheBoxName)).put(
      'schedule|2026|0|$account',
      jsonEncode({
        'entries': [
          for (final (code, name, period) in [
            ('SYNTHETIC-A', '示例课程甲', 3),
            ('SYNTHETIC-B', '示例课程乙', 6),
          ])
            {
              'courseCode': code,
              'courseName': name,
              'teacherName': '示例教师',
              'classTimes': [
                {
                  'startWeek': 1,
                  'endWeek': 18,
                  'startPeriod': period,
                  'endPeriod': period,
                  'dayOfWeek': 'wednesday',
                  'classroom': '合成教室',
                },
              ],
            },
        ],
      }),
    );

    final result = await run(['live-class', '--cached']);
    expect(result.code, 0, reason: result.out);
    final envelope = jsonDecode(result.out);
    final data = envelope['data'];
    expect(data['status'], 'in_class');
    expect(data['teachingWeek'], 9);
    expect(data['current'], containsPair('courseCode', 'SYNTHETIC-A'));
    expect(data['current'], containsPair('classroom', '合成教室'));
    expect(data['current']['startAt'], '2026-11-04T09:55:00.000');
    expect(data['countdownSeconds'], 40 * 60);
    expect(data['next'], containsPair('courseCode', 'SYNTHETIC-B'));
    expect(data['next']['startAt'], '2026-11-04T14:00:00.000');
    expect(data['todaySessions'], [data['current'], data['next']]);
    expect(data['countdownTo'], data['current']['endAt']);
    expect(data['progress'], {'elapsedMinutes': 5, 'totalMinutes': 45});
    expect(data['teachingWeekContext'], {
      'label': '第 9 教学周',
      'parity': 'odd',
      'termCode': '261',
      'firstMonday': '2026-09-07',
    });
    expect(envelope['meta']['periodTable']['source'], 'builtin');
    expect(envelope['meta']['periodTable']['label'], isNotEmpty);

    for (final (hour, status) in [(7, 'upcoming'), (23, 'idle')]) {
      final other = await run(
        ['live-class', '--cached'], now: DateTime(2026, 11, 4, hour),
      );
      expect(other.code, 0, reason: other.out);
      final otherData = jsonDecode(other.out)['data'];
      expect(otherData['status'], status);
      expect(otherData['todaySessions'], data['todaySessions']);
      expect(otherData['progress'], isNull);
      expect(otherData['countdownTo'],
          status == 'upcoming' ? data['current']['startAt'] : null);
    }
    final human = await run(['live-class', '--cached', '--human']);
    expect(human.code, 0, reason: human.err);
    expect(human.out, contains('今日课程（2 节）'));
    expect(human.out, contains('示例课程乙'));
    expect(noNetwork.requests, 0);
  });

  test(
    'today reports the dashboard no-class reason for an empty weekend',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      final box = await kernel.box(scheduleCacheBoxName);
      await box.put(
        'schedule|2026|0|2202500001',
        jsonEncode({
          'entries': [
            {
              'courseCode': 'SYNTHETIC',
              'courseName': '合成课程',
              'classTimes': [
                {
                  'startWeek': 1,
                  'endWeek': 18,
                  'startPeriod': 1,
                  'endPeriod': 2,
                  'dayOfWeek': 'monday',
                  'classroom': '合成教室',
                },
              ],
            },
          ],
        }),
      );

      final r = await run(['today', '--date', '2026-11-07', '--cached']);
      expect(r.code, 0, reason: r.out);
      final data =
          (jsonDecode(r.out) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
      expect(data['count'], 0);
      expect(data['noClassReason'], '周末');
    },
  );

  test('guest overview returns the bundled calendar without personal requests', () async {
    var attempts = 0;
    final result = await HttpOverrides.runZoned(
      () => run(['overview', '--date', '2026-03-02']),
      createHttpClient: (_) {
        attempts++;
        throw StateError('guest overview must not make HTTP requests');
      },
    );
    expect(result.code, 0, reason: result.out);
    expect(attempts, 0);
    final envelope = jsonDecode(result.out);
    expect(envelope['meta']['source'], 'bundled');
    final cards = envelope['data']['cards'] as Map;
    expect(envelope['data']['status'], 'partial');
    expect(cards['calendar']['status'], 'ok');
    expect(cards['today']['data']['effect']['events'],
        contains(containsPair('text', '本科生开始上课。')));
    expect(cards['today']['data'], containsPair('courses', null));
    for (final key in ['today', 'electricity', 'net-fee', 'networkUsage',
      'grades', 'homework', 'volunteer', 'weighted']) {
      expect(cards[key]['status'], 'unavailable', reason: key);
      expect(cards[key]['error']['code'], 'not_logged_in', reason: key);
    }
    final direct = await run(['today', '--cached']);
    expect(direct.code, CliErrorCode.notLoggedIn.exitCode);
  });

  test('overview preserves official day events without a course snapshot', () async {
    await seedAccount();
    const args = ['--date', '2026-03-02', '--cached'];
    final result = await run(['overview', ...args]);
    expect(result.code, 0, reason: result.out);
    final data = jsonDecode(result.out)['data'];
    expect(data['status'], 'partial');
    final today = data['cards']['today'];
    expect(today['status'], 'unavailable');
    expect(today['error']['code'], 'cache_miss');
    expect(today['meta']['calendar'], 'offline-snapshot');
    expect(today['data']['date'], '2026-03-02');
    expect(today['data']['effect']['events'], contains(containsPair('text', '本科生开始上课。')));
    for (final key in ['courses', 'count', 'noClassReason']) {
      expect(today['data'], containsPair(key, null));
    }

    final human = await run(['overview', ...args, '--human']);
    expect(human.out, contains('本科生开始上课。'));
    expect(human.out, isNot(contains('当天没有课')));

    final direct = await run(['today', ...args]);
    expect(direct.code, CliErrorCode.cacheMiss.exitCode);
    expect(jsonDecode(direct.out)['error']['code'], 'cache_miss');
  });

  test('overview shows the selected day and its cancelled class like the GUI', () async {
    const account = '2202500001';
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    final cache = await kernel.box(scheduleCacheBoxName);
    await cache.put('schedule|2025|1|$account', jsonEncode({
      'entries': [
        {
          'courseCode': 'DEMO101', 'courseName': '示例旧学期课程',
          'classTimes': [
            {
              'startWeek': 1, 'endWeek': 16, 'startPeriod': 1, 'endPeriod': 2,
              'dayOfWeek': 'monday', 'classroom': '示例教室',
            },
          ],
        },
      ],
    }));
    final date = DateTime(2026, 3, 2);
    final cancellation = Reschedule(
      id: 'demo-cancelled', kind: RescheduleKind.cancel, scope: RescheduleScope.once,
      week: 1, courseCode: 'DEMO101', courseName: '示例旧学期课程',
      originDay: DayOfWeek.monday, originStartPeriod: 1, originEndPeriod: 2,
      createdAt: date, updatedAt: date,
    );
    final added = await run([
      'reschedules', 'add', '--year', '2025', '--term', '1',
      '--record-json', jsonEncode(cancellation.toJson()),
    ]);
    expect(added.code, 0, reason: added.out);
    const options = ['--date', '2026-03-02', '--cached'];

    final direct = await run(['today', ...options]);
    expect(direct.code, 0, reason: direct.out);
    final directData = jsonDecode(direct.out)['data'];
    expect(directData['term'], allOf(containsPair('xn', 2025), containsPair('xq', 1)));
    expect(directData['courses'], isEmpty);

    final aggregate = await run(['overview', ...options]);
    expect(aggregate.code, 0, reason: aggregate.out);
    final card = jsonDecode(aggregate.out)['data']['cards']['today'];
    expect(card['status'], 'ok', reason: aggregate.out);
    expect(card['data']['teachingWeek'], 1);
    expect(card['data']['courses'].single, allOf(
      containsPair('courseCode', 'DEMO101'), containsPair('mark', 'cancelled'),
    ));
    expect(card['data']['effect']['events'], contains(containsPair('text', '本科生开始上课。')));

    final human = await run(['overview', ...options, '--human']);
    expect(human.out, contains('本科生开始上课。'));
    expect(human.out, contains('示例旧学期课程'));
  });

  test('登录后但没有电费房间绑定：electricity → unavailable（退出码 6）', () async {
    await seedAccount();
    final r = await run(['electricity']);
    expect(r.code, CliErrorCode.unavailable.exitCode);
    expect(r.out, contains('"code": "unavailable"'));
    expect(r.out, contains('绑定'));
  });

  test('mail requires a saved account and platform GUID', () async {
    final noAccount = await run(['mail']);
    expect(noAccount.code, CliErrorCode.notLoggedIn.exitCode);
    expect(jsonDecode(noAccount.out)['error']['code'], 'not_logged_in');

    await seedAccount();
    final noGuid = await run(['mail']);
    expect(noGuid.code, CliErrorCode.unavailable.exitCode);
    expect(jsonDecode(noGuid.out)['error']['code'], 'unavailable');
    expect(noGuid.out, contains('GUID'));
  });

  test(
    'mail shares the GUI endpoint and masks the password by default',
    () async {
      await seedAccount();
      final kernel = AppKernel.instance;
      await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
      final adapter = _MyMailAdapter();
      kernel.wxCourseDio.httpClientAdapter = adapter;

      final result = await run(['mail']);
      expect(result.code, 0, reason: result.out);
      final envelope = jsonDecode(result.out) as Map<String, dynamic>;
      final data = envelope['data'] as Map<String, dynamic>;
      expect(data['email'], '2202500001@stu.jxufe.edu.cn');
      expect(data['password'], '**********');
      expect(data['maskedPassword'], '**********');
      expect(data['passwordRevealed'], isFalse);
      expect(result.out, isNot(contains('Test123456')));
      expect(adapter.requests, 1);
    },
  );

  test('mail only reveals the initial password with --show-password', () async {
    await seedAccount();
    final kernel = AppKernel.instance;
    await (await kernel.box('wxPlatform')).put('guid', 'synthetic-guid');
    kernel.wxCourseDio.httpClientAdapter = _MyMailAdapter();

    final result = await run(['mail', '--show-password']);
    expect(result.code, 0, reason: result.out);
    final data =
        (jsonDecode(result.out) as Map<String, dynamic>)['data']
            as Map<String, dynamic>;
    expect(data['password'], 'Test123456');
    expect(data['maskedPassword'], '**********');
    expect(data['passwordRevealed'], isTrue);
  });

  test(
    'mail --cached is a strict cache miss without opening the kernel',
    () async {
      final out = StringBuffer();
      final code = await runCli(
        ['mail', '--cached', '--json'],
        out: out,
        err: StringBuffer(),
        openKernel: ({dataDir, account}) =>
            fail('mail --cached opened the kernel'),
      );
      expect(code, CliErrorCode.cacheMiss.exitCode);
      expect(jsonDecode(out.toString())['error']['code'], 'cache_miss');
    },
  );

  test('毕业学分离线缺资料时返回部分报告，不把缺口当成零', () async {
    final r = await run(['graduation', '--cached', '--account', '2202500001']);
    expect(r.code, 0);
    final envelope = jsonDecode(r.out) as Map<String, dynamic>;
    expect(envelope['command'], 'graduation');
    final data = envelope['data'] as Map<String, dynamic>;
    expect(data['ready'], isFalse);
    expect(data['remaining'], isNull);
    expect(data['hasFailed'], isFalse);
    expect(data['failedCourses'], isEmpty);
    expect(data['failedCredits'], 0);
    expect(data['inProgressTotal'], 0);
    expect(data['electiveRequired'], isNull);
    expect(data['electiveRemaining'], isNull);
    expect(data['electiveSummary'], isNull);
    for (final section in ['compulsory', 'practice']) {
      final card = data[section] as Map<String, dynamic>;
      expect(card['available'], isFalse);
      for (final field in ['doneCount', 'totalCount', 'remaining', 'satisfied',
          'ratio', 'inProgressRatio']) {
        expect(card, containsPair(field, null));
      }
    }
    expect(data['unmatchedCredits'], 0);
    expect(data['notCountedCredits'], 0);
    expect(
      data['missing'],
      containsAll(['requirements', 'curriculum', 'practice']),
    );
    expect(data['electives'], isA<List>());
  });

  test('grades reads the exact GUI filter cache or reports a miss', () async {
    const account = '2202500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj></data>',
    ));
    final cache = GradesLocalDataSource(
      await kernel.accountBox(gradesCacheBoxName, account: account),
    );
    GradesResult result(String name) => GradesResult(grades: [
      Grade.fromMap({'courseName': name, 'score': '88', 'credit': '2'}),
    ]);
    await cache.saveGrades(
      const GradesQueryParams(
        enrollYear: '2025', timeLimit: TimeLimit.sinceEnrollment,
      ),
      result('示例全量课程'),
    );
    const selection = GradesState(
      timeLimit: TimeLimit.semester, academicYear: 2025, semesterXq: '1',
      showRawGrade: true, selectMajor: false, selectMinor: true,
      selectWeiZhuan: false,
    );
    await cache.saveGrades(selection.params, result('示例辅修课程'));
    final noNetwork = _SspTestAdapter((_) => fail('offline grades went online'));
    (await kernel.imsDio(account: account)).httpClientAdapter = noNetwork;

    Future<({int code, String out, String err})> read(String semester) => run([
      'grades', '--term', 'semester', '--academic-year', '2025',
      '--semester', semester, '--programs', 'minor', '--raw', '--cached',
    ]);
    final exact = await read('2');
    expect(exact.code, 0, reason: exact.out);
    final envelope = jsonDecode(exact.out);
    expect(envelope['data']['courses'].single['courseName'], '示例辅修课程');
    expect(envelope['meta']['academicYear'], 2025);
    expect(envelope['meta']['semester'], '2');
    expect(envelope['meta']['programs'], ['minor']);
    expect(envelope['meta']['raw'], isTrue);
    expect(envelope['meta']['cacheExactMatch'], isTrue);

    final missing = await read('1');
    expect(missing.code, 5, reason: missing.out);
    expect(jsonDecode(missing.out)['error']['code'], 'cache_miss');
    expect(missing.out, isNot(contains('示例全量课程')));

    for (final args in [
      ['--semester', '2'],
      ['--term'],
      ['--term', 'year', '--academic-year', '+2025'],
      ['--only-failed=bogus'],
    ]) {
      final invalid = await run(['grades', '--cached', ...args]);
      expect(invalid.code, 2, reason: invalid.out);
    }
    final legacy = await run(['grades', '--cached']);
    expect(jsonDecode(legacy.out)['data']['courses'].single['courseName'], '示例全量课程');
    final fallback = await run(['grades', '--term', 'year', '--cached']);
    expect(jsonDecode(fallback.out)['meta']['cacheExactMatch'], isFalse);
    expect(noNetwork.requests, 0);
  });

  test('grades exposes GUI overview and sorts contribution without moving practice into it', () async {
    const account = '2202500001';
    const college = '示例学院';
    const major = '示例专业';
    await seedAccount();
    final kernel = AppKernel.instance;
    addTearDown(kernel.close);
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj></data>',
    ));
    final cache = GradesLocalDataSource(
      await kernel.accountBox(gradesCacheBoxName, account: account),
    );
    Grade row(String code, String name, String score, String credit, String earned) =>
        Grade.fromMap({'courseCode': code, 'courseName': name, 'score': score,
          'credit': credit, 'earnedCredit': earned, 'gradePoint': '4'});
    await cache.saveGrades(
      const GradesQueryParams(enrollYear: '2025', timeLimit: TimeLimit.sinceEnrollment),
      GradesResult(grades: [
        row('P', '军事训练', '100', '4', '4'),
        row('A', '示例课程甲', '50', '1', '0'),
        row('B', '示例课程乙', '90', '2', '2'),
        row('C', '示例课程丙', '不及格', '1', '0'),
      ]),
    );
    final noNetwork = _SspTestAdapter((_) => fail('offline grades went online'));
    (await kernel.imsDio(account: account)).httpClientAdapter = noNetwork;

    final normal = await run(['grades', '--cached']);
    expect(normal.code, 0, reason: normal.out);
    final normalData = jsonDecode(normal.out)['data'];
    expect(normalData['recommendation'], isNull);
    expect(normalData['courses'].first['courseImportance'], isNull);
    expect(normalData['courses'].map((row) => row['courseCode']), ['P', 'A', 'B', 'C']);
    expect(normalData['summary']['weightedAverage'], 90);
    expect(normalData['summary']['gpa'], 4);
    expect(normalData['overview'], {
      'courseCount': 3, 'credits': 4, 'weightedAverage': 57.5, 'gpa': 2,
    });
    expect(normalData['courses'].last['failed'], isTrue);

    for (final (sort, expected) in [
      ('contribution:asc', ['C', 'A', 'B', 'P']),
      ('contribution:desc', ['B', 'A', 'C', 'P']),
      ('score:desc', ['P', 'B', 'A', 'C']),
    ]) {
      final response = await run(['grades', '--cached', '--sort', sort]);
      expect(response.code, 0, reason: response.out);
      final envelope = jsonDecode(response.out);
      final rows = envelope['data']['courses'];
      expect(rows.map((row) => row['courseCode']), expected);
      expect(rows.singleWhere((row) => row['courseCode'] == 'P')['contribution'], isNull);
      expect(rows.singleWhere((row) => row['courseCode'] == 'B')['contribution'], 65);
      expect(envelope['meta']['sort'], sort);
    }
    final invalid = await run(['grades', '--cached', '--sort', 'unknown']);
    expect(invalid.code, 2, reason: invalid.out);
    for (final input in ['[]', '{"A":"95"}', '{"A":1e999}', '{"UNKNOWN":95}']) {
      final invalid = await run(['grades', '--cached', '--retake-json', input]);
      expect(invalid.code, 2, reason: invalid.out);
      expect(jsonDecode(invalid.out)['error']['code'], 'usage');
    }
    final fallback = await run([
      'grades', '--cached', '--term', 'year', '--retake-json', '{"A":95}',
    ]);
    expect(jsonDecode(fallback.out)['error']['code'], 'cache_miss');

    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj><yxb>$college</yxb><zymc>$major</zymc></data>',
    ));
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(College('DEMO', college, 'DEMO'));
    await MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    ).saveMajor(Major(id: 'DEMO', name: major, code: 'DEMO', year: 2025, collegeName: college));
    await PracticeCurriculumLocalDataSource(
      await kernel.box(practiceCurriculumBoxName),
    ).save(
      year: 2025, collegeName: college, majorName: major,
      curriculum: const PracticeCurriculum(
        year: 2025, collegeName: college, majorName: major,
        stages: [PracticeStage(index: 1, code: 'C', name: '旧版实践名称', credit: 1)],
      ),
    );
    final withPractice = await run(['grades', '--cached', '--sort', 'contribution:desc']);
    expect(withPractice.code, 0, reason: withPractice.out);
    final envelope = jsonDecode(withPractice.out);
    expect(envelope['meta']['practiceExclusions'], 'curriculum');
    expect(envelope['data']['overview']['courseCount'], 2);
    expect(envelope['data']['overview']['weightedAverage'], closeTo(230 / 3, 1e-10));
    final rows = envelope['data']['courses'];
    expect(rows.map((row) => row['courseCode']), ['B', 'A', 'P', 'C']);
    expect(rows.last['contribution'], isNull);
    expect(noNetwork.requests, 0);
  });

  test('data-center relogin replaces only the selected account session', () async {
    const target = '2202500001';
    const other = '2202500002';
    const newSession = 'synthetic-renewed-dzj';
    const otherSession = 'synthetic-other-dzj';
    const tgc = 'synthetic-dzj-tgc';
    const ticket = 'synthetic-dzj-ticket';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount(cardNumber: target);
    await seedAccount(cardNumber: other);
    final initial = AppKernel.instance;
    final auth = AuthLocalDataSource(await initial.box(authBoxName));
    await auth.saveTgc(target, tgc);
    final sessions = DzjAuthLocalDataSource(await initial.box(dzjAuthBoxName));
    await sessions.saveSession(target, DzjSession(session: 'synthetic-old-dzj', fixedSalt: salt));
    await sessions.saveSession(other, DzjSession(session: otherSession, fixedSalt: salt));

    final calls = <String>[];
    final cas = _SspTestAdapter((request) {
      calls.add('cas');
      expect(request.uri.path, '/cas/login');
      expect(request.headers['Cookie'], contains(tgc));
      return '';
    }, location: (_) => 'https://dzj.jxufe.edu.cn/app/demo?ticket=$ticket');
    var breakCallback = false;
    final dzj = _SspTestAdapter((request) {
      calls.add('dzj');
      expect(request.uri.queryParameters['ticket'], ticket);
      if (breakCallback) {
        throw DioException.connectionError(
          requestOptions: request, reason: 'fixture: ${request.uri}',
        );
      }
      return '';
    }, location: (_) => 'https://dzj.jxufe.edu.cn/app/demo',
      setCookie: (_) => 'SESSION=$newSession; fixedSalt=$salt;');

    var openings = 0;
    Future<AppKernel> openWithAuth({String? dataDir, String? account}) async {
      openings++;
      final kernel = await opener()(dataDir: dataDir, account: account);
      kernel.loginDio.httpClientAdapter = cas;
      kernel.dataCenterDio.httpClientAdapter = dzj;
      return kernel;
    }

    final offline = await run([
      'data-center', 'relogin', '--cached', '--account', target,
    ], kernelOpener: openWithAuth);
    expect(offline.code, 2);
    expect(jsonDecode(offline.out)['error']['code'], 'usage');
    expect(openings, 0);

    final renewed = await run([
      'data-center', 'relogin', '--account', target, '--verbose',
    ], kernelOpener: openWithAuth);
    expect(renewed.code, 0, reason: renewed.out);
    expect(jsonDecode(renewed.out)['data'], {'renewed': true});
    expect(calls, ['cas', 'dzj']);
    for (final secret in [ticket, tgc, newSession, salt]) {
      expect(renewed.out + renewed.err, isNot(contains(secret)));
    }
    final reopened = await opener()();
    final persisted = DzjAuthLocalDataSource(await reopened.box(dzjAuthBoxName));
    expect(persisted.getSession(target)?.session, newSession);
    expect(persisted.getSession(other)?.session, otherSession);
    expect((await reopened.currentAccountRecord())?.cardNumber, other);

    final noTgc = await run([
      'data-center', 'relogin', '--account', other,
    ], kernelOpener: openWithAuth);
    expect(noTgc.code, 4, reason: noTgc.out);
    expect(jsonDecode(noTgc.out)['error']['code'], 'auth_failed');
    expect(calls, ['cas', 'dzj']);

    breakCallback = true;
    final failed = await run([
      'data-center', 'relogin', '--account', target, '--verbose',
    ], kernelOpener: openWithAuth);
    expect(failed.code, 4, reason: failed.out);
    expect(jsonDecode(failed.out)['error']['code'], 'network_failed');
    expect(failed.out + failed.err, isNot(contains(ticket)));
    expect(calls, ['cas', 'dzj', 'cas', 'dzj']);
  });

  test('data-center peer-list merges sources, reports truncation and filters locally', () async {
    const account = '2202500001';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount();
    final kernel = AppKernel.instance;
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    final slots = <(String, int)>[];
    var reportTotal = true;
    Future<AppKernel> openWithPeers({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.dataCenterDio.httpClientAdapter = _SspTestAdapter((request) {
        expect(request.uri.path, '/api/app/component/data/search');
        final body = jsonDecode(DzjCrypto.decrypt(request.data as String, salt));
        final source = body['componentId'] as String;
        final index = body['index'] as int;
        slots.add((source, index));
        expect(body['filterConfig'], isEmpty);
        final primary = source == 'u:fcd2d17a9131';
        return jsonEncode({'success': true, 'data': {
          if (reportTotal) 'total': primary ? 4 : 2,
          'pageInfo': primary ? [
            {'ykth': '2202500002', 'username': '同学甲', 'ssbj': '示例班'},
          ] : [
            {'kh': '2202500002', 'username': '同学甲', 'dept': '示例学院'},
            {'kh': '2202500003', 'username': '同学乙', 'dept': '第二学院'},
          ],
        }});
      }, contentType: 'application/json');
      return opened;
    }
    final response = await run([
      'data-center', 'peer-list', 'class', '--query', '示例学院', '--json',
    ], kernelOpener: openWithPeers);
    expect(response.code, 0, reason: response.out);
    final data = (jsonDecode(response.out) as Map)['data'] as Map;
    expect(data['listedCount'], 2);
    expect(data['matchedCount'], 1);
    expect(data['truncated'], isTrue);
    expect(data['sources'], [
      {'dimension': 'class', 'source': 'relation', 'listedCount': 1,
        'total': 4, 'truncated': true},
      {'dimension': 'relatedClass', 'source': 'related', 'listedCount': 2,
        'total': 2, 'truncated': false},
    ]);
    final row = (data['items'] as List).single as Map;
    expect(row['name'], '同学甲');
    expect(row['className'], '示例班');
    expect(row['college'], '示例学院');
    expect(row['sources'], ['relation', 'related']);
    expect(slots, unorderedEquals([
      ('u:fcd2d17a9131', 1), ('u:af43933a919c', 3),
    ]));

    slots.clear();
    reportTotal = false;
    final single = await run([
      'data-center', 'peer-list', 'major', '--query', ' 无匹配 ', '--json',
    ], kernelOpener: openWithPeers);
    expect(single.code, 0, reason: single.out);
    final singleData = jsonDecode(single.out)['data'];
    expect(singleData['truncated'], isNull);
    expect(singleData['listedCount'], 1);
    expect(singleData['matchedCount'], 0);
    expect(singleData['items'], isEmpty);
    expect(singleData['sources'], [
      {'dimension': 'major', 'source': 'relation', 'listedCount': 1,
        'total': null, 'truncated': null},
    ]);
    expect(slots, [('u:fcd2d17a9131', 2)]);

    slots.clear();
    final legacy = await run([
      'data-center', 'peers', 'class', '--json',
    ], kernelOpener: openWithPeers);
    expect(legacy.code, 0, reason: legacy.out);
    final legacyData = jsonDecode(legacy.out)['data'] as Map;
    expect(legacyData.keys, unorderedEquals(['dimension', 'label', 'items']));
    final legacyRow = (legacyData['items'] as List).single as Map;
    expect(legacyRow['className'], '示例班');
    expect(legacyRow['college'], isEmpty);
    expect(legacyRow.containsKey('sources'), isFalse);
    expect(slots, [('u:fcd2d17a9131', 1)]);
  });

  test('data-center relations returns the GUI relation counts and ratios', () async {
    const account = '2202500001';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount();
    final kernel = AppKernel.instance;
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    var failClassRoster = false;
    var failRelatedCounts = false;
    Future<AppKernel> openWithRelations({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      opened.loginDio.httpClientAdapter = _SspTestAdapter((_) {
        fail('The fixture has no CAS session to refresh');
      });
      opened.dataCenterDio.httpClientAdapter = _SspTestAdapter((request) {
        final body = jsonDecode(DzjCrypto.decrypt(request.data as String, salt));
        final primary = body['componentId'] == 'u:fcd2d17a9131';
        final index = body['index'] as int;
        Object? data;
        if (request.uri.path.endsWith('/get')) {
          final count = primary
              ? [100, 6, 20, 2, 0][index]
              : [2, 200, 30, 8, 50, 1][index];
          if (primary || !failRelatedCounts) data = {'sj': count};
        } else if (body['pageSize'] == 1) {
          expect(body['filterConfig'], isNotEmpty);
          data = {'total': 40};
        } else if (primary && index == 1 || !primary && index == 3) {
          if (!failClassRoster) {
            data = {
              'total': primary ? 2 : 3,
              'pageInfo': [
                {'ykth': '2202500002', 'username': '同学甲'},
                if (!primary) {'kh': '2202500003', 'username': '同学乙'},
              ],
            };
          }
        } else {
          data = {'total': 0, 'pageInfo': []};
        }
        return jsonEncode({'success': true, 'data': data});
      }, contentType: 'application/json');
      return opened;
    }

    Future<Map<String, dynamic>> read() async {
      final response = await run(['data-center', 'relations'], kernelOpener: openWithRelations);
      expect(response.code, 0, reason: response.out);
      expect(response.out, isNot(contains('同学甲')));
      return (jsonDecode(response.out) as Map)['data'] as Map<String, dynamic>;
    }

    final data = await read();
    expect(data['gradeCount'], 100);
    expect(data['unavailableSources'], isEmpty);
    final rows = {for (final row in data['items']) row['relation']: row};
    expect(rows['class'], {
      'relation': 'class', 'label': '同班同学', 'dimension': 'class',
      'count': 2, 'countSource': 'merged-roster', 'rosterTruncated': true,
      'gradeRatio': .02,
    });
    expect(rows['dorm']['count'], 0);
    expect(rows['dorm']['gradeRatio'], isNull);
    expect(rows['gradeCollege']['gradeRatio'], .4);
    expect(rows['college']['count'], 0);
    expect(data['items'].first['relation'], 'relatedCollege');

    failClassRoster = true;
    failRelatedCounts = true;
    final degraded = await read();
    expect(degraded['unavailableSources'], ['relatedPeople']);
    final classRow = (degraded['items'] as List).singleWhere((row) => row['relation'] == 'class');
    expect(classRow['count'], 6);
    expect(classRow['countSource'], 'aggregate-fallback');
    expect(classRow['rosterTruncated'], isNull);
    expect(classRow['gradeRatio'], .06);
  });

  test('GUI ranking refresh is readable offline by account and type', () async {
    const account = '2202500001';
    const other = '2202500002';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount(cardNumber: other);
    await seedAccount(cardNumber: account);
    final kernel = AppKernel.instance;
    await (await kernel.imsSessionStore()).write(account, '<REDACTED>');
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    var invalidRanking = false;
    final refresh = _SspTestAdapter((request) {
      expect(request.uri.path, '/student/xscj.jqchjpm_data10421.jsp');
      expect(request.data, startsWith('jqlx=1&'));
      if (invalidRanking) return '<html>暂时没有排名表</html>';
      return '<table><tbody><tr><td>示例</td><td>同学甲</td><td>86</td>'
          '<td>5</td><td>6</td><td>10</td></tr></tbody></table>';
    });
    (await kernel.imsDio(account: account)).httpClientAdapter = refresh;
    kernel.dataCenterDio.httpClientAdapter = _SspTestAdapter((request) {
      final body = jsonDecode(DzjCrypto.decrypt(request.data as String, salt));
      if (request.uri.path.endsWith('/search')) {
        return jsonEncode({'success': true, 'data': {'total': 400}});
      }
      expect(request.uri.path, '/api/app/component/data/get');
      final counts = {1: 40, 2: 80};
      return jsonEncode({'success': true, 'data': {'sj': counts[body['index']] ?? 1}});
    }, contentType: 'application/json');
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = account;
    expect((await gui.read(weightedGradeRankingProvider(1).future))?.grade, '86');
    expect((await gui.read(dzjPeerCountsProvider.future))['class'], 40);
    expect(await gui.read(dzjGradeCollegeCountProvider.future), 400);
    invalidRanking = true;
    final failed = await (await kernel.weightedGradeRepository(account: account))
        .getWeightedGrade(typeId: 1);
    expect(failed.isLeft(), isTrue);

    final noHttp = _SspTestAdapter((_) => throw StateError('unexpected HTTP'));
    Future<AppKernel> openOffline({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      (await opened.imsDio(account: '2202500001')).httpClientAdapter = noHttp;
      (await opened.imsDio(account: other)).httpClientAdapter = noHttp;
      opened.dataCenterDio.httpClientAdapter = noHttp;
      return opened;
    }

    final overview = await run(['overview', '--cached'], kernelOpener: openOffline);
    expect(overview.code, 0, reason: overview.out + overview.err);
    final card = jsonDecode(overview.out)['data']['cards']['weighted'];
    expect(card['status'], 'ok');
    expect(card['data'], {
      'type': 1, 'grade': '86', 'classRank': 5, 'majorRank': 6, 'gradeRank': 10,
    });
    expect(card['meta']['source'], 'cache');
    expect(card['meta']['fetchedAt'], isA<String>());

    final weighted = await run(['weighted', '--cached'], kernelOpener: openOffline);
    expect(weighted.code, 0, reason: weighted.out + weighted.err);
    final data = jsonDecode(weighted.out)['data'];
    expect(data['grade'], '86');
    expect(data['rankings'], {
      'class': {'total': 40, 'percent': 12.5, 'totalSource': 'data-center'},
      'major': {'total': 80, 'percent': 7.5, 'totalSource': 'data-center'},
      'grade': {'total': 400, 'percent': 2.5, 'totalSource': 'data-center'},
    });
    for (final args in [['--type', '6'], ['--account', other]]) {
      final missing = await run(['weighted', '--cached', ...args], kernelOpener: openOffline);
      expect(missing.code, CliErrorCode.cacheMiss.exitCode, reason: missing.out);
    }
    expect(noHttp.requests, 0);
  });

  test('weighted uses GUI cohort counts, labels fallbacks and keeps other modes scoped', () async {
    const account = '2202500001';
    final salt = base64.encode(utf8.encode('demo-salt'));
    await seedAccount();
    final kernel = AppKernel.instance;
    addTearDown(kernel.close);
    await (await kernel.imsSessionStore()).write(account, '<REDACTED>');
    await DzjAuthLocalDataSource(await kernel.box(dzjAuthBoxName)).saveSession(
      account, DzjSession(session: '<REDACTED>', fixedSalt: salt),
    );
    final ims = _SspTestAdapter((request) {
      expect(request.uri.path, '/student/xscj.jqchjpm_data10421.jsp');
      return '<table><tbody><tr><td>示例</td><td>同学甲</td><td>86</td>'
          '<td>5</td><td>6</td><td>10</td></tr></tbody></table>';
    });
    final slots = <int>[];
    var useFallbacks = false;
    final dzj = _SspTestAdapter((request) {
      final body = jsonDecode(DzjCrypto.decrypt(request.data as String, salt));
      if (request.uri.path.endsWith('/search')) {
        expect(body['pageSize'], 1);
        expect(body['filterConfig'], isNotEmpty);
        slots.add(0);
        return jsonEncode({'success': true, 'data': {'total': useFallbacks ? 0 : 400}});
      }
      expect(request.uri.path, '/api/app/component/data/get');
      final slot = body['index'] as int;
      slots.add(slot);
      return jsonEncode({'success': true, 'data': {
        if (slot == 1 && !useFallbacks) 'sj': 40,
        if (slot == 2) 'sj': 80,
      }});
    }, contentType: 'application/json');
    Future<AppKernel> openWithRankingAdapters({String? dataDir, String? account}) async {
      final opened = await opener()(dataDir: dataDir, account: account);
      (await opened.imsDio(account: '2202500001')).httpClientAdapter = ims;
      opened.dataCenterDio.httpClientAdapter = dzj;
      return opened;
    }

    final response = await run(['weighted'], kernelOpener: openWithRankingAdapters);
    expect(response.code, 0, reason: response.out);
    final data = jsonDecode(response.out)['data'];
    expect(data['classRank'], 5);
    expect(data['rankings'], {
      'class': {'total': 40, 'percent': 12.5, 'totalSource': 'data-center'},
      'major': {'total': 80, 'percent': 7.5, 'totalSource': 'data-center'},
      'grade': {'total': 400, 'percent': 2.5, 'totalSource': 'data-center'},
    });
    expect(slots, unorderedEquals([0, 1, 2]));

    final cached = await run(['weighted', '--cached'], kernelOpener: openWithRankingAdapters);
    expect(cached.code, 0, reason: cached.out);
    expect(jsonDecode(cached.out)['data']['rankings'], data['rankings']);
    expect(slots, unorderedEquals([0, 1, 2]));

    useFallbacks = true;
    final partial = await run(['weighted'], kernelOpener: openWithRankingAdapters);
    expect(partial.code, 0, reason: partial.out);
    final rankings = jsonDecode(partial.out)['data']['rankings'];
    expect(rankings['class'], {'total': 46, 'percent': 10.9, 'totalSource': 'fallback'});
    expect(rankings['major']['totalSource'], 'data-center');
    expect(rankings['grade'], {'total': 7902, 'percent': 0.1, 'totalSource': 'fallback'});

    final lastSuccessful = await run(['weighted', '--cached'], kernelOpener: openWithRankingAdapters);
    expect(lastSuccessful.code, 0, reason: lastSuccessful.out);
    expect(jsonDecode(lastSuccessful.out)['data']['rankings'], data['rankings']);

    final otherType = await run(['weighted', '--type', '6'], kernelOpener: openWithRankingAdapters);
    expect(otherType.code, 0, reason: otherType.out);
    expect(jsonDecode(otherType.out)['data']['rankings'], isNull);
    final cachedOtherType = await run(['weighted', '--type', '6', '--cached'], kernelOpener: openWithRankingAdapters);
    expect(cachedOtherType.code, 0, reason: cachedOtherType.out);
    expect(jsonDecode(cachedOtherType.out)['data']['rankings'], isNull);
    final offline = await run(['weighted', '--type', '2', '--cached'], kernelOpener: openWithRankingAdapters);
    expect(offline.code, CliErrorCode.cacheMiss.exitCode);
    expect(ims.requests, 3);
    expect(slots, unorderedEquals([0, 1, 2, 0, 1, 2]));
  });

  test('grades online uses the shared GUI query and saves its exact cache', () async {
    const account = '2202500001';
    await seedAccount();
    final kernel = AppKernel.instance;
    addTearDown(kernel.close);
    await (await kernel.imsSessionStore()).write(account, '<REDACTED>');
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><rxnj>2025</rxnj></data>',
    ));
    final remote = _SspTestAdapter((request) {
      expect(request.uri.path, '/student/xscj.stuckcj_data10421.jsp');
      expect(request.method, 'POST');
      final body = Uri.splitQueryString(request.data as String, encoding: latin1);
      expect(body, containsPair('sjxz', 'sjxz3'));
      expect(body, containsPair('xn', '2025'));
      expect(body, containsPair('xn1', '2026'));
      expect(body, containsPair('xq', '2'));
      expect(body, containsPair('ysyx', 'yscj'));
      expect(body, containsPair('zx', '0'));
      expect(body, containsPair('fx', '1'));
      expect(body, containsPair('wzC', 'on'));
      expect(body, containsPair('xwtg', '1'));
      return '<table style="border:none"><tr><td>学年学期：2025-2026学年第一学期</td></tr></table>'
          '<table><tbody><tr><td>1</td><td>[DEMO1] 示例课程</td><td>2</td>'
          '<td>选修课</td><td>初修</td><td>考试</td><td>51</td>'
          '<td>0</td><td>0</td><td>0</td><td>示例备注</td></tr></tbody></table>';
    });
    (await kernel.imsDio(account: account)).httpClientAdapter = remote;

    final response = await run([
      'grades', '--term', 'semester', '--academic-year', '2025',
      '--semester', 'stage2', '--programs', 'minor,micro', '--raw', '--only-failed',
    ]);
    expect(response.code, 0, reason: response.out);
    final course = jsonDecode(response.out)['data']['courses'].single;
    expect(course['courseName'], '示例课程');
    expect(course['category'], '选修课');
    expect(course['nature'], '初修');
    expect(course['examType'], '考试');
    expect(course['creditGradePoint'], '0');
    expect(course['notes'], '示例备注');
    expect(course['semester'], '251');
    const selection = GradesState(
      timeLimit: TimeLimit.semester, academicYear: 2025, semesterXq: '2',
      showRawGrade: true, selectMajor: false, onlyNotPassed: true,
    );
    final repo = await kernel.gradesRepository(account: account);
    expect(repo.getCachedGrades(selection.params)?.grades.single.courseName, '示例课程');
    expect(remote.requests, 1);
  });

  test('GUI 取过的毕业学分要求表可由同账号 CLI 离线读取', () async {
    const first = '2202500001';
    const second = '2202500002';
    const college = '示例学院';
    const major = '示例专业';
    await seedAccount(cardNumber: first);
    await seedAccount(cardNumber: second);
    final kernel = AppKernel.current!;
    await (await kernel.imsSessionStore()).write(first, '<REDACTED>');
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: first),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><yhxh>$first</yhxh><rxnj>2025</rxnj>'
      '<yxb>$college</yxb><zymc>$major</zymc></data>',
    ));
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(College('demo', college, 'C-01'));
    await MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    ).saveMajor(Major(id: 'demo', name: major, code: 'M-01', year: 2025,
        collegeName: college));
    await CurriculumLocalDataSource(
      await kernel.typedBox<Curriculum>(curriculumBoxName),
    ).saveCurriculum(
      year: 2025, collegeName: college, majorName: major,
      curriculum: const Curriculum(
        year: 2025, collegeName: college, majorName: major,
        courses: [Course(
          code: 'DEMO-CORE', name: '示例必修课', credit: 3,
          creditHour: CreditHour(total: 48, lecture: 48, weekly: 3),
          mainCategory: '学科基础课', subCategory: '学科基础课',
          tertiaryCategory: '', requirement: CourseRequirement.compulsory,
          nature: CourseNature.theory, importance: CourseImportance.core,
          assessmentMethod: AssessmentMethod.exam, identification: '',
        )],
      ),
    );
    await PracticeCurriculumLocalDataSource(
      await kernel.box(practiceCurriculumBoxName),
    ).save(
      year: 2025, collegeName: college, majorName: major,
      curriculum: const PracticeCurriculum(
        year: 2025, collegeName: college, majorName: major,
        stages: [PracticeStage(index: 1, code: 'DEMO-STAGE', name: '示例实训',
            credit: 1, category: '实训')],
      ),
    );
    await GradesLocalDataSource(
      await kernel.accountBox(gradesCacheBoxName, account: first),
    ).saveGrades(
      const GradesQueryParams(enrollYear: '2025'),
      GradesResult(grades: [Grade.fromMap({
        'courseCode': 'DEMO-ART',
        'courseName': '示例美育选修课',
        'score': '55',
        'credit': '1.5',
        'earnedCredit': '0',
        'semester': '251',
      }), Grade.fromMap({
        'courseCode': 'DEMO-CORE', 'courseName': '示例必修课', 'score': '85',
        'credit': '3', 'earnedCredit': '3', 'semester': '251',
      })]),
    );
    final catalog = File('${tmp.path}/general_education/ge_catalog.json');
    await catalog.create(recursive: true);
    await catalog.writeAsString(jsonEncode({
      'sheets': [{
        'title': '示例通识课程库',
        'allCohorts': true,
        'courses': [{
          'code': 'DEMO-ART', 'name': '示例美育选修课', 'module': '美育', 'credit': 1.5,
        }],
      }],
    }));
    final remote = _SspTestAdapter((request) {
      expect(request.uri.path, '/taglib/DataTable.jsp');
      expect(request.uri.queryParameters['tableId'], '6033');
      return '<table><tbody id="sdTable_tbody">'
          '<tr><td>1</td><td>2024公共外语选修课</td><td>2</td></tr>'
          '<tr><td>2</td><td>2024美育选修2学分</td><td>2</td></tr>'
          '<tr><td>3</td><td>合计</td><td>4</td></tr>'
          '</tbody></table>';
    });
    (await kernel.imsDio(account: first)).httpClientAdapter = remote;
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    gui.read(currentAccountProvider.notifier).state = first;
    final rows = await gui.read(graduationRequirementsProvider.future);
    expect(rows.first.credit, 2);

    await kernel.close();
    final reopened = await AppKernel.open(dataDir: tmp.path);
    reopened.assetsDir = tmp.path;
    final denyNetwork = _SspTestAdapter((request) {
      fail('unexpected offline request: ${request.uri.path}');
    });
    for (final account in [first, second]) {
      reopened.imsSessionForAccount(account).dio.httpClientAdapter = denyNetwork;
    }

    final own = await run(['graduation', '--cached', '--account', first]);
    expect(own.code, 0, reason: own.out);
    final data = jsonDecode(own.out)['data'];
    expect(data['missing'], isNot(contains('requirements')));
    expect(data['electives'].first['title'], '2024公共外语选修课');
    expect(data['electives'].first['required'], 2);
    expect(data['electiveRequired'], 4);
    expect(data['compulsory'], allOf(
      containsPair('doneCount', 1), containsPair('totalCount', 1),
      containsPair('remaining', 0), containsPair('satisfied', true),
      containsPair('ratio', 1), containsPair('inProgressRatio', 0),
    ));
    expect(data['compulsory']['courses'].single['done'], isTrue);
    expect(data['practice'], allOf(
      containsPair('label', '2025 · $college · $major'),
      containsPair('doneCount', 0), containsPair('totalCount', 1),
      containsPair('remaining', 1), containsPair('satisfied', false),
      containsPair('ratio', 0), containsPair('inProgressRatio', 0),
    ));
    expect(data['practice']['stages'].single['done'], isFalse);
    expect(data['electiveSummary'], {
      'totalCount': 2, 'doneCount': 0, 'satisfied': false,
      'ratio': 0, 'inProgressRatio': 0, 'inProgress': 0,
    });
    expect(data['electives'].last, allOf(
      containsPair('counted', 0), containsPair('overflow', 0),
      containsPair('satisfied', false), containsPair('ratio', 0),
      containsPair('inProgressRatio', 0),
    ));
    expect(data['hasFailed'], isTrue);
    expect(data['failedCredits'], 1.5);
    expect(data['failedCourses'].single, {
      'code': 'DEMO-ART', 'name': '示例美育选修课', 'credit': 1.5,
      'earned': 0, 'semester': '251', 'score': 55,
    });
    expect(data['remaining'], 5);

    final other = await run(['graduation', '--cached', '--account', second]);
    expect(other.code, 0, reason: other.out);
    final otherData = jsonDecode(other.out)['data'];
    expect(otherData['missing'], contains('requirements'));
    expect(otherData['electives'], isEmpty);
    expect(otherData['failedCourses'], isEmpty);

    final cache = await reopened.box(
      accountScopedBoxName(graduationRequirementsBoxName, first),
    );
    final key = cache.keys.single;
    final snapshot = jsonDecode(cache.get(key)!) as List;
    expect(snapshot.last, containsPair('isTotal', true));
    await cache.put(key, jsonEncode([snapshot.first, {'item': '合计'}]));

    final corrupt = await run(['graduation', '--cached', '--account', first]);
    expect(corrupt.code, 0, reason: corrupt.out);
    final corruptData = jsonDecode(corrupt.out)['data'];
    expect(corruptData['missing'], contains('requirements'));
    expect(corruptData['electives'], isEmpty);
    expect(corruptData['remaining'], isNull);
    expect(denyNetwork.requests, 0);
  });

  test('curriculum selector reads another cohort and major entirely offline', () async {
    await seedAccount();
    final kernel = AppKernel.instance;
    const collegeName = '示例学院';
    const majorName = '示例专业';
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(College('demo', collegeName, 'C-01'));
    await MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    ).saveMajor(Major(
      id: 'demo', name: majorName, code: 'M-01', year: 2024,
      collegeName: collegeName,
    ));
    await CurriculumLocalDataSource(
      await kernel.typedBox<Curriculum>(curriculumBoxName),
    ).saveCurriculum(
      year: 2024, collegeName: collegeName, majorName: majorName,
      curriculum: const Curriculum(
        year: 2024, collegeName: collegeName, majorName: majorName,
        courses: [Course(
          code: 'DEMO-PLAN', name: '示例课程', credit: 2,
          creditHour: CreditHour(total: 32, lecture: 16, lab: 16, weekly: 2),
          mainCategory: '示例大类', subCategory: '示例分类',
          tertiaryCategory: '示例三级分类', requirement: CourseRequirement.compulsory,
          nature: CourseNature.theory, importance: CourseImportance.core,
          assessmentMethod: AssessmentMethod.exam, identification: '示例标识',
        )],
      ),
    );
    await PracticeCurriculumLocalDataSource(
      await kernel.box(practiceCurriculumBoxName),
    ).save(
      year: 2024, collegeName: collegeName, majorName: majorName,
      curriculum: const PracticeCurriculum(
        year: 2024, collegeName: collegeName, majorName: majorName,
        stages: [
          PracticeStage(index: 1, code: 'DEMO-STAGE', name: '示例实训', credit: 1,
              category: '实训'),
          PracticeStage(index: 2, code: 'DEMO-PLAN', name: '示例课程', credit: 2,
              category: '实训'),
        ],
      ),
    );

    const scope = ['--year', '2024', '--college-code', 'C-01'];
    const selection = [...scope, '--major-code', 'M-01'];
    await HttpOverrides.runZoned(() async {
      Future<Map> envelope(List<String> args, int code) async {
        final r = await run([...args, '--cached', '--json']);
        expect(r.code, code, reason: r.out);
        expect(r.err, isEmpty);
        return jsonDecode(r.out) as Map;
      }

      final colleges = (await envelope(['curriculum', 'colleges'], 0))['data'];
      expect(colleges['years'], contains(2024));
      expect(colleges['colleges'], [{'code': 'C-01', 'name': collegeName}]);
      final majors = (await envelope(['curriculum', 'majors', ...scope], 0))['data'];
      expect(majors['year'], 2024);
      expect(majors['majors'], [{'code': 'M-01', 'name': majorName}]);
      final theory = (await envelope(['curriculum', ...selection, '--with-terms'], 0))['data'];
      expect(theory['plan']['majorCode'], 'M-01');
      expect(theory['termsError'], 'cache_miss');
      final course = (theory['courses'] as List).single;
      expect(course['identification'], '示例标识');
      expect(course['importance'], 'core');
      expect(course['creditHours'], {
        'total': 32, 'lecture': 16, 'lab': 16, 'practice': 0, 'other': 0, 'weekly': 2,
      });
      final practice = (await envelope(['practice-curriculum', ...selection], 0))['data'];
      expect(practice['stages'].first['code'], 'DEMO-STAGE');
      expect(practice['categoryCredits'], [{'category': '实训', 'credits': 3}]);
      final combined = (await envelope([
        'curriculum', ...selection, '--with-practice', '--filter', 'core',
      ], 0))['data'];
      expect(combined['theoryPracticeOverlap'], 1);
      expect(combined['practice']['stageCount'], 2);
      expect(combined['practice']['browse']['matchedCount'], 0);
      for (final cmd in ['curriculum', 'practice-curriculum']) {
        final incomplete = await envelope([cmd, '--year', '2024'], 2);
        expect(incomplete['error']['code'], 'usage');
      }
      final wrongYear = await envelope([
        'curriculum', 'majors', '--year', '2023', '--college-code', 'C-01',
      ], 5);
      expect(wrongYear['error']['code'], 'cache_miss');
      final wrongMajor = await envelope([
        'curriculum', ...scope, '--major-code', 'M-02',
      ], 5);
      expect(wrongMajor['error']['code'], 'cache_miss');

      final reopened = await opener()();
      final practiceBox = await reopened.box(practiceCurriculumBoxName);
      await practiceBox.delete(PracticeCurriculumLocalDataSource(practiceBox)
          .keyString(2024, collegeName, majorName));
      final theoryOnly = (await envelope([
        'curriculum', ...selection, '--with-practice',
      ], 0))['data'];
      expect(theoryOnly['courseCount'], 1);
      expect(theoryOnly['practice'], isNull);
      expect(theoryOnly['theoryPracticeOverlap'], isNull);
      expect(theoryOnly['practiceError'], 'cache_miss');
      final practiceOnly = await envelope(['practice-curriculum', ...selection], 5);
      expect(practiceOnly['error']['code'], 'cache_miss');
    }, createHttpClient: (_) => throw StateError('cached plan attempted network'));
  });

  test('登录后但没有学籍缓存：curriculum → unavailable（退出码 6）', () async {
    await seedAccount();
    final r = await run(['curriculum']);
    expect(r.code, CliErrorCode.unavailable.exitCode);
    expect(r.out, contains('学籍'));
  });

  test('离线缺少培养方案依赖时返回 cache_miss，即使指定 --refresh', () async {
    await seedAccount();
    final r = await run([
      'curriculum',
      '--cached',
      '--refresh',
      '--with-terms',
    ]);
    expect(r.code, CliErrorCode.cacheMiss.exitCode);
    expect(jsonDecode(r.out)['error']['code'], 'cache_miss');
  });

  test('capabilities 不打开内核，并区分业务覆盖、界面和 JSONL', () async {
    final out = StringBuffer();
    final code = await runCli(
      ['capabilities', '--json'],
      out: out,
      err: StringBuffer(),
      openKernel: ({dataDir, account}) async => fail('discovery opened data'),
    );
    expect(code, 0);
    final data = jsonDecode(out.toString())['data'] as Map;
    expect(data['schemaVersion'], 1);
    final commands = {
      for (final item in data['commands'] as List) item['name']: item,
    };
    expect(commands['graduation']['protocol'], 'envelope');
    expect(commands['live-class']['supportsCached'], isTrue);
    expect(commands['transcript']['needsLogin'], isFalse);
    expect(commands['auth-qr']['needsLogin'], isFalse);
    expect(commands['auth-qr']['supportsCached'], isFalse);
    expect(commands['teaching-plan']['usage'], contains('--theory-only'));
    expect(commands['curriculum']['usage'], allOf(
      contains('curriculum colleges'), contains('curriculum majors'),
      contains('--with-practice'),
    ));
    expect(commands['practice-curriculum']['supportsCached'], isTrue);
    expect(commands['materials']['usage'], contains('materials activities'));
    expect(commands['zongce']['usage'], allOf(
      contains('zongce tice save'), contains('--refresh-curriculum'),
    ));
    expect(commands['ehall-browser']['protocol'], 'jsonl');
    expect(commands['competition-award']['supportsCached'], isTrue);
    expect(commands['recommendation']['supportsCached'], isTrue);
    expect(commands['mail']['supportsCached'], isFalse);
    expect(commands['cxstar']['supportsCached'], isFalse);
    final features = {
      for (final item in data['features'] as List) item['id']: item,
    };
    expect(
      features.length,
      cliFeatureCoverage.length,
      reason: '能力发现不得静默隐藏引用未注册命令的功能域',
    );
    expect(features['graduation']['status'], 'supported');
    expect(features['fill-form']['status'], 'supported');
    expect(features['score-estimate']['status'], 'supported');
    expect(commands['fill-form']['usage'], contains('--refresh-volunteer'));
    expect(features['volunteer']['status'], 'supported');
    expect(features['competition-award']['status'], 'supported');
    expect(features['recommendation']['status'], 'supported');
    expect(features['materials']['status'], 'supported');
    expect(features['zongce']['status'], 'supported');
    expect(features['zongce']['commands'], contains('materials'));
    expect(features['mail']['status'], 'supported');
    expect(features['data-center']['status'], 'supported');
    expect(commands['data-center']['usage'], contains('relations'));
    expect(features['read-credit']['commands'], contains('cxstar'));
    expect(features['leave']['status'], 'supported');
    expect(features['schedule']['status'], 'supported');
    expect(features['grades']['status'], 'supported');
    expect(commands['avatar']['usage'], contains('avatar export'));
    expect(features['grades']['commands'], contains('transcript'));
    expect(features['public-query']['note'], contains('唯一匹配校区与教室'));
    expect(features['public-query']['status'], 'supported');
    expect(features['free-classroom']['status'], 'supported');
    expect(features['ai']['note'], contains('教室课表名称解析'));
    expect(
      features['settings']['note'],
      allOf(contains('校历'), contains('通知预警'), contains('学习通推送')),
    );
    expect(
      features['curriculum']['commands'],
      containsAll(['teaching-plan', 'practice-curriculum']),
    );
    expect(features['curriculum']['status'], 'supported');
    expect(features['window-chrome']['status'], 'gui-only');
    expect(features['student']['commands'], contains('avatar'));
    for (final feature in features.values) {
      expect(commands.keys, containsAll(feature['commands'] as List));
    }
  });

  test('avatar CLI shares the account application and never projects private paths', () async {
    await seedAccount();
    final imagePath = p.join(tmp.path, 'source.png');
    await File(imagePath).writeAsBytes(img.encodePng(img.Image(width: 2, height: 2)));

    final set = await run(['avatar', 'set', '--file', imagePath]);
    expect(set.code, 0, reason: set.out);
    expect(jsonDecode(set.out)['data'], containsPair('hasImage', true));
    expect(jsonDecode(set.out)['data'].keys, isNot(contains('path')));
    expect(set.out, isNot(contains(imagePath)));

    final show = await run(['avatar', 'show', '--cached']);
    expect(show.code, 0, reason: show.out);
    expect(jsonDecode(show.out)['data'], containsPair('hasImage', true));
    expect(jsonDecode(show.out)['data'].keys, isNot(contains('path')));

    final exportPath = p.join(tmp.path, 'export.png');
    final exported = await run(['avatar', 'export', '--output', exportPath]);
    expect(exported.code, 0, reason: exported.out);
    expect(File(exportPath).existsSync(), isTrue);
    expect(exported.out, isNot(contains(exportPath)));

    final overwrite = await run(['avatar', 'export', '--output', exportPath]);
    expect(overwrite.code, isNot(0));
    expect(overwrite.out, isNot(contains(exportPath)));

    final offlineWrite = await run(['avatar', 'clear', '--force', '--cached']);
    expect(offlineWrite.code, CliErrorCode.usage.exitCode);
    final cleared = await run(['avatar', 'clear', '--force']);
    expect(cleared.code, 0, reason: cleared.out);
    expect(jsonDecode(cleared.out)['data'], containsPair('hasImage', false));
  });

  test(
    'transcript send validates the destination before making network calls',
    () async {
      var httpClients = 0;
      final result = await HttpOverrides.runZoned(
        () => run([
          'transcript',
          'send',
          '--type',
          '1',
          '--email',
          'not-an-email',
        ]),
        createHttpClient: (_) {
          httpClients++;
          fail('invalid transcript email attempted network');
        },
      );
      expect(result.code, CliErrorCode.usage.exitCode);
      expect(jsonDecode(result.out)['error']['code'], 'usage');
      expect(httpClients, 0);
    },
  );

  test(
    'transcript send validates the selected type and sends through the kernel',
    () async {
      final adapter = _TranscriptAdapter();
      Future<AppKernel> openTranscriptKernel({
        String? dataDir,
        String? account,
      }) async {
        final kernel = await AppKernel.open(
          dataDir: dataDir ?? tmp.path,
          account: account,
        );
        final guidBox = await openPlatformGuidBox();
        await writePlatformGuid(guidBox, 'synthetic-guid');
        kernel.transcriptDio.httpClientAdapter = adapter;
        return kernel;
      }

      final types = await run(['transcript', 'types'], kernelOpener: openTranscriptKernel);
      expect(types.code, 0, reason: types.out);
      expect(jsonDecode(types.out)['data']['verifyUrl'], kTranscriptVerifyUrl);
      adapter.requests.clear();

      final invalidType = await run([
        'transcript',
        'send',
        '--type',
        '2',
        '--email',
        'student@example.com',
      ], kernelOpener: openTranscriptKernel);
      expect(invalidType.code, CliErrorCode.network.exitCode);
      expect(jsonDecode(invalidType.out)['error']['message'], contains('不可申请'));
      expect(adapter.requests, hasLength(2));
      expect(adapter.sentForm, isNull);

      await AppKernel.current?.close();
      adapter.requests.clear();
      final sent = await run([
        'transcript',
        'send',
        '--type',
        '11',
        '--email',
        ' student@example.com ',
      ], kernelOpener: openTranscriptKernel);
      expect(sent.code, 0);
      expect(adapter.requests.map((request) => request.uri.path), [
        '/platForm/api/littleProgram/application/checkAppAuth',
        '/layuiApp/score/verifySecondMajor',
        '/layuiApp/score/bkscj',
      ]);
      expect(adapter.sentForm, {
        'userId': 'synthetic-enc',
        'email': 'student@example.com',
        'courseId': '11',
      });
      final envelope = jsonDecode(sent.out) as Map<String, dynamic>;
      expect(envelope['ok'], isTrue);
      expect(envelope['data']['sent'], isTrue);
      expect(envelope['data']['courseId'], '11');
    },
  );

  test(
    'teaching-plan rejects mutually exclusive filters before account lookup',
    () async {
      final r = await run([
        'teaching-plan',
        '--theory-only',
        '--practice-only',
      ]);
      expect(r.code, CliErrorCode.usage.exitCode);
      expect(jsonDecode(r.out)['error']['code'], 'usage');
    },
  );

  test(
    'teaching-plan JSON projection preserves filters and merged-cell coordinates',
    () {
      final query = TeachingPlanQuery(theory: true, practice: false);
      final report = TeachingPlanReport(
        rows: 2,
        columns: 3,
        cells: const [
          TeachingPlanCell(
            row: 0,
            column: 1,
            rowSpan: 2,
            columnSpan: 2,
            text: '示例课程',
            isHeader: false,
          ),
        ],
      );

      final data = teachingPlanReportJson(report, query);
      expect(data['filters'], {'theory': true, 'practice': false});
      expect(data['rows'], 2);
      expect(data['columns'], 3);
      expect(data['cells'], [
        {
          'row': 0,
          'column': 1,
          'rowSpan': 2,
          'columnSpan': 2,
          'text': '示例课程',
          'isHeader': false,
        },
      ]);
    },
  );

  test(
    'practice-curriculum projection exports the GUI stage fields and total',
    () {
      final data = practiceCurriculumJson(
        PracticeCurriculum(
          year: 2025,
          collegeName: '示例学院',
          majorName: '示例专业',
          lastUpdated: DateTime.utc(2026, 1, 2),
          stages: const [
            PracticeStage(
              index: 1,
              code: 'P001',
              name: '毕业实习',
              credit: 2.5,
              semester: '2025-2026学年第二学期',
              category: '实习实训',
              assessment: '考查',
              weeks: 4,
              identification: '',
              detailId: 'internal-detail-id',
            ),
          ],
        ),
      );

      expect(data['stageCount'], 1);
      expect(data['totalCredits'], 2.5);
      expect(data['stages'], [
        {
          'index': 1,
          'code': 'P001',
          'name': '毕业实习',
          'credit': 2.5,
          'semester': '2025-2026学年第二学期',
          'category': '实习实训',
          'assessment': '考查',
          'weeks': 4.0,
          'identification': '',
        },
      ]);
    },
  );

  test(
    'curriculum CLI browse projection reuses GUI search, filters and grouping',
    () {
      final course = Course(
        code: 'C001',
        name: '英语专题',
        credit: 2,
        creditHour: const CreditHour(
          total: 32,
          lecture: 32,
          lab: 0,
          practice: 0,
          other: 0,
          weekly: 2,
        ),
        mainCategory: '专业教育课',
        subCategory: '专业限选课',
        tertiaryCategory: null,
        requirement: CourseRequirement.restricted,
        nature: CourseNature.theory,
        importance: CourseImportance.general,
        assessmentMethod: AssessmentMethod.exam,
        identification: '',
      );
      final browse = browseCurriculum(
        courses: [course],
        mode: CurriculumGroupMode.term,
        query: '  英语  ',
        filter: CurriculumQuickFilter.elective,
      );
      final json = curriculumBrowseJson(browse);

      expect(json['totalCount'], 1);
      expect(json['matchedCount'], 1);
      expect(json['matchedCredits'], 2);
      final sections = json['sections'] as List;
      expect(sections.single['title'], '开课学期未排定');
      final groups = sections.single['groups'] as List;
      expect(groups.single['items'].single['name'], '英语专题');
    },
  );

  test(
    'practice CLI browse projection matches GUI practice filter semantics',
    () {
      const stages = [
        PracticeStage(
          index: 1,
          code: 'P001',
          name: '毕业实习',
          credit: 2,
          category: '实习实训',
        ),
      ];
      final compulsory = practiceBrowseJson(
        browsePractice(
          stages: stages,
          filter: CurriculumQuickFilter.compulsory,
        ),
      );
      final elective = practiceBrowseJson(
        browsePractice(stages: stages, filter: CurriculumQuickFilter.elective),
      );

      expect(compulsory['matchedCount'], 1);
      expect(elective['matchedCount'], 0);
      expect(elective['totalCount'], 1);
    },
  );

  test('数据中心和请假严格离线时不打开内核', () async {
    for (final command in ['data-center', 'leave']) {
      final out = StringBuffer();
      final code = await runCli(
        [command, '--cached', '--json'],
        out: out,
        err: StringBuffer(),
        openKernel: ({dataDir, account}) => fail('$command opened the kernel'),
      );
      expect(code, CliErrorCode.cacheMiss.exitCode, reason: out.toString());
      expect(jsonDecode(out.toString())['error']['code'], 'cache_miss');
    }
  });

  test('recommendation searches the GUI bonus catalog without an account', () async {
    Future<dynamic> catalog(List<String> args, {KernelOpener? kernelOpener}) async {
      final result = await HttpOverrides.runZoned(
        () => run(['recommendation', 'catalog', ...args, '--cached'],
          kernelOpener: kernelOpener),
        createHttpClient: (_) => fail('bonus catalog attempted network'),
      );
      expect(result.code, 0, reason: result.out);
      return jsonDecode(result.out)['data'];
    }

    final patents = await catalog([' 实用新型 ', '--category', 'patent']);
    expect(patents['ready'], isTrue);
    expect(patents['category'], 'patent');
    expect(patents['keyword'], '实用新型');
    expect(patents['ruleDocument']['id'], 'r08a');
    final options = patents['options'] as List;
    expect(options, hasLength(2));
    expect(options.first, containsPair('label', '实用新型专利第一发明人'));
    expect(options.first, containsPair('points', 0.2));
    expect(options.first, containsPair('draft', {'optionId': 'patent#5'}));

    final contests = await catalog(['主体赛道', '--category', 'contest']);
    final innovation = (contests['options'] as List).singleWhere(
      (option) => (option['label'] as String).contains('创新'),
    );
    final gold = (innovation['tiers'] as List).singleWhere(
      (tier) => tier['label'] == '金奖',
    );
    expect(gold['points'], 10);
    expect(innovation['draft'], {'optionId': innovation['id']});

    final noMatch = await catalog(['实用新型', '--category', 'contest']);
    expect(noMatch['ready'], isTrue);
    expect(noMatch['options'], isEmpty);
    final missing = await catalog([], kernelOpener: ({dataDir, account}) async {
      final kernel = await opener()(dataDir: dataDir, account: account);
      return kernel..assetsDir = tmp.path;
    });
    expect(missing['ready'], isFalse);
    expect(missing['missing'], ['bonus-catalog']);
    expect(missing['options'], isEmpty);

    final invalid = await run(['recommendation', 'catalog', '--category', 'other']);
    expect(invalid.code, CliErrorCode.usage.exitCode);

    await seedAccount();
    final values = File(tmp.uri.resolve('bonus-draft.json').toFilePath());
    await values.writeAsString(jsonEncode({
      ...innovation['draft'] as Map,
      'tierLabel': gold['label'],
    }));
    final saved = await run(['recommendation', 'record', 'add', '--values', values.path]);
    expect(saved.code, 0, reason: saved.out);
    final report = await run(['recommendation', '--cached']);
    expect(report.code, 0, reason: report.out);
    final item = (jsonDecode(report.out)['data']['items'] as List).single;
    expect(item['optionId'], innovation['id']);
    expect(item['tierLabel'], '金奖');
    expect(item['points'], 10);
  });

  test(
    'recommendation returns a partial offline report without rule and grade data',
    () async {
      await seedAccount();
      final out = _Buf();
      var networkAttempted = false;
      final code = await HttpOverrides.runZoned(
        () => runCli(
          ['recommendation', '--cached', '--json'],
          out: out,
          err: StringBuffer(),
          openKernel: ({dataDir, account}) async {
            final kernel = await opener()(dataDir: dataDir, account: account);
            kernel.assetsDir = tmp.path;
            return kernel;
          },
        ),
        createHttpClient: (_) {
          networkAttempted = true;
          fail('recommendation attempted network');
        },
      );
      expect(networkAttempted, isFalse);
      expect(code, 0, reason: out.toString());
      final data = jsonDecode(out.toString())['data'] as Map;
      expect(data['ready'], isFalse);
      expect(data['failedGrades']['status'], 'unavailable');
      expect(data['failedGrades']['records'], isNull);
      expect(
        data['missing'],
        unorderedEquals(['bonus-catalog', 'curriculum', 'grades']),
      );
      expect(data['items'], isEmpty);
      expect(data['weighted'], isNull);
      expect(data['bonusTotal'], isNull);
      expect(data['total'], isNull);
    },
  );

  test(
    'recommendation reads the selected GUI ledger and grades offline',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      const college = '示例学院';
      const major = '示例专业';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final kernel = AppKernel.instance;
      final gui = RecommendationStore(account: own);
      addTearDown(gui.dispose);
      await gui.add(
        const RecommendationBonusItem(
          id: 'manual-old',
          category: BonusCategory.contest,
          optionId: 'retired-option',
          optionLabel: '示例手填旧赛项',
        ),
      );
      await gui.excludeMaterial('ignored');
      final materials = await kernel.zcStore(own);
      await materials.saveMaterials(const [
        ZcMaterial(
          id: 'counted',
          typeId: ZcTypeId.contest,
          name: '示例竞赛甲',
          cat: 'c2',
          opt: 1,
          rank: 1,
          dateIso: '2026-05-01',
          files: ['synthetic-counted.pdf'],
        ),
        ZcMaterial(
          id: 'team',
          typeId: ZcTypeId.contest,
          name: '示例竞赛乙',
          cat: 'c2',
          opt: 1,
          dateIso: '2026-05-02',
          isTeam: true,
          teamSize: 3,
        ),
        ZcMaterial(
          id: 'ignored',
          typeId: ZcTypeId.contest,
          name: '示例竞赛丙',
          cat: 'c2',
          opt: 1,
          rank: 1,
          dateIso: '2026-05-03',
          files: ['synthetic-ignored.pdf'],
        ),
      ]);
      final student = StudentInfoLocalDataSource(
        await kernel.accountBox('studentInfo', account: own),
      );
      await student.saveStudentInfo(
        const StudentInfoXmlParser().parse(
          '<data><rxnj>2025</rxnj><yxb>$college</yxb><zymc>$major</zymc></data>',
        ),
      );
      await CollegeLocalDataSource(
        await kernel.typedBox<College>(collegeBoxName),
      ).saveCollege(College('DEMO', college, 'DEMO'));
      await MajorLocalDataSource(
        await kernel.typedBox<Major>(majorBoxName),
      ).saveMajor(
        Major(
          id: 'DEMO',
          name: major,
          code: 'DEMO',
          year: 2025,
          collegeName: college,
        ),
      );
      Course course(
        String code,
        String name,
        double credit,
        CourseImportance importance,
      ) => Course(
        code: code,
        name: name,
        credit: credit,
        creditHour: const CreditHour(total: 32, lecture: 32, weekly: 2),
        mainCategory: '',
        subCategory: '',
        tertiaryCategory: null,
        requirement: CourseRequirement.compulsory,
        nature: CourseNature.theory,
        importance: importance,
        assessmentMethod: AssessmentMethod.exam,
        identification: '',
      );
      final courses = [
        course('DEMO-CORE', '示例主干课', 3, CourseImportance.core),
        course('DEMO-OTHER', '示例非主干课', 2, CourseImportance.general),
      ];
      await CurriculumLocalDataSource(
        await kernel.typedBox<Curriculum>(curriculumBoxName),
      ).saveCurriculum(
        year: 2025,
        collegeName: college,
        majorName: major,
        curriculum: Curriculum(
          year: 2025,
          collegeName: college,
          majorName: major,
          courses: courses,
        ),
      );
      final grades = GradesLocalDataSource(
        await kernel.accountBox(gradesCacheBoxName, account: own),
      );
      await grades.saveGrades(
        const GradesQueryParams(
          enrollYear: '2025', timeLimit: TimeLimit.sinceEnrollment,
        ),
        GradesResult(
          grades: [
            for (final (i, score) in [(0, '90'), (1, '80')])
              Grade.fromMap({
                'courseCode': courses[i].code,
                'courseName': courses[i].name,
                'score': score,
                'credit': courses[i].credit.toString(),
                'semester': '251',
              }),
          ],
        ),
      );

      var httpClients = 0;
      await HttpOverrides.runZoned(
        () async {
          final result = await run(['recommendation', '--account', own]);
          expect(result.code, 0, reason: result.out);
          expect(result.err, isEmpty);
          final data = jsonDecode(result.out)['data'] as Map;
          expect(data['ready'], isTrue);
          expect(data['missing'], isEmpty);
          final weighted = data['weighted'] as Map;
          expect(weighted['score'], closeTo(87, 1e-8));
          expect(weighted['core'], {
            'average': 90,
            'credits': 3,
            'count': 1,
            'weight': 0.7,
          });
          expect(weighted['nonCore'], {
            'average': 80,
            'credits': 2,
            'count': 1,
            'weight': 0.3,
          });
          expect(data['bonusTotal'], 2);
          expect(data['total'], closeTo(89, 1e-8));

          final simulated = await run([
            'grades', '--cached', '--account', own, '--sort', 'score:desc',
            '--retake-json', '{"DEMO-OTHER":95}',
          ]);
          expect(simulated.code, 0, reason: simulated.out);
          final simulation = jsonDecode(simulated.out)['data'];
          expect(simulation['overview']['weightedAverage'], 92);
          expect(simulation['overview']['gpa'], closeTo(4.2, 1e-10));
          expect(simulation['recommendation']['score'], closeTo(87, 1e-8));
          expect(simulation['recommendation']['core'], weighted['core']);
          final rows = simulation['courses'] as List;
          expect(rows.map((row) => row['courseImportance']), ['general', 'core']);
          expect(rows.first['score'], '80');
          expect(rows.first['simulatedScore'], 95);
          expect(rows.first['contribution'], 6);

          final actual = await run(['grades', '--cached', '--account', own]);
          expect(actual.code, 0, reason: actual.out);
          final original = jsonDecode(actual.out)['data'];
          expect(original['overview']['weightedAverage'], 86);
          expect(original['recommendation']['score'], closeTo(87, 1e-8));
          expect(original['summary'], simulation['summary']);
          expect(original['courses'].last['simulatedScore'], isNull);

          final ruleId = data['ruleDocument']['id'] as String;
          final rule = await run(['rules', 'read', ruleId, '--cached']);
          expect(rule.code, 0, reason: rule.out);
          expect(jsonDecode(rule.out)['data']['markdown'], isNotEmpty);

          final items = (data['items'] as List).cast<Map>();
          final recorded = items.singleWhere(
            (item) => item['id'] == 'manual-old',
          );
          expect(recorded['source'], 'manual');
          final counted = items.singleWhere(
            (item) => item['materialId'] == 'counted',
          );
          expect(counted['source'], 'material');
          expect(counted['counted'], isTrue);
          expect(counted['points'], 2);
          expect(counted['attachmentCount'], 1);
          final team = items.singleWhere(
            (item) => item['materialId'] == 'team',
          );
          expect(team['effectiveTeamSize'], 3);
          expect(team['points'], 0);
          expect(team['counted'], isFalse);
          expect(team['reason'], contains('未填队内排名'));
          expect(data['warnings'], contains(contains('未填队内名次')));
          expect(data['excludedMaterialIds'], ['ignored']);
          final ignored = (data['unlinkedMaterials'] as List).single as Map;
          expect(ignored['id'], 'ignored');
          expect(ignored['excluded'], isTrue);
          expect(ignored['attachmentCount'], 1);
          expect(result.out, isNot(contains('synthetic-counted.pdf')));
          expect(result.out, isNot(contains('synthetic-ignored.pdf')));

          final empty = await run(['recommendation', '--cached']);
          expect(empty.code, 0, reason: empty.out);
          final second = jsonDecode(empty.out)['data'] as Map;
          expect(second['items'], isEmpty);
          expect(second['excludedMaterialIds'], isEmpty);
          expect(second['missing'], unorderedEquals(['curriculum', 'grades']));
          expect(second['weighted'], isNull);
          expect(second['bonusTotal'], 0);
          expect(second['total'], isNull);

          final rejected = await run([
            'recommendation',
            '--account',
            '2202500003',
          ]);
          expect(
            rejected.code,
            CliErrorCode.notLoggedIn.exitCode,
            reason: rejected.out,
          );
          expect(jsonDecode(rejected.out)['error']['code'], 'not_logged_in');
        },
        createHttpClient: (_) {
          httpClients++;
          fail('recommendation attempted network');
        },
      );
      expect(httpClients, 0);
    },
  );

  test(
    'award material commands update only the selected local report',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      const id = 'synthetic-award-material';
      const stale = 'synthetic-deleted-material';
      const commands = ['competition-award', 'recommendation'];
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);
      final kernel = AppKernel.instance;
      final materials = await kernel.zcStore(own);
      const material = ZcMaterial(
        id: id,
        typeId: ZcTypeId.contest,
        name: '示例竞赛',
        cat: 'c2',
        opt: 1,
        rank: 1,
        dateIso: '2026-05-01',
      );
      await materials.saveMaterials([material]);
      await kernel
          .competitionAwardData(own)
          .setMaterialExcluded(stale, excluded: true);
      await kernel
          .recommendationData(own)
          .setMaterialExcluded(stale, excluded: true);

      Future<Map<String, dynamic>> invoke(
        String command,
        List<String> args, {
        String account = own,
        CliErrorCode? error,
      }) async {
        final result = await HttpOverrides.runZoned(
          () => run([command, ...args, '--account', account]),
          createHttpClient: (_) => fail('material review attempted network'),
        );
        expect(result.code, error?.exitCode ?? 0, reason: result.out);
        final body = jsonDecode(result.out) as Map<String, dynamic>;
        if (error != null) {
          expect(body['error']['code'], error.wire);
          return {};
        }
        return body['data'] as Map<String, dynamic>;
      }

      for (final command in commands) {
        final reportKey = command == commands.first ? 'records' : 'items';
        final peer = commands.firstWhere((name) => name != command);
        expect((await invoke(command, ['--cached']))[reportKey], [
          containsPair('materialId', id),
        ]);
        await invoke(command, [
          'material',
          'exclude',
          id,
          '--cached',
        ], error: CliErrorCode.usage);
        await invoke(
          command,
          ['material', 'exclude', id],
          account: other,
          error: CliErrorCode.unavailable,
        );
        await invoke(command, [
          'material',
          'wrong',
          id,
        ], error: CliErrorCode.usage);
        expect(await invoke(command, ['material', 'exclude', id]), {
          'materialId': id,
          'excluded': true,
          'changed': true,
        });
        expect(
          await invoke(command, ['material', 'exclude', id]),
          containsPair('changed', false),
        );
        final excluded = await invoke(command, ['--cached']);
        expect(excluded[reportKey], isEmpty);
        expect(excluded['excludedMaterialIds'], unorderedEquals([id, stale]));
        expect(
          (await invoke(peer, ['--cached']))['excludedMaterialIds'],
          isNot(contains(id)),
        );
        expect(
          (await invoke(command, [
            '--cached',
          ], account: other))['excludedMaterialIds'],
          isEmpty,
        );
        expect(await invoke(command, ['material', 'restore', stale]), {
          'materialId': stale,
          'excluded': false,
          'changed': true,
        });
        expect(await invoke(command, ['material', 'restore', id]), {
          'materialId': id,
          'excluded': false,
          'changed': true,
        });
        final restored = await invoke(command, ['--cached']);
        expect(restored['excludedMaterialIds'], isEmpty);
        expect(restored[reportKey], [containsPair('materialId', id)]);
      }
      final reopened = await AppKernel.open(dataDir: tmp.path);
      final saved = await (await reopened.zcStore(own)).loadMaterials();
      expect(saved.map((entry) => entry.toJson()), [material.toJson()]);
    },
  );

  for (final command in ['recommendation', 'competition-award']) {
    test(
      '$command manual records are offline, validated and account scoped',
      () async {
        const own = '2202500001';
        const other = '2202500002';
        await seedAccount(cardNumber: own);
        await seedAccount(cardNumber: other);
        final kernel = AppKernel.instance;
        final recommendation = command == 'recommendation';
        final reportKey = recommendation ? 'items' : 'records';
        final valuesFile = File(
          tmp.uri.resolve('record-values.json').toFilePath(),
        );

        Future<Map<String, dynamic>> invoke(
          List<String> args, {
          String account = own,
          Map<String, Object?>? values,
          CliErrorCode? error,
        }) async {
          if (values != null)
            await valuesFile.writeAsString(jsonEncode(values));
          final result = await HttpOverrides.runZoned(
            () => run([
              command,
              ...args,
              '--account',
              account,
              if (values != null) ...['--values', valuesFile.path],
            ]),
            createHttpClient: (_) => fail('manual record attempted network'),
          );
          expect(result.code, error?.exitCode ?? 0, reason: result.out);
          final body = jsonDecode(result.out) as Map<String, dynamic>;
          if (error != null) {
            expect(body['error']['code'], error.wire);
            return {};
          }
          return body['data'] as Map<String, dynamic>;
        }

        final initialReport = await invoke(['--cached']);
        final values = <String, Object?>{'isTeam': true, 'teamSize': 3};
        final String dateField;
        if (recommendation) {
          final options = initialReport['catalog']['options'] as List;
          final contest = options.firstWhere((o) => o['category'] == 'contest');
          values['optionId'] = contest['id'];
          values['tierLabel'] = (contest['tiers'] as List).first['label'];
          dateField = 'awardDate';
        } else {
          final entries = initialReport['standard']['entries'] as List;
          final award = entries.firstWhere((e) => e['klass'] == 'iv');
          values.addAll({
            'competitionName': '示例竞赛',
            'klass': 'iv',
            'scope': 'national',
            'tierLabel': award['tierLabel'],
          });
          dateField = 'date';
        }
        values[dateField] = '2026-05-01';
        const add = ['record', 'add'];
        for (final invalid in [
          {'id': 'client-assigned'},
          {'isTeam': 'true'},
          {'teamSize': 100},
          {dateField: '2026-02-30'},
          {'tierLabel': '不存在的等次'},
        ]) {
          await invoke(
            add,
            values: {...values, ...invalid},
            error: CliErrorCode.usage,
          );
        }
        await invoke(
          [...add, '--cached'],
          values: values,
          error: CliErrorCode.usage,
        );
        expect((await invoke(['--cached']))[reportKey], isEmpty);

        final added = await invoke(add, values: values);
        final id = added['id'] as String;
        final second = (await invoke(add, values: values))['id'] as String;
        expect(second, isNot(id));
        expect(added['record'], containsPair('teamSize', 3));
        expect(
          (await invoke(['--cached'], account: other))[reportKey],
          isEmpty,
        );
        await invoke(
          ['record', 'edit', id],
          account: other,
          values: values,
          error: CliErrorCode.usage,
        );
        await invoke([
          'record',
          'remove',
          'material:example',
        ], error: CliErrorCode.usage);
        await invoke(
          ['record', 'edit', 'material:example'],
          values: values,
          error: CliErrorCode.usage,
        );

        final updated = await invoke(
          ['record', 'edit', id],
          values: {...values, 'teamSize': 4, dateField: null, 'note': '示例备注'},
        );
        expect(updated['record'], isNot(contains(dateField)));
        final report = (await invoke(['--cached']))[reportKey] as List;
        final byId = {for (final item in report) item['id']: item};
        expect(byId[id], containsPair('note', '示例备注'));
        expect(byId[id], containsPair('effectiveTeamSize', 4));
        expect(byId[second], containsPair('effectiveTeamSize', 3));
        final stored = recommendation
            ? (await kernel.recommendationData(own).loadItems()).map(
                (item) => item.id,
              )
            : (await kernel.competitionAwardData(own).loadRecords()).map(
                (item) => item.id,
              );
        expect(stored, [id, second]);
        expect(await invoke(['record', 'remove', id]), {
          'id': id,
          'changed': true,
        });
        expect(await invoke(['record', 'remove', id]), {
          'id': id,
          'changed': false,
        });
        expect((await invoke(['--cached']))[reportKey], [
          containsPair('id', second),
        ]);
      },
    );
  }

  test(
    'competition-award coefficient edits share the offline ledger',
    () async {
      const own = '2202500001';
      const other = '2202500002';
      await seedAccount(cardNumber: own);
      await seedAccount(cardNumber: other);

      Future<Map<String, dynamic>> invoke(
        List<String> args, {
        String account = own,
        CliErrorCode? error,
      }) async {
        final result = await HttpOverrides.runZoned(
          () => run(['competition-award', ...args, '--account', account]),
          createHttpClient: (_) => fail('coefficient edit attempted network'),
        );
        expect(result.code, error?.exitCode ?? 0, reason: result.out);
        final body = jsonDecode(result.out) as Map<String, dynamic>;
        if (error != null) {
          expect(body['error']['code'], error.wire);
          return {};
        }
        return body['data'] as Map<String, dynamic>;
      }

      const name = '示例杯';
      await invoke([
        'coefficient',
        'set',
        name,
        '1.5',
      ], error: CliErrorCode.usage);
      await invoke([
        'coefficient',
        'set',
        name,
        '60%',
        '--cached',
      ], error: CliErrorCode.usage);
      expect(await invoke(['coefficient', 'set', name, '60%']), {
        'name': name,
        'factor': 0.6,
        'changed': true,
      });
      expect(
        await invoke(['coefficient', 'set', name, '6折']),
        containsPair('changed', false),
      );
      final kernel = await AppKernel.open(dataDir: tmp.path);
      final ledger = kernel.competitionAwardData(own);
      expect((await ledger.loadCoefficients()).single.factor, 0.6);
      await ledger.setCoefficient('示例二号杯', 1);
      await invoke(['coefficient', 'set', '示 例杯', '0.5']);
      expect(
        (await invoke(['--cached']))['coefficients'],
        unorderedEquals([
          {'name': '示 例杯', 'factor': 0.5},
          {'name': '示例二号杯', 'factor': 1.0},
        ]),
      );
      expect(
        (await invoke(['--cached'], account: other))['coefficients'],
        isEmpty,
      );
      expect(await invoke(['coefficient', 'remove', name]), {
        'name': name,
        'factor': null,
        'changed': true,
      });
      expect(
        await invoke(['coefficient', 'remove', name]),
        containsPair('changed', false),
      );
      expect((await invoke(['--cached']))['coefficients'], [
        {'name': '示例二号杯', 'factor': 1.0},
      ]);
    },
  );

  test('competition-award requires complete valid date ranges', () async {
    await seedAccount();
    for (final args in [
      ['--from', '2026-01-01'],
      ['--to', '2026-12-31'],
      ['--from', '2026-02-30', '--to', '2026-03-01'],
      ['--from', '2026-03-02', '--to', '2026-03-01'],
      ['--range'],
      ['--range', 'unknown'],
      ['--range', 'all', '--from', '2026-01-01', '--to', '2026-12-31'],
      ['--range', 'current-year', '--to', '2026-12-31'],
    ]) {
      final result = await run(['competition-award', ...args]);
      expect(result.code, CliErrorCode.usage.exitCode, reason: args.join(' '));
      expect(jsonDecode(result.out)['error']['code'], 'usage');
    }
  });

  test(
    'competition-award catalog prefills an offline, account-free preview',
    () async {
      const name = '全国大学生数学建模竞赛';
      final file = File(tmp.uri.resolve('award-draft.json').toFilePath());
      Future<dynamic> invoke(
        List<String> args, {
        CliErrorCode? error,
        KernelOpener? kernelOpener,
      }) async {
        final result = await HttpOverrides.runZoned(
          () => run([
            'competition-award',
            ...args,
            '--cached',
          ], kernelOpener: kernelOpener),
          createHttpClient: (_) => fail('award draft attempted network'),
        );
        expect(result.code, error?.exitCode ?? 0, reason: result.out);
        final body = jsonDecode(result.out);
        if (error != null) expect(body['error']['code'], error.wire);
        return body['data'];
      }

      final catalog = await invoke(['catalog', name]);
      expect(catalog['ready'], isTrue);
      final match = (catalog['entries'] as List).singleWhere(
        (e) => e['name'] == name && e['klass'] == 'ii',
      );
      expect(match['sourceDocId'], isNotEmpty);
      final draft = match['draft'] as Map<String, dynamic>;
      expect(draft, containsPair('competitionName', name));
      expect(draft, containsPair('edition', match['edition']));
      expect(draft, isNot(contains('id')));
      final teamDraft = {
        ...draft,
        'isTeam': true,
        'teamSize': 3,
        'date': '2026-05-01',
      };
      await file.writeAsString(jsonEncode(teamDraft));
      final preview = ['record', 'preview', '--values', file.path];
      final result = await invoke(preview);
      expect(result['ready'], isTrue);
      expect(result['draft'], teamDraft);
      expect(result['outcome'], containsPair('teamTotal', 6000));
      expect(result['outcome'], containsPair('personalAmount', 2000));

      final missingAssets = await tmp.createTemp('missing-award-assets');
      final missing = await invoke(
        preview,
        kernelOpener: ({dataDir, account}) async {
          final kernel = await AppKernel.open(
            dataDir: dataDir ?? tmp.path,
            account: account,
          );
          return kernel..assetsDir = missingAssets.path;
        },
      );
      expect(missing['ready'], isFalse);
      expect(missing['outcome'], isNull);
      expect(missing['missing'], ['requirements']);

      final ivCatalog = await invoke(['catalog', 'Ⅳ类']);
      await file.writeAsString(jsonEncode(ivCatalog['entries'][0]['draft']));
      final iv = await invoke(preview);
      expect(iv['ready'], isTrue);
      expect(iv['outcome'], containsPair('counted', false));
      expect(iv['outcome'], containsPair('amount', 0));

      await file.writeAsString(jsonEncode({...teamDraft, 'teamSize': 0}));
      await invoke(preview, error: CliErrorCode.usage);
      await invoke([
        'catalog',
        name,
        '--team-total',
      ], error: CliErrorCode.usage);
      await seedAccount();
      await file.writeAsString(jsonEncode(teamDraft));
      await invoke(preview);
      expect((await invoke([]))['records'], isEmpty);
    },
  );

  test(
    'competition-award date presets use the GUI offline school calendar',
    () async {
      await seedAccount();
      final term = AppKernel.offlineSemesterTerms().firstWhere(
        (t) => t.term == '261',
      );
      expect(term.start, isNot(DateTime(2026, 9, 1)));
      final ranges = <String, Map<String, String>?>{
        'current-term': {
          'from': fmtAwardDate(term.start),
          'to': fmtAwardDate(term.end),
        },
        'current-year': {'from': '2026-09-01', 'to': '2027-08-31'},
        'recent-year': {'from': '2025-11-04', 'to': '2026-11-04'},
        'all': null,
      };
      for (final entry in ranges.entries) {
        final result = await HttpOverrides.runZoned(
          () => run(['competition-award', '--range', entry.key, '--cached']),
          createHttpClient: (_) => fail('competition-award attempted network'),
        );
        expect(result.code, 0, reason: result.out);
        expect(
          jsonDecode(result.out)['data']['range'],
          entry.value,
          reason: entry.key,
        );
      }
    },
  );

  test(
    'competition-award reports saved local data through the shared report',
    () async {
      await seedAccount();
      final result = await HttpOverrides.runZoned(
        () => run([
          'competition-award',
          '--from',
          '2026-01-01',
          '--to',
          '2026-12-31',
          '--team-total',
        ]),
        createHttpClient: (_) => fail('competition-award attempted network'),
      );
      expect(result.code, 0, reason: '${result.out} ${result.err}');
      expect(result.err, isEmpty);
      final envelope = jsonDecode(result.out) as Map<String, dynamic>;
      final data = envelope['data'] as Map<String, dynamic>;
      expect(data['ready'], isTrue);
      expect(data['calculationReady'], isTrue);
      expect(data['catalogAvailable'], isTrue);
      expect(data['range'], {'from': '2026-01-01', 'to': '2026-12-31'});
      expect(data['divideTeamSize'], isFalse);
      expect(data['total'], 0);
      expect(data['records'], isEmpty);
      expect(data['unlinkedMaterials'], isA<List>());
      expect(data['standard']['entries'], isA<List>());
      expect(data['catalog'], isA<List>());
      expect(envelope['meta']['source'], 'local-assets');
      final docIds = {
        data['standard']['document']['id'] as String,
        (data['catalog'] as List).first['sourceDocId'] as String,
      };
      for (final id in docIds) {
        final rule = await run(['rules', 'read', id, '--cached']);
        expect(rule.code, 0, reason: rule.out);
        final ruleData = jsonDecode(rule.out)['data'];
        expect(ruleData['id'], id);
        expect(ruleData['markdown'], isNotEmpty);
      }
    },
  );

  test(
    'competition-award keeps excluded records and their saved team details',
    () async {
      const account = '2202500001';
      await seedAccount(cardNumber: account);
      await AppKernel.current!.competitionAwardData(account).saveRecords([
        CompetitionAwardRecord(
          id: 'inside',
          competitionName: '示例竞赛甲',
          klass: CompetitionClass.ii,
          tierLabel: '第一等次',
          scope: AwardScope.national,
          date: DateTime(2026, 3, 1),
          isTeam: true,
          teamSize: 3,
        ),
        CompetitionAwardRecord(
          id: 'outside',
          competitionName: '示例竞赛乙',
          klass: CompetitionClass.ii,
          tierLabel: '第一等次',
          scope: AwardScope.national,
          date: DateTime(2026, 2, 28),
          isTeam: true,
          teamSize: 5,
        ),
      ]);

      final result = await run([
        'competition-award',
        '--cached',
        '--from',
        '2026-03-01',
        '--to',
        '2026-03-01',
      ]);
      expect(result.code, 0, reason: result.out);
      final data = jsonDecode(result.out)['data'] as Map<String, dynamic>;
      final records = (data['records'] as List).cast<Map<String, dynamic>>();
      expect(records.map((row) => row['id']), ['inside', 'outside']);
      expect(records.first, containsPair('counted', true));
      expect(records.first, containsPair('teamTotal', 6000));
      expect(records.first, containsPair('personalAmount', 2000));
      expect(records.last, containsPair('counted', false));
      expect(records.last, containsPair('amount', 0));
      expect(records.last, containsPair('isTeam', true));
      expect(records.last, containsPair('teamSize', 5));
      expect(records.last['reason'], contains('不在所选时间范围内'));
      expect(data['total'], 2000);
    },
  );

  test(
    'competition-award preserves a partial report when rule assets are missing',
    () async {
      await seedAccount();
      final out = _Buf();
      final code = await runCli(
        ['competition-award', '--json'],
        out: out,
        err: StringBuffer(),
        openKernel: ({String? dataDir, String? account}) async {
          final kernel = await AppKernel.open(
            dataDir: dataDir ?? tmp.path,
            account: account,
          );
          kernel.assetsDir = tmp.path;
          return kernel;
        },
      );
      expect(code, 0);
      final data = jsonDecode(out.toString())['data'] as Map<String, dynamic>;
      expect(data['ready'], isFalse);
      expect(data['calculationReady'], isFalse);
      expect(data['catalogAvailable'], isFalse);
      expect(
        data['missing'],
        containsAll(['requirements', 'competition-catalog']),
      );
      expect(data['records'], isEmpty);
      expect(data['total'], 0);
    },
  );

  test(
    'competition-award only reads reports for an account saved locally',
    () async {
      await seedAccount();
      final result = await run([
        'competition-award',
        '--account',
        '2202500002',
      ]);
      expect(result.code, CliErrorCode.notLoggedIn.exitCode);
      expect(jsonDecode(result.out)['error']['code'], 'not_logged_in');
    },
  );

  test('空数据目录的 status：能跑、ready=false、不发网络', () async {
    final r = await run(['status']);
    expect(r.code, 0);
    expect(r.out, contains('"dataDir"'));
    expect(r.out, contains('"ready": false'));
    expect(r.out, contains('"accounts": []'));
  });

  test('accounts 在空数据目录下是空列表', () async {
    final r = await run(['accounts']);
    expect(r.code, 0);
    expect(r.out, contains('"count": 0'));
  });

  test('login 缺 --user → usage', () async {
    final r = await run(['login']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('--user'));
  });

  test('login --saved switches using only the target CAS session', () async {
    const target = '2202500002';
    const current = '2202500001';
    const tgc = 'synthetic-saved-login-ticket';
    await seedAccount(cardNumber: target, displayName: '同学乙');
    await seedAccount(cardNumber: current);
    final initial = await AppKernel.open(dataDir: tmp.path);
    await AuthLocalDataSource(await initial.box(authBoxName)).saveTgc(target, tgc);
    await initial.close();

    var requests = 0;
    final adapter = _SspTestAdapter((request) {
      requests++;
      expect(request.method, 'GET');
      expect(request.uri.path, '/cas/login');
      expect(request.uri.queryParameters, contains('service'));
      expect(request.headers['Cookie'], 'TGC=$tgc; ');
      return '';
    }, location: (_) => 'https://jwxt.jxufe.edu.cn/jxcjcaslogin?ticket=synthetic');
    final result = await run(
      ['login', '--saved', '--user', target],
      readInputLine: () async => fail('An existing session should not read stdin'),
      kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.loginDio.httpClientAdapter = adapter;
        return kernel;
      },
    );
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], containsPair('reusedSession', true));
    expect(requests, 1);
    final local = jsonDecode((await run(['accounts'])).out)['data'];
    expect(local['currentAccount'], target);
    expect(local['accounts'], contains(equals({
      'cardNumber': target, 'displayName': '同学乙', 'isCurrent': true,
    })));
    expect(result.out + result.err, isNot(contains(tgc)));
  });

  for (final scenario in [
    'sms', 'wrong-code', 'cancel-sms', 'timeout-sms', 'unspecified', 'qr', 'expired-qr',
    'saved-sms', 'saved-cancel-sms', 'saved-login-rejected',
  ]) {
    test('login preserves the CAS challenge and gates submission: $scenario', () async {
      const state = 'synthetic-mfa-state';
      const code = '012345';
      const qrConfirmation = 'synthetic-confirmation';
      final qrOutput = File('${tmp.path}/login-qr.png');
      final isQr = scenario == 'qr' || scenario == 'expired-qr';
      final saved = scenario.startsWith('saved-');
      final cancelled = scenario == 'cancel-sms' || scenario == 'saved-cancel-sms';
      final rejected = scenario == 'saved-login-rejected';
      final ok = scenario == 'sms' || scenario == 'qr' || scenario == 'saved-sms';
      final timesOut = scenario == 'timeout-sms';
      if (saved) {
        await seedAccount(displayName: '同学甲');
        await seedAccount(cardNumber: '2202500002');
        final kernel = await AppKernel.open(dataDir: tmp.path);
        await AuthLocalDataSource(await kernel.box(authBoxName))
            .saveTgc('2202500001', 'synthetic-expired-tgc');
        await kernel.close();
      }
      final input = timesOut ? (StreamController<String>()..add('Test123456')) : null;
      var sent = false;
      var validations = 0;
      var submissions = 0;
      var polls = 0;
      var verified = false;
      final adapter = _SspTestAdapter((request) {
        switch (request.uri.path) {
          case '/amp-auth-adapter/login':
          case '/cas/qr/qrcode':
            return '';
          case '/cas/login':
            if (request.method == 'GET') {
              if (request.uri.queryParameters.containsKey('service') &&
                  request.headers['Cookie'] == 'TGC=synthetic-expired-tgc; ') {
                return '<!DOCTYPE html>';
              }
              return '<input name="execution" value="synthetic-execution">';
            }
            submissions++;
            expect(verified, isTrue);
            expect(request.data, containsPair('mfaState', state));
            expect(request.headers['Cookie'], 'SESSION=synthetic-cas-session');
            return rejected ? '账号或密码错误' : '登录成功';
          case '/cas/mfa/detect':
            return jsonEncode({'code': 0, 'data': {'need': true, 'state': state}});
          case '/cas/mfa/initByType/securephone':
            expect(request.uri.queryParameters['state'], state);
            return jsonEncode({'data': {
              'attestServerUrl': 'https://ssl.jxufe.edu.cn',
              'gid': 'synthetic-mfa-id',
              'securePhone': '138****0001',
            }});
          case '/api/guard/securephone/send':
            expect(sent, isFalse);
            sent = true;
            return '{"code":0}';
          case '/api/guard/securephone/valid':
            validations++;
            expect(request.data, containsPair('code', code));
            verified = ok || rejected;
            return jsonEncode({'code': 0, 'data': {'status': verified ? 2 : 1}});
          case '/cas/mfa/initByType/qrcode':
            expect(request.uri.queryParameters['state'], state);
            return '{"data":{"attestServerUrl":"https://ssl.jxufe.edu.cn","gid":"synthetic-qr-id"}}';
          case '/api/guard/qrcode/send':
            expect(request.data, containsPair('gid', 'synthetic-qr-id'));
            return jsonEncode({'data': {
              'callbackCode': qrConfirmation,
              'scanQrcode': 'https://ssl.jxufe.edu.cn/synthetic-qr.png',
            }});
          case '/synthetic-qr.png':
            return 'synthetic-qr-image-bytes';
          case '/api/guard/qrcode/status':
            expect(request.data, containsPair('gid', 'synthetic-qr-id'));
            expect(qrOutput.readAsStringSync(), 'synthetic-qr-image-bytes');
            polls++;
            if (scenario == 'expired-qr') return '{"code":-1}';
            if (polls == 1) return '{"code":0,"data":{"status":8,"statusCode":"SCANED"}}';
            verified = true;
            return '{"code":0,"data":{"status":2,"statusCode":"VALID"}}';
          default:
            fail('Unexpected request: ${request.uri.path}');
        }
      }, contentTypeFor: (r) => r.uri.path.startsWith('/cas/mfa/') ||
          r.uri.path.startsWith('/api/guard/') ? Headers.jsonContentType : 'text/html; charset=utf-8',
          location: (r) =>
          r.uri.path == '/amp-auth-adapter/login'
              ? 'https://ssl.jxufe.edu.cn/cas/login' : null,
          statusFor: (r) => rejected && r.uri.path == '/cas/login' &&
              r.method == 'POST' ? 401 : 200,
          setCookie: (r) => r.uri.path != '/cas/login' ? null :
              r.method == 'GET' ? 'SESSION=synthetic-cas-session; Path=/' :
                  rejected ? null : 'TGC=synthetic-mfa-ticket; Path=/');

      final result = await run(
        ['login', '--user', '2202500001', if (saved) '--saved' else '--password-stdin',
          if (isQr) ...['--mfa', 'qr', '--qr-out', qrOutput.path]
          else if (scenario != 'unspecified') ...['--mfa', 'sms'],
          if (timesOut) ...['--timeout', '1'],
        ],
        inputLines: input?.stream ??
            Stream.fromIterable([if (!saved) 'Test123456', cancelled ? '' : code]),
        kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.loginDio.httpClientAdapter = adapter;
          return kernel;
        },
      );
      await input?.close();
      expect(result.code, ok ? 0 : CliErrorCode.auth.exitCode, reason: result.out);
      final response = jsonDecode(result.out);
      if (ok) {
        expect(response['data'], containsPair('hasTgc', true));
      } else {
        expect(response['error']['code'], timesOut ? 'network_failed' : 'auth_failed');
      }
      if (scenario == 'unspecified') {
        expect(response['error']['details'], {'mfaRequired': true, 'methods': ['sms', 'qr']});
      }
      if (saved) {
        final local = jsonDecode((await run(['accounts'])).out)['data'];
        expect(local['currentAccount'], ok ? '2202500001' : '2202500002');
        expect(local['accounts'], contains(equals({
          'cardNumber': '2202500001', 'displayName': '同学甲', 'isCurrent': ok,
        })));
        if (ok) expect(response['data'], containsPair('reusedSession', false));
      }
      expect(submissions, ok || rejected ? 1 : 0);
      expect(sent, !isQr && scenario != 'unspecified');
      expect(validations, !isQr && (ok || rejected || scenario == 'wrong-code') ? 1 : 0);
      expect(polls, scenario == 'qr' ? 2 : scenario == 'expired-qr' ? 1 : 0);
      expect(result.out + result.err, isNot(contains(state)));
      expect(result.out + result.err, isNot(contains(code)));
      expect(result.out + result.err, isNot(contains('Test123456')));
      expect(result.out, isNot(contains(qrConfirmation)));
      if (isQr) expect(result.err, contains(qrConfirmation));
    });
  }

  for (final status in ['authorized', 'cancelled', 'expired']) {
    test('auth-qr cas reports $status without establishing a login', () async {
      await seedAccount();
      final output = File(tmp.uri.resolve('cas-qr.png').toFilePath());
      const cookie = 'SESSION=synthetic-scan-session';
      var polls = 0;
      final adapter = _SspTestAdapter((request) {
        switch (request.uri.path) {
          case '/cas/qr/qrcode':
            expect(request.method, 'GET');
            return 'synthetic-cas-qr-image';
          case '/cas/qr/comet':
            expect(request.method, 'POST');
            expect(request.headers['Cookie'], cookie);
            expect(output.readAsStringSync(), 'synthetic-cas-qr-image');
            polls++;
            if (status == 'expired') return '{"message":"expired"}';
            if (polls == 1) return '{"data":{"qrCode":{"status":"2"}}}';
            return jsonEncode({'data': {'qrCode': {
              'status': status == 'authorized' ? '3' : '4',
            }}});
          default:
            fail('Unexpected scan request');
        }
      }, contentTypeFor: (r) => r.method == 'POST'
          ? Headers.jsonContentType : 'image/png',
          setCookie: (r) => r.method == 'GET' ? '$cookie; Path=/' : null);

      final result = await run(
        ['auth-qr', 'cas', '--qr-out', output.path],
        kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.loginDio.httpClientAdapter = adapter;
          return kernel;
        },
      );
      expect(result.code, 0, reason: result.out);
      expect(jsonDecode(result.out)['data'], {
        'method': 'cas', 'scanStatus': status, 'loggedIn': false,
      });
      expect(polls, status == 'expired' ? 1 : 2);
      expect(result.out + result.err, isNot(contains(cookie)));
      final kernel = await opener()();
      expect(await kernel.resolveAccount(), '2202500001');
      expect((await kernel.accounts()).map((a) => a.cardNumber), ['2202500001']);
      expect((await kernel.authRepository(account: '2202500001')).hasTgc, isFalse);
    });
  }

  test('auth-qr wechat reports phone confirmation but never follows a login callback', () async {
    final output = File(tmp.uri.resolve('wechat-qr.png').toFilePath());
    const uuid = 'synthetic-wechat-uuid';
    const callback = 'synthetic-wechat-callback';
    final adapter = _SspTestAdapter((request) {
      switch (request.uri.path) {
        case '/cas/federatedRedirect':
          return '<a href="qrconnect?uuid=$uuid">synthetic</a>';
        case '/connect/qrcode/$uuid':
          return 'synthetic-wechat-qr-image';
        case '/connect/l/qrconnect':
          expect(output.readAsStringSync(), 'synthetic-wechat-qr-image');
          return "window.wx_errcode=405;window.wx_code='$callback';";
        default:
          fail('Unexpected WeChat scan request');
      }
    });
    final result = await run(
      ['auth-qr', 'wechat', '--qr-out', output.path],
      kernelOpener: ({dataDir, account}) async {
        final kernel = await opener()(dataDir: dataDir, account: account);
        kernel.wechatQrDio.httpClientAdapter = adapter;
        kernel.loginDio.httpClientAdapter =
            _SspTestAdapter((_) => fail('Unexpected CAS login'));
        return kernel;
      },
    );
    expect(result.code, 0, reason: result.out);
    expect(jsonDecode(result.out)['data'], {
      'method': 'wechat', 'scanStatus': 'authorized', 'loggedIn': false,
    });
    expect(adapter.requests, 3);
    expect(result.out + result.err, isNot(contains(uuid)));
    expect(result.out + result.err, isNot(contains(callback)));
    final kernel = await opener()();
    expect(await kernel.accounts(), isEmpty);
    expect(await kernel.resolveAccount(), isEmpty);
  });

  test('auth-qr timeout stops polling even if the QR image arrives late', () async {
    final output = File(tmp.uri.resolve('late-qr.png').toFilePath());
    final releaseImage = Completer<String>();
    final adapter = _SspTestAdapter((request) {
      expect(request.uri.path, '/cas/qr/qrcode');
      return releaseImage.future;
    }, setCookie: (_) => 'SESSION=synthetic-late-qr; Path=/');
    try {
      final result = await run(
        ['auth-qr', 'cas', '--qr-out', output.path, '--timeout', '1'],
        kernelOpener: ({dataDir, account}) async {
          final kernel = await opener()(dataDir: dataDir, account: account);
          kernel.loginDio.httpClientAdapter = adapter;
          return kernel;
        },
      );
      expect(jsonDecode(result.out)['error']['code'], 'network_failed');
    } finally {
      releaseImage.complete('synthetic-late-qr-image');
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(adapter.requests, 1);
    expect(await output.exists(), isFalse);
  });

  test('auth-qr rejects unsupported methods and existing files', () async {
    final existing = await File(tmp.uri.resolve('qr.png').toFilePath())
        .writeAsString('keep');
    for (final args in [
      ['cas'], ['wecom', '--qr-out', existing.path],
      ['cas', '--qr-out', existing.path],
    ]) {
      final result = await run(['auth-qr', ...args]);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
    }
    expect(await existing.readAsString(), 'keep');
  });

  test('login rejects invalid MFA options and offline mode before contacting CAS', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final adapter = _SspTestAdapter((_) => fail('Unexpected network access'));
    kernel.loginDio.httpClientAdapter = adapter;
    final existing = await File('${tmp.path}/existing-qr.png').writeAsString('keep');
    for (final options in [
      ['--mfa'], ['--mfa-state', 'synthetic-state'], ['--mfa', 'qr'],
      ['--qr-out', 'login.png'],
      ['--mfa', 'qr', '--qr-out', existing.path],
    ]) {
      final result = await run(['login', '--user', '2202500001', ...options]);
      expect(result.code, CliErrorCode.usage.exitCode, reason: result.out);
    }
    final cached = await run(['login', '--user', '2202500001', '--cached', '--mfa', 'sms']);
    expect(cached.code, CliErrorCode.cacheMiss.exitCode, reason: cached.out);
    expect(adapter.requests, 0);
    expect(await existing.readAsString(), 'keep');
  });

  test('login 有账号没口令 → usage（提示三种给口令的方式）', () async {
    final r = await run(['login', '--user', '2202500001']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('SJXUFE_PASSWORD'));
  });

  test('rules：校规库随包资产（完全离线，不需要登录）', () async {
    final r = await run(['rules', 'list']);
    expect(r.code, 0);
    expect(r.out, contains('"docs"'));
    expect(r.out, contains('"source": "assets"'));
  });

  test('rules search 缺关键词 → usage', () async {
    final r = await run(['rules', 'search']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('关键词'));
  });

  test('calendar --no-fetch 只用内置快照（离线可跑）', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final noNetwork = _SspTestAdapter((_) => fail('offline calendar went online'));
    kernel.schoolCalendarDio.httpClientAdapter = noNetwork;
    kernel.wxcalDio.httpClientAdapter = noNetwork;

    for (final flag in ['--no-fetch', '--cached']) {
      final r = await run(['calendar', flag]);
      expect(r.code, 0, reason: r.out);
      final result = jsonDecode(r.out);
      final data = result['data'] as Map;
      expect(data['currentTerm'], isNotNull);
      // 2026-11-04 落在 261 学期第 9 教学周（与 GUI 同一套推算）。
      expect(data['teachingWeek']['week'], 9);
      expect(data, containsPair('schoolYear', null));
      expect(data, isNot(contains('calendar')));
      expect(result['meta']['source'], 'snapshot');
    }
    // The calendar fallback can catch a request failure, so count attempts too.
    expect(noNetwork.requests, 0);
  });

  test('calendar exposes school-year slots without repeating the selected page', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final requested = <String>[];
    final adapter = _SspTestAdapter(
      (request) {
        if (request.method == 'GET') return '<html></html>';
        final form = Uri.splitQueryString(request.data as String);
        final key = "${form['xn']}-${form['xq_m']}";
        requested.add(key);
        final notes = switch (key) {
          '2026-0' => '''学期开始日期：2026-09-10
学期结束日期：2027-01-21
假期开始日期：2027-01-22
假期结束日期：2027-02-25''',
          '2026-1' => '学期结束日期：2027-07-07',
          '2026-2' => '''学期开始日期：2027-07-08
学期结束日期：2027-07-20''',
          _ => null,
        };
        if (notes == null) return '<html></html>';
        return '''<table>
<tr><td>月份</td><td>2026-09</td></tr>
<tr><td>周次</td><td>一</td></tr>
<tr><td>1</td><td><span class="workday">10</span></td></tr>
</table><textarea name="bz">$notes</textarea>''';
      },
      setCookie: (_) => 'JSESSIONID=synthetic-calendar-session; Path=/',
    );
    kernel.schoolCalendarDio.httpClientAdapter = adapter;

    final r = await run(['calendar', '--year', '2026', '--term', '0']);
    expect(r.code, 0, reason: r.out);
    final data = jsonDecode(r.out)['data'];
    expect(data['calendar']['months'], hasLength(1));
    final year = data['schoolYear'] as Map;
    expect(year['firstDay'], '2026-09-10');
    expect(year, containsPair('lastDay', null));
    final slots = {
      for (final slot in year['slots'] as List) slot['name']: slot,
    };
    expect(slots, hasLength(5));
    expect(slots['寒假'], containsPair('end', '2027-02-25'));
    expect(slots['寒假'], containsPair('certain', true));
    expect(slots['第二学期'], containsPair('start', null));
    expect(slots['第二学期'], containsPair('end', '2027-07-07'));
    expect(slots['暑假'], containsPair('start', '2027-07-21'));
    expect(slots['暑假'], containsPair('end', null));
    expect(slots['暑假'], containsPair('certain', false));
    expect(year['events'], contains(containsPair('text', '教职工上班')));
    expect(requested, ['2026-0', '2026-1', '2026-2', '2027-0']);
  });

  test('calendar projects GUI timeline, day details and badge preferences', () async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    kernel.schoolCalendarDio.httpClientAdapter = _SspTestAdapter(
      (request) {
        if (request.method == 'GET') return '<html></html>';
        return '''<table>
<tr><td>月份</td><td>2026-09</td></tr>
<tr><td>周次</td><td>一</td></tr>
<tr><td>1</td><td><span class="nonday">1</span></td></tr>
<tr><td>3</td><td><span class="workday">25</span></td></tr>
</table>''';
      },
      setCookie: (_) => 'JSESSIONID=synthetic-calendar-session; Path=/',
    );

    const account = '2202500001';
    await seedAccount();
    await StudentInfoLocalDataSource(
      await kernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><yhxh>$account</yhxh><rxnj>2026</rxnj><pycc>本科</pycc></data>',
    ));

    Future<Map<String, Map>> readMarks() async {
      final r = await run(['calendar', '--year', '2026', '--term', '0']);
      expect(r.code, 0, reason: r.out);
      final data = jsonDecode(r.out)['data'];
      final timeline = data['schoolYear']['events'] as List;
      expect(timeline, contains(containsPair('text', '新生军训')));
      expect(timeline, isNot(contains(containsPair('text', '教职工上班'))));
      expect(data['arrangement']['events'],
          contains(containsPair('text', '教职工上班')));
      final month = data['calendar']['months'][0] as Map;
      return {
        for (final mark in month['dayMarks'] as List) mark['date'] as String: mark as Map,
      };
    }

    final marks = await readMarks();
    expect(marks, hasLength(30));
    expect(marks['2026-09-01'], containsPair('badge', '假'));
    expect(marks['2026-09-01'], containsPair('calendarKind', 'nonday'));
    expect(marks['2026-09-25'], containsPair('calendarKind', 'workday'));
    expect(marks['2026-09-25'], containsPair('kind', 'holiday'));
    expect(marks['2026-09-25'], containsPair('label', '中秋节放假'));
    expect(marks['2026-09-25'], containsPair('reason', '官方放假：中秋节放假'));
    expect((marks['2026-09-25']!['events'] as List).single,
        containsPair('text', '中秋节放假'));
    final military = marks['2026-09-08']!;
    expect(military['badge'], '军');
    expect(military, containsPair('calendarKind', null));
    expect((military['events'] as List).single, containsPair('text', '新生军训'));

    final nextKernel = await AppKernel.open(dataDir: tmp.path);
    await StudentInfoLocalDataSource(
      await nextKernel.accountBox('studentInfo', account: account),
    ).saveStudentInfo(const StudentInfoXmlParser().parse(
      '<data><yhxh>$account</yhxh><rxnj>2025</rxnj><pycc>本科</pycc></data>',
    ));
    expect((await readMarks())['2026-09-08'], containsPair('badge', ''));
    final write = await run(['settings', 'set', 'calendar_always_show_military', 'true']);
    expect(write.code, 0, reason: write.out);
    expect((await readMarks())['2026-09-08'], containsPair('badge', '军'));
  });

  test('--human 走人读排版而不是 JSON', () async {
    final r = await run(['calendar', '--no-fetch', '--human']);
    expect(r.code, 0);
    expect(r.out, contains('当下学期：'));
    expect(r.out, isNot(contains('"ok": true')));
  });

  test('命令级 --help 只打该命令的用法', () async {
    final r = await run(['grades', '--help']);
    expect(r.code, 0);
    expect(r.out, contains('"usage"'));
    expect(r.out, contains('sjxufe grades'));
  });

  test('每个错误码都有稳定的退出码且互不相同（agent 靠它分流）', () {
    final codes = {for (final c in CliErrorCode.values) c.wire: c.exitCode};
    expect(codes['usage'], 2);
    expect(codes['not_logged_in'], 3);
    expect(codes['auth_failed'], 4);
    expect(codes['network_failed'], 4);
    expect(codes['cache_miss'], 5);
    expect(codes['unavailable'], 6);
    expect(codes['internal'], 1);
  });

  group('参数解析', () {
    test('--k v / --k=v / 布尔 / 位置参数', () {
      final o = parseCliArgs(['grades', '--term', 'all', '--cached', '--x=1']);
      expect(o.command, 'grades');
      expect(o.opt('term'), 'all');
      expect(o.boolOf('cached'), isTrue);
      expect(o.opt('x'), '1');
    });

    test('-- 之后全当位置参数', () {
      final o = parseCliArgs(['timetable', '--', '--class', 'X1']);
      expect(o.command, 'timetable');
      expect(o.rest, ['--class', 'X1']);
      expect(o.flags, isEmpty);
    });

    test('紧随选项的下一个 token 若以 - 开头则不当值', () {
      final o = parseCliArgs(['--cached', '--json']);
      expect(o.boolOf('cached'), isTrue);
      expect(o.boolOf('json'), isTrue);
      expect(o.positionals, isEmpty);
    });
  });

  group('错误分类（数据层异常 → agent 能用的错误码）', () {
    test('登录态失效 → auth_failed', () {
      final e = classifyCliError(StateError('凭证已失效，请重新登录！'));
      expect(e.code, CliErrorCode.auth);
      expect(e.hint, contains('sjxufe login'));
    });

    test('KernelAuthError → auth_failed', () {
      final e = classifyCliError(KernelAuthError('取教务回跳地址失败：TGC 过期'));
      expect(e.code, CliErrorCode.auth);
    });

    test('网络异常 → network_failed', () {
      final e = classifyCliError(
        StateError('DioException: connection timeout'),
      );
      expect(e.code, CliErrorCode.network);
    });

    test('其余 → internal，且提示 --verbose', () {
      final e = classifyCliError(StateError('随便什么'));
      expect(e.code, CliErrorCode.internal);
      expect(e.hint, contains('--verbose'));
    });
  });
}
