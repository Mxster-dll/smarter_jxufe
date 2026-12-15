import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/data_center/data/data_center_repository.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_api_remote_datasource.dart' show DzjApiException;
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_extra_models.dart';
import 'package:smarter_jxufe/features/data_center/domain/borrow_statistics.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_peer.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_page_body.dart';

/// Personal data-center views and account-scoped session renewal.
class DataCenterCommand extends CliCommand {
  static const platformArgv = ['data-center', 'screen'];

  @override
  String get name => 'data-center';
  @override
  String get summary => '读取个人数据中心，或重新建立数据中心会话';
  @override
  String get usage =>
      'sjxufe data-center <screen|overview [--show-sensitive]|peers|peer-count|'
      'peer-list RELATION [--query TEXT]|relations|related-counts|extra|pages|page|basic-info|my-fields|relogin> [参数]';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'relogin'
          ? CliCachedMode.writes
          : CliCachedMode.unavailable;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.isEmpty) throw CliUsageException('缺少数据中心子命令。', hint: usage);
    if (args.first == 'relogin') return _relogin(ctx);
    if (args.first == 'screen') {
      _arity(args, 1);
      const allowed = {'account', 'data-dir', 'json', 'human', 'verbose', 'timeout'};
      if (ctx.options.flags.keys.any((flag) => !allowed.contains(flag))) {
        throw CliUsageException('screen 不支持此选项。', hint: usage);
      }
    }
    final account = await ctx.ensureAccount();
    final repository = await ctx.kernel.dataCenterRepository(account: account);
    if (args.first == 'screen') {
      return _screen((section) => _read(ctx, account, repository, [section], screen: true));
    }
    return _read(ctx, account, repository, args);
  }

  Future<CliCommandResult> _read(
    CliRunContext ctx,
    String account,
    DataCenterRepository repository,
    List<String> args, {
    bool screen = false,
  }) async {
    switch (args.first) {
      case 'overview':
        _arity(args, 1);
        final v = await repository.fetchOverview(account);
        final showSensitive = ctx.options.boolOf('show-sensitive');
        return CliCommandResult(
          {
            'username': v.username,
            'userid': v.userid,
            'college': v.college,
            'advisorName': v.advisorName,
            'advisorPhone': DataCenterCommand.dataCenterAdvisorPhoneForCli(
              v.advisorPhone,
              showSensitive: showSensitive,
            ),
            'advisorPhoneRedacted': !showSensitive && v.advisorPhone.isNotEmpty,
            'weightedScore': v.weightedScore,
            'gpa': v.gpa,
            'semesterCredit': v.semesterCredit,
            'earnedCredit': v.earnedCredit,
            'spendYear': v.spendYear,
            'spendMonth': v.spendMonth,
            'spendWeek': v.spendWeek,
            'gateToday': v.gateToday,
            'cardBalance': v.cardBalance,
            'todayLoginCount': v.todayLoginCount,
            'networkBalance': v.networkBalance,
            'textbookFee': v.textbookFee,
            'textbookCount': v.textbookCount,
            'borrowCounts': v.borrowCounts,
            'borrowStatistics': v.borrowCountsAvailable
                ? {
                    'status': 'ok',
                    'rows': [
                      for (final row in projectBorrowStatistics(v.borrowCounts))
                        {
                          'label': row.label,
                          'count': row.count,
                          'displayCount': row.displayCount,
                        },
                    ],
                  }
                : {
                    'status': 'error',
                    'error': {'code': CliErrorCode.network.wire},
                  },
            'consumeRecords': v.consumeRecords
                .map(
                  (record) => DataCenterCommand.consumeRecordForCli(
                    shopName: record.shopName,
                    time: record.time,
                    amount: record.amount,
                  ),
                )
                .toList(),
            'awards': v.awards,
            'weekTitle': v.weekTitle,
            'weekDays': v.weekDays
                .map(
                  (d) => {
                    'date': d.date,
                    'weekday': d.weekday,
                    'title': d.title,
                  },
                )
                .toList(),
            'todayClassCount': v.todayClassCount,
            'loginTrend': v.loginTrend
                .map((d) => {'weekday': d.weekday, 'count': d.count})
                .toList(),
          },
          meta: {'source': 'network'},
        );
      case 'peers':
      case 'peer-count':
        _arity(args, 2);
        final dim = DzjPeerDimension.fromKey(args[1]);
        if (dim == null) throw CliUsageException('未知关系维度：${args[1]}');
        if (args.first == 'peer-count') {
          return CliCommandResult(
            {
              'dimension': dim.key,
              'label': dim.label,
              'count': await repository.fetchPeerCount(account, dim),
            },
            meta: {'source': 'network'},
          );
        }
        final peers = await ctx.kernel.dataCenterPeers(account, dim);
        return CliCommandResult(
          {
            'dimension': dim.key,
            'label': dim.label,
            'items': peers.map(_peerJson).toList(),
          },
          meta: {'source': 'network'},
        );
      case 'peer-list':
        _arity(args, 2);
        final relation = DzjPeerRelation.fromKey(args[1]);
        if (relation == null) {
          throw CliUsageException(
            '未知关系目：${args[1]}',
            hint: DzjPeerRelation.values.map((r) => r.key).join(', '),
          );
        }
        final query = ctx.options.opt('query');
        if (ctx.options.has('query') && query == null) {
          throw CliUsageException('--query 需要提供筛选文本。', hint: usage);
        }
        final roster = await repository.fetchPeerRoster(account, relation);
        final matched = filterDzjPeerRows(roster.rows, query ?? '');
        return CliCommandResult(
          {
            'relation': relation.key,
            'label': relation.label,
            'listedCount': roster.count,
            'matchedCount': matched.length,
            'truncated': roster.truncated,
            'sources': [
              for (final page in roster.pages)
                {
                  'dimension': page.dimension.key,
                  'source': page.dimension.source.name,
                  'listedCount': page.peers.length,
                  'total': page.total,
                  'truncated': page.truncated,
                },
            ],
            'items': [
              for (final row in matched)
                {
                  ..._peerJson(row.peer),
                  'sources': row.sources.map((source) => source.name).toList(),
                },
            ],
          },
          meta: {'source': 'network'},
        );
      case 'relations':
        _arity(args, 1);
        final card = await repository.fetchRelationCard(account);
        return CliCommandResult({
          'gradeCount': card.gradeCount,
          'unavailableSources': card.unavailableSources,
          'items': [
            for (final entry in card.entries)
              _relationJson(entry, card.rosters[entry.relation], card.gradeCount),
          ],
        }, meta: const {'source': 'network'});
      case 'related-counts':
        _arity(args, 1);
        final counts = await repository.fetchRelationCounts(account);
        return CliCommandResult(
          {
            'schoolRelations': counts.schoolRelations,
            'relatedPeople': counts.relatedPeople,
            'unavailableSources': [
              if (counts.schoolRelations == null) 'schoolRelations',
              if (counts.relatedPeople == null) 'relatedPeople',
            ],
          },
          meta: {'source': 'network'},
        );
      case 'extra':
        _arity(args, 1);
        final extra = await repository.fetchExtra(account);
        return CliCommandResult(
          {
            'blocks': extra.blocks.map(
              (key, block) => MapEntry(key, {
                'title': block.module.title,
                'total': block.total,
                'items': block.items
                    .map(
                      (i) => {
                        'label': i.label,
                        'value': i.value,
                        'detail': i.detail,
                      },
                    )
                    .toList(),
              }),
            ),
            if (screen) 'unavailableModules': [
              for (final module in DzjExtraModule.values)
                if (extra.block(module) == null) module.key,
            ],
          },
          meta: {'source': 'network'},
        );
      case 'pages':
        _arity(args, 1);
        final tree = await repository.fetchPageTree(account);
        return CliCommandResult(
          {
            'pages': [
              for (final page in tree.subPages) {
                'pageKey': page.pageKey,
                'title': page.title,
                if (screen) 'argv': [name, 'page', page.pageKey],
              },
            ],
          },
          meta: {'source': 'network'},
        );
      case 'page':
        _arity(args, 2);
        final tree = await repository.fetchPageTree(account);
        final matches = tree.subPages.where((p) => p.pageKey == args[1]);
        if (matches.isEmpty) {
          throw CliUsageException(
            '页面不存在或不是可读子页面：${args[1]}',
            hint: '先运行 sjxufe data-center pages',
          );
        }
        final page = await repository.fetchSubPage(account, matches.first);
        return CliCommandResult(
          subPageJson(page),
          meta: {'source': 'network'},
          human: subPageHuman(page),
        );
      case 'basic-info':
        _arity(args, 1);
        final fields = await repository.fetchBasicInfo(account);
        return CliCommandResult(
          {
            'fields': Map<String, String>.fromEntries(
              fields.entries.where((e) => !isSensitiveFieldLabel(e.key)),
            ),
          },
          meta: {'source': 'network'},
        );
      case 'my-fields':
        _arity(args, 1);
        final fields = await repository.fetchMyFields(account);
        return CliCommandResult(
          {
            'fields': Map<String, String>.fromEntries(
              fields.entries.where((e) => !isSensitiveFieldLabel(e.key)),
            ),
          },
          meta: {'source': 'network'},
        );
      default:
        throw CliUsageException('未知数据中心子命令：${args.first}', hint: usage);
    }
  }

  Future<CliCommandResult> _screen(
    Future<CliCommandResult> Function(String section) read,
  ) async {
    const sections = {
      'overview': '个人概览',
      'pages': '子页面目录',
      'extra': '补充模块',
      'relations': '校内关系与相关人员',
    };
    final panels = Map.fromEntries(await Future.wait([
      for (final section in sections.keys) () async {
        try {
          final data = (await read(section)).data;
          final partial = switch ((section, data)) {
            ('overview', {'borrowStatistics': {'status': 'error'}}) ||
            ('extra', {'unavailableModules': [_, ...]}) ||
            ('relations', {'unavailableSources': [_, ...]}) => true,
            _ => false,
          };
          return MapEntry(section, (status: partial ? 'partial' : 'ok', data: data, error: null));
        } on Exception catch (error) {
          // Do not return upstream diagnostics, URLs or session material.
          final classified = classifyCliError(error).code;
          final code = switch (error) {
            DzjSessionExpiredException() => CliErrorCode.auth,
            DzjApiException() when classified == CliErrorCode.internal => CliErrorCode.network,
            _ => classified,
          };
          return MapEntry(section, (status: 'error', data: null, error: code));
        }
      }(),
    ]));
    if (panels.values.every((panel) => panel.error != null)) {
      final firstCode = panels.values.first.error!;
      final code = panels.values.every((panel) => panel.error == firstCode)
          ? firstCode
          : CliErrorCode.network;
      throw CliException(code, '个人数据中心首页的各区均未能读取。');
    }
    final status = panels.values.every((panel) => panel.status == 'ok') ? 'ok' : 'partial';
    final pages = panels['pages']?.data?['pages'];
    return CliCommandResult({
      'status': status,
      'panels': {
        for (final entry in panels.entries)
          entry.key: {
            'status': entry.value.status,
            'data': ?entry.value.data,
            if (entry.value.error case final error?)
              'error': {'code': error.wire},
          },
      },
    }, meta: const {'source': 'network'}, human: [
      '数据中心 · ${status == 'ok' ? '已读取' : '部分未取得'}',
      for (final section in sections.entries)
        '${section.value}：${switch (panels[section.key]!.status) {
          'ok' => '已读取',
          'partial' => '部分未取得',
          _ => '未能读取（${panels[section.key]!.error!.wire}）',
        }}',
      if (pages case final List<Map<String, Object?>> directory)
        for (final page in directory)
          if (page case {'title': final String title, 'argv': final List<String> argv})
            '  $title：sjxufe ${argv.join(' ')}',
    ].join('\n'));
  }

  Future<CliCommandResult> _relogin(CliRunContext ctx) async {
    _arity(ctx.options.rest, 1);
    const allowed = {'account', 'data-dir', 'json', 'human', 'verbose', 'timeout'};
    for (final flag in ctx.options.flags.keys) {
      if (!allowed.contains(flag)) {
        throw CliUsageException('relogin 不支持 --$flag。', hint: usage);
      }
    }
    final account = await ctx.ensureAccount();
    final repository = await ctx.kernel.dataCenterRepository(account: account);
    ctx.ensureActive();
    try {
      await repository.renewSession(account, allowMfa: false);
    } on DioException {
      throw _renewNetworkError();
    } on DzjSessionExpiredException {
      throw _renewAuthError();
    } on DzjApiException catch (error) {
      // CAS failures can include a request URL. Never pass it to the CLI sink.
      if (classifyCliError(error).code == CliErrorCode.network) {
        throw _renewNetworkError();
      }
      throw _renewAuthError();
    }
    return CliCommandResult({'renewed': true}, meta: const {'source': 'network'});
  }

  static CliException _renewAuthError() => CliException(
    CliErrorCode.auth,
    '未能建立个人数据中心会话。',
    hint: '先运行 sjxufe login --user <学号> 完成统一认证，再重试。',
  );

  static CliException _renewNetworkError() => CliException(
    CliErrorCode.network,
    '换取个人数据中心会话时网络请求失败。',
    hint: '检查网络连接后重试。',
  );

  static Map<String, Object?> _relationJson(
    DzjPeerEntry entry,
    DzjPeerRoster? roster,
    int? gradeCount,
  ) {
    final count = entry.displayCount(
      mergedCount: roster?.count,
      mergeFailed: entry.relation.merges && roster == null,
    );
    return {
      'relation': entry.relation.key,
      'label': entry.relation.label,
      'rosterArgv': ['data-center', 'peer-list', entry.relation.key],
      'dimension': entry.dimension.key,
      'count': count,
      'countSource': roster != null ? 'merged-roster'
          : entry.relation.merges ? 'aggregate-fallback' : 'aggregate',
      'rosterTruncated': roster?.truncated,
      'gradeRatio': dzjPeerGradeRatio(
        entry.dimension, count: count ?? 0, gradeCount: gradeCount,
      ),
    };
  }

  static Map<String, Object?> _peerJson(DzjPeer peer) => {
    'userId': peer.userId,
    'name': peer.name,
    'grade': peer.grade,
    'className': peer.className,
    'major': peer.major,
    'dorm': peer.dorm,
    'campus': peer.campus,
    'college': peer.college,
    'sex': peer.sex,
  };

  static final _sensitiveLabel = RegExp(
    r'身份证|证件号码|银行卡|银行账号|手机号|手机号码|电话|手机|家庭住址|住址|电子邮箱|邮箱|考生号|学籍号|学号',
  );

  static bool isSensitiveFieldLabel(String label) =>
      _sensitiveLabel.hasMatch(label);

  /// Preserve the existing map rows for clients, while exposing the ordered
  /// display cells (including repeated labels) used by the GUI.
  static Map<String, Object?> subPageJson(DzjSubPageData page) => {
    'pageKey': page.pageKey,
    'title': page.title,
    'dataSource': page.dataSource,
    'blockCount': page.blocks.length,
    'skipped': page.skipped,
    'truncated': page.truncated,
    'valueCount': page.valueCount,
    'tableCount': page.tableCount,
    'isEmpty': page.isEmpty,
    'emptyReason': page.emptyReason?.code,
    'blocks': [
      for (final b in page.blocks)
        {
          'title': b.block.title,
          'displayTitle': b.displayTitle,
          'failed': b.failed,
          'shown': !b.isEmpty,
          'rowCount': b.rows.length,
          'displayedRowCount': b.displayedRowCount,
          'omittedRowCount': b.omittedRowCount,
          'fields': _displayCells(b.fields),
          'rows': [
            for (final row in b.rows)
              {
                for (final field in row)
                  if (!isSensitiveFieldLabel(field.key)) field.key: field.value,
              },
          ],
          'rowCells': [for (final row in b.rows) _displayCells(row)],
        },
    ],
  };

  static List<Map<String, String>> _displayCells(
    List<MapEntry<String, String>> fields,
  ) => [
    for (final field in fields)
      if (!isSensitiveFieldLabel(field.key))
        {'label': field.key, 'value': field.value},
  ];

  static String subPageHuman(DzjSubPageData page) {
    final lines = <String>[page.title, '数据来源：${page.dataSource}'];
    if (page.truncated > 0) {
      lines.add('另有 ${page.truncated} 个模块未展开');
    }
    if (page.blocks.isEmpty) {
      lines.add('这一页暂时没有可展示的数据');
    } else if (page.isEmpty && !page.blocks.any((block) => block.failed)) {
      lines.add('这一页的模块学校侧暂无数据');
    }
    for (final block in page.blocks) {
      if (block.isEmpty && !block.failed) continue;
      final fields = _displayCells(block.fields);
      final rows = block.rows
          .map(_displayCells)
          .where((row) => row.isNotEmpty)
          .toList();
      lines.add('── ${block.displayTitle} ──');
      if (block.failed) lines.add('模块数据未取到');
      if (!block.isEmpty && fields.isEmpty && rows.isEmpty) {
        lines.add('本模块没有可输出的字段');
      }
      for (final cell in fields) {
        lines.add('${cell['label']}：${cell['value']}');
      }
      final shownRows = rows.take(DzjBlockData.displayRowLimit);
      for (final row in shownRows) {
        lines.add(row.map((cell) => '${cell['label']}：${cell['value']}').join('｜'));
      }
      final omitted = rows.length - DzjBlockData.displayRowLimit;
      if (omitted > 0) lines.add('另有 $omitted 条明细未展开');
    }
    return lines.join('\n');
  }

  /// 默认遮住班主任电话；只有调用方显式指定 --show-sensitive 才返回原值。
  /// 空值保持为空；短号码全部遮盖，避免短号码被原样暴露。
  static String dataCenterAdvisorPhoneForCli(
    String phone, {
    required bool showSensitive,
  }) {
    if (showSensitive || phone.isEmpty) return phone;
    if (phone.length <= 4) return '*' * phone.length;
    return ('*' * (phone.length - 4)) + phone.substring(phone.length - 4);
  }

  static Map<String, Object?> consumeRecordForCli({
    required String shopName,
    required String time,
    required double amount,
  }) => {
    'shopName': shopName,
    'time': time,
    'amount': amount,
    'display': {
      'shopName': shopName,
      'time': time,
      'amountLabel': '¥${_formatAmount(amount)}',
    },
  };

  static String _formatAmount(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  void _arity(List<String> args, int expected) {
    if (args.length != expected) {
      throw CliUsageException('参数数量不正确。', hint: usage);
    }
  }
}
