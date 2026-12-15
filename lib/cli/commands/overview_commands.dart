/// Aggregate the GUI dashboard's independent cards for CLI clients.
library;

import 'package:smarter_jxufe/cli/cli_chaoxing_request.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/calendar_commands.dart';
import 'package:smarter_jxufe/cli/commands/electricity_commands.dart';
import 'package:smarter_jxufe/cli/commands/grades_commands.dart';
import 'package:smarter_jxufe/cli/commands/net_fee_commands.dart';
import 'package:smarter_jxufe/cli/commands/network_commands.dart';
import 'package:smarter_jxufe/cli/commands/schedule_commands.dart';
import 'package:dio/dio.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/home/domain/dashboard_cards.dart';
import 'package:smarter_jxufe/features/home/domain/dashboard_homework_status.dart';

/// Stable JSON projection of the GUI dashboard's volunteer-hours card.
Map<String, Object?> overviewVolunteerHoursData(VolunteerHoursStats stats) => {
  'totalHours': stats.total,
  'currentYearHours': stats.yearKnown ? stats.currentYear : null,
  'previousYearHours': stats.yearKnown ? stats.previousYear : null,
  'year': stats.yearLabel,
  'previousYear': stats.previousYearLabel,
  'yearKnown': stats.yearKnown,
};

class OverviewCommand extends CliCommand {
  @override
  String get name => 'overview';

  @override
  String get summary => '一次读取首页数据一览卡片';

  @override
  String get usage => 'sjxufe overview [--date YYYY-MM-DD] [--cached | --refresh]';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  void validateOptions(CliOptions options) {
    options.calendarDateOpt('date');
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    if (ctx.options.rest.isNotEmpty ||
        ctx.options.flags.keys.any(
          (key) => !{'account', 'data-dir', 'assets-dir', 'timeout', 'cached',
                'no-refresh', 'refresh', 'date', 'json', 'human', 'verbose'}
              .contains(key),
        )) {
      throw CliUsageException(usage);
    }
    final date = ctx.options.opt('date');
    final dashboardDate = ctx.options.calendarDateOpt('date');
    final refresh = ctx.options.boolOf('refresh');
    if ((ctx.options.has('refresh') && !refresh) || (refresh && ctx.offline)) {
      throw CliUsageException(usage);
    }

    // Resolve once before invoking child use cases so all cards use one account.
    var guest = false;
    try {
      final account = await ctx.ensureAccount();
      guest = await ctx.kernel.savedAccount(account) == null;
    } on CliException catch (error) {
      if (error.code != CliErrorCode.notLoggedIn) rethrow;
      guest = true;
    }
    final cards = <String, Object?>{};
    final humanCards = <String>[];
    final offline = ctx.offline || guest;

    await _collect(cards, humanCards, 'today', TodayCommand.dashboard(guest: guest), ctx,
        childFlags: _dateFlag(date),
        guest: guest,
        unavailableCodes: const {CliErrorCode.cacheMiss, CliErrorCode.notLoggedIn});
    await _collect(cards, humanCards, 'calendar',
        CalendarCommand(includeSchoolYear: false, dashboardDate: dashboardDate), ctx,
        guest: guest,
        includeAccount: false,
        childFlags: {if (offline) 'no-fetch': 'true'});

    if (guest) {
      const message = '登录后可查看此卡片。';
      for (final key in ['electricity', 'net-fee', 'networkUsage', 'grades',
        'homework', 'volunteer', 'weighted']) {
        cards[key] = {
          'status': 'unavailable',
          'error': {'code': CliErrorCode.notLoggedIn.wire, 'message': message},
        };
        humanCards.add('${_label(key)}：$message');
      }
    } else {
      await _collectPersonalCards(cards, humanCards, ctx, refresh: refresh);
    }

    final dashboard = <Map<String, Object?>>[];
    final shortcuts = <String>[];
    // Window navigation uses the GUI's current account, never the CLI override.
    final sameAccount = !guest &&
        (await ctx.kernel.currentAccountRecord())?.cardNumber == await ctx.ensureAccount();
    final desktopShortcuts = <String>[];
    for (final card in DashboardCard.values) {
      final (keys, command, onlineOnly) = switch (card) {
        DashboardCard.electricity => (['electricity'], ['electricity', 'screen'], true),
        DashboardCard.network => (['net-fee', 'networkUsage'], ['net-fee'], false),
        DashboardCard.weighted => (['weighted', 'grades'], ['grades'], false),
        DashboardCard.volunteer => (['volunteer'], ['volunteer'], true),
        DashboardCard.homework => (['homework'], ['chaoxing', 'today'], false),
        DashboardCard.today => (['today', 'calendar'], ['schedule'], false),
      };
      final blocked = guest ? 'not_logged_in' : offline && onlineOnly ? 'online_required' : null;
      final argv = [...command, if (offline && !onlineOnly) '--cached'];
      final pageId = card.destination.desktopPageId;
      final desktopArgv = sameAccount && pageId != null
          ? ['settings', 'window', 'history', 'open-service', card.destination.name]
          : null;
      dashboard.add({
        'id': card.name,
        'label': card.label,
        'cardKeys': keys,
        'destination': card.destination.title,
        'requiresSameAccount': true,
        if (desktopArgv != null)
          'desktopOpen': {
            'serviceId': card.destination.name,
            'pageId': pageId,
            'argv': desktopArgv,
            'requiresRunningWindowsGui': true,
          },
        if (blocked == null) 'argv': argv else 'unavailableReason': blocked,
      });
      if (desktopArgv != null) {
        desktopShortcuts.add('  ${card.label} → sjxufe ${desktopArgv.join(' ')}');
      }
      if (!guest) {
        shortcuts.add('${card.label} → ${blocked == null ? argv.join(' ') : '需联网'}');
      }
    }
    final successful = cards.values
        .where((card) => (card as Map<String, Object?>)['status'] == 'ok')
        .length;
    return CliCommandResult(
      {
        'status': successful == cards.length ? 'complete' : 'partial',
        'asOf': ctx.now.toIso8601String(),
        'cards': cards,
        'dashboard': dashboard,
      },
      meta: {'source': guest ? 'bundled' : offline ? 'cache-and-bundled' : 'mixed'},
      human: [
        '首页数据一览：$successful/${cards.length} 项可用',
        ...humanCards,
        if (!guest) '详情（沿用同一账号和数据目录）：${shortcuts.join('；')}',
        if (desktopShortcuts.isNotEmpty)
          '桌面跳转（另行执行，需同一数据目录下运行的 Windows GUI，请先核对当前账号）：',
        ...desktopShortcuts,
      ].join('\n'),
    );
  }

