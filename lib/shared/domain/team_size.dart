/// 「团体赛 / 团队人数」的共用口径（**唯一实现**，别在各自的模型里再写一份）。
///
/// 用户 2026-10-11 拍板：竞赛这个概念在本仓有**两条互不相通的记录链** ——
/// `competition_award` 的 `CompetitionAwardRecord`（算**奖金**）与 `recommendation`
/// 的 `RecommendationBonusItem`（算**推免加分**）。两侧都要 `isTeam` + `teamSize`，
/// 而且**容错口径必须逐字一致**（旧数据缺字段、人数 0 / 负数 / 超大一律回落 1），
/// 所以两个值一起放这里。
///
/// ⚠ 资料库里**没有**「团体赛奖金按人数平分」「团体赛按几倍计」这类条款，原文对
/// 「团体」只有三句（r01a 第九条注（1）「个人或团队只分别奖励金额最高的 1 个…」、
/// 第九条注（3）「团队以表彰证书刊印的第一负责人为主」、r08a「加分方式」栏排名系数
/// **不分**个人 / 团队）。所以这两个值**一律手填**（材料库备注解析只做预填增强），
/// 别在这里发明自动识别规则。
library;

/// 团队人数下界（1 = 个人）。
const int kMinTeamSize = 1;

/// 团队人数上界：手填步进器到此为止；**超过一律按「认不出」回落 1**（不是夹到上界）。
const int kMaxTeamSize = 99;

/// 「团队人数」的**常用档位**（步进器旁边的一键选项）——唯一出处，别在页面里另写字面量。
///
/// 用户 2026-10-11：「我希望设置人数时给出一些常见选项，2、3、10人」——
/// 2 / 3 是校内最常见的小团队规模（越往后每多一人越少见），10 人量级是大团队。
/// 采用点 = `lib/shared/widgets/team_size_picker.dart` 的 `TeamSizePicker`
/// （材料库表单 / 竞赛奖励弹层 / 推免加分项弹层三处共用）。
const List<int> kCommonTeamSizes = [2, 3, 10];

/// 团队人数容错：缺字段 / 类型不对 / 0 / 负数 / 超大 → **一律回落 1**。
///
/// Hive 里改造前存下的记录没有 `isTeam` / `teamSize` 两个键（走 `null` 这条），
/// 这类旧记录必须等价于「非团体 / 1 人」且**不许崩、不许算出负奖金**。
int clampTeamSize(Object? raw) {
  final int? value;
  if (raw is int) {
    value = raw;
  } else if (raw is num) {
    value = raw.toInt();
  } else if (raw is String) {
    value = int.tryParse(raw.trim());
  } else {
    value = null;
  }
  if (value == null) return kMinTeamSize;
  if (value < kMinTeamSize || value > kMaxTeamSize) return kMinTeamSize;
  return value;
}
