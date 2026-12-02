/// AA 算账 providers：账号隔离的本地存储 + 一次读全（成员 / 开销 / 结算）。
///
/// AA 是**纯本地**数据（没有教务接口），所以没有缓存型 `FutureProvider` 需要挂
/// `PageAutoRefresher`：页面只 watch [aaDataProvider]，任何写入之后
/// `ref.invalidate(aaDataProvider)` 即全页刷新。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/aa/data/aa_application.dart';
import 'package:smarter_jxufe/features/aa/data/aa_directory_application.dart';
import 'package:smarter_jxufe/features/aa/data/aa_store.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_import.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_settlement.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final aaStoreProvider = FutureProvider<AaStore>(
  (ref) => AppKernel.instance.aaStore(ref.watch(currentAccountProvider)),
);

final aaApplicationProvider = FutureProvider<AaApplication>(
  (ref) async => AaApplication(await ref.watch(aaStoreProvider.future)),
);

final aaDirectoryApplicationProvider = FutureProvider<AaDirectoryApplication>((
  ref,
) async {
  return AaDirectoryApplication(
    ledger: await ref.watch(aaApplicationProvider.future),
    loadPeers: (dimension) => ref.read(dzjPeersProvider(dimension).future),
    loadSelfInfo: () => ref.read(aaSelfInfoProvider.future),
  );
});

/// 页面唯一的数据源：成员 + 开销 + **结算结果**（结算在领域层算，界面层不重算）。
final aaDataProvider = FutureProvider<AaData>((ref) async {
  final store = await ref.watch(aaStoreProvider.future);
  return store.loadLedger();
});

/// 「我自己」的**姓名 + 学号 + 班级** —— 「添加我自己」/「添加全部舍友」用。
///
/// 用户 2026-09-19 三轮：「允许添加自己」；五轮：「我希望成员可以显示学号和班级」。
///
/// 三个字段各有唯一来源，**都不发网络**：
/// - [AaSelfInfo.name] = 账号记录里的显示名（[currentAccountNameProvider] →
///   `Account.displayName`）：登录 / 启动 / 学籍页都用学籍姓名 `StudentInfo.name`
///   刷它（`login_viewmodel.dart:190`、`splash_screen.dart:175`、`account_screen.dart:344`），
///   所以它等价于「我的真名」；取不到再回落学籍缓存里的 `StudentInfo.name`。
/// - [AaSelfInfo.studentNo] = 学籍缓存里的学号（见 [aaStudentNoOf] 的取值序）。
/// - [AaSelfInfo.className] = 学籍缓存 `StudentInfo.className`（`<bjmc>`，如「25计算机2班」）。
///
/// 任何一个取不到 → 空串：界面层据此提示手填（[aaSelfNameMissingHint]），
/// **绝不能瞎猜一个名字写进账本**。
final aaSelfInfoProvider = FutureProvider<AaSelfInfo>(
  (ref) => AppKernel.instance.aaSelfInfo(ref.watch(currentAccountProvider)),
);

/// 「我自己」的姓名 / 学号 / 班级由领域层的 AaSelfInfo 表示。
