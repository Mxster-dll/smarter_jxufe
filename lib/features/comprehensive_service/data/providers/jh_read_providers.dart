import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/jh_read_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// JhRead 仓库：Riverpod 只跟踪当前账号，装配与 CLI 共用。
final jhReadRepositoryProvider = FutureProvider<JhReadRepository>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.jhReadRepository(account);
});

/// 当前账户的姓名（displayName），用于 SSP 详单按姓名过滤。
final currentStudentNameProvider = FutureProvider<String>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) return '';

  final record = await AppKernel.instance.savedAccount(account);
  return record?.displayName.trim() ?? '';
});

/// 当前账户的蛟湖阅读考核记录。
///
/// 首次进入会自动换取综合管理平台会话；会话过期时自动刷新并重试一次。
final jhReadRecordsProvider = FutureProvider<List<JhReadRecord>>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw SspApiException('请先登录后再查看蛟湖阅读情况');
  }
  final studentName = await ref.watch(currentStudentNameProvider.future);
  if (studentName.isEmpty) {
    throw SspApiException('暂无法获取当前学生姓名，无法查询蛟湖阅读记录');
  }
  final repository = await ref.watch(jhReadRepositoryProvider.future);
  return repository.fetchReadRecords(
    account: account,
    studentName: studentName,
  );
});