  Future<void> _collectPersonalCards(
    Map<String, Object?> cards,
    List<String> humanCards,
    CliRunContext ctx, {
    required bool refresh,
  }) async {
    await _collect(cards, humanCards, 'electricity',
        ElectricityCommand(allowCacheFallback: true), ctx);

    await _collect(
      cards, humanCards, 'net-fee', NetFeeCommand(balanceCardOnly: true), ctx,
      unavailableCodes: const {CliErrorCode.cacheMiss, CliErrorCode.unavailable},
    );
    await _collect(
      cards,
      humanCards,
      'networkUsage',
      NetworkCommand(allowUsageCacheFallback: true),
      ctx,
      childPositionals: const ['usage'],
    );
    await _collect(cards, humanCards, 'grades', GradesCommand(), ctx);
    await _collectChaoxingHomework(cards, humanCards, ctx, refresh: refresh);

    await _collectVolunteer(cards, humanCards, ctx);

    await _collect(cards, humanCards, 'weighted',
        WeightedCommand(includeCohortSizes: false), ctx,
        unavailableCodes: const {CliErrorCode.cacheMiss});

  }

  /// Read the shared snapshot, or refresh explicitly without bypassing cooldown.
  Future<void> _collectChaoxingHomework(
    Map<String, Object?> cards,
    List<String> humanCards,
    CliRunContext parent, {
    required bool refresh,
  }) async {
    try {
      final account = await parent.ensureAccount();
      var snapshot = await (await parent.kernel.chaoxingStore(account)).load();
      CliException? refreshError;
      if (refresh) {
        try {
          snapshot = await requestChaoxingData(() async {
            final repository = await parent.kernel.chaoxingRepository(account: account);
            parent.ensureActive();
            return repository.refresh(
              previous: snapshot,
              onProgress: (progress) {
                parent.ensureActive();
                parent.log('学习通刷新 ${progress.phase.name} ${progress.done}/${progress.total}');
              },
            );
          }, subject: '作业');
        } on CliException catch (error) {
          refreshError = error;
        } catch (error) {
          parent.log('overview/homework 刷新失败（${error.runtimeType}）');
          refreshError = CliException(CliErrorCode.internal, '作业卡片刷新失败。');
        }
      }
      final works = snapshot?.openWorks;
      final warning = DashboardHomeworkStatus.fromSnapshot(snapshot);
      if (snapshot == null || works == null ||
          (snapshot.fetchedAt == null && works.isEmpty)) {
        if (refreshError != null) throw refreshError;
        final message = (warning ?? DashboardHomeworkStatus.notUpdated).text;
        cards['homework'] = {
          'status': 'unavailable',
          'error': {
            'code': CliErrorCode.cacheMiss.wire,
            'message': '$message。',
          },
        };
        humanCards.add('作业：$message');
        return;
      }
      final emptyMessage = refreshError == null
          ? DashboardHomeworkStatus.emptyMessage(warning)
          : '刷新失败，缓存中未见待交作业，进入学习通核对';
      final deadlinePrefs = await parent.kernel.homeworkDeadlinePrefs();
      final homework = [
        for (final work in works)
          (
            work: work,
            remainingText: deadlinePrefs.remainingText(work.dueAt, parent.now),
          ),
      ];
      cards['homework'] = {
        'status': 'ok',
        'meta': {
          'source': refresh && refreshError == null ? 'live' : 'cache',
          if (refreshError != null)
            'refreshError': {
              'code': refreshError.code.wire,
              'message': refreshError.message,
            },
        },
        'data': {
          'todoCount': works.length,
          if (works.isEmpty) ...{
            'confirmedEmpty': warning == null && refreshError == null,
            'emptyMessage': emptyMessage,
          },
          'fetchedAt': snapshot.fetchedAt?.toIso8601String(),
          'warning': warning?.text,
          'warningCode': warning?.name,
          'throttled': snapshot.throttled,
          'failedCourseCount': snapshot.failedCourseKeys.length,
          'pendingCourseCount': snapshot.pendingCourseKeys.length,
          'works': [
            for (final (:work, :remainingText) in homework)
              {
                'key': work.key,
                'title': work.title,
                'courseName': work.courseName,
                'dueAt': work.dueAt?.toIso8601String(),
                'overdue': work.isOverdueAt(parent.now),
                'remainingText': remainingText,
              },
          ],
        },
      };
      humanCards.add(
        works.isEmpty
            ? '作业：$emptyMessage'
            : '作业：${works.length} 项待交${warning == null ? '' : '（${warning.text}）'}'
              '${refreshError == null ? '' : '（刷新失败，显示缓存）'}',
      );
      for (final (:work, :remainingText) in homework) {
        humanCards.add('  ${work.title} · ${work.courseName} · $remainingText · '
            '截止 ${chaoxingMomentText(work.dueAt)}');
      }
    } on CliException catch (error) {
      cards['homework'] = {
        'status': 'error',
        'error': {'code': error.code.wire, 'message': error.message},
      };
      humanCards.add('作业：${error.message}');
    } catch (error) {
      parent.log('overview/homework 读取失败（${error.runtimeType}）');
      cards['homework'] = {
        'status': 'error',
        'error': {
          'code': CliErrorCode.internal.wire,
          'message': '作业卡片读取失败。',
        },
      };
      humanCards.add('作业：读取失败');
    }
  }

