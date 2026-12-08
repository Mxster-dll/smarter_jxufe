/// 国家学生体质健康标准（2014 年修订）· 大学单项评分表（纯 Dart，无 Flutter 依赖）。
///
/// **数值来源 = 学校自己发布的四张表**（`assets/campus_wiki/content/体测-DpPubX.md`
/// 引用的图片，逐档录入，不是凭记忆写的）：
/// - 表 1-1 / 1-2 体重指数（BMI）单项评分表（男 / 女）；
/// - 《国家学生体质健康标准》大学男生 / 女生体质标准（6 个项目 ×
///   大一大二 / 大三大四两列 × 20 个得分档）；
/// - 单项指标权重表（BMI 15 / 肺活量 15 / 50 米 20 / 坐位体前屈 10 /
///   立定跳远 10 / 引体向上或仰卧起坐 10 / 耐力跑 20）。
///
/// **自校验**：拿真实抓包（男生 2025 学年）反推 ——
/// `80×.15 + 80×.15 + 74×.20 + 62×.10 + 0×.10 + 78×.20 + 72×.10 = 67.8`，
/// 与接口返回的 `totalScore` 完全一致 → 表值与权重都没抄错。
///
/// ⚠ **BMI 不是递增的**（用户 2026-11-07：「bmi 不像其他科目是递增的，bmi 是中间
/// 满分，两端不是」）：正常 100 分夹在中间，低体重 / 超重各 80 分、肥胖 60 分，
/// 所以它走 [ticeBmiBands] 的**区间带**，不能用 [_valuesFor] 那套单调档位。
library;

/// 性别（表里只有男 / 女两套）。
enum TiceSex {
  male('男'),
  female('女');

  const TiceSex(this.label);

  final String label;

  /// 解析接口的 `stuSex` / 学籍的「性别」；认不出返回 null。
  static TiceSex? parse(Object? raw) {
    final t = '${raw ?? ''}'.trim();
    if (t.isEmpty) return null;
    if (t.startsWith('男') || t == 'M' || t == 'm' || t == '1') return TiceSex.male;
    if (t.startsWith('女') || t == 'F' || t == 'f' || t == '2') {
      return TiceSex.female;
    }
    return null;
  }
}

/// 年级段：标准表按「大一大二 / 大三大四」两列给值。
enum TiceYearLevel {
  lower('大一大二'),
  upper('大三大四');

  const TiceYearLevel(this.label);

  final String label;

  /// 第 [grade] 学年（1 = 大一）落在哪一列。
  static TiceYearLevel ofGrade(int grade) =>
      grade <= 2 ? TiceYearLevel.lower : TiceYearLevel.upper;
}

/// 七个测试项目（代码 = 赛康接口 `Result` 里的键名）。
enum TiceItemKind {
  bmi('whScore', '身高体重'),
  vitalCapacity('FHLScore', '肺活量'),
  sprint50('RUN50Score', '50 米跑'),
  sitReach('ZWTScore', '坐位体前屈'),
  standingJump('LDTScore', '立定跳远'),
  pullUpSitUp('YTYWScore', '引体向上'),
  enduranceRun('RUNScore', '耐力跑');

  const TiceItemKind(this.code, this.name);

  /// 接口返回的项目代码。
  final String code;

  /// 通用项目名（引体向上 / 仰卧起坐、1000 / 800 米按性别换名，见 [labelFor]）。
  final String name;

  /// 该项在总分里的权重（百分数）。
  ///
  /// 7 项合计 100 —— 守卫 `test/tice_standard_test.dart` 逐个断言。
  int get weightPercent => switch (this) {
    TiceItemKind.bmi => 15,
    TiceItemKind.vitalCapacity => 15,
    TiceItemKind.sprint50 => 20,
    TiceItemKind.sitReach => 10,
    TiceItemKind.standingJump => 10,
    TiceItemKind.pullUpSitUp => 10,
    TiceItemKind.enduranceRun => 20,
  };

