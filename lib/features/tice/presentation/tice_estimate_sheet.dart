/// 体测估分弹层（用户 2026-11-07 口径：
/// 「我希望两个输入框，输一个另一个自动变」）。
///
/// 两个输入框是对偶的 ——
/// - 改「原始成绩」→ 按国家学生体质健康标准查表得到「单项得分」；
/// - 改「单项得分」→ 反推一个该分对应的成绩（正好落在档上取该档阈值，
///   档间线性插值），这样两边永远自洽。
///
/// 轴是实时的：改哪个都会立刻看到自己落在哪一段。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:smarter_jxufe/features/tice/data/tice_estimate_prefs.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_band_axis.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_sheet.dart';

/// 估分结果：保存的值，或「清掉估分」。
class TiceEstimateSheetResult {
  const TiceEstimateSheetResult.saved(this.value) : cleared = false;

  const TiceEstimateSheetResult.cleared() : value = null, cleared = true;

  final TiceEstimate? value;

  final bool cleared;
}

/// 打开估分弹层；关掉（点背景 / 取消）返回 null。
Future<TiceEstimateSheetResult?> showTiceEstimateSheet(
  BuildContext context, {
  required TiceItemKind kind,
  required TiceSex sex,
  required TiceYearLevel level,
  required String title,
  TiceEstimate? initial,
  double? actualRaw,
  double? actualScore,
}) {
  return showModalBottomSheet<TiceEstimateSheetResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _TiceEstimateSheet(
      kind: kind,
      sex: sex,
      level: level,
      title: title,
      initial: initial,
      actualRaw: actualRaw,
      actualScore: actualScore,
    ),
  );
}

class _TiceEstimateSheet extends StatefulWidget {
  const _TiceEstimateSheet({
    required this.kind,
    required this.sex,
    required this.level,
    required this.title,
    this.initial,
    this.actualRaw,
    this.actualScore,
  });

  final TiceItemKind kind;
  final TiceSex sex;
  final TiceYearLevel level;
  final String title;
  final TiceEstimate? initial;
  final double? actualRaw;
  final double? actualScore;

  @override
  State<_TiceEstimateSheet> createState() => _TiceEstimateSheetState();
}

class _TiceEstimateSheetState extends State<_TiceEstimateSheet> {
  late final TextEditingController _rawCtrl;
  late final TextEditingController _scoreCtrl;

  /// 防回环：程序改另一个框时不再触发它自己的联动。
  bool _syncing = false;

  double? _raw;
  double? _score;

  TiceItemStandard? get _standard =>
      ticeItemStandardOf(widget.kind, widget.sex, widget.level);

  bool get _isBmi => widget.kind == TiceItemKind.bmi;

