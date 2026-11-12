import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/web/external_url.dart';
import 'package:smarter_jxufe/core/web/in_app_web_screen.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_calendar_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/providers/tice_providers.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_prefs.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';
import 'package:smarter_jxufe/features/tice/data/tice_stu_num.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_overall.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_band_axis.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_estimate_sheet.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_sheet.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';

/// 体测成绩页（仅查当前登录账号本人）。
///
/// 数据源为微信小程序「赛康精益」后端（www.skjycx.com），零鉴权接口；
/// 学号自动取自当前登录账号，页面只提供测试年度切换。
///
/// **2026-11-07 改版（用户五条口径）**：
/// ① 顶部加**总评成绩**（前三个学年平均 × 50% + 第四学年 × 50%，< 50 分不发毕业证）；
/// ② 当年没出成绩也能估分；③ 已出成绩的项也能改「预想分数」试算；
/// ④ BMI 不再画成递增条（中间满分、两端不是）；⑤ 分项分段按总局表格的细度
/// 换成 20 档细刻度轴（只画轴、不挂文字）。
class TiceScreen extends ConsumerStatefulWidget {
  const TiceScreen({super.key});

  static const standardOriginalUrl =
      'https://www.csh.moe.edu.cn/wtzx/bz/20141226/'
      '2c909e854a84301a014a8440085e000d.html';

  @override
  ConsumerState<TiceScreen> createState() => _TiceScreenState();
}

/// 一行分项的展示数据（实测 + 估分合并后的结果）。
class _ItemRow {
  const _ItemRow({
    required this.kind,
    required this.name,
    required this.unit,
    required this.segments,
    required this.marker,
    required this.raw,
    required this.score,
    required this.grade,
    required this.estimated,
    required this.actualRaw,
    required this.actualScore,
  });

  final TiceItemKind kind;
  final String name;
  final String unit;
  final List<TiceAxisSegment> segments;
  final double? marker;
  final double? raw;
  final double? score;
  final String grade;
  final bool estimated;
  final double? actualRaw;
  final double? actualScore;
}

/// 接口返回了、但认不出是哪个标准项的条目（照原样显示，不给轴）。
class _UnknownItem {
  const _UnknownItem(this.item);

  final TiceItem item;

  String get name => item.name.isEmpty ? item.code : item.name;
}

class _TiceScreenState extends ConsumerState<TiceScreen> {
  /// 查询学年（**学年起始年**；请求窗口日期取该学年 `11-01`）。
  ///
  /// 默认 = 当前学年（校历区间优先，见 `currentSchoolTerm`），与课表 / 校历
  /// 同一口径；早先写死「今年 − 1」，新学年一开学（9 月）默认就落到上一学年，
  /// 与页面上的「$y 学年」标签语义不符。
  late int _year;

  TiceStudentProfile? _profile;

  /// 四次体测的学年（前三个学年 + 第四次 = 毕业当年），升序。
  List<int> _runYears = const [];

  /// 已查过的学年 → 结果（没查过 = 不在表里）。
  Map<int, TiceResult> _results = const {};

  bool _loading = true;
  String? _error;

  /// 请求序号：重试/换年时自增，过期响应丢弃。
  int _requestSeq = 0;

  TiceRemoteDataSource get _dataSource =>
      ref.read(ticeRemoteDataSourceProvider);

  TiceEstimateStore get _store => ref.read(ticeEstimateStoreProvider);

  /// 当前学年起始年（校历区间优先：假期取下一学年）。
  int get _currentXn => currentSchoolTerm(
    DateTime.now(),
    terms: ref.read(offlineSemesterTermsProvider),
  ).xn;

  String get _stuNum => _profile?.stuNum ?? '';

  /// 表按性别分男女两套；取不到学籍性别时按男生算。
  TiceSex get _sex => _profile?.sex ?? TiceSex.male;

  @override
  void initState() {
    super.initState();
    _year = _currentXn;
    _bootstrap();
  }