  /// 按性别取项目名（男性第 7 项是引体向上、女性是仰卧起坐）。
  String labelFor(TiceSex sex) => switch (this) {
    TiceItemKind.pullUpSitUp => sex == TiceSex.female ? '仰卧起坐' : '引体向上',
    TiceItemKind.enduranceRun => sex == TiceSex.female ? '800 米跑' : '1000 米跑',
    _ => name,
  };

  /// 原始成绩的单位（耐力跑按「分·秒」显示）。
  String unitFor(TiceSex sex) => switch (this) {
    TiceItemKind.bmi => 'BMI',
    TiceItemKind.vitalCapacity => '毫升',
    TiceItemKind.sprint50 => '秒',
    TiceItemKind.sitReach => '厘米',
    TiceItemKind.standingJump => '厘米',
    TiceItemKind.pullUpSitUp => '次',
    TiceItemKind.enduranceRun => '分·秒',
  };

  /// 越低越好的项目：50 米跑、耐力跑（值越小分越高）。
  bool get lowerIsBetter =>
      this == TiceItemKind.sprint50 || this == TiceItemKind.enduranceRun;
}

/// 把接口给的代码（必要时按名称兜底）归到 [TiceItemKind]。
///
/// 女生第 7 项的真实键名实测未覆盖（文档推测 `YQWScore` 一类），所以
/// **代码认不出时一律看名称**：含「引体 / 仰卧」即第 7 项。
TiceItemKind? ticeItemKindOf({String code = '', String name = ''}) {
  switch (code.trim()) {
    case 'whScore':
      return TiceItemKind.bmi;
    case 'FHLScore':
      return TiceItemKind.vitalCapacity;
    case 'RUN50Score':
      return TiceItemKind.sprint50;
    case 'ZWTScore':
      return TiceItemKind.sitReach;
    case 'LDTScore':
      return TiceItemKind.standingJump;
    case 'YTYWScore':
    case 'YQWScore':
      return TiceItemKind.pullUpSitUp;
    case 'RUNScore':
      return TiceItemKind.enduranceRun;
  }
  final n = name.trim();
  if (n.isEmpty) return null;
  if (n.contains('仰卧') || n.contains('引体')) return TiceItemKind.pullUpSitUp;
  if (n.contains('耐力') || n.contains('800') || n.contains('1000')) {
    return TiceItemKind.enduranceRun;
  }
  if (n.contains('身高') || n.contains('体重') || n.contains('BMI')) {
    return TiceItemKind.bmi;
  }
  if (n.contains('肺活量')) return TiceItemKind.vitalCapacity;
  if (n.contains('50')) return TiceItemKind.sprint50;
  if (n.contains('体前屈')) return TiceItemKind.sitReach;
  if (n.contains('立定跳远')) return TiceItemKind.standingJump;
  return null;
}

/// 一个得分档：达到 [value] 即得 [score] 分。
///
/// 方向由 [TiceItemStandard.lowerIsBetter] 决定：
/// - 越高越好 → 成绩 `>= value` 得该档分；
/// - 越低越好 → 成绩 `<= value` 得该档分。
class TiceBand {
  const TiceBand({required this.score, required this.value});

  final double score;
  final double value;
}

/// 轴上一段（[from] / [to] 是 0~1 的横向位置，**左端 = 最差**）。
class TiceAxisSegment {
  const TiceAxisSegment({
    required this.from,
    required this.to,
    required this.score,
  });

  final double from;
  final double to;
  final double score;

  double get span => to - from;
}

/// 单项标准表（某一性别 × 某一年级段）。
class TiceItemStandard {
  const TiceItemStandard({
    required this.kind,
    required this.sex,
    required this.level,
    required this.bands,
    required this.lowerIsBetter,
  });

  final TiceItemKind kind;
  final TiceSex sex;
  final TiceYearLevel level;

