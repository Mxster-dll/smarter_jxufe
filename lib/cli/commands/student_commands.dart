/// 学籍命令：`student`。
///
/// ⚠ **隐私口径**（与 GUI 的 AI 工具同一条纪律）：身份证号、家庭收入、高考分数
/// 这类字段**一律不输出**。CLI 的输出会被 agent 读进上下文、可能被贴进日志，
/// 比界面更容易外泄，因此这里比界面更严 —— 只给「我是谁 / 哪个学院专业班级 /
/// 宿舍辅导员」这类必要信息。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

/// `sjxufe student` —— 学籍信息。
class StudentCommand extends CliCommand {
  @override
  String get name => 'student';

  @override
  String get summary => '学籍信息（姓名/学院/专业/班级/宿舍/辅导员；敏感字段不输出）';

  @override
  String get usage =>
      'sjxufe student [--refresh] [--cached] [--full]\n'
      '  --refresh  联网重取并覆盖本地缓存\n'
      '  --cached   只读本地缓存（等价 --no-refresh）\n'
      '  --full     额外带上联系方式/生源地等「非身份标识」字段';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final repo = await ctx.kernel.studentInfoRepository(account: account);

    final refresh = ctx.options.boolOf('refresh') && !ctx.offline;
    StudentInfo? info;
    var source = 'cache';

    if (!refresh) {
      info = repo.getCachedStudentInfo().fold((_) => null, (i) => i);
    }
    if (info == null) {
      if (ctx.offline) {
        throw CliException(
          CliErrorCode.cacheMiss,
          '本地没有学籍缓存。',
          hint: '去掉 `--cached` 联网取一次。',
        );
      }
      final fetched = await repo.getStudentInfo();
      final failure = fetched.fold<Object?>((f) => f, (_) => null);
      if (failure != null) {
        throw CliException(
          CliErrorCode.network,
          '取学籍失败：${(failure as dynamic).message ?? failure}',
        );
      }
      info = fetched.fold((_) => null, (i) => i);
      source = 'network';
    }
    if (info == null) {
      throw CliException(CliErrorCode.internal, '学籍数据为空（解析可能失败）。');
    }

    final full = ctx.options.boolOf('full');
    final data = <String, Object?>{
      'name': info.name,
      'studentId': info.studentId.isEmpty ? info.serialNo : info.studentId,
      'serialNo': info.serialNo,
      'gender': info.gender,
      'college': info.college,
      'major': info.major,
      'majorDirection': info.majorDirection,
      'className': info.className,
      'enrollYear': info.enrollYear,
      'trainLevel': info.trainLevel,
      'studyYears': info.studyYears,
      'advisor': info.advisor,
      'dorm': {
        'name': info.dormName,
        'info': info.dormInfo,
        if (full) 'phone': info.dormPhone,
      },
      if (full) ...{
        'contact': {
          'phone': info.phone,
          'email': info.email,
          'address': info.address,
        },
        'origin': {
          'hometown': info.hometown,
          'province': info.originProvince,
          'place': info.originPlace,
          'politicalStatus': info.politicalStatus,
        },
      },
      'omittedFields': full
          ? const [
              'idCardNo（身份证号）',
              'annualIncome / perCapitaIncome（家庭收入）',
              'gaokaoScore / gaokaoNo（高考分数与考生号）',
            ]
          : const [],
    };

    return CliCommandResult(
      data,
      meta: {'source': source},
      human: [
        '${info.name}（${data['studentId']}）',
        '${info.college} · ${info.major}${info.majorDirection.isEmpty ? '' : '（${info.majorDirection}）'} · ${info.className}',
        '年级 ${info.enrollYear}｜培养层次 ${info.trainLevel}｜学制 ${info.studyYears} 年',
        '辅导员 ${info.advisor}｜宿舍 ${info.dormName}',
      ].join('\n'),
    );
  }
}
