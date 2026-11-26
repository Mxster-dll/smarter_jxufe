/// 体测「标准表」—— 用我们自己的 UI 渲染总局表格（用户 2026-11-07：
/// 「希望在体测页有一个入口可以看到表格，不过不是图片表格，而是我们自己的
/// UI 渲染出来的」）。
///
/// 形态：**一行一个得分档、两列年级段（大一大二 / 大三大四）** —— 与原表同构，
/// 但换成紧凑表格，并且
/// - 高亮**自己当前成绩**所在的那一档（估分时能立刻对照「再快 0.1 秒能多几分」）；
/// - 自己所在的年级段那一列标主色（两列的值不一样，别看错列）；
/// - BMI 单独一张四档区间表（它不是递增的，塞不进「一行一档」那套）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_band_axis.dart';

/// 打开标准表；保留旧 API 作为路由入口兼容。
Future<void> showTiceStandardSheet(
  BuildContext context, {
  required TiceSex sex,
  required TiceYearLevel level,
  TiceItemKind initialKind = TiceItemKind.bmi,
  Map<TiceItemKind, double?> scores = const {},
  Map<TiceItemKind, double?> raws = const {},
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => TiceStandardScreen(
        sex: sex,
        level: level,
        initialKind: initialKind,
        scores: scores,
        raws: raws,
      ),
    ),
  );
}

/// 独立评分标准页；[sex] 是本人成绩所属性别，也是初始展示的标准。
///
/// 切换标准只改变浏览性别；[scores] / [raws] 仅在本人的标准下高亮。
class TiceStandardScreen extends StatefulWidget {
  const TiceStandardScreen({
    super.key,
    required this.sex,
    required this.level,
    this.initialKind = TiceItemKind.bmi,
    this.scores = const {},
    this.raws = const {},
  });

  final TiceSex sex;
  final TiceYearLevel level;
  final TiceItemKind initialKind;
  final Map<TiceItemKind, double?> scores;
  final Map<TiceItemKind, double?> raws;

  @override
  State<TiceStandardScreen> createState() => _TiceStandardScreenState();
}

class _TiceStandardScreenState extends State<TiceStandardScreen> {
  late TiceItemKind _kind = widget.initialKind;
  late TiceSex _sex = widget.sex;

  TiceItemStandard? get _standard =>
      ticeItemStandardOf(_kind, _sex, widget.level);