  /// 得分档，**按得分从高到低**（第一个是满分档）。
  final List<TiceBand> bands;

  final bool lowerIsBetter;

  String get label => kind.labelFor(sex);

  String get unit => kind.unitFor(sex);

  /// 原始成绩 → 单项得分；比最低档还差 → 0（接口对「体前屈 -2.1」也是给 0）。
  double scoreForValue(double raw) {
    if (bands.isEmpty) return 0;
    for (final band in bands) {
      final hit = lowerIsBetter
          ? raw <= band.value + _eps
          : raw >= band.value - _eps;
      if (hit) return band.score;
    }
    return 0;
  }

  /// 单项得分 → 代表原始值（正好落在某档 = 该档阈值；档与档之间 = 线性插值）。
  ///
  /// 用于估分弹层「改分数 → 反推成绩」那一半。低于最低档时给最低档阈值。
  double rawForScore(double score) {
    if (bands.isEmpty) return 0;
    final top = bands.first.score;
    final bottom = bands.last.score;
    if (score >= top) return bands.first.value;
    if (score <= bottom) return bands.last.value;
    for (var i = 0; i < bands.length - 1; i++) {
      final hi = bands[i];
      final lo = bands[i + 1];
      if (score >= lo.score) {
        if (score >= hi.score) return hi.value;
        final t = (score - lo.score) / (hi.score - lo.score);
        return lo.value + (hi.value - lo.value) * t;
      }
    }
    return bands.last.value;
  }

  /// 轴分段：**左端最差、右端最好**，每段宽度 = 该档覆盖的成绩区间。
  ///
  /// 满分档在成绩轴上是不封顶的，所以往「更好」那一侧多延一档的宽度，
  /// 否则满分档会退化成零宽、看不见。
  List<TiceAxisSegment> get segments {
    final n = bands.length;
    if (n == 0) return const [];
    final values = _axisFractions();
    final out = <TiceAxisSegment>[];
    for (var i = n - 1; i >= 1; i--) {
      out.add(
        TiceAxisSegment(
          from: values[i],
          to: values[i - 1],
          score: bands[i].score,
        ),
      );
    }
    out.add(
      TiceAxisSegment(from: values.first, to: 1, score: bands.first.score),
    );
    return out;
  }

  /// 某个原始成绩在轴上的横向位置（0 = 最差端，1 = 最好端）。
  double fractionOfValue(double raw) {
    final worst = bands.last.value;
    final bestEdge = _bestEdge();
    if (worst == bestEdge) return 0;
    return ((raw - worst) / (bestEdge - worst)).clamp(0.0, 1.0);
  }

  /// 满分档往外延一格后的「更好端」成绩值。
  ///
  /// 方向由数据自己决定：越高越好时 `2×best − second` 比 best 更大；
  /// 越低越好时（如 50 米 6.7 / 6.8）它比 best 更小 —— 同一个式子在两种
  /// 方向上都往「更好」那一侧延，别写成 `second − best`（那样会缩到内侧，
  /// 满分档反而变成零宽）。
  double _bestEdge() {
    if (bands.length < 2) return bands.first.value;
    return 2 * bands.first.value - bands[1].value;
  }

  List<double> _axisFractions() {
    final worst = bands.last.value;
    final bestEdge = _bestEdge();
    final denom = bestEdge - worst;
    if (denom == 0) return [for (final _ in bands) 0.0];
    return [
      for (final band in bands)
        ((band.value - worst) / denom).clamp(0.0, 1.0),
    ];
  }
}

/// BMI 的一个区间档（[from] 含、[to] 不含；最后一档两端都含）。
class TiceBmiBand {
  const TiceBmiBand({
    required this.score,
    required this.from,
    required this.to,
    required this.label,
    required this.range,
  });

  final double score;
  final double from;
  final double to;
  final String label;