  /// 取学籍 → 定四次学年 → 并行查这几个学年。
  Future<void> _bootstrap() async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    final profile = await resolveTiceProfile(ref);
    if (!mounted || seq != _requestSeq) return;
    if (profile.stuNum.isEmpty) {
      setState(() {
        _loading = false;
        _error = '未获取到学号，请先登录后重试';
      });
      return;
    }
    final current = _currentXn;
    final runYears = _computeRunYears(
      enrollYear: profile.enrollYear,
      studyYears: profile.studyYears,
      current: current,
    );
    // 年度条默认落在当前学年；若当前学年不在四次之内（如已毕业多年），
    // 退回第四次所在学年，免得默认选中一个必然空白的年份。
    final year = runYears.contains(_year) ? _year : (runYears.last > current
        ? current
        : runYears.last);
    setState(() {
      _profile = profile;
      _runYears = runYears;
      _year = year;
    });
    await _loadYears({...runYears, year}, seq);
  }

  /// 四次体测的学年：前三个学年 + 第四次（毕业当年 = 入学年 + 学制 − 1）。
  ///
  /// 入学年取不到时按「当前学年往前数四年」兜底（此时当前学年 = 第四次）。
  static List<int> _computeRunYears({
    required int? enrollYear,
    required int studyYears,
    required int current,
  }) {
    if (enrollYear == null) {
      return [current - 3, current - 2, current - 1, current];
    }
    final fourth = enrollYear + studyYears - 1;
    return [
      enrollYear,
      enrollYear + 1,
      enrollYear + 2,
      fourth < enrollYear + 3 ? enrollYear + 3 : fourth,
    ];
  }

  /// 查一批学年（已查过的跳过）。
  Future<void> _loadYears(Set<int> years, int seq) async {
    final missing = years.where((y) => !_results.containsKey(y)).toList()
      ..sort();
    if (missing.isEmpty) {
      if (mounted && seq == _requestSeq) {
        setState(() {
          _loading = false;
        });
      }
      return;
    }
    try {
      final fetched = await _dataSource.queryYears(_stuNum, missing);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _results = {..._results, ...fetched};
      });
    } on TiceRequestException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _error = '查询出错：$e';
      });
    }
  }

  Future<void> _reload() async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _error = null;
      _results = const {};
    });
    final years = {..._runYears, _year};
    if (years.isEmpty) {
      await _bootstrap();
      return;
    }
    await _loadYears(years, seq);
  }

  void _selectYear(int year) {
    if (year == _year) return;
    final seq = ++_requestSeq;
    setState(() => _year = year);
    if (!_results.containsKey(year)) {
      _loadYears({year}, seq);
    }
  }

  // ---------- 数据整形 ----------

  /// 某一学年的接口结果（精确命中优先；只有一条记录时才认那一条）。
  TiceYearResult? _yearResultOf(int year) {
    final result = _results[year];
    if (result == null || !result.ok) return null;
    return result.bestYear(year);
  }

  /// 该学年是第几次（1 = 大一那年的第一次）。
  int _gradeOfYear(int year) {
    final first = _runYears.isEmpty ? year : _runYears.first;
    final grade = year - first + 1;
    return grade < 1 ? 1 : grade;
  }

  TiceYearLevel _levelOfYear(int year) =>
      TiceYearLevel.ofGrade(_gradeOfYear(year));

  /// 把接口的原始成绩文本解析成数值（耐力跑 = 秒）。
  double? _parseActualRaw(TiceItemKind kind, TiceItem item) {
    final text = item.result.trim();
    if (text.isEmpty) return null;
    if (kind == TiceItemKind.enduranceRun) return parseTiceRunSeconds(text);
    return double.tryParse(text.replaceAll(',', '.'));
  }

  double? _parseScore(TiceItem item) =>
      double.tryParse(item.score.trim().replaceAll(',', '.'));

  /// 四次成绩（含估分覆盖）→ 总评。
  TiceOverall get _overall => TiceOverall(
    runs: [for (final year in _runYears) _scoreRunOfYear(year)],
  );

  /// 学年卡与总评复用同一份成绩整形；非总评学年也可单独查看。
  TiceScoreRun _scoreRunOfYear(int year) {
    final yearResult = _yearResultOf(year);
    final actualByKind = <TiceItemKind, TiceItem>{};
    if (yearResult != null) {
      for (final item in yearResult.items) {
        final kind = ticeItemKindOf(code: item.code, name: item.name);
        if (kind != null) actualByKind[kind] = item;
      }
    }
    final estimates = _store.forYear(_stuNum, year);
    final scores = <TiceItemKind, double>{};
    var estimatedItems = 0;
    for (final kind in TiceItemKind.values) {
      final estimate = estimates[kind];
      if (estimate != null && estimate.score != null) estimatedItems++;
      final score = estimate?.score ??
          (actualByKind[kind] == null ? null : _parseScore(actualByKind[kind]!));
      if (score != null) scores[kind] = score;
    }
    return TiceScoreRun(
      year: year,
      actualTotal: yearResult?.totalScore,
      actualGrade: yearResult?.totalGrade ?? '',
      projectedTotal: ticeWeightedTotal(scores),
      scoredItems: scores.length,
      estimatedItems: estimatedItems,
    );
  }

  /// 当前学年的分项行（实测 + 估分）。
  List<_ItemRow> _itemRows(int year) {
    final yearResult = _yearResultOf(year);
    final level = _levelOfYear(year);
    final actualByKind = <TiceItemKind, TiceItem>{};
    if (yearResult != null) {
      for (final item in yearResult.items) {
        final kind = ticeItemKindOf(code: item.code, name: item.name);
        if (kind != null) actualByKind[kind] = item;
      }
    }
    return [
      for (final kind in TiceItemKind.values)
        _buildRow(kind, actualByKind[kind], level, year),
    ];
  }

  _ItemRow _buildRow(
    TiceItemKind kind,
    TiceItem? actual,
    TiceYearLevel level,
    int year,
  ) {
    final standard = ticeItemStandardOf(kind, _sex, level);
    final estimate = _store.of(_stuNum, year, kind);
    final actualRaw = actual == null ? null : _parseActualRaw(kind, actual);
    final actualScore = actual == null ? null : _parseScore(actual);
    final score = estimate?.score ?? actualScore;
    final raw = estimate?.raw ?? actualRaw;
    final isBmi = kind == TiceItemKind.bmi;
    final segments = isBmi
        ? ticeBmiSegments(_sex)
        : (standard?.segments ?? const <TiceAxisSegment>[]);
    final marker = raw == null
        ? null
        : (isBmi ? ticeBmiFraction(raw) : standard?.fractionOfValue(raw));
    return _ItemRow(
      kind: kind,
      name: kind.labelFor(_sex),
      unit: kind.unitFor(_sex),
      segments: segments,
      marker: marker,
      raw: raw,
      score: score,
      grade: score != null
          ? ticeGradeText(score)
          : (actual?.grade.trim() ?? ''),
      estimated: estimate != null && !estimate.isEmpty,
      actualRaw: actualRaw,
      actualScore: actualScore,
    );
  }

  /// 认不出标准项的条目（服务端偶尔多给/改名），照原样列在末尾。
  List<_UnknownItem> _unknownItems(int year) {
    final yearResult = _yearResultOf(year);
    if (yearResult == null) return const [];
    return [
      for (final item in yearResult.items)
        if (ticeItemKindOf(code: item.code, name: item.name) == null)
          _UnknownItem(item),
    ];
  }

  Future<void> _openEstimate(_ItemRow row) async {
    final result = await showTiceEstimateSheet(
      context,
      kind: row.kind,
      sex: _sex,
      level: _levelOfYear(_year),
      title: '${_yearLabel(_year)} · ${row.name}（第 ${_gradeOfYear(_year)} 学年标准）',
      initial: _store.of(_stuNum, _year, row.kind),
      actualRaw: row.actualRaw,
      actualScore: row.actualScore,
    );
    if (result == null || !mounted) return;
    if (result.cleared) {
      await _store.remove(_stuNum, _year, row.kind);
      return;
    }
    final value = result.value;
    if (value == null) return;
    await _store.put(_stuNum, _year, row.kind, value);
  }

  /// 打开自绘的国标标准表（用户 2026-11-07：不要图片表格，要我们自己的 UI）。
  Future<void> _openStandardTable({TiceItemKind kind = TiceItemKind.bmi}) async {
    final rows = _itemRows(_year);
    await showTiceStandardSheet(
      context,
      sex: _sex,
      level: _levelOfYear(_year),
      initialKind: kind,
      scores: {for (final row in rows) row.kind: row.score},
      raws: {for (final row in rows) row.kind: row.raw},
    );
  }

  Future<void> _openStandardOriginal() async {
    const request = EmbeddedWebRequest(
      title: '国家学生体质健康标准 · 原文',
      url: TiceScreen.standardOriginalUrl,
    );
    if (ref.read(inAppWebViewSupportedProvider)) {
      final builder = ref.read(webViewScreenBuilderProvider);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => builder(request)),
      );
      return;
    }
    await ref.read(externalUrlOpenerProvider)(Uri.parse(request.url));
  }

  static String _yearLabel(int year) => '$year-${year + 1}';

  @override
  Widget build(BuildContext context) {
    // 估分改动要立刻反映在分数与总评上。
    ref.watch(ticeEstimateStoreProvider);
    return Scaffold(
      appBar: paneAppBar(context, title: const Text('体测成绩'), centerTitle: true),
      body: _buildBody(),
    );
  }

  /// 显示到毕业学年；已毕业后仍保留原有的当前学年查询范围。
  List<int> get _selectableYears {
    final current = _currentXn;
    final graduation = _runYears.isEmpty ? current : _runYears.last;
    final maxYear = graduation > current ? graduation : current;
    final enroll = _profile?.enrollYear;
    final first = (enroll != null && enroll <= current) ? enroll : current - 4;
    final years = {for (var y = first; y <= maxYear; y++) y, ..._runYears, _year};
    return years.toList()..sort();
  }

  Widget _buildYearCards() {
    final overall = _overall;
    final target = overall.remainingTargetScore;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < Breakpoints.narrow ? 2 : 4;
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final year in _selectableYears)
              SizedBox(
                width: width,
                child: _yearCard(
                  _scoreRunOfYear(year),
                  target: _runYears.contains(year) ? target : null,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _yearCard(TiceScoreRun run, {double? target}) {
    final scheme = Theme.of(context).colorScheme;
    final selected = run.year == _year;
    final value = run.effective;
    final showTarget = value == null && target != null;
    final shape = appCardShape(context).copyWith(
      side: selected
          ? BorderSide(color: scheme.primary, width: 2)
          : appCardBorderSide(scheme),
    );
    return Semantics(
      key: ValueKey('ticeYearCard_${run.year}'),
      button: true,
      selected: selected,
      child: AppCard(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _selectYear(run.year),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${run.year} 学年',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: selected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    Icon(
                      selected ? Icons.check_circle : Icons.circle_outlined,
                      size: 18,
                      color: selected ? scheme.primary : scheme.outline,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    showTarget
                        ? '≥${target.toStringAsFixed(1)} 分'
                        : (value == null ? '—' : '${value.toStringAsFixed(1)} 分'),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: value == null
                          ? scheme.onSurfaceVariant
                          : (value < 60
                              ? AppColors.critical(context)
                              : scheme.onSurface),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Tooltip(
                  message: showTarget
                      ? '剩余未测学年均达到此分数，最终总评即可超过 50 分；目标不计入当前总评。'
                      : run.sourceLabel,
                  child: Text(
                    showTarget
                        ? (target > 100 ? '未测 · 目标含附加分' : '未测 · 最低目标')
                        : run.sourceLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: run.hasEstimate
                          ? AppColors.caution(context)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('正在查询体测成绩…'),
          ],
        ),
      );
    }
    if (_error != null) {
      return _buildStatus(
        icon: Icons.cloud_off_outlined,
        title: '查询失败',
        message: _error!,
        action: FilledButton.icon(
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
          label: const Text('重试'),
        ),
      );
    }
    return _buildContent();
  }

  Widget _buildStatus({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
            if (action != null) ...[const SizedBox(height: 24), action],
          ],
        ),
      ),
    );
  }

  // ---------- 数据内容 ----------

  Widget _buildContent() {
    final result = _results[_year];
    final overall = _overall;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        _buildOverallCard(overall),
        const SizedBox(height: 12),
        _buildYearCards(),
        const SizedBox(height: 12),
        if (result != null && result.isNotice) ...[
          _buildNoticeCard(result.message),
          const SizedBox(height: 12),
        ],

        _buildItemsCard(),
        const SizedBox(height: 8),
        _buildLegendRow(),

      ],
    );
  }

  /// 总评成绩卡（前三次各 1/6 + 第四次 1/2，按已出学年归一；< 50 分不发毕业证）。
  Widget _buildOverallCard(TiceOverall overall) {
    final scheme = Theme.of(context).colorScheme;
    final value = overall.overall;
    final passed = overall.passed;
    final gradeColor = value == null
        ? scheme.outline
        : (passed ? AppColors.success(context) : AppColors.critical(context));

    return _card(
      scheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '总评成绩',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _thresholdChip(passed, value != null),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            value == null ? '--' : value.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                              color: gradeColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '分',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                passed ? Icons.verified_outlined : Icons.help_outline,
                size: 28,
                color: gradeColor,
              ),
            ],
          ),

        ],
      ),
    );
  }

  Widget _thresholdChip(bool passed, bool hasValue) {
    final color = hasValue
        ? (passed ? AppColors.success(context) : AppColors.critical(context))
        : Theme.of(context).colorScheme.outline;
    final text = !hasValue ? '待测' : (passed ? '达线' : '未达线');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildNoticeCard(String message) {
    final scheme = Theme.of(context).colorScheme;
    return _card(
      scheme,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.schedule_outlined, size: 18, color: scheme.outline),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '暂时无法查询',
                  style: TextStyle(fontSize: 13, color: scheme.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: scheme.outline,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _reload,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('重试', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  /// 分项卡：每行 = 名称 + 得分 + 等级 + 细刻度轴 + 估分入口。
  Widget _buildItemsCard() {
    final scheme = Theme.of(context).colorScheme;
    final rows = _itemRows(_year);
    final unknown = _unknownItems(_year);
    return _card(
      scheme,
      padding: EdgeInsets.zero,
      child: Column(
        children: [

          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            _itemRowView(rows[i]),
          ],
          for (final item in unknown) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            _unknownRowView(item),
          ],
        ],
      ),
    );
  }

  Widget _itemRowView(_ItemRow row) {
    final scheme = Theme.of(context).colorScheme;
    final hasValue = row.score != null;
    final gradeColor = TiceGradeStyle.colorOf(row.grade);
    final rawText = row.raw == null
        ? '未测'
        : '${row.kind == TiceItemKind.enduranceRun ? formatTiceRunSeconds(row.raw!) : ticeNumberText(row.raw!)} ${row.unit}';
    return InkWell(
      onTap: () => _openEstimate(row),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: hasValue && row.grade.isEmpty
                        ? scheme.outline
                        : gradeColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '原始：$rawText',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      hasValue ? '${ticeNumberText(row.score!)} 分' : '--',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: hasValue ? scheme.onSurface : scheme.outline,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (row.estimated) ...[
                          _estimateChip(),
                          const SizedBox(width: 4),
                        ],
                        if (row.grade.isNotEmpty) _gradeChip(row.grade),
                      ],
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                Icon(
                  row.estimated ? Icons.edit : Icons.calculate_outlined,
                  size: 16,
                  color: row.estimated
                      ? AppColors.caution(context)
                      : scheme.outline,
                ),
              ],
            ),
            if (row.segments.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: TiceBandAxis(segments: row.segments, marker: row.marker),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _unknownRowView(_UnknownItem entry) {
    final scheme = Theme.of(context).colorScheme;
    final item = entry.item;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(entry.name, style: const TextStyle(fontSize: 14)),
          ),
          Text(
            item.score.isEmpty ? '--' : '${item.score} 分',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  /// 分级图例（与轴上配色同源，避免图例和轴对不上）。
  Widget _buildLegendRow() {
    final scheme = Theme.of(context).colorScheme;
    const tiers = <(double, String)>[
      (100, '优秀'),
      (85, '良好'),
      (70, '及格'),
      (40, '不及格'),
    ];
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final (sample, name) in tiers)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: ticeBandColor(context, sample),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                name,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        Wrap(
          key: const Key('ticeStandardReference'),
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          runSpacing: 4,
          children: [
            Text('分项按', style: TextStyle(fontSize: 11, color: scheme.outline)),
            TextButton(
              key: const Key('ticeStandardOriginalEntry'),
              onPressed: _openStandardOriginal,
              style: TextButton.styleFrom(
                foregroundColor: ThemeAccent.campusRed.accentFor(scheme.brightness),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '《国家学生体质健康标准》',
                style: TextStyle(fontSize: 11, decoration: TextDecoration.underline),
              ),
            ),
            Text('逐档分段', style: TextStyle(fontSize: 11, color: scheme.outline)),
            TextButton.icon(
              key: const Key('ticeStandardTableEntry'),
              onPressed: () => _openStandardTable(),
              icon: const Icon(Icons.grid_on_outlined, size: 15),
              label: const Text('标准表', style: TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 等级小胶囊（优秀/良好/及格/不及格 语义色）。
  Widget _gradeChip(String grade) {
    final color = TiceGradeStyle.colorOf(grade);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        grade,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  /// 「估分」小胶囊（提醒这不是平台成绩）。
  Widget _estimateChip() {
    final color = AppColors.caution(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        '估',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  /// App 同源白卡：细描边圆角 8，可选 [padding] 与 [bottom] 追加区。
  Widget _card(
    ColorScheme scheme, {
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
    Widget? bottom,
  }) {
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderOnForeground: false,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: padding, child: child),
          ?bottom,
        ],
      ),
    );
  }
}
