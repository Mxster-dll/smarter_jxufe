import 'package:riverpod/riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_requirements_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 毕业学分要求 Repository Provider —— **装配已上收到内核**（2026-11-04）。
///
/// 装配口径见 `AppKernel.graduationRepository()`（IMS 会话的 Dio + HTML 解析）。
/// CLI 侧同名数据走同一个内核方法，两边装配只有一处。
final graduationRequirementsRepositoryProvider =
    FutureProvider<GraduationRequirementsRepository>((ref) {
      final account = ref.watch(currentAccountProvider);
      return AppKernel.instance.graduationRepository(account: account);
    });