  /// 原始表里那一格怎么写（`≤17.8` / `17.9~23.9` / `≥28.0`）。
  ///
  /// 与 [from] / [to] 分开：轴上的区间是被两端夹住画出来的（14~32），
  /// 但表里写的是**开区间**的原文，两者不能互相推导。
  final String range;
}

/// BMI 轴的下界（低于此值一律按最外侧显示）。
const double kTiceBmiAxisMin = 14;

/// BMI 轴的上界。
const double kTiceBmiAxisMax = 32;

/// BMI 四档（**中间满分、两端不是**）。
///
/// 男生：低体重 ≤17.8 / 正常 17.9~23.9 / 超重 24.0~27.9 / 肥胖 ≥28.0；
/// 女生低体重 / 正常的分界是 17.1 / 17.2（其余相同）。
List<TiceBmiBand> ticeBmiBands(TiceSex sex) {
  final normalFrom = sex == TiceSex.male ? 17.9 : 17.2;
  final lowTo = sex == TiceSex.male ? '≤17.8' : '≤17.1';
  return [
    TiceBmiBand(
      score: 80,
      from: kTiceBmiAxisMin,
      to: normalFrom,
      label: '低体重',
      range: lowTo,
    ),
    TiceBmiBand(
      score: 100,
      from: normalFrom,
      to: 24.0,
      label: '正常',
      range: '${ticeNumberText(normalFrom)}~23.9',
    ),
    const TiceBmiBand(
      score: 80,
      from: 24.0,
      to: 28.0,
      label: '超重',
      range: '24.0~27.9',
    ),
    TiceBmiBand(
      score: 60,
      from: 28.0,
      to: kTiceBmiAxisMax,
      label: '肥胖',
      range: '≥28.0',
    ),
  ];
}

/// BMI 数值 → 单项得分（0~100 之外的输入按最外侧档算）。
double ticeBmiScore(TiceSex sex, double bmi) {
  final bands = ticeBmiBands(sex);
  if (bmi < bands.first.to) return bands.first.score;
  for (final band in bands) {
    if (bmi >= band.from && bmi < band.to) return band.score;
  }
  return bands.last.score;
}

/// BMI 得分 → 代表数值（估分弹层「改分数 → 反推 BMI」）。
///
/// 80 分同时对应「低体重」和「超重」两个不连通的区间，这里取**超重**
/// （24.0~27.9）的中点 —— 估分场景下这是更常见的落点。
double ticeBmiValueForScore(TiceSex sex, double score) {
  final normalFrom = sex == TiceSex.male ? 17.9 : 17.2;
  if (score >= 100) return (normalFrom + 24.0) / 2;
  if (score >= 80) return 26.0;
  return 28.0;
}

/// Bounds an explicitly entered estimate score, not an official test result.
double clampTiceEstimateScore(double score) => score.clamp(0.0, 100.0);

double? ticeEstimateScoreForRaw(
  TiceItemKind kind, TiceSex sex, TiceYearLevel level, double raw,
) => kind == TiceItemKind.bmi
    ? ticeBmiScore(sex, raw)
    : ticeItemStandardOf(kind, sex, level)?.scoreForValue(raw);

double? ticeEstimateRawForScore(
  TiceItemKind kind, TiceSex sex, TiceYearLevel level, double score,
) => kind == TiceItemKind.bmi
    ? ticeBmiValueForScore(sex, score)
    : ticeItemStandardOf(kind, sex, level)?.rawForScore(score);

/// BMI 轴分段（位置按 BMI 数值等距，颜色按各自得分档）。
List<TiceAxisSegment> ticeBmiSegments(TiceSex sex) {
  final bands = ticeBmiBands(sex);
  double frac(double v) =>
      ((v - kTiceBmiAxisMin) / (kTiceBmiAxisMax - kTiceBmiAxisMin))
          .clamp(0.0, 1.0);
  return [
    for (final band in bands)
      TiceAxisSegment(
        from: frac(band.from),
        to: band.to >= kTiceBmiAxisMax ? 1 : frac(band.to),
        score: band.score,
      ),
  ];
}

