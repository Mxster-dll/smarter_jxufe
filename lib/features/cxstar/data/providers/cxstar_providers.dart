/// 畅想之星「经典阅读」provider 链。
///
/// 会话三档（用户 2026-09-12 目标：拿到**个人**阅读本数与时长）：
/// 1. **统一身份认证**（首选）= 复用项目既有 CAS TGC →
///    `ua.cxstar.com/uniauth/outLogin/login517` → 个人 JWT，按账号持久化 24h；
/// 2. **手工令牌**（高级回退）= 用户从浏览器/抓包粘贴的个人 token；
/// 3. **校园网 IP 免密**（兜底）= `POST /api/auth/ip_login` 的 `IP用户`
///    公用账号，数据为全校聚合，界面必须标注。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_auth_repository.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 手工令牌 key（高级回退；统一认证会话用 `cxstar_tk_<账号>`）。
const String cxstarTokenKey = CxstarAuthLocalDataSource.manualTokenKey;

final cxstarRemoteDataSourceProvider = Provider<CxstarRemoteDataSource>(
  (ref) => AppKernel.instance.cxstarDataSource,
);

final cxstarTokenBoxProvider = FutureProvider<Box<String>>(
  (ref) => AppKernel.instance.cxstarTokenBox(),
);

final cxstarAuthRepositoryProvider = FutureProvider<CxstarAuthRepository>((ref) {
  return AppKernel.instance.cxstarAuthRepository(
    account: ref.watch(currentAccountProvider),
  );
});

/// 页面聚合：账号 + 统计 + 逐书记录。
///
/// 取数顺序：统一认证个人会话 → 手工令牌 → 校园网 IP 公用账号兜底；
/// `CxstarOverview.source` / `fallbackNote` 反映真实来源，界面必须据此标注。
final cxstarOverviewProvider = FutureProvider<CxstarOverview>((ref) async {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.cxstarOverview(account: account);
});
