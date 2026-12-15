/// **应用内核**：GUI 与 CLI 共用的**唯一装配处**。
///
/// 这个文件要解决的是「同一个应用、两种启动方式」这条架构约束（用户 2026-11-04）：
///
/// - `lib/main.dart`（GUI）与 `bin/sjxufe.dart`（CLI）**都不许自己拼 Dio / Hive box /
///   repository**，一律从这里取；
/// - 因此「CLI 能取到的数据」和「GUI 能取到的数据」是同一套代码路径、同一份
///   `app_data/` 登录态、同一套 GBK 解码与失效重试；
/// - 本文件**必须保持纯 Dart**：`import 'package:flutter/...'` 一个都不许有，
///   否则 `dart run bin/sjxufe.dart` 会因 `dart:ui` 不可用直接编译失败。
///   守卫 = `test/cli_kernel_purity_test.dart`（扫 bin/ 与 lib/kernel/ 的 import 闭包）。
///
/// 与 Riverpod 的关系（**刻意如此**）：
/// 内核只依赖纯 Dart 数据层。已迁移的 GUI provider 只负责响应当前账号和
/// 页面生命周期；仍有独立装配的旧模块按 §55.6 逐域收上来。
/// 内核的 repository 取用是**按账号缓存**的，与 provider 的 `keepAlive` 语义一致。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dartz/dartz.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/aa/data/aa_store.dart';
import 'package:smarter_jxufe/features/aa/data/aa_application.dart';
import 'package:smarter_jxufe/features/aa/data/aa_directory_application.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_import.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_settlement.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_storage.dart';
import 'package:smarter_jxufe/features/ai/data/ai_chat_store.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_calendar_snapshot.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/materials/data/images_to_pdf.dart';
import 'package:smarter_jxufe/features/materials/data/material_scan.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_storage.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_storage.dart';
import 'package:smarter_jxufe/features/home/data/home_grid_storage.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_edit.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/home/domain/dashboard_today_courses.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_dashboard.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_single_value.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_snapshot.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs_storage.dart';
import 'package:smarter_jxufe/features/settings/data/theme_storage.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_storage.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs_storage.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_check_readers.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_storage_keys.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/data/tice_reading_mapper.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_cdp_browser_driver.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_browser.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_storage_keys.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_state_store.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_exclusions.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_curriculum.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_credit_sync.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_memo_application.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_memo_store.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_schedule_import.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_store.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_summary.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_chaoxing_application.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_models.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_memo.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_deadline.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_delete_impact.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_deadline_reminder_plan.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_engine.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_year_sources.dart';
import 'package:smarter_jxufe/features/fill_form/domain/docx_form.dart';
import 'package:smarter_jxufe/features/fill_form/domain/fill_form_data.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/volunteer_activity.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/volunteer_hours_snapshot.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time_timeline.dart';
import 'package:smarter_jxufe/features/competition_award/data/competition_award_data.dart';
import 'package:smarter_jxufe/features/competition_award/data/competition_award_library.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_calc.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_coefficient.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_standard.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_catalog.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_award_report.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs_storage_keys.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_answer_bank.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/datasources/libsp_subscribe_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_local_store.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_remote_adapter.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/core/network/cas_browser_session.dart';
import 'package:smarter_jxufe/core/network/device_profile_repository.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/network/ims_dio.dart';
import 'package:smarter_jxufe/core/network/schedule_repository.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/core/storage/data_dir.dart';
import 'package:smarter_jxufe/core/storage/hive_adapters.dart';
import 'package:smarter_jxufe/core/storage/open_hive_box.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_application.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_store.dart';
import 'package:smarter_jxufe/features/auth/data/account_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/account_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/qr_login/data/datasources/mfa_login_remote_datasource.dart';
import 'package:smarter_jxufe/features/qr_login/data/datasources/scan_login_remote_datasource.dart';
import 'package:smarter_jxufe/features/qr_login/data/datasources/wechat_login_remote_datasource.dart';
import 'package:smarter_jxufe/features/qr_login/data/repositories/qr_code_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/college/data/anti_corruption/college_filter.dart';
import 'package:smarter_jxufe/features/college/data/anti_corruption/college_mapper.dart';
import 'package:smarter_jxufe/features/college/data/college_repository.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_local_datasource.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_remote_datasource.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/competition_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/competition_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/jh_read_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/second_class_credit_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/volunteer_hours_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/jh_read_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/second_class_credit_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_auth_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_dio.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/volunteer_hours_repository.dart';
import 'package:smarter_jxufe/features/data_center/data/data_center_repository.dart';
import 'package:smarter_jxufe/features/data_center/data/dzj_rank_cohort_snapshots.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/data_center/data/dzj_auth_repository.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_peer.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_dio.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_balance_application_service.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_recharge_application.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_http_client.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_endpoints.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';
import 'package:smarter_jxufe/features/ims/auth/data/datasource/ims_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_auth_repository.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_repository.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/curriculum_html_parser.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/curriculum_mapper.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/practice_curriculum_html_parser.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_terms_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/my_plan_lookup.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/practice_curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/data/teaching_plan_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/grades_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/weighted_grade_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/failed_grades.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/failed_grade.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/weighted_grade_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/grades_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/transcript_remote_datasource.dart'
    show TranscriptRemoteDataSource;
import 'package:smarter_jxufe/features/ims/grades/data/weighted_grade_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/data/weighted_grade_snapshot.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade_rankings.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_report.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_exception.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart';
import 'package:smarter_jxufe/features/ims/data/ims_exception.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/anti_corruption/general_education_catalog_parser.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/anti_corruption/graduation_requirements_html_parser.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/datasources/graduation_requirements_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/grades_cache_reader.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_requirements_repository.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_storage.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/datasources/public_query_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_account_defaults.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_service.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/classroom_free.dart'
    show parseClassroomInfo;
import 'package:smarter_jxufe/features/ims/schedule/data/anti_corruption/period_table_html_parser.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/anti_corruption/schedule_html_parser.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/datasources/period_table_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/datasources/schedule_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/reschedule_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/reschedule_application.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_application.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_start_reminder.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_board.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_display_days.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/kernel/student_info_read.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_api_guard_interceptor.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_flow_adapter.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_gateway.dart';
import 'package:smarter_jxufe/features/leave/data/leave_material_compressor.dart';
import 'package:smarter_jxufe/features/leave/data/leave_proof_image.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application_flow.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_flowchart.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_prior_grades.dart';
import 'package:smarter_jxufe/features/major/data/anti_corruption/major_filter.dart';
import 'package:smarter_jxufe/features/major/data/anti_corruption/major_mapper.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_local_datasource.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_remote_datasource.dart';
import 'package:smarter_jxufe/features/major/data/major_repository.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/features/recommendation/data/recommendation_data.dart';
import 'package:smarter_jxufe/features/recommendation/data/recommendation_library.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_report.dart';
import 'package:smarter_jxufe/features/recommendation/domain/bonus_catalog.dart';
import 'package:smarter_jxufe/features/rules/data/rules_library.dart';
import 'package:smarter_jxufe/features/rules/domain/doc_blocks.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/campus_wiki/data/campus_wiki_library.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_repository.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_preference.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/data/network_usage_snapshot.dart';
import 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';
import 'package:smarter_jxufe/features/my_mail/domain/my_mail_exception.dart';
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_recharge_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/data/qr_pay_url.dart';
import 'package:smarter_jxufe/features/net_fee/data/charge_doc_application.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/charge_page_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/features/platform_guid/data/platform_guid_store.dart';
import 'package:smarter_jxufe/features/school_calendar/data/anti_corruption/school_calendar_html_parser.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/school_calendar_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/school_calendar_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/data/school_calendar_grid_snapshot.dart';
import 'package:smarter_jxufe/features/school_calendar/data/calendar_prefs_storage.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_source.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_effect.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/site_nav/data/site_favorites_storage.dart';
import 'package:smarter_jxufe/features/site_nav/domain/campus_site.dart';
import 'package:smarter_jxufe/features/site_nav/domain/site_directory.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/tice_account_reader.dart';
import 'package:smarter_jxufe/features/tice/data/tice_standard_document.dart';
import 'package:smarter_jxufe/features/tice/data/tice_overall_application_service.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_repository.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_auth_repository.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_exception.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_auth_repository.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_bookshelf.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_reader_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_book_report.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_overview_read.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_repository.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_image_download.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_repository.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_progress_store.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_exam_run_store.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_storage.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_student_profile.dart';

/// 内核未打开就取实例时的错误（CLI 会在 `main()` 里先 `open()`，正常不会见到）。
class KernelNotOpenError extends StateError {
  KernelNotOpenError()
    : super(
        '应用内核尚未打开：先 `await AppKernel.open()`（GUI 走 HiveInitializer，CLI 走 bin/sjxufe.dart）',
      );
}

/// 登录态失效（TGC 过期 / 需要重新登录）。
///
/// 单独成类型（不用裸 [StateError]）是为了让 CLI 把它映射成 `auth_failed`
/// 退出码 4 —— 与「网络挂了」区分开，agent 才知道该让人重新登录而不是重试。
///
/// ⚠ `extends AppException`（不是裸 `implements Exception`）：全仓异常体系的
/// 契约见 `lib/core/errors/app_exception.dart`，守卫 `test/core_conventions_test.dart`。
class KernelAuthError extends AppException {
  KernelAuthError(super.message, {this.cause, this.sessionProblem});

  final Object? cause;
  final AuthSessionProblem? sessionProblem;
}

/// 远端连接失败（CLI 可映射为稳定网络错误，不泄露请求细节）。
class KernelNetworkError extends AppException {
  KernelNetworkError([super.message = '智慧江财请求未能完成，请检查网络后重试。']);
}

/// Remote service temporarily challenged this client; callers should cool down,
/// not retry immediately or mistake the response for an empty result.
class KernelChallengeError extends AppException {
  KernelChallengeError() : super('学习通暂时限制访问，请等待冷却后再试。');
}

/// 本地数据不足以安全执行该能力（例如没有能确认归属的学籍画像）。
class KernelDataUnavailableError extends AppException {
  KernelDataUnavailableError(super.message);
}

enum AccountNameSyncResult {
  updated,
  accountNotFound,
  unavailable,
  fetchFailed,
  saveFailed,
  cancelled,
}

/// Safe to display even when the underlying account data is malformed.
class SavedAccountsReadException extends AppException {
  const SavedAccountsReadException() : super('无法读取本地账户列表。');
}

/// A row on the account management screen, not an authentication record.
class SavedAccountCard {
  const SavedAccountCard._({
    required this.cardNumber,
    required this.displayName,
    required this.isCurrent,
  });

  final String cardNumber;
  final String displayName;
  final bool isCurrent;

  /// Whether this row offers the sign-in action, not whether CAS will accept it.
  bool get canSignIn => !isCurrent;

  /// This screen shows a name initial or generic icon, never the saved photo.
  String? get avatarInitial => displayName.isEmpty
      ? null
      : String.fromCharCode(displayName.runes.first);
}

/// 一次「打开」得到的应用内核（进程内单例）。
///
/// 生命周期：
/// - **GUI**：`main()` 里 `HiveInitializer.init()` 之后 `AppKernel.open(initHive: false)`；
///   账号变化时只调 [useAccount]，不必重开；
/// - **CLI**：`main()` 里 `AppKernel.open(dataDir: ...)`，命令执行完 `close()`。
class AppKernel implements TiceAccountReader {
  AppKernel._(
    this.dataDir, {
    String? hiveDir,
    String? wxcalSecretOverride,
    String? leaveSecretOverride,
  }) : _hiveDir = hiveDir,
       _wxcalSecretOverride = wxcalSecretOverride,
       _leaveSecretOverride = leaveSecretOverride;

  /// 本地数据目录（`app_data/` 的绝对路径）。CLI 的 `--data-dir` 就改它。
  final String dataDir;
  final String? _hiveDir;
  final String? _wxcalSecretOverride;
  final String? _leaveSecretOverride;

  /// 设备画像（UA / 指纹）—— 与 GUI 完全同一份口径。
  final DeviceProfileRepository deviceProfile = const DeviceProfileRepository();

  static AppKernel? _current;

  /// 当前内核（未打开时为 null）。
  static AppKernel? get current => _current;

  /// 当前内核；未打开时**懒创建一个**（假定调用方已经 `Hive.init` 过）。
  ///
  /// 为什么允许懒创建：GUI 的数据层 provider 也走内核（`lib/main.dart` 启动时
  /// 已经 `AppKernel.open(initHive: false)`）；但 widget 测试里常常不经过 main，
  /// 而是自己 `Hive.init(临时目录)` 再读 provider —— 那时也没有 `open()` 过。
  /// 懒创建让两边都不必关心「谁先初始化」，而 **`Hive.init` 一律不在这里做**
  /// （否则会把测试的临时目录顶掉）。
  static AppKernel get instance => _current ??= AppKernel._(resolveDataDir());

  /// 打开内核（**幂等**：已打开则直接返回，但会按需切换数据目录 / 账号）。
  ///
  /// [dataDir] 为空时用 [resolveDataDir]（`DATA_DIR` define → 仓库根 `app_data/`）。
  /// [initHive] = false 时假定调用方已经 `Hive.init` 过（GUI 的 `HiveInitializer`）。
  static Future<AppKernel> open({
    String? dataDir,
    String? account,
    bool initHive = true,
    String? wxcalSecretOverride,
    String? leaveSecretOverride,
  }) async {
    final targetDir = (dataDir ?? resolveDataDir()).trim();
    final existing = _current;
    if (existing != null && existing.dataDir == targetDir) {
      if (account != null && account.trim().isNotEmpty) {
        await existing.useAccount(account.trim());
      }
      return existing;
    }
    if (existing != null) {
      // 换目录 = 换一整套 box，旧内核必须显式关掉（否则两套 box 同时开着）。
      await existing.close();
    }
    if (initHive) {
      Directory(targetDir).createSync(recursive: true);
      Hive.init(targetDir);
    }
    registerHiveAdapters();
    final kernel = AppKernel._(
      targetDir,
      hiveDir: targetDir,
      wxcalSecretOverride: wxcalSecretOverride,
      leaveSecretOverride: leaveSecretOverride,
    );
    _current = kernel;
    if (account != null && account.trim().isNotEmpty) {
      await kernel.useAccount(account.trim());
    }
    return kernel;
  }

  // ─────────────────────────── 随包资产（校规库） ───────────────────────────

  /// 资产根目录（`assets/` 的绝对路径）。
  ///
  /// 为什么 GUI 不需要它：GUI 走 `rootBundle`（Flutter 把 `assets/` 打进包里）。
  /// **CLI 没有 bundle**：`dart run bin/sjxufe.dart` 时资产就在仓库里、
  /// `dart build cli` 出来的 exe 旁边没有 —— 所以 CLI 按「从 cwd / exe 目录逐级上溯
  /// 找 `assets/rules/meta/rules_catalog.json`」来定位，找不到时给出明确提示。
  /// `--assets-dir` 可显式指定（分发 exe 时把 `assets/` 一起放过去即可）。
  String? _assetsDir;

  set assetsDir(String? value) => _assetsDir = value;

  String get assetsDir => _assetsDir ??= _locateAssetsDir() ?? '';

