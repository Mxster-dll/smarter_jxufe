/// 「已修学分 vs 毕业要求」的推算口径 —— 毕业学分页的唯一算法。
///
/// 三条链路拼起来：
/// 1. **必修进度** = 本专业培养方案里 `requirement == 必修课` 的全部课程，
///    要求学分 = 这些课的学分之和，已修 = 成绩里匹配上的那些课的获得学分之和。
/// 2. **选修进度** = 教务「毕业学分要求」表（`DataTable.jsp?tableId=6033`）逐项算，
///    每一项自己去培养方案 / 通识课程库里找「哪些课能顶这一项」：
///    - `公共外语选修课` → 培养方案 `公共外语课` **且为选修**的课
///    - `学科开放选修课` → 培养方案 `学科开放课`
///    - `专业方向选修课` → 培养方案 `专业方向课`
///    - `美育 / 科学、技术与方法 / 历史、政治与社会 / 哲学、思维与语言`
///      → **通识课程库**里的同名模块（培养方案在这四项上只有占位课）
/// 3. **未归类** = 上面两条都没算进去的课，照实列出来并说明原因，**不硬塞**。
///
/// ⚠ 四条硬口径：
/// - **只认「获得学分」**（成绩表的 `earnedCredit`）：不及格记 0，重修同码多条
///   取获得学分最高的那条，再按学期取新。
/// - **培养方案里的必修课不再计入任何选修项**（`写作与沟通 I` 在培养方案里
///   属「哲学、思维与语言」但性质是必修，它顶的是必修进度，不是那 2 学分通识选修）。
/// - **各项溢出互不抵扣**：教务表把每一项列成独立要求，专业方向多修 5 学分
///   不能顶美育的 2 学分。合计「还差」= 各项 `max(0, 要求 - 已修)` 之和。
/// - **认不出就不猜**：要求项名归一化后仍对不上任何规则的，只显示要求学分；
///   课程归不到任何被要求的类别的，进「未归类」并写明理由。
///
/// 2026-10-11 · 与选课页联动（用户拍板，见 `docs/待办细化-2026-10-11.md` ①）：
/// 推算结果**顺带产出**两样选课页要用的东西，两页因此共用同一份实现：
/// - [CreditTargetResolver]（`GraduationCreditProgress.targets`）=「一门课顶哪一项
///   要求」的判定器，与本文的 [_classify] **同一段代码**（选课页 B 标签用它）；
/// - 缺口的合计 / 明细 / 文案在 `credit_gap.dart` 的 [buildCreditGap] /
///   `creditGapText` 里，毕业学分页与选课页都只认那一份。
///
/// 真实数据对拍见 `test/graduation_credit_progress_test.dart` 的台账用例。
library;

import 'package:smarter_jxufe/domain/entities/course_ref.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/general_education_catalog.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/graduation_requirement.dart';

/// 浮点比较容差（学分是 .5 的倍数，1e-6 足够）。
const double _eps = 1e-6;

/// **明确不计入总学分**的课程 —— 学校文件白纸黑字规定的。
///
/// 出处（`assets/rules/text/r03a.md`，2024 版本科人才培养方案修订指导意见）：
/// > 大学生安全教育**不计入总学分**，但安排 16 学时必修课，作为毕业资格审核的依据
/// 又见同文件的总学分要求表脚注：「大学生安全教育作为所有专业第一学期必修课，
/// 不计入总学分。」
///
/// 实测后果：它不在任何专业的培养方案里（既非理论课程也非实践环节），
/// 成绩里却有 1 学分 —— 从前它落进「未归类」并显示成因「两边都没有」，
/// 那个理由是**不完整**的：不是数据缺失，是学校规定不算。
const kNotCountedCreditCourses = <String>{'大学生安全教育'};

/// 这门课是否「学校规定不计入总学分」（先按名，再按码兜底）。
bool isNotCountedCreditCourse({String code = '', String name = ''}) {
  if (kNotCountedCreditCourses.contains(name.trim())) return true;
  // 该课在教务里的稳定代码（实测 1003000011，通识库与培养方案里都没有它）
  return code.trim() == '1003000011';
}

/// 一门「已修课程」—— 既进算法的**输入**，也是进度的**上屏项**。
///
/// ⚠ **2026-10-11 合并**：原先有两个**字段一模一样**的类 —— 本类（算法输入，
/// 数据层把成绩页的 `Grade` 映射成它）与 `TakenCourse`（结果上屏，
/// 多 `passed` / `scoreText` 两个 getter）。那是**同一份定义拆成两半**：
/// 输出侧只是构造时把输入的每个字段原样抄一遍。
/// 现已合并成一个 —— 两个 getter 直接搬进来，所有构造点签名不变（都是命名参数）。
///
/// ⚠ 保留 [TakenCourse] 这个名字（而不是留 `TakenCourse`）：它在
/// `data/` 侧有 10 个引用（数据层从成绩缓存映射时就用它），改名会牵动更多且无收益。
class TakenCourse {
  /// 课程代码（可能为空 —— 成绩表偶有缺码的行）。
  final String code;

  /// 课程名称。
  final String name;

  /// 课程学分。
  final double credit;

  /// **获得学分**（不及格为 0；解析不出来按 0）。
  final double earned;

  /// 学期码，如 `251`（字典序即时间序）。
  final String semester;

  /// 成绩分值（`优秀`/`良好` 这类等级制解析不出来 → null）。
  final double? score;

  const TakenCourse({
    required this.code,
    required this.name,
    required this.credit,
    required this.earned,
    this.semester = '',
    this.score,
  });

  /// 这门课的**身份**（课程码 + 课名）。
  ///
  /// 2026-10-11 加：本类只装「已修课程这条记录」，**身份**统一由 [CourseRef] 表达
  /// （口径见 `lib/domain/entities/course_ref.dart`）。本类在 `data/` 侧的两个
  /// 构造点都已经在传 `code` + `name`（成绩映射、课表缓存映射），所以 `ref` 拿得到码。
  CourseRef get ref => CourseRef(code: code, name: name);

  /// 课程码（[CourseRef.code] 的转发，与 `ScheduleEntry` / `GeCourse` 同名）。
  String get courseCode => code;

  /// **挂科**：成绩单上有这门课（已考核），但一分学分都没拿到。
  ///
  /// 2026-10-08 加（用户原话：「不及格的话即使已修也算未获得学分，并且我希望有
  /// UI 提示」）。判据 = `学分 > 0 且 获得学分 = 0` —— 成绩表里出现的行都是
  /// **已考核**的，所以这不会把「还在修、没出分」误判成挂科（那些走课表那条路，
  /// 根本不在这里）。
  bool get failed => credit > _eps && earned <= _eps;

