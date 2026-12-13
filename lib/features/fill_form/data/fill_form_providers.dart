/// GUI 生命周期适配：在线志愿数据交给共享内核形成填表快照。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/volunteer_activity.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/providers/volunteer_hours_providers.dart';
import 'package:smarter_jxufe/features/fill_form/domain/fill_form_data.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_time_providers.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_providers.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final fillFormDataProvider = FutureProvider.family<FillFormData, int>((
  ref,
  yearEnd,
) async {
  final account = ref.watch(currentAccountProvider).trim();
  if (account.isEmpty) {
    final snapshot = await AppKernel.instance.fillFormData(
      account,
      yearEnd,
      now: DateTime.now(),
    );
    return snapshot.data;
  }
  // These providers remain lifecycle/refresh dependencies for the GUI. The
  // actual snapshot assembly below belongs to AppKernel so CLI and GUI share
  // the same data path. A stale or unavailable cache must not block the form.
  try {
    await ref.watch(gePriorGradesProvider.future);
  } catch (_) {}
  try {
    await ref.watch(zcMaterialsProvider.future);
  } catch (_) {}
  try {
    final store = await ref.watch(zcStoreProvider.future);
    await store.loadManual(yearEnd);
  } catch (_) {}

  List<VolunteerActivity>? activities;
  try {
    activities = await ref.watch(volunteerActivitiesProvider.future);
  } catch (_) {}

  SchoolTimeTable? table;
  try {
    table = await ref.watch(schoolTimeTableProvider(yearEnd - 1).future);
  } catch (_) {}

  final snapshot = await AppKernel.instance.fillFormData(
    account,
    yearEnd,
    now: DateTime.now(),
    volunteerActivities: activities,
    schoolTimeTable: table,
  );
  return snapshot.data;
});
