/// 材料库列表的**分组口径 = 按二级分类（材料类型）**（用户 2026-09-18 九轮）。
///
/// 用户原话：「我希望材料库条目显示不要按综测分类，而是直接按二级分类分类，
/// 比如学科竞赛这样的」——分组键从「五育」（`ZcTypeSpec.dim`：德育 / 智育 /
/// 体育 / 美育 / 劳育，综测口径）换成**材料类型**（`ZcTypeSpec.label`：
/// 学科竞赛获奖 / 论文 · 专利 / 外语水平 …），也就是录入时「材料类型」那一项。
///
/// 口径（改动前先读）：
/// - **组顺序 = [zcTypeSpecs] 的注册顺序**（即「新增材料」下拉顺序，按综测规则表号排：
///   智育 → 德育 → 体育 → 美育 → 劳育），**不按数量排** —— 顺序恒定，新录一条材料
///   不会让整页分组跳动；
/// - **空组不占位**：没有材料的类型不出现在列表里；
/// - 组内按 [ZcMaterial.dateIso] 倒序（新的在前），同日再按 [ZcMaterial.id] 定序
///   （`List.sort` 不稳定，不给兜底键时同日的相对顺序在两次渲染之间可能不同）；
/// - **每条材料恰好落进一个组**：`typeId` 必来自 [zcTypeSpecs]（见 [ZcMaterial.spec]），
///   所以这里只按类型名匹配、不需要「未归类」兜底组 —— 但这条不变式有守卫
///   （`test/materials_grouping_test.dart`：输出条数之和 == 输入条数），别静默丢行。
///
/// 材料库主页、CLI 与 AI 助手共用，调用侧不要再按 `dim` 分一遍。
///
/// ⚠ 2026-11-03 从材料库的 domain 搬到综测的 domain：AI 助手（`life_tools.dart`）
/// 早就 import 它来列材料，而材料库又要 import `ai` 做识图 → 两边一闭环就多出一条
/// `ai ⇄ materials` 双向依赖。分组只依赖 `ZcMaterial` + `zcTypeSpecs`，本来就属于
/// 这个领域；搬过来后 **ai → zongce、materials → zongce** 各走各的，环消失。
library;

import 'zc_catalog.dart';
import 'zc_models.dart';

/// 一个二级分类分组：类型规格 + 该类型下的材料（已按时间倒序）。
class MaterialGroup {
  const MaterialGroup({required this.spec, required this.materials});

  final ZcTypeSpec spec;
  final List<ZcMaterial> materials;

  ZcTypeId get typeId => spec.id;

  /// 分组标题文案 = 二级分类名（如「学科竞赛获奖」）。
  String get label => spec.label;

  int get count => materials.length;
}

/// AI 材料清单的年份是材料日期的自然年，类型关键词也匹配材料显示名。
List<ZcMaterial> filterMaterials(List<ZcMaterial> materials, {String? type, int? year}) => [
  for (final m in materials)
    if ((type == null || m.displayName.contains(type) || m.spec.label.contains(type)) &&
        (year == null || m.date?.year == year)) m,
];

/// 按二级分类分组（唯一实现）。
List<MaterialGroup> groupMaterialsByType(List<ZcMaterial> materials) {
  final groups = <MaterialGroup>[];
  for (final spec in zcTypeSpecs) {
    final list = <ZcMaterial>[
      for (final m in materials)
        if (m.typeId == spec.id) m,
    ];
    if (list.isEmpty) continue;
    list.sort((a, b) {
      final byDate = b.dateIso.compareTo(a.dateIso);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
    groups.add(MaterialGroup(spec: spec, materials: List.unmodifiable(list)));
  }
  return groups;
}
