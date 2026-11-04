/// 教务「公共查询」类命令：`terms` / `timetable` / `free-classroom`。
///
/// 公共查询（`/kbbp/`）是**独立于本人课表**的一条业务线：查教师课表、班级课表、
/// 教室课表，以及「某天某节哪些教室空着」。字段口径与踩过的坑全在
/// `features/ims/public_query/domain/public_query.dart` 的文件头（表单必须
/// urlencoded、学年学期码是逗号形式、`pkts` 必须先问 `getpkts` 等）——
/// 本文件只负责把 CLI 的参数翻成 `PublicQueryRequest`，**不重复实现任何请求细节**。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/domain/entities/week_parity.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_timetable.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';

/// 取 JSESSIONID（公共查询的每个端点都要它）。
Future<String> _jsession(CliRunContext ctx) async {
  final auth = await ctx.kernel.imsAuth();
  final result = await auth.getJsessionId();
  final id = result.fold<String?>((f) {
    throw CliException(CliErrorCode.network, '取教务会话失败：${f.message}');
  }, (v) => v);
  if (id == null || id.isEmpty) {
    throw CliException(
      CliErrorCode.notLoggedIn,
      '教务会话为空（JSESSIONID 没拿到）。',
      hint: '先 `sjxufe login`，或确认本地登录态还在（`sjxufe status`）。',
    );
  }
  return id;
}

/// 解析 `--term`：`2026,0` / `2026-0` 都吃；不给则用「当下学期」。
PublicQueryTerm _termOf(CliRunContext ctx) {
  final raw = ctx.options.opt('term');
  if (raw == null || raw.trim().isEmpty) {
    final cur = currentSchoolTerm(ctx.now, terms: wxcalOfflineToDomain());
    return PublicQueryTerm(
      xn: cur.xn,
      xqM: cur.xq,
      name: schoolTermLabel(cur.xn, cur.xq),
    );
  }
  final parsed = parseTermCode(raw);
  if (parsed == null) {
    throw CliUsageException('--term 要写成 `2026,0` 或 `2026-0`（收到 "$raw"）');
  }
  return PublicQueryTerm(
    xn: parsed.xn,
    xqM: parsed.xqM,
    name: schoolTermLabel(parsed.xn, parsed.xqM),
  );
}

Map<String, Object?> _timetableJson(PublicTimetable t) => {
  'owner': t.owner,
  'fields': [
    for (final f in t.fields) {'label': f.label, 'value': f.value},
  ],
  'subtitle': t.subtitle,
  'cellCount': t.cells.length,
  'cells': [
    for (final c in t.cells)
      {
        'weekday': c.weekday,
        'weekdayLabel': c.weekdayLabel,
        'startPeriod': c.startPeriod,
        'endPeriod': c.endPeriod,
        'weeks': c.weekLabel,
        'startWeek': c.startWeek,
        'endWeek': c.endWeek,
        'parity': c.parity.name,
        'text': c.text,
      },
  ],
  if (t.notes.isNotEmpty) 'notes': t.notes,
};

/// 该格子在第 [week] 教学周是否生效（周次区间 + 单双周，与 `ClassTime.appliesInWeek` 同口径）。
bool _cellActiveInWeek(PublicTimetableCell c, int week) {
  if (week < c.startWeek || week > c.endWeek) return false;
  return switch (c.parity) {
    WeekParity.every => true,
    WeekParity.odd => week.isOdd,
    WeekParity.even => week.isEven,
  };
}

/// `sjxufe terms` —— 列出公共查询可选学年学期。
class TermsCommand extends CliCommand {
  @override
  String get name => 'terms';

  @override
  String get summary => '公共查询可选的学年学期列表';

  @override
  String get usage => 'sjxufe terms';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final ds = await ctx.kernel.publicQueryDataSource();
    final jsession = await _jsession(ctx);
    final terms = await ds.fetchTerms(jsessionId: jsession);
    return CliCommandResult(
      {
        'count': terms.length,
        'terms': [
          for (final t in terms)
            {'code': t.code, 'xn': t.xn, 'xqM': t.xqM, 'name': t.name},
        ],
      },
      meta: {'source': 'network'},
      human: terms.map((t) => '${t.code.padRight(8)}${t.name}').join('\n'),
    );
  }
}

/// `sjxufe timetable` —— 教师 / 班级 / 教室 / 课程课表。
class TimetableCommand extends CliCommand {
  @override
  String get name => 'timetable';

  @override
  String get summary => '查教师/班级/教室/课程的课表（教务公共查询）';