/// BMI 数值在轴上的位置。
double ticeBmiFraction(double bmi) =>
    ((bmi - kTiceBmiAxisMin) / (kTiceBmiAxisMax - kTiceBmiAxisMin))
        .clamp(0.0, 1.0);

/// 总分 → 等级文字（与接口 `totalClass` 同口径）。
String ticeGradeText(double score) {
  if (score >= 90) return '优秀';
  if (score >= 80) return '良好';
  if (score >= 60) return '及格';
  return '不及格';
}

/// 按权重把各项得分合成总分。
///
/// [scores] 不必凑满 7 项：只有部分项时按**已给项的权重归一**再折算成百分制
/// （估分时先填了两三项也能立刻看到「按这个水平大概多少分」）；
/// 凑满 7 项时分母正好 100，等于官方口径 `Σ(单项得分 × 权重)`。
double? ticeWeightedTotal(Map<TiceItemKind, double> scores) {
  var sum = 0.0;
  var weight = 0.0;
  for (final entry in scores.entries) {
    sum += entry.value * entry.key.weightPercent;
    weight += entry.key.weightPercent;
  }
  if (weight <= 0) return null;
  return sum / weight;
}

/// 单项表：按性别 + 年级段取；BMI 单列（见 [ticeBmiBands]），这里返回 null。
TiceItemStandard? ticeItemStandardOf(
  TiceItemKind kind,
  TiceSex sex,
  TiceYearLevel level,
) {
  if (kind == TiceItemKind.bmi) return null;
  final key = '${kind.name}|${sex.name}|${level.name}';
  final cached = _standardCache[key];
  if (cached != null) return cached;
  final values = _valuesFor(sex, level)[kind];
  if (values == null) return null;
  final scores = kind == TiceItemKind.pullUpSitUp && sex == TiceSex.male
      ? _kScoresPullUpMale
      : _kScores20;
  if (scores.length != values.length) return null;
  final standard = TiceItemStandard(
    kind: kind,
    sex: sex,
    level: level,
    lowerIsBetter: kind.lowerIsBetter,
    bands: [
      for (var i = 0; i < values.length; i++)
        TiceBand(score: scores[i].toDouble(), value: values[i]),
    ],
  );
  _standardCache[key] = standard;
  return standard;
}

final Map<String, TiceItemStandard> _standardCache = {};

/// 本人评分标准表的高亮行（不含表头，从零起算）。BMI 按原始值定位，
/// 其余项目按得分降序找第一条不高于当前得分的行；没有匹配时返回 null。
int? ticeStandardBandIndex(
  TiceItemKind kind,
  TiceSex sex,
  TiceYearLevel level, {
  required double? raw,
  required double? score,
}) {
  if (kind == TiceItemKind.bmi) {
    if (raw == null) return null;
    final bands = ticeBmiBands(sex);
    for (var i = 0; i < bands.length; i++) {
      final band = bands[i];
      if (raw >= band.from && (i == bands.length - 1 || raw < band.to)) {
        return i;
      }
    }
    return null;
  }
  if (score == null) return null;
  final bands = ticeItemStandardOf(kind, sex, level)?.bands;
  if (bands == null) return null;
  for (var i = 0; i < bands.length; i++) {
    if (bands[i].score <= score + _eps) return i;
  }
  return null;
}

const double _eps = 1e-9;

/// 通用 20 档得分（引体向上男生只有 15 档，见 [_kScoresPullUpMale]）。
const List<int> _kScores20 = [
  100, 95, 90, 85, 80, 78, 76, 74, 72, 70, 68, 66, 64, 62, 60, 50, 40, 30, 20,
  10,
];

/// 男生引体向上：15 个可得档（78 / 74 / 70 / 66 / 62 五档在总局表里是空的
/// —— 一次一个的整数次数跨不出那几档，实测图里就是空单元格）。
const List<int> _kScoresPullUpMale = [
  100, 95, 90, 85, 80, 76, 72, 68, 64, 60, 50, 40, 30, 20, 10,
];

