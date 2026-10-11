/// 教室实体 —— 「教师 / 学生 / 教室 / 课程」四类实体之一（2026-10-11 立）。
///
/// ## 为什么住在 `lib/domain/`
///
/// 仓库里跨模块共用的东西原先只有两处落脚：`lib/core/`（机制：cookie 罐、dio 工厂、
/// 窗口 chrome）与 `lib/design/`（视觉）。**没有一处是「学校的业务概念」** ——
/// 而教室、教师、课程、学生正是这类。所以新开 `lib/domain/`：**只放纯模型与纯逻辑**，
/// 取数（`Dio` / JSESSIONID / provider）一律留在 `features/*/data/`。
///
/// ## 本次搬运的范围（2026-10-11 · 用户原话「做起来吧」）
///
/// 原文 = `lib/features/ims/public_query/domain/classroom_free.dart`（870 行）。
/// 搬进实体层的只有**身份与静态属性**这一块：
///
/// | 搬进来 | 留在 public_query |
/// |---|---|
/// | [ClassroomInfo]（身份 + 容量 + 类型） | `classroomOccupanciesOf`（要 `PublicTimetable`，是取数编排） |
/// | [normalizePublicQueryName]（归一键） | `freeClassroomsAt` / `roomFreeWindows`（找空教室的算法） |
/// | [parseClassroomName] / [parseClassroomInfo] / [parseClassroomInfos] | `classroomPeriodSegments` 等纯页面口径 |
///
/// **占用不进实体**（用户 2026-10-11 拍板）：占用是独立对象
/// （`lib/domain/entities/classroom_occupancy.dart` 的 `ClassroomOccupancy`），
/// 实体当它的外键。理由：教室在**三个来源**里出现，其中课表只给一个名字 ——
/// 若占用长在实体上，同一个类型就会「一半有值一半空」。
///
/// ## 三个来源与「同一间教室的多个名字」
///
/// | 来源 | 长什么样 |
/// |---|---|
/// | 学生课表 `ClassTime.classroom` | `蛟三教3101`（裸串，**没有教室码**） |
/// | 教务教室下拉 `MsSchoolArea_LF_JS` | `蛟三教3101[40][一般教室]` → 码 `1000752` + 容量 40 + 类型 |
/// | 教室课表报表 | 描述块 `教室：蛟三教3101` + `楼房` / `教室类型` 字段 |
///
/// 三者的对齐靠 [ClassroomInfo.matchKey]（归一键）+ 两级回落（全等 → 互相包含，
/// 见 `public_query/domain/classroom_free.dart` 的 `classroomInfoNamed`）。
/// **下一轮**才做「别名表 + 用户登记一次就记住」（本轮用户已拍板：只做内存别名、不落盘）。
///
/// ⚠ **类名 `ClassroomInfo` 是刻意保留的旧名**（用户 2026-10-11 口径：「这一轮不改名」，
/// 理由 = 本轮验收是「不换消费方、行为零变化」，混进改名会污染验收判断）。
/// 四族实体齐活后应统一改成 `Classroom`（`Teacher` / `Course` / `Student` 都不带 `Info` 后缀）。
library;

/// 教室类型/名称里带这些词的不是**实体教室**：教务把「线上教学」「不排教室」
/// 这类虚拟条目也塞进了教室清单（实测麦庐园 405 条里就有「线上教学 1000 座 ·
/// 不排教室」）。「找空闲教室」里直接跳过，免得推荐一间上不了的「教室」。
const List<String> kNonPhysicalClassroomKinds = ['不排教室', '线上教学'];

/// 是不是可以真的去上课的教室（见 [kNonPhysicalClassroomKinds]）。
bool isPhysicalClassroom(ClassroomInfo info) => !kNonPhysicalClassroomKinds.any(
  (k) => info.kind.contains(k) || info.name.contains(k),
);

/// 名称归一化（**归一键的唯一实现**）：剥掉开头的 `[码]` 前缀、去掉**全部空白**、
/// 全角括号转半角、转小写。
///
/// 教务名称带字间空格（如「本 科 生」）与全角括号，学籍侧也可能有尾随空格。
///
/// ⚠ **定义在实体层、名字却带着「公共查询」**：原文住在
/// `public_query/domain/public_query_defaults.dart`，本次随实体搬过来，那个文件改为
/// `export` 本文件（既有 import 一处不改）。名字收窄的问题（它其实服务课表 / 报表 /
/// 下拉三个来源）留到下一轮连同课程那一路一起收口 —— 本轮不动它，以免与
/// `geNormalizeCourseName` 的合并（两者互为超集的一部分）混在一起。
String normalizePublicQueryName(String value) => value
    .replaceFirst(RegExp(r'^\s*\[[^\]]*\]'), '')
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .toLowerCase();