  @override
  String get usage =>
      'sjxufe timetable --kind <klass|teacher|classroom|course> [过滤参数]\n'
      '            [--term 2026,0] [--campus <校区码>] [--raw]\n'
      '  --class <班级码>      / --teacher <教师码> / --course <课程码>\n'
      '  --building <楼房码>   / --room <教室码>（--kind classroom 用）\n'
      '  --department <院系码> / --major <专业码> / --grade <年级>（班级课表细化）\n'
      '  --raw  同时返回原始 HTML（排查解析问题时用）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final kind = PublicQueryKind.kindOfMenu(
      ctx.options.optOr('kind', 'klass'),
    );
    if (kind == null) {
      throw CliUsageException(
        '--kind 只认 klass / teacher / classroom / course（收到 "${ctx.options.opt('kind')}"）',
      );
    }
    final request = PublicQueryRequest(
      kind: kind,
      term: _termOf(ctx),
      campusCode: ctx.options.optOr('campus', ''),
      departmentCode: ctx.options.optOr('department', ''),
      majorCode: ctx.options.optOr('major', ''),
      classCode: ctx.options.optOr('class', ''),
      teacherCode: ctx.options.optOr('teacher', ''),
      courseCode: ctx.options.optOr('course', ''),
      buildingCode: ctx.options.optOr('building', ''),
      roomCode: ctx.options.optOr('room', ''),
      grade: ctx.options.optOr('grade', ''),
    );
    if (!request.ready) {
      throw CliUsageException(
        '${kind.title}缺少过滤条件：'
        '${switch (kind) {
          PublicQueryKind.course => '--course',
          PublicQueryKind.teacher => '--teacher',
          PublicQueryKind.classroom => '--campus',
          PublicQueryKind.klass => '--class / --major / --department / --campus 任一',
        }}',
      );
    }

    final ds = await ctx.kernel.publicQueryDataSource();
    final jsession = await _jsession(ctx);
    var effective = request;
    if (effective.pkts.isEmpty) {
      final pkts = await ds.fetchPkts(
        jsessionId: jsession,
        term: request.term,
        referer: 'https://jwxt.jxufe.edu.cn${request.kind.pagePath}',
      );
      effective = request.copyWith(pkts: pkts);
    }
    final html = await ds.queryReport(jsessionId: jsession, request: effective);
    final timetables = parsePublicTimetableReport(
      html,
      ownerPrefixes: [kind.ownerLabel],
    );

    return CliCommandResult(
      {
        'kind': kind.name,
        'term': {'code': request.term.code, 'name': request.term.name},
        'empty': isEmptyReport(html) || timetables.isEmpty,
        'count': timetables.length,
        'timetables': [for (final t in timetables) _timetableJson(t)],
        if (ctx.options.boolOf('raw')) 'html': html,
      },
      meta: {'source': 'network'},
      human: timetables.isEmpty
          ? '没有检索到记录（${kind.title}）'
          : timetables.map((t) => t.toString()).join('\n'),
    );
  }
}

/// `sjxufe free-classroom` —— 某学期某天，哪些教室是空的。
///
/// 实现 = 教室课表（`--kind classroom`）+ 本地推算：先取目标校区（可再按楼房收窄）
/// 的全部教室课表，再把「目标日 + 节次」上有课的教室扣掉。
/// ⚠ 这是**只读查询**，不发任何写操作。
class FreeClassroomCommand extends CliCommand {
  @override
  String get name => 'free-classroom';

  @override
  String get summary => '找空教室（按校区，可细化到楼房/星期/节次）';

  @override
  String get usage =>
      'sjxufe free-classroom --campus <校区码> [--building <楼房码>]\n'
      '            [--weekday 1..7] [--period 1..12] [--term 2026,0]\n'
      '  --weekday  星期几（默认今天）\n'
      '  --period   第几节（默认全部节次都算空闲即可）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final campus = ctx.options.opt('campus');
    if (campus == null || campus.trim().isEmpty) {
      throw CliUsageException(
        '缺少校区码：`sjxufe free-classroom --campus <校区码>`（校区码可用 `sjxufe terms` 同族接口查，或从 GUI 空教室页抄一个）',
      );
    }
    final weekday = ctx.options.intOpt('weekday') ?? ctx.now.weekday;
    if (weekday < 1 || weekday > 7) {
      throw CliUsageException('--weekday 只认 1..7（收到 $weekday）');
    }
    final period = ctx.options.intOpt('period');

    final request = PublicQueryRequest(
      kind: PublicQueryKind.classroom,
      term: _termOf(ctx),
      campusCode: campus,
      buildingCode: ctx.options.optOr('building', ''),
    );

    final ds = await ctx.kernel.publicQueryDataSource();
    final jsession = await _jsession(ctx);
    var effective = request;
    if (effective.pkts.isEmpty) {
      final pkts = await ds.fetchPkts(
        jsessionId: jsession,
        term: request.term,
        referer: 'https://jwxt.jxufe.edu.cn${request.kind.pagePath}',
      );
      effective = request.copyWith(pkts: pkts);
    }
    final html = await ds.queryReport(jsessionId: jsession, request: effective);
    // 教室课表里**一个 `PublicTimetable` = 一间教室**（owner 取自描述块的「教室」字段）。
    final rooms = parsePublicTimetableReport(html, ownerPrefixes: ['教室']);

    final weekInfo = resolveTeachingWeek(ctx.now, terms: wxcalOfflineToDomain());
    final teachingWeek = (weekInfo == null || weekInfo.isBeforeTerm)
        ? null
        : weekInfo.week;

    final free = <Map<String, Object?>>[];
    final busy = <String>[];
    for (final room in rooms) {
      final occupiedCells = room.cells.where((c) {
        if (c.weekday != weekday) return false;
        if (teachingWeek != null && !_cellActiveInWeek(c, teachingWeek)) {
          return false;
        }
        if (period != null) {
          return period >= c.startPeriod && period <= c.endPeriod;
        }
        return true;
      }).toList();
      if (occupiedCells.isEmpty) {
        free.add({'room': room.owner, 'subtitle': room.subtitle});
      } else {
        busy.add(room.owner);
      }
    }

    return CliCommandResult(
      {
        'term': {'code': request.term.code, 'name': request.term.name},
        'campus': campus,
        'building': request.buildingCode,
        'weekday': weekday,
        'teachingWeek': teachingWeek,
        if (period != null) 'period': period,
        'classrooms': rooms.length,
        'freeCount': free.length,
        'free': free,
      },
      meta: {'source': 'network'},
      human: free.isEmpty
          ? '没有空闲教室（星期 $weekday${period == null ? '' : ' 第 $period 节'}）'
          : '空闲教室（${free.length}/${rooms.length}）：'
                '${free.map((f) => f['room']).join('、')}',
    );
  }
}