  Future<void> _collectVolunteer(
    Map<String, Object?> cards,
    List<String> humanCards,
    CliRunContext parent,
  ) async {
    try {
      final accountId = await parent.ensureAccount();
      final account = await parent.kernel.savedAccount(accountId);
      if (account == null) {
        throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
      }
      final VolunteerHoursStats stats;
      Map<String, Object?>? meta;
      if (parent.offline) {
        final snapshot = await parent.kernel.cachedDashboardVolunteerHours(
          account: account.cardNumber,
          now: parent.now,
        );
        if (snapshot == null) {
          const message = '没有可用的本学年志愿时长缓存。';
          cards['volunteer'] = {
            'status': 'unavailable',
            'error': {'code': CliErrorCode.cacheMiss.wire, 'message': message},
          };
          humanCards.add('志愿时长：$message');
          return;
        }
        stats = snapshot.value;
        meta = {
          'source': 'cache',
          'fetchedAt': snapshot.savedAt.toIso8601String(),
        };
      } else {
        stats = await parent.kernel.dashboardVolunteerHours(
          account: account.cardNumber,
          now: parent.now,
        );
      }
      cards['volunteer'] = {
        'status': 'ok',
        'data': overviewVolunteerHoursData(stats),
        if (meta != null) 'meta': meta,
      };
      humanCards.add(
        '志愿时长：累计 ${stats.total} 小时，本学年 '
        '${stats.yearKnown ? '${stats.currentYear} 小时' : '—'}'
        '${stats.yearKnown && stats.previousYear > 0 ? '，上一学年 ${stats.previousYear} 小时' : ''}',
      );
    } on CliException catch (error) {
      _recordVolunteerError(cards, humanCards, error);
    } on SspAuthenticationException {
      _recordVolunteerError(
        cards,
        humanCards,
        CliException(CliErrorCode.auth, '综合管理平台认证失败，请在 App 或 CLI 完成登录。'),
      );
    } on SspSessionExpiredException {
      _recordVolunteerError(
        cards,
        humanCards,
        CliException(CliErrorCode.auth, '综合管理平台会话已失效。'),
      );
    } on SspApiException {
      _recordVolunteerError(
        cards,
        humanCards,
        CliException(CliErrorCode.network, '综合管理平台未能返回可用数据。'),
      );
    } on DioException {
      _recordVolunteerError(
        cards,
        humanCards,
        CliException(CliErrorCode.network, '无法连接综合管理平台。'),
      );
    } catch (error) {
      parent.log('overview/volunteer 读取失败：$error');
      cards['volunteer'] = {
        'status': 'error',
        'error': {
          'code': CliErrorCode.internal.wire,
          'message': '该项读取失败。',
        },
      };
      humanCards.add('志愿时长：读取失败');
    }
  }

