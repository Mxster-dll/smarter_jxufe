import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/curriculum_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'curriculum_repository_provider.g.dart';

/// 培养方案仓库 —— **装配已上收到内核**（2026-11-04 · 与 CLI 共用一份装配）。
///
/// 装配口径见 `AppKernel.curriculumRepository()`：两个 box（`curriculums` 是
/// `Box<Curriculum>` 类型化 box、`curriculumTerms` 是 `Box<String>` 侧表）
/// + IMS 会话的 Dio + HTML 解析 / mapper。
@Riverpod(keepAlive: true)
Future<CurriculumRepository> curriculumRepository(
  CurriculumRepositoryRef ref,
) {
  final account = ref.watch(currentAccountProvider);
  // ⚠ 本函数的**函数体**是手改的，没重跑 build_runner —— 生成物里的
  // `_$curriculumRepositoryHash` 因此偏旧。那只影响 dev 期「生成物是否最新」
  // 的提示，不改运行时行为；下次谁跑 build_runner 会自动对齐。
  return AppKernel.instance.curriculumRepository(account: account);
}