/// 表值（与 [_kScores20] / [_kScoresPullUpMale] 一一对应，顺序同为得分从高到低）。
const Map<TiceItemKind, List<double>> _kMaleLower = {
  TiceItemKind.vitalCapacity: [
    5040, 4920, 4800, 4550, 4300, 4180, 4060, 3940, 3820, 3700,
    3580, 3460, 3340, 3220, 3100, 2940, 2780, 2620, 2460, 2300,
  ],
  TiceItemKind.sprint50: [
    6.7, 6.8, 6.9, 7.0, 7.1, 7.3, 7.5, 7.7, 7.9, 8.1,
    8.3, 8.5, 8.7, 8.9, 9.1, 9.3, 9.5, 9.7, 9.9, 10.1,
  ],
  TiceItemKind.sitReach: [
    24.9, 23.1, 21.3, 19.5, 17.7, 16.3, 14.9, 13.5, 12.1, 10.7,
    9.3, 7.9, 6.5, 5.1, 3.7, 2.7, 1.7, 0.7, -0.3, -1.3,
  ],
  TiceItemKind.standingJump: [
    273, 268, 263, 256, 248, 244, 240, 236, 232, 228,
    224, 220, 216, 212, 208, 203, 198, 193, 188, 183,
  ],
  TiceItemKind.pullUpSitUp: [
    19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5,
  ],
  TiceItemKind.enduranceRun: [
    197, 202, 207, 214, 222, 227, 232, 237, 242, 247,
    252, 257, 262, 267, 272, 292, 312, 332, 352, 372,
  ],
};

const Map<TiceItemKind, List<double>> _kMaleUpper = {
  TiceItemKind.vitalCapacity: [
    5140, 5020, 4900, 4650, 4400, 4280, 4160, 4040, 3920, 3800,
    3680, 3560, 3440, 3320, 3200, 3030, 2860, 2690, 2520, 2350,
  ],
  TiceItemKind.sprint50: [
    6.6, 6.7, 6.8, 6.9, 7.0, 7.2, 7.4, 7.6, 7.8, 8.0,
    8.2, 8.4, 8.6, 8.8, 9.0, 9.2, 9.4, 9.6, 9.8, 10.0,
  ],
  TiceItemKind.sitReach: [
    25.1, 23.3, 21.5, 19.9, 18.2, 16.8, 15.4, 14.0, 12.6, 11.2,
    9.8, 8.4, 7.0, 5.6, 4.2, 3.2, 2.2, 1.2, 0.2, -0.8,
  ],
  TiceItemKind.standingJump: [
    275, 270, 265, 258, 250, 246, 242, 238, 234, 230,
    226, 222, 218, 214, 210, 205, 200, 195, 190, 185,
  ],
  TiceItemKind.pullUpSitUp: [
    20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6,
  ],
  TiceItemKind.enduranceRun: [
    195, 200, 205, 212, 220, 225, 230, 235, 240, 245,
    250, 255, 260, 265, 270, 290, 310, 330, 350, 370,
  ],
};