  static String? _locateAssetsDir() {
    for (final start in [
      Directory.current.path,
      File(Platform.resolvedExecutable).parent.path,
    ]) {
      var dir = Directory(start);
      for (var i = 0; i < 6; i++) {
        final probe = File(
          '${dir.path}${Platform.pathSeparator}assets${Platform.pathSeparator}'
          'rules${Platform.pathSeparator}meta${Platform.pathSeparator}'
          'rules_catalog.json',
        );
        final wikiProbe = File('${dir.path}/$kCampusWikiCatalogAsset');
        if (probe.existsSync() || wikiProbe.existsSync()) {
          return '${dir.path}${Platform.pathSeparator}assets';
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return null;
  }

  CampusWikiLibrary campusWikiLibrary({
    String? assetsDirOverride,
    Future<String> Function(String asset)? assetReader,
  }) {
    if (assetReader != null) return CampusWikiLibrary(assetReader);
    final dir = assetsDirOverride ?? assetsDir;
    return CampusWikiLibrary((asset) {
      if (dir.isEmpty) throw StateError('找不到百科资产目录；请设置 --assets-dir。');
      final relative = asset.substring('assets/'.length);
      return File('$dir/$relative').readAsString();
    });
  }

  /// Resolve a bundled wiki image for filesystem-based frontends only.
  Future<String> campusWikiImagePath(
    String asset, {
    String? assetsDirOverride,
  }) async {
    final dir = assetsDirOverride ?? assetsDir;
    const prefix = '${kCampusWikiAssetRoot}img/';
    if (dir.isEmpty || !asset.startsWith(prefix)) {
      throw StateError('找不到随包百科图片。');
    }
    final name = asset.substring(prefix.length);
    if (!RegExp(r'^[a-zA-Z0-9_-]+[.]webp$').hasMatch(name)) {
      throw StateError('无效的百科图片资产。');
    }
    return _bundledImagePath(dir, const ['campus_wiki', 'img'], name);
  }

  /// Read a single resolved wiki WebP without loading unbounded asset data.
  Future<Uint8List> campusWikiImagePreview(
    String asset, {
    String? assetsDirOverride,
  }) async {
    final path = await campusWikiImagePath(
      asset, assetsDirOverride: assetsDirOverride,
    );
    final bytes = await _readBundledImage(path);
    if (bytes.length < 20 ||
        String.fromCharCodes(bytes, 0, 4) != 'RIFF' ||
        String.fromCharCodes(bytes, 8, 12) != 'WEBP' ||
        ByteData.sublistView(bytes).getUint32(4, Endian.little) != bytes.length - 8) {
      throw const FormatException('百科图片不是有效的 WebP。');
    }
    return bytes;
  }

  Future<String> _bundledImagePath(String dir, List<String> subdir, String name) async {
    final root = await Directory(dir).resolveSymbolicLinks();
    final images = await Directory(p.joinAll([root, ...subdir])).resolveSymbolicLinks();
    if (!p.isWithin(root, images)) throw StateError('无效的随包图片目录。');
    final resolved = await File(p.join(images, name)).resolveSymbolicLinks();
    if (!p.isWithin(images, resolved) || !await File(resolved).exists()) {
      throw StateError('找不到随包图片。');
    }
    return resolved;
  }

  Future<Uint8List> _readBundledImage(String path) async {
    const maxBytes = 4 * 1024 * 1024;
    final file = await File(path).open();
    try {
      final bytes = await file.read(maxBytes + 1);
      if (bytes.length > maxBytes) throw const FormatException('随包图片超过 4 MiB。');
      return bytes;
    } finally {
      await file.close();
    }
  }

  CampusMapAssets campusMapAssets({
    String? assetsDirOverride,
    Future<String> Function(String asset)? readText,
  }) => CampusMapAssets(
    readText ??
        (asset) => _campusMapFile(asset, assetsDirOverride).readAsString(),
  );

  /// GUI and CLI use the same repository interface for bundled campus maps.
  CampusMapRepository campusMapRepository({
    String? assetsDirOverride,
    Future<String> Function(String asset)? readText,
  }) => CampusMapRepository(
    assets: campusMapAssets(
      assetsDirOverride: assetsDirOverride,
      readText: readText,
    ),
  );

  Future<String> officialCampusMapPath(
    CampusMapEntry entry, {
    String? assetsDirOverride,
  }) async {
    final file = _campusMapFile(entry.asset, assetsDirOverride).absolute;
    if (!await file.exists()) throw StateError('找不到官网地图资源。');
    return file.path;
  }

  /// Read a single catalogued JPEG without exposing its filesystem path.
  Future<Uint8List> officialCampusMapPreview(
    CampusMapEntry entry, {
    String? assetsDirOverride,
  }) async {
    final dir = assetsDirOverride ?? assetsDir;
    if (dir.isEmpty || !campusMapEntries.any((item) => item.id == entry.id)) {
      throw StateError('找不到官网地图资源。');
    }
    final path = await _bundledImagePath(
      dir, const ['images', 'campus_maps'], p.posix.basename(entry.asset),
    );
    final bytes = await _readBundledImage(path);
    if (bytes.length < 5 || bytes[0] != 0xff || bytes[1] != 0xd8 ||
        bytes[2] != 0xff || bytes[bytes.length - 2] != 0xff || bytes.last != 0xd9) {
      throw const FormatException('官网地图资源缺少有效的 JPEG 标记。');
    }
    return bytes;
  }

  File _campusMapFile(String key, String? assetsDirOverride) {
    final dir = assetsDirOverride ?? assetsDir;
    if (dir.isEmpty) throw StateError('找不到地图资产目录。');
    final relative = key.substring('assets/'.length);
    return File('$dir/$relative');
  }

  Future<TiceStandardDocument> ticeStandardDocument({
    String? assetsDirOverride,
  }) async {
    final dir = assetsDirOverride ?? assetsDir;
    if (dir.isEmpty) throw StateError('找不到体测标准资产目录。');
    final relative = TiceStandardDocument.assetPath.substring('assets/'.length);
    return TiceStandardDocument.decode(await File('$dir/$relative').readAsString());
  }

  RulesLibrary rulesLibrary({
    String? assetsDirOverride,
    Future<String> Function(String asset)? assetReader,
  }) {
    if (assetReader != null) return RulesLibrary(assetReader);
    final dir = assetsDirOverride ?? assetsDir;
    return RulesLibrary((asset) => _rulesAssetFile(dir, asset).readAsString());
  }

  Future<String> ruleOriginalPath(RuleDoc doc, {String? assetsDirOverride}) async {
    final file = _rulesAssetFile(assetsDirOverride ?? assetsDir, doc.pdfAsset).absolute;
    if (!await file.exists()) throw StateError('找不到随包校规 PDF 原件。');
    return file.path;
  }

  /// Resolve a catalog asset for OS handoff; never hand off a linked target
  /// outside the PDF directory or a file whose extension/header is not PDF.
  Future<String> ruleOriginalViewerPath(RuleDoc doc, {String? assetsDirOverride}) async {
    final resolved = await _ruleOriginalPdfFile(doc, assetsDirOverride);
    final handle = await resolved.open();
    try {
      _validateRulePdfHeader(await handle.read(5));
    } finally {
      await handle.close();
    }
    return resolved.path;
  }

  /// Read the same catalogued PDF from the Flutter bundle or standalone assets.
  Future<Uint8List> ruleOriginalBytes(
    RuleDoc doc, {
    String? assetsDirOverride,
    Future<Uint8List> Function(String asset)? assetReader,
  }) async {
    const maxBytes = 4 * 1024 * 1024;
    final Uint8List bytes;
    if (assetReader != null) {
      bytes = await assetReader(doc.pdfAsset);
    } else {
      final file = await _ruleOriginalPdfFile(doc, assetsDirOverride);
      final handle = await file.open();
      try {
        bytes = await handle.read(maxBytes + 1);
      } finally {
        await handle.close();
      }
    }
    if (bytes.length > maxBytes) {
      throw const FormatException('校规 PDF 原件超过 4 MiB。');
    }
    _validateRulePdfHeader(bytes);
    return bytes;
  }

  Future<File> _ruleOriginalPdfFile(RuleDoc doc, String? assetsDirOverride) async {
    final dir = assetsDirOverride ?? assetsDir;
    final file = _rulesAssetFile(dir, doc.pdfAsset);
    final assetsRoot = await Directory(dir).resolveSymbolicLinks();
    final pdfRoot = await Directory(p.join(assetsRoot, 'rules', 'pdf')).resolveSymbolicLinks();
    final resolved = await file.resolveSymbolicLinks();
    if (!p.isWithin(assetsRoot, pdfRoot) || !p.isWithin(pdfRoot, resolved) ||
        p.extension(resolved).toLowerCase() != '.pdf' || !await File(resolved).exists()) {
      throw StateError('无效的校规 PDF 原件。');
    }
    return File(resolved);
  }

  void _validateRulePdfHeader(Uint8List bytes) {
    if (bytes.length < 5 || String.fromCharCodes(bytes, 0, 5) != '%PDF-') {
      throw const FormatException('无效的校规 PDF 文件头。');
    }
  }

  File _rulesAssetFile(String dir, String asset) {
    if (dir.isEmpty) throw StateError('找不到校规库资产目录。');
    const root = 'assets/rules/';
    if (!asset.startsWith(root) || asset.contains(r'\') || asset.contains(':') ||
        asset.split('/').any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException('无效的校规库资产路径。');
    }
    return File('$dir/${asset.substring('assets/'.length)}');
  }

  /// 供推免和竞赛等奖励规则计算共用默认资产库。
  Future<RulesCatalog> rulesCatalog({
    String? assetsDirOverride,
    Future<String> Function(String asset)? assetReader,
  }) {
    final library = rulesLibrary(
      assetsDirOverride: assetsDirOverride,
      assetReader: assetReader,
    );
    if (assetsDirOverride != null || assetReader != null) {
      return library.catalog();
    }
    return _repo('rulesCatalog', library.catalog);
  }

  Future<String> ruleMarkdown(
    RuleDoc doc, {
    String? assetsDirOverride,
    Future<String> Function(String asset)? assetReader,
  }) =>
      rulesLibrary(
        assetsDirOverride: assetsDirOverride,
        assetReader: assetReader,
      ).markdown(doc);

  Future<({String markdown, DocArticle article})> ruleArticle(
    RuleDoc doc, {
    String? assetsDirOverride,
    Future<String> Function(String asset)? assetReader,
  }) =>
      rulesLibrary(
        assetsDirOverride: assetsDirOverride,
        assetReader: assetReader,
      ).article(doc);

  Future<void> close() async {
    _aiDio?.close(force: true);
    _aiDio = null;
    _aiClient = null;
    _aiDio = null;
    _aiClient = null;
    _sspDio?.close(force: true);
    _libspDio?.close(force: true);
    _libspDio = null;
    _dataCenterDio?.close(force: true);
    _leaveDio?.close(force: true);
    _schoolCalendarDio?.close(force: true);
    _wxcalDio?.close(force: true);
    _wxcalDio = null;
    _chaoxingDio?.close(force: true);
    _chaoxingDio = null;
    _readCreditDio?.close(force: true);
    _readCreditDio = null;
    _cxstarDio?.close(force: true);
    _cxstarDio = null;
    _cxstarAuthDio?.close(force: true);
    _cxstarAuthDio = null;
    _tsgxsDio?.close(force: true);
    _tsgxsDio = null;
    _ticeDio?.close(force: true);
    _wxCourseDio?.close(force: true);
    _transcriptDio?.close(force: true);
    _transcriptDio = null;
    for (final session in _sessions.values) {
      session.release();
      session.dio.close(force: true);
    }
    _sessions.clear();
    _authFutures.clear();
    _authLocalDataSource = null;
    _repos.clear();
    _boxes.clear();
    _netFeeApplication = null;
    _netFeeRemoteDataSource = null;
    _netFeeWebPayDio?.close(force: true);
    _netFeeWebPayDio = null;
    _accountLocalDataSource = null;
    _accountRepository = null;
    _accountAvatars = null;
    _avatarMigration = null;
    if (identical(_current, this)) _current = null;
    await Hive.close();
  }

  // ─────────────────────────── Hive box ───────────────────────────

  final Map<String, Future<Box<String>>> _boxes = {};

  /// 打开一个 `Box<String>`（同名复用）。
  Future<Box<String>> box(String name) => _boxes.putIfAbsent(name, () async {
    try {
      return await typedBox<String>(name);
    } catch (_) {
      _boxes.remove(name);
      rethrow;
    }
  });

  /// 偏好由 Hive 管理；不在内核二次缓存 box，允许同步层重开它。
  Future<MyCampusStorage> myCampusStorage() async =>
      MyCampusStorage(await typedBox<String>(myCampusPrefsBoxName));

  Future<AlertPrefs> alertPreferences() => _alertPrefs();

  AlertStateStore desktopAlertStateStore() => AlertStateStore(
    openBox: () => typedBox<String>(alertsPrefsBoxName),
  );

  /// Uses the desktop ledger as input without recording a check or delivering it.
  /// Returns null when every alert is disabled, as in the desktop runtime.
  Future<AlertCheckResult?> previewDesktopAlerts(String account, DateTime now) async {
    final prefs = await _alertPrefs();
    if (!prefs.anyEnabled) return null;
    final state = alertStateForAccount(await desktopAlertStateStore().read(), account);
    return desktopAlertReaders(account, now).check(
      prefs: prefs, state: state, now: now,
    );
  }

  /// Run the desktop alert check and persist its account-scoped ledger without
  /// attempting platform notification delivery (the CLI has no tray adapter).
  Future<AlertCheckResult?> recordDesktopAlerts(String account, DateTime now) async {
    final result = await previewDesktopAlerts(account, now);
    if (result == null) return null;
    final state = result.state.copyWith(
      lastResult: 'CLI 检查完成：找到 ${result.notifications.length} 条候选提醒，未发送系统通知',
    );
    await desktopAlertStateStore().write(state);
    return AlertCheckResult(
      state: state,
      notifications: result.notifications,
      unavailableReadings: result.unavailableReadings,
      electricityStatus: result.electricityStatus,
      netFeeStatus: result.netFeeStatus,
      gradeStatus: result.gradeStatus,
      gradeScoreStatus: result.gradeScoreStatus,
      rankStatus: result.rankStatus,
      ticeStatus: result.ticeStatus,
      volunteerStatus: result.volunteerStatus,
    );
  }

  /// All six readers are tied to the account chosen at the start of the check.
  AlertCheckReaders desktopAlertReaders(String account, DateTime now) =>
      AlertCheckReaders(
        electricity: () async {
          final binding = await electricityBinding(account);
          if (binding == null) return ElectricityReading.unbound;
          final balance = await refreshElectricityBalance(
            account, binding, persistSnapshot: false,
          );
          return ElectricityReading(
            balance: double.tryParse(balance.balance.trim()),
            unit: balance.unit.isEmpty ? '度' : balance.unit,
            roomNo: balance.roomNo,
          );
        },
        netFee: () async {
          final guid = (await platformGuid())?.trim();
          if (guid == null || guid.isEmpty) return null;
          final value = await networkService(account).fetchAccountFor(guid, account);
          return NetFeeReading(
            startAt: value.startAt, expireAt: value.expireAt, active: value.active,
            balance: value.leftMoney, planName: value.planName,
          );
        },
        grade: () async {
          final year = (await _cachedOwnedStudentInfo(account))?.enrollYear.trim();
          if (year == null || year.isEmpty) return null; // 不猜入学年，避免误判撤回。
          final auth = await imsAuth(account: account);
          final session = (await auth.getJsessionId()).fold((_) => null, (v) => v);
          if (session == null || session.isEmpty) return null;
          // 不走 GradesRepository：其缓存是成绩页检测新增/撤回的基线。
          final source = GradesRemoteDataSource(await imsDio(account: account));
          final html = await source.fetchGradesHtml(
            jsessionId: session,
            params: GradesQueryParams(enrollYear: year, timeLimit: TimeLimit.sinceEnrollment),
          );
          final grades = GradesHtmlParser().parseHtml(html).grades;
          return GradeSnapshot(
            names: [for (final grade in grades) grade.courseName],
            scores: {for (final grade in grades) grade.courseName: grade.score},
          );
        },
        rank: () async {
          final repo = await weightedGradeRepository(account: account);
          return (await repo.getWeightedGrade(typeId: 1)).fold(
            (_) => null,
            (grade) => WeightedRankReading(
              classRank: grade.classRank, majorRank: grade.majorRank, gradeRank: grade.gradeRank,
            ),
          );
        },
        tice: () async {
          StudentInfo? info;
          try {
            info = await _cachedOwnedStudentInfo(account);
          } catch (e) {
            appLog('[alerts] 读取学籍失败（${e.runtimeType}），体测改用登录账号');
          }
          final studentId = info?.studentId.trim();
          final stuNum = studentId == null || studentId.isEmpty ? account : studentId;
          final year = int.tryParse(info?.enrollYear.trim() ?? '');
          final years = ticeQueryYears(enrollYear: year, now: now.year);
          final results = await ticeRemoteDataSource.queryYears(stuNum, years);
          final wrongStudent = results.values.any((result) {
            final returned = result.info?.stuNum.trim();
            return returned != null && returned.isNotEmpty && returned != stuNum;
          });
          if (wrongStudent) return null;
          return ticeReadingFromResults(results);
        },
        volunteer: () async {
          final repo = await volunteerHoursRepository(account);
          final activities = await repo.fetchActivities(account);
          return activities.fold<double>(0.0, (total, activity) => total + activity.hours);
        },
      );

  ChaoxingNoticePushStateStore desktopNoticePushStateStore() =>
      ChaoxingNoticePushStateStore(
        openBox: () => typedBox<String>(chaoxingPrefsBoxName),
      );

  /// Shared with the GUI notifier; Hive owns the box lifecycle for cloud restore.
  Future<Box<String>> openCalendarPrefsBox() =>
      typedBox<String>(calendarPrefsBoxName);

  Future<CalendarDisplayPrefs> calendarDisplayPrefs() async =>
      decodeCalendarDisplayPrefs(
        (await openCalendarPrefsBox()).get(calendarDisplayPrefsKey),
      );

  Future<Box<String>> openSchedulePrefsBox() =>
      typedBox<String>(schedulePrefsBoxName);

  Future<ScheduleDisplayPrefs> scheduleDisplayPrefs() async =>
      ScheduleDisplayPrefs.decode(
        (await openSchedulePrefsBox()).get(scheduleDisplayPrefsKey),
      );

  Future<Box<String>> openBottomNavPrefsBox() =>
      typedBox<String>(bottomNavPrefsBoxName);

  Future<Box<String>> openWindowBarPrefsBox() =>
      typedBox<String>(windowBarPrefsBoxName);

  Future<Box<String>> openThemePrefsBox() => typedBox<String>(themePrefsBoxName);

  Future<Box<String>> openHomePrefsBox() => box(homePrefsBoxName);

  Future<Box<String>> openHomeGridPrefsBox() =>
      typedBox<String>(homeGridPrefsBoxName);

  Future<HomeGridLayout?> savedHomeGridLayout() async =>
      homeGridLayoutFromJson((await openHomeGridPrefsBox()).get(homeGridLayoutKey));

  List<String> get homeGridServices => homeServiceTitles;

  /// Strictly validate external input before touching the saved layout.
  /// Missing services are filled by the usual directory reconciliation.
  Future<HomeGridLayout?> importHomeGridLayout(
    Object? raw, {void Function()? beforeWrite}
  ) async {
    final layout = HomeGridLayout.parseImport(raw);
    if (layout == null || !homeGridServices.toSet().containsAll(layout.allTitles)) {
      return null;
    }
    final prefs = await openHomeGridPrefsBox();
    beforeWrite?.call();
    await prefs.put(homeGridLayoutKey, homeGridLayoutJson(layout));
    return layout;
  }

  Future<void> resetHomeGridLayout({void Function()? beforeWrite}) async {
    final prefs = await openHomeGridPrefsBox();
    beforeWrite?.call();
    await prefs.delete(homeGridLayoutKey);
  }

  /// Apply an optimistic, GUI-coordinate home-grid edit through the shared domain model.
  Future<HomeGridChange> editHomeGrid({
    required int cols,
    required HomeGridLayout? expectedSavedLayout,
    required HomeGridEdit edit,
    void Function()? beforeWrite,
  }) async {
    if (cols < 1 || cols > kHomeGridMaxColumns) {
      return (status: HomeGridChangeStatus.invalid, layout: null, previous: null);
    }
    final prefs = await openHomeGridPrefsBox();
    final previous = homeGridLayoutFromJson(prefs.get(homeGridLayoutKey));
    if (previous != expectedSavedLayout) {
      return (status: HomeGridChangeStatus.conflict, layout: previous, previous: previous);
    }
    final display = HomeGridLayout.forDisplay(
      saved: previous, titles: homeGridServices, cols: cols,
    );
    final next = edit.apply(display);
    if (next == null || !next.isValid) {
      return (status: HomeGridChangeStatus.invalid, layout: null, previous: previous);
    }
    if (next == display) {
      return (status: HomeGridChangeStatus.unchanged, layout: previous, previous: previous);
    }
    if (next.tiles.any((tile) =>
        tile.cells.any((cell) => cell.y > kHomeGridMaxImportRow))) {
      return (status: HomeGridChangeStatus.invalid, layout: null, previous: previous);
    }
    beforeWrite?.call();
    await prefs.put(homeGridLayoutKey, homeGridLayoutJson(next));
    return (status: HomeGridChangeStatus.saved, layout: next, previous: previous);
  }

  Future<bool> restoreHomeGridLayout({
    required HomeGridLayout? expectedSavedLayout,
    required HomeGridLayout? previousSavedLayout,
    void Function()? beforeWrite,
  }) async {
    final prefs = await openHomeGridPrefsBox();
    final current = homeGridLayoutFromJson(prefs.get(homeGridLayoutKey));
    if (current != expectedSavedLayout) return false;
    beforeWrite?.call();
    if (previousSavedLayout == null) {
      await prefs.delete(homeGridLayoutKey);
    } else {
      await prefs.put(homeGridLayoutKey, homeGridLayoutJson(previousSavedLayout));
    }
    return true;
  }

  Future<Box<String>> openAppBackgroundPrefsBox() =>
      typedBox<String>(appBackgroundPrefsBoxName);

  Future<BackgroundPrefs> appBackgroundPrefs() async =>
      readBackgroundPrefs((await openAppBackgroundPrefsBox()).get);

  Future<({BackgroundImageFile app, BackgroundImageFile splash})>
  appBackgroundFiles() async {
    final prefs = await appBackgroundPrefs();
    return (
      app: inspectBackgroundImageFile(prefs.appImagePath),
      splash: inspectBackgroundImageFile(prefs.splashImagePath),
    );
  }

  /// Read or update the user's campus preference without exposing its Hive schema
  /// to application frontends.
  Future<({MyCampus? campus, MyCampusSource? source})>
  myCampusPreference() async => (await myCampusStorage()).read();

  Future<void> setMyCampusPreference(
    MyCampus? campus, {
    MyCampusSource source = MyCampusSource.manual,
  }) async => (await myCampusStorage()).save(campus, source);

  /// Read only the recognized campus from the same student form used by GUI.
  Future<MyCampus?> fetchMyCampusHint({required String account}) async {
    final repository = await dataCenterRepository(account: account);
    return MyCampus.fromCenterBasicInfo(
      await repository.fetchBasicInfo(account, allowMfa: false),
    );
  }

  Future<bool> fillMyCampusPreference(
    MyCampus? campus, {
    void Function()? checkActive,
  }) async {
    if (campus == null) return false;
    final storage = await myCampusStorage();
    checkActive?.call();
    return storage.fillIfEmpty(campus);
  }

  Future<PublicQueryPrefs> publicQueryPreferences() async =>
      decodePublicQueryPrefs(
        (await box(publicQueryPrefsBoxName)).get(publicQueryPrefsKey),
      );

  /// 打开**账号级** box（`<base>_<账号>`，含历史无账号 key 的惰性认领）。
  ///
  /// 与 GUI 的 `openAccountScopedBox` 是**同一个实现**（`core/storage/account_scoped_box.dart`），
  /// 只是这里按 box 名缓存，避免每条命令都重走一遍迁移检查。
  Future<Box<String>> accountBox(String base, {String? account}) async {
    final acct = account ?? await resolveAccount();
    final name = accountScopedBoxName(base, acct.isEmpty ? null : acct);
    return _boxes.putIfAbsent(
      name,
      () => openAccountScopedBox(base, acct.isEmpty ? null : acct),
    );
  }

  /// 账本按账号隔离；已登录与未登录的 GUI 账本不会混用。
  Future<AaStore> aaStore(String account) async =>
      AaStore(await accountBox(aaBoxName, account: account));

  Future<AaApplication> aaApplication(String account) async =>
      AaApplication(await aaStore(account));

  /// Read the account-scoped ledger through the application kernel.
  /// Frontends may project this value, but must not reach into its storage
  /// adapter.
  Future<AaData> aaLedger(String account) async =>
      (await aaApplication(account)).readLedger();

  /// GUI and CLI share the same account-scoped AA directory workflows.
  /// The GUI may supply its account-keyed roster cache; CLI reads on demand.
  Future<AaDirectoryApplication> aaDirectoryApplication(
    String account, {
    Future<List<DzjPeer>> Function(String, DzjPeerDimension)? loadPeers,
  }) async {
    return AaDirectoryApplication(
      ledger: await aaApplication(account),
      loadPeers: (dimension) =>
          (loadPeers ?? dataCenterPeers)(account, dimension),
      loadSelfInfo: () => aaSelfInfo(account),
    );
  }

  /// Read the profile fields used by AA from local account/student caches only.
  Future<AaSelfInfo> aaSelfInfo(String account) async {
    var name = (await savedAccount(account))?.displayName.trim() ?? '';
    var studentNo = '';
    var className = '';
    try {
      final repository = await studentInfoRepository(account: account);
      final info = repository.getCachedStudentInfo().fold(
        (_) => null,
        (i) => i,
      );
      if (info != null) {
        if (name.isEmpty) name = info.name.trim();
        className = info.className.trim();
        studentNo = aaStudentNoOf(
          studentId: info.studentId,
          userId: info.userId,
          account: account,
        );
      }
    } catch (_) {}
    return (name: name, studentNo: studentNo, className: className);
  }

  /// The same local AI profiles/preferences viewed by the GUI settings page.
  Future<AiSettings> aiSettings() async {
    final settingsBox = await openAiSettingsBox();
    return decodeAiSettings(settingsBox.get(aiSettingsStorageKey));
  }

  Future<Box<String>> openAiSettingsBox() => box(aiSettingsBoxName);

  /// Read saved GUI chat messages without assembling a model client or tools.
  Future<List<AiChatMessage>> aiChatHistory(String account) async =>
      loadAiChat(account, openedBox: await box(aiChatBoxName));

  Future<void> clearAiChatHistory(String account) async =>
      clearAiChat(account, openedBox: await box(aiChatBoxName));

  Future<void> appendAiChatHistory(String account, List<AiChatMessage> turn) async =>
      appendAiChat(account, turn, openedBox: await box(aiChatBoxName));

  /// Read and apply one synchronous domain mutation against the stored settings.
  Future<AiSettings> updateAiSettings(
    AiSettings Function(AiSettings) apply,
  ) async {
    final settingsBox = await openAiSettingsBox();
    final current = decodeAiSettings(settingsBox.get(aiSettingsStorageKey));
    final next = apply(current);
    if (!identical(next, current)) {
      await settingsBox.put(aiSettingsStorageKey, encodeAiSettings(next));
    }
    return next;
  }

  Dio? _aiDio;
  AiClient? _aiClient;

  /// Standalone AI endpoint transport: never carries campus-auth cookies.
  Dio get aiDio => _aiDio ??= createAiDio();

  AiClient get aiClient => _aiClient ??= AiClient(aiDio);

  /// Only transmits the selected image to the configured AI endpoint.
  Future<MaterialScanResult> scanMaterial(
    Uint8List bytes, {
    required AiConfig config,
    AiClient? client,
  }) => scanMaterialImage(
    client: client ?? aiClient,
    config: config,
    imageBytes: bytes,
  );

  /// Same offline PDF export used by the materials page and the CLI.
  Future<Uint8List> buildMaterialsPdf(List<Uint8List> images) =>
      imagesToPdf(images);

  /// Preserve the GUI provider's test/adapter seam while using the kernel's
  /// singleton client whenever the kernel-owned Dio is supplied.
  AiClient aiClientFor(Dio dio) {
    if (_aiDio != null && identical(dio, _aiDio)) {
      return _aiClient ??= AiClient(dio);
    }
    return AiClient(dio);
  }

  /// Activate one existing profile; unknown ids do not mutate stored settings.
  Future<bool> activateAiProfile(String id) async {
    var changed = false;
    await updateAiSettings((settings) {
      final next = settings.activate(id);
      changed = next.activeId != settings.activeId;
      return changed ? next : settings;
    });
    return changed;
  }

  Future<AlertPrefs> _alertPrefs() async {
    final raw = (await box(alertsPrefsBoxName)).get(alertsPrefsKey);
    if (raw == null || raw.isEmpty) return const AlertPrefs();
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic>
          ? AlertPrefs.fromJson(decoded)
          : const AlertPrefs();
    } catch (_) {
      return const AlertPrefs();
    }
  }

  Future<ChaoxingNoticePushConfig> chaoxingNoticePushConfig() async {
    final raw = (await box(
      chaoxingPrefsBoxName,
    )).get(chaoxingNoticePushPrefsKey);
    if (raw == null || raw.isEmpty) return const ChaoxingNoticePushConfig();
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic>
          ? ChaoxingNoticePushConfig.fromJson(decoded)
          : const ChaoxingNoticePushConfig();
    } catch (_) {
      return const ChaoxingNoticePushConfig();
    }
  }

  Future<void> _saveAlertPrefs(AlertPrefs prefs) async {
    await (await box(
      alertsPrefsBoxName,
    )).put(alertsPrefsKey, jsonEncode(prefs.toJson()));
  }

  Future<void> _saveChaoxingNoticePushConfig(
    ChaoxingNoticePushConfig config,
  ) async {
    await (await box(
      chaoxingPrefsBoxName,
    )).put(chaoxingNoticePushPrefsKey, jsonEncode(config.toJson()));
  }

  Future<HomeworkDeadlinePrefs> homeworkDeadlinePrefs() async =>
      HomeworkDeadlinePrefs.decode(
        (await box(homeworkDeadlinePrefsBoxName)).get(homeworkDeadlinePrefsKey),
      );

  Future<CampusMapStyleKind?> _readCampusMapStyle() async =>
      CampusMapStyleKind.fromName((await box(campusMapPreferencesBoxName))
          .get(campusMapStylePreferenceKey));

  /// Resolve the persisted map preference without inferring OS brightness.
  Future<({CampusMapDisplayStyle display, String themeMode})> campusMapDisplay({
    CampusMapStyleKind? systemBrightness,
  }) async {
    final theme = await openThemePrefsBox();
    final themeMode = storedThemeModeName(theme.get(themeModePrefsKey));
    return (
      display: CampusMapDisplayStyle(
        manual: await _readCampusMapStyle(),
        appTheme: CampusMapStyleKind.fromName(themeMode) ?? systemBrightness,
      ),
      themeMode: themeMode,
    );
  }

  /// Snapshot of shared preferences. Secrets and endpoint paths are excluded.
  Future<Map<String, Object?>> appSettingsSnapshot() async {
    final theme = await openThemePrefsBox();
    final background = await appBackgroundPrefs();
    final windowBar = readWindowBarPrefs((await openWindowBarPrefsBox()).get);
    final home = readHomeLayoutPrefs((await openHomePrefsBox()).get);
    final campus = MyCampusStorage(await box(myCampusPrefsBoxName)).read();
    final campusMapStyle = await _readCampusMapStyle();
    final publicQueryPrefs = await publicQueryPreferences();
    final schedulePrefs = await openSchedulePrefsBox();
    final scheduleDisplay = await scheduleDisplayPrefs();
    final classReminder = ClassReminderPrefs.decode(
      schedulePrefs.get(classReminderPrefsKey),
    );
    final bottomNav = BottomNavConfig.decode(
      (await openBottomNavPrefsBox()).get(bottomNavItemsKey),
    );
    List<Map<String, String>> bottomNavOptions(
      Iterable<BottomNavDestination> destinations,
    ) => [for (final d in destinations) {'id': d.id, 'label': d.label}];
    final allBottomNavOptions = bottomNavOptions(kBottomNavDestinations);
    final homeworkDeadline = await homeworkDeadlinePrefs();
    final ai = await aiSettings();
    final active = ai.active;
    final alerts = await _alertPrefs();
    final expiryPicker = netFeeManualExpiryPicker(
      now: DateTime.now(),
      saved: alerts.safeManualExpireOn,
    );
    final chaoxingPush = await chaoxingNoticePushConfig();
    final tsgxsAnswerMode = await libraryEducationAnswerMode();
    final calendarDisplay = await calendarDisplayPrefs();
    final activeUri = active == null ? null : Uri.tryParse(active.baseUrl);
    return {
      'themeMode': storedThemeModeName(theme.get(themeModePrefsKey)),
      'themeAccent': storedThemeAccentName(theme.get(themeAccentPrefsKey)),
      'themeModeOptions': const ['system', 'light', 'dark'],
      'themeAccentOptions': kThemeAccentNames,
      'themeModeOptionDetails': themeModeOptionDetails,
      'themeAccentOptionDetails': themeAccentOptionDetails,
      // The snapshot also feeds AI tools. Do not include local file paths.
      'background': {
        'hasAppImage': background.hasAppImage,
        'hasSplashImage': background.hasSplashImage,
        'overlayAlpha': background.overlayAlpha,
        'lightOverlayAlpha': background.overlayAlphaFor(dark: false),
        'darkOverlayAlpha': background.overlayAlphaFor(dark: true),
        'blur': background.blur,
      },
      'backgroundOptions': {
        'enabledInSettings': background.hasAnyImage,
        'overlayAlpha': {
          'min': kAppBackgroundOverlayMin,
          'max': kAppBackgroundOverlayMax,
          'step': kAppBackgroundOverlayStep,
          'defaultLight': kAppBackgroundOverlayDefaultLight,
          'defaultDark': kAppBackgroundOverlayDefaultDark,
        },
        'blur': {
          'min': 0,
          'max': kGlassBlurMax,
          'step': kGlassBlurStep,
          'default': kBackgroundBlurDefault,
        },
      },
      'windowBar': {
        'buttonsStyle': windowBar.style.name,
        'swapSides': windowBar.swapSides,
        'buttonsOnLeft': windowButtonsOnLeft(
          style: windowBar.style,
          swapSides: windowBar.swapSides,
        ),
        'closeToTray': windowBar.closeToTray,
      },
      'windowBarOptions': [
        for (final style in WindowButtonsStyle.values)
          {
            'id': style.name,
            'label': windowButtonsStyleLabel(style),
            'description': windowButtonsStyleDescription(style),
            'defaultButtonsOnLeft': windowButtonsOnLeft(
              style: style,
              swapSides: false,
            ),
          },
      ],
      'homeLayout': home.layout.name,
      'homeLayoutOptions': [
        for (final layout in HomeLayout.values)
          {
            'id': layout.name,
            'label': layout.label,
            'description': layout.description,
          },
      ],
      'homeAppearance': {
        'sidebarSide': home.sidebarSide.name,
        'autoCollapseSidebar': home.autoCollapseSidebar,
        'cardStyle': home.cardStyle.name,
        'cardGap': home.cardGap,
        'cardRadius': home.cardRadius,
        'sidebarCardShadow': home.sidebarCardShadow,
        'contentCardShadow': home.contentCardShadow,
        'sidebarCardGlass': home.sidebarCardGlass,
        'contentCardGlass': home.contentCardGlass,
        'cardGlassBlur': home.cardGlassBlur,
      },
      'homeAppearanceOptions': {
        'sidebarLayout': {
          'desktopMinWidth': homeSidebarMinWidth,
          'description': homeSidebarApplicabilityDescription,
        },
        'sidebarSide': {
          'visibleInSettings': home.layout.showsSidebarSettings,
          'choices': [
            for (final side in HomeSidebarSide.values)
              {
                'id': side.name,
                'label': side.label,
                'description': side.description,
                'mobilePresentation':
                    homeSidebarAsOverlay(side: side, desktop: false)
                        ? 'drawer'
                        : 'inline',
              },
          ],
        },
        'autoCollapseSidebar': {
          'visibleInSettings': home.layout.showsSidebarSettings,
          'desktopWidthLessThan': homeSidebarAutoCollapseWidth,
          'description': homeSidebarAutoCollapseDescription,
        },
        'cardStyle': [
          for (final style in HomeCardStyle.values)
            {'id': style.name, 'label': style.label, 'description': style.description},
        ],
        'cardGap': {
          'stops': kCardGapStops,
          'default': kCardGapDefault,
          'enabledInSettings': home.cardStyle.anyCard,
        },
        'cardRadius': {
          'stops': kCardRadiusStops,
          'default': kCardRadiusDefault,
          'enabledInSettings': home.cardStyle.anyCard,
        },
        'cardGlassBlur': {
          'min': 0,
          'max': kGlassBlurMax,
          'step': kGlassBlurStep,
          'default': kCardGlassBlurDefault,
          'enabledInSettings': canAdjustHomeCardGlassBlur(
            sidebar: home.sidebarCardGlass,
            content: home.contentCardGlass,
          ),
        },
      },
      'myCampus': campus.campus?.name,
      'myCampusSource': campus.source?.name,
      'myCampusOptions': [
        for (final option in MyCampus.values)
          {'id': option.name, 'label': option.label, 'hint': option.preferenceHint},
        {'id': myCampusClearId, 'label': myCampusClearLabel, 'hint': null},
      ],
      'campusEffects': CampusPreferenceEffects(campus.campus).toJson(),
      'campusMapStyle': campusMapStyle?.name,
      'campusMapStyleOptions': [
        {'id': campusMapFollowThemeId, 'label': campusMapFollowThemeLabel},
        for (final kind in CampusMapStyleKind.values)
          {'id': kind.name, 'label': kind.label, 'hint': kind.hint},
      ],
      'publicQueryDefaultBuilding': publicQueryPrefs.building?.toJson(),
      'scheduleDisplay': scheduleDisplay.toJson(),
      'classReminder': classReminder.toJson(),
      'classReminderOptions': [
        for (final minutes in classReminderLeadOptions)
          {'minutes': minutes, 'label': classReminderLeadLabel(minutes)},
      ],
      'bottomNav': bottomNav.toJson(),
      'bottomNavAvailability': {
        'status': bottomNavAvailability.name,
        'description': bottomNavAvailability.description,
      },
      'bottomNavOptions': allBottomNavOptions,
      'bottomNavOptionsBySlot': {
        'center': bottomNavOptions(bottomNavCenterOptions),
        for (final side in BottomNavSide.values) side.name: allBottomNavOptions,
      },
      'bottomNavMaxItems': kBottomNavMaxItems,
      'calendarDisplay': calendarDisplay.toJson(),
      'homeworkDeadline': homeworkDeadline.toJson(),
      'homeworkDeadlineOptions': {
        'thresholdDays': {
          'min': kHomeworkDeadlineMinDays,
          'max': kHomeworkDeadlineMaxDays,
        },
        'formats': [
          for (final format in HomeworkDeadlineFormat.values)
            {'id': format.name, 'label': format.label},
        ],
      },
      'alerts': alerts.toJson(),
      'alertsAnyEnabled': alerts.anyEnabled,
      'alertOptions': {
        'electricityModes': [
          for (final mode in ElectricityAlertMode.values)
            {'id': mode.key, 'label': mode.label},
        ],
        'electricityThresholds': kAlertElectricityThresholds,
        'electricityDaysThresholds': kAlertElectricityDays,
        'netFeeDays': kAlertNetFeeDays,
        'netFeeManualExpiryPicker': {
          'firstDate': alertDateKey(expiryPicker.firstDate),
          'lastDate': alertDateKey(expiryPicker.lastDate),
          'initialDate': alertDateKey(expiryPicker.initialDate),
        },
      },
      'chaoxingNoticePush': chaoxingPush.toJson(),
      'chaoxingNoticePushOptions': [
        for (final minutes in chaoxingNoticePushIntervals)
          {'minutes': minutes, 'label': chaoxingNoticePushIntervalLabel(minutes)},
      ],
      'libraryEducationAnswerMode': tsgxsAnswerMode.name,
      'libraryEducationAnswerModeOptions': [
        for (final mode in TsgxsAnswerMode.values)
          {'id': mode.name, 'label': mode.label, 'description': mode.hint},
      ],
      'ai': {
        'floatingBall': ai.floatingBall,
        'maxToolRounds': ai.maxToolRounds,
        'activeProfile': active == null
            ? null
            : {
                'name': active.name,
                'model': active.model,
                'endpointOrigin': activeUri == null || activeUri.host.isEmpty
                    ? null
                    : '${activeUri.scheme}://${activeUri.host}${activeUri.hasPort ? ':${activeUri.port}' : ''}',
                'apiKeyConfigured': active.apiKey.trim().isNotEmpty,
              },
      },
    };
  }

  /// Updates a supported setting shared with the GUI.
  /// Values are validated here so other frontends cannot persist unsupported states.
  Future<bool> updateAppSetting(String key, String value) async {
    switch (key) {
      case 'campus_map_style':
        final prefs = await box(campusMapPreferencesBoxName);
        if (value == campusMapFollowThemeId) {
          await prefs.delete(campusMapStylePreferenceKey);
          return true;
        }
        final kind = CampusMapStyleKind.fromName(value);
        if (kind == null) return false;
        await prefs.put(campusMapStylePreferenceKey, kind.name);
        return true;
      case 'theme_mode':
        if (!kThemeModeNames.contains(value)) return false;
        await (await openThemePrefsBox()).put(themeModePrefsKey, value);
        return true;
      case 'theme_accent':
        if (!kThemeAccentNames.contains(value)) return false;
        await (await openThemePrefsBox()).put(themeAccentPrefsKey, value);
        return true;
      case 'background_app_image':
      case 'background_splash_image':
        final storageKey = key == 'background_app_image'
            ? backgroundAppImageKey
            : backgroundSplashImageKey;
        if (value == 'none') {
          await (await openAppBackgroundPrefsBox()).delete(storageKey);
          return true;
        }
        final path = parseBackgroundImagePath(value);
        if (path == null) return false;
        final file = File(path).absolute;
        if (!await file.exists()) return false;
        await (await openAppBackgroundPrefsBox()).put(storageKey, file.path);
        return true;
      case 'background_overlay_alpha':
        if (value == 'default') {
          await (await openAppBackgroundPrefsBox()).delete(backgroundOverlayAlphaKey);
          return true;
        }
        final alpha = double.tryParse(value);
        if (alpha == null || !alpha.isFinite ||
            alpha < kAppBackgroundOverlayMin || alpha > kAppBackgroundOverlayMax) {
          return false;
        }
        await (await openAppBackgroundPrefsBox()).put(
          backgroundOverlayAlphaKey, formatBackgroundOverlayAlpha(alpha),
        );
        return true;
      case 'background_blur':
        final blur = int.tryParse(value, radix: 10);
        if (blur == null || blur < 0 || blur > kGlassBlurMax) return false;
        await (await openAppBackgroundPrefsBox()).put(
          backgroundBlurKey, formatGlassBlur(blur.toDouble()),
        );
        return true;
      case 'window_buttons_style':
        final style = windowButtonsStyleFromName(value);
        if (style == null) return false;
        await (await openWindowBarPrefsBox()).put(windowButtonsStyleKey, style.name);
        return true;
      case 'window_swap_sides':
      case 'window_close_to_tray':
        final enabled = _parseBool(value);
        if (enabled == null) return false;
        final storageKey = key == 'window_swap_sides'
            ? windowSwapSidesKey
            : windowCloseToTrayKey;
        await (await openWindowBarPrefsBox()).put(storageKey, enabled.toString());
        return true;
      case 'home_layout':
        return _setHomePref(homeLayoutPrefsKey,
            HomeLayout.values.any((item) => item.name == value) ? value : null);
      case 'home_sidebar_side':
        return _setHomePref(homeSidebarSideKey,
            HomeSidebarSide.values.any((item) => item.name == value) ? value : null);
      case 'home_card_style':
        return _setHomePref(homeCardStyleKey,
            HomeCardStyle.values.any((item) => item.name == value) ? value : null);
      case 'home_card_gap':
        return _setHomePref(homeCardGapKey,
            _homeSliderValue(value, kCardGapMin, kCardGapMax, formatCardGap));
      case 'home_card_radius':
        return _setHomePref(homeCardRadiusKey,
            _homeSliderValue(value, kCardRadiusMin, kCardRadiusMax, formatCardRadius));
      case 'home_card_glass_blur':
        return _setHomePref(homeCardGlassBlurKey,
            _homeSliderValue(value, 0, kGlassBlurMax, formatGlassBlur));
      case 'home_auto_collapse_sidebar':
        return _setHomePref(homeAutoCollapseSidebarKey, _parseBool(value)?.toString());
      case 'home_sidebar_card_shadow':
        return _setHomePref(homeSidebarCardShadowKey, _parseBool(value)?.toString());
      case 'home_content_card_shadow':
        return _setHomePref(homeContentCardShadowKey, _parseBool(value)?.toString());
      case 'home_sidebar_card_glass':
        return _setHomePref(homeSidebarCardGlassKey, _parseBool(value)?.toString());
      case 'home_content_card_glass':
        return _setHomePref(homeContentCardGlassKey, _parseBool(value)?.toString());
      case 'my_campus':
        final campus = MyCampus.fromName(value);
        if (campus == null && value != myCampusClearId) return false;
        await setMyCampusPreference(campus);
        return true;
      case 'public_query_default_building':
        PublicQueryBuilding? building;
        if (value != 'none') {
          building = parsePublicQueryBuildingInput(value);
          if (building == null) return false;
        }
        await saveDefaultPublicQueryBuilding(building);
        return true;
      case 'schedule_show_saturday':
      case 'schedule_show_sunday':
      case 'schedule_show_grid_lines':
        final enabled = _parseBool(value);
        if (enabled == null) return false;
        final prefsBox = await openSchedulePrefsBox();
        final prefs = ScheduleDisplayPrefs.decode(
          prefsBox.get(scheduleDisplayPrefsKey),
        );
        final next = prefs.copyWith(
          showSaturday: key == 'schedule_show_saturday' ? enabled : null,
          showSunday: key == 'schedule_show_sunday' ? enabled : null,
          showGridLines: key == 'schedule_show_grid_lines' ? enabled : null,
        );
        await prefsBox.put(scheduleDisplayPrefsKey, next.encode());
        return true;
      case 'class_reminder_enabled':
      case 'class_reminder_lead_minutes':
        final isToggle = key == 'class_reminder_enabled';
        final enabled = isToggle ? _parseBool(value) : null;
        final lead = isToggle ? null : int.tryParse(value);
        if (isToggle ? enabled == null : !classReminderLeadOptions.contains(lead)) {
          return false;
        }
        final prefsBox = await openSchedulePrefsBox();
        final prefs = ClassReminderPrefs.decode(
          prefsBox.get(classReminderPrefsKey),
        );
        final next = prefs.copyWith(enabled: enabled, leadMinutes: lead);
        await prefsBox.put(classReminderPrefsKey, jsonEncode(next.toJson()));
        return true;
      case 'bottom_nav_items':
      case 'bottom_nav_left':
      case 'bottom_nav_right':
        final isCenter = key == 'bottom_nav_items';
        final clear = value == 'none';
        final items = clear ? const <String>[] : value.split(',');
        bool validId(String id) => bottomNavDestinationById(id) != null;
        if (isCenter) {
          if (items.length > kBottomNavMaxItems ||
              items.toSet().length != items.length ||
              !items.every(validId)) {
            return false;
          }
        } else if (!clear && !validId(value)) {
          return false;
        }
        final prefsBox = await openBottomNavPrefsBox();
        final prefs = BottomNavConfig.decode(prefsBox.get(bottomNavItemsKey));
        if (isCenter) {
          final candidates = bottomNavCenterOptions
              .map((item) => item.id)
              .toSet();
          // The GUI can reorder saved legacy entries but cannot add new ones.
          if (items.any(
            (id) => !candidates.contains(id) && !prefs.items.contains(id),
          )) {
            return false;
          }
        }
        final side = clear ? null : value;
        final next = switch (key) {
          'bottom_nav_items' => prefs.copyWith(items: items),
          'bottom_nav_left' => prefs.copyWith(left: side),
          _ => prefs.copyWith(right: side),
        };
        await prefsBox.put(bottomNavItemsKey, next.encode());
        return true;
      case 'homework_deadline_threshold_days':
      case 'homework_deadline_before_threshold':
      case 'homework_deadline_after_threshold':
        final int? days;
        final HomeworkDeadlineFormat? format;
        if (key == 'homework_deadline_threshold_days') {
          days = int.tryParse(value);
          if (days == null ||
              days < kHomeworkDeadlineMinDays ||
              days > kHomeworkDeadlineMaxDays) {
            return false;
          }
          format = null;
        } else {
          days = null;
          format = HomeworkDeadlineFormat.tryParse(value);
          if (format == null) return false;
        }
        final prefsBox = await box(homeworkDeadlinePrefsBoxName);
        final prefs = HomeworkDeadlinePrefs.decode(
          prefsBox.get(homeworkDeadlinePrefsKey),
        );
        final next = prefs.copyWith(
          thresholdDays: days,
          beforeThreshold: key == 'homework_deadline_before_threshold'
              ? format
              : null,
          afterThreshold: key == 'homework_deadline_after_threshold'
              ? format
              : null,
        );
        await prefsBox.put(homeworkDeadlinePrefsKey, next.encode());
        return true;
      case 'calendar_badge_style':
      case 'calendar_always_show_military':
      case 'calendar_filter_by_category':
        final style = key == 'calendar_badge_style'
            ? CalendarBadgeStyle.tryParse(value)
            : null;
        final enabled = key == 'calendar_badge_style' ? null : _parseBool(value);
        if (style == null && enabled == null) return false;
        final prefsBox = await openCalendarPrefsBox();
        final prefs = decodeCalendarDisplayPrefs(
          prefsBox.get(calendarDisplayPrefsKey),
        );
        final next = prefs.copyWith(
          badgeStyle: style,
          alwaysShowMilitary: key == 'calendar_always_show_military' ? enabled : null,
          filterByCategory: key == 'calendar_filter_by_category' ? enabled : null,
        );
        await prefsBox.put(calendarDisplayPrefsKey, jsonEncode(next.toJson()));
        return true;
      case 'ai_floating_ball':
        final enabled = switch (value.toLowerCase()) {
          'true' => true,
          'false' => false,
          _ => null,
        };
        if (enabled == null) return false;
        await updateAiSettings((settings) => settings.copyWith(floatingBall: enabled));
        return true;
      case 'ai_max_tool_rounds':
        final rounds = int.tryParse(value);
        if (rounds == null ||
            rounds < kAiMinToolRounds ||
            rounds > kAiMaxToolRoundsLimit) {
          return false;
        }
        await updateAiSettings((settings) => settings.copyWith(maxToolRounds: rounds));
        return true;
      case 'alerts_electricity_enabled':
      case 'alerts_net_fee_enabled':
      case 'alerts_grade_enabled':
      case 'alerts_grade_score_enabled':
      case 'alerts_rank_enabled':
      case 'alerts_tice_enabled':
      case 'alerts_volunteer_enabled':
        final enabled = _parseBool(value);
        if (enabled == null) return false;
        final prefs = await _alertPrefs();
        final next = switch (key) {
          'alerts_electricity_enabled' => prefs.copyWith(
            electricityEnabled: enabled,
          ),
          'alerts_net_fee_enabled' => prefs.copyWith(netFeeEnabled: enabled),
          'alerts_grade_enabled' => prefs.copyWith(gradeEnabled: enabled),
          'alerts_grade_score_enabled' => prefs.copyWith(
            gradeScoreEnabled: enabled,
          ),
          'alerts_rank_enabled' => prefs.copyWith(rankEnabled: enabled),
          'alerts_tice_enabled' => prefs.copyWith(ticeEnabled: enabled),
          _ => prefs.copyWith(volunteerEnabled: enabled),
        };
        await _saveAlertPrefs(next);
        return true;
      case 'alerts_electricity_mode':
        final mode = ElectricityAlertMode.values.where(
          (item) => item.key == value,
        );
        if (mode.isEmpty) return false;
        await _saveAlertPrefs(
          (await _alertPrefs()).copyWith(electricityMode: mode.first),
        );
        return true;
      case 'alerts_electricity_threshold':
        final threshold = double.tryParse(value);
        if (threshold == null ||
            !threshold.isFinite ||
            threshold < 0.1 ||
            threshold > 100000)
          return false;
        await _saveAlertPrefs(
          (await _alertPrefs()).copyWith(electricityThreshold: threshold),
        );
        return true;
      case 'alerts_electricity_days_threshold':
        final days = double.tryParse(value);
        if (days == null || !days.isFinite || days < 0.5 || days > 60)
          return false;
        await _saveAlertPrefs(
          (await _alertPrefs()).copyWith(electricityDaysThreshold: days),
        );
        return true;
      case 'alerts_net_fee_days':
        final days = int.tryParse(value);
        if (days == null || !kAlertNetFeeDays.contains(days)) return false;
        await _saveAlertPrefs((await _alertPrefs()).copyWith(netFeeDays: days));
        return true;
      case 'alerts_net_fee_manual_expire_on':
        final prefs = await _alertPrefs();
        if (value == 'none') {
          await _saveAlertPrefs(prefs.copyWith(clearManualExpire: true));
          return true;
        }
        final date = DateTime.tryParse(value);
        if (date == null || alertDateKey(date) != value) return false;
        await _saveAlertPrefs(prefs.copyWith(netFeeManualExpireOn: date));
        return true;
      case 'chaoxing_notice_push_enabled':
        final enabled = _parseBool(value);
        if (enabled == null) return false;
        final config = (await chaoxingNoticePushConfig()).copyWith(
          enabled: enabled,
        );
        await _saveChaoxingNoticePushConfig(config);
        return true;
      case 'chaoxing_notice_push_interval_minutes':
        final minutes = int.tryParse(value);
        if (minutes == null || !chaoxingNoticePushIntervals.contains(minutes))
          return false;
        final config = (await chaoxingNoticePushConfig()).copyWith(
          intervalMinutes: minutes,
        );
        await _saveChaoxingNoticePushConfig(config);
        return true;
      case 'library_edu_answer_mode':
        final mode = TsgxsAnswerMode.fromName(value);
        if (mode == null) return false;
        await (await box(tsgxsPrefsBoxName)).put(tsgxsAnswerModeKey, mode.name);
        return true;
    }
    return false;
  }

  static const _appSettingResetDefaults = <String, double?>{
    'background_overlay_alpha': null, // Clear the override for both themes.
    'background_blur': kBackgroundBlurDefault,
    'home_card_gap': kCardGapDefault,
    'home_card_radius': kCardRadiusDefault,
    'home_card_glass_blur': kCardGlassBlurDefault,
  };

  static bool canResetAppSetting(String key) =>
      _appSettingResetDefaults.containsKey(key);

  /// Restores one explicitly supported GUI display preference to its default.
  Future<bool> resetAppSetting(String key) async {
    if (!canResetAppSetting(key)) return false;
    final value = _appSettingResetDefaults[key];
    return updateAppSetting(key, value?.round().toString() ?? 'default');
  }

  Future<bool> _setHomePref(String key, String? value) async {
    if (value == null) return false;
    await (await openHomePrefsBox()).put(key, value);
    return true;
  }

  String? _homeSliderValue(
    String value, double min, double max, String Function(double) format,
  ) {
    final steps = int.tryParse(value, radix: 10);
    if (steps == null || steps < min || steps > max) return null;
    return format(steps.toDouble());
  }

  bool? _parseBool(String value) => switch (value.toLowerCase()) {
    'true' => true,
    'false' => false,
    _ => null,
  };

  Future<ChaoxingStore> chaoxingStore(String account) async =>
      ChaoxingStore(await accountBox(kChaoxingBoxName, account: account));

  /// 清除本机快照，以及当前进程中同一账号已存在的学习通会话。
  /// 不为清除新建仓库，不触碰统一认证凭据。
  Future<void> clearChaoxingCache(String account, {void Function()? beforeWrite}) async {
    final acct = account.trim();
    if (acct.isEmpty) throw ArgumentError.value(account, 'account', '不能为空');
    final store = await chaoxingStore(acct);
    beforeWrite?.call();
    await store.clear();
    final existing = _repos[_chaoxingRepositoryKey(acct)];
    if (existing == null) return;
    // A failed assembly never established a session and does not undo the delete.
    final repository = await existing.then<ChaoxingRepository?>(
      (value) => value as ChaoxingRepository,
      onError: (Object _, StackTrace _) => null,
    );
    repository?.invalidateSession();
  }

  Dio? _readCreditDio;

  /// GUI provider 与 CLI 共用阅读学分仓库、会话存储和统一认证续期链。
  Dio get readCreditDio => _readCreditDio ??= createAppDio(
    baseUrl: ReadCreditAuthRemoteDataSource.origin,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    followRedirects: false,
    userAgent: deviceProfile.userAgent,
    headers: {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,'
          'image/avif,image/webp,image/apng,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    },
  );

  Future<ReadCreditRepository> readCreditRepository({required String account}) {
    final acct = account.trim();
    if (acct.isEmpty) throw ArgumentError.value(account, 'account', '不能为空');
    return _repo('readCredit@$acct', () async {
      final dio = readCreditDio;
      final auth = ReadCreditAuthRepository(
        localDataSource: ReadCreditAuthLocalDataSource(
          await box(ReadCreditAuthLocalDataSource.boxName),
        ),
        remoteDataSource: ReadCreditAuthRemoteDataSource(dio),
        authRepository: await authRepository(account: acct),
      );
      return ReadCreditRepository(
        auth: auth,
        api: ReadCreditApiRemoteDataSource(dio),
      );
    });
  }

  Dio? _cxstarDio;
  Dio get cxstarDio => _cxstarDio ??= createAppDio(
    baseUrl: 'https://m.cxstar.com',
    userAgent: deviceProfile.userAgent,
    headers: {
      'Referer': 'https://m.cxstar.com/',
      'Accept': 'application/json, text/plain, */*',
    },
  );

  Dio? _cxstarAuthDio;
  Dio get cxstarAuthDio => _cxstarAuthDio ??= createAppDio(
    baseUrl: CxstarAuthRemoteDataSource.origin,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    followRedirects: false,
    userAgent: deviceProfile.userAgent,
    headers: {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    },
  );

  CxstarRemoteDataSource get cxstarDataSource => CxstarRemoteDataSource(cxstarDio);

  CxstarBookshelf cxstarBookshelf(CxstarReaderContext session) =>
      CxstarBookshelf(cxstarDataSource, session);

  CxstarReaderRemoteDataSource get cxstarReaderDataSource =>
      CxstarReaderRemoteDataSource(cxstarDio);

  Future<CxstarAuthLocalDataSource> _cxstarAuthLocal() async =>
      CxstarAuthLocalDataSource(await box(CxstarAuthLocalDataSource.boxName));

  Future<bool> cxstarManualTokenConfigured() async =>
      (await _cxstarAuthLocal()).manualToken != null;

  Future<void> setCxstarManualToken(String? token) async =>
      (await _cxstarAuthLocal()).setManualToken(token);

  /// Rebuilds only the selected account's personal session; never returns credentials.
  Future<void> renewCxstarSession({
    required String account,
    bool allowMfa = true,
  }) async {
    final acct = account.trim();
    if (acct.isEmpty || await savedAccount(acct) == null) {
      throw KernelAuthError('请先登录后再获取畅想之星个人会话。');
    }
    try {
      final auth = await _cxstarAuthRepository(account: acct);
      await auth.refreshSessionToken(acct, allowMfa: allowMfa);
    } catch (_) {
      // The exchange can fail with a URL or token in the underlying exception.
      throw KernelAuthError('无法重建畅想之星个人会话，请确认校园网络或重新登录。');
    }
  }

  Future<CxstarAuthRepository> _cxstarAuthRepository({required String account}) async =>
      CxstarAuthRepository(
        localDataSource: await _cxstarAuthLocal(),
        remoteDataSource: CxstarAuthRemoteDataSource(cxstarAuthDio),
        authRepository: await authRepository(account: account),
      );

  /// Bookshelf and reader both require a personal session, unlike the overview.
  Future<CxstarReaderContext> cxstarReaderContext({
    required String account,
    bool allowManualToken = true,
  }) async {
    final acct = account.trim();
    final data = cxstarDataSource;

    Future<CxstarReaderContext?> tryToken(String? token) async {
      if (token == null) return null;
      try {
        final user = await data.fetchUser(token);
        if (!user.isSharedIpAccount) {
          return CxstarReaderContext(
            token: token,
            pinst: user.schoolId.isEmpty ? cxstarJxufePinst : user.schoolId,
          );
        }
      } on CxstarApiException {
        // Try the next personal session source without disclosing credentials.
      }
      return null;
    }

    if (acct.isNotEmpty) {
      try {
        final auth = await _cxstarAuthRepository(account: acct);
        final context = await tryToken(await auth.getSessionToken(acct));
        if (context != null) return context;
      } catch (_) {
        // Unavailable unified authentication does not rule out a manual token.
      }
    }
    if (allowManualToken) {
      final manual = await tryToken((await _cxstarAuthLocal()).manualToken);
      if (manual != null) return manual;
    }
    throw KernelAuthError('畅想之星书架和在线阅读需要个人会话，请使用统一身份认证登录。');
  }

  Future<CxstarOverview> cxstarOverview({required String account}) async =>
      (await cxstarOverviewRead(account: account)).overview;

  /// 只附加与总览来自同一份个人会话的报告，单书失败不影响其他记录。
  Future<({
    CxstarOverview overview,
    Map<String, CxstarBookReport?> reports,
  })> cxstarOverviewWithReports({
    required String account,
    void Function()? beforeReport,
  }) async {
    final read = await cxstarOverviewRead(account: account);
    final overview = read.overview;
    final reports = <String, CxstarBookReport?>{};
    for (final id in overview.records.map((record) => record.bookId).toSet()) {
      if (!read.canReadReport(id)) continue;
      beforeReport?.call();
      try {
        reports[id] = await read.readReport(id);
      } on CxstarApiException {
        // Missing key = fetch failed; null value = no report returned.
      }
    }
    return (overview: overview, reports: reports);
  }

  Future<CxstarOverviewRead> cxstarOverviewRead({required String account}) async {
    final acct = account.trim();
    final data = cxstarDataSource;
    String? fallbackNote;
    if (acct.isNotEmpty) {
      try {
        final auth = await _cxstarAuthRepository(account: acct);
        var token = await auth.getSessionToken(acct);
        if (token != null) {
          try {
            return await _loadCxstarOverview(
              data,
              token,
              CxstarSessionSource.unifiedAuth,
            );
          } on CxstarApiException {
            fallbackNote = '统一认证会话不可用，已尝试重新获取';
            token = await auth.getSessionToken(acct, forceRefresh: true);
            if (token != null) {
              try {
                return await _loadCxstarOverview(
                  data,
                  token,
                  CxstarSessionSource.unifiedAuth,
                );
              } on CxstarApiException {
                fallbackNote = '重新获取后统一认证会话仍不可用';
              }
            }
          }
        } else {
          fallbackNote = '未能通过统一身份认证取得畅想之星会话';
        }
      } catch (_) {
        fallbackNote = '统一身份认证换取失败';
      }
    }
    final manual = (await _cxstarAuthLocal()).manualToken;
    if (manual != null) {
      try {
        return await _loadCxstarOverview(
          data,
          manual,
          CxstarSessionSource.manualToken,
        );
      } on CxstarApiException {
        fallbackNote = '手工回退会话不可用';
      }
    }
    final sharedToken = await data.ipLogin();
    return _loadCxstarOverview(
      data,
      sharedToken,
      CxstarSessionSource.ipShared,
      fallbackNote: fallbackNote,
    );
  }

  Future<CxstarOverviewRead> _loadCxstarOverview(
    CxstarRemoteDataSource data,
    String token,
    CxstarSessionSource source, {
    String? fallbackNote,
  }) async => CxstarOverviewRead(
    CxstarOverview(
      user: await data.fetchUser(token),
      summary: await data.fetchSummary(token),
      records: await data.fetchRecords(token),
      source: source,
      fallbackNote: fallbackNote,
    ),
    (bookId) => data.fetchBookReport(token, bookId),
  );

  Dio? _tsgxsDio;
  Dio get tsgxsDio => _tsgxsDio ??= createAppDio(
    baseUrl: 'http://tsgxs.jxufe.cn',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    followRedirects: false,
    userAgent: deviceProfile.userAgent,
    headers: {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    },
  );

  /// Read the same public static upload displayed in the library education UI.
  /// Session headers are attached per request by the authenticated data sources.
  Future<({Uint8List bytes, String mimeType})> fetchTsgxsImage(String source) =>
      downloadTsgxsImage(tsgxsDio, source);

  Future<TsgxsRepository> tsgxsRepository({required String account}) async {
    final acct = account.trim();
    if (acct.isEmpty) throw ArgumentError.value(account, 'account', '不能为空');
    return _repo('tsgxs@$acct', () async {
      final dio = tsgxsDio;
      final auth = TsgxsAuthRepository(
        localDataSource: TsgxsAuthLocalDataSource(await box('tsgxs')),
        remoteDataSource: TsgxsAuthRemoteDataSource(dio),
        authRepository: await authRepository(account: acct),
      );
      return TsgxsRepository(auth: auth, api: TsgxsApiRemoteDataSource(dio));
    });
  }

  Future<TsgxsAnswerMode> libraryEducationAnswerMode() async =>
      TsgxsAnswerMode.fromName(
        (await box(tsgxsPrefsBoxName)).get(tsgxsAnswerModeKey),
      ) ?? TsgxsAnswerMode.normal;

  Future<TsgxsVisitedStore> tsgxsVisitedStore({
    required String account,
  }) async => TsgxsVisitedStore(await box('tsgxs'), account);

  Future<TsgxsAnswerBank> tsgxsAnswerBank() async =>
      TsgxsAnswerBank(await box('tsgxs'));

  Future<TsgxsExamRunStore> tsgxsExamRunStore({required String account}) async =>
      TsgxsExamRunStore(await box('tsgxs'), account);

  /// GUI 与 CLI 共用的阅读学分四部分实时进度聚合。
  Future<ReadCreditProgressBundle> readCreditProgress({
    required String account,
  }) async {
    final acct = account.trim();
    if (acct.isEmpty) throw ArgumentError.value(account, 'account', '不能为空');
    final readRepo = await readCreditRepository(account: acct);
    ReadCreditScore? score;
    try {
      score = await readRepo.fetchScore(acct);
    } catch (_) {}
    final details = <ReadCreditKind, ReadCreditDetail>{};
    for (final kind in const [
      ReadCreditKind.classic,
      ReadCreditKind.ordinary,
      ReadCreditKind.libraryEdu,
      ReadCreditKind.infoLiteracy,
    ]) {
      try {
        details[kind] = await readRepo.fetchDetail(acct, kind);
      } catch (_) {}
    }
    if (score == null && details.isEmpty) {
      throw const ReadCreditApiException('阅读学分数据获取失败，请稍后重试');
    }
    ReadCreditEduProgress? edu;
    try {
      final repo = await tsgxsRepository(account: acct);
      edu = await repo.fetchPassProgress(acct);
    } catch (_) {}
    Map<String, int> borrowCounts = const {};
    try {
      borrowCounts =
          await (await dataCenterRepository(
            account: acct,
          )).fetchBorrowCountsOnly(acct) ??
          const {};
    } catch (_) {}
    ReadCreditCxstarProgress? cxstar;
    try {
      final overview = await cxstarOverview(account: acct);
      if (overview.personal)
        cxstar = (
          books: overview.summary.readCount,
          minutes: overview.summary.readMinutes,
        );
    } catch (_) {}
    return buildReadCreditProgress(
      score: score,
      details: details,
      libraryEdu: edu,
      borrowCounts: borrowCounts,
      cxstar: cxstar,
    );
  }

  Dio? _chaoxingDio;

  /// GUI 与 CLI 共用学习通 HTTP 客户端、统一认证仓库、风控策略及快照存储。
  /// 仓库按账号缓存；单次详情由调用方明确指定课程，不触发整学期扫描。
  Future<ChaoxingRepository> chaoxingRepository({required String account}) {
    final acct = account.trim();
    if (acct.isEmpty) throw ArgumentError.value(account, 'account', '不能为空');
    return _repo(_chaoxingRepositoryKey(acct), () async {
      final dio = _chaoxingDio ??= createAppDio(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 25),
        followRedirects: false,
      );
      final http = ChaoxingHttpClient(dio);
      final auth = ChaoxingAuthRemoteDataSource(http);
      final cas = await authRepository(account: acct);
      return ChaoxingRepository(
        auth: auth,
        mooc: ChaoxingMoocRemoteDataSource(http),
        notice: ChaoxingNoticeRemoteDataSource(http),
        sign: ChaoxingSignRemoteDataSource(http),
        fetchTicket: cas.getServiceRedirectUrl,
        store: await chaoxingStore(acct),
        currentTermCode: chaoxingCurrentTermCode(DateTime.now()),
      );
    });
  }

  String _chaoxingRepositoryKey(String account) => 'chaoxing@$account';

  static String chaoxingCurrentTermCode(DateTime now) {
    final term = currentSchoolTerm(now, terms: wxcalOfflineToDomain());
    return schoolTermCode(term.xn, term.xq);
  }

  Future<int> chaoxingTeachingMaterialPageCount({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
  }) async {
    final (exporter, tgc) = await _chaoxingTeachingMaterialExporter(account);
    return exporter.pageCount(tgc: tgc, course: course, progress: progress, section: section);
  }

  /// The GUI supplies the embedded collector; the kernel owns the account,
  /// reader URL, page validation, and ordered image downloads.
  Future<List<Uint8List>> loadChaoxingTeachingMaterialImages({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
    required ChaoxingTeachingMaterialBrowserFactory embeddedBrowser,
  }) async {
    final (exporter, tgc) = await _chaoxingTeachingMaterialExporter(
      account, embeddedBrowser: embeddedBrowser,
    );
    return exporter.loadImages(tgc: tgc, course: course, progress: progress, section: section);
  }

  /// Export a complete teaching-material slide deck through the shared
  /// Chaoxing repository and a dedicated isolated browser adapter. The CAS
  /// ticket is kept on this stack and is never returned to CLI serialization.
  Future<Uint8List> exportChaoxingTeachingMaterial({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
  }) async {
    final (exporter, tgc) = await _chaoxingTeachingMaterialExporter(account);
    return exporter.export(tgc: tgc, course: course, progress: progress, section: section);
  }

  Future<({ChaoxingAttachmentFile file, int pageCount})> exportChaoxingTeachingMaterialPage({
    required String account,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
    required int pageNumber,
  }) async {
    final (exporter, tgc) = await _chaoxingTeachingMaterialExporter(account);
    return exporter.exportPage(
      tgc: tgc, course: course, progress: progress, section: section,
      pageNumber: pageNumber,
    );
  }

  Future<(ChaoxingTeachingMaterialExporter, String)> _chaoxingTeachingMaterialExporter(
    String account, {
    ChaoxingTeachingMaterialBrowserFactory? embeddedBrowser,
  }) async {
    final auth = await authRepository(account: account);
    final result = await auth.ensureTgcFor(ChaoxingEndpoints.casServiceUrl);
    final tgc = result.fold<String?>((failure) {
      final message = failure.message ?? '';
      if (message.contains('DioException') ||
          message.contains('SocketException') ||
          message.contains('HandshakeException') ||
          message.contains('超时')) {
        throw KernelNetworkError();
      }
      throw KernelAuthError('学习通认证未成功，请先在 App 或 CLI 完成登录。');
    }, (value) => value);
    if (tgc == null || tgc.isEmpty) {
      throw KernelAuthError('学习通认证状态不可用，请重新登录。');
    }
    final repository = await chaoxingRepository(account: account);
    return (ChaoxingTeachingMaterialExporter(
      browserFactory: embeddedBrowser ?? ChaoxingCdpBrowserFactory(),
      useEmbeddedStudyPath: embeddedBrowser != null,
      downloadPage: (url, referer, pageNumber) =>
          repository.downloadTeachingMaterialPage(
        url: url, referer: referer, pageNumber: pageNumber,
      ),
      buildPdf: imagesToPdf,
    ), tgc);
  }

  Future<GeStore> geStore(String account) async =>
      GeStore(await accountBox(geBoxName, account: account));

  Future<void>? _memoMigration;

  GeMemoStore get _memoImages =>
      GeMemoStore(Directory(p.join(dataDir, kGeMemoDirName)));

  /// GUI supplies the platform-specific legacy path; no Flutter dependency is needed here.
  Future<void> prepareScoreEstimateMemoImages(
    Future<Directory> Function() legacySupport,
  ) => _memoMigration ??= () async {
    try {
      final support = await legacySupport();
      await _memoImages.copyLegacyFrom(
        Directory(p.join(support.path, kGeMemoDirName)),
      );
    } catch (error) {
      appLog('[score_estimate] 备忘录图片迁移失败：$error');
    }
  }();

  Future<GeMemoStore> scoreEstimateMemoImages() async {
    await _memoMigration;
    return _memoImages;
  }

  GeMemoApplication scoreEstimateMemo(String account) => GeMemoApplication(
    account: account,
    loadStore: () => geStore(account),
    loadImages: scoreEstimateMemoImages,
  );

  GeScheduleImport scoreEstimateScheduleImport(String account) =>
      GeScheduleImport(
        schedule: () => scheduleApplication(account: account),
        store: () => geStore(account),
      );

  Future<List<GeCourse>> loadScoreEstimateCourses(String account) async =>
      (await geStore(account)).loadCourses();

  /// Read the account ledger only; do not resolve or migrate image files.
  Future<GeDeleteImpact> previewScoreEstimateDeletion({
    required String account,
    required GeDeleteKind kind,
    required String courseId,
    String? itemId,
  }) async {
    final courses = await loadScoreEstimateCourses(account);
    final course = courses.firstWhere(
      (course) => course.id == courseId,
      orElse: () => throw StateError('课程不存在：$courseId'),
    );
    return switch (kind) {
      GeDeleteKind.course => GeDeleteImpact.course(course),
      GeDeleteKind.deadline => GeDeleteImpact.deadline(course.deadlines.firstWhere(
        (deadline) => deadline.id == itemId,
        orElse: () => throw StateError('截止日期不存在：$itemId'),
      )),
      GeDeleteKind.memoImage => GeDeleteImpact.memoImage(course.memo.images.firstWhere(
        (image) => image.fileName == itemId,
        orElse: () => throw StateError('备忘录中没有这张图片：$itemId'),
      )),
    };
  }

  /// 预览本地账本的提醒；课程筛选不改变全局通知编号或上限。
  Future<List<GeDeadlineReminder>?> previewScoreEstimateDeadlineReminders(
    String account, {
    required DateTime now,
    String? courseId,
  }) async {
    final courses = await loadScoreEstimateCourses(account);
    if (courseId != null && !courses.any((course) => course.id == courseId)) {
      return null;
    }
    final plan = geDeadlineRemindersFor(courses: courses, now: now);
    return courseId == null
        ? plan
        : plan.where((reminder) => reminder.courseId == courseId).toList();
  }

  Future<GeCourse> addScoreEstimateCourse({
    required String account,
    required String name,
    String courseCode = '',
    double dailyPercent = 30,
    double credits = 1,
    double? finalScore,
    String note = '',
    int? createdAt,
  }) async {
    final course = GeCourse(
      id: const Uuid().v4(),
      name: name,
      courseCode: courseCode,
      dailyPercent: dailyPercent,
      credits: credits,
      finalScore: finalScore,
      note: note,
      createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
    );
    await (await geStore(
      account,
    )).editCourses((courses) => courses.add(course));
    return course;
  }

  Future<GeCourse> updateScoreEstimateCourse({
    required String account,
    required String id,
    String? name,
    String? courseCode,
    double? dailyPercent,
    double? credits,
    double? finalScore,
    String? note,
    bool clearFinalScore = false,
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final index = courses.indexWhere((course) => course.id == id);
      if (index < 0) throw StateError('课程不存在：$id');
      return courses[index] = courses[index].copyWith(
        name: name,
        courseCode: courseCode,
        dailyPercent: dailyPercent,
        credits: credits,
        finalScore: finalScore,
        note: note,
        clearFinalScore: clearFinalScore,
      );
    });
  }

  Future<void> deleteScoreEstimateCourse({
    required String account,
    required String id,
  }) async {
    await (await geStore(account)).editCourses((courses) {
      final index = courses.indexWhere((course) => course.id == id);
      if (index < 0) throw StateError('课程不存在：$id');
      courses.removeAt(index);
    });
    try {
      await (await scoreEstimateMemoImages()).removeAllOfCourse(account, id);
    } catch (error) {
      appLog('[score_estimate] 清理备忘录图片失败：$error');
    }
  }

  Future<GePart> addScoreEstimatePart({
    required String account,
    required String courseId,
    required String name,
    GePartMode mode = GePartMode.up,
    int target = 1,
    int current = 0,
    double score = 0,
    double cap = 0,
    String note = '',
    String source = '',
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final part = GePart(
        id: const Uuid().v4(),
        name: name,
        mode: mode,
        target: target,
        current: current,
        score: score,
        cap: cap,
        note: note,
        source: source,
      );
      final course = courses[courseIndex];
      courses[courseIndex] = course.copyWith(parts: [...course.parts, part]);
      return part;
    });
  }