  String get _unit => widget.kind.unitFor(widget.sex);

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _raw = initial?.raw ?? widget.actualRaw;
    _score = initial?.score ?? widget.actualScore;
    // 两个值可能只有一边（估分只填了成绩 / 只填了分），补齐另一边。
    if (_raw != null && _score == null) _score = _scoreForRaw(_raw!);
    if (_score != null && _raw == null) _raw = _rawForScore(_score!);
    _rawCtrl = TextEditingController(text: _rawText(_raw));
    _scoreCtrl = TextEditingController(text: _scoreText(_score));
    _rawCtrl.addListener(_onRawChanged);
    _scoreCtrl.addListener(_onScoreChanged);
  }

  @override
  void dispose() {
    _rawCtrl
      ..removeListener(_onRawChanged)
      ..dispose();
    _scoreCtrl
      ..removeListener(_onScoreChanged)
      ..dispose();
    super.dispose();
  }

  // ---------- 换算 ----------

  double? _scoreForRaw(double raw) {
    if (_isBmi) return ticeBmiScore(widget.sex, raw);
    return _standard?.scoreForValue(raw);
  }

  double? _rawForScore(double score) {
    if (_isBmi) return ticeBmiValueForScore(widget.sex, score);
    return _standard?.rawForScore(score);
  }

  double? _parseRaw(String text) {
    if (widget.kind == TiceItemKind.enduranceRun) {
      return parseTiceRunSeconds(text);
    }
    final t = text.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  String _rawText(double? value) {
    if (value == null) return '';
    if (widget.kind == TiceItemKind.enduranceRun) {
      return formatTiceRunSeconds(value);
    }
    return ticeNumberText(value);
  }

  String _scoreText(double? value) =>
      value == null ? '' : ticeNumberText(value);

  void _onRawChanged() {
    if (_syncing) return;
    final raw = _parseRaw(_rawCtrl.text);
    if (raw == null) {
      // 输入到一半（如「3:」）→ 只记住「暂无值」，不硬改另一个框。
      setState(() => _raw = null);
      return;
    }
    final score = _scoreForRaw(raw);
    _syncing = true;
    if (score != null) _scoreCtrl.text = _scoreText(score);
    _syncing = false;
    setState(() {
      _raw = raw;
      _score = score;
    });
  }

  void _onScoreChanged() {
    if (_syncing) return;
    final text = _scoreCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _score = null);
      return;
    }
    final score = double.tryParse(text.replaceAll(',', '.'));
    if (score == null) {
      setState(() => _score = null);
      return;
    }
    final clamped = score.clamp(0.0, 100.0);
    final raw = _rawForScore(clamped);
    _syncing = true;
    if (raw != null) _rawCtrl.text = _rawText(raw);
    _syncing = false;
    setState(() {
      _score = clamped;
      _raw = raw;
    });
  }

  List<TiceAxisSegment> get _segments {
    if (_isBmi) return ticeBmiSegments(widget.sex);
    return _standard?.segments ?? const [];
  }

  double? get _marker {
    final raw = _raw;
    if (raw == null) return null;
    if (_isBmi) return ticeBmiFraction(raw);
    return _standard?.fractionOfValue(raw);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasEstimate = widget.initial != null && !widget.initial!.isEmpty;
    final canSave = _score != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '估分只是本地试算，不动平台成绩。两个框改哪个都行，另一个会跟着变'
            '（按${widget.sex.label}生 · ${widget.level.label}标准）。',
            style: TextStyle(fontSize: 11.5, color: scheme.outline, height: 1.35),
          ),
          const SizedBox(height: 14),
          TiceBandAxis(segments: _segments, marker: _marker, height: 18),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  key: const Key('ticeEstimateRawField'),
                  controller: _rawCtrl,
                  label: '原始成绩',
                  suffix: _unit,
                  hint: widget.kind == TiceItemKind.enduranceRun
                      ? '如 3:47'
                      : null,
                  keyboardType: widget.kind == TiceItemKind.enduranceRun
                      ? TextInputType.text
                      : const TextInputType.numberWithOptions(decimal: true),
                  formatters: widget.kind == TiceItemKind.enduranceRun
                      ? [FilteringTextInputFormatter.allow(RegExp("[0-9:.'\"]"))]
                      : [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  key: const Key('ticeEstimateScoreField'),
                  controller: _scoreCtrl,
                  label: '单项得分',
                  suffix: '分',
                  hint: null,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  formatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  _hintText(),
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.outline,
                    height: 1.35,
                  ),
                ),
              ),
              // 对照国标完整表（自绘，不是图片）
              TextButton(
                key: const Key('ticeEstimateStandardTable'),
                onPressed: () => showTiceStandardSheet(
                  context,
                  sex: widget.sex,
                  level: widget.level,
                  initialKind: widget.kind,
                  scores: {widget.kind: _score},
                  raws: {widget.kind: _raw},
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('标准表', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (hasEstimate)
                TextButton(
                  key: const Key('ticeEstimateClear'),
                  onPressed: () => Navigator.of(
                    context,
                  ).pop(const TiceEstimateSheetResult.cleared()),
                  child: const Text('清除估分'),
                ),
              const Spacer(),
              TextButton(
                key: const Key('ticeEstimateCancel'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('ticeEstimateSave'),
                onPressed: canSave
                    ? () => Navigator.of(context).pop(
                        TiceEstimateSheetResult.saved(
                          TiceEstimate(raw: _raw, score: _score),
                        ),
                      )
                    : null,
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _hintText() {
    final raw = _raw;
    final score = _score;
    if (score == null) return '填一个成绩或分数即可';
    final grade = ticeGradeText(score);
    final rawText = raw == null ? '' : '成绩 ${_rawText(raw)}$_unit → ';
    return '$rawText${ticeNumberText(score)} 分（$grade）';
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String suffix,
    required String? hint,
    required TextInputType keyboardType,
    required List<TextInputFormatter> formatters,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: scheme.outline)),
        const SizedBox(height: 4),
        TextField(
          key: key,
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: formatters,
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            suffixText: suffix,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
          ),
          style: const TextStyle(fontSize: 13.5),
        ),
      ],
    );
  }
}
