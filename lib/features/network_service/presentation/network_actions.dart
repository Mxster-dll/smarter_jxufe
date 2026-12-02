/// 网络服务写操作的统一执行外壳（确认 → 执行 → 提示 → 对账刷新）。
///
/// 口径与选课写操作一致（AGENTS.md §15.5）：**写后一律重新拉一次数据对账**，
/// 不靠返回文案断定成败；返回文案只用于给用户一句即时反馈。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_common.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 取当前平台 GUID；未配置抛 [NetworkServiceException]（`needGuid == true`）。
Future<String> requireGuidForAction(WidgetRef ref) async {
  final guid = await ref.read(networkServiceGuidProvider.future);
  if (guid == null || guid.isEmpty) {
    throw const NetworkServiceException(
      kNetworkServiceNeedGuid,
      needGuid: true,
    );
  }
  return guid;
}

/// 执行一次网络服务写操作。
///
/// - [action] 拿到 GUID（写操作都要先按 GUID 取页面 token）返回服务端结果；
/// - [invalidate] 成功后调用，用于失效相关 provider 做**写后对账**；
/// - 失败（抛异常或 `success == false`）只提示，不刷新。
Future<NetworkActionResult?> runNetworkAction(
  BuildContext context,
  WidgetRef ref, {
  required Future<NetworkActionResult> Function(String guid) action,
  String? successFallback,
  VoidCallback? invalidate,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  var dialogOpen = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      ),
    ).then((_) => dialogOpen = false),
  );

  void closeDialog() {
    if (dialogOpen && navigator.mounted) {
      dialogOpen = false;
      navigator.pop();
    }
  }

  void toast(String message) {
    if (!context.mounted || !messenger.mounted) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
      );
  }

  try {
    final guid = await requireGuidForAction(ref);
    final result = await action(guid);
    closeDialog();
    if (result.success) {
      invalidate?.call();
      toast(
        result.message.isNotEmpty
            ? result.message
            : (successFallback ?? '操作成功'),
      );
      return result;
    }
    toast(result.message.isEmpty ? '操作失败' : result.message);
    return result;
  } catch (error) {
    closeDialog();
    toast(friendlyErrorText(error));
    return null;
  }
}

/// 直接取数据源（写操作闭包内用）。
NetworkServiceRemoteDataSource networkSourceOf(WidgetRef ref) =>
    ref.read(networkServiceDataSourceProvider);

Future<void> confirmNetworkDisconnect(
  BuildContext context, WidgetRef ref, NetworkOnlineSession session,
) => _confirmDeviceTarget(
  context, ref,
  action: NetworkDeviceAction.disconnect,
  keyFor: (account, guid) => NetworkServiceRemoteDataSource.sessionKey(account, guid, session),
  title: '强制下线', confirmText: '强制下线', success: '已强制下线',
  message: '确定要断开 ${session.ip}（${session.terminalLabel}）的在线连接吗？\n'
      '该设备会立刻掉线，需要重新认证才能上网。',
);

Future<void> confirmNetworkUnbind(
  BuildContext context, WidgetRef ref, NetworkDevice device,
) => _confirmDeviceTarget(
  context, ref,
  action: NetworkDeviceAction.unbind,
  keyFor: (account, guid) => NetworkServiceRemoteDataSource.deviceKey(account, guid, device),
  title: '解绑设备', confirmText: '解绑', success: '已解绑该设备',
  message: '确定解绑 ${networkFormatMac(device.mac)} 吗？\n解绑后该设备需要重新认证才能上网。',
);

Future<void> _confirmDeviceTarget(
  BuildContext context, WidgetRef ref, {
  required NetworkDeviceAction action,
  required String? Function(String account, String guid) keyFor,
  required String title,
  required String confirmText,
  required String success,
  required String message,
}) async {
  final account = ref.read(currentAccountProvider);
  bool stillCurrent() => context.mounted && ref.read(currentAccountProvider) == account;
  final ok = await networkConfirm(context, title: title, message: message,
      confirmText: confirmText, danger: true);
  if (!ok || !context.mounted || ref.read(currentAccountProvider) != account) return;
  final dio = ref.read(wxcourseDioProvider);
  void requireCurrent() {
    if (!stillCurrent()) {
      throw const NetworkServiceException('账号已切换，未提交办理。');
    }
  }

  void refresh() {
    if (!stillCurrent()) return;
    ref.invalidate(networkOnlineSessionsProvider);
    ref.invalidate(networkDevicesProvider);
    ref.invalidate(networkAccountProvider);
    ref.invalidate(networkLoginHistoryProvider);
  }

  await runNetworkAction(context, ref, action: (guid) async {
    requireCurrent();
    final key = keyFor(account, guid);
    if (key == null) {
      throw const NetworkServiceException('无法确认选中的目标，请重新查看列表。');
    }
    try {
      await AppKernel.instance.removeNetworkDeviceTarget(
        account, guid, action, key, dio: dio, beforeWrite: requireCurrent,
      );
    } on NetworkDeviceWriteException {
      refresh();
      rethrow;
    }
    return NetworkActionResult(success: true, message: success);
  }, invalidate: refresh);
}