  TiceYearLevel get _otherLevel => widget.level == TiceYearLevel.lower
      ? TiceYearLevel.upper
      : TiceYearLevel.lower;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('体测评分标准'),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '国家学生体质健康标准 · 大学表',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '标色列为当前年级段；本人性别下的高亮行对应当前成绩。',
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.outline,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              AppSegmentedControl<TiceSex>(
                key: const Key('ticeStandardSexSwitch'),
                segments: [
                  for (final sex in TiceSex.values)
                    ButtonSegment<TiceSex>(
                      value: sex,
                      label: Text('${sex.label}生'),
                    ),
                ],
                selected: {_sex},
                onSelectionChanged: (selection) =>
                    setState(() => _sex = selection.first),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 220,
                child: SingleChildScrollView(
                  child: AppSegmentedControl<TiceItemKind>(
                    axis: Axis.vertical,
                    segments: [
                      for (final kind in TiceItemKind.values)
                        ButtonSegment<TiceItemKind>(
                          value: kind,
                          label: Text(kind.labelFor(_sex)),
                        ),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (selection) =>
                        setState(() => _kind = selection.first),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [_sectionTitle(context), _tableCard(context)],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '总分 = Σ(单项得分 × 权重)，本项权重 ${_kind.weightPercent}% · '
                '来源：《国家学生体质健康标准（2014 年修订）》大学'
                '${_sex.label}生体质标准',
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.outline,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 表头上方一行：项目名 · 单位 · 权重。
  Widget _sectionTitle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unit = _kind.unitFor(_sex);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_kind.labelFor(_sex)} · $unit',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          Text(
            '权重 ${_kind.weightPercent}%',
            style: TextStyle(fontSize: 11, color: scheme.outline),
          ),
        ],
      ),
    );
  }

  // ---------- 表格 ----------

  Widget _tableCard(BuildContext context) {
    final isBmi = _kind == TiceItemKind.bmi;
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Table(
        // 第一列固定 72：3px 色条 + 间距 + 「100」三个字符要装得下。
        columnWidths: const {0: FixedColumnWidth(72)},
        border: TableBorder(
          horizontalInside: BorderSide(
            color: AppColors.hairline(context, 0.5),
            width: 1,
          ),
        ),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          _headerRow(context, isBmi: isBmi),
          ..._dataRows(context, isBmi: isBmi),
        ],
      ),
    );
  }

  TableRow _headerRow(BuildContext context, {required bool isBmi}) {
    final scheme = Theme.of(context).colorScheme;
    final labels = isBmi
        ? ['等级', '区间']
        : [widget.level.label, _otherLevel.label];
    return TableRow(
      decoration: BoxDecoration(
        color: AppColors.tint(context, scheme.primary, 0.05),
      ),
      children: [
        _cell(context, '得分', header: true),
        for (var i = 0; i < labels.length; i++)
          _cell(
            context,
            labels[i],
            header: true,
            align: TextAlign.center,
            accent: !isBmi && i == 0,
          ),
      ],
    );
  }

  List<TableRow> _dataRows(BuildContext context, {required bool isBmi}) {
    final hasOwnSex = _sex == widget.sex;
    if (isBmi) {
      final bands = ticeBmiBands(_sex);
      final bmi = hasOwnSex ? widget.raws[_kind] : null;
      var current = -1;
      if (bmi != null) {
        for (var i = 0; i < bands.length; i++) {
          final last = i == bands.length - 1;
          if (bmi >= bands[i].from && (last || bmi < bands[i].to)) {
            current = i;
            break;
          }
        }
      }
      return [
        for (var i = 0; i < bands.length; i++)
          _dataRow(
            context,
            highlight: i == current,
            score: bands[i].score,
            values: [bands[i].label, bands[i].range],
          ),
      ];
    }

    final standard = _standard;
    if (standard == null) return const [];
    final other = ticeItemStandardOf(_kind, _sex, _otherLevel);
    final score = hasOwnSex ? widget.scores[_kind] : null;
    var current = -1;
    if (score != null) {
      for (var i = 0; i < standard.bands.length; i++) {
        if (standard.bands[i].score <= score + 1e-9) {
          current = i;
          break;
        }
      }
    }
    return [
      for (var i = 0; i < standard.bands.length; i++)
        _dataRow(
          context,
          highlight: i == current,
          score: standard.bands[i].score,
          values: [
            _valueText(standard, standard.bands[i].value),
            _otherValueText(other, standard.bands[i].score),
          ],
        ),
    ];
  }

  /// 另一个年级段同一得分档的成绩（没有对应档 → 破折号）。
  String _otherValueText(TiceItemStandard? other, double score) {
    if (other == null) return '—';
    for (final band in other.bands) {
      if (band.score == score) return _valueText(other, band.value);
    }
    return '—';
  }

  String _valueText(TiceItemStandard standard, double value) =>
      standard.kind == TiceItemKind.enduranceRun
      ? formatTiceRunSeconds(value)
      : ticeNumberText(value);

  TableRow _dataRow(
    BuildContext context, {
    required bool highlight,
    required double score,
    required List<String> values,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return TableRow(
      decoration: highlight
          ? BoxDecoration(color: AppColors.tint(context, scheme.primary, 0.10))
          : null,
      children: [
        _cell(
          context,
          ticeNumberText(score),
          leading: true,
          score: score,
          highlight: highlight,
        ),
        for (var i = 0; i < values.length; i++)
          _cell(
            context,
            values[i],
            align: TextAlign.center,
            highlight: highlight,
          ),
      ],
    );
  }

  Widget _cell(
    BuildContext context,
    String text, {
    bool header = false,
    bool leading = false,
    bool accent = false,
    bool highlight = false,
    TextAlign align = TextAlign.left,
    double? score,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = header
        ? (accent ? scheme.primary : scheme.onSurfaceVariant)
        : (highlight ? scheme.onSurface : scheme.onSurfaceVariant);
    final content = leading && score != null
        ? Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: ticeBandColor(context, score),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          )
        : Text(
            text,
            textAlign: align,
            style: TextStyle(
              fontSize: header ? 11 : 12.5,
              fontWeight: header
                  ? (accent ? FontWeight.w700 : FontWeight.w400)
                  : (highlight ? FontWeight.w600 : FontWeight.w400),
              color: color,
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
      child: content,
    );
  }
}
