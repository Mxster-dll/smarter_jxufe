/// 学习通 · providers（唯一装配点）。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_gate.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';

/// 学习通请求专用 Dio（与其它平台的会话互不干扰）。
///
/// `followRedirects: false`：换证链要**逐跳**看 `Set-Cookie` 与 `Location`
/// （Cookie 归属哪个域只有服务端知道，交给 Dio 自动跟就跟丢了）。
final chaoxingDioProvider = Provider<Dio>((ref) {
  return createAppDio(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
    sendTimeout: const Duration(seconds: 25),
    followRedirects: false,
  );
});

final chaoxingHttpClientProvider = Provider<ChaoxingHttpClient>(
  (ref) => ChaoxingHttpClient(ref.watch(chaoxingDioProvider)),
);

final chaoxingAuthRemoteDataSourceProvider = Provider<ChaoxingAuthRemoteDataSource>(
  (ref) => ChaoxingAuthRemoteDataSource(ref.watch(chaoxingHttpClientProvider)),
);

final chaoxingMoocRemoteDataSourceProvider = Provider<ChaoxingMoocRemoteDataSource>(
  (ref) => ChaoxingMoocRemoteDataSource(ref.watch(chaoxingHttpClientProvider)),
);

final chaoxingNoticeRemoteDataSourceProvider = Provider<ChaoxingNoticeRemoteDataSource>(
  (ref) => ChaoxingNoticeRemoteDataSource(ref.watch(chaoxingHttpClientProvider)),
);

final chaoxingSignRemoteDataSourceProvider = Provider<ChaoxingSignRemoteDataSource>(
  (ref) => ChaoxingSignRemoteDataSource(ref.watch(chaoxingHttpClientProvider)),
);

/// 快照缓存（**按账号隔离**：box 名 `chaoxing_<账号>`）。
final chaoxingStoreProvider = FutureProvider<ChaoxingStore>(
  (ref) async => ChaoxingStore(
    await openAccountScopedBox(kChaoxingBoxName, ref.watch(currentAccountProvider)),
  ),
);

/// 仓库（会话 + 并发扫描 + 缓存）。
///
/// `currentTermCode` = **当下学期**的学期码（`261`），由校历口径的
/// `currentSchoolTerm()` 推出 —— 仓库据此**只扫当下学期**（作业是唯一没有统一
/// 接口的数据，逐课 2 请求，全扫必然撞风控；见 `domain/chaoxing_scan.dart`）。
/// 拿不到学期时传空串 = 不筛（退回全课程轮转）。
final chaoxingRepositoryProvider = FutureProvider<ChaoxingRepository>((ref) async {
  final authRepository = await ref.watch(authRepositoryProvider.future);
  final term = currentSchoolTerm(
    DateTime.now(),
    terms: ref.watch(offlineSemesterTermsProvider),
  );
  return ChaoxingRepository(
    auth: ref.watch(chaoxingAuthRemoteDataSourceProvider),
    mooc: ref.watch(chaoxingMoocRemoteDataSourceProvider),
    notice: ref.watch(chaoxingNoticeRemoteDataSourceProvider),
    sign: ref.watch(chaoxingSignRemoteDataSourceProvider),
    fetchTicket: authRepository.getServiceRedirectUrl,
    store: await ref.watch(chaoxingStoreProvider.future),
    currentTermCode: schoolTermCode(term.xn, term.xq),
  );
});

/// 刷新闸门（**非 autoDispose**：1 分钟窗口必须跨越页面重建）。
final chaoxingRefreshGateProvider = Provider<ChaoxingRefreshGate>(
  (ref) => ChaoxingRefreshGate(),
);
