import 'package:smarter_jxufe/shared/domain/team_size.dart';

import 'zc_catalog.dart';
import 'zc_foreign.dart';
import 'zc_models.dart';
import 'zc_rules.dart';

/// Validation for saving a material, shared by the editor and headless writes.
String? zcMaterialEditIssue(ZcMaterial material, {bool malformedRank = false}) {
  final spec = material.spec;
  if (spec.needName && material.name.trim().isEmpty) return '请填写名称';
  // Certificate date and organization are optional even when shown in the editor.
  final date = material.dateIso;
  if (date.isNotEmpty &&
      (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
          !(DateTime.tryParse(date)?.toIso8601String().startsWith(date) ?? false))) {
    return '日期请填有效的 YYYY-MM-DD，或留空';
  }
  if (spec.needCat && !zcCatNames.containsKey(material.cat)) {
    return '比赛名称未识别出类别，请手动选择类别';
  }
  final score = material.manualScore;
  if (score != null && (!score.isFinite || score < 0)) {
    return '分数必须是非负有限数值';
  }
  if (spec.id == ZcTypeId.foreign && score == null) {
    final cert = zcForeignCertOf(material.name.trim());
    if (cert == null) return '请填写加分分值（目录外的其他证书，单项不高于 2 分）';
    if (cert.needsScore) {
      return '请填写原始成绩（如四级 489、雅思 6.5、托福 90、GRE 320）';
    }
  }
  if (spec.levels.isNotEmpty &&
      (material.level < 0 || material.level >= spec.levels.length)) {
    return '级别 / 档位超出范围';
  }
  if (!material.qty.isFinite || (spec.qtyLabel != null && material.qty < 1)) {
    return '请填写${spec.qtyLabel ?? '次数'}';
  }
  if (spec.opts.isNotEmpty && (material.opt < 0 || material.opt >= spec.opts.length)) {
    return '奖项 / 细分超出范围';
  }
  if (spec.id == ZcTypeId.contest) {
    if (material.isTeam == true && material.resolvedTeamSize <= kMinTeamSize) {
      return '团体赛请填写有效的团队人数';
    }
    if (malformedRank || (material.rank != null && material.resolvedRank == null)) {
      return '名次请填 1~$kMaxMaterialRank 的整数，或留空';
    }
  }
  return null;
}
