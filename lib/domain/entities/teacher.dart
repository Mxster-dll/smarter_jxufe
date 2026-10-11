/// 教师实体 —— 「教师 / 学生 / 教室 / 课程」四类实体之二（2026-10-11 立）。
///
/// ## 现实：教师只有两个字段，而且**跨系统认不出**
///
/// 侦察结论（`reverse_engineering/公共查询接口.md` §5.1 实测）：
///
/// | 来源 | 给什么 | 缺什么 |
/// |---|---|---|
/// | 学生课表 `[1200600448]教师辰` | **工号** + 姓名 | 没有部门 |
/// | 教务公共查询选择器 | 另一套教师码（`101599`） | **不给某教师的部门**（`MsDepartment` 是另一个下拉） |
/// | 学习通 | **完全不给教师** | — |
///
/// ⚠ **「按课表工号去公共查询拉这个老师的课表」做不到**：两套码不是一回事，
/// 拿 `1200600448` 发给公共查询**恒空**（实测）。所以本实体**不做跨系统身份** ——
/// 姓名对齐只可能靠名字（`normalizePublicQueryName` + 别名表那套），
/// 而课表内部的聚合（同一个人在这张课表里的全部课）**靠工号就够了，零误判**。
///
/// 实体层「只放**有数据支撑**的字段、不造填不满的壳」——所以这里**只有 code + name**。
/// 部门 / 职称这类要另找数据源，找到了再加。
library;

/// 一位教师（工号 + 姓名）。
///
/// ⚠ **不变量**：三来源里教师名都不为空（课表解析器对认不出的第 7 列会回落成整段原文）。
/// 所以 [name] 非空是构造的前提；没有名字的教师不该被造成实体。
class Teacher {
  /// 工号（学生课表里的 `[1200600448]`）。
  ///
  /// **可空**：三处真实来源拿不到工号 ——
  /// ① 调课记录（`Reschedule.originTeacher` 只存了姓名，工号在那一层就丢了）；
  /// ② 用户自己手工加的课（补课 / 临时课，`reschedule_editor_sheet` 里是自由文本）；
  /// ③ 学习通（完全不给教师）。所以 `code == ''` 是常态，不是异常。
  final String code;

  /// 姓名。
  final String name;

  const Teacher({required this.code, required this.name});

  /// 是不是「只有名字、没有工号」。
  bool get isAnonymous => code.isEmpty && name.isNotEmpty;

  /// 能不能拿它去课表里**精确**聚合（有工号才行；没工号只能靠名字对齐）。
  bool get hasStableId => code.isNotEmpty;

  /// 值语义：**有工号就认工号**（同一张课表里同一个人恒同码）；
  /// 都没工号时退到**去空白的字面相等**。
  ///
  /// ⚠ 与 `ClassroomInfo` 同一套口径（见 `classroom.dart` 的值语义注释）：
  /// - **任何对象恒等于自身** —— 空码 + 空名也要 `a == a`，否则 `Set` / `contains` 会炸；
  /// - `a == b` ⇒ `a.hashCode == b.hashCode`。
  ///
  /// ⚠ **刻意不拿名字去「模糊认人」**：中文重名是常态（教务公共查询里教师 5567 条），
  /// 同名不等于同人。要跨来源认人得走别名表那种**用户登记**的路子
  /// （先例 = `lib/domain/entities/classroom_aliases.dart`），不在 `==` 里猜。
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Teacher) return false;
    if (code.isNotEmpty && other.code.isNotEmpty) return code == other.code;
    if (code.isEmpty && other.code.isEmpty) return name.trim() == other.name.trim();
    // 一边有码一边没码：**不相等**（没码的那边没有身份，不能替它认领）。
    return false;
  }

  @override
  int get hashCode => code.isNotEmpty ? code.hashCode : name.trim().hashCode;

  @override
  String toString() =>
      code.isEmpty ? 'Teacher($name)' : 'Teacher($code $name)';
}