  /// 已通过（拿到学分）。
  bool get passed => earned > _eps;

  /// 分值的上屏文本（`58` / `58.5` / `—`）。
  String get scoreText => score == null ? '—' : creditTextOf(score!);
}

/// 进度里出现的一门课。
/// 学分数值的上屏文本（整数不留小数位：`2.00 → 2`、`1.25 → 1.25`）。
///
/// 放在 domain 里是因为**两个模块都要用**（进度文本与挂科分值），
/// 界面的 `creditText` 转发到这里，免得两处各写一套取整规则。
String creditTextOf(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// The graduation page's warning for courses with credit still outstanding.
({String title, String message, double credits})? graduationFailedWarning(
  List<TakenCourse> failedCourses,
) {
  if (failedCourses.isEmpty) return null;
  final credits = failedCourses.fold(0.0, (sum, course) => sum + course.credit);
  return (
    title: '有 ${failedCourses.length} 门挂科，未获得学分',
    message: '挂科课程即使已经上过也不算「已修」，必须重修通过才计入毕业学分 —— '
        '所以它们仍然留在「还差」里。合计 ${creditTextOf(credits)} 学分。',
    credits: credits,
  );
}

/// 没被算进任何要求项的一门课 + **为什么**。
class UnmatchedCourse {
  final TakenCourse course;

  /// 给用户看的一句话原因。
  final String reason;

  const UnmatchedCourse({required this.course, required this.reason});
}

/// 教务「毕业学分要求」表里的一项，配上算出来的已修 / 还差。
class CreditProgressItem {
  /// 显示名（教务表里的项目名原文）。
  final String title;

  /// 教务要求的学分。
  final double required;

  /// 计入本项的**真实**获得学分（可能超出 [required]，不截顶）。
  final double earned;

  /// **已选未考**的学分（本学期课表里有、成绩还没出）。
  ///
  /// 2026-10-08 加（用户原话：「用更更浅一点的红色，标识已选但是未考试的学分部分」）。
  /// 它**不计入** [counted]，也**不冲抵** [remaining] —— [remaining] 仍旧只按
  /// 「已拿到手的学分」算缺口，界面另外标一条「另有 N 学分在修」。
  final double inProgress;

  /// 计入本项的课程。
  final List<TakenCourse> courses;

  /// 已选未考的课程。
  final List<TakenCourse> inProgressCourses;

  /// 本项的判定口径说明（一句话，上屏用）。
  final String rule;

  /// 培养方案里能顶这一项的课程总数 / 总学分（0 表示没有可用课程池）。
  final int poolCount;
  final double poolCredits;

  /// 要求项是否被识别出口径；false = 只能显示要求值。
  final bool recognized;

  const CreditProgressItem({
    required this.title,
    required this.required,
    required this.earned,
    required this.courses,
    required this.rule,
    this.inProgress = 0,
    this.inProgressCourses = const [],
    this.poolCount = 0,
    this.poolCredits = 0,
    this.recognized = true,
  });

  /// 计入本项、用于算「还差」的学分（截顶到 [required]）。
  double get counted => earned > required + _eps ? required : earned;

  /// 上屏短名（与可选课程的 B 标签同一口径，见 [creditItemLabel]）。
  String get label => creditItemLabel(title);

  /// 在修学分里**本项还装得下**的那部分（截顶到 要求 − 已修）。
  double get inProgressCounted {
    final room = required - counted;
    if (room <= _eps) return 0;
    return inProgress > room ? room : inProgress;
  }

  /// 还差多少学分（已满足为 0）。
  double get remaining {
    final gap = required - earned;
    return gap > _eps ? gap : 0;
  }

  /// 超出要求、且**不能**抵扣其它项的学分。
  double get overflow {
    final over = earned - required;
    return over > _eps ? over : 0;
  }

  bool get satisfied => remaining <= _eps;

  /// 0~1 的完成度（无要求时为 0）。
  double get ratio {
    if (required <= _eps) return satisfied ? 1 : 0;
    final r = counted / required;
    if (r < 0) return 0;
    if (r > 1) return 1;
    return r;
  }

  /// 0~1 的「在修」占比（画在进度条 [ratio] 之后那一段）。
  double get inProgressRatio {
    if (required <= _eps) return 0;
    final r = inProgressCounted / required;
    if (r < 0) return 0;
    if (r > 1) return 1;
    return r;
  }
}

/// 一门必修课的状态。
class CompulsoryCourseState {
  final String code;
  final String name;
  final double credit;
  final double earned;

  /// 已选未考（本学期在修，还没出成绩）。
  final bool inProgress;

  /// 培养方案里的二级分类（公共外语课 / 学科基础课 / …）。
  final String category;
  final String semester;

  /// 成绩分值（等级制为 null）。
  final double? score;

  /// **考核过**没有（成绩单上有这门课）。
  ///
  /// ⚠ 这是「挂科」与「还没修」的分水岭：两者 `earned` 都是 0，
  /// 只看 `earned` 会把整张培养方案里所有没修的课都判成挂科
  /// （2026-10-08 实测踩过：50 门必修课全变「挂科」）。
  final bool attempted;

  const CompulsoryCourseState({
    required this.code,
    required this.name,
    required this.credit,
    required this.earned,
    required this.category,
    this.inProgress = false,
    this.semester = '',
    this.score,
    this.attempted = false,
  });

  bool get done => earned > _eps;

  /// 挂科：**考核过**但一分没拿到（见 [TakenCourse.failed]）。
  bool get failed => attempted && credit > _eps && earned <= _eps;

  /// 分值的上屏文本。
  String get scoreText => score == null ? '—' : creditTextOf(score!);

  /// 待修清单的显示口径：已挂科即使正在重修，也优先显示挂科。
  String get statusText => failed
      ? (score == null ? '挂科' : '挂科 $scoreText')
      : inProgress ? '在修' : done ? '已修' : '未修';
}

/// 必修课进度。
class CompulsoryCreditProgress {
  /// 培养方案里必修课的学分之和。
  final double required;

  /// 已修到的学分。
  final double earned;

  /// 已选未考（本学期在修）的学分。
  final double inProgress;

  /// 全部必修课（含未修的），按培养方案原顺序。
  final List<CompulsoryCourseState> courses;

  const CompulsoryCreditProgress({
    required this.required,
    required this.earned,
    required this.courses,
    this.inProgress = 0,
  });

  static const CompulsoryCreditProgress none = CompulsoryCreditProgress(
    required: 0,
    earned: 0,
    courses: [],
  );

  /// 是否拿到了培养方案（false 时 [required] 为 0，界面要说「拿不到」而不是「已修满」）。
  bool get available => courses.isNotEmpty;

  int get totalCount => courses.length;

  int get doneCount {
    var n = 0;
    for (final c in courses) {
      if (c.done) n++;
    }
    return n;
  }

  List<CompulsoryCourseState> get doneCourses =>
      [for (final c in courses) if (c.done) c];

  List<CompulsoryCourseState> get pendingCourses =>
      [for (final c in courses) if (!c.done) c];

  /// 清单内课程的标称学分之和，不是已获学分扣减后的差额。
  double get pendingCredits => pendingCourses.fold(0.0, (sum, c) => sum + c.credit);

  double get remaining {
    final gap = required - earned;
    return gap > _eps ? gap : 0;
  }

  bool get satisfied => available && remaining <= _eps;

  double get ratio {
    if (required <= _eps) return available && satisfied ? 1 : 0;
    final r = earned / required;
    if (r < 0) return 0;
    if (r > 1) return 1;
    return r;
  }

  /// 「在修」占比（截顶到 要求 − 已修）。
  double get inProgressRatio {
    if (required <= _eps) return 0;
    final room = required - earned;
    final v = room <= _eps ? 0.0 : (inProgress > room ? room : inProgress);
    return (v / required).clamp(0.0, 1.0);
  }
}

/// 一条实践环节的状态（培养方案第二张表：`pyfa.sjhj.html` / `tableId=2509`）。
class PracticeStageState {
  final String code;
  final String name;

  /// 环节类别（军训 / 科研创新实践 / 实习实训 / 论文设计）。
  final String category;
  final double credit;
  final double earned;

  /// 已选未考（本学期在修，还没出成绩）。
  final bool inProgress;

  /// **考核过**没有（见 [CompulsoryCourseState.attempted]）。
  final bool attempted;
  final String semester;

  const PracticeStageState({
    required this.code,
    required this.name,
    required this.credit,
    required this.earned,
    this.category = '',
    this.inProgress = false,
    this.semester = '',
    this.attempted = false,
  });

  bool get done => earned > _eps;

  /// 挂科：考核过但一分没拿到（见 [TakenCourse.failed]）。
  bool get failed => attempted && credit > _eps && earned <= _eps;
}

/// 实践环节进度。
///
/// 2026-10-08 加：此前只接了「理论课程」那张表，于是 **军事训练**（只挂在实践
/// 环节里）落进了「未归类」。用户原话：「培养方案还有『实践环节』，而军事训练
/// 就属于这一部分」。
class PracticeCreditProgress {
  /// 表内各项学分之和（本专业表为准）。
  final double required;
  final double earned;

  /// 已选未考（本学期在修）的学分。
  final double inProgress;
  final List<PracticeStageState> stages;

  /// 培养方案标识；拿不到表时为 null。
  final String? label;

  const PracticeCreditProgress({
    required this.required,
    required this.earned,
    required this.stages,
    this.inProgress = 0,
    this.label,
  });

  static const PracticeCreditProgress none = PracticeCreditProgress(
    required: 0,
    earned: 0,
    stages: [],
  );

  bool get available => stages.isNotEmpty;

  int get totalCount => stages.length;

  int get doneCount {
    var n = 0;
    for (final s in stages) {
      if (s.done) n++;
    }
    return n;
  }

  List<PracticeStageState> get doneStages =>
      [for (final s in stages) if (s.done) s];

  List<PracticeStageState> get pendingStages =>
      [for (final s in stages) if (!s.done) s];

  double get remaining {
    final gap = required - earned;
    return gap > _eps ? gap : 0;
  }

  bool get satisfied => available && remaining <= _eps;

  double get ratio {
    if (required <= _eps) return available && satisfied ? 1 : 0;
    final r = earned / required;
    if (r < 0) return 0;
    if (r > 1) return 1;
    return r;
  }

  /// 「在修」占比（截顶到 要求 − 已修）。
  double get inProgressRatio {
    if (required <= _eps) return 0;
    final room = required - earned;
    final v = room <= _eps ? 0.0 : (inProgress > room ? room : inProgress);
    return (v / required).clamp(0.0, 1.0);
  }
}

/// 整页的推算结果。
class GraduationCreditProgress {
  final CompulsoryCreditProgress compulsory;

  /// 实践环节（培养方案第二张表）。
  final PracticeCreditProgress practice;

  /// 教务要求表的各项（不含「合计」行），按教务给的顺序。
  final List<CreditProgressItem> electives;

  /// 两条链路都没算进去的课。
  final List<UnmatchedCourse> unmatched;

  /// **学校规定不计入总学分**的课（如大学生安全教育）—— 与 [unmatched] 分开列，
  /// 理由不同：这些不是「归不了类」，是「规定了不算」。
  final List<TakenCourse> notCounted;

  /// 全部已修学分（含未归类）—— 与成绩页的合计对得上。
  final double earnedTotal;

  /// 培养方案标识（`2025 · 计算机与人工智能学院 · 计算机科学与技术`）；拿不到为 null。
  final String? curriculumLabel;

  /// 通识课程库的适用范围（界面用来标注「按哪张表查的」）。
  final GeneralEducationScope? catalogScope;

  /// 口径备注（逐条上屏）。
  final List<String> notes;

  /// **可选课程 → 要求项** 的判定器（选课页 B 标签的唯一判据）。
  ///
  /// null = 这次推算没能建出判定器（培养方案 / 通识课程库 / 要求表都空），
  /// 界面按「不许贴标签」处理。
  final CreditTargetResolver? targets;

  const GraduationCreditProgress({
    required this.compulsory,
    required this.electives,
    required this.unmatched,
    required this.earnedTotal,
    this.practice = PracticeCreditProgress.none,
    this.notCounted = const [],
    this.curriculumLabel,
    this.catalogScope,
    this.notes = const [],
    this.targets,
  });

  static const GraduationCreditProgress empty = GraduationCreditProgress(
    compulsory: CompulsoryCreditProgress.none,
    electives: [],
    unmatched: [],
    earnedTotal: 0,
  );

  /// 毕业学分页逐条显示的完整口径说明；保留 [notes] 供只取计算备注的调用方使用。
  List<String> get displayNotes {
    final scope = catalogScope;
    final catalogLabel = scope == null ? '' : '（${scope.sheetTitles.join('」「')}）';
    return [
      ...notes,
      '已修学分合计 ${creditTextOf(earnedTotal)} 学分（含未归类课程），与成绩页口径一致。',
      '数据来源：教务「毕业学分要求」表 + 本专业培养方案 + '
          '通识课程库$catalogLabel + 成绩页缓存。',
    ];
  }

  /// 「学校规定不计入总学分」那些课的学分之和。
  double get notCountedCredits =>
      notCounted.fold(0.0, (s, c) => s + c.earned);

  /// **挂科的课**（有成绩、但学分一分没拿到）。
  ///
  /// 2026-10-08 加。挂科**既不算已修、也不算在修** —— 它占着培养方案的位置，
  /// 但没有产生任何学分，所以「还差」里仍然算它一份。重修通过后才消失。
  List<TakenCourse> get failedCourses {
    final out = <TakenCourse>[];
    for (final c in compulsory.courses) {
      if (c.failed) {
        out.add(
          TakenCourse(
            code: c.code,
            name: c.name,
            credit: c.credit,
            earned: c.earned,
            semester: c.semester,
            score: c.score,
          ),
        );
      }
    }
    for (final s in practice.stages) {
      if (s.failed) {
        out.add(
          TakenCourse(
            code: s.code,
            name: s.name,
            credit: s.credit,
            earned: s.earned,
            semester: s.semester,
          ),
        );
      }
    }
    for (final e in electives) {
      for (final c in e.courses) {
        if (c.failed) out.add(c);
      }
    }
    return out;
  }

  /// 挂科课程的学分之和（分母口径：这些学分**还没拿到**）。
  double get failedCredits =>
      failedCourses.fold(0.0, (s, c) => s + c.credit);

  /// 有没有挂科记录（推免页那句「无保研资格」的判据）。
  bool get hasFailed => failedCourses.isNotEmpty;

  bool get hasElectives => electives.isNotEmpty;

  /// 选修要求合计学分。
  double get electiveRequired => electives.fold(0, (sum, e) => sum + e.required);

  /// 计入各选修要求的学分之和（逐项截顶 —— 溢出互不抵扣）。
  double get electiveCounted => electives.fold(0, (sum, e) => sum + e.counted);

  /// 选修各项真实已修之和（不截顶，用于「其实修了多少」）。
  double get electiveEarned => electives.fold(0, (sum, e) => sum + e.earned);

  /// 选修还差多少学分。
  double get electiveRemaining =>
      electives.fold(0, (sum, e) => sum + e.remaining);

  List<CreditProgressItem> get satisfiedElectives =>
      [for (final e in electives) if (e.satisfied) e];

  bool get electivesSatisfied => hasElectives && electiveRemaining <= 0;

  double get electiveRatio =>
      electiveRequired <= 0 ? 0 : electiveCounted / electiveRequired;

  double get electiveInProgress =>
      electives.fold(0.0, (sum, e) => sum + e.inProgress);

  double get electiveInProgressRatio => electiveRequired <= 0
      ? 0
      : electives.fold(0.0, (sum, e) => sum + e.inProgressCounted) /
          electiveRequired;

  /// 必修 + 选修「还差」合计。
  double get totalRemaining => compulsory.remaining + electiveRemaining;

  /// 必修 + 选修 + 实践环节「还差」合计（**毕业还差多少**就看它）。
  double get grandRemaining => totalRemaining + practice.remaining;

  /// 全部「已选未考」学分（本学期在修、还没出成绩）。
  ///
  /// ⚠ 它**不冲抵** [grandRemaining] —— 在修不等于拿到手，界面单独标一条。
  double get inProgressTotal =>
      compulsory.inProgress + practice.inProgress + electiveInProgress;

  /// 未归类课程的学分之和。
  double get unmatchedCredits =>
      unmatched.fold(0, (sum, u) => sum + u.course.earned);
}

/// 一个选修要求项的判定方式。
enum ElectiveRuleKind {
  /// 培养方案 `subCategory` 命中（公共外语 / 学科开放 / 专业方向）。
  curriculumSubCategory,

  /// 通识课程库的模块。
  generalEducationModule,
}

/// 选修项的判定规则。
class ElectiveRule {
  final ElectiveRuleKind kind;

  /// 培养方案 `subCategory` 原文（[ElectiveRuleKind.curriculumSubCategory] 时用）。
  final String? subCategory;

  /// 通识模块（[ElectiveRuleKind.generalEducationModule] 时用）。
  final GeneralEducationModule? module;

  const ElectiveRule.sub(this.subCategory)
    : kind = ElectiveRuleKind.curriculumSubCategory,
      module = null;

  const ElectiveRule.module(this.module)
    : kind = ElectiveRuleKind.generalEducationModule,
      subCategory = null;

  /// 规则身份键：同一类课程只会落到同一个键上。
  String get key => switch (kind) {
    ElectiveRuleKind.curriculumSubCategory =>
      'sub:${canonicalCategoryKey(subCategory!)}',
    ElectiveRuleKind.generalEducationModule => 'module:${module!.name}',
  };

  /// 上屏用的一句话口径。
  String get ruleText => switch (kind) {
    ElectiveRuleKind.curriculumSubCategory => '培养方案「$subCategory」（选修）',
    ElectiveRuleKind.generalEducationModule => '通识课程库「${module!.label}」模块',
  };
}

/// 把教务要求项名解析成判定规则；认不出来返回 null（**不猜**）。
///
/// 教务的项目名实测形如 `2024科学、技术与方法选修2学分` / `2024学科开放选修课`，
/// 因此统一先过 [canonicalCategoryKey] 再比。
ElectiveRule? resolveElectiveRule(String requirementTitle) {
  final key = canonicalCategoryKey(requirementTitle);
  if (key.isEmpty) return null;
  switch (key) {
    case '公共外语课':
      return const ElectiveRule.sub('公共外语课');
    case '学科开放课':
      return const ElectiveRule.sub('学科开放课');
    case '专业方向课':
      return const ElectiveRule.sub('专业方向课');
  }
  for (final m in GeneralEducationModule.values) {
    if (m.canonicalKey == key) return ElectiveRule.module(m);
  }
  return null;
}

/// 要求项的**上屏短名**（缺口明细的胶囊与可选课程的 B 标签**同一口径**）。
///
/// 教务的项目名实测形如 `2024科学、技术与方法选修2学分` / `2024学科开放选修课` ——
/// 直接上屏又长又带年级前缀，胶囊里放不下。归一规则复用的就是 [resolveElectiveRule]：
/// 命中培养方案 `subCategory` 的取 [canonicalCategoryKey]（`2024公共外语选修课` →
/// `公共外语课`）、命中通识模块的取模块的 [GeneralEducationModule.label]
/// （`2024美育选修2学分` → `美育`）；**认不出的要求项原样返回**（不猜、不乱缩写）。
String creditItemLabel(String requirementTitle) {
  final rule = resolveElectiveRule(requirementTitle);
  return switch (rule?.kind) {
    ElectiveRuleKind.curriculumSubCategory => canonicalCategoryKey(
      rule!.subCategory!,
    ),
    ElectiveRuleKind.generalEducationModule => rule!.module!.label,
    null => requirementTitle.trim(),
  };
}

/// 一门已修课程被分到的去处。
class _Bucket {
  /// 落到某个选修规则上（键 = [ElectiveRule.key]）。
  final String? ruleKey;
  final String? unmatchedReason;

  const _Bucket.elective(this.ruleKey) : unmatchedReason = null;
  const _Bucket.unmatched(this.unmatchedReason) : ruleKey = null;

  bool get isElective => ruleKey != null;
}

/// 推算毕业学分进度。
///
/// [curriculum] 为 null（学籍 / 学院 / 专业 / 培养方案任一环拿不到）时：必修进度标记为
/// 「拿不到」，公共外语 / 学科开放 / 专业方向三项也只能显示要求值 —— 但
/// **四个通识模块仍然算得出来**（它们只依赖通识课程库 + 成绩）。
GraduationCreditProgress buildGraduationCreditProgress({
  required List<GraduationRequirement> requirements,
  required List<TakenCourse> taken,
  List<TakenCourse> inProgress = const [],
  Curriculum? curriculum,
  PracticeCurriculum? practice,
  GeneralEducationCatalog catalog = GeneralEducationCatalog.empty,
  int? cohort,
}) {
  final index = catalog.indexFor(cohort);
  final planByCode = <String, Course>{};
  final planByName = <String, Course>{};
  for (final c in curriculum?.courses ?? const <Course>[]) {
    if (c.code.isNotEmpty) planByCode.putIfAbsent(c.code, () => c);
    if (c.name.isNotEmpty) planByName.putIfAbsent(c.name, () => c);
  }
  // 实践环节表：按代码 / 名称两路建索引（那张表用的是自己的课程代码）
  final practiceByCode = <String, PracticeStage>{};
  final practiceByName = <String, PracticeStage>{};
  for (final s in practice?.stages ?? const <PracticeStage>[]) {
    if (s.code.isNotEmpty) practiceByCode.putIfAbsent(s.code, () => s);
    if (s.name.isNotEmpty) practiceByName.putIfAbsent(s.name, () => s);
  }

  // ① 去重（同码多条：取获得学分最高的；相同再取学期较新的）
  final deduped = <String, TakenCourse>{};
  for (final t in taken) {
    final key = t.code.isNotEmpty ? t.code : 'name:${t.name}';
    final prev = deduped[key];
    final better =
        prev == null ||
        t.earned > prev.earned + _eps ||
        ((t.earned - prev.earned).abs() <= _eps &&
            t.semester.compareTo(prev.semester) > 0);
    if (better) deduped[key] = t;
  }

  // ② 先把教务要求项解析成规则，只有「真的被要求」的类才建桶
  final requirementItems = [
    for (final r in requirements)
      if (!r.isTotal) r,
  ];
  final ruleOfItem = <String, ElectiveRule?>{
    for (final r in requirementItems) r.item: resolveElectiveRule(r.item),
  };
  // 规则键 → 要求项名（同一类别只应有一个要求项，先到先得）
  final itemOfRule = <String, String>{};
  final requiredSubCategories = <String>{};
  final requiredModules = <GeneralEducationModule>{};
  for (final r in requirementItems) {
    final rule = ruleOfItem[r.item];
    if (rule == null) continue;
    itemOfRule.putIfAbsent(rule.key, () => r.item);
    if (rule.kind == ElectiveRuleKind.curriculumSubCategory) {
      requiredSubCategories.add(canonicalCategoryKey(rule.subCategory!));
    } else {
      requiredModules.add(rule.module!);
    }
  }

  // ③ 逐门课分类
  final compulsoryEarnedByCode = <String, CompulsoryCourseState>{};
  /// 实践环节：代码（或 `name:` + 名称）→ 获得学分。
  final practiceEarned = <String, double>{};
  final electiveBuckets = <String, List<TakenCourse>>{
    for (final r in requirementItems) r.item: [],
  };
  final unmatched = <UnmatchedCourse>[];
  final notCounted = <TakenCourse>[];

  /// 已选未考（本学期在修）：只记「有没有在这条要求项里占位」，
  /// **不产生获得学分**、也不进「未归类」（还没出成绩，谈不上归错类）。
  final compulsoryInProgress = <String>{};
  final practiceInProgress = <String>{};
  final electiveInProgress = <String, List<TakenCourse>>{
    for (final r in requirementItems) r.item: [],
  };

  /// 把一批课分到各桶里。[isInProgress] = true 时只登记「在修」。
  void classifyAll(Iterable<TakenCourse> list, {required bool isInProgress}) {
    for (final t in list) {
      final plan = planByCode[t.code] ?? planByName[t.name];
      final course = TakenCourse(
        code: t.code,
        name: t.name,
        credit: t.credit,
        earned: t.earned,
        semester: t.semester,
        score: t.score,
      );

      if (plan != null && plan.requirement == CourseRequirement.compulsory) {
        // 必修课：留给第 ④ 步按培养方案逐门对齐。
        // ⚠ 键必须与第 ④ 步的查法一致 —— 培养方案里真有课程代码为空的行，
        // 一律用 '' 当键会让两门无码课互相顶掉，故退回课程名。
        final key = plan.code.isNotEmpty ? plan.code : 'name:${plan.name}';
        if (isInProgress) {
          compulsoryInProgress.add(key);
        } else {
          compulsoryEarnedByCode[key] = CompulsoryCourseState(
            code: plan.code,
            name: plan.name,
            credit: plan.credit,
            earned: t.earned,
            category: plan.subCategory,
            semester: t.semester,
            score: t.score,
          );
        }
        continue;
      }

      // 实践环节（第二张表）：**排在选修之前** —— 军事训练这类只挂在这张表里，
      // 不先认它就会掉进「未归类」。理论课程必修**优先于**它（若一门课两张表
      // 都有，按理论课程计入必修，且不重复计入实践环节；见 notes 的重叠提示）。
      final stage =
          practiceByCode[t.code] ??
          practiceByName[t.name] ??
          (plan == null ? null : practiceByName[plan.name]);
      if (stage != null) {
        final key = stage.code.isNotEmpty ? stage.code : 'name:${stage.name}';
        if (isInProgress) {
          practiceInProgress.add(key);
        } else {
          practiceEarned[key] = t.earned;
        }
        continue;
      }

      final bucket = _classify(
        course: course,
        plan: plan,
        index: index,
        requiredSubCategories: requiredSubCategories,
        requiredModules: requiredModules,
      );
      final title = bucket.ruleKey == null ? null : itemOfRule[bucket.ruleKey];
      if (title != null) {
        if (isInProgress) {
          electiveInProgress[title]!.add(course);
        } else {
          electiveBuckets[title]!.add(course);
        }
        continue;
      }
      // 在修课归不到类时**静默跳过**：它还没有成绩，进「未归类」只会是噪音。
      if (isInProgress) continue;
      // 学校明文规定不计入总学分的课（大学生安全教育）—— 理由要写对，
      // 别让用户以为是我们「没查到」。
      if (isNotCountedCreditCourse(code: t.code, name: t.name)) {
        notCounted.add(course);
        continue;
      }
      unmatched.add(
        UnmatchedCourse(
          course: course,
          reason:
              bucket.unmatchedReason ??
              (plan == null
                  ? '既不在本专业培养方案、也不在通识课程库里'
                  : plan.subCategory.isEmpty
                  ? '在培养方案里，但「课程类别」为空，判不出该归哪一项'
                  : '培养方案里属「${plan.subCategory}」，教务要求表里没有这一项'),
        ),
      );
    }
  }

  classifyAll(deduped.values, isInProgress: false);
  classifyAll(inProgress, isInProgress: true);

  // ④ 必修课表：以培养方案**全部必修课**为分母（未修的也要列出来）
  final compulsoryStates = <CompulsoryCourseState>[];
  for (final c in curriculum?.courses ?? const <Course>[]) {
    if (c.requirement != CourseRequirement.compulsory) continue;
    final key = c.code.isNotEmpty ? c.code : 'name:${c.name}';
    final hit = compulsoryEarnedByCode[key];
    compulsoryStates.add(
      hit == null
          ? CompulsoryCourseState(
              code: c.code,
              name: c.name,
              credit: c.credit,
              earned: 0,
              category: c.subCategory,
              inProgress: compulsoryInProgress.contains(key),
            )
          : CompulsoryCourseState(
              code: c.code,
              name: c.name,
              credit: c.credit,
              earned: hit.earned,
              category: c.subCategory,
              semester: hit.semester,
              score: hit.score,
              attempted: true,
            ),
    );
  }

  var compulsoryRequired = 0.0;
  var compulsoryEarned = 0.0;
  var compulsoryInProgressCredits = 0.0;
  for (final s in compulsoryStates) {
    compulsoryRequired += s.credit;
    compulsoryEarned += s.earned;
    if (s.inProgress) compulsoryInProgressCredits += s.credit;
  }

  // ⑤ 实践环节表：同样以**表内全部环节**为分母
  final practiceStates = <PracticeStageState>[];
  for (final s in practice?.stages ?? const <PracticeStage>[]) {
    final key = s.code.isNotEmpty ? s.code : 'name:${s.name}';
    practiceStates.add(
      PracticeStageState(
        code: s.code,
        name: s.name,
        category: s.category,
        credit: s.credit,
        earned: practiceEarned[key] ?? 0,
        inProgress: practiceInProgress.contains(key),
        // 「考核过」= 有成绩记录（`practiceEarned` 只在**非在修**那批里写）
        attempted: practiceEarned.containsKey(key),
        semester: s.semester,
      ),
    );
  }
  var practiceRequired = 0.0;
  var practiceEarnedTotal = 0.0;
  var practiceInProgressCredits = 0.0;
  for (final s in practiceStates) {
    practiceRequired += s.credit;
    practiceEarnedTotal += s.earned;
    if (s.inProgress) practiceInProgressCredits += s.credit;
  }
  // 两张表都出现的课：按理论课程计入必修，**不重复**计入实践环节。
  final overlap = [
    for (final s in practiceStates)
      if (s.code.isNotEmpty && planByCode.containsKey(s.code)) s.name,
  ];

  final electives = <CreditProgressItem>[];
  for (final r in requirementItems) {
    final rule = ruleOfItem[r.item];
    final pool = _poolOf(rule, curriculum);
    final counted = electiveBuckets[r.item]!;
    final pending = electiveInProgress[r.item]!;
    electives.add(
      CreditProgressItem(
        title: r.item,
        required: r.credit,
        earned: counted.fold(0.0, (s, c) => s + c.earned),
        courses: counted,
        inProgress: pending.fold(0.0, (s, c) => s + c.credit),
        inProgressCourses: pending,
        rule: rule?.ruleText ?? '教务要求表（本项口径未识别，只显示要求学分）',
        poolCount: pool.$1,
        poolCredits: pool.$2,
        recognized: rule != null,
      ),
    );
  }

  final notes = <String>[
    '必修 / 实践环节按培养方案两张表分别算；选修按教务「毕业学分要求」表逐项算。',
    '只计入「获得学分」的课程（不及格记 0，重修按取到学分的那次算）。',
    '各项溢出互不抵扣：某一项多修的学分不能顶另一项的缺口。',
    '实践环节（军训 / 实习实训 / 论文设计 / 科研创新实践）按学校《成绩管理办法》'
        '不计入课程加权平均成绩，但它**算毕业学分**。',
  ];
  if (curriculum == null) {
    notes.add('培养方案拿不到（学籍 / 学院 / 专业任一环缺），必修与三类专业选修无法统计。');
  }
  if (practice == null) {
    notes.add('实践环节表拿不到，军事训练 / 毕业实习这类环节无法统计。');
  } else if (overlap.isNotEmpty) {
    notes.add(
      '有 ${overlap.length} 项同时出现在理论课程与实践环节表里'
      '（${overlap.join('、')}），按理论课程计入必修，未重复计入实践环节。',
    );
  }
  if (notCounted.isNotEmpty) {
    notes.add(
      '「${notCounted.map((c) => c.name).join('、')}」按学校文件**不计入总学分**'
      '（只作毕业资格审核依据，见《2024 版本科人才培养方案修订指导意见》），'
      '所以没有算进上面任何一段。',
    );
  }
  // 挂科：单列一条，讲清「为什么这门课在清单里却没给我学分」
  final failed = <TakenCourse>[];
  for (final s in compulsoryStates) {
    if (s.failed) {
      failed.add(
        TakenCourse(
          code: s.code,
          name: s.name,
          credit: s.credit,
          earned: s.earned,
          semester: s.semester,
          score: s.score,
        ),
      );
    }
  }
  for (final s in practiceStates) {
    if (s.failed) {
      failed.add(
        TakenCourse(
          code: s.code,
          name: s.name,
          credit: s.credit,
          earned: s.earned,
          semester: s.semester,
        ),
      );
    }
  }
  for (final e in electives) {
    for (final c in e.courses) {
      if (c.failed) failed.add(c);
    }
  }
  if (failed.isNotEmpty) {
    final credits = failed.fold<double>(0, (s, c) => s + c.credit);
    notes.add(
      '**有 ${failed.length} 门挂科**（${failed.map((c) => c.name).join('、')}），'
      '共 ${creditTextOf(credits)} 学分。挂科**不计入已修学分**（「已修」按获得学分算），'
      '必须重修通过才能拿到，所以它仍然留在「还差」里。',
    );
  }
  if (index.scope.sheets.isEmpty) {
    notes.add('通识课程库为空，四个通识模块无法统计。');
  } else if (!index.scope.exactCohortMatch) {
    notes.add(
      index.scope.cohort == null
          ? '通识课程库：学籍入学年未知，已按「${index.scope.sheetTitles.join('」「')}」查表。'
          : '通识课程库没有适用 ${index.scope.cohort} 级的表，已退到「${index.scope.sheetTitles.join('」「')}」。',
    );
  }

  return GraduationCreditProgress(
    compulsory: CompulsoryCreditProgress(
      required: compulsoryRequired,
      earned: compulsoryEarned,
      inProgress: compulsoryInProgressCredits,
      courses: compulsoryStates,
    ),
    practice: PracticeCreditProgress(
      required: practiceRequired,
      earned: practiceEarnedTotal,
      inProgress: practiceInProgressCredits,
      stages: practiceStates,
      label: practice == null
          ? null
          : '${practice.year} · ${practice.collegeName} · ${practice.majorName}',
    ),
    electives: electives,
    unmatched: unmatched,
    notCounted: notCounted,
    earnedTotal: deduped.values.fold(0.0, (s, t) => s + t.earned),
    curriculumLabel: curriculum == null
        ? null
        : '${curriculum.year} · ${curriculum.collegeName} · ${curriculum.majorName}',
    catalogScope: index.scope,
    notes: notes,
    // 判定器与上面这份结果**同源同一次推算**：选课页拿它给可选课程贴标签，
    // 于是「标签说顶哪一项」与「缺口卡说那一项还差多少」永远一致。
    targets: CreditTargetResolver(
      planByCode: planByCode,
      planByName: planByName,
      practiceByCode: practiceByCode,
      practiceByName: practiceByName,
      catalogIndex: index,
      requiredSubCategories: requiredSubCategories,
      requiredModules: requiredModules,
      itemOfRule: itemOfRule,
      itemByTitle: {
        for (final e in electives) e.title: e,
      },
      compulsoryRemaining: compulsoryStates.isEmpty
          ? 0
          : (compulsoryRequired - compulsoryEarned) > _eps
          ? compulsoryRequired - compulsoryEarned
          : 0,
      practiceRemaining: practiceStates.isEmpty
          ? 0
          : (practiceRequired - practiceEarnedTotal) > _eps
          ? practiceRequired - practiceEarnedTotal
          : 0,
      compulsorySatisfied:
          compulsoryStates.isNotEmpty &&
          compulsoryRequired - compulsoryEarned <= _eps,
      practiceSatisfied:
          practiceStates.isNotEmpty &&
          practiceRequired - practiceEarnedTotal <= _eps,
    ),
  );
}

/// 给一门课找去处：先培养方案、再通识课程库。
_Bucket _classify({
  required TakenCourse course,
  required Course? plan,
  required GeneralEducationIndex index,
  required Set<String> requiredSubCategories,
  required Set<GeneralEducationModule> requiredModules,
}) {
  if (plan != null) {
    final subKey = canonicalCategoryKey(plan.subCategory);
    if (subKey.isNotEmpty && requiredSubCategories.contains(subKey)) {
      return _Bucket.elective(ElectiveRule.sub(plan.subCategory).key);
    }
    final planModule = generalEducationModuleOf(plan.subCategory);
    if (planModule != null) {
      if (requiredModules.contains(planModule)) {
        return _Bucket.elective(ElectiveRule.module(planModule).key);
      }
      return _Bucket.unmatched(
        '培养方案里属「${plan.subCategory}」，教务要求表里没有这一项',
      );
    }
    if (subKey.isNotEmpty) {
      return _Bucket.unmatched(
        '培养方案里属「${plan.subCategory}」，教务要求表里没有这一项',
      );
    }
    // 培养方案的二级分类为空 → 继续按通识课程库找
  }

  final libCourse = index.lookup(code: course.code, name: course.name);
  if (libCourse != null) {
    final module = libCourse.module;
    if (module == null) {
      return _Bucket.unmatched(
        '在通识课程库「${libCourse.sheetTitle}」里，但该行没有模块标签',
      );
    }
    if (requiredModules.contains(module)) {
      return _Bucket.elective(ElectiveRule.module(module).key);
    }
    return _Bucket.unmatched(
      '通识课程库把它归到「${module.label}」模块，教务要求表里没有这一项',
    );
  }

  return const _Bucket.unmatched(null);
}

// ─────────────────────────── 可选课程 → 它顶哪一项要求（选课页 B 标签的唯一判据）

/// 一门课「顶哪一项要求」的判定结果种类。
enum CreditTargetKind {
  /// 培养方案里的必修课 → 顶必修进度。
  compulsory,

  /// 培养方案实践环节表里的环节（军训 / 毕业实习…）。
  practice,

  /// 教务「毕业学分要求」表里的一项（三类专业选修 / 四个通识模块 / …）。
  requirementItem,

  /// 培养方案里有这门课，但它的课程类别**不对应任何一项被要求的要求项**
  /// （例如教务要求表里没有「专业任选课」这一项）。
  noRequirementItem,

  /// 两边都认不出（跨年级 / 外专业的课）—— **不猜**。
  unknown,
}

/// 一门可选课程「顶哪一项要求」的判定结果（选课页 B 标签的唯一数据源）。
class CreditCourseTarget {
  final CreditTargetKind kind;

  /// 要求项原文（[CreditTargetKind.requirementItem] 时 = 教务表里的项目名）。
  final String itemTitle;

  /// 该项**是否已修满** —— true 表示选了是溢出，**不能抵扣别项**。
  final bool itemSatisfied;

  /// 该项还差多少学分（已修满为 0）。
  final double itemRemaining;

  /// 认不出 / 没有对应要求项时的成因（一句话，上屏用）。
  final String reason;

  const CreditCourseTarget({
    required this.kind,
    this.itemTitle = '',
    this.itemSatisfied = false,
    this.itemRemaining = 0,
    this.reason = '',
  });

  /// 上屏短名（与缺口明细同一口径）。
  String get itemLabel => switch (kind) {
    CreditTargetKind.compulsory => '必修课',
    CreditTargetKind.practice => '实践环节',
    CreditTargetKind.requirementItem => creditItemLabel(itemTitle),
    _ => '',
  };

  /// 认不认得出来（[CreditTargetKind.unknown] / [CreditTargetKind.noRequirementItem]
  /// 都归「认不出」这一档 —— 后者的成因会写进 [reason]）。
  bool get recognized =>
      kind != CreditTargetKind.unknown &&
      kind != CreditTargetKind.noRequirementItem;
}

/// 「一门课顶哪一项要求」的判定器 —— 与 [buildGraduationCreditProgress] 的逐门分类
/// **同一段代码**（必修 → 实践环节 → [_classify]），由那次推算顺带产出。
///
/// 为什么必须从推算里带出来，而不是在选课页另建一套：选课页的标签与毕业学分页的
/// 缺口必须是**同一次推算、同一份要求表**的产物；另建一套轻则两页口径漂移，重则
/// 自相矛盾（标签说「顶美育」、缺口卡里美育却已修满）。仓库纪律：同一件事只允许
/// 一个实现。
///
/// ⚠ 由 [buildGraduationCreditProgress] 产出（`GraduationCreditProgress.targets`），
/// **别在页面里手拼一个**；数据齐不齐由调用方按
/// `GraduationCreditReport.gap.ready` 先判，不齐就不贴标签。
class CreditTargetResolver {
  final Map<String, Course> planByCode;
  final Map<String, Course> planByName;
  final Map<String, PracticeStage> practiceByCode;
  final Map<String, PracticeStage> practiceByName;
  final GeneralEducationIndex catalogIndex;
  final Set<String> requiredSubCategories;
  final Set<GeneralEducationModule> requiredModules;

  /// 规则键（`ElectiveRule.key`）→ 要求项原文。
  final Map<String, String> itemOfRule;

  /// 要求项原文 → 算好的那一项（取「已修满 / 还差多少」）。
  final Map<String, CreditProgressItem> itemByTitle;

  final double compulsoryRemaining;
  final double practiceRemaining;
  final bool compulsorySatisfied;
  final bool practiceSatisfied;

  const CreditTargetResolver({
    required this.planByCode,
    required this.planByName,
    required this.practiceByCode,
    required this.practiceByName,
    required this.catalogIndex,
    required this.requiredSubCategories,
    required this.requiredModules,
    required this.itemOfRule,
    required this.itemByTitle,
    required this.compulsoryRemaining,
    required this.practiceRemaining,
    required this.compulsorySatisfied,
    required this.practiceSatisfied,
  });

  /// 判定器的依据全不全（培养方案 / 通识课程库 / 教务要求表任一个都没有时返回 false）。
  bool get usable =>
      planByCode.isNotEmpty ||
      planByName.isNotEmpty ||
      practiceByCode.isNotEmpty ||
      practiceByName.isNotEmpty ||
      catalogIndex.scope.sheets.isNotEmpty ||
      itemByTitle.isNotEmpty;

  /// 判一门课顶哪一项要求；依据不全时返回 null（调用方按「不许贴标签」处理）。
  CreditCourseTarget? resolve({required String code, required String name}) {
    if (!usable) return null;

    // ① 培养方案必修课（与 `classifyAll` 的第一条分支同一判据）
    final plan = planByCode[code] ?? planByName[name];
    if (plan != null && plan.requirement == CourseRequirement.compulsory) {
      return CreditCourseTarget(
        kind: CreditTargetKind.compulsory,
        itemTitle: '必修课',
        itemSatisfied: compulsorySatisfied,
        itemRemaining: compulsoryRemaining,
      );
    }

    // ② 实践环节（与 `classifyAll` 的第二条分支同一判据；含「按培养方案课名兜底」）
    final stage =
        practiceByCode[code] ??
        practiceByName[name] ??
        (plan == null ? null : practiceByName[plan.name]);
    if (stage != null) {
      return CreditCourseTarget(
        kind: CreditTargetKind.practice,
        itemTitle: '实践环节',
        itemSatisfied: practiceSatisfied,
        itemRemaining: practiceRemaining,
      );
    }

    // ③ 教务要求表里的某一项（复用同一个 `_classify`，不另写一套规则）
    final bucket = _classify(
      course: TakenCourse(code: code, name: name, credit: 0, earned: 0),
      plan: plan,
      index: catalogIndex,
      requiredSubCategories: requiredSubCategories,
      requiredModules: requiredModules,
    );
    final title = bucket.ruleKey == null ? null : itemOfRule[bucket.ruleKey];
    if (title != null) {
      final item = itemByTitle[title];
      return CreditCourseTarget(
        kind: CreditTargetKind.requirementItem,
        itemTitle: title,
        itemSatisfied: item?.satisfied ?? false,
        itemRemaining: item?.remaining ?? 0,
      );
    }

    // ④ 认不出：在培养方案里的，把成因（「培养方案里属 X，要求表没这一项」）照实带上
    return CreditCourseTarget(
      kind: plan == null
          ? CreditTargetKind.unknown
          : CreditTargetKind.noRequirementItem,
      reason:
          bucket.unmatchedReason ??
          (plan == null
              ? '既不在本专业培养方案、也不在通识课程库里'
              : '培养方案里属「${plan.subCategory}」，教务要求表里没有这一项'),
    );
  }
}

/// 某个规则的课程池（培养方案里的门数与学分）；通识模块返回 0。
(int, double) _poolOf(ElectiveRule? rule, Curriculum? curriculum) {
  if (rule == null ||
      rule.kind != ElectiveRuleKind.curriculumSubCategory ||
      curriculum == null) {
    return (0, 0.0);
  }
  final want = canonicalCategoryKey(rule.subCategory!);
  var count = 0;
  var credits = 0.0;
  for (final c in curriculum.courses) {
    if (c.requirement != CourseRequirement.elective) continue;
    if (canonicalCategoryKey(c.subCategory) != want) continue;
    count++;
    credits += c.credit;
  }
  return (count, credits);
}
