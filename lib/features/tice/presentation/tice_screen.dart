import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/design/status_palette.dart';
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

  /// 表按性别分男女两套；取不到学籍性别时按男生算，并在页脚说明。
  TiceSex get _sex => _profile?.sex ?? TiceSex.male;

  bool get _sexKnown => _profile?.sex != null;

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
  TiceOverall get _overall {
    final runs = <TiceScoreRun>[];
    for (final year in _runYears) {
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
      runs.add(
        TiceScoreRun(
          year: year,
          actualTotal: yearResult?.totalScore,
          actualGrade: yearResult?.totalGrade ?? '',
          projectedTotal: ticeWeightedTotal(scores),
          scoredItems: scores.length,
          estimatedItems: estimatedItems,
        ),
      );
    }
    return TiceOverall(runs: runs);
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

  /// 某一学年在四次里的那一条（不在四次里 → null，例如年度条翻到第五年）。
  TiceScoreRun? _runOfYear(int year) {
    for (final run in _overall.runs) {
      if (run.year == year) return run;
    }
    return null;
  }

  /// 分项卡表头那行小字：学年总分 + 它是怎么算出来的。
  ///
  /// 总分 = **当前有成绩的项**按权重归一（分母只算这些项的权重之和），
  /// 所以缺测/没填的项不会把总分拖低 —— 用户 2026-11-09 拍板的口径。
  String _runSummaryText(TiceScoreRun run) {
    final value = run.effective;
    if (value == null) return '总分 — · 这一学年还没有成绩';
    final head = '总分 ${value.toStringAsFixed(1)}';
    final total = TiceScoreRun.itemCount;
    if (run.hasEstimate) {
      return '$head · 估分，按已填 ${run.scoredItems}/$total 项折算';
    }
    if (!run.isComplete) {
      return '$head · 缺 ${run.missingItems} 项，按已测 ${run.scoredItems}/$total 项折算';
    }
    return '$head · 实测';
  }

  static String _yearLabel(int year) => '$year-${year + 1}';

  @override
  Widget build(BuildContext context) {
    // 估分改动要立刻反映在分数与总评上。
    ref.watch(ticeEstimateStoreProvider);
    return Scaffold(
      appBar: paneAppBar(context, title: const Text('体测成绩'), centerTitle: true),
      body: Column(
        children: [
          _buildYearBar(),
          const Divider(height: 1),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  /// 测试学年切换条（入学年份…当前学年；入学年未知时回退近 5 年窗口）。
  ///
  /// 上界取**当前学年**而非自然年：1~8 月的自然年已进入下一日历年，
  /// 但学年尚未结束（如 2027-01 仍属 2026 学年），给 2027 学年会是空选项。
  Widget _buildYearBar() {
    final scheme = Theme.of(context).colorScheme;
    final maxYear = _currentXn;
    final enroll = _profile?.enrollYear;
    final first = (enroll != null && enroll <= maxYear) ? enroll : maxYear - 4;
    final years = [for (var y = first; y <= maxYear; y++) y];
    if (!years.contains(_year)) years.add(_year);
    years.sort();
    return Container(
      color: Theme.of(context).cardTheme.color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(
            Icons.calendar_today_outlined,
            size: 15,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final y in years) ...[
                    ChoiceChip(
                      label: Text('$y 学年'),
                      selected: y == _year,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _selectYear(y),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ],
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

  /// 学生档案（任一命中年份带回的 `stuInfo`）。
  TiceStuInfo? get _stuInfo {
    for (final result in _results.values) {
      final info = result.info;
      if (info != null) return info;
    }
    return null;
  }

  /// 学生档案卡（姓名 / 性别 / 学号 / 学院）。
  Widget _buildInfoCard(TiceStuInfo info) {
    final scheme = Theme.of(context).colorScheme;
    return _card(
      scheme,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.tint(context, scheme.primary, 0.10),
              borderRadius: BorderRadius.circular(22),
            ),
            alignment: Alignment.center,
            child: Text(
              info.stuName.isEmpty ? '生' : info.stuName.characters.first,
              style: TextStyle(
                color: scheme.primary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        info.stuName.isEmpty ? '（未返回姓名）' : info.stuName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (info.stuSex.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _sexChip(info.stuSex),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '学号 ${info.stuNum}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (info.deptName.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_outlined,
                        size: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          info.deptName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sexChip(String sex) {
    final isMale = sex == '男';
    // 男 = 信息蓝（= `Colors.blue.shade800`，浅色逐值不变）；
    // 女 = 玫红，未登记进功能色板 → 走 `AppColors.tone` 深色下自动提亮。
    final color = isMale
        ? AppColors.info(context)
        : AppColors.tone(context, StatusPalette.ticeFemale);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.10),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        sex,
        style: TextStyle(
          fontSize: 11.5,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildContent() {
    final result = _results[_year];
    final yearResult = _yearResultOf(_year);
    final overall = _overall;
    final info = _stuInfo;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        if (info != null) ...[
          _buildInfoCard(info),
          const SizedBox(height: 12),
        ],
        _buildOverallCard(overall),
        const SizedBox(height: 12),
        if (result != null && result.isNotice) ...[
          _buildNoticeCard(result.message),
          const SizedBox(height: 12),
        ],
        if (yearResult == null && (result == null || !result.isNotice))
          _buildNoRecordHint(result),
        _buildItemsCard(),
        const SizedBox(height: 8),
        _buildLegendRow(),
        const SizedBox(height: 10),
        Text(
          '点任意一行可估分 · 分项卡右上角「标准表」是自绘的国标完整表\n'
          '学年总分 = 当前有成绩的项按权重归一（如只出了 2 项，分母就是这 2 项的权重之和），'
          '缺测的项不会把总分拖低\n'
          '数据来源：赛康精益体测平台 · '
          '单项得分与分段按《国家学生体质健康标准（2014 年修订）》大学表\n'
          '耐力跑男生 1000 米、女生 800 米；末项男生为引体向上、女生为仰卧起坐'
          '${_sexKnown ? '' : '（未取到学籍性别，暂按男生标准）'}',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.6,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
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
          const SizedBox(height: 8),
          Text(
            _overallFormula(overall),
            key: const Key('ticeOverallFormula'),
            style: TextStyle(fontSize: 11.5, color: scheme.outline, height: 1.4),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 6),
          for (var i = 0; i < overall.runs.length; i++) _runRow(i, overall.runs[i]),
          const SizedBox(height: 2),
          Text(
            '总评不足 ${ticeOverallPassLine.toStringAsFixed(0)} 分不颁发毕业证书。'
            '总评 = 已出学年按权重加权（前三次各 1/6 · 第四次 1/2）再除以这些权重的和'
            '—— 四次全出时等于「前三次平均 × 50% + 第四次 × 50%」，'
            '缺几次就按已出的几次折算。',
            style: TextStyle(fontSize: 11, color: scheme.outline, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// 总评那行公式说明：四次全出时就是「前三次平均 × 50% + 第四次 × 50%」，
  /// 没出齐则说明「按已出几次按权重折算」（前三次各 1/6 · 第四次 1/2）。
  String _overallFormula(TiceOverall overall) {
    final partial = _partialHint(overall);
    final missing = overall.missingHint;
    if (overall.overall == null) {
      return '总评 = 还没有任何成绩${missing.isEmpty ? '' : ' · 还缺 $missing'}';
    }
    if (overall.hasAllRuns) {
      final avg = overall.firstThreeAverage;
      final fourth = overall.fourthScore;
      final avgText = avg == null ? '—' : avg.toStringAsFixed(1);
      final fourthText = fourth == null ? '—' : fourth.toStringAsFixed(1);
      return '总评 = 前三次平均 $avgText × 50% + 第四学年 $fourthText × 50%$partial';
    }
    final hint = overall.coverageHint ?? '按权重折算';
    return '总评 = $hint（前三次各 1/6 · 第四次 1/2）'
        '${missing.isEmpty ? '' : ' · 还缺 $missing'}$partial';
  }

  /// 第四次没测齐时的说明 —— 别让人把「按几项折算出来的分」当成最终结论。
  String _partialHint(TiceOverall overall) {
    final fourth = overall.fourth;
    if (fourth == null || fourth.effective == null) return '';
    final total = TiceScoreRun.itemCount;
    if (fourth.scoredItems >= total) return '';
    return fourth.hasEstimate
        ? ' · 第四次按已估 ${fourth.scoredItems}/$total 项折算'
        : ' · 第四次按已测 ${fourth.scoredItems}/$total 项折算';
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

  /// 四次明细中的一行。
  Widget _runRow(int index, TiceScoreRun run) {
    final scheme = Theme.of(context).colorScheme;
    final value = run.effective;
    final isFourth = index >= 3;
    final color = value == null
        ? scheme.outline
        : (value >= 60 ? scheme.onSurface : AppColors.critical(context));
    final selectable = isFourth ? false : _runYears.contains(run.year);
    return InkWell(
      onTap: selectable && run.year != _year
          ? () => _selectYear(run.year)
          : null,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                '第 ${index + 1} 次',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
            ),
            Expanded(
              child: Text(
                _yearLabel(run.year),
                style: TextStyle(
                  fontSize: 12,
                  color: run.year == _year ? scheme.primary : scheme.onSurface,
                  fontWeight: run.year == _year
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ),
            Text(
              value == null ? '—' : '${value.toStringAsFixed(1)} 分',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 40,
              child: Text(
                run.sourceLabel,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11,
                  color: run.hasEstimate
                      ? AppColors.caution(context)
                      : scheme.outline,
                ),
              ),
            ),
          ],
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

  Widget _buildNoRecordHint(TiceResult? result) {
    final scheme = Theme.of(context).colorScheme;
    final message = result == null
        ? '这一学年还没查过'
        : (result.message.isEmpty ? '该学年暂无成绩' : result.message);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Row(
        children: [
          Icon(Icons.event_busy_outlined, size: 15, color: scheme.outline),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$message · 可以直接估分试算',
              style: TextStyle(fontSize: 11.5, color: scheme.outline),
            ),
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
    final run = _runOfYear(_year);
    return _card(
      scheme,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSectionTitle('${_yearLabel(_year)} 学年分项'),
                      if (run != null) ...[
                        const SizedBox(height: 2),
                        // 学年总分 + 它是怎么来的（缺项时按已有项权重归一）
                        Text(
                          _runSummaryText(run),
                          key: const Key('ticeYearTotalLine'),
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // 国标完整表入口（自绘，不是图片）
                TextButton.icon(
                  key: const Key('ticeStandardTableEntry'),
                  onPressed: () => _openStandardTable(),
                  icon: const Icon(Icons.grid_on_outlined, size: 15),
                  label: const Text('标准表', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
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
        Text(
          '分项按 ${'《国家学生体质健康标准》'} 逐档分段',
          style: TextStyle(fontSize: 11, color: scheme.outline),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String text) =>
      appSectionTitle(context, text: text);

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
