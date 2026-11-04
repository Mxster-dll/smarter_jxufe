import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'student_info_repository_provider.g.dart';

/// 学籍仓库 —— **装配已上收到内核**（2026-11-04 · 与 CLI 共用一份装配）。
///
/// 装配口径见 `AppKernel.studentInfoRepository()`：IMS 会话的 Dio + 账号级
/// `studentInfo_<学号>` box + XML 解析/mapper。CLI 的 `sjxufe student` 调的是同一个方法。
@Riverpod(keepAlive: true)
Future<StudentInfoRepository> studentInfoRepository(
  StudentInfoRepositoryRef ref,
) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.studentInfoRepository(account: account);
}
