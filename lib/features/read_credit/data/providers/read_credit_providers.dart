/// 阅读学分平台 provider 链。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

/// AppKernel 统一装配；provider 只适配 GUI 的账号监听与页面生命周期。
final readCreditDioProvider = Provider((ref) => AppKernel.instance.readCreditDio);

final readCreditRepositoryProvider = FutureProvider((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const ReadCreditApiException('请先登录后再查看阅读学分');
  }
  return AppKernel.instance.readCreditRepository(account: account);
});

/// 学分查询（5 项达标 + 学分状态）。
final readCreditScoreProvider = FutureProvider<ReadCreditScore>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const ReadCreditApiException('请先登录后再查看阅读学分');
  }
  final repo = await ref.watch(readCreditRepositoryProvider.future);
  return repo.fetchScore(account);
});

/// 某一项的明细表。
final readCreditDetailProvider =
    FutureProvider.family<ReadCreditDetail, ReadCreditKind>((ref, kind) async {
      final account = ref.watch(currentAccountProvider);
      if (account.isEmpty) {
        throw const ReadCreditApiException('请先登录后再查看阅读学分');
      }
      final repo = await ref.watch(readCreditRepositoryProvider.future);
      return repo.fetchDetail(account, kind);
    });

/// 四部分进度聚合由 GUI 与 CLI 共用的纯 Dart 应用内核提供。
final readCreditProgressProvider = FutureProvider<ReadCreditProgressBundle>((
  ref,
) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const ReadCreditApiException('请先登录后再查看阅读学分');
  }
  return AppKernel.instance.readCreditProgress(account: account);
});
