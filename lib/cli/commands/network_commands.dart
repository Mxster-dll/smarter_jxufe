import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_account_services.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_bill_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_device_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_profile_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_reopen_date_window.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_failures.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_log_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_status_options.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_usage_record_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_usage_snapshot.dart';

class NetworkCommand extends CliCommand {
  NetworkCommand({this.allowUsageCacheFallback = false});

  /// The dashboard may keep showing usable data after a failed refresh.
  final bool allowUsageCacheFallback;

  @override
  String get name => 'network';

  @override
  String get summary => '查询校园网服务与账单，确认后办理业务或管理本人设备';

  @override
  String get usage => 'sjxufe network [overview|services|usage|bills|payments|sessions|history|records|devices|device-screen|plans|operations|service-logs|stop-logs|reopen-logs|package-logs|package-options] '
      '[--year YYYY（仅 bills）] [--from YYYY-MM-DD --to YYYY-MM-DD（仅 records）] '
      '[--range recent-year|this-year|last-year（仅 records，与自定义日期互斥）] '
      '[--cached（仅 usage、services）] [--account ID]\n'
      'sjxufe network services --cached [--account ID]（仅服务入口，不读取账号卡片）\n'
      'sjxufe network sessions|history|records|devices|device-screen --show-sensitive --force [--account ID]（显示本人 IP/MAC）\n'
      'sjxufe network operations|payments --show-sensitive --force [--account ID]（显示本人记录的受理终端和备注）\n'
      'sjxufe network service-logs|stop-logs|reopen-logs|package-logs --show-sensitive --force [--account ID]（显示本人记录的备注或复通说明）\n'
      'sjxufe network profile [--account ID] [--show-password --force]（默认掩码）\n'
      'sjxufe network reserve-package PLAN_NAME --plan-ref REF --force [--account ID]\n'
      'sjxufe network disconnect-preview SESSION_KEY [--account ID]（只读核验及后果）\n'
      'sjxufe network unbind-preview DEVICE_KEY [--account ID]（只读核验及后果）\n'
      'sjxufe network disconnect SESSION_KEY --force [--account ID]\n'
      'sjxufe network unbind DEVICE_KEY --force [--account ID]\n'
      'sjxufe network change-password --stdin --force [--account ID]\n'
      'sjxufe network update-profile --stdin --force [--account ID]（提供 phone、email、address、company；留空写 ""）\n'
      'sjxufe network status-options [--cached]（报停与复通方式、效果及日期要求，不需要账号）\n'
      'sjxufe network stop-preview now|scheduled [--cached]（离线预览，不提交）\n'
      'sjxufe network reopen-preview now|scheduled [--date YYYY-MM-DD（仅 scheduled，必填）] [--cached]\n'
      'sjxufe network stop now|scheduled --force [--account ID]\n'
      'sjxufe network reopen-options [--cached]（预约复通可选日期，不需要账号）\n'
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
    final canShowDeviceAddresses = const {
      'sessions', 'history', 'records', 'devices', 'device-screen',
    }.contains(view);
    final canShowLogDetails = const {
      'operations', 'payments', 'service-logs', 'stop-logs', 'reopen-logs', 'package-logs',
    }.contains(view);
    final canShowSensitive = canShowDeviceAddresses || canShowLogDetails;
    final showSensitive = canShowSensitive && opts.boolOf('show-sensitive');
    final showDeviceAddresses = canShowDeviceAddresses && showSensitive;
    final deviceAction = switch (view) {
      'disconnect' || 'disconnect-preview' => NetworkDeviceAction.disconnect,
      'unbind' || 'unbind-preview' => NetworkDeviceAction.unbind,
      _ => null,
    };
    final devicePreview = view == 'disconnect-preview' || view == 'unbind-preview';
    final deviceKey = deviceAction != null && opts.rest.length == 2 ? opts.rest[1] : '';
    final statusPreview = view == 'stop-preview' || view == 'reopen-preview';
    final statusOptions = switch (view) {
      'stop' || 'stop-preview' => NetworkStatusOptions.stop,
      'reopen' || 'reopen-preview' => NetworkStatusOptions.reopen,
      _ => null,
    };
    final mode = statusOptions != null && opts.rest.length == 2 ? opts.rest[1] : '';
    final timing = switch (mode) {
      'now' => NetworkStatusTiming.now,
      'scheduled' => NetworkStatusTiming.scheduled,
      _ => null,
    };
    final needsDate = timing != null && statusOptions?.requiresDate(timing) == true;
    final date = _cliDate(opts.opt('date'));
    final planName = reserve && opts.rest.length == 2 ? opts.rest[1].trim() : '';
    final planRef = opts.opt('plan-ref') ?? '';
    const allowed = {
      'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose',
      'cached', 'no-refresh', 'timeout', 'year', 'from', 'to', 'force', 'date', 'stdin',
      'show-password', 'show-sensitive', 'range', 'plan-ref',
    };
    final yearArg = opts.opt('year') ?? '';
    final billYears = view == 'bills' ? NetworkMonthBills.availableYears(ctx.now) : null;
    final year = opts.has('year') ? int.tryParse(yearArg) : billYears?.first;
    const views = {'overview', 'services', 'profile', 'usage', 'bills', 'payments', 'sessions', 'history',
      'records', 'devices', 'device-screen', 'plans', 'operations', 'service-logs', 'stop-logs', 'reopen-logs',
      'package-logs', 'package-options', 'reserve-package', 'stop', 'reopen', 'stop-preview', 'reopen-preview',
      'status-options', 'reopen-options', 'disconnect', 'unbind', 'disconnect-preview',
      'unbind-preview', 'change-password', 'update-profile'};
    final fromText = opts.opt('from');
    final toText = opts.opt('to');
    final from = _cliDate(fromText);
    final to = _cliDate(toText);
    final rangePreset = opts.opt('range');
    final presets = NetworkUsageQuery.presets(ctx.now);
    final hasCustomRange = opts.has('from') || opts.has('to');
    final write = reserve || (statusOptions != null && !statusPreview) ||
        (deviceAction != null && !devicePreview) ||
        changePassword || updateProfile;
    if ((!write && !devicePreview && !statusPreview && opts.rest.length > 1) || !views.contains(view) ||
        (!write && !revealPassword && !showSensitive && opts.has('force')) ||
        (!profile && opts.has('show-password')) ||
        (revealPassword && (!opts.boolOf('force') || ctx.offline)) ||
        (opts.has('show-sensitive') &&
            (!showSensitive || !opts.boolOf('force') || ctx.offline)) ||
        (!(changePassword || updateProfile) && opts.has('stdin')) ||
        (!needsDate && opts.has('date')) ||
        (!reserve && opts.has('plan-ref')) ||
        opts.flags.keys.any((key) => !allowed.contains(key)) ||
        (opts.has('year') && (view != 'bills' || yearArg.length != 4 ||
            year == null || year < 1000 || year > 9999)) ||
        (hasCustomRange && (view != 'records' ||
            from == null || to == null ||
            from.isAfter(to) || to.difference(from).inDays > 366)) ||
        (opts.has('range') && (view != 'records' || hasCustomRange ||
            !presets.containsKey(rangePreset))) ||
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
    if (view == 'status-options') return _statusOptions();
    if (statusPreview && timing == null) {
      throw CliUsageException('报停和复通预览须指定 now 或 scheduled。');
    }
    if (statusOptions != null && !statusPreview &&
        (!opts.boolOf('force') || ctx.offline || timing == null)) {
      throw CliUsageException('报停和复通必须联网，指定 now 或 scheduled 并用 --force 确认。');
    }
    if (needsDate || view == 'reopen-options') {
      final window = NetworkReopenDateWindow(ctx.now);
      final earliest = networkFormatDate(window.earliest);
      final latest = networkFormatDate(window.latest);
      if (view == 'reopen-options') {
        return CliCommandResult({
          'earliestDate': earliest,
          'latestDate': latest,
        }, meta: const {'source': 'local', 'account': null},
          human: '预约复通可选日期：$earliest 至 $latest（含起止日）');
      }
      if (date == null || !window.contains(date)) {
        throw CliUsageException('预约复通需要 --date，可选日期为 $earliest 至 $latest（含起止日）。',
          hint: '使用 sjxufe network reopen-options 查询可选日期。');
      }
    }
    if (statusPreview) return _previewAccountStatus(statusOptions!, timing!, date);
    if (reserve && (planName.isEmpty || !RegExp(r'^plan_[0-9a-f]{64}$').hasMatch(planRef) ||
        !opts.boolOf('force') || ctx.offline)) {
      throw CliUsageException('预约套餐必须联网，指定完整套餐名称和 --plan-ref，并用 --force 确认。',
          hint: '先用 sjxufe network package-options 查看可选套餐。');
    }
    if (deviceAction != null) {
      final prefix = deviceAction == NetworkDeviceAction.disconnect ? 'session' : 'device';
      if (!RegExp('^${prefix}_[a-f0-9]{64}\$').hasMatch(deviceKey) ||
          (!devicePreview && !opts.boolOf('force')) || ctx.offline) {
        throw CliUsageException(devicePreview
          ? '设备操作预览必须联网，并指定列表给出的 key。'
          : '设备操作必须联网，指定列表给出的 key 并用 --force 确认。',
          hint: '先用 sjxufe network sessions 或 sjxufe network devices 查看列表。');
      }
    }
    if (ctx.offline && view != 'usage' && view != 'services') {
      throw CliException(CliErrorCode.cacheMiss, '该校园网查询没有离线缓存。',
          hint: '使用 sjxufe network usage --cached 读取本周期流量快照。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    if (view == 'services' && ctx.offline) {
      return _serviceScreenResult(
        _sectionError(CliException(CliErrorCode.cacheMiss, '校园网账号卡片没有离线缓存。')),
        source: 'local',
      );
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
      final error = CliException(CliErrorCode.unavailable, '未配置微信平台标识，无法读取校园网。',
          hint: '在应用设置中为当前账号配置平台标识。');
      if (view == 'services') {
        return _serviceScreenResult(_sectionError(error), source: 'local');
      }
      throw error;
    }
    Future<CliCommandResult> handleRequestFailure(CliException error) async {
      if (!allowUsageCacheFallback || view != 'usage') throw error;
      final snapshot = await ctx.kernel.cachedNetworkUsage(account, guid);
      if (snapshot == null) throw error;
      return _cachedUsageResult(snapshot, refreshError: error);
    }

    try {
      if (view == 'services') {
        return _serviceScreenResult(
          await _readSection(() async {
            final result = await ctx.kernel.networkAccount(account, guid);
            return {
              'status': 'ok',
              'data': {
                'active': result.active,
                'statusLabel': result.statusLabel,
                'balanceYuan': _finite(result.leftMoney),
                'planName': result.planName,
                'billingModeLabel': result.payStyleLabel,
                'billingCycleText': result.serviceBillingCycle,
              },
            };
          }),
          source: 'network',
        );
      }
      if (profile) {
        final result = await ctx.kernel.networkAccount(account, guid);
        final rows = NetworkProfileDisplay.rows(result);
        return CliCommandResult({
          'userName': result.userName,
          'realName': result.realName,
          'maskedIdNumber': networkMaskIdNumber(result.idNumber),
          'planName': result.planName,
          'cycleStartsAt': result.startAt?.toIso8601String(),
          'cycleEndsAt': result.expireAt?.toIso8601String(),
          'billingCycleText': result.serviceBillingCycle,
          'onlineIpCount': result.ipCount,
          'maxOnlineIpCount': result.ipMaxCount,
          'multiLogin': result.multiLogin,
          'password': revealPassword
              ? result.password
              : networkMaskPassword(result.password),
          'passwordRevealed': revealPassword && result.password.isNotEmpty,
          'display': {
            'title': NetworkProfileDisplay.title,
            'accountTitle': NetworkProfileDisplay.accountTitle,
            'accountRows': [for (final row in rows)
              {'id': row.id, 'label': row.label, 'value': row.value}],
            'idNumberNotice': NetworkProfileDisplay.idNumberNotice,
            'contact': {
              'title': NetworkProfileDisplay.contactTitle,
              'notice': NetworkProfileDisplay.contactNotice,
              'fields': [for (final field in NetworkContactField.values)
                {'id': field.name, 'label': field.label}],
              'actionLabel': NetworkProfileDisplay.contactAction,
            },
            'password': {
              'title': NetworkProfileDisplay.passwordTitle,
              'description': NetworkProfileDisplay.passwordDescription,
              'notice': NetworkProfileDisplay.passwordNotice,
              'actionLabel': NetworkProfileDisplay.passwordAction,
            },
          },
        }, meta: const {'source': 'network'}, human: [
          NetworkProfileDisplay.title,
          NetworkProfileDisplay.accountTitle,
          for (final row in rows) '${row.label}：${row.value}',
          NetworkProfileDisplay.idNumberNotice,
          NetworkProfileDisplay.contactTitle,
          NetworkProfileDisplay.contactNotice,
          for (final field in NetworkContactField.values) field.label,
          NetworkProfileDisplay.contactAction,
          NetworkProfileDisplay.passwordTitle,
          '${NetworkProfileDisplay.passwordDescription}：${NetworkProfileDisplay.passwordNotice}',
          if (revealPassword && result.password.isNotEmpty)
            '${NetworkProfileDisplay.passwordTitle}：${result.password}',
        ].join('\n'));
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
        if (devicePreview) {
          return await _previewDeviceTarget(ctx, account, guid, deviceAction, deviceKey);
        }
        return await _removeDeviceTarget(ctx, account, guid, deviceAction, deviceKey);
      }
      if (statusOptions != null) {
        final statusAction = statusOptions == NetworkStatusOptions.stop
            ? NetworkStatusAction.stop : NetworkStatusAction.reopen;
        return await _changeAccountStatus(ctx, account, guid, statusAction, mode, date);
      }
      if (reserve) {
        try {
          final log = await ctx.kernel.reserveNetworkPackage(
            account, guid, planName, planRef: planRef,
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
        final availableYears = billYears!;
        final bills = await ctx.kernel.networkBills(account, guid, year!);
        final summary = bills.summary;
        final display = bills.display;
        final rows = [for (final bill in bills.items) (bill: bill, display: bill.display)];
        return CliCommandResult({
          'year': bills.year,
          'availableYears': availableYears,
          'emptyReason': bills.items.isEmpty ? 'no_records' : null,
          'emptyText': bills.emptyText,
          'summary': _billTotals(summary.baseMoney, summary.usageMoney,
              summary.total, summary.minutes, summary.flowMb),
          'display': display == null ? null : {
            'baseLabel': display.baseLabel, 'baseValue': display.baseValue,
            'usageLabel': display.usageLabel, 'usageValue': display.usageValue,
            'totalLabel': display.totalLabel, 'totalValue': display.totalValue,
            'unit': display.unit, 'usageText': display.usageText,
          },
          'items': [
            for (final (:bill, display: row) in rows) {
              'cycleStartsAt': bill.startAt?.toIso8601String(),
              'cycleEndDay': bill.endDay?.toIso8601String().split('T').first,
              'planName': bill.planName,
              'billedAt': bill.billedAt?.toIso8601String(),
              ..._billTotals(bill.baseMoney, bill.usageMoney, bill.total,
                  bill.minutes, bill.flowMb),
              'display': {'title': row.title, 'subtitle': row.subtitle, 'trailing': row.trailing},
            },
          ],
        }, meta: const {'source': 'network'}, human: [
          '账单年份：${bills.year}（快捷年份：${availableYears.join('、')}）',
          '切换年份：sjxufe network bills --year YYYY --human [--account ID]',
          if (display == null) bills.emptyText! else ...[
            '${display.baseLabel}：${display.baseValue} ${display.unit}',
            '${display.usageLabel}：${display.usageValue} ${display.unit}',
            '${display.totalLabel}：${display.totalValue} ${display.unit}',
            display.usageText,
            for (final row in rows)
              '${row.display.title} · ${row.display.trailing}\n${row.display.subtitle}',
          ],
        ].join('\n'));
      }
      if (view == 'payments') {
        final payments = await ctx.kernel.networkPayments(account, guid);
        final total = NetworkPayment.totalAmount(payments);
        final totalDisplay = networkPaymentTotalDisplay(total);
        final rows = [
          for (final payment in payments)
            (payment: payment, display: networkPaymentDisplay(payment, showDetails: showSensitive)),
        ];
        return CliCommandResult({
          'emptyReason': payments.isEmpty ? 'no_records' : null,
          'emptyText': payments.isEmpty ? networkPaymentsEmptyText : null,
          'summary': {'totalYuan': _finite(total)},
          'display': payments.isEmpty ? null : {
            'label': totalDisplay.label,
            'value': totalDisplay.value,
            'unit': totalDisplay.unit,
          },
          'items': [
            for (final (:payment, :display) in rows) {
              'paidAt': payment.paidAt?.toIso8601String(),
              'paidAtText': payment.paidAtText,
              'kind': payment.kind,
              'amountYuan': _finite(payment.amount),
              if (showSensitive) 'terminal': payment.terminal,
              if (showSensitive) 'memo': payment.memo,
              'display': {
                'title': display.title,
                'subtitle': display.subtitle,
                'trailing': display.trailing,
              },
            },
          ],
        }, meta: const {'source': 'network'},
          human: payments.isEmpty ? networkPaymentsEmptyText : [
            '${totalDisplay.label}：${totalDisplay.value} ${totalDisplay.unit}',
            for (final row in rows)
              '${row.display.title} · ${row.display.trailing}\n${row.display.subtitle}',
          ].join('\n'));
      }
      if (view == 'sessions' || view == 'devices' || view == 'device-screen') {
        Future<List<Map<String, Object?>>> online() async => [
          for (final session in await ctx.kernel.networkOnlineSessions(account, guid))
            _sessionItem(ctx, session, account, guid, showDeviceAddresses),
        ];
        Future<List<Map<String, Object?>>> bound() async => [
          for (final device in await ctx.kernel.networkDevices(account, guid))
            _deviceItem(ctx, device, account, guid, showDeviceAddresses),
        ];
        if (view == 'device-screen') {
          final onlineSection = await _recordSection(online, networkNoOnlineDevicesText);
          final boundSection = await _recordSection(bound, networkNoBoundDevicesText);
          return CliCommandResult({
            'online': onlineSection,
            'bound': boundSection,
          }, meta: const {'source': 'network'}, human: [
            _humanDeviceSection(networkOnlineDevicesTitle, onlineSection),
            _humanDeviceSection(networkBoundDevicesTitle, boundSection),
            if (boundSection['status'] == 'ok')
              '使用 JSON 中的 key 执行 sjxufe network unbind-preview <key>（$networkDeviceUnbindEffect）。',
          ].join('\n'));
        }
        final isOnline = view == 'sessions';
        final items = isOnline ? await online() : await bound();
        return CliCommandResult({'items': items}, meta: const {'source': 'network'},
          human: _humanDeviceSection(
            isOnline ? networkOnlineDevicesTitle : networkBoundDevicesTitle,
            {
              'items': items,
              if (items.isEmpty)
                'emptyText': isOnline ? networkNoOnlineDevicesText : networkNoBoundDevicesText,
            },
          ),
        );
      }
      if (view == 'history') {
        final records = await ctx.kernel.networkLoginHistory(account, guid);
        final rows = [
          for (final record in records)
            (record, record.display(showAddresses: showDeviceAddresses)),
        ];
        return CliCommandResult({
          'emptyReason': rows.isEmpty ? 'no_records' : null,
          'emptyText': rows.isEmpty ? networkHistoryEmptyText : null,
          'allRecordsArgv': ['network', 'records'],
          'items': [for (final (record, row) in rows) {
            'loginAt': record.loginAt?.toIso8601String(),
            'logoutAt': record.logoutAt?.toIso8601String(),
            'online': record.online,
            'minutes': record.minutes,
            'flowMb': _finite(record.flowMb),
            'payStyle': record.payStyle,
            'costYuan': _finite(record.costMoney),
            'terminalType': record.terminalLabel,
            if (showDeviceAddresses) 'ip': record.ip,
            if (showDeviceAddresses) 'mac': networkFormatMac(record.mac),
            'display': {
              'title': row.title, 'subtitle': row.subtitle,
              'trailing': row.trailing, 'trailingNote': row.trailingNote,
            },
          }],
        }, meta: const {'source': 'network'}, human: [
          networkHistoryTitle,
          if (rows.isEmpty) networkHistoryEmptyText,
          for (final (_, row) in rows) ...[
            '${row.title} · ${row.trailing} · ${row.trailingNote}',
            if (row.subtitle.isNotEmpty) row.subtitle,
          ],
          '全部记录：sjxufe network records',
        ].join('\n'));
      }
      if (view == 'records') {
        final selectedRange = hasCustomRange ? 'custom' : rangePreset ?? 'recent-year';
        final range = from != null && to != null
            ? NetworkUsageQuery(from: from, to: to)
            : presets[selectedRange]!.$2;
        final records = await ctx.kernel.networkUsageRecords(
          account, guid, from: range.from, to: range.to,
        );
        final totals = NetworkUsageTotals.fromRecords(records);
        final display = totals.display;
        final rows = [for (final record in records)
          (record: record, display: record.display(showAddresses: showDeviceAddresses)),
        ];
        return CliCommandResult({
          'range': selectedRange,
          'rangeOptions': [
            for (final entry in presets.entries)
              {
                'key': entry.key,
                'label': entry.value.$1,
                'from': networkFormatDate(entry.value.$2.from),
                'to': networkFormatDate(entry.value.$2.to),
              },
          ],
          'from': range.from.toIso8601String().split('T').first,
          'to': range.to.toIso8601String().split('T').first,
          'emptyReason': records.isEmpty ? 'no_records' : null,
          'emptyText': records.isEmpty ? networkUsageEmptyText : null,
          'summary': {
            'count': totals.count,
            'minutes': totals.minutes,
            'flowMb': _finite(totals.flowMb),
            'costYuan': _finite(totals.costMoney),
          },
          'display': display == null ? null : {
            'countLabel': display.countLabel, 'countValue': display.countValue,
            'durationLabel': display.durationLabel, 'durationValue': display.durationValue,
            'flowLabel': display.flowLabel, 'flowValue': display.flowValue,
            'costLabel': display.costLabel, 'costValue': display.costValue,
            'costUnit': display.costUnit,
          },
          'items': [for (final (record: record, display: row) in rows) {
            'loginAt': record.loginAt?.toIso8601String(),
            'logoutAt': record.logoutAt?.toIso8601String(),
            'minutes': record.minutes,
            'flowMb': _finite(record.flowMb),
            'costYuan': _finite(record.costMoney),
            'internationalUploadMb': _finite(record.internetUpFlow),
            'internationalDownloadMb': _finite(record.internetDownFlow),
            'domesticUploadMb': _finite(record.chinanetUpFlow),
            'domesticDownloadMb': _finite(record.chinanetDownFlow),
            if (showDeviceAddresses) 'userIp': record.userIp,
            if (showDeviceAddresses) 'mac': networkFormatMac(record.mac),
            'display': {
              'title': row.title, 'subtitle': row.subtitle,
              'trailing': row.trailing, 'trailingNote': row.trailingNote,
            },
          }],
        }, meta: const {'source': 'network'}, human: display == null
            ? networkUsageEmptyText
            : [
                '${networkFormatDate(range.from)} ~ ${networkFormatDate(range.to)}',
                '${display.countLabel}：${display.countValue} · '
                    '${display.durationLabel}：${display.durationValue} · '
                    '${display.flowLabel}：${display.flowValue} · '
                    '${display.costLabel}：${display.costValue} ${display.costUnit}',
                for (final row in rows) ...[
                  '${row.display.title} · ${row.display.trailing} · ${row.display.trailingNote}',
                  row.display.subtitle,
                ],
              ].join('\n'));
      }
      if (view == 'plans') {
        final plans = await ctx.kernel.networkPlans(account, guid);
        return CliCommandResult({
          'items': [
            for (final plan in plans) {
              'id': plan.id,
              'name': plan.name,
              'description': plan.description,
              'selectable': plan.selectable,
            },
          ],
          'emptyText': plans.isEmpty ? networkPlansEmptyText : null,
          'guidanceText': plans.isNotEmpty ? networkPlansGuidanceText : null,
        }, meta: const {'source': 'network'}, human: plans.isEmpty
            ? networkPlansEmptyText
            : [
                for (final plan in plans)
                  '${plan.name}${plan.description.isEmpty ? '' : '：${plan.description}'}'
                  '${plan.id.isEmpty ? '' : '（资费 ${plan.id}）'}',
                networkPlansGuidanceText,
              ].join('\n'));
      }
      if (view == 'operations') {
        final logs = await ctx.kernel.networkOperatorLogs(account, guid);
        final rows = [
          for (final log in logs)
            (log: log, display: networkOperatorLogDisplay(log, showDetails: showSensitive)),
        ];
        return CliCommandResult({
          'emptyReason': logs.isEmpty ? 'no_records' : null,
          'emptyText': logs.isEmpty ? networkOperatorLogsEmptyText : null,
          'items': [
            for (final (:log, :display) in rows) {
              'operatedAt': log.operatedAt?.toIso8601String() ?? log.operatedAtText,
              'operatedAtText': log.operatedAtText,
              'description': log.description,
              if (showSensitive) 'terminal': log.terminal,
              if (showSensitive) 'memo': log.memo,
              'display': _logDisplayJson(display),
            },
          ],
        }, meta: const {'source': 'network'},
          human: logs.isEmpty ? networkOperatorLogsEmptyText : [
            for (final row in rows) ...[
              row.display.title,
              if (row.display.subtitle.isNotEmpty) row.display.subtitle,
            ],
          ].join('\n'));
      }
      if (const {'service-logs', 'stop-logs', 'reopen-logs', 'package-logs'}.contains(view)) {
        Future<List<Map<String, Object?>>> stops() async => [
          for (final log in await ctx.kernel.networkStopLogs(account, guid))
            {
              'operatedAt': log.operatedAt?.toIso8601String(),
              if (showSensitive) 'memo': log.memo,
              'display': _logDisplayJson(networkStopLogDisplay(log, showDetails: showSensitive)),
            },
        ];
        Future<List<Map<String, Object?>>> reopens() async => [
          for (final log in await ctx.kernel.networkReopenLogs(account, guid))
            {
              'operatedAt': log.operatedAt?.toIso8601String(),
              'reasonLabel': ?log.reopenReasonLabel,
              if (showSensitive) 'description': log.description,
              'display': _logDisplayJson(networkReopenLogDisplay(log, showDetails: showSensitive)),
            },
        ];
        Future<List<Map<String, Object?>>> packages() async => [
          for (final log in await ctx.kernel.networkPackageLogs(account, guid))
            {
              ..._packageLog(log),
              if (showSensitive) 'memo': log.memo,
              'display': _logDisplayJson(networkPackageLogDisplay(log, showDetails: showSensitive)),
            },
        ];
        final reads = {
          NetworkServiceLogSection.stop: stops,
          NetworkServiceLogSection.reopen: reopens,
          NetworkServiceLogSection.package: packages,
        };
        if (view == 'service-logs') {
          final sections = {
            for (final entry in reads.entries)
              entry.key: await _recordSection(entry.value, entry.key.emptyText),
          };
          return CliCommandResult({
            for (final entry in sections.entries) entry.key.name: entry.value,
          }, meta: const {'source': 'network'}, human: [
            for (final entry in sections.entries) ...[
              entry.key.title,
              if (entry.value['items'] case final List<Map<String, Object?>> items)
                ..._logLines(items, entry.key.emptyText)
              else
                _requestFailed().message,
            ],
          ].join('\n'));
        }
        final section = switch (view) {
          'stop-logs' => NetworkServiceLogSection.stop,
          'reopen-logs' => NetworkServiceLogSection.reopen,
          _ => NetworkServiceLogSection.package,
        };
        final items = await reads[section]!();
        return CliCommandResult({
          'items': items,
          if (items.isEmpty) 'emptyText': section.emptyText,
        }, meta: const {'source': 'network'}, human: [
          section.title,
          ..._logLines(items, section.emptyText),
        ].join('\n'));
      }
      if (view == 'package-options') {
        final options = await ctx.kernel.networkPackageOptions(account, guid);
        final hasAmbiguousChoices = options.any((plan) => !plan.canReserve);
        return CliCommandResult({
          'effectiveTiming': NetworkPackageOptions.effectiveTiming,
          'effectText': NetworkPackageOptions.effectText,
          if (hasAmbiguousChoices)
            'warningText': NetworkPackageOptions.ambiguousChoiceText,
          'items': [
            for (final plan in options) {
              'name': plan.name,
              'description': plan.description,
              'planRef': plan.planRef,
              'canReserve': plan.canReserve,
              if (!plan.canReserve) 'disabledReason': 'ambiguous_plan',
            },
          ],
        }, meta: const {'source': 'network'}, human: [
          if (options.isEmpty) '暂无可选套餐。' else ...[
            '${NetworkPackageOptions.effectText}。',
            for (final plan in options)
              '${plan.name}${plan.description.isEmpty ? '' : '：${plan.description}'}'
                  '${plan.canReserve ? '' : '（不可预约）'}',
            if (hasAmbiguousChoices) NetworkPackageOptions.ambiguousChoiceText,
          ],
        ].join('\n'));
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
          'userName': result.userName,
          'usedMinutes': result.useTime,
          'remainingFlowMb': _finite(result.leftFlow),
          'remainingMinutes': result.leftTime,
          'balanceYuan': _finite(result.leftMoney),
          'planName': result.planName,
          'planArea': result.planArea,
          'planGroupName': result.planGroupName,
          'planGroupDescription': result.planGroupDesc,
          'billingMode': result.payStyle,
          'billingModeLabel': result.payStyleLabel,
          'billingCycleText': result.startAt == null && result.expireAt == null
              ? null
              : netFeeCycleText(startAt: result.startAt, expireAt: result.expireAt),
          'active': result.active,
          'statusLabel': result.statusLabel,
          'onlineIpCount': result.ipCount,
          'maxOnlineIpCount': result.ipMaxCount,
          'multiLogin': result.multiLogin,
        },
      }, meta: {
        'source': 'network',
        if (usageSnapshot != null)
          'fetchedAt': usageSnapshot.savedAt.toIso8601String(),
      }, human: view == 'usage'
          ? _usageText(
              result.useFlow,
              planName: result.planName,
              useTime: result.useTime,
              feedback: change?.text,
              fetchedAt: usageSnapshot?.savedAt,
              cycle: result.serviceBillingCycle,
            )
          : _overviewText(result));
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

  CliCommandResult _previewAccountStatus(
    NetworkStatusOptions option, NetworkStatusTiming timing, DateTime? date,
  ) {
    final label = option.labelFor(timing);
    final timingEffect = option.effectFor(timing);
    final dateText = date == null ? null : networkFormatDate(date);
    return CliCommandResult({
      'action': option.name,
      'mode': timing.name,
      'status': 'preview',
      'title': option.title,
      'label': label,
      'effect': option.effect,
      'timingEffect': timingEffect,
      'date': dateText,
      'confirmation': '--force',
    }, meta: const {'source': 'local', 'account': null}, human: [
      '${option.title}：${option.effect}',
      '$label：$timingEffect。',
      if (dateText != null) '预约日期：$dateText',
      '未提交，也未核验账号是否符合办理条件。',
    ].join('\n'));
  }

  CliCommandResult _statusOptions() => CliCommandResult({
    'actions': [
      for (final option in NetworkStatusOptions.values)
        {
          'action': option.name,
          'title': option.title,
          'effect': option.effect,
          'modes': [
            for (final timing in NetworkStatusTiming.values)
              {
                'mode': timing.name,
                'label': option.labelFor(timing),
                'effect': option.effectFor(timing),
                'requiresDate': option.requiresDate(timing),
              },
          ],
        },
    ],
  }, meta: const {'source': 'local', 'account': null}, human: [
    for (final option in NetworkStatusOptions.values) ...[
      '${option.title}：${option.effect}',
      for (final timing in NetworkStatusTiming.values)
        '  ${option.labelFor(timing)}：${option.effectFor(timing)}。',
    ],
    '预约复通日期范围：sjxufe network reopen-options。',
  ].join('\n'));

  String _overviewText(NetworkAccount account) => [
    '网络服务 · ${account.statusLabel}',
    if (account.leftMoney.isFinite)
      '账户余额：${account.leftMoney.toStringAsFixed(2)} 元',
    if (account.planName.isNotEmpty) '套餐：${account.planName}',
    '计费方式：${[account.payStyleLabel, if (account.planGroupDesc.isNotEmpty) account.planGroupDesc].join(' · ')}',
    if (account.serviceBillingCycle case final cycle?) '$kNetFeeCycleLabel：$cycle',
    '本周期时长：${networkFormatMinutes(account.useTime)}',
    if (account.useFlow.isFinite && account.useFlow >= 0)
      '本周期流量：${networkFormatFlow(account.useFlow)}',
    if (account.planArea.isNotEmpty) '适用范围：${account.planArea}',
    '上网账号：${account.userName}',
  ].join('\n');

  String _usageText(double mb, {
    String planName = '',
    int useTime = 0,
    String? feedback,
    DateTime? fetchedAt,
    String? cycle,
  }) => [
    '${networkFormatFlow(mb)} · ${networkUsageMessage(
      planName: planName, useTime: useTime, feedback: feedback, fetchedAt: fetchedAt,
    )}',
    if (cycle != null && cycle.isNotEmpty) '$kNetFeeCycleLabel：$cycle',
  ].join('\n');

  CliCommandResult _cachedUsageResult(
    ({NetworkUsageSnapshot value, DateTime savedAt}) snapshot, {
    CliException? refreshError,
  }) {
    DateTime? date(int? value) => value == null ? null :
        DateTime.fromMillisecondsSinceEpoch(value);
    final usage = snapshot.value;
    final start = date(usage.start);
    final end = date(usage.end);
    return CliCommandResult({
      'usedFlowMb': usage.mb,
      'cycleStartsAt': start?.toIso8601String(),
      'cycleEndsAt': end?.toIso8601String(),
    }, meta: {
      'source': 'cache',
      'fetchedAt': snapshot.savedAt.toIso8601String(),
      if (refreshError != null) 'refreshError': {
        'code': refreshError.code.wire,
        'message': refreshError.message,
      },
    }, human: _usageText(
      usage.mb,
      feedback: refreshError == null ? '本地缓存' : '流量更新失败，当前显示缓存',
      fetchedAt: snapshot.savedAt,
      cycle: netFeeCycleText(startAt: start, expireAt: end),
    ));
  }

  Map<String, Object?> _sessionItem(
    CliRunContext ctx, NetworkOnlineSession session, String account, String guid,
    bool showAddresses,
  ) => {
    'key': ctx.kernel.networkSessionKey(account, guid, session),
    'loginAt': session.loginAt?.toIso8601String(),
    'loginAtText': session.loginAtText,
    'usedSeconds': session.useSeconds,
    'uploadBytes': session.upFlow,
    'downloadBytes': session.downFlow,
    'terminalType': session.terminalLabel,
    'display': _deviceDisplayJson(session.display(showAddresses: showAddresses)),
    if (showAddresses) 'ip': session.ip,
    if (showAddresses) 'mac': networkFormatMac(session.mac),
  };

  Map<String, Object?> _deviceItem(
    CliRunContext ctx, NetworkDevice device, String account, String guid,
    bool showAddresses,
  ) => {
    'key': ctx.kernel.networkDeviceKey(account, guid, device),
    'online': device.online,
    'terminalType': device.terminalLabel,
    'lastLoginAt': device.lastLoginText,
    'display': _deviceDisplayJson(device.display(showAddresses: showAddresses)),
    if (showAddresses) 'lastLoginIp': device.lastLoginIp,
    if (showAddresses) 'mac': networkFormatMac(device.mac),
  };

  Map<String, Object?> _deviceDisplayJson(NetworkDeviceRow row) => {
    'title': row.title, 'badge': row.badge, 'lines': row.lines,
  };

  String _humanDeviceSection(
    String title, Map<String, Object?> section,
  ) => [
    title,
    if (section['emptyText'] case final String emptyText) emptyText,
    if (section['error'] case {'message': final String message}) message,
    if (section['items'] case final List<Map<String, Object?>> items)
      for (final item in items)
        if (item['display'] case {'title': final String name,
            'badge': final String badge, 'lines': final List<String> lines}) ...[
          '  $name · $badge',
          for (final line in lines) '    $line',
        ],
  ].join('\n');

  Future<Map<String, Object?>> _recordSection(
    Future<List<Map<String, Object?>>> Function() read,
    String emptyText,
  ) => _readSection(() async {
    final items = await read();
    return {
      'status': items.isEmpty ? 'empty' : 'ok',
      'items': items,
      if (items.isEmpty) 'emptyText': emptyText,
    };
  });

  CliCommandResult _serviceScreenResult(Map<String, Object?> account, {required String source}) =>
      CliCommandResult({
        'account': account,
        'actions': [
          for (final entry in NetworkAccountServiceEntry.values)
            {
              'id': entry.id,
              'title': entry.title,
              'description': entry.description,
              'enabled': entry.enabled,
            },
        ],
      }, meta: {'source': source}, human: _humanServices(account));

  String _humanServices(Map<String, Object?> account) => [
        if (account['error'] case {'message': final String message}) message,
        if (account['data'] case final Map<String, Object?> data) ...[
          '账号状态：${data['statusLabel']}',
          if (data['balanceYuan'] case final num balance)
            '余额 ${balance.toStringAsFixed(2)} 元',
          '当前套餐：${data['planName']}',
          '计费方式：${data['billingModeLabel']}',
          if (data['billingCycleText'] case final String cycle) '$kNetFeeCycleLabel：$cycle',
        ],
        for (final entry in NetworkAccountServiceEntry.values)
          '${entry.title}${entry.enabled ? '' : '（不可用）'} · ${entry.description}',
        '查看报停与复通方式：sjxufe network status-options',
        '查看可选套餐：sjxufe network package-options',
      ].join('\n');

  Map<String, Object?> _sectionError(CliException error) => {
    'status': 'error',
    'error': {'code': error.code.wire, 'message': error.message},
  };

  Future<Map<String, Object?>> _readSection(
    Future<Map<String, Object?>> Function() read,
  ) async {
    try {
      return await read();
    } on NetworkServiceException catch (error) {
      // An identity mismatch invalidates the entire command, not one section.
      if (error.accountMismatch) rethrow;
    } on DioException {
      // Report remote failure without discarding the rest of the view.
    } on FormatException {
      // Malformed remote data is not a successful empty list.
    } on UnsupportedError {
      // Parsing non-finite remote numbers can fail in integer fields.
    }
    return _sectionError(_requestFailed());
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
    const inputHelp = '请从管道或重定向提供一行 UTF-8 JSON，仅包含 phone、email、address、company 四个字符串；留空须明确写成 ""，不能省略字段或用空白代替。';
    if (readLine == null) throw CliUsageException(inputHelp);
    Object? input;
    try {
      final line = await readLine();
      if (line != null) input = jsonDecode(line);
    } catch (_) {
      throw CliUsageException(inputHelp);
    }
    final fields = {for (final field in NetworkContactField.values) field.name};
    if (input is! Map<String, dynamic> ||
        input.length != fields.length ||
        input.keys.any((key) => !fields.contains(key)) ||
        input.values.any((value) =>
            value is! String || (value.isNotEmpty && value.trim().isEmpty))) {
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

  Future<CliCommandResult> _previewDeviceTarget(
    CliRunContext ctx, String account, String guid, NetworkDeviceAction action,
    String key,
  ) async {
    try {
      final target = await ctx.kernel.previewNetworkDeviceTarget(account, guid, action, key);
      return CliCommandResult({
        'action': action.name,
        'status': 'preview',
        'title': action.title,
        'confirmText': action.confirmText,
        'effect': action.effect,
        'target': {
          'key': key,
          'terminalType': target.terminalType,
          'loginAtText': target.loginAtText,
        },
      }, meta: const {'source': 'network'},
        human: '${action.title}预览：${target.terminalType}（${target.loginAtText}）\n'
            '${action.effect}\n未提交操作。');
    } on NetworkDeviceWriteException catch (error) {
      if (error.failure != NetworkDeviceWriteFailure.targetUnavailable) rethrow;
      throw _deviceTargetUnavailable(action, error);
    }
  }

  String _deviceList(NetworkDeviceAction action) =>
      action == NetworkDeviceAction.disconnect ? 'sessions' : 'devices';

  CliException _deviceTargetUnavailable(NetworkDeviceAction action, NetworkDeviceWriteException error) =>
      CliException(CliErrorCode.unavailable, error.message,
        hint: '使用 sjxufe network ${_deviceList(action)} 重新选择目标。');

  Future<CliCommandResult> _removeDeviceTarget(
    CliRunContext ctx, String account, String guid, NetworkDeviceAction action,
    String key,
  ) async {
    final view = _deviceList(action);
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
        NetworkDeviceWriteFailure.targetUnavailable => _deviceTargetUnavailable(action, error),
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

Map<String, String> _logDisplayJson(NetworkServiceLogDisplay display) => {
  'title': display.title,
  'subtitle': display.subtitle,
};

Iterable<String> _logLines(
  List<Map<String, Object?>> items, String emptyText,
) sync* {
  if (items.isEmpty) yield emptyText;
  for (final item in items) {
    final display = item['display'] as Map<String, String>;
    yield [display['title']!, display['subtitle']!]
        .where((text) => text.isNotEmpty).join(' · ');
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
