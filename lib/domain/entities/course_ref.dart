/// 课程**身份**（`{code, name}` + 归一键）—— 「教师 / 学生 / 教室 / 课程」四类实体之四
/// （2026-10-11 立）。
///
/// ## 为什么课程族与前三族**做法不同**
///
/// 教室 / 教师是「**同一件东西有 N 份定义**」→ 所以合一（`ClassroomInfo` / `Teacher`）。
/// 课程不是：它是「**同一个身份散在 N 个系统里，每个系统还各自带字段**」。
///
/// 侦察结论（2026-10-11）：
///
/// | 来源 | 身份 | 各自的额外字段 |
/// |---|---|---|
/// | 课表 `ScheduleEntry` | `courseCode` + `courseName` | 学时 / 修读性质 / 教材 / 选课状态 |
/// | 成绩 `Grade` | `courseCode` + `courseName` | `examType` / `gradePoint` / `notes`…（**13 个字段全是 String**） |
/// | 培养方案 `Course` | `code` + `name` | 四大类目 / 要求 / 性质 / 重要性 / 考核方式 |
/// | 通识课程库 `GeneralEducationCourse` | `code` + `extraCodes` + `name` | 模块 / 开课单位 / 学分文本 |
/// | 学习通 `ChaoxingCourse` | **只有 `courseId` + `name`** | `classId` / `cpi` |
///
/// ⇒ **统一身份、不统一形状**。把 `Grade` 的成绩单字段与 `GeCourse` 的交互态
/// （`dailyPercent` / `parts` / `finalScore`）硬塞进一个 `Course`，只会造出一个杂物间，
/// 并碾平各来源真实的领域差异 —— 那是本仓「认不出就不猜」要避免的伤害。
///
/// ## 码的实情：**四家共用一套码，只有学习通要名字**
///
/// `ge_curriculum.dart` 的注释与实现已经是这个口径：「取培养方案学分：**优先课程代码
/// 精确匹配，其次课程名**」。所以教务的课表 / 成绩 / 培养方案 / 通识库**四家是同一套
/// 12 位课程码**（如 `1003000011`），本件按码就能零误判地对齐；
/// **只有学习通**（`courseId`，与教务无关）必须退到名字 —— 那是 [matches] 的用武之地。
///
/// ⚠ **这与教师族正好相反**：教师是两套码、跨系统根本认不出（见 `teacher.dart`）；
/// 课程是四家共用一套码，只有一家要名字。别把两族的结论互相套用。
library;

/// 课程的**身份**：教务课程码 + 课程名。
///
/// 本件只装「身份」，**不装各来源的字段**（学时 / 成绩 / 类目 / 模块…）——
/// 那些留在各自的记录类型上（见文件头的说明）。
class CourseRef {
  /// 教务课程码（如 `1003000011`）。
  ///
  /// **可空**：三处真实来源没有它 —— ① 手工补课（`Reschedule.courseCode` 为空时
  /// 合成 `extra-<id>`）；② 学习通（只有 `courseId`，与教务无关）；
  /// ③ 成绩表偶有缺码的行。
  final String code;

  /// 课程名。
  final String name;

  const CourseRef({this.code = '', required this.name});

  /// 是不是「只有名字、没有教务码」。
  bool get isAnonymous => code.isEmpty && name.isNotEmpty;

  /// 能不能拿它按码**精确**对齐（有教务码才行）。
  bool get hasStableId => code.isNotEmpty;

  /// 归一键（课程口径，见 [normalizeCourseNameOf]）。
  String get key => normalizeCourseNameOf(name);

  /// 拆成 `(code, name)` 记录 —— **给那些签名收记录类型的既有 API 用**
  /// （如 `GeCurriculumIndex.creditsOf(({String code, String name}) ref)`）。
  ///
  /// ⚠ 为什么需要这个显式桥：**Dart 的记录类型不是结构化子类型** ——
  /// [CourseRef] 即使字段同名同型，**也不能**直接传给收 `({String code, String name})`
  /// 的参数（实测 `argument_type_not_assignable`）。别指望「形状一样就能传」。
  ({String code, String name}) get asRecord => (code: code, name: name);

