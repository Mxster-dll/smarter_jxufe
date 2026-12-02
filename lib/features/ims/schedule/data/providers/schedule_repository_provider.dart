import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/network/schedule_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_application.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'schedule_repository_provider.g.dart';

@Riverpod(keepAlive: true)
Future<ScheduleRepository> scheduleRepository(ScheduleRepositoryRef ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.onlineScheduleRepository(account: account);
}

/// Account-scoped cache and refresh policy used by GUI and CLI callers.
final scheduleApplicationProvider = FutureProvider<ScheduleApplication>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.scheduleApplication(account: account);
});