  Future<GePart> updateScoreEstimatePart({
    required String account,
    required String courseId,
    required String partId,
    String? name,
    GePartMode? mode,
    int? target,
    int? current,
    double? score,
    double? cap,
    String? note,
    String? source,
  }) => _editScoreEstimatePart(
    account: account,
    courseId: courseId,
    partId: partId,
    change: (part) => part.copyWith(
      name: name,
      mode: mode,
      target: target,
      current: current,
      score: score,
      cap: cap,
      note: note,
      source: source,
    ),
  );

  Future<GePart> bumpScoreEstimatePart({
    required String account,
    required String courseId,
    required String partId,
    required int delta,
  }) => _editScoreEstimatePart(
    account: account,
    courseId: courseId,
    partId: partId,
    change: (part) => part.bumpCount(delta),
  );

  Future<GePart> _editScoreEstimatePart({
    required String account,
    required String courseId,
    required String partId,
    required GePart Function(GePart) change,
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final course = courses[courseIndex];
      final partIndex = course.parts.indexWhere((part) => part.id == partId);
      if (partIndex < 0) throw StateError('分项不存在：$partId');
      final updated = change(course.parts[partIndex]);
      final parts = [...course.parts]..[partIndex] = updated;
      courses[courseIndex] = course.copyWith(parts: parts);
      return updated;
    });
  }

  Future<void> deleteScoreEstimatePart({
    required String account,
    required String courseId,
    required String partId,
  }) async {
    await (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final course = courses[courseIndex];
      final nextParts = course.parts
          .where((part) => part.id != partId)
          .toList();
      if (nextParts.length == course.parts.length) {
        throw StateError('分项不存在：$partId');
      }
      courses[courseIndex] = course.copyWith(parts: nextParts);
    });
  }

  Future<GeDeadline> addScoreEstimateDeadline({
    required String account,
    required String courseId,
    required String title,
    required DateTime dueAt,
    GeDeadlineKind kind = GeDeadlineKind.homework,
    GeDeadlineRepeat repeat = GeDeadlineRepeat.none,
    String note = '',
    bool remind = true,
    int? createdAt,
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final deadline = GeDeadline(
        id: const Uuid().v4(),
        title: title,
        dueAt: dueAt,
        kind: kind,
        repeat: repeat,
        note: note,
        remind: remind,
        createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
      );
      final course = courses[courseIndex];
      courses[courseIndex] = course.copyWith(
        deadlines: [...course.deadlines, deadline],
      );
      return deadline;
    });
  }

  Future<GeDeadline> updateScoreEstimateDeadline({
    required String account,
    required String courseId,
    required String deadlineId,
    String? title,
    GeDeadlineKind? kind,
    DateTime? dueAt,
    GeDeadlineRepeat? repeat,
    String? note,
    bool? remind,
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final course = courses[courseIndex];
      final deadlineIndex = course.deadlines.indexWhere(
        (d) => d.id == deadlineId,
      );
      if (deadlineIndex < 0) throw StateError('截止日期不存在：$deadlineId');
      final updated = course.deadlines[deadlineIndex].copyWith(
        title: title,
        kind: kind,
        dueAt: dueAt,
        repeat: repeat,
        note: note,
        remind: remind,
      );
      final deadlines = [...course.deadlines]..[deadlineIndex] = updated;
      courses[courseIndex] = course.copyWith(deadlines: deadlines);
      return updated;
    });
  }

  Future<void> deleteScoreEstimateDeadline({
    required String account,
    required String courseId,
    required String deadlineId,
  }) async {
    await (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final course = courses[courseIndex];
      final nextDeadlines = course.deadlines
          .where((d) => d.id != deadlineId)
          .toList();
      if (nextDeadlines.length == course.deadlines.length) {
        throw StateError('截止日期不存在：$deadlineId');
      }
      courses[courseIndex] = course.copyWith(deadlines: nextDeadlines);
    });
  }

  Future<GeDeadline> setScoreEstimateDeadlineDone({
    required String account,
    required String courseId,
    required String deadlineId,
    required bool done,
    int? at,
  }) async {
    return (await geStore(account)).editCourses((courses) {
      final courseIndex = courses.indexWhere((course) => course.id == courseId);
      if (courseIndex < 0) throw StateError('课程不存在：$courseId');
      final course = courses[courseIndex];
      final deadlineIndex = course.deadlines.indexWhere(
        (d) => d.id == deadlineId,
      );
      if (deadlineIndex < 0) throw StateError('截止日期不存在：$deadlineId');
      final updated = done
          ? course.deadlines[deadlineIndex].copyWith(
              doneAt: DateTime.fromMillisecondsSinceEpoch(
                at ?? DateTime.now().millisecondsSinceEpoch,
              ),
            )
          : course.deadlines[deadlineIndex].copyWith(clearDone: true);
      final deadlines = [...course.deadlines]..[deadlineIndex] = updated;
      courses[courseIndex] = course.copyWith(deadlines: deadlines);
      return updated;
    });
  }

  /// 本专业培养方案的学分索引；缺表时保留课程自身录入的学分。
  Future<GeCurriculumIndex> geCurriculumIndex(
    String account, {
    bool cacheOnly = false,
  }) => _geCurriculumIndex(
    account,
    myPlanKey(account: account, cacheOnly: cacheOnly),
    cacheOnly: cacheOnly,
  );

  GeCreditSync scoreEstimateCreditSync(String account) => GeCreditSync(
    loadIndex: (cachedOnly) =>
        geCurriculumIndex(account, cacheOnly: cachedOnly),
    loadStore: () => geStore(account),
  );

  GeChaoxingApplication scoreEstimateChaoxing(String account) =>
      GeChaoxingApplication(
        loadStore: () => geStore(account),
        loadSnapshot: () async => (await chaoxingStore(account)).load(),
      );

  Future<GeCurriculumIndex> _geCurriculumIndex(
    String account,
    Future<CurriculumKey?> planFuture, {
    required bool cacheOnly,
  }) async {
    const empty = GeCurriculumIndex.empty();
    try {
      final plan = await planFuture;
      if (plan == null) return empty;
      final repo = await curriculumRepository(account: account);
      final result = await repo.getCurriculumIn(
        plan.year,
        plan.college,
        plan.major,
        cacheOnly: cacheOnly,
      );
      return result.fold((_) => empty, GeCurriculumIndex.fromCurriculum);
    } catch (e) {
      appLog('[score_estimate] 培养方案索引构建失败：$e');
      return empty;
    }
  }

  /// 与 GUI 共用分数投影和汇总。课程和已出成绩始终取本地；
  /// 允许联网时，也只按缓存优先口径补取培养方案和实践环节。
  Future<
    ({List<GeCourse> courses, GeSummaryData data, bool hasCurriculumCredits})
  >
  scoreEstimateReport(
    String account, {
    String? compareCourseId,
    bool cacheOnly = true,
  }) async {
    final store = await geStore(account);
    final plan = myPlanKey(account: account, cacheOnly: cacheOnly);
    final (courses, index, prior) = await (
      store.loadCourses(),
      _geCurriculumIndex(account, plan, cacheOnly: cacheOnly),
      _gePriorGradesForPlan(account, plan, cacheOnly: cacheOnly),
    ).wait;
    return (
      courses: courses,
      data: geSummarize(prior: prior, courses: courses, index: index,
        compareCourseId: compareCourseId),
      hasCurriculumCredits: index.isNotEmpty,
    );
  }

  Future<ZcStore> zcStore(String account, {String? filesDir}) async => ZcStore(
    await accountBox(zcBoxName, account: account),
    await _zcFilesDirectory(account, filesDir),
  );

  Future<ZcMaterialDeletion> previewZcMaterialDeletion(String account, String id) async {
    final box = await openExistingAccountScopedBox(zcBoxName, account);
    if (box == null) throw const ZcMaterialNotFoundException();
    return ZcStore(box, p.join(dataDir, 'zc_files')).previewMaterialDeletion(id);
  }

  Future<String> _zcFilesDirectory(String account, String? requested) async {
    final zcBox = await accountBox(zcBoxName, account: account);
    final saved = zcBox.get(zcFilesDirectoryKey)?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    final configured = requested?.trim();
    if (configured != null && configured.isNotEmpty) {
      final path = p.absolute(configured);
      await zcBox.put(zcFilesDirectoryKey, path);
      return path;
    }
    return p.join(dataDir, 'zc_files');
  }

  /// GUI 与 CLI 的竞赛奖励账号数据入口。
  CompetitionAwardData competitionAwardData(String account) =>
      CompetitionAwardData(account);

  CompetitionAwardLibrary competitionAwardLibrary({
    Future<String> Function(RuleDoc)? readMarkdown,
  }) => CompetitionAwardLibrary(readMarkdown ?? ruleMarkdown);

  Future<AwardStandard> localCompetitionAwardStandard() async {
    final library = competitionAwardLibrary();
    return library.loadStandard(
      library.standardDoc(await _localRulesCatalog()),
    );
  }

  Future<({CompetitionCatalog catalog, AwardStandard standard})>
  localCompetitionAwardCatalog() async {
    final library = competitionAwardLibrary();
    final rules = await _localRulesCatalog();
    final (catalog, standard) = await (
      library.loadCatalog(library.catalogDocs(rules)),
      library.loadStandard(library.standardDoc(rules)),
    ).wait;
    return (catalog: catalog, standard: standard);
  }

  /// 本地账号记录与随包规则的只读报告。规则资产缺失时仍返回已有记录。
  Future<({CompetitionAwardReport report, RuleDoc? standardDoc})>
  cachedCompetitionAward(
    String account, {
    AwardDateRange? range,
    bool divideTeamSize = true,
  }) async {
    final data = competitionAwardData(account);
    final library = competitionAwardLibrary();
    final (rules, materials) = await (
      _localRulesCatalog(),
      zcStore(account).then((store) => store.loadMaterials()),
    ).wait;
    final standardDoc = library.standardDoc(rules);
    final (catalog, standard) = await (
      library.loadCatalog(library.catalogDocs(rules)),
      library.loadStandard(standardDoc),
    ).wait;
    // The first read may migrate the legacy box, so read its keys in order.
    final records = await data.loadRecords();
    final excluded = await data.loadExcluded();
    final coefficients = await data.loadCoefficients();
    return (
      standardDoc: standardDoc,
      report: competitionAwardReportOf(
        manualRecords: records,
        materials: materials,
        standard: standard,
        catalog: catalog,
        excludedMaterialIds: excluded,
        coefficients: AwardCoefficientTable(coefficients),
        range: range,
        divideTeamSize: divideTeamSize,
      ),
    );
  }

  Future<RulesCatalog> _localRulesCatalog() async {
    try {
      return await rulesCatalog();
    } catch (e) {
      appLog('[rules] 校规目录不可用：$e');
      return const RulesCatalog(groups: [], docs: []);
    }
  }

  RecommendationData recommendationData(String account) =>
      RecommendationData(account);

  RecommendationLibrary recommendationLibrary({
    Future<String> Function(RuleDoc)? readMarkdown,
  }) => RecommendationLibrary(readMarkdown ?? ruleMarkdown);

  Future<({RuleDoc? doc, BonusCatalog catalog})>
  localRecommendationCatalog() async {
    final library = recommendationLibrary();
    final doc = library.ruleDoc(await _localRulesCatalog());
    return (doc: doc, catalog: await library.loadCatalog(doc));
  }

  RecommendationWeightedResult recommendationWeighted(
    Iterable<GePriorGrade> grades,
    Map<String, CourseImportance>? importance,
  ) => recommendationWeightedResultOf(
    courses: [
      for (final grade in grades)
        RecommendationCourse(
          courseCode: grade.courseCode,
          courseName: grade.courseName,
          credits: grade.credits,
          score: grade.score,
        ),
    ],
    importance: importance,
  );

  /// Same report as the GUI, with only persisted data and packaged rules.
  Future<
    ({
      RecommendationReport report,
      RuleDoc? ruleDoc,
      FailedGradesSnapshot failedGrades,
    })
  >
  cachedRecommendation(String account) async {
    final data = recommendationData(account);
    final plan = _recommendationPlan(account);
    final (rules, materials, grades, importance) = await (
      localRecommendationCatalog(),
      zcStore(account).then((store) => store.loadMaterials()),
      _gePriorGradesForPlan(account, plan),
      _courseImportanceForPlan(account, plan, cacheOnly: true),
    ).wait;
    final failedGrades = readFailedGrades(
      await accountBox(gradesCacheBoxName, account: account),
    );
    // Open and migrate the legacy box before reading its other key.
    final items = await data.loadItems();
    final excluded = await data.loadExcluded();
    return (
      ruleDoc: rules.doc,
      failedGrades: failedGrades,
      report: RecommendationReport(
        catalog: rules.catalog,
        weightedResult: recommendationWeighted(grades, importance),
        manualItems: items,
        materials: materials,
        excludedMaterialIds: excluded,
      ),
    );
  }

  Future<CurriculumKey?> _recommendationPlan(String account) async {
    try {
      return await myPlanKey(account: account, cacheOnly: true);
    } catch (e) {
      appLog('[recommendation] 无可用的本专业定位缓存：$e');
      return null;
    }
  }

  Future<Map<String, CourseImportance>?> _courseImportanceForPlan(
    String account,
    Future<CurriculumKey?> planFuture, {
    required bool cacheOnly,
  }) async {
    try {
      final plan = await planFuture;
      if (plan == null) return null;
      final repo = await curriculumRepository(account: account);
      final result = await repo.getCurriculumIn(
        plan.year,
        plan.college,
        plan.major,
        cacheOnly: cacheOnly,
      );
      return result.fold((_) => null, curriculumImportanceOf);
    } catch (e) {
      appLog('[curriculum] 无可用的培养方案课程地位：$e');
      return null;
    }
  }

  /// Year-level grade source. Grades themselves are always local; callers may
  /// opt into the GUI's cache-first lookup for practice exclusions.
  Future<double?> zcWeightFromGrades(
    String account,
    int yearEnd, {
    bool cacheOnly = true,
  }) async {
    final grades = await _gePriorGradesForPlan(
      account,
      myPlanKey(account: account, cacheOnly: cacheOnly),
      cacheOnly: cacheOnly,
    );
    return zcWeightedForYear(grades, yearEnd: yearEnd);
  }

  /// Assemble the shared school-time table from official calendar pages.
  /// Individual unpublished terms or failed requests are skipped, matching GUI.
  /// Reuse a page the caller already loaded for the same query, if provided.
  Future<SchoolCalendar> fetchSchoolCalendar({
    required int xn,
    required int xq,
  }) => schoolCalendarRepository.fetchCalendar(xn: xn, xq: xq);

  Future<SchoolCalendarGridRefresh> refreshSchoolCalendarGrid({
    required int xn,
    required int xq,
    bool Function()? isActive,
  }) async {
    String? key;
    try {
      final account = await resolveAccount();
      key = schoolCalendarGridKey(account, xn, xq);
    } catch (_) {}
    if (isActive?.call() == false) {
      throw TimeoutException('Command already timed out');
    }

    final SchoolCalendar calendar;
    try {
      calendar = await fetchSchoolCalendar(xn: xn, xq: xq);
    } catch (error) {
      final snapshot = key == null || isActive?.call() == false
          ? null
          : await schoolCalendarGridStore.read(key);
      if (snapshot != null && snapshot.value.xn == xn && snapshot.value.xq == xq) {
        return (
          calendar: snapshot.value,
          cachedAt: snapshot.savedAt,
          error: '$error',
        );
      }
      return (calendar: null, cachedAt: null, error: '$error');
    }
    if (key != null && isActive?.call() != false &&
        calendar.xn == xn && calendar.xq == xq) {
      await schoolCalendarGridStore.write(key, calendar, DateTime.now().toUtc());
    }
    return (calendar: calendar, cachedAt: null, error: null);
  }

  Future<SchoolTimeTable> schoolTimeTable(
    int xn, {
    SchoolCalendar? loadedCalendar,
  }) async {
    Future<SchoolCalendar?> take(int year, int segment) async {
      final loaded = loadedCalendar;
      if (loaded != null && loaded.xn == year && loaded.xq == segment) {
        return loaded;
      }
      try {
        return await schoolCalendarRepository.fetchCalendar(
          xn: year,
          xq: segment,
        );
      } catch (_) {
        return null;
      }
    }

    final calendars = <SchoolCalendar>[];
    for (final segment in schoolYearTermSegments) {
      final calendar = await take(xn, segment);
      if (calendar != null) calendars.add(calendar);
    }
    final nextFirst = await take(xn + 1, 0);
    if (nextFirst != null) calendars.add(nextFirst);
    return SchoolTimeTable.fromCalendars(calendars);
  }

  /// Refresh the measured year for GUI and CLI, and persist the shared snapshot.
  Future<double?> zcAutoVolunteerHours(String account, int yearEnd) async {
    final stats = await _refreshVolunteerHoursForYear(
      account, yearEnd - 1, saveUndated: false,
    );
    return stats.yearKnown ? stats.currentYear : null;
  }

  /// Strictly local; do not substitute the dashboard's comparison year or zero
  /// for a missing date projection.
  Future<({double value, DateTime savedAt})?> cachedZcVolunteerHours(
    String account,
    int yearEnd,
  ) async {
    final snapshot = await readVolunteerHoursSnapshot(account, yearEnd - 1);
    if (snapshot == null || !snapshot.value.yearKnown) return null;
    return (value: snapshot.value.currentYear, savedAt: snapshot.savedAt);
  }

  /// Shared fill-form use case. By default reads this account's local data;
  /// GUI may supply live inputs, CLI may request a volunteer refresh explicitly.
  /// Unavailable sources stay empty unless there is a valid scoped snapshot.
  Future<({
    FillFormData data,
    bool volunteerLive,
    bool volunteerRefreshUnavailable,
    DateTime? volunteerCachedAt,
  })> fillFormData(
    String account,
    int yearEnd, {
    DateTime? now,
    List<VolunteerActivity>? volunteerActivities,
    SchoolTimeTable? schoolTimeTable,
    bool refreshVolunteer = false,
  }) async {
    final acct = account.trim();
    if (acct.isEmpty) {
      return (
        data: FillFormData(yearEnd: yearEnd, now: now),
        volunteerLive: false,
        volunteerRefreshUnavailable: refreshVolunteer,
        volunteerCachedAt: null,
      );
    }
    StudentInfo? info;
    try {
      final repo = await studentInfoRepository(account: acct);
      final cached = repo.getCachedStudentInfo().fold((_) => null, (v) => v);
      if (cached?.userId.trim() == acct) info = cached;
    } catch (_) {}
    var data = FillFormData.ofStudent(info, yearEnd: yearEnd);

    double? weight;
    var grades = const <GePriorGrade>[];
    try {
      grades = await _gePriorGradesForPlan(
        acct,
        myPlanKey(account: acct, cacheOnly: true),
      );
      final stats = zcYearGradeStats(grades, yearEnd: yearEnd);
      weight = zcWeightedForYear(grades, yearEnd: yearEnd);
      data = data.copyWith(
        weighted: weight,
        minScore: stats.minScore,
        credits: stats.credits,
        hasFail: stats.minScore == null ? null : stats.hasFail,
      );
    } catch (_) {}

    var materials = const <ZcMaterial>[];
    var manual = const ZcManual();
    try {
      final store = await zcStore(acct);
      materials = await store.loadMaterials();
      manual = await store.loadManual(yearEnd);
    } catch (_) {}

    double? liveVolunteer;
    if (volunteerActivities != null) {
      liveVolunteer = zcVolunteerHoursForYear(
        volunteerActivities,
        yearEnd: yearEnd,
        table: schoolTimeTable,
      );
    } else if (refreshVolunteer) {
      try {
        liveVolunteer = await zcAutoVolunteerHours(acct, yearEnd);
      } on Exception {
        // The other sources can still suggest values if SSP is unavailable.
      }
    }
    final cachedVolunteer = liveVolunteer == null
        ? await cachedZcVolunteerHours(acct, yearEnd) : null;
    final volunteer = liveVolunteer ?? cachedVolunteer?.value;
    return (
      data: data.copyWith(
        weighted: weight,
        manual: manual,
        volunteerHours: volunteer,
        zc: zcCalculate(
          materials,
          manual: manual,
          autoWeight: weight,
          autoVolunteer: volunteer,
        ),
        allMaterials: materials,
        materials: zcFilterByYear(materials, yearEnd),
        now: now,
      ),
      volunteerLive: liveVolunteer != null,
      volunteerRefreshUnavailable: refreshVolunteer && liveVolunteer == null,
      volunteerCachedAt: cachedVolunteer?.savedAt,
    );
  }

  DocxForm? parseFillForm(List<int> bytes) => DocxForm.fromBytes(bytes);

  Map<String, String> autoFillForm(DocxForm form, FillFormData data) {
    final values = <String, String>{};
    for (final field in form.scan.fields) {
      final value = fillValueFor(field, data);
      if (value != null && value.trim().isNotEmpty) values[field.id] = value;
    }
    return values;
  }

  Uint8List? exportFillForm(DocxForm form, Map<String, String> values) =>
      form.export(values);

  Future<List<GePriorGrade>> _gePriorGradesForPlan(
    String account,
    Future<CurriculumKey?> planFuture, {
    bool cacheOnly = true,
  }) async => loadGePriorGrades(
    account: account,
    filter: await _practiceFilterForPlan(account, planFuture, cacheOnly: cacheOnly),
  );

  /// Resolve the two independent grades enrichments with one plan lookup.
  Future<({PracticeCourseFilter practice, Map<String, CourseImportance>? importance})>
  gradesReportInputs({
    required String account,
    required bool cacheOnly,
  }) async {
    final plan = myPlanKey(account: account, cacheOnly: cacheOnly);
    final (practice, importance) = await (
      _practiceFilterForPlan(account, plan, cacheOnly: cacheOnly),
      _courseImportanceForPlan(account, plan, cacheOnly: cacheOnly),
    ).wait;
    return (practice: practice, importance: importance);
  }

  Future<PracticeCourseFilter> _practiceFilterForPlan(
    String account,
    Future<CurriculumKey?> planFuture, {
    required bool cacheOnly,
  }) async {
    try {
      final plan = await planFuture;
      if (plan != null) {
        final repo = await practiceCurriculumRepository(account: account);
        final result = await repo.getPracticeCurriculumIn(
          plan.year,
          plan.college,
          plan.major,
          cacheOnly: cacheOnly,
        );
        return result.fold(
          (_) => PracticeCourseFilter.fallback,
          PracticeCourseFilter.fromPractice,
        );
      }
    } catch (e) {
      appLog('[practice_curriculum] 无可用的实践环节：$e');
    }
    return PracticeCourseFilter.fallback;
  }

  // ─────────────────────────── 账号 ───────────────────────────

  AccountLocalDataSource? _accountLocalDataSource;
  AccountRepository? _accountRepository;

  Future<Box<String>> openAccountRecordsBox() => box(accountBoxName);

  Future<AccountLocalDataSource> accountLocalDataSource() async {
    final records = await openAccountRecordsBox();
    return _accountLocalDataSource ??= AccountLocalDataSource(records);
  }

  /// 多账号仓库（本地 `account` box）。
  Future<AccountRepository> accountRepository() async {
    final local = await accountLocalDataSource();
    return _accountRepository ??= AccountRepository(local);
  }

  AccountAvatarApplication? _accountAvatars;
  Future<void>? _avatarMigration;

  Future<AccountAvatarApplication> _loadAccountAvatars() async {
    final repository = await accountRepository();
    return _accountAvatars ??= AccountAvatarApplication(
      repository, AccountAvatarStore(Directory(p.join(dataDir, kAvatarDirName))),
    );
  }

  /// The GUI supplies the obsolete platform-specific location. The CLI only
  /// uses the common data directory and never guesses another profile location.
  Future<void> prepareAccountAvatars(Future<Directory> Function() legacySupport) =>
      _avatarMigration ??= () async {
    try {
      final support = await legacySupport();
      await (await _loadAccountAvatars()).copyLegacy(
        Directory(p.join(support.path, kAvatarDirName)),
      );
    } catch (_) {
      appLog('[avatar] 旧账号头像迁移失败。');
    }
  }();

  Future<AccountAvatarApplication> accountAvatars() async {
    await _avatarMigration;
    return _loadAccountAvatars();
  }

  /// 本地已保存的账号列表（离线可读）。
  Future<List<Account>> accounts() async {
    final repo = await accountRepository();
    return repo.getAccounts().fold((_) => const <Account>[], (list) => list);
  }

  /// Offline account-page data without authentication material.
  /// Null [activeCardNumber] uses the saved selection; an empty string means
  /// the GUI has no active account. The CLI's per-run override is ignored.
  Future<({String? currentAccount, List<SavedAccountCard> accounts})>
  readSavedAccountCards({String? activeCardNumber}) async {
    final AccountRepository repo;
    try {
      repo = await accountRepository();
    } on LocalDataBusyException {
      rethrow;
    } catch (_) {
      throw const SavedAccountsReadException();
    }
    final records = repo.getAccounts().fold(
      (_) => throw const SavedAccountsReadException(),
      (records) => records,
    );
    final current = activeCardNumber ?? repo.getCurrentAccount().fold(
      (_) => throw const SavedAccountsReadException(),
      (record) => record?.cardNumber,
    );
    return (
      currentAccount: current == '' ? null : current,
      accounts: List<SavedAccountCard>.unmodifiable([
        for (final record in records)
          SavedAccountCard._(
            cardNumber: record.cardNumber,
            displayName: record.displayName,
            isCurrent: current != null && current.isNotEmpty &&
                record.cardNumber == current,
          ),
      ]),
    );
  }

  /// Resolve an exact saved account, never fall back to another account.
  Future<Account?> savedAccount(String account) async => (await accounts())
      .where((record) => record.cardNumber == account)
      .firstOrNull;

  /// Refresh a saved account's display name from its own verified IMS profile.
  /// This does not select the account or make any remote write.
  Future<AccountNameSyncResult> syncAccountDisplayName(
    String account, {
    bool Function()? shouldApply,
  }) async {
    final target = account.trim();
    if (target.isEmpty || await savedAccount(target) == null) {
      return AccountNameSyncResult.accountNotFound;
    }
    if (shouldApply?.call() == false) return AccountNameSyncResult.cancelled;
    final Either<Failure, StudentInfo> fetched;
    try {
      final repo = await studentInfoRepository(account: target);
      fetched = await repo.refreshVerifiedStudentInfo(shouldApply: shouldApply);
    } catch (_) {
      return AccountNameSyncResult.fetchFailed;
    }
    if (shouldApply?.call() == false) return AccountNameSyncResult.cancelled;
    final failure = fetched.fold<Failure?>((failure) => failure, (_) => null);
    if (failure != null) {
      return failure is StudentInfoAccountMismatch
          ? AccountNameSyncResult.unavailable
          : AccountNameSyncResult.fetchFailed;
    }
    final name = fetched.fold((_) => '', (info) => info.name.trim());
    if (name.isEmpty) return AccountNameSyncResult.unavailable;
    try {
      final repo = await accountRepository();
      if (shouldApply?.call() == false) return AccountNameSyncResult.cancelled;
      final saved = await repo.updateDisplayName(target, name);
      return saved.fold(
        (_) => AccountNameSyncResult.saveFailed,
        (_) => AccountNameSyncResult.updated,
      );
    } catch (_) {
      return AccountNameSyncResult.saveFailed;
    }
  }

  /// Whether a saved password is available for silent CAS re-authentication.
  /// Keep the credential key format inside the kernel/data layer.
  Future<bool> hasCachedCredentials(String account) async {
    final value = (await box(
      authBoxName,
    )).get(AuthLocalDataSource.cachedPassKey(account.trim()));
    return value is String && value.isNotEmpty;
  }

  /// 本地记录的「当前账号」（可能为 null：从未登录）。
  Future<Account?> currentAccountRecord() async {
    final repo = await accountRepository();
    return repo.getCurrentAccount().fold((_) => null, (a) => a);
  }

  String? _accountOverride;

  /// 解析「本次运行用哪个账号」：显式指定 > 本地当前账号 > 空串。
  ///
  /// 空串 = 未登录。**不做任何网络请求**（CLI 的 `status` / `--cached` 要能离线跑）。
  Future<String> resolveAccount({String? explicit}) async {
    final given = (explicit ?? '').trim();
    if (given.isNotEmpty) return given;
    final overridden = _accountOverride;
    if (overridden != null && overridden.isNotEmpty) return overridden;
    final record = await currentAccountRecord();
    return (record?.cardNumber ?? '').trim();
  }

  /// 本次运行改用 [account]（CLI 的 `--account`）。
  ///
  /// **只改内存里的选择，不动磁盘上的「当前账号」** —— 免得一次 CLI 查询把 GUI
  /// 的当前账号换掉。要真的切换账号请走 `sjxufe accounts use <学号>`。
  Future<void> useAccount(String account) async {
    _accountOverride = account.trim();
  }

  /// 退出指定账号，并集中维护 IMS / CAS 会话与本地凭据的清理顺序。
  /// 仅 purge 时删除账号记录与缓存凭据；账号仓库失败通过 Either 返回。
  Future<Either<Failure, void>> logout({
    required String account,
    bool purge = false,
  }) async {
    final acct = account.trim();
    await (await imsSession(account: acct)).forget();
    final authBox = await box(authBoxName);
    await AuthLocalDataSource(authBox).deleteTgc(acct);
    if (!purge) return const Right(null);

    final result = await (await accountRepository()).deleteAccount(acct);
    if (result.isLeft()) return result;

    // 缓存凭据位于 auth box（CACHEDUSER| / CACHEDPASS|），不在 account box。
    await authBox.delete(AuthLocalDataSource.cachedPassKey(acct));
    await authBox.delete(AuthLocalDataSource.cachedUserKey(acct));
    return const Right(null);
  }

  /// 把磁盘上的「当前账号」切成 [account]（GUI 的切号写的是同一处）。
  Future<void> setCurrentAccount(String account) async {
    await _persistCurrentAccount(account);
    _accountOverride = account;
  }

  Future<void> _persistCurrentAccount(String account, {void Function()? checkActive}) async {
    final repo = await accountRepository();
    final list = await accounts();
    final idx = list.indexWhere((a) => a.cardNumber == account);
    if (idx < 0) {
      throw StateError('本地没有这个账号：$account（先 `sjxufe login`）');
    }
    checkActive?.call();
    final result = await repo.setCurrentAccount(idx);
    result.fold((f) => throw StateError('切换账号失败：${f.message}'), (_) {});
  }

  /// Authenticate the exact saved account before changing the shared selection.
  /// A valid target CAS session takes precedence over the stored password.
  Future<({bool reusedSession, bool hasTgc, bool trustDevice})> switchSavedAccount(
    String account, {
    required Future<bool?> Function(String state) verifyMfa,
    bool trustDevice = false,
    void Function()? checkActive,
  }) async {
    final saved = await savedAccount(account);
    if (saved == null) throw AuthLoginException(AuthLoginProblem.accountNotFound);
    final auth = await authRepository(account: account);
    checkActive?.call();
    final reused = await auth.isTgcAlive();
    checkActive?.call();
    if (!reused) {
      if (saved.password.isEmpty) {
        throw AuthLoginException(AuthLoginProblem.missingPassword);
      }
      await auth.authenticatePassword(
        username: account,
        password: saved.password,
        verifyMfa: verifyMfa,
        trustDevice: trustDevice,
        rememberMfaChoice: true,
        checkActive: checkActive,
      );
    }
    checkActive?.call();
    if (saved.password.isNotEmpty) {
      await auth.cacheCredentials(account, saved.password);
    }
    await _persistCurrentAccount(account, checkActive: checkActive);
    return (
      reusedSession: reused,
      hasTgc: auth.hasTgc,
      trustDevice: auth.isTrustDevice(account),
    );
  }

  // ─────────────────────────── 认证（CAS / TGC） ───────────────────────────

  late final Dio _loginDio = createAppDio(
    baseUrl: 'https://ssl.jxufe.edu.cn',
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    // CAS 换证链要逐跳看 `Set-Cookie`。
    followRedirects: false,
    userAgent: deviceProfile.userAgent,
  );

  /// CAS 登录用的 Dio（与 GUI 的 `loginDioProvider` 同口径）。
  Dio get loginDio => _loginDio;

  /// Shared CAS second-factor transport; the front end supplies user input.
  late final mfaLoginRemoteDataSource = MfaLoginRemoteDataSource(_loginDio);

  /// 微信长轮询只接受 2xx，与校园站点通用传输不同。
  late final Dio wechatQrDio = createAppDio(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
    validateStatus: rejectNon2xxStatus,
  );

  /// 每个前端持有并释放自己的扫码状态（含轮询），共享内核装配。
  QrCodeRepository createQrCodeRepository({Dio? debugLoginDio}) =>
      QrCodeRepository(
        scanLoginDs: ScanLoginRemoteDataSource(debugLoginDio ?? _loginDio),
        wechatLoginDs: WechatLoginRemoteDataSource(wechatQrDio),
        mfaLoginDs: debugLoginDio == null
            ? mfaLoginRemoteDataSource
            : MfaLoginRemoteDataSource(debugLoginDio),
      );

  /// HTTP session for authenticated read-only ehall requests exposed by the CLI.
  late final EhallHttpClient ehallHttpClient = EhallHttpClient(
    createAppDio(
      userAgent: deviceProfile.userAgent,
      responseType: ResponseType.bytes,
    ),
  );

  final Map<String, Future<AuthRepository>> _authFutures = {};
  AuthLocalDataSource? _authLocalDataSource;

  /// GUI 辅助流程与 CAS 仓库共用唯一的本地认证数据源。
  Future<AuthLocalDataSource> authLocalDataSource() async =>
      _authLocalDataSource ??= AuthLocalDataSource(await box(authBoxName));


  /// 取某个账号的 CAS 仓库（按账号缓存）。
  ///
  /// GUI 登录、教务及 SSP 与 CLI 共用同一按账号绑定的 CAS 仓库。
  /// 创建前先认领该账号的旧版单键凭据。
  Future<AuthRepository> authRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _authFutures.putIfAbsent(acct, () async {
      final local = await authLocalDataSource();
      await local.claimLegacyCredentials(acct);
      return AuthRepository(
        localDataSource: local,
        remoteDataSource: AuthRemoteDataSource(_loginDio),
        deviceProfileRepo: deviceProfile,
        account: acct,
      );
    });
  }

  Dio? _libspDio;

  /// GUI 和 CLI 共用这份全局自动同步偏好与历史记录。
  Future<LibspSyncStorage> libspSyncStorage() async =>
      LibspSyncStorage(await box(libspSyncPrefsBoxName));

  /// GUI 与 CLI 共用的 LibSP 本机存储及 Hive box 装配。
  HiveLibspLocalStore libspLocalStore({
    required String account,
    bool migrateLegacy = true,
  }) => HiveLibspLocalStore(
    account: account,
    migrateLegacy: migrateLegacy,
    openBox: box,
    openAccountBox: (base, selectedAccount, {required migrateLegacy}) =>
        migrateLegacy
            ? accountBox(base, account: selectedAccount)
            : box(
                accountScopedBoxName(
                  base,
                  selectedAccount.trim().isEmpty ? null : selectedAccount,
                ),
              ),
  );

  Future<LibspLocalChanges> libspLocalChanges({required String account}) async {
    final selected = account.trim();
    return (await libspSyncStorage()).compareLocal(
      selected,
      libspLocalStore(account: selected, migrateLegacy: false),
    );
  }

  /// 图书馆订阅同步使用独立 Dio，并与 GUI / CLI 共用按账号装配的同步服务。
  Future<LibspSyncService> libspSyncService({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('libspSync@$acct', () async {
      final dio = _libspDio ??= createAppDio(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 25),
        followRedirects: false,
      );
      return LibspSyncService(
        remote: LibspRemoteAdapter(
          subscribe: LibspSubscribeRemoteDataSource(dio),
          auth: LibspAuthRemoteDataSource(dio),
          authRepository: await authRepository(account: acct),
        ),
        store: libspLocalStore(account: acct),
        newId: const Uuid().v4,
      );
    });
  }

  Dio? _dataCenterDio;
  Dio get dataCenterDio => _dataCenterDio ??= createAppDio(
    baseUrl: 'https://dzj.jxufe.edu.cn',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    userAgent: deviceProfile.userAgent,
    headers: {
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8,en-GB;q=0.7,en-US;q=0.6',
    },
  );

  static const _rankCohorts = DzjRankCohortSnapshots();

  /// Single-dimension roster for the directory and AA, with an explicit owner.
  Future<List<DzjPeer>> dataCenterPeers(
    String account,
    DzjPeerDimension dimension,
  ) async {
    if (account.isEmpty) {
      throw DzjApiException('请先登录后再查看个人数据中心');
    }
    final repository = await dataCenterRepository(account: account);
    return repository.fetchPeers(account, dimension);
  }

  /// GUI 与 CLI 共用数据中心会话和业务仓库。
  Future<DataCenterRepository> dataCenterRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('dataCenter@$acct', () async {
      final dio = dataCenterDio;
      final auth = DzjAuthRepository(
        localDataSource: DzjAuthLocalDataSource(await box(dzjAuthBoxName)),
        remoteDataSource: DzjAuthRemoteDataSource(dio),
        authRepository: await authRepository(account: acct),
      );
      return DataCenterRepository(
        authRepository: auth,
        remoteDataSource: DzjApiRemoteDataSource(dio),
        rankCohorts: _rankCohorts,
      );
    });
  }

  Dio? _leaveDio;
  Dio get leaveDio => _leaveDio ??= _createLeaveDio();

  Dio _createLeaveDio() {
    final dio = createAppDio(
      baseUrl: 'https://wxcourse.jxufe.edu.cn',
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      userAgent: deviceProfile.userAgent,
      headers: {
        'Referer':
            'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
        'Accept': 'application/json, text/plain, */*',
      },
    );
    dio.interceptors.add(LeaveApiGuardInterceptor(dio));
    return dio;
  }

  LeaveRemoteDataSource get _leaveRemoteDataSource =>
      LeaveRemoteDataSource(
        leaveDio,
        secret: _leaveSecretOverride ?? bnAppSecret,
      );

  static const leaveFlowchart = LeaveFlowchart();

  Future<List<LeaveListRecord>> leaveList({
    required String account,
    required String guid,
  }) async => (await leaveListPage(account: account, guid: guid)).records;

  Future<LeaveListPage> leaveListPage({
    required String account,
    required String guid,
    int page = 1,
  }) async {
    try {
      return await _leaveRemoteDataSource.fetchListPage(
        guid: guid, wxUsername: account, pageNo: page,
      );
    } on LeaveApiException {
      throw KernelNetworkError('未能读取请假列表。');
    } on DioException {
      throw KernelNetworkError('未能读取请假列表。');
    }
  }

  /// Personal fields require a positive match on both applicant and record.
  /// The ordinary read keeps accepting legacy responses without those fields.
  Future<LeaveDetailInfo> leaveDetail({
    required String account,
    required String guid,
    required String instanceId,
    bool requireOwnRecord = false,
  }) async {
    final LeaveDetailInfo info;
    try {
      info = await _leaveRemoteDataSource.fetchDetail(
        guid: guid,
        wxUsername: account,
        instanceId: instanceId,
      );
    } on LeaveApiException {
      throw KernelNetworkError('未能读取请假详情。');
    } on DioException {
      throw KernelNetworkError('未能读取请假详情。');
    }
    if (requireOwnRecord &&
        (account.trim().isEmpty ||
            info.appliedByUsername.trim() != account.trim() ||
            instanceId.trim().isEmpty ||
            info.instanceId.trim() != instanceId.trim())) {
      throw KernelDataUnavailableError('无法核验这是所选账号的请假记录，未输出个人字段。');
    }
    return info;
  }

  Future<LeaveApprovalTimeline> leaveApprovals({
    required String account,
    required String guid,
    required String instanceId,
  }) async {
    try {
      return LeaveApprovalTimeline.loaded(
        await _leaveRemoteDataSource.fetchApprovals(
          guid: guid,
          wxUsername: account,
          instanceId: instanceId,
        ),
      );
    } on LeaveApiException {
      throw KernelNetworkError('未能读取审批记录。');
    } on DioException {
      throw KernelNetworkError('未能读取审批记录。');
    }
  }

  Future<LeaveDetailBundle> leaveDetailWithApprovals({
    required String account,
    required String guid,
    required String instanceId,
    bool requireOwnRecord = false,
  }) async {
    final info = await leaveDetail(
      guid: guid,
      account: account,
      instanceId: instanceId,
      requireOwnRecord: requireOwnRecord,
    );
    try {
      final timeline = await leaveApprovals(
        account: account, guid: guid, instanceId: instanceId,
      );
      return LeaveDetailBundle(info: info, timeline: timeline);
    } on KernelNetworkError {
      // 只对非关键路径容错，保留已经查到的申请详情。
      return LeaveDetailBundle(
        info: info, timeline: const LeaveApprovalTimeline.unavailable(),
      );
    }
  }

  Future<LeaveApplicationDraftStore> leaveApplicationDraftStore() async =>
      LeaveApplicationDraftStore(await box(leaveApplicationDraftBoxName));

  Future<LeaveApplicationFlow> leaveApplicationFlow({
    required String account,
  }) async => LeaveApplicationFlowAdapter(
    account: account,
    drafts: await leaveApplicationDraftStore(),
    gatewayBuilder: () => leaveApplicationGateway(account: account),
  );

  static const leaveSubmissionRules = LeaveSubmissionRules();

  Future<LeaveApplicationGateway> leaveApplicationGateway({
    required String account,
  }) async => LeaveApplicationGateway(
    guid: await platformGuid(),
    account: account,
    remote: LeaveApplicationRemoteDataSource(
      leaveDio,
      secret: _leaveSecretOverride ?? bnAppSecret,
    ),
  );

  /// Fetch the official signed leave certificate using the same account/GUID
  /// selection as the GUI. Both presentation adapters call this capability.
  Future<LeaveOfficialProof> leaveOfficialProof({
    required String account,
    required LeaveDetailInfo info,
  }) async {
    if (!info.hasOfficialProof) {
      throw KernelDataUnavailableError('仅审批通过的请假记录可以下载电子签章证明。');
    }
    if (await platformGuid() == null) {
      throw KernelDataUnavailableError('未配置平台标识（GUID），无法读取请假证明。');
    }
    try {
      return await _leaveRemoteDataSource.fetchOfficialProof(
        wxUsername: info.appliedByUsername.isEmpty
            ? account
            : info.appliedByUsername,
        instanceId: info.instanceId,
        name: info.appliedByName,
        applyDate: info.applyDate,
      );
    } on LeaveApiException catch (error) {
      throw KernelNetworkError(error.message);
    }
  }

  Future<LeaveProofExport> buildLeaveProofExport(
    LeaveOfficialProof proof,
    LeaveProofFormat format,
  ) => exportLeaveProof(proof, format);

  /// Prepare an attachment preview without reading or changing the draft.
  Future<LeaveCompressedMaterial> prepareCompressedLeaveMaterial(
    Uint8List bytes, {
    required int maxBytes,
  }) => compressLeaveMaterial(bytes, maxBytes: maxBytes);

  // ─────────────────────────── 综合服务平台 ───────────────────────────

  Dio? _sspDio;
  Dio get sspDio =>
      _sspDio ??= createSspDio(userAgent: deviceProfile.userAgent);

  Future<SspAuthRepository> _sspAuth(String account) => _repo(
    'sspAuth@$account',
    () async => SspAuthRepository(
      localDataSource: SspAuthLocalDataSource(await box(sspAuthBoxName)),
      remoteDataSource: SspAuthRemoteDataSource(sspDio),
      authRepository: await authRepository(account: account),
    ),
  );

  Future<VolunteerHoursRepository> volunteerHoursRepository(String account) =>
      _repo(
        'volunteer@$account',
        () async => VolunteerHoursRepository(
          sspAuthRepository: await _sspAuth(account),
          remoteDataSource: VolunteerHoursRemoteDataSource(sspDio),
        ),
      );

  /// GUI dashboard and CLI overview share the same volunteer-hours projection.
  Future<VolunteerHoursStats> dashboardVolunteerHours({
    required String account,
    required DateTime now,
  }) => _refreshVolunteerHoursForYear(account, _dashboardVolunteerYear(now));

  Future<VolunteerHoursStats> _refreshVolunteerHoursForYear(
    String account,
    int xn, {
    bool saveUndated = true,
  }) async {
    final activities = await (await volunteerHoursRepository(
      account,
    )).fetchActivities(account);
    final table = await schoolTimeTable(xn);
    final stats = volunteerHoursStats(activities, xn: xn, table: table);
    // Dashboard can use an undated response for its all-time total; year-only
    // consumers should not replace a usable year snapshot with unknown data.
    if (stats.yearKnown || saveUndated) {
      await writeVolunteerHoursSnapshot(account, stats, DateTime.now());
    }
    return stats;
  }

  /// Only use a fresh snapshot for this same account and teaching year.
  Future<({VolunteerHoursStats value, DateTime savedAt})?>
  cachedDashboardVolunteerHours({
    required String account,
    required DateTime now,
  }) => readVolunteerHoursSnapshot(account, _dashboardVolunteerYear(now));

  int _dashboardVolunteerYear(DateTime now) =>
      currentSchoolTerm(now, terms: wxcalOfflineToDomain()).xn;

  Future<SecondClassCreditRepository> secondClassRepository(String account) =>
      _repo(
        'secondClass@$account',
        () async => SecondClassCreditRepository(
          sspAuthRepository: await _sspAuth(account),
          remoteDataSource: SecondClassCreditRemoteDataSource(sspDio),
        ),
      );

  Future<JhReadRepository> jhReadRepository(String account) => _repo(
    'jhRead@$account',
    () async => JhReadRepository(
      sspAuthRepository: await _sspAuth(account),
      remoteDataSource: JhReadRemoteDataSource(sspDio),
    ),
  );

  /// SSP searches by name, but the repository only returns exact student IDs.
  Future<List<JhReadRecord>> jhReadRecords({required String account}) async {
    if (account.isEmpty) {
      throw KernelDataUnavailableError('请先登录后再查看蛟湖阅读情况');
    }
    final name = (await savedAccount(account))?.displayName.trim() ?? '';
    if (name.isEmpty) {
      throw KernelDataUnavailableError('本机账号记录没有学生姓名。');
    }
    return (await jhReadRepository(account)).fetchReadRecords(
      account: account,
      studentName: name,
    );
  }

  Future<CompetitionRepository> competitionRepository(String account) => _repo(
    'competition@$account',
    () async => CompetitionRepository(
      sspAuthRepository: await _sspAuth(account),
      remoteDataSource: CompetitionRemoteDataSource(sspDio),
      readStudentNumber: (account) async =>
          (await _cachedOwnedStudentInfo(account))?.serialNo.trim(),
    ),
  );

  Future<String> _ensureEhallTgc({
    required String? account,
    required bool allowMfa,
  }) async {
    final auth = await authRepository(account: account);
    final result = await auth.ensureTgcFor(
      ehallCasLoginUrl,
      allowMfa: allowMfa,
    );
    return result.fold((failure) {
      if (failure is AuthSessionFailure) {
        final problem = failure.problem;
        throw KernelAuthError('智慧江财：${problem.message}。', sessionProblem: problem);
      }
      final message = failure.message ?? '';
      if (message.contains('DioException') ||
          message.contains('SocketException') ||
          message.contains('HandshakeException') ||
          message.contains('超时')) {
        throw KernelNetworkError();
      }
      throw KernelAuthError('智慧江财认证未成功，请先在 App 或 CLI 完成登录。');
    }, (tgc) => tgc);
  }

  /// 内嵌浏览器先写入 CAS 凭据，再从门户入口走完整跳转链。
  Future<EmbeddedWebRequest> prepareEhallWebRequest({
    required String account,
  }) => _prepareEhallBrowserRequest(account: account, allowMfa: true);

  Future<EmbeddedWebRequest> _prepareEhallBrowserRequest({
    required String? account,
    required bool allowMfa,
  }) async {
    final tgc = await _ensureEhallTgc(account: account, allowMfa: allowMfa);
    return EmbeddedWebRequest(
      title: '智慧江财',
      url: ehallLoginEntryUrl,
      cookies: [casTgcCookie(tgc)],
      // 门户与 CAS 按 UA 分版；此选项只影响移动端 WebView。
      mobileBrowser: true,
    );
  }

  /// 使用 GUI 共用的 CAS 登录态请求智慧江财只读页面，不导出凭据。
  /// CLI 参数校验与默认值也经由此内核接口，避免前端依赖门户数据实现。
  String get ehallPortalHomeUrl => ehallPortalUrl;

  int get ehallDefaultMaxBodyBytes => EhallHttpClient.defaultMaxBodyBytes;

  Uri? ehallRequestTarget(String value) => EhallHttpClient.parseTarget(value);

  Future<EhallHttpResponse> requestEhall({
    required String account,
    required String url,
    required int maxBodyBytes,
  }) async {
    final tgc = await _ensureEhallTgc(account: account, allowMfa: false);
    try {
      return await ehallHttpClient.request(
        url,
        tgc: tgc,
        maxBodyBytes: maxBodyBytes,
      );
    } on EhallAuthException {
      throw KernelAuthError('智慧江财门户会话已失效，请重新登录。');
    } on DioException {
      throw KernelNetworkError();
    } on EhallRedirectException {
      throw KernelNetworkError();
    }
  }

  /// Starts a separate headless browser using the same CAS account session.
  /// The TGC stays inside the kernel/session bootstrap and is never serialized.
  Future<({EhallBrowserSession session, String url})> openEhallBrowserSession({
    String? account,
    bool allowActions = false,
  }) async {
    final request = await _prepareEhallBrowserRequest(
      account: account,
      allowMfa: false,
    );
    return EhallBrowserSession.launch(
      request: request,
      allowActions: allowActions,
    );
  }

  /// Opens an isolated browser for the same authenticated learning-space
  /// session used by the GUI. Learning-space cookies remain memory-only.
  Future<({ChaoxingBrowserSession session, String url})>
  openChaoxingBrowserSession({
    String? account,
    bool allowActions = false,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    if (acct.isEmpty) {
      throw KernelAuthError(
        '请先登录学习通账号，再打开学习空间浏览器。',
        sessionProblem: AuthSessionProblem.missingSession,
      );
    }
    try {
      final cookies = await (await chaoxingRepository(
        account: acct,
      )).learningSpaceBrowserCookies();
      final session = ChaoxingBrowserSession(
        driver: await ChaoxingCdpBrowserDriver.launch(cookies: cookies),
        allowActions: allowActions,
      );
      try {
        final url = await session.goHome();
        return (session: session, url: url);
      } catch (_) {
        try {
          await session.close();
        } catch (_) {
          // Do not replace the initial navigation error with a cleanup error.
        }
        rethrow;
      }
    } on ChaoxingBrowserAuthenticationRequired catch (error) {
      throw KernelAuthError('学习空间仍停在登录页面，未能建立浏览会话。', cause: error);
    } on ChaoxingCasSessionException catch (error) {
      throw KernelAuthError(
        error.message,
        cause: error,
        sessionProblem: error.sessionProblem,
      );
    } on ChaoxingChallengedException {
      throw KernelChallengeError();
    } on ChaoxingSessionException catch (error) {
      throw KernelAuthError('学习通认证未成功，请先在 App 或 CLI 完成登录。', cause: error);
    }
  }

  // ─────────────────────────── IMS 会话 ───────────────────────────

  final Map<String, ImsSession> _sessions = {};

  Future<ImsAuthLocalDataSource> imsSessionStore() => _repo(
    'imsSessionStore',
    () async => ImsAuthLocalDataSource(await box(imsAuthBoxName)),
  );

  /// 取某个账号的 **IMS 会话**（全内核唯一一份 / 账号）。
  ///
  Future<ImsSession> imsSession({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    if (acct.isEmpty) {
      throw StateError('还没有选中账号：先 `sjxufe login`，或本地已有登录态时用 `--account <学号>`');
    }
    return imsSessionForAccount(acct);
  }

  /// 给已解析账号的前端同步取会话；GUI 首帧允许空账号。
  /// 只有使用会话时才读取 Hive 或调用 CAS，构造 Dio 不需要等待。
  ImsSession imsSessionForAccount(String account) {
    final acct = account.trim();
    return _sessions.putIfAbsent(acct, () {
      final built = createImsDio(deviceProfile);
      final created = ImsSession(
        account: acct,
        dio: built.dio,
        store: _LazyImsSessionStore(imsSessionStore),
        resolveRedirect: () => _resolveImsRedirect(acct),
      );
      built.interceptor.setRefreshCallback(created.renew);
      return created;
    });
  }

  Future<({String url, String? gid})> _resolveImsRedirect(
    String account,
  ) async {
    final cas = await authRepository(account: account);
    final result = await cas.getImsRedirectInfo();
    return result.fold(
      (failure) =>
          throw KernelAuthError('取教务回跳地址失败：${failure.message}', cause: failure),
      (info) => (url: info.$1, gid: info.$2),
    );
  }

  /// IMS 门面（成绩 / 课表 / 学籍等仓库要的那一个）。
  Future<ImsAuthRepository> imsAuth({String? account}) async =>
      ImsAuthRepository(await imsSession(account: account));

  /// 当前会话持有的 IMS Dio（教务系数据源都用它）。
  Future<Dio> imsDio({String? account}) async =>
      (await imsSession(account: account)).dio;

  // ─────────────────────────── 仓库（按账号缓存） ───────────────────────────

  final Map<String, Future<Object>> _repos = {};

  /// 选课的会话与数据源都按账号隔离，由两个前端共享装配。
  Future<CourseSelectionRepository> courseSelectionRepository({
    required String account,
  }) {
    final session = imsSessionForAccount(account);
    return _repo('courseSelection@${session.account}', () async {
      return CourseSelectionRepository(
        remote: CourseSelectionRemoteDataSource(session.dio),
        ticket: session.ensureReady,
        session: session,
      );
    });
  }

  /// GUI 与 CLI 共用的选课读写用例；确认交互与输出由各前端负责。
  Future<CourseSelectionApplication> courseSelectionApplication({
    required String account,
  }) async {
    final acct = account.trim();
    return _repo('courseSelectionApplication@$acct', () async {
      return CourseSelectionApplication(
        repository: await courseSelectionRepository(account: acct),
        resolveStudentId: (session) =>
            courseSelectionStudentId(account: acct, session: session),
        resolveRegisteredStudentId: () => _registeredSelectionStudentId(acct),
      );
    });
  }

  /// 选课请求学号：优先教务选课会话的 `xh`，缺失时回退本人学籍 `serialNo`。
  /// GUI 与 CLI 共用此规则，调用方不得自行传入或推断学号。
  Future<String> courseSelectionStudentId({
    required String account,
    required SelectionSession session,
  }) async {
    if (session.xh.isNotEmpty) return session.xh;
    return _registeredSelectionStudentId(account);
  }

  // 提交选课会校验学籍序号，不能使用轮次返回的模板账号。
  Future<String> _registeredSelectionStudentId(String account) async {
    final repository = await studentInfoRepository(account: account);
    final info = repository.getCachedStudentInfo().fold(
      (_) => null,
      (value) => value,
    );
    // 旧版无账号缓存可能被首个打开的账号迁入，不能只凭 box 名认定归属。
    return info?.userId.trim() == account.trim()
        ? info?.serialNo.trim() ?? ''
        : '';
  }

  /// 入学以来正选结果；没有本人学号时抛出 SelectionQueryUnavailable。
  /// GUI 可复用正选轮次 provider 已读取的会话，避免重复请求。
  Future<SelectionResult> courseSelectionHistory({
    required String account,
    SelectionSession? planSession,
  }) async => (await courseSelectionApplication(
    account: account,
  )).history(planSession: planSession);

  Future<T> _repo<T extends Object>(String key, Future<T> Function() build) {
    final existing = _repos[key];
    if (existing != null) return existing.then((v) => v as T);
    final future = build();
    _repos[key] = future;
    return future;
  }

  /// 打开一个**类型化** box（培养方案用的是 `Box<Curriculum>`，适配器见
  /// `core/storage/hive_adapters.dart`）。
  Future<Box<T>> typedBox<T>(String name) => openHiveBox<T>(name, dataDir: _hiveDir);

  /// 成绩仓库。装配口径 = `grades_repository_provider.dart`。
  Future<GradesRepository> gradesRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('grades@$acct', () async {
      return GradesRepository(
        remoteDataSource: GradesRemoteDataSource(await imsDio(account: acct)),
        htmlParser: GradesHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
        localDataSource: GradesLocalDataSource(
          await accountBox(gradesCacheBoxName, account: acct),
        ),
      );
    });
  }

  /// 加权成绩 / 排名仓库。装配口径 = `weighted_grade_repository_provider.dart`。
  Future<WeightedGradeRepository> weightedGradeRepository({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('weighted@$acct', () async {
      return WeightedGradeRepository(
        account: acct,
        remoteDataSource: WeightedGradeRemoteDataSource(
          await imsDio(account: acct),
        ),
        htmlParser: WeightedGradeHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// Read the persisted IMS rank result without constructing a remote client.
  Future<({WeightedGrade value, DateTime savedAt})?> cachedWeightedGrade({
    required String account,
    required int typeId,
  }) => weightedGradeSnapshotStore.read(
    weightedGradeSnapshotKey(account.trim(), typeId),
  );

  Future<GradeRankings> cachedGradeRankings({
    required String account,
    required WeightedGrade grade,
  }) async {
    final counts = await _rankCohorts.read(account.trim());
    return GradeRankings(
      grade,
      peerCounts: counts.peerCounts,
      gradeCollegeCount: counts.gradeCollegeCount,
    );
  }

  /// 成绩页排名的补充人数；数据中心失败不影响教务已返回的名次。
  Future<GradeRankings> gradeRankings({
    required String account,
    required WeightedGrade grade,
  }) async {
    Future<T?> tryCount<T>(Future<T> Function(DataCenterRepository) load) async {
      try {
        return await load(await dataCenterRepository(account: account));
      } catch (_) {
        return null;
      }
    }

    final peers = tryCount((repo) =>
        repo.fetchPeerCounts(account, keys: GradeRankings.peerCountKeys));
    final gradeCollege = tryCount((repo) =>
        repo.fetchPeerCount(account, DzjPeerDimension.gradeCollege));
    return GradeRankings(
      grade,
      peerCounts: await peers ?? const {},
      gradeCollegeCount: await gradeCollege,
    );
  }

  /// 学籍仓库。装配口径 = `student_info_repository_provider.dart`。
  Future<StudentInfoRepository> studentInfoRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('studentInfo@$acct', () async {
      return StudentInfoRepository(
        account: acct,
        localDataSource: StudentInfoLocalDataSource(
          await accountBox('studentInfo', account: acct),
        ),
        remoteDataSource: StudentInfoRemoteDataSource(
          await imsDio(account: acct),
        ),
        xmlParser: const StudentInfoXmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// Reads only the selected account's student record with shared cache/refresh policy.
  Future<StudentInfoReadResult> readStudentInfo({
    required String account,
    required bool offline,
    bool refresh = false,
  }) async {
    final acct = account.trim();
    final repository = await studentInfoRepository(account: acct);
    if (offline || !refresh) {
      final cached = repository.getCachedStudentInfo();
      final info = cached.fold((_) => null, (value) => value);
      if (info != null) return StudentInfoReadResult.loaded(info, 'cache');
      if (cached.isLeft()) {
        final failure = cached.swap().getOrElse(() => UnknownFailure());
        if (failure is StudentInfoAccountMismatch) {
          return const StudentInfoReadResult.accountMismatch();
        }
      }
    }
    if (offline) return const StudentInfoReadResult.cacheMiss();

    final fetched = await repository.getStudentInfo(forceRefresh: true);
    return fetched.fold((failure) {
      if (failure is StudentInfoAccountMismatch) {
        return const StudentInfoReadResult.accountMismatch();
      }
      return StudentInfoReadResult.failed(failure.message ?? '未知错误');
    }, (info) => StudentInfoReadResult.loaded(info, 'network'));
  }

  /// Optional «我的» additions; each remote source may fail independently.
  Future<StudentProfileSourceData> studentProfileSources(String account) async {
    final acct = account.trim();
    Future<Map<String, String>> read({required bool basic}) async {
      try {
        final repository = await dataCenterRepository(account: acct);
        return basic
            ? await repository.fetchBasicInfo(acct, allowMfa: false)
            : await repository.fetchMyFields(acct, allowMfa: false);
      } catch (_) {
        return const {};
      }
    }

    final values = await Future.wait([read(basic: true), read(basic: false)]);
    return (basicInfo: values[0], myFields: values[1]);
  }

  Future<bool> hasAccountAvatarFile(String account) async =>
      (await accountAvatars()).read(account).path != null;

  Dio? _ticeDio;
  TiceRemoteDataSource? _ticeRemoteDataSource;

  Dio get ticeDio => _ticeDio ??= TiceRemoteDataSource.createDio();

  TiceRemoteDataSource get ticeRemoteDataSource =>
      _ticeRemoteDataSource ??= TiceRemoteDataSource(dio: ticeDio);

  Future<StudentInfo?> _cachedOwnedStudentInfo(String account) async {
    final repo = await studentInfoRepository(account: account);
    final info = repo.getCachedStudentInfo().fold(
      (_) => null,
      (value) => value,
    );
    // 旧版无账号缓存可能被首个打开的账号迁入，目录名本身不能证明归属。
    if (info == null || info.userId.trim() != account.trim()) return null;
    return info;
  }

  /// 只读取指定账号自己的学籍，不用登录号猜测体测学号。
  Future<TiceStudentProfile?> cachedTiceProfile(String account) async {
    return (await read(account))?.profile;
  }

  /// Reads the selected account's owned student profile and requested fitness
  /// years. Online fitness reads may opt into a verified profile refresh.
  /// Successful remote rows must identify the same student.
  @override
  Future<TiceAccountRead?> read(
    String account, {
    Iterable<int> years = const [],
    bool allowProfileRefresh = false,
  }) async {
    final acct = account.trim();
    if (acct.isEmpty) return null;
    var info = await _cachedOwnedStudentInfo(acct);
    if (info == null && allowProfileRefresh) {
      final repository = await studentInfoRepository(account: acct);
      final refreshed = await repository.refreshVerifiedStudentInfo();
      info = refreshed.fold(
        (_) => null,
        (value) => value.userId.trim() == acct ? value : null,
      );
    }
    if (info == null) return null;
    final profile = TiceStudentProfile.fromStudentInfo(info);
    if (profile.stuNum.isEmpty) return null;
    final results = await _queryOwnedTiceYears(
      profile,
      years.toSet().toList()..sort(),
    );
    return TiceAccountRead(profile: profile, results: results);
  }

  Future<Map<int, TiceResult>> _queryOwnedTiceYears(
    TiceStudentProfile profile,
    List<int> years,
  ) async {
    if (years.isEmpty) return const {};
    final results = await ticeRemoteDataSource.queryYears(profile.stuNum, years);
    for (final result in results.values) {
      final returnedStudent = result.info?.stuNum.trim();
      if ((result.ok || (returnedStudent?.isNotEmpty ?? false)) &&
          returnedStudent != profile.stuNum) {
        throw const TiceRequestException('无法确认体测成绩为当前账号本人。');
      }
    }
    return Map.unmodifiable(results);
  }

  /// Reads one test year using only the student identity owned by [account].
  /// Callers never provide a student number; a missing profile returns null.
  Future<TiceResult?> ticeYearResult(String account, int year) async {
    return (await read(account, years: [year]))?.results[year];
  }

  /// 综测学年用结束年；实测对应此学年开始那一年的秋季窗口。
  /// 只查有本账号学籍缓存的本人，不用登录号猜测学号。
  Future<({double? score, String message})?> zcTiceReading(
    String account,
    int yearEnd,
  ) async {
    final testYear = yearEnd - 1;
    final result = await ticeYearResult(account, testYear);
    if (result == null) return null;
    final score = result.ok ? result.resultForYear(testYear)?.totalScore : null;
    return (
      score: score != null && score.isFinite ? score.clamp(0, 100).toDouble() : null,
      message: result.message.isNotEmpty ? result.message : '无该学年有效体测成绩',
    );
  }

  /// GUI/CLI shared four-year graduation score, including persisted estimate overrides.
  Future<TiceOverallReadResult?> ticeOverallReport(
    String account, {
    required int currentYear,
  }) async {
    final profile = await cachedTiceProfile(account);
    if (profile == null) return null;
    return TiceOverallApplicationService(
      readResults: (years) => _queryOwnedTiceYears(profile, years),
      readEstimateScores: _readTiceEstimateScores,
    ).read(profile: profile, currentYear: currentYear);
  }

  Future<Map<TiceItemKind, double>> _readTiceEstimateScores(
    String studentNumber,
    int year,
  ) async {
    final estimates = await box(ticeEstimateBoxName);
    return ticeEstimateScoresFromJson(
      estimates.get(ticeEstimateStateKey),
      studentNumber: studentNumber,
      year: year,
    );
  }

  /// 读取指定账号、指定学年的 GUI/CLI 共用体测估分。
  ///
  /// 返回 null 表示本地没有足以确认体测学号归属的学籍缓存；这和“有画像但
  /// 没有任何估分”不同，后者返回空 map。
  Future<Map<TiceItemKind, TiceEstimate>?> ticeEstimates(
    String account, {
    required int year,
  }) async {
    final profile = await cachedTiceProfile(account);
    if (profile == null) return null;
    final estimates = await box(ticeEstimateBoxName);
    return ticeEstimatesForYear(
      ticeEstimatesFromJson(estimates.get(ticeEstimateStateKey)),
      studentNumber: profile.stuNum,
      year: year,
    );
  }

  /// 写入一项 GUI/CLI 共用体测估分。
  Future<void> putTiceEstimate(
    String account, {
    required int year,
    required TiceItemKind kind,
    required TiceEstimate estimate,
  }) async {
    final profile = await cachedTiceProfile(account);
    if (profile == null) {
      throw KernelDataUnavailableError('未找到可确认属于本人的体测学号。');
    }
    final estimatesBox = await box(ticeEstimateBoxName);
    final entries = ticeEstimatesFromJson(
      estimatesBox.get(ticeEstimateStateKey),
    );
    final key = ticeEstimateEntryKey(profile.stuNum, year, kind);
    if (estimate.isEmpty) {
      entries.remove(key);
    } else {
      entries[key] = estimate;
    }
    await estimatesBox.put(ticeEstimateStateKey, ticeEstimatesToJson(entries));
  }

  /// 删除一项估分，返回是否真的删除了已有条目。
  Future<bool> removeTiceEstimate(
    String account, {
    required int year,
    required TiceItemKind kind,
  }) async {
    final profile = await cachedTiceProfile(account);
    if (profile == null) {
      throw KernelDataUnavailableError('未找到可确认属于本人的体测学号。');
    }
    final estimatesBox = await box(ticeEstimateBoxName);
    final entries = ticeEstimatesFromJson(
      estimatesBox.get(ticeEstimateStateKey),
    );
    final removed = entries.remove(
      ticeEstimateEntryKey(profile.stuNum, year, kind),
    );
    if (removed == null) return false;
    await estimatesBox.put(ticeEstimateStateKey, ticeEstimatesToJson(entries));
    return true;
  }

  /// 删除指定账号指定学年的全部估分，返回是否真的删除了条目。
  Future<bool> removeTiceEstimateYear(
    String account, {
    required int year,
  }) async {
    final profile = await cachedTiceProfile(account);
    if (profile == null) {
      throw KernelDataUnavailableError('未找到可确认属于本人的体测学号。');
    }
    final estimatesBox = await box(ticeEstimateBoxName);
    final entries = ticeEstimatesFromJson(
      estimatesBox.get(ticeEstimateStateKey),
    );
    final prefix = profile.stuNum + '|' + year.toString() + '|';
    final before = entries.length;
    entries.removeWhere((key, _) => key.startsWith(prefix));
    if (entries.length == before) return false;
    await estimatesBox.put(ticeEstimateStateKey, ticeEstimatesToJson(entries));
    return true;
  }

  /// 在线课表仓库：GUI 主课表与 CLI 共用教务会话、数据源和解析器。
  Future<ScheduleRepository> onlineScheduleRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo(
      'scheduleOnline@$acct',
      () async => ScheduleRepository(
        imsAuthRepo: await imsAuth(account: acct),
        remoteDataSource: ScheduleRemoteDataSource(await imsDio(account: acct)),
        htmlParser: ScheduleHtmlParser(),
      ),
    );
  }

  /// 课表的缓存外层，底层在线仓库由内核统一装配。
  Future<ScheduleCacheRepository> scheduleRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo(
      'schedule@$acct',
      () async => ScheduleCacheRepository(
        await onlineScheduleRepository(account: acct),
      ),
    );
  }

  /// Account-scoped schedule use cases shared by GUI and CLI.
  Future<ScheduleApplication> scheduleApplication({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo(
      'scheduleApplication@$acct',
      () async => ScheduleApplication(
        repository: await scheduleRepository(account: acct),
        studentIds: () => _accountScheduleIds(acct),
      ),
    );
  }

  Future<List<String>> _accountScheduleIds(String account) async {
    final info = await _cachedOwnedStudentInfo(account);
    final serial = info?.serialNo.trim() ?? '';
    return {if (serial.isNotEmpty) serial, account}.toList();
  }

  /// 只用本人可证明的缓存键：教务主课表以学籍里的 xh 为键，首页旧缓存以登录号为键。
  Future<CachedSchedule?> readAccountScheduleCache({
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    final acct = account.trim();
    if (acct.isEmpty) return null;
    return (await scheduleApplication(account: acct)).cached(term: term);
  }

  /// The settings card counts distinct course names on the original timetable,
  /// independent of display switches, holiday effects and local reschedules.
  Future<({({int xn, int xq}) term, ({int saturday, int sunday})? counts})>
  scheduleWeekendSummary({required String account, required DateTime now}) async {
    final term = currentSchoolTerm(now, terms: offlineSemesterTerms());
    final cached = await readAccountScheduleCache(account: account, term: term);
    return (
      term: term,
      counts: cached == null ? null : (
        saturday: scheduleDayCourseCount(cached.entries, scheduleSaturdayIndex),
        sunday: scheduleDayCourseCount(cached.entries, scheduleSundayIndex),
      ),
    );
  }

  /// 线上优先使用主课表的教务序号；失败时仅降级到本账号的缓存。
  Future<CachedSchedule> refreshAccountSchedule({
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    final acct = account.trim();
    return (await scheduleApplication(account: acct)).refresh(term: term);
  }

  /// Compute the foreground dashboard without reading or updating a launcher.
  Future<HomeWidgetSnapshot> _homeWidgetDashboardPreview({
    required String account,
    required DateTime now,
    required bool cachedOnly,
    void Function(String label, Object error)? onReadFailure,
  }) => homeWidgetDashboard(
    clock: () => now,
    onReadFailure: onReadFailure,
    electricity: () async => (await _readWidgetElectricity(account, cachedOnly))?.balance,
    netBalance: () async {
      final guid = await platformGuid();
      return cachedOnly
          ? (await cachedNetFeeSummary(account, guid))?.balance
          : (await refreshNetFeeSummary(account, guid)).balance;
    },
    weightedGrade: () async => (await _readWidgetGrade(account, cachedOnly))?.grade,
    volunteerHours: () async => cachedOnly
        ? (await cachedDashboardVolunteerHours(account: account, now: now))?.value.total
        : (await dashboardVolunteerHours(account: account, now: now)).total,
    todayCount: () async {
      final terms = offlineSemesterTerms();
      final term = currentSchoolTerm(now, terms: terms);
      final schedule = cachedOnly
          ? await readAccountScheduleCache(account: account, term: term)
          : await refreshAccountSchedule(account: account, term: term);
      if (schedule == null) return null;
      final effects = (await calendarEffects(cachedOnly: cachedOnly)).index;
      return dashboardTodayCourses(
        entries: schedule.entries,
        reschedules: await reschedulesFor(
          account: account, year: '${term.xn}', semester: '${term.xq}',
        ),
        date: now,
        week: resolveTeachingWeek(now, terms: terms, forTerm: term)?.week ??
            effects.weekOf(now),
        calendar: ScheduleCalendarContext(effects: effects),
      ).length;
    },
  );

  /// Compute the foreground widget without touching platform state.
  Future<HomeWidgetSnapshot> homeWidgetPreview({
    required HomeWidgetMetric metric,
    required String account,
    required DateTime now,
    required bool cachedOnly,
    void Function(String label, Object error)? onReadFailure,
  }) => switch (metric) {
    HomeWidgetMetric.dashboard => _homeWidgetDashboardPreview(
      account: account, now: now, cachedOnly: cachedOnly, onReadFailure: onReadFailure,
    ),
    HomeWidgetMetric.electricity => homeWidgetElectricity(
      read: () => _readWidgetElectricity(account, cachedOnly),
      clock: () => now,
      onReadFailure: onReadFailure,
    ),
    HomeWidgetMetric.grades => homeWidgetGrades(
      read: () => _readWidgetGrade(account, cachedOnly),
      clock: () => now,
      onReadFailure: onReadFailure,
    ),
  };

  Future<HomeWidgetElectricity?> _readWidgetElectricity(
    String account, bool cachedOnly,
  ) async {
    final room = await electricityBinding(account);
    if (room == null) return null;
    if (cachedOnly) {
      final cached = await cachedElectricityBalance(account, room.roomId);
      if (cached == null) throw KernelDataUnavailableError('没有该宿舍的余额缓存');
      return cached.value;
    }
    final reading = await refreshElectricityBalance(account, room, persistSnapshot: false);
    return (roomNo: reading.roomNo, balance: reading.balance, unit: reading.unit);
  }

  Future<WeightedGrade?> _readWidgetGrade(String account, bool cachedOnly) async {
    if (cachedOnly) {
      final cached = await cachedWeightedGrade(account: account, typeId: 1);
      if (cached == null) throw KernelDataUnavailableError('没有该账号的课程加权缓存');
      return cached.value;
    }
    return (await weightedGradeRepository(account: account)).readRanking(typeId: 1);
  }

  /// 节次时间表（作息时间）：GUI 与 CLI 共用教务公开页的匿名连接。
  late final periodTableRepository = PeriodTableRepository(
    remote: PeriodTableRemoteDataSource(schoolCalendarDio),
    parser: PeriodTableHtmlParser(),
  );

  /// Shared reminder calculation. Never refreshes course or period-table data.
  /// The GUI may supply its current calendar effect index; CLI uses the bundle.
  Future<ClassReminderPlan> classReminderPlan({
    required String account,
    required DateTime now,
    ClassReminderPrefs? preferences,
    CalendarDayEffectIndex? Function()? calendarEffects,
  }) async {
    final prefs = preferences ?? ClassReminderPrefs.decode(
      (await openSchedulePrefsBox()).get(classReminderPrefsKey),
    );
    if (!prefs.enabled) {
      return ClassReminderPlan(
        status: ClassReminderPlanStatus.disabled,
        lead: prefs.lead,
        reminders: const [],
      );
    }
    if (account.trim().isEmpty) {
      return ClassReminderPlan(
        status: ClassReminderPlanStatus.noAccount,
        lead: prefs.lead,
      );
    }

    final terms = offlineSemesterTerms();
    final term = currentSchoolTerm(now, terms: terms);
    final week = resolveTeachingWeek(now, terms: [
      for (final candidate in terms)
        if (candidate.xn == term.xn && candidate.xq == term.xq) candidate,
    ]);
    if (week == null) {
      return ClassReminderPlan(
        status: ClassReminderPlanStatus.calendarUnavailable,
        lead: prefs.lead,
        term: term,
      );
    }
    final schedule = await readAccountScheduleCache(account: account, term: term);
    if (schedule == null) {
      return ClassReminderPlan(
        status: ClassReminderPlanStatus.scheduleUnavailable,
        lead: prefs.lead,
        term: term,
        teachingWeek: week.week,
      );
    }

    final (table, reschedules) = await (
      periodTableRepository.getTable(xn: term.xn, xq: term.xq, cachedOnly: true),
      reschedulesFor(account: account, year: '${term.xn}', semester: '${term.xq}'),
    ).wait;
    return ClassReminderPlan(
      status: ClassReminderPlanStatus.ready,
      lead: prefs.lead,
      term: term,
      teachingWeek: week.week,
      reminders: List.unmodifiable(classStartRemindersFor(
        entries: schedule.entries,
        table: table,
        teachingWeek: week.week,
        now: now,
        lead: prefs.lead,
        reschedules: reschedules,
        calendar: ScheduleCalendarContext(
          effects: calendarEffects?.call() ?? CalendarDayEffectIndex.build(terms: terms),
        ),
      )),
    );
  }

  /// 调课记录（课程改期）仓库 —— 纯本地，按账号隔离。
  RescheduleRepository rescheduleRepositoryFor(String account) =>
      RescheduleRepository(account: account.trim());

  Future<RescheduleRepository> rescheduleRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo(
      'reschedule@$acct',
      () async => rescheduleRepositoryFor(acct),
    );
  }

  /// GUI and CLI share validation and account/term-scoped reschedule writes.
  Future<RescheduleApplication> rescheduleApplication({
    String? account,
  }) async =>
      RescheduleApplication(await rescheduleRepository(account: account));

  /// 某学期的调课记录（纯本地；没有记录时返回空列表）。
  ///
  /// 装配口径 = `dashboard_providers.dart` 的「先 ensureLoaded 再 recordsOf」，
  /// 只是这里直接读仓库、不再经过 `RescheduleStore`（那个 store 是 ChangeNotifier，
  /// 属 Flutter 侧）。
  Future<List<Reschedule>> reschedulesFor({
    String? account,
    required String year,
    required String semester,
  }) async {
    final application = await rescheduleApplication(account: account);
    return application.list(year: year, semester: semester);
  }

  /// 校历效应索引（假期 / 补课 / 调课）。CLI 在线模式实时优先、失败回退，
  /// `--cached` 则严格只用内置快照，不发校历请求。
  Future<({CalendarDayEffectIndex index, bool isLive})> calendarEffects({
    bool cachedOnly = false,
  }) async {
    final snapshot = await wxcalArrangements(cachedOnly: cachedOnly);
    return (
      index: CalendarDayEffectIndex.build(terms: snapshot.terms),
      isLive: snapshot.isLive,
    );
  }

  /// GUI provider 与 CLI 共用此数据源；在第一次使用时才装配。
  late final electricityDataSource = ElectricityRemoteDataSource(wxCourseDio);

  ElectricityRechargeApplication electricityRechargeApplication({
    ElectricityRemoteDataSource? source,
  }) => ElectricityRechargeApplication(source ?? electricityDataSource);

  /// Read the exact room selected by the caller, without changing local memory
  /// or substituting a cached balance for a failed live read.
  Future<ElectricityBalance> readElectricityRoomBalance({
    required String account,
    required int roomId,
    ElectricityRemoteDataSource? source,
  }) => (source ?? electricityDataSource).fetchBalance(
    username: account, roomId: roomId,
  );

  /// Read one history page for the exact account and room chosen by the caller.
  /// Only a successful read can return an empty page.
  Future<({List<ChargingRecord> records, int total})> readElectricityChargingRecords({
    required String account,
    required int roomId,
    int page = 1,
    int pageSize = defaultElectricityChargingRecordsPageSize,
    ElectricityRemoteDataSource? source,
  }) async {
    try {
      final (records, total) = await (source ?? electricityDataSource)
          .fetchChargingRecords(
            username: account, roomId: roomId, pageNum: page, pageSize: pageSize,
          );
      return (
        records: List<ChargingRecord>.unmodifiable(records.take(pageSize)),
        total: total,
      );
    } on ElectricityApiException {
      throw const ElectricityChargingRecordsException.unavailable();
    } on DioException {
      throw const ElectricityChargingRecordsException.connection();
    } on FormatException {
      throw const ElectricityChargingRecordsException.invalidResponse();
    }
  }

  /// The detail page only auto-queries after a room has been remembered.
  /// With an open recharge session, use the school's room for both reads;
  /// a failed lookup must not silently switch the query to a different room.
  Future<({RoomBindingRecord remembered, int roomId, ElectricityBoundRechargeRoom? rechargeRoom})?>
  electricityScreenRoom(
    String account, {
    ElectricityRechargeAccount? recharge,
  }) async {
    final remembered = await electricityBinding(account);
    if (remembered == null) return null;
    try {
      final target = await electricityReadbackRoom(remembered.roomId, recharge: recharge);
      return (
        remembered: remembered,
        roomId: target.roomId,
        rechargeRoom: target.rechargeRoom,
      );
    } on ElectricityApiException catch (error) {
      if (!error.needsRoomBinding) rethrow;
      throw ElectricityScreenBindingException(remembered, error);
    }
  }

  /// A recharge session determines the read target. If its lookup fails,
  /// propagate the failure rather than reading a different directory room.
  Future<({int roomId, ElectricityBoundRechargeRoom? rechargeRoom})>
  electricityReadbackRoom(int directoryRoomId, {ElectricityRechargeAccount? recharge}) async {
    final rechargeRoom = await recharge?.boundRoom();
    return (
      roomId: rechargeRoom?.id ?? directoryRoomId,
      rechargeRoom: rechargeRoom,
    );
  }

  /// Bind the directory room at the school. Does not change the local shortcut.
  Future<void> bindElectricityRoom(
    String account,
    int roomId, {
    ElectricityRemoteDataSource? source,
    void Function()? beforeSend,
  }) async {
    if (account.isEmpty || roomId <= 0) {
      throw ArgumentError('绑定宿舍需要账号和有效的房间 ID');
    }
    final service = source ?? electricityDataSource;
    await service.bindRoom(
      username: account, roomId: roomId, beforeSend: beforeSend,
    );
  }

  final _electricityBalanceApplication =
      const ElectricityBalanceApplicationService();

  Future<({ElectricityBalanceSnapshot value, DateTime savedAt})?>
  cachedElectricityBalance(String account, int roomId) =>
      _electricityBalanceApplication.read(account, roomId);

  Future<ElectricityBalance> refreshElectricityBalance(
    String account,
    RoomBindingRecord binding, {
    ElectricityRemoteDataSource? source,
    bool persistSnapshot = true,
  }) async => (await _electricityBalanceApplication.refresh(
    account: account,
    roomId: binding.roomId,
    source: source ?? electricityDataSource,
    persistSnapshot: persistSnapshot,
  )).balance;

  Future<ElectricityBalanceReading> refreshElectricityBalanceReading(
    String account,
    RoomBindingRecord binding,
  ) => _electricityBalanceApplication.refresh(
    account: account,
    roomId: binding.roomId,
    source: electricityDataSource,
    comparePrevious: true,
  );

  Dio? _wxCourseDio;
  Dio get wxCourseDio => _wxCourseDio ??= createWxCourseDio(deviceProfile);

  Dio? _transcriptDio;
  Dio get transcriptDio => _transcriptDio ??= createAppDio(
    baseUrl: 'https://wxcourse.jxufe.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 30),
    userAgent: deviceProfile.userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
    },
  );

  TranscriptRemoteDataSource get transcriptRemoteDataSource =>
      TranscriptRemoteDataSource(transcriptDio);

  Future<String> transcriptEncUserId() async {
    final guid = (await platformGuid())?.trim();
    if (guid == null || guid.isEmpty) {
      throw const TranscriptApiException('未配置微信平台标识（GUID），无法申请成绩单');
    }
    return transcriptRemoteDataSource.fetchEncUserId(guid);
  }

  Future<List<TranscriptReportType>> transcriptReportTypes() async {
    final enc = await transcriptEncUserId();
    return transcriptRemoteDataSource.fetchReportTypes(enc);
  }

  /// 成绩单预填：学生邮箱由登录学号确定，不读取初始密码或平台标识。
  String? transcriptDefaultEmail(String account) => myMailStudentAddress(account);

  Future<String> sendTranscript({
    required String email,
    required String courseId,
    void Function()? beforeSubmit,
  }) async {
    final normalizedEmail = email.trim();
    if (!transcriptEmailValid(normalizedEmail)) {
      throw const TranscriptApiException('请输入正确的邮箱地址');
    }
    final enc = await transcriptEncUserId();
    final types = await transcriptRemoteDataSource.fetchReportTypes(enc);
    if (!types.any((type) => type.courseId == courseId)) {
      throw const TranscriptApiException('所选成绩单类型当前不可申请');
    }
    beforeSubmit?.call();
    return transcriptRemoteDataSource.sendTranscript(
      enc: enc,
      email: normalizedEmail,
      courseId: courseId,
    );
  }

  /// 我的邮箱与 GUI provider 共用智慧江财平台 Dio。
  Dio get myMailDio => wxCourseDio;

  Future<String?> platformGuid() async =>
      readPlatformGuid(await openPlatformGuidBox());

  /// Paste a raw identifier or text containing one. Invalid input does not
  /// write anything; only an explicit null clears the existing identifier.
  Future<bool> setPlatformGuid(String? value, {Box<String>? box}) async {
    final guid = value == null ? null : extractPlatformGuid(value);
    if (value != null && guid == null) return false;
    await writePlatformGuid(box ?? await openPlatformGuidBox(), guid);
    return true;
  }

  Dio? _wxcalDio;

  /// 小程序校历的匿名/平台标识请求使用 GUI 与 CLI 共用的 Dio 配置。
  Dio get wxcalDio => _wxcalDio ??= createAppDio(
    baseUrl: 'https://wxcourse.jxufe.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfile.userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
      'Content-Type': 'application/json',
    },
  );

  /// Synchronous bundled semester data; never reads credentials or the network.
  static List<WxSemesterArrangement> offlineSemesterTerms() =>
      wxcalOfflineToDomain();

  /// Shared AI context: public calendar data only, with no account or I/O.
  static String offlineAiCalendarSnapshot(DateTime now) =>
      aiCalendarSnapshot(now, terms: offlineSemesterTerms());

  /// The caller decides whether to attach the student context to a model request.
  /// Read only an existing, verified account cache; never migrate or fetch it here.
  Future<String> offlineAiSnapshot(DateTime now, {String? studentAccount}) async {
    final calendar = offlineAiCalendarSnapshot(now);
    final account = studentAccount?.trim();
    if (account == null || account.isEmpty) return calendar;
    try {
      final box = await openExistingAccountScopedBox('studentInfo', account);
      if (box == null) return calendar;
      final info = StudentInfoLocalDataSource(box).getStudentInfo();
      // An account-scoped box can still contain a previously migrated record.
      if (info == null || info.userId.trim() != account) return calendar;
      final enrollmentYear = info.enrollYear.trim();
      final fields = [
        info.name.trim(), info.college.trim(), info.major.trim(),
        if (enrollmentYear.isNotEmpty) '$enrollmentYear 级',
        info.className.trim(),
      ].where((value) => value.isNotEmpty).join(' · ');
      return fields.isEmpty ? calendar : '$calendar\n用户：$fields';
    } catch (_) {
      // Missing or unreadable identity must not block an ordinary conversation.
      return calendar;
    }
  }

  /// 实时优先、内置快照兜底的小程序学期安排及实际来源。
  /// 离线模式不会读取 GUID，也不会初始化网络数据源。
  Future<WxArrangementSnapshot> wxcalArrangements({bool cachedOnly = false}) async =>
      cachedOnly
          ? WxArrangementSnapshot(offlineSemesterTerms(), WxArrangementSourceReason.offline)
          : (await _wxcalRepository()).fetchWithSource();

  Future<WxcalRepository> _wxcalRepository() async => WxcalRepository(
      guid: await platformGuid(),
      live: WxcalRemoteDataSource(wxcalDio),
      secret: _wxcalSecretOverride ?? bnAppSecret,
    );

  /// Badge personalization uses only the selected account's local profile.
  Future<CalendarViewer> calendarViewer({String? account}) async {
    try {
      final acct = (account ?? await resolveAccount()).trim();
      if (acct.isEmpty) return CalendarViewer.unknown;
      final info = await _cachedOwnedStudentInfo(acct);
      if (info == null) return CalendarViewer.unknown;
      return CalendarViewer(
        enrollYear: int.tryParse(info.enrollYear.trim()),
        trainLevel: info.trainLevel,
      );
    } on Exception {
      return CalendarViewer.unknown;
    }
  }

  NetFeeApplicationService? _netFeeApplication;
  NetFeeRemoteDataSource? _netFeeRemoteDataSource;
  Dio? _netFeeWebPayDio;

  /// 小程序网费 H5 的共享数据源。GUI 与 CLI 共用内核持有的传输实例。
  NetFeeRemoteDataSource get netFeeRemoteDataSource =>
      _netFeeRemoteDataSource ??= NetFeeRemoteDataSource(wxCourseDio);

  /// Dedicated transport: the cashier must not inherit the mini-program's headers.
  Dio get netFeeWebPayDio => _netFeeWebPayDio ??= createAppDio(
    baseUrl: kNetFeeWebPayOrigin,
    userAgent: deviceProfile.userAgent,
    headers: {'Accept': 'text/html,application/json,*/*'},
    followRedirects: false,
  );

  /// A checkout gets its own state; only the transport is shared by the kernel.
  NetFeeCheckout netFeeCheckout({
    Dio? dio,
    void Function()? beforeSubmit,
  }) => NetFeeRechargeRemoteDataSource(
    dio ?? netFeeWebPayDio, beforeSubmit: beforeSubmit,
  );

  /// Extracts a WeChat payment link from the existing order's QR, without I/O.
  String? netFeeWeChatPayUrl(Uint8List qr) => decodeWeChatPayUrl(qr);

  Future<double?> _fetchNetFeePortalBalance(String account) async {
    final repository = await dataCenterRepository(account: account);
    return repository.fetchNetworkBalanceOnly(account);
  }

  NetFeeApplicationService _createNetFeeService({
    NetFeeRemoteDataSource? remote,
    NetFeeSummaryCache? cache,
  }) => NetFeeApplicationService(
    remote: remote ?? netFeeRemoteDataSource,
    fetchPortalBalance: _fetchNetFeePortalBalance,
    cache: cache ?? const NetFeeSummaryCache(),
  );

  NetFeeApplicationService get _netFeeService =>
      _netFeeApplication ??= _createNetFeeService();

  /// GUI adapters may inject test/overridden sources while using the same
  /// application rules and kernel-owned portal fallback.
  NetFeeApplicationService netFeeApplicationService({
    required NetFeeRemoteDataSource remote,
    required NetFeeSummaryCache cache,
  }) => _createNetFeeService(remote: remote, cache: cache);

  /// Read only the current account/source snapshot. This method never sends HTTP.
  Future<NetFeeSummary?> cachedNetFeeSummary(
    String account,
    String? guid, {
    NetFeeApplicationService? service,
  }) => (service ?? _netFeeService).readCached(account, guid);

  /// A comparison reference from the same balance card snapshot as GUI, never
  /// the portal/display fallback or an on-demand school identity check.
  String? netFeeBillingAccountFromSnapshot(NetFeeSummary snapshot) {
    final username = snapshot.billingUsername;
    if (snapshot.source != NetFeeSource.wxLive || !snapshot.hasGuid ||
        username == null || netFeeRechargeAccountError(username) != null) {
      return null;
    }
    return username.trim();
  }

  /// GUI and CLI share live balance/history fetching and portal fallback rules.
  Future<NetFeeSummary> refreshNetFeeSummary(
    String account,
    String? guid, {
    NetFeeApplicationService? service,
  }) => (service ?? _netFeeService).refresh(account, guid);

  ChargePageRemoteDataSource chargePageDataSource({Dio? dio}) =>
      ChargePageRemoteDataSource(dio ?? wxCourseDio);

  Future<ChargeDoc> netFeeChargeDocument(
    ChargeDocKind kind, {
    bool cachedOnly = false,
    ChargePageRemoteDataSource? remote,
    ChargeDocCache cache = const ChargeDocCache(),
  }) => ChargeDocApplication(
    cache: cache,
    remote: () => remote ?? chargePageDataSource(),
  ).read(kind, cachedOnly: cachedOnly);

  /// Validates a recharge form locally; this never creates an order.
  NetFeeRechargeRequest prepareNetFeeRecharge({
    required String account,
    required String amountInput,
    bool byTarget = false,
    double? balance,
    NetFeeChargeKind kind = NetFeeChargeKind.defaultKind,
  }) => prepareNetFeeRechargeRequest(
    account: account,
    amountInput: amountInput,
    byTarget: byTarget,
    balance: balance,
    kind: kind,
  );

  /// Direct debit, shared by the two frontends after their explicit confirmation.
  Future<String?> payNetFeeByCampusCard({
    required NetFeeRechargeRequest request,
    required String selectedAccount,
    Future<String?> Function()? readGuid,
    NetFeeRemoteDataSource? remote,
    void Function()? beforeSubmit,
  }) async => submitNetFeeCampusCardRecharge(
    remote: remote ?? netFeeRemoteDataSource,
    request: request,
    selectedAccount: selectedAccount,
    guid: await (readGuid ?? platformGuid)(),
    beforeSubmit: beforeSubmit,
  );

  /// Leaves the confirmed debit and the optional read as separate operations.
  Future<({String? rejection, Future<NetFeeSummary?> Function()? read})>
  payNetFeeByCampusCardWithReading({
    required NetFeeRechargeRequest request,
    required String selectedAccount,
    required bool withReading,
    void Function()? beforeSubmit,
    void Function()? ensureReadingActive,
  }) async {
    if (!withReading) {
      final rejection = await payNetFeeByCampusCard(
        request: request, selectedAccount: selectedAccount, beforeSubmit: beforeSubmit,
      );
      return (rejection: rejection, read: null);
    }
    final account = selectedAccount.trim();
    final guid = await platformGuid();
    final service = _netFeeService;
    late final String enc;
    final rejection = await submitNetFeeCampusCardRecharge(
      remote: netFeeRemoteDataSource,
      request: request,
      selectedAccount: account,
      guid: guid,
      beforeSubmit: beforeSubmit,
      onVerifiedIdentity: (identity) => enc = identity.enc,
    );
    return (
      rejection: rejection,
      read: rejection == null
          ? () => service.refresh(account, guid, verifiedEnc: enc, ensureActive: ensureReadingActive)
          : null,
    );
  }

  /// 读取本人邮箱地址与学校下发的初始密码。
  Future<StudentMailbox> myMailbox({
    String? account,
    Future<String?> Function()? readGuid,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    if (acct.isEmpty) {
      throw const MyMailApiException('请先登录后再查看我的邮箱');
    }
    final resolvedGuid = (await (readGuid ?? platformGuid)())?.trim();
    if (resolvedGuid == null || resolvedGuid.isEmpty) {
      throw const MyMailGuidRequiredException();
    }
    final mailbox = await MyMailRemoteDataSource(myMailDio).fetchMailbox(
      resolvedGuid,
    );
    // 平台标识是设备级存储，切换所选账号不会切换标识。
    // 学生邮箱用登录账号（学号），不用教务学籍序号。
    if (mailbox.email.toLowerCase() != myMailStudentAddress(acct)?.toLowerCase()) {
      throw const MyMailAccountMismatchException();
    }
    return mailbox;
  }

  // One session per selected account; never reuse it under a different login.
  final _networkSources =
      Expando<Map<String, NetworkServiceRemoteDataSource>>();

  NetworkServiceRemoteDataSource networkService(String account, {Dio? dio}) {
    final transport = dio ?? wxCourseDio;
    final sources = _networkSources[transport] ??= {};
    return sources.putIfAbsent(
      account.trim(),
      () => NetworkServiceRemoteDataSource(transport),
    );
  }

  /// Stable, account-scoped references used by both network UI and CLI actions.
  String? networkSessionKey(
    String account, String guid, NetworkOnlineSession session,
  ) => NetworkServiceRemoteDataSource.sessionKey(account, guid, session);

  String? networkDeviceKey(
    String account, String guid, NetworkDevice device,
  ) => NetworkServiceRemoteDataSource.deviceKey(account, guid, device);

  /// Read the selected account's dashboard without updating the usage snapshot.
  Future<NetworkAccount> networkAccount(String account, String guid, {Dio? dio}) =>
      networkService(account, dio: dio).fetchAccountFor(guid, account);

  Future<NetworkAccount> networkOverview(String account, String guid) async {
    final overview = await networkAccount(account, guid);
    final usage = projectNetworkUsage(account, overview);
    if (usage != null) {
      await networkUsageSnapshotStore.write(
        networkUsageSnapshotKey(account, guid),
        usage,
        DateTime.now(),
      );
    }
    return overview;
  }

  Future<NetworkActionResult> updateNetworkProfile(
    String account,
    String guid, {
    required String phone,
    required String email,
    required String address,
    required String company,
    Dio? dio,
    void Function()? beforeWrite,
  }) async {
    if (account.trim().isEmpty) {
      throw const NetworkServiceException('请先登录，再保存校园网资料。');
    }
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.updateProfile(
      guid,
      phone: phone,
      email: email,
      address: address,
      company: company,
      beforeWrite: beforeWrite,
    );
  }

  Future<NetworkMonthBills> networkBills(
    String account,
    String guid,
    int year, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchMonthBills(guid, year);
  }

  Future<List<NetworkPayment>> networkPayments(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchPayments(guid);
  }

  Future<List<NetworkOnlineSession>> networkOnlineSessions(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchOnlineSessions(guid);
  }

  Future<List<NetworkLoginRecord>> networkLoginHistory(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchLoginHistory(guid);
  }

  Future<List<NetworkUsageRecord>> networkUsageRecords(
    String account,
    String guid, {
    required DateTime from,
    required DateTime to,
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchUsageRecords(guid, from: from, to: to);
  }

  Future<List<NetworkDevice>> networkDevices(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchDevices(guid);
  }

  Future<List<NetworkPlan>> networkPlans(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchPlans(guid);
  }

  Future<NetworkDeviceActionPreview> previewNetworkDeviceTarget(
    String account, String guid, NetworkDeviceAction action, String key,
  ) => networkService(account).previewDeviceTargetFor(guid, account, action, key);

  Future<void> removeNetworkDeviceTarget(
    String account, String guid, NetworkDeviceAction action, String key, {
    Dio? dio,
    void Function()? beforeWrite,
  }) => networkService(account, dio: dio).removeDeviceTargetFor(
    guid, account, action, key, beforeWrite: beforeWrite,
  );

  Future<void> changeNetworkPassword(
    String account, String guid, {
    required String oldPassword,
    required String newPassword,
    Dio? dio,
    void Function()? beforeWrite,
  }) => networkService(account, dio: dio).changePasswordFor(
    guid, account, oldPassword: oldPassword, newPassword: newPassword,
    beforeWrite: beforeWrite,
  );

  Future<List<NetworkOperatorLog>> networkOperatorLogs(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchOperatorLogs(guid);
  }

  Future<List<NetworkOperationLog>> networkStopLogs(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchStopLogs(guid);
  }

  Future<List<NetworkOperationLog>> networkReopenLogs(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchReopenLogs(guid);
  }

  Future<List<NetworkPackageLog>> networkPackageLogs(
    String account,
    String guid, {
    Dio? dio,
  }) async {
    final source = networkService(account, dio: dio);
    await source.fetchAccountFor(guid, account);
    return source.fetchPackageLogs(guid);
  }

  Future<List<NetworkPackageChoice>> networkPackageOptions(
    String account,
    String guid, {
    Dio? dio,
  }) => networkService(account, dio: dio).fetchPackageChoicesFor(guid, account);

  Future<void> changeNetworkAccountStatus(
    String account,
    String guid,
    NetworkStatusAction action, {
    required bool immediate,
    DateTime? date,
    DateTime? now,
    void Function()? beforeWrite,
    Dio? dio,
  }) => networkService(account, dio: dio).changeAccountStatusFor(
    guid, account, action, immediate: immediate, date: date, now: now,
    beforeWrite: beforeWrite,
  );

  Future<NetworkPackageLog> reserveNetworkPackage(
    String account,
    String guid,
    String planName, {
    required String planRef,
    void Function()? beforeWrite,
    Dio? dio,
  }) => networkService(account, dio: dio).reservePackageFor(
    guid, account, planName, planRef: planRef, beforeWrite: beforeWrite,
  );

  Future<({NetworkUsageSnapshot value, DateTime savedAt})?> cachedNetworkUsage(
    String account,
    String guid,
  ) async {
    final snapshot = await networkUsageSnapshotStore.read(
      networkUsageSnapshotKey(account, guid),
    );
    if (snapshot == null ||
        !canDisplayNetworkUsageSnapshot(snapshot.value, DateTime.now())) {
      return null;
    }
    return snapshot;
  }

  /// 「我绑定的是哪间宿舍」——电费页记在 `electricityBinding` box（key = 学号）。
  ///
  /// 这个绑定是 **App 内快捷记忆**，服务端仍会校验「该学号是否绑过该房间」；
  /// 没绑过时电费接口会回 `code -1`（CLI 侧翻译成一句可操作的提示）。
  Future<RoomBindingRecord?> electricityBinding(
    String account, {
    String? fallbackAccount,
  }) async {
    if (account.isEmpty) return null;
    final bindingBox = await box('electricityBinding');
    final raw = bindingBox.get(account) ??
        (fallbackAccount == null ? null : bindingBox.get(fallbackAccount));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final record = RoomBindingRecord.fromJson(decoded.cast<String, Object?>());
      return record.roomId > 0 ? record : null;
    } catch (_) {
      return null;
    }
  }

  /// 保存客户端的快捷记忆；不会发起校方绑定。选择与校验由调用用例决定。
  Future<void> rememberElectricityRoom(
    String account,
    RoomBindingRecord record, {
    void Function()? beforeSave,
  }) async {
    if (account.isEmpty || record.roomId <= 0) {
      throw ArgumentError('记住宿舍需要账号和有效的房间 ID');
    }
    final bindingBox = await box('electricityBinding');
    beforeSave?.call();
    await bindingBox.put(account, jsonEncode(record.toJson()));
  }

  /// 学院列表仓库（培养方案要按学院名定位）。
  Future<CollegeRepository> collegeRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('college@$acct', () async {
      return CollegeRepository(
        localDataSource: CollegeLocalDataSource(
          await typedBox<College>(collegeBoxName),
        ),
        remoteDataSource: CollegeRemoteDataSource(await imsDio(account: acct)),
        collegeFilter: CollegeFilter(),
        collegeMapper: CollegeMapper(),
      );
    });
  }

  /// 专业列表仓库（按学院 + 入学年取）。
  Future<MajorRepository> majorRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('major@$acct', () async {
      return MajorRepository(
        localDataSource: MajorLocalDataSource(
          await typedBox<Major>(majorBoxName),
        ),
        remoteDataSource: MajorRemoteDataSource(await imsDio(account: acct)),
        majorFilter: MajorFilter(),
        majorMapper: MajorMapper(),
      );
    });
  }

  /// 「本专业」的定位三元组：入学年 + 学院 + 专业（都按**名字**在教务列表里对上号）。
  ///
  /// 与 GUI 共用定位规则；这里仅按账号装配仓库。
  Future<CurriculumKey?> myPlanKey({
    String? account,
    bool cacheOnly = false,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    final info = (await studentInfoRepository(
      account: acct,
    )).getCachedStudentInfo().fold((_) => null, (i) => i);
    return resolveMyPlanKey(
      info,
      loadColleges: () async {
        final repo = await collegeRepository(account: acct);
        return repo.getAllCollege(cacheOnly: cacheOnly);
      },
      loadMajors: (college, year) async {
        final repo = await majorRepository(account: acct);
        return repo.getAllMajorIn(college, year: year, cacheOnly: cacheOnly);
      },
    );
  }

  /// 培养方案仓库。装配口径 = `curriculum_repository_provider.dart`。
  Future<CurriculumRepository> curriculumRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('curriculum@$acct', () async {
      return CurriculumRepository(
        localDataSource: CurriculumLocalDataSource(
          await typedBox<Curriculum>(curriculumBoxName),
        ),
        remoteDataSource: CurriculumRemoteDataSource(
          await imsDio(account: acct),
        ),
        termsLocalDataSource: CurriculumTermsLocalDataSource(
          await box(curriculumTermsBoxName),
        ),
        htmlParser: CurriculumHtmlParser(),
        curriculumMapper: CurriculumMapper(),
        imsAuthRepo: await imsAuth(account: acct),
        openAccountCache: () => typedBox<Curriculum>(
          accountScopedBoxName(curriculumBoxName, acct),
        ),
      );
    });
  }

  /// 教学计划报表复用当前账号的教务会话，与培养方案课程清单独立。
  Future<TeachingPlanRepository> teachingPlanRepository({
    String? account,
  }) async => teachingPlanRepositoryForAccount(
    (account ?? await resolveAccount()).trim(),
  );

  /// S20109 教学计划报表仓库；GUI provider 与 CLI 共用账号会话和装配。
  TeachingPlanRepository teachingPlanRepositoryForAccount(String account) =>
      TeachingPlanRepository(imsSessionForAccount(account.trim()));

  /// 本专业实践环节仓库，与 GUI 共用本地缓存及教务会话。
  Future<PracticeCurriculumRepository> practiceCurriculumRepository({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('practiceCurriculum@$acct', () async {
      return PracticeCurriculumRepository(
        localDataSource: PracticeCurriculumLocalDataSource(
          await box(practiceCurriculumBoxName),
        ),
        remoteDataSource: PracticeCurriculumRemoteDataSource(
          await imsDio(account: acct),
        ),
        htmlParser: const PracticeCurriculumHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// 毕业学分要求表仓库。
  Future<GraduationRequirementsRepository> graduationRepository({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('graduation@$acct', () async {
      return GraduationRequirementsRepository(
        remoteDataSource: GraduationRequirementsRemoteDataSource(
          await imsDio(account: acct),
        ),
        htmlParser: GraduationRequirementsHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
        openCache: () => box(accountScopedBoxName(graduationRequirementsBoxName, acct)),
      );
    });
  }

  /// 当前账号的在修课程只读课表缓存，不能拿别的账号顶替。
  Future<List<TakenCourse>> graduationInProgress({
    required String account,
    required ({int xn, int xq}) term,
    required List<TakenCourse> taken,
  }) async {
    if (account.isEmpty) return const [];
    return await _graduationDataOrNull(() async {
          final schedule = await readAccountScheduleCache(
            account: account,
            term: term,
          );
          return graduationInProgressCourses(
            taken,
            schedule?.entries ?? const [],
          );
        }) ??
        const [];
  }

  /// 毕业学分完整用例。离线时只读该账号已缓存的要求表及其他本地依据。
  Future<GraduationCreditReport> graduationCreditReport({
    required String account,
    required DateTime now,
    bool cacheOnly = false,
  }) {
    final term = currentSchoolTerm(now, terms: wxcalOfflineToDomain());
    Future<CurriculumKey?>? keyFuture;
    Future<int?>? cohortFuture;
    Future<List<TakenCourse>>? takenFuture;
    Future<CurriculumKey?> key() => keyFuture ??= _graduationDataOrNull(
      () => myPlanKey(account: account, cacheOnly: cacheOnly),
    );
    Future<int?> cohort() => cohortFuture ??= _graduationDataOrNull(() async {
      final repo = await studentInfoRepository(account: account);
      final info = repo.getCachedStudentInfo().fold((_) => null, (i) => i);
      return int.tryParse(info?.enrollYear.trim() ?? '');
    });
    Future<List<TakenCourse>> taken() => takenFuture ??= () async {
      return loadGraduationTakenCourses(
        cohort: await cohort(),
        loadGrades: (params) async {
          final repo = await gradesRepository(account: account);
          if (cacheOnly) return repo.getCachedGrades(params);
          final result = await repo.getGrades(params);
          return result.fold(
            (failure) => throw ImsApiException(failure.message ?? '获取成绩失败'),
            (data) => data,
          );
        },
        loadCachedCourses: () async => takenCoursesFromGradesBox(
          await accountBox(gradesCacheBoxName, account: account),
        ),
      );
    }();
    return loadGraduationCreditReport(
      requirements: () async {
        if (account.trim().isEmpty) return const [];
        final repo = await graduationRepository(account: account);
        return repo.getGraduationRequirements(cacheOnly: cacheOnly);
      },
      curriculum: () => _graduationDataOrNull(() async {
        final plan = await key();
        if (plan == null) return null;
        final repo = await curriculumRepository(account: account);
        final result = await repo.getCurriculumIn(
          plan.year,
          plan.college,
          plan.major,
          cacheOnly: cacheOnly,
        );
        return result.fold((_) => null, (data) => data);
      }),
      practice: () => _graduationDataOrNull(() async {
        final plan = await key();
        if (plan == null) return null;
        final repo = await practiceCurriculumRepository(account: account);
        final result = await repo.getPracticeCurriculumIn(
          plan.year,
          plan.college,
          plan.major,
          cacheOnly: cacheOnly,
        );
        return result.fold((_) => null, (data) => data);
      }),
      cohort: cohort,
      catalog: () => loadGeneralEducationCatalog(() async {
        final dir = assetsDir;
        if (dir.isEmpty) throw StateError('找不到随包资产目录');
        return File('$dir/$generalEducationCatalogPath').readAsString();
      }),
      taken: taken,
      inProgress: () async => graduationInProgress(
        account: account,
        term: term,
        taken: await taken(),
      ),
    );
  }

  Future<T?> _graduationDataOrNull<T>(Future<T?> Function() read) async {
    try {
      return await read();
    } catch (e) {
      appLog('[graduation_credits] 可选数据读取失败：$e');
      return null;
    }
  }

  /// Uses the same directory, filter rules and global favorites as SiteNavScreen.
  Future<CampusSiteBrowse> findCampusSites({
    String query = '',
    CampusSiteCategory? category,
    bool hotOnly = false,
    bool favoritesOnly = false,
  }) async {
    final prefs = await box(siteNavPrefsBoxName);
    return CampusSiteBrowse(
      all: campusSites,
      favorites: siteFavoritesFromJson(prefs.get(siteNavFavoritesKey)),
      query: query,
      category: category,
      hotOnly: hotOnly,
      favoritesOnly: favoritesOnly,
    );
  }

  /// Returns false for an unknown directory URL without changing preferences.
  Future<bool> setCampusSiteFavorite(
    String url, {
    required bool favorite,
  }) async {
    if (!campusSites.any((site) => site.key == url)) return false;
    final prefs = await box(siteNavPrefsBoxName);
    final favorites = siteFavoritesFromJson(prefs.get(siteNavFavoritesKey));
    final changed = favorite ? favorites.add(url) : favorites.remove(url);
    if (!changed) return true;
    final value = siteFavoritesStorageValue(favorites);
    if (value == null) {
      await prefs.delete(siteNavFavoritesKey);
    } else {
      await prefs.put(siteNavFavoritesKey, value);
    }
    return true;
  }

  final _publicQueries = Expando<PublicQueryService>();

  /// 跟随 IMS 会话的 Dio；切号不会共用上个账号的查询实例。
  PublicQueryService publicQueryForDio(Dio dio) => _publicQueries[dio] ??=
      PublicQueryService(PublicQueryRemoteDataSource(dio));

  Future<PublicQueryService> publicQuery({String? account}) async =>
      publicQueryForDio(await imsDio(account: account));

  Future<({
    PublicQueryBuilding? saved,
    PublicQueryOption? campus,
    List<PublicQueryOption> campuses,
    List<PublicQueryOption>? buildings,
  })> defaultPublicQueryBuildingPicker({
    required String account,
    String? campusCode,
  }) async {
    final saved = (await publicQueryPreferences()).building;
    final session = await imsSession(account: account);
    final jsessionId = await session.ensureReady();
    final options = publicQueryForDio(session.dio).options;
    final campuses = defaultBuildingPickerOptions(
      await options.campuses(jsessionId: jsessionId),
    );
    final campus = campusCode == null
        ? defaultBuildingPickerCampus(
            campuses: campuses,
            saved: saved,
            myCampusLabel: (await myCampusStorage()).read().campus?.label ?? '',
          )
        : publicQueryBuildingPickerOption(campuses, campusCode);
    if (campusCode != null && campus == null) {
      throw KernelDataUnavailableError('教务校区目录中没有可用的指定校区。');
    }
    // Keep the readable campus directory even if the selected campus's
    // buildings failed to load. Null is not a successful empty directory.
    List<PublicQueryOption>? buildings = const [];
    if (campus != null) {
      try {
        buildings = defaultBuildingPickerOptions(
          await options.buildings(jsessionId: jsessionId, campusCode: campus.code),
        );
      } on PublicQueryLocationDirectoryException {
        buildings = null;
      }
    }
    return (saved: saved, campus: campus, campuses: campuses, buildings: buildings);
  }

  Future<PublicQueryBuilding> setDefaultPublicQueryBuilding({
    required String account,
    required String campusCode,
    required String buildingCode,
    required void Function() beforeWrite,
  }) async {
    final picker = await defaultPublicQueryBuildingPicker(
      account: account,
      campusCode: campusCode,
    );
    final buildings = picker.buildings;
    if (buildings == null) {
      throw const PublicQueryLocationDirectoryException();
    }
    final selection = defaultBuildingPickerSelection(
      campus: picker.campus,
      buildings: buildings,
      buildingCode: buildingCode,
    );
    if (selection == null) {
      throw KernelDataUnavailableError('该校区的楼房目录中没有可用的指定楼房。');
    }
    await saveDefaultPublicQueryBuilding(selection, beforeWrite: beforeWrite);
    return selection;
  }

  Future<void> saveDefaultPublicQueryBuilding(
    PublicQueryBuilding? building, {
    void Function()? beforeWrite,
  }) async {
    final prefsBox = await box(publicQueryPrefsBoxName);
    final prefs = decodePublicQueryPrefs(prefsBox.get(publicQueryPrefsKey));
    final encoded = encodePublicQueryPrefs(
      prefs.copyWith(building: building, clearBuilding: building == null),
    );
    beforeWrite?.call();
    if (encoded == null) {
      await prefsBox.delete(publicQueryPrefsKey);
    } else {
      await prefsBox.put(publicQueryPrefsKey, encoded);
    }
  }

  /// Account-owned cached student fields and the same local campus as GUI.
  Future<PublicQueryAccountProfile> publicQueryAccountProfile({
    required String account,
  }) async {
    final info = await _cachedOwnedStudentInfo(account);
    final campus = (await myCampusStorage()).read().campus;
    return publicQueryProfileFromCache(info, campusName: campus?.label ?? '');
  }

  Future<ClassroomAliasTable> classroomAliases() async =>
      decodeClassroomAliases(
        (await box(classroomAliasesBoxName)).get(classroomAliasesTableKey),
      );

  /// CLI has no GUI picker: accept only a unique, live room code in the
  /// requested campus. Previously saved snapshots cannot validate this choice.
  Future<ClassroomAliasRegistration?> rememberClassroomAliasByCode({
    required String account,
    required String campusCode,
    required String roomCode,
    required String alias,
  }) async {
    if (normalizePublicQueryName(alias).isEmpty) return null;
    final session = await imsSession(account: account);
    final options = await publicQueryForDio(session.dio).options.classrooms(
      jsessionId: await session.ensureReady(),
      campusCode: campusCode,
    );
    final matches = options.where((option) => option.code == roomCode).toList();
    if (matches.length != 1) return null;
    final room = parseClassroomInfo(matches.single);
    if (room == null || room.matchKey.isEmpty || !isPhysicalClassroom(room)) {
      return null;
    }
    final prefs = await box(classroomAliasesBoxName);
    final current = decodeClassroomAliases(prefs.get(classroomAliasesTableKey));
    final registration = current.register(
      room: room,
      alias: alias,
      source: classroomAliasUserSource,
    );
    if (registration.undo != null) {
      await _writeClassroomAliases(prefs, registration.table);
    }
    return registration;
  }

  Future<bool> forgetClassroomAlias(String alias) async {
    final prefs = await box(classroomAliasesBoxName);
    final current = decodeClassroomAliases(prefs.get(classroomAliasesTableKey));
    final next = current.remove(alias);
    if (identical(current, next)) return false;
    await _writeClassroomAliases(prefs, next);
    return true;
  }

  Future<bool> undoClassroomAliasRegistration(ClassroomAliasUndo undo) async {
    final prefs = await box(classroomAliasesBoxName);
    final current = decodeClassroomAliases(prefs.get(classroomAliasesTableKey));
    final next = undo.applyTo(current);
    if (next == null) return false;
    await _writeClassroomAliases(prefs, next);
    return true;
  }

  Future<void> _writeClassroomAliases(
    Box<String> prefs,
    ClassroomAliasTable next,
  ) async {
    if (next.isEmpty) {
      await prefs.delete(classroomAliasesTableKey);
    } else {
      await prefs.put(classroomAliasesTableKey, encodeClassroomAliases(next));
    }
  }

  Dio? _schoolCalendarDio;

  /// 教务公开页（校历、节次）用独立 Dio，不带 IMS 认证拦截器。
  Dio get schoolCalendarDio => _schoolCalendarDio ??= createAppDio(
    baseUrl: 'https://jwxt.jxufe.edu.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfile.userAgent,
    headers: {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9',
    },
    responseDecoder: gbkAwareResponseDecoder(),
  );

  late final schoolCalendarRepository = SchoolCalendarRepository(
    SchoolCalendarRemoteDataSource(schoolCalendarDio),
    SchoolCalendarHtmlParser(),
  );
}

/// `ScheduleRepository` 的真名（它住在 `core/network/schedule_repository.dart`，
/// 与 `ScheduleCacheRepository` 只差一个词，故这里用别名避免读代码时看混）。
typedef ScheduleRepositoryImpl = ScheduleRepository;

class _LazyImsSessionStore implements ImsSessionStore {
  _LazyImsSessionStore(this._resolve);

  final Future<ImsAuthLocalDataSource> Function() _resolve;

  @override
  Future<String?> read(String account) async =>
      (await _resolve()).read(account);

  @override
  Future<void> write(String account, String jsessionId) async =>
      (await _resolve()).write(account, jsessionId);

  @override
  Future<String?> migrateLegacy(String account) async =>
      (await _resolve()).migrateLegacy(account);

  @override
  Future<void> forget(String account) async =>
      (await _resolve()).forget(account);
}