  /// 两个身份是不是同一门课。
  ///
  /// 口径：**有教务码就认码**（四家共用一套码，零误判）→ 都没码才比归一键。
  ///
  /// ⚠ 与 `ClassroomInfo` 同一套写法，三条不变量都在：
  /// ① 任何对象恒等于自身（空码 + 空名也要成立，否则 `Set` / `contains` 会炸）；
  /// ② `a == b` ⇒ `a.hashCode == b.hashCode`；
  /// ③ **不做模糊匹配** —— 两个都没码且归一键不同就是不同。
  /// 「名字差不多算不算同一门」是 [matches] 的事（它明说自己是「猜」），不是 `==` 的事。
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CourseRef) return false;
    if (code.isNotEmpty && other.code.isNotEmpty) return code == other.code;
    if (code.isEmpty && other.code.isEmpty) {
      final mine = key;
      final theirs = other.key;
      if (mine.isNotEmpty && theirs.isNotEmpty) return mine == theirs;
      return name.trim() == other.name.trim();
    }
    // 一边有码一边没码：**不相等**（没码的那边没有身份，不能替它认领）。
    return false;
  }

  @override
  int get hashCode {
    if (code.isNotEmpty) return code.hashCode;
    final k = key;
    return k.isNotEmpty ? k.hashCode : name.trim().hashCode;
  }

  @override
  String toString() =>
      code.isEmpty ? 'CourseRef($name)' : 'CourseRef($code $name)';
}

/// 课程名归一（归一键的唯一实现）。
///
/// 由 `score_estimate/data/ge_chaoxing_works.dart` 的 `geNormalizeCourseName`
/// **原文搬来**（口径一个字没改）—— 那是本仓对「课程名能有多少种写法」踩得最透的一份：
///
/// - 小写 + **全角括号 / 方括号 / 冒号 / 各种连字符 / 间隔号 → 半角**；
/// - **去掉全部空白**；
/// - 剥掉**学期前缀**：`261学期 计算机组成原理` → `计算机组成原理`、
///   `253程序设计实训` → `程序设计实训`（两种写法都真实存在）。
///
/// ⚠ **这条归一比 `normalizePublicQueryName`（教室那套）严格**：那套只做
/// 「剥开头 `[码]` + 去空白 + 全角圆括号 + 小写」。课程名要额外认领
/// `【】` / `：` / `－` / `—` / `·` 与三位学期码，所以**不要**为了「合并成一份」
/// 就把它降级成教室那套 —— 会静默漏匹配（`ge_curriculum` 原来那套只做去空白+小写，
/// 就是弱的那个）。
String normalizeCourseNameOf(String raw) {
  var s = raw.trim().toLowerCase();
  s = s
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('【', '[')
      .replaceAll('】', ']')
      .replaceAll('：', ':')
      .replaceAll('－', '-')
      .replaceAll('—', '-')
      .replaceAll('·', '');
  s = s.replaceAll(RegExp(r'\s+'), '');
  s = s.replaceAll(RegExp(r'^\d{3}学期'), '');
  s = s.replaceAll(RegExp(r'^\d{3}(?=[^\d]|$)'), '');
  return s;
}

/// 两个课程名**是不是同一门课** —— 分三档，**档档都明说自己在做什么**。
///
/// 1. **归一键全等** → `Match.exact`；
/// 2. **互相包含** → `Match.fuzzy`（`线性代数` ↔ `线性代数(工)`，
///    这是本仓长期在用的口径，见 `ge_chaoxing_works.dart`）；
/// 3. **都对不上** → `Match.none` —— 调用方**应当如实说「认不出」，不许猜**
///    （成绩 / 培养方案那两处「认不出就不猜」的纪律是同一条）。
enum CourseNameMatch {
  /// 归一后全等：可以当真。
  exact,

  /// 互相包含：**是猜**，调用方要把它当「可能」而不是「就是」。
  fuzzy,

  /// 认不出。
  none,
}

/// 按[归一后]课程名判匹配档（纯函数，不碰 IO）。
///
/// ⚠ **返回 [CourseNameMatch.fuzzy] 不代表「就是同一门」** —— 调用方若要做
/// 不可逆的事（写库 / 合并记录），应该只认 [CourseNameMatch.exact]，
/// 或者把 fuzzy 摆到界面上让用户确认（先例 = 教室别名表的登记制）。
CourseNameMatch matchCourseName(String a, String b) {
  final ka = normalizeCourseNameOf(a);
  final kb = normalizeCourseNameOf(b);
  if (ka.isEmpty || kb.isEmpty) return CourseNameMatch.none;
  if (ka == kb) return CourseNameMatch.exact;
  if (ka.contains(kb) || kb.contains(ka)) return CourseNameMatch.fuzzy;
  return CourseNameMatch.none;
}
