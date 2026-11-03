/// 校内本科生荣誉目录（个人 / 集体）—— 材料库「荣誉称号」录入的候选来源。
///
/// 唯一出处 = 《江西财经大学本科生荣誉体系及奖学金评定管理办法》第六条
/// 「学生荣誉的类别及项目」（`assets/rules/text/r13a.md`，即规章制度页的 r13a）。
/// 用户 2026-10-12：「材料库-个人荣誉/团体荣誉可以直接给出若干待选项，参考我们的
/// 学校的文件《荣誉体系》」→ 把该条逐项落成候选：点选即回填材料名称，并按荣誉
/// 所属级别**预选**「级别 / 档位」（个人：国家级 10 分 / 校级 2 分…，见
/// `zcHonorPLevels`；集体：国家级 4 分 / 校级 1 分…，见 `zcHonorGLevels`）。
///
/// ⚠ 名称**照抄文件原文**（含「（标兵）」括注与书名式引号，只把原稿换行残留的空白
/// 去掉）—— 材料名要参与「材料库 → 推免加分项」的名称匹配
/// （`material_award_bridge.dart` 的 `_honorMatch`，按「完全相同 / 包含」三级优先），
/// 擅自改写会让自动带入失配。
///
/// 文件里没有逐项列出的是「（四）二级单位荣誉」：由各部门各学院设立、报学工部
/// （处）核定，**名称不固定** → 不硬编候选，走候选页底部「直接填写」，
/// 级别在表单里选「院级」即可。
library;

/// 一条校内荣誉。
class ZcHonorEntry {
  const ZcHonorEntry(
    this.name, {
    required this.group,
    required this.level,
    this.keywords = const [],
  });

  /// 荣誉名称（= 文件原文，选中后原样写入材料名称）。
  final String name;

  /// 候选页分组标题（`国家级 · 个人` / `校级 · 个人综合` / `校级 · 集体单项`…）。
  final String group;

  /// 该荣誉的级别 —— **必须**是 `zcHonorPLevels` / `zcHonorGLevels` 里的档位 label
  /// 原文（`国家级` / `校级` / `院级`…），否则预选不上（[zcHonorLevelIndex] 返回 null）。
  final String level;

  /// 搜索别名（简称 / 俗称 / 系列名；**不影响显示**，只让二级页搜得到）。
  final List<String> keywords;
}

/// 个人荣誉目录（第六条（一）国家级个人荣誉 +（二）校级个人荣誉）。
///
/// 顺序 = 文件顺序：国家级 → 校级个人综合 → 校级个人单项。
const List<ZcHonorEntry> zcHonorPersonalCatalog = [
  // ---- 国家级个人荣誉 ----
  ZcHonorEntry(
    '国家奖学金',
    group: '国家级 · 个人',
    level: '国家级',
    keywords: ['国奖'],
  ),
  ZcHonorEntry(
    '国家励志奖学金',
    group: '国家级 · 个人',
    level: '国家级',
    keywords: ['国励', '励志奖学金'],
  ),
  // ---- 校级个人综合荣誉 ----
  ZcHonorEntry(
    '信毅荣誉奖章（校长奖学金）',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['信毅', '校长奖学金', '信毅荣誉奖章'],
  ),
  ZcHonorEntry(
    '“映山红”学生党员先锋',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['映山红', '党员先锋', '映山红党员先锋'],
  ),
  ZcHonorEntry(
    '优秀学生（标兵）',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['三好学生', '优秀学生标兵', '优秀学生'],
  ),
  ZcHonorEntry(
    '优秀学生干部（标兵）',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['优干', '优秀学生干部标兵', '优秀学生干部'],
  ),
  ZcHonorEntry(
    '优秀团员',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['优秀共青团员'],
  ),
  ZcHonorEntry(
    '优秀团干（标兵）',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['团干', '优秀共青团干部', '优秀团干标兵'],
  ),
  ZcHonorEntry(
    '优秀毕业生',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['优秀毕业'],
  ),
  ZcHonorEntry(
    '第二课堂荣誉奖章',
    group: '校级 · 个人综合',
    level: '校级',
    keywords: ['第二课堂'],
  ),
  // ---- 校级个人单项荣誉：'信' 系列（信守之星）----
  ZcHonorEntry(
    '道德模范之星',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['信守之星', '信系列', '道德模范'],
  ),
  ZcHonorEntry(
    '最美团支部书记',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['团支书', '最美团支书'],
  ),
  // ---- 校级个人单项荣誉：'敏' 系列（敏学之星）----
  ZcHonorEntry(
    '学业之星',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['敏学之星', '敏系列'],
  ),
  ZcHonorEntry(
    '创美之星',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['敏学之星', '敏系列'],
  ),
  // ---- 校级个人单项荣誉：'廉' 系列（廉能之星）----
  ZcHonorEntry(
    '国防贡献奖',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['廉能之星', '廉系列', '应征入伍', '征兵'],
  ),
  ZcHonorEntry(
    '公益之星',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['廉能之星', '廉系列', '公益服务之星'],
  ),
  // ---- 校级个人单项荣誉：'毅' 系列（弘毅之星）----
  ZcHonorEntry(
    '体育之星',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['弘毅之星', '毅系列'],
  ),
  ZcHonorEntry(
    '“三下乡”社会实践先进个人',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['三下乡', '社会实践', '社会实践先进个人'],
  ),
  ZcHonorEntry(
    '自强之星（标兵）',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['弘毅之星', '毅系列', '自强之星标兵', '自强之星'],
  ),
  ZcHonorEntry(
    '勤工助学先进个人',
    group: '校级 · 个人单项',
    level: '校级',
    keywords: ['勤工俭学', '勤工助学'],
  ),
];

/// 集体荣誉目录（第六条（三）校级集体荣誉）。
///
/// 顺序 = 文件顺序：集体综合 → 集体单项。
const List<ZcHonorEntry> zcHonorCollectiveCatalog = [
  // ---- 校级集体综合荣誉 ----
  ZcHonorEntry(
    '先进班集体（标兵）',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['班集体', '先进班级', '优秀班集体'],
  ),
  ZcHonorEntry(
    '先进学生党支部',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['党支部'],
  ),
  ZcHonorEntry(
    '五四红旗团支部',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['红旗团支部', '五四红旗'],
  ),
  ZcHonorEntry(
    '优秀团支部',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['团支部'],
  ),
  ZcHonorEntry(
    '活跃团支部',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['团支部'],
  ),
  ZcHonorEntry(
    '优秀团小组',
    group: '校级 · 集体综合',
    level: '校级',
    keywords: ['团小组'],
  ),
  // ---- 校级集体单项荣誉 ----
  ZcHonorEntry(
    '“映山红”文明寝室（标兵）',
    group: '校级 · 集体单项',
    level: '校级',
    keywords: ['文明寝室', '映山红文明寝室', '寝室'],
  ),
  ZcHonorEntry(
    '“三下乡”社会实践优秀服务队',
    group: '校级 · 集体单项',
    level: '校级',
    keywords: ['三下乡', '社会实践', '优秀服务队'],
  ),
];

/// 级别 label → 档位索引（在给定档位表里找不到 → null，表单就不预选、交给用户）。
///
/// 表给的是 `List<(String label, double score)>`（`zcHonorPLevels` / `zcHonorGLevels`），
/// 索引与 `ZcTypeSpec.levels` 一一对应（`zc_catalog.dart` 按同一张表生成按钮文案）。
int? zcHonorLevelIndex(List<(String, double)> levels, String label) {
  for (var i = 0; i < levels.length; i++) {
    if (levels[i].$1 == label) return i;
  }
  return null;
}