const Map<TiceItemKind, List<double>> _kFemaleLower = {
  TiceItemKind.vitalCapacity: [
    3400, 3350, 3300, 3150, 3000, 2900, 2800, 2700, 2600, 2500,
    2400, 2300, 2200, 2100, 2000, 1960, 1920, 1880, 1840, 1800,
  ],
  TiceItemKind.sprint50: [
    7.5, 7.6, 7.7, 8.0, 8.3, 8.5, 8.7, 8.9, 9.1, 9.3,
    9.5, 9.7, 9.9, 10.1, 10.3, 10.5, 10.7, 10.9, 11.1, 11.3,
  ],
  TiceItemKind.sitReach: [
    25.8, 24.0, 22.2, 20.6, 19.0, 17.7, 16.4, 15.1, 13.8, 12.5,
    11.2, 9.9, 8.6, 7.3, 6.0, 5.2, 4.4, 3.6, 2.8, 2.0,
  ],
  TiceItemKind.standingJump: [
    207, 201, 195, 188, 181, 178, 175, 172, 169, 166,
    163, 160, 157, 154, 151, 146, 141, 136, 131, 126,
  ],
  TiceItemKind.pullUpSitUp: [
    56, 54, 52, 49, 46, 44, 42, 40, 38, 36,
    34, 32, 30, 28, 26, 24, 22, 20, 18, 16,
  ],
  TiceItemKind.enduranceRun: [
    198, 204, 210, 217, 224, 229, 234, 239, 244, 249,
    254, 259, 264, 269, 274, 284, 294, 304, 314, 324,
  ],
};

const Map<TiceItemKind, List<double>> _kFemaleUpper = {
  TiceItemKind.vitalCapacity: [
    3450, 3400, 3350, 3200, 3050, 2950, 2850, 2750, 2650, 2550,
    2450, 2350, 2250, 2150, 2050, 2010, 1970, 1930, 1890, 1850,
  ],
  TiceItemKind.sprint50: [
    7.4, 7.5, 7.6, 7.9, 8.2, 8.4, 8.6, 8.8, 9.0, 9.2,
    9.4, 9.6, 9.8, 10.0, 10.2, 10.4, 10.6, 10.8, 11.0, 11.2,
  ],
  TiceItemKind.sitReach: [
    26.3, 24.4, 22.4, 21.0, 19.5, 18.2, 16.9, 15.6, 14.3, 13.0,
    11.7, 10.4, 9.1, 7.8, 6.5, 5.7, 4.9, 4.1, 3.3, 2.5,
  ],
  TiceItemKind.standingJump: [
    208, 202, 196, 189, 182, 179, 176, 173, 170, 167,
    164, 161, 158, 155, 152, 147, 142, 137, 132, 127,
  ],
  TiceItemKind.pullUpSitUp: [
    57, 55, 53, 50, 47, 45, 43, 41, 39, 37,
    35, 33, 31, 29, 27, 25, 23, 21, 19, 17,
  ],
  TiceItemKind.enduranceRun: [
    196, 202, 208, 215, 222, 227, 232, 237, 242, 247,
    252, 257, 262, 267, 272, 282, 292, 302, 312, 322,
  ],
};

Map<TiceItemKind, List<double>> _valuesFor(TiceSex sex, TiceYearLevel level) {
  if (sex == TiceSex.male) {
    return level == TiceYearLevel.lower ? _kMaleLower : _kMaleUpper;
  }
  return level == TiceYearLevel.lower ? _kFemaleLower : _kFemaleUpper;
}

/// 耐力跑输入（`3:47` / `3'47"` / `227`）→ 秒。
double? parseTiceRunSeconds(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final m = RegExp(r'^(\d{1,2})\s*[:：\x27′]\s*(\d{1,2})').firstMatch(t);
  if (m != null) {
    final min = int.tryParse(m.group(1) ?? '');
    final sec = int.tryParse(m.group(2) ?? '');
    if (min == null || sec == null || sec >= 60) return null;
    return (min * 60 + sec).toDouble();
  }
  final digits = t.replaceAll(RegExp(r'[^\d.]'), '');
  final v = double.tryParse(digits);
  if (v == null || v <= 0) return null;
  return v;
}

/// 秒 → `3'47"`。
String formatTiceRunSeconds(double seconds) {
  final total = seconds.round();
  final min = total ~/ 60;
  final sec = total % 60;
  return "$min'${sec.toString().padLeft(2, '0')}\"";
}

/// 数值的紧凑写法：去掉无意义的小数位（`80` 而不是 `80.0`，`215.5` 照旧）。
String ticeNumberText(double value) {
  final fixed = value.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}
