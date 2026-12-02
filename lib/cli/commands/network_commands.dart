import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/data/network_usage_snapshot.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';

class NetworkCommand extends CliCommand {
  NetworkCommand({this.allowUsageCacheFallback = false});

  /// The dashboard may keep showing usable data after a failed refresh.
  final bool allowUsageCacheFallback;

  @override
  String get name => 'network';

  @override
  String get summary => '查询校园网服务与账单，确认后办理业务或管理本人设备';

  @override
  String get usage => 'sjxufe network [overview|usage|bills|payments|sessions|history|records|devices|plans|operations|stop-logs|reopen-logs|package-logs|package-options] '
      '[--year YYYY（仅 bills）] [--from YYYY-MM-DD --to YYYY-MM-DD（仅 records）] '
      '[--cached（仅 usage）] [--account ID]\n'
      'sjxufe network profile [--account ID] [--show-password --force]（默认掩码）\n'
      'sjxufe network reserve-package PLAN_NAME --force [--account ID]\n'
      'sjxufe network disconnect SESSION_KEY --force [--account ID]\n'
      'sjxufe network unbind DEVICE_KEY --force [--account ID]\n'
      'sjxufe network change-password --stdin --force [--account ID]\n'
      'sjxufe network update-profile --stdin --force [--account ID]\n'
      'sjxufe network stop now|scheduled --force [--account ID]\n'
      'sjxufe network reopen now --force [--account ID]\n'
      'sjxufe network reopen scheduled --date YYYY-MM-DD --force [--account ID]';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final opts = ctx.options;
    final view = opts.rest.isEmpty ? 'overview' : opts.rest.first;
    final reserve = view == 'reserve-package';
    final changePassword = view == 'change-password';
    final updateProfile = view == 'update-profile';
    final profile = view == 'profile';
    final revealPassword = profile && opts.boolOf('show-password');
    final deviceAction = switch (view) {
      'disconnect' => NetworkDeviceAction.disconnect,
      'unbind' => NetworkDeviceAction.unbind,
      _ => null,
    };
    final deviceKey = deviceAction != null && opts.rest.length == 2 ? opts.rest[1] : '';
    final statusAction = switch (view) {
      'stop' => NetworkStatusAction.stop,
      'reopen' => NetworkStatusAction.reopen,
      _ => null,
    };
    final mode = statusAction != null && opts.rest.length == 2 ? opts.rest[1] : '';
    final needsDate = statusAction == NetworkStatusAction.reopen && mode == 'scheduled';
    final date = _cliDate(opts.opt('date'));
    final planName = reserve && opts.rest.length == 2 ? opts.rest[1].trim() : '';
    const allowed = {
      'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose',
      'cached', 'no-refresh', 'timeout', 'year', 'from', 'to', 'force', 'date', 'stdin',
      'show-password',
    };
    final yearArg = opts.opt('year') ?? '';
    final year = opts.has('year') ? int.tryParse(yearArg) : ctx.now.year;
    const views = {'overview', 'profile', 'usage', 'bills', 'payments', 'sessions', 'history',
      'records', 'devices', 'plans', 'operations', 'stop-logs', 'reopen-logs',
      'package-logs', 'package-options', 'reserve-package', 'stop', 'reopen',
      'disconnect', 'unbind', 'change-password', 'update-profile'};
    final fromText = opts.opt('from');
    final toText = opts.opt('to');
    final from = _cliDate(fromText);
    final to = _cliDate(toText);
    final write = reserve || statusAction != null || deviceAction != null ||
        changePassword || updateProfile;
    if ((!write && opts.rest.length > 1) || !views.contains(view) ||
        (!write && !revealPassword && opts.has('force')) ||
        (!profile && opts.has('show-password')) ||
        (revealPassword && (!opts.boolOf('force') || ctx.offline)) ||
        (!(changePassword || updateProfile) && opts.has('stdin')) ||
        (!needsDate && opts.has('date')) ||
        opts.flags.keys.any((key) => !allowed.contains(key)) ||
        (opts.has('year') && (view != 'bills' || yearArg.length != 4 ||
            year == null || year < 1000 || year > 9999)) ||
        ((opts.has('from') || opts.has('to')) && (view != 'records' ||
            from == null || to == null ||
            from.isAfter(to) || to.difference(from).inDays > 366)) ||
        (view == 'records' && (from == null) != (to == null)) ||
        (view != 'records' && (opts.has('from') || opts.has('to'))) ||
        (opts.has('account') && (opts.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    if (changePassword && (opts.rest.length != 1 || !opts.boolOf('stdin') ||
        !opts.boolOf('force') || ctx.offline)) {
      throw CliUsageException('改密必须联网，并使用 --stdin --force；不接受命令行密码参数。');
    }
    if (updateProfile && (opts.rest.length != 1 || !opts.boolOf('stdin') ||
        !opts.boolOf('force') || ctx.offline)) {
      throw CliUsageException('资料更新必须联网，并使用 --stdin --force；字段通过标准输入传入。');
    }
    if (statusAction != null && (!opts.boolOf('force') || ctx.offline ||
        (mode != 'now' && mode != 'scheduled') ||
        (needsDate && (date == null || !isFutureNetworkDay(date, ctx.now))))) {
      throw CliUsageException('报停和复通必须联网，指定 now 或 scheduled 并用 --force 确认；预约复通另需 --date（明天或以后）。');
    }
    if (reserve && (planName.isEmpty || !opts.boolOf('force') || ctx.offline)) {
      throw CliUsageException('预约套餐必须联网，指定完整套餐名称并用 --force 确认。',
          hint: '先用 sjxufe network package-options 查看可选套餐。');
    }
    if (deviceAction != null) {
      final prefix = deviceAction == NetworkDeviceAction.disconnect ? 'session' : 'device';
      if (!RegExp('^${prefix}_[a-f0-9]{64}\$').hasMatch(deviceKey) ||
          !opts.boolOf('force') || ctx.offline) {
        throw CliUsageException('设备操作必须联网，指定列表给出的 key 并用 --force 确认。',
          hint: '先用 sjxufe network sessions 或 sjxufe network devices 查看列表。');
      }
    }
    if (ctx.offline && view != 'usage') {
      throw CliException(CliErrorCode.cacheMiss, '该校园网查询没有离线缓存。',
          hint: '使用 sjxufe network usage --cached 读取本周期流量快照。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final guid = await ctx.kernel.platformGuid();
    if (ctx.offline) {
      final snapshot = guid == null ? null : await ctx.kernel.cachedNetworkUsage(account, guid);
      if (snapshot == null) {
        throw CliException(CliErrorCode.cacheMiss, '没有当前账号与计费周期的校园网用量快照。');
      }
      return _cachedUsageResult(snapshot);
    }
    if (guid == null) {
      throw CliException(CliErrorCode.unavailable, '未配置微信平台标识，无法读取校园网。',
          hint: '在应用设置中为当前账号配置平台标识。');
    }
    Future<CliCommandResult> handleRequestFailure(CliException error) async {
      if (!allowUsageCacheFallback || view != 'usage') throw error;
      final snapshot = await ctx.kernel.cachedNetworkUsage(account, guid);
      if (snapshot == null) throw error;
      return _cachedUsageResult(snapshot, refreshError: error);
    }

    try {
      if (profile) {
        final result = await ctx.kernel.networkAccount(account, guid);
        return CliCommandResult({
          'userName': result.userName,
          'realName': result.realName,
          'maskedIdNumber': networkMaskIdNumber(result.idNumber),
          'planName': result.planName,
          'cycleStartsAt': result.startAt?.toIso8601String(),
          'cycleEndsAt': result.expireAt?.toIso8601String(),
          'onlineIpCount': result.ipCount,
          'maxOnlineIpCount': result.ipMaxCount,
          'multiLogin': result.multiLogin,
          'password': revealPassword
              ? result.password
              : networkMaskPassword(result.password),
          'passwordRevealed': revealPassword && result.password.isNotEmpty,
        }, meta: const {'source': 'network'});
      }
      final previousUsage = view == 'usage'
          ? await ctx.kernel.cachedNetworkUsage(account, guid)
          : null;
      if (changePassword) {
        return await _changePassword(ctx, account, guid);
      }
      if (updateProfile) {
        return await _updateProfile(ctx, account, guid);
      }
      if (deviceAction != null) {
        return await _removeDeviceTarget(ctx, account, guid, deviceAction, deviceKey);
      }
      if (statusAction != null) {
        return await _changeAccountStatus(ctx, account, guid, statusAction, mode, date);
      }
      if (reserve) {
        try {
          final log = await ctx.kernel.reserveNetworkPackage(
            account, guid, planName,
            beforeWrite: () => ctx.beginRemoteWrite(_packageOutcomeUnknown()),
          );
          return CliCommandResult(_packageLog(log), meta: const {'source': 'network'});
        } on NetworkPackageWriteException catch (error) {
          throw switch (error.failure) {
            NetworkPackageWriteFailure.choiceUnavailable => CliException(
              CliErrorCode.unavailable, error.message,
              hint: '使用 sjxufe network package-options 重新查看可选套餐。',
            ),
            NetworkPackageWriteFailure.rejected => CliException(
              CliErrorCode.network, error.message,
            ),
            NetworkPackageWriteFailure.outcomeUnknown => _packageOutcomeUnknown(),
          };
        } finally {
          ctx.endRemoteWrite();
        }
      }
      if (view == 'bills') {
        final bills = await ctx.kernel.networkBills(account, guid, year!);
        final summary = bills.summary;
        return CliCommandResult({
          'year': bills.year,
          'summary': _billTotals(summary.baseMoney, summary.usageMoney,
              summary.total, summary.minutes, summary.flowMb),
          'items': [
            for (final bill in bills.items) {
              'cycleStartsAt': bill.startAt?.toIso8601String(),
              'cycleEndDay': bill.endDay?.toIso8601String().split('T').first,
              'planName': bill.planName,
              'billedAt': bill.billedAt?.toIso8601String(),
              ..._billTotals(bill.baseMoney, bill.usageMoney, bill.total,
                  bill.minutes, bill.flowMb),
            },
          ],
        }, meta: const {'source': 'network'});
      }
      if (view == 'payments') {
        final payments = await ctx.kernel.networkPayments(account, guid);
        return CliCommandResult({
          'items': [
            for (final payment in payments) {
              'paidAt': payment.paidAt?.toIso8601String(),
              'kind': payment.kind,
              'amountYuan': _finite(payment.amount),
            },
          ],
        }, meta: const {'source': 'network'});
      }
      if (view == 'sessions') {
        final sessions = await ctx.kernel.networkOnlineSessions(account, guid);
        return CliCommandResult({'items': [
          for (final session in sessions) {
            'key': NetworkServiceRemoteDataSource.sessionKey(account, guid, session),
            'loginAt': session.loginAt?.toIso8601String(),
            'loginAtText': session.loginAtText,
            'usedSeconds': session.useSeconds,
            'uploadBytes': session.upFlow,
            'downloadBytes': session.downFlow,
            'terminalType': session.terminalLabel,
          },
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'history') {
        final records = await ctx.kernel.networkLoginHistory(account, guid);
        return CliCommandResult({'items': [
          for (final record in records) {
            'loginAt': record.loginAt?.toIso8601String(),
            'logoutAt': record.logoutAt?.toIso8601String(),
            'online': record.online,
            'minutes': record.minutes,
            'flowMb': _finite(record.flowMb),
            'payStyle': record.payStyle,
            'costYuan': _finite(record.costMoney),
            'terminalType': record.terminalLabel,
          },
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'records') {
        final end = to ?? DateTime(ctx.now.year, ctx.now.month, ctx.now.day);
        final start = from ?? DateTime(end.year - 1, end.month, end.day);
        final records = await ctx.kernel.networkUsageRecords(
          account, guid, from: start, to: end,
        );
        return CliCommandResult({
          'from': start.toIso8601String().split('T').first,
          'to': end.toIso8601String().split('T').first,
          'items': [for (final record in records) {
            'loginAt': record.loginAt?.toIso8601String(),
            'logoutAt': record.logoutAt?.toIso8601String(),
            'minutes': record.minutes,
            'flowMb': _finite(record.flowMb),
            'costYuan': _finite(record.costMoney),
            'internationalUploadMb': _finite(record.internetUpFlow),
            'internationalDownloadMb': _finite(record.internetDownFlow),
            'domesticUploadMb': _finite(record.chinanetUpFlow),
            'domesticDownloadMb': _finite(record.chinanetDownFlow),
          }],
        }, meta: const {'source': 'network'});
      }
      if (view == 'devices') {
        final devices = await ctx.kernel.networkDevices(account, guid);
        return CliCommandResult({'items': [
          for (final device in devices) {
            'key': NetworkServiceRemoteDataSource.deviceKey(account, guid, device),
            'online': device.online,
            'terminalType': device.terminalLabel,
            'lastLoginAt': device.lastLoginText,
          },
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'plans') {
        final plans = await ctx.kernel.networkPlans(account, guid);
        return CliCommandResult({'items': [
          for (final plan in plans) {
            'name': plan.name,
            'description': plan.description,
            'selectable': plan.selectable,
          },
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'operations') {
        final logs = await ctx.kernel.networkOperatorLogs(account, guid);
        return CliCommandResult({'items': [
          for (final log in logs) {
            'operatedAt': log.operatedAt?.toIso8601String() ?? log.operatedAtText,
            'description': log.description,
          },
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'stop-logs') {
        final logs = await ctx.kernel.networkStopLogs(account, guid);
        return CliCommandResult({'items': [
          for (final log in logs) {'operatedAt': log.operatedAt?.toIso8601String()},
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'reopen-logs') {
        final logs = await ctx.kernel.networkReopenLogs(account, guid);
        return CliCommandResult({'items': [
          for (final log in logs) {'operatedAt': log.operatedAt?.toIso8601String()},
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'package-logs') {
        final logs = await ctx.kernel.networkPackageLogs(account, guid);
        return CliCommandResult({'items': [
          for (final log in logs) _packageLog(log),
        ]}, meta: const {'source': 'network'});
      }
      if (view == 'package-options') {
        final options = await ctx.kernel.networkPackageOptions(account, guid);
        return CliCommandResult({'items': [
          for (final plan in options.options) {
            'name': plan.name,
            'description': plan.description,
          },
        ]}, meta: const {'source': 'network'});
      }
      final result = await ctx.kernel.networkOverview(account, guid);
      final usage = projectNetworkUsage(account, result);
      if (view == 'usage' && usage == null) {
        return handleRequestFailure(_requestFailed());
      }
      final usageSnapshot = view == 'usage' && usage != null
          ? await ctx.kernel.cachedNetworkUsage(account, guid)
          : null;
      final change = view == 'usage' && usage != null
          ? networkUsageChange(previousUsage?.value, usage)
          : null;
      return CliCommandResult({
        'usedFlowMb': _finite(result.useFlow),
        'cycleStartsAt': result.startAt?.toIso8601String(),
        'cycleEndsAt': result.expireAt?.toIso8601String(),
        if (view == 'usage') ...{
          'planName': result.planName,
          'usedMinutes': result.useTime,
          'change': change == null
              ? null
              : {'kind': change.kind.name, 'text': change.text},
        },
        if (view == 'overview') ...{
          'usedMinutes': result.useTime,
          'remainingFlowMb': _finite(result.leftFlow),
          'remainingMinutes': result.leftTime,
          'balanceYuan': _finite(result.leftMoney),
          'planName': result.planName,
          'planArea': result.planArea,
          'planGroupName': result.planGroupName,
          'planGroupDescription': result.planGroupDesc,
          'billingMode': result.payStyle,
          'active': result.active,
          'onlineIpCount': result.ipCount,
          'maxOnlineIpCount': result.ipMaxCount,
          'multiLogin': result.multiLogin,
        },
      }, meta: {
        'source': 'network',
        if (usageSnapshot != null)
          'fetchedAt': usageSnapshot.savedAt.toIso8601String(),
      });
    } on NetworkServiceException catch (e) {
      if (e.accountMismatch) {
        return handleRequestFailure(CliException(
          CliErrorCode.unavailable, '校园网账号与当前登录账号不一致。',
          hint: '检查设置里的平台标识是否属于当前账号。',
        ));
      }
      return handleRequestFailure(_requestFailed());
    } on DioException {
      return handleRequestFailure(_requestFailed());
    } on FormatException {
      return handleRequestFailure(_requestFailed());
    } on UnsupportedError {
      // A non-finite value in an integer field can fail during remote parsing.
      return handleRequestFailure(_requestFailed());
    }
  }

  CliCommandResult _cachedUsageResult(
    ({NetworkUsageSnapshot value, DateTime savedAt}) snapshot, {
    CliException? refreshError,
  }) {
    String? date(int? value) => value == null ? null :
        DateTime.fromMillisecondsSinceEpoch(value).toIso8601String();
    final usage = snapshot.value;
    return CliCommandResult({
      'usedFlowMb': usage.mb,
      'cycleStartsAt': date(usage.start),
      'cycleEndsAt': date(usage.end),
    }, meta: {
      'source': 'cache',
      'fetchedAt': snapshot.savedAt.toIso8601String(),
      if (refreshError != null) 'refreshError': {
        'code': refreshError.code.wire,
        'message': refreshError.message,
      },
    }, human: refreshError == null ? null : '${usage.mb} MB 已用（流量更新失败，当前显示缓存）');
  }

  CliException _requestFailed() =>
      CliException(CliErrorCode.network, '校园网服务请求失败或响应格式异常。');

  Future<CliCommandResult> _changePassword(
    CliRunContext ctx, String account, String guid,
  ) async {
    final readLine = ctx.readInputLine;
    const inputHelp = '请从管道或重定向提供一行 UTF-8 JSON，只包含 oldPassword 和 newPassword 两个字符串。';
    if (readLine == null) throw CliUsageException(inputHelp);
    Object? input;
    try {
      final line = await readLine();
      if (line != null) input = jsonDecode(line);
    } catch (_) {
      throw CliUsageException(inputHelp);
    }
    if (input is! Map<String, dynamic> || input.length != 2 ||
        input['oldPassword'] is! String || input['newPassword'] is! String) {
      throw CliUsageException(inputHelp);
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown, '上网密码修改结果未确认。',
      hint: '先通过校园网认证页面核对，不要重复提交。',
    );
    try {
      await ctx.kernel.changeNetworkPassword(
        account, guid, oldPassword: input['oldPassword'] as String,
        newPassword: input['newPassword'] as String,
        beforeWrite: () => ctx.beginRemoteWrite(uncertain),
      );
      return CliCommandResult({'status': 'accepted'}, meta: const {'source': 'network'});
    } on NetworkPasswordWriteException catch (error) {
      throw switch (error.failure) {
        NetworkPasswordWriteFailure.invalidInput => CliUsageException(error.message),
        NetworkPasswordWriteFailure.rejected => CliException(CliErrorCode.network, error.message),
        NetworkPasswordWriteFailure.outcomeUnknown => uncertain,
      };
    } finally {
      ctx.endRemoteWrite();
    }
  }

  Future<CliCommandResult> _updateProfile(
    CliRunContext ctx, String account, String guid,
  ) async {
    final readLine = ctx.readInputLine;
    const inputHelp = '请从管道或重定向提供一行 UTF-8 JSON，且必须明确提供非空字符串 phone、email、address、company 四个字段；不会猜测或补齐未提供的资料。';
    if (readLine == null) throw CliUsageException(inputHelp);
    Object? input;
    try {
      final line = await readLine();
      if (line != null) input = jsonDecode(line);
    } catch (_) {
      throw CliUsageException(inputHelp);
    }
    const fields = {'phone', 'email', 'address', 'company'};
    if (input is! Map<String, dynamic> ||
        input.length != fields.length ||
        input.keys.any((key) => !fields.contains(key)) ||
        input.values.any((value) => value is! String || value.trim().isEmpty)) {
      throw CliUsageException(inputHelp);
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown, '校园网资料更新结果未确认。',
      hint: '先在校园网账号设置页核对资料，不要立即重复提交。',
    );
    var writeStarted = false;
    try {
      final result = await ctx.kernel.updateNetworkProfile(
        account,
        guid,
        phone: (input['phone'] as String).trim(),
        email: (input['email'] as String).trim(),
        address: (input['address'] as String).trim(),
        company: (input['company'] as String).trim(),
        beforeWrite: () {
          ctx.beginRemoteWrite(uncertain);
          writeStarted = true;
        },
      );
      if (!result.success) {
        throw CliException(CliErrorCode.network, result.message.isEmpty
            ? '校园网服务拒绝了资料更新。' : result.message);
      }
      return CliCommandResult({'status': 'accepted'}, meta: const {'source': 'network'});
    } on NetworkServiceException {
      if (writeStarted) throw uncertain;
      rethrow;
    } on NetworkProfileWriteException catch (error) {
      if (error.failure == NetworkProfileWriteFailure.outcomeUnknown) {
        throw uncertain;
      }
      throw CliException(CliErrorCode.network, error.message);
    } on DioException {
      if (writeStarted) throw uncertain;
      throw _requestFailed();
    } finally {
      ctx.endRemoteWrite();
    }
  }

  CliException _packageOutcomeUnknown() => CliException(
    CliErrorCode.outcomeUnknown, '套餐预约结果未确认。',
    hint: '先用 sjxufe network package-logs 检查套餐变更记录，不要重复提交。',
  );

  Future<CliCommandResult> _removeDeviceTarget(
    CliRunContext ctx, String account, String guid, NetworkDeviceAction action,
    String key,
  ) async {
    final view = action == NetworkDeviceAction.disconnect ? 'sessions' : 'devices';
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown, '设备操作结果未确认。',
      hint: '先用 sjxufe network $view 检查，不要重复提交。',
    );
    try {
      await ctx.kernel.removeNetworkDeviceTarget(
        account, guid, action, key, beforeWrite: () => ctx.beginRemoteWrite(uncertain),
      );
      return CliCommandResult({'action': action.name, 'status': 'confirmed'},
        meta: const {'source': 'network'});
    } on NetworkDeviceWriteException catch (error) {
      throw switch (error.failure) {
        NetworkDeviceWriteFailure.targetUnavailable => CliException(
          CliErrorCode.unavailable, error.message,
          hint: '使用 sjxufe network $view 重新选择目标。',
        ),
        NetworkDeviceWriteFailure.outcomeUnknown => uncertain,
      };
    } finally {
      ctx.endRemoteWrite();
    }
  }

  Future<CliCommandResult> _changeAccountStatus(
    CliRunContext ctx, String account, String guid, NetworkStatusAction action,
    String mode, DateTime? date,
  ) async {
    final immediate = mode == 'now';
    final label = action == NetworkStatusAction.stop ? '报停' : '复通';
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown, '$label结果未确认。',
      hint: '先查看 sjxufe network overview 和 sjxufe network ${action.name}-logs，不要重复提交。',
    );
    try {
      await ctx.kernel.changeNetworkAccountStatus(
        account, guid, action, immediate: immediate, date: date, now: ctx.now,
        beforeWrite: () => ctx.beginRemoteWrite(uncertain),
      );
      return CliCommandResult({
        'action': action.name,
        'mode': mode,
        'status': immediate ? 'effective' : 'accepted',
        if (immediate) 'active': action == NetworkStatusAction.reopen,
        if (date != null) 'date': date.toIso8601String().split('T').first,
      }, meta: const {'source': 'network'});
    } on NetworkStatusWriteException catch (error) {
      throw switch (error.failure) {
        NetworkStatusWriteFailure.alreadyEffective => CliException(
          CliErrorCode.unavailable, error.message,
        ),
        NetworkStatusWriteFailure.rejected => CliException(
          CliErrorCode.network, error.message,
        ),
        NetworkStatusWriteFailure.outcomeUnknown => uncertain,
      };
    } finally {
      ctx.endRemoteWrite();
    }
  }
}

Map<String, Object?> _packageLog(NetworkPackageLog log) => {
  'changedAt': log.changedAt?.toIso8601String(),
  'effectiveAt': log.effectiveAt?.toIso8601String(),
  'fromPlan': log.fromPlan,
  'toPlan': log.toPlan,
  'state': log.state,
};

double? _finite(double value) => value.isFinite ? value : null;

Map<String, Object?> _billTotals(double base, double usage, double total,
    int minutes, double flow) => {
  'baseYuan': _finite(base),
  'usageYuan': _finite(usage),
  'totalYuan': _finite(total),
  'minutes': minutes,
  'flowMb': _finite(flow),
};

DateTime? _cliDate(String? value) {
  if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return null;
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.toIso8601String().substring(0, 10) != value) {
    return null;
  }
  return DateTime(parsed.year, parsed.month, parsed.day);
}
