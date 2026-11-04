import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/grades_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'grades_repository_provider.g.dart';

/// 成绩仓库 —— **装配已上收到内核**（2026-11-04 · CLI 第一批）。
///
/// 从前这里自己拼 `GradesRemoteDataSource` + `GradesHtmlParser` + 账号级 box，
/// 而 CLI 入口（`bin/sjxufe.dart`）不能 import `flutter_riverpod`，只能再拼一份
/// —— 两份装配就有漂移风险。现在两边都调 `AppKernel.gradesRepository()`：
/// GUI 走 provider、CLI 直接调内核，**数据层装配只有一处**。
///
/// 装配口径本身没变（Dio = IMS 会话那一个、缓存 = `gradesCache_<学号>` box），
/// 见 `lib/kernel/app_kernel.dart` 的 `gradesRepository()`。
@Riverpod(keepAlive: true)
Future<GradesRepository> gradesRepository(GradesRepositoryRef ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.gradesRepository(account: account);
}