/// 教室名称里的元信息：`蛟三教3101[40][一般教室]` → 名称 / 容量 / 类型。
///
/// 教务下拉（`MsSchoolArea_LF_JS`）给的就是这个格式；缺段（如只有 `[一般教室]`）
/// 也要能解析，`[` 之后按顺序认「纯数字 = 容量、其余 = 类型」。
({String name, int capacity, String kind}) parseClassroomName(String raw) {
  final trimmed = raw.trim();
  final start = trimmed.indexOf('[');
  if (start <= 0) return (name: trimmed, capacity: 0, kind: '');
  final name = trimmed.substring(0, start).trim();
  final groups = RegExp(
    r'\[([^\]]*)\]',
  ).allMatches(trimmed.substring(start)).map((m) => m.group(1)!.trim());
  var capacity = 0;
  final kinds = <String>[];
  for (final g in groups) {
    if (g.isEmpty) continue;
    final digits = g.replaceAll(RegExp(r'[^0-9]'), '');
    final n = digits.isEmpty ? null : int.tryParse(digits);
    if (capacity == 0 && n != null && n > 0) {
      capacity = n;
    } else {
      kinds.add(g);
    }
  }
  return (name: name, capacity: capacity, kind: kinds.join(' · '));
}

/// 一间教室的静态信息（身份 + 容量 + 类型）。
///
/// 教室名当主名、容量与类型是从名字里解析出来的元信息；[code] 可空 ——
/// 从学生课表来的教室**天然没有教室码**（课表只给名字）。
class ClassroomInfo {
  /// 教室码（教务内部 id，如 `1000752`）；课表来源为空。
  final String code;

  /// 教室名（三来源统一以名字为主名）。
  final String name;

  /// 容量（`[40]`）；解析不到 = 0（界面不显示）。
  final int capacity;

  /// 教室类型（`[一般教室]`）；解析不到 = 空串。
  final String kind;

  const ClassroomInfo({
    required this.code,
    required this.name,
    this.capacity = 0,
    this.kind = '',
  });

  /// 与课表报表里的教室名对齐用的键（去空白、全角括号转半角、小写）。
  String get matchKey => normalizePublicQueryName(name);

  /// `蛟三教3101 · 40 座 · 一般教室`。
  String get label => [
    name,
    if (capacity > 0) '$capacity 座',
    if (kind.isNotEmpty) kind,
  ].join(' · ');

  /// 值语义：**先认教室码，没有码才退到归一键；两档都是全等**。
  ///
  /// 口径依据：三来源里课表只给名字（没有码），所以不能只比码，否则课表来的教室
  /// 谁也认不出；也不能只比名字，因为**同名不同教室**在跨校区时真实存在
  /// （楼房码与下拉名的命名不是一套）。两级都比，两条路都能落地。
  ///
  /// ⚠ **`==` 刻意不做「互相包含」**：归一键只剥**开头**的 `[码]` 前缀，
  /// 不剥尾巴的 `[69][公共实验室]`，所以「裸名 ↔ 带元信息的名」在 `==` 下**不相等** ——
  /// 那一档是 `classroomInfoNamed` 的第二级（互相包含），**不带进 `==`**。
  /// 分工：`==` 是**全等语义**（下一轮别名表的去重键就这么用），
  /// 「这间教室是哪一间」走 `classroomInfoNamed` 的两级回落。
  ///
  /// ⚠ 兜底：`matchKey` 也可能为空（名字里全是空白或 `[码]` 前缀）。
  /// 这时**退回去空白的字面相等** —— 两处都不能省：
  /// ① 不兜底则「空码 + 空归一键」的对象连自己都不等于自己（`a == a` 为 false，
  ///   `Set` / `contains` 立刻出错）；② 兜底时必须**去空白**，否则
  ///   `''` 与 `'   '`（都代表「没有名字」）会被判成两间教室。
  /// **不变量：任何对象恒等于自身，且 `a == b` ⇒ `a.hashCode == b.hashCode`。**
  ///
  /// ⚠ 为下一轮（别名表 / 登记制）准备：别名表的 upsert 与去重全建立在这个值语义上。
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ClassroomInfo) return false;
    if (code.isNotEmpty && other.code.isNotEmpty) return code == other.code;
    final mine = matchKey;
    final theirs = other.matchKey;
    if (mine.isNotEmpty && theirs.isNotEmpty) return mine == theirs;
    return name.trim() == other.name.trim();
  }

  @override
  int get hashCode => code.isNotEmpty
      ? code.hashCode
      : (matchKey.isNotEmpty ? matchKey.hashCode : name.trim().hashCode);

  @override
  String toString() => 'ClassroomInfo($code, $name)';
}

// ⚠ `parseClassroomInfo` / `parseClassroomInfos`（`PublicQueryOption` → 本类）
// **刻意留在 feature 侧**（`public_query/domain/classroom_free.dart`）：
// `PublicQueryOption` 是「教务下拉的接口形状」（`{code, name}` + `[码]` 前缀 +
// `displayName`），属于取数层，不是实体。实体只认「名字 + 码 + 容量 + 类型」。