  void _recordVolunteerError(
    Map<String, Object?> cards,
    List<String> humanCards,
    CliException error,
  ) {
    cards['volunteer'] = {
      'status': 'error',
      'error': {'code': error.code.wire, 'message': error.message},
    };
    humanCards.add('志愿时长：${error.message}');
  }

  Map<String, String> _dateFlag(String? date) =>
      date == null ? const {} : {'date': date};

  Future<void> _collect(
    Map<String, Object?> cards,
    List<String> humanCards,
    String key,
    CliCommand command,
    CliRunContext parent, {
    List<String> childPositionals = const [],
    Map<String, String> childFlags = const {},
    Set<CliErrorCode> unavailableCodes = const {},
    bool guest = false,
    bool includeAccount = true,
  }) async {
    final flags = <String, String>{
      if (!guest && includeAccount) 'account': await parent.ensureAccount(),
      if (parent.offline || guest) 'cached': 'true',
      ...childFlags,
    };
    final child = CliRunContext(
      kernel: parent.kernel,
      options: CliOptions(
        flags: flags,
        positionals: [command.name, ...childPositionals],
      ),
      verbose: parent.verbose,
      diagnostics: parent.diagnostics,
      now: parent.now,
      commandRegistry: parent.commandRegistry,
    );
    try {
      final result = await command.run(child);
      final partialError = result is TodayCardPartialResult ? result.scheduleError : null;
      cards[key] = {
        'status': partialError == null ? 'ok'
            : unavailableCodes.contains(partialError.code) ? 'unavailable' : 'error',
        'data': result.data,
        if (partialError != null)
          'error': {'code': partialError.code.wire, 'message': partialError.message},
        if (result.meta.isNotEmpty) 'meta': result.meta,
      };
      humanCards.add(
        '${_label(key)}：${result.human ?? _fallbackSummary(key, result.data)}',
      );
    } on CliException catch (error) {
      cards[key] = {
        'status': unavailableCodes.contains(error.code) ? 'unavailable' : 'error',
        'error': {'code': error.code.wire, 'message': error.message},
      };
      humanCards.add('${_label(key)}：${error.message}');
    } catch (error) {
      parent.log('overview/$key 读取失败：$error');
      cards[key] = {
        'status': 'error',
        'error': {
          'code': CliErrorCode.internal.wire,
          'message': '该项读取失败。',
        },
      };
      humanCards.add('${_label(key)}：读取失败');
    }
  }

  String _label(String key) => switch (key) {
    'today' => '今日课程',
    'calendar' => '校历',
    'electricity' => '宿舍电费',
    'net-fee' => '网费余额',
    'networkUsage' => '校园网流量',
    'grades' => '成绩',
    'weighted' => '加权排名',
    'volunteer' => '志愿时长',
    'homework' => DashboardCard.homework.label,
    _ => key,
  };

  String _fallbackSummary(String key, Map<String, Object?> data) => switch (key) {
    'networkUsage' => '${data['usedFlowMb'] ?? '—'} MB 已用',
    'weighted' => '加权 ${data['grade']}，班/专/年排名 ${data['classRank']}/${data['majorRank']}/${data['gradeRank']}',
    _ => '可用',
  };
}
