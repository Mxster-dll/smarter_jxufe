/// 学籍命令：`student`。
///
/// ⚠ 默认不输出证件、额外学籍编号、家庭经济及高考等敏感字段。CLI 输出可能被 agent 读入上下文
/// 或写进日志；只有用户同时指定 --show-sensitive --force 才投影这些字段。
/// AI 工具描述不接受这两个选项，因而始终不会返回敏感字段。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_my_fields.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_fields.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

/// `sjxufe student` —— 学籍信息。
class StudentCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_student_info',
      description: '从本地缓存读取本人学籍信息。可选 basic/contact/dorm/origin；敏感身份证、家庭收入、高考字段永远省略。',
      parameters: {
        'type': 'object',
        'properties': {
          'field': {'type': 'string', 'enum': ['basic', 'contact', 'dorm', 'origin']},
        },
      },
    ),
    cachedByDefault: true,
    invocation: (args) {
      final field = args['field'] is String ? (args['field'] as String).trim() : 'basic';
      if (!const {'basic', 'contact', 'dorm', 'origin'}.contains(field)) {
        throw CliUsageException('field 只认 basic / contact / dorm / origin。');
      }
      return (
        positionals: const [],
        flags: {
          'cached': 'true',
          if (field == 'contact' || field == 'origin' || field == 'dorm') 'full': 'true',
        },
      );
    },
  );

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'student';

  @override
  String get summary => '学籍信息（敏感字段需 --show-sensitive 与 --force 双确认）';

  @override
  String get usage =>
      'sjxufe student [--refresh] [--cached] [--full] [--with-data-center] [--show-sensitive --force]\n'
      '  --refresh  联网重取并覆盖本地缓存\n'
      '  --cached   只读本地缓存（等价 --no-refresh）\n'
      '  --full     额外带上联系方式/生源地等非敏感字段\n'
      '  --with-data-center  联网读取「我的」补充字段与冲突，不覆盖学籍（不能离线）\n'
      '  --show-sensitive --force  核实学籍账号并明确确认后输出敏感字段（银行账号、班主任电话另需联网且来源账号匹配）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final withDataCenter = ctx.options.boolOf('with-data-center');
    if (withDataCenter && ctx.offline) {
      throw CliUsageException('--with-data-center 需要联网，不能与 --cached / --no-refresh 一起使用。');
    }
    final showSensitive = ctx.options.boolOf('show-sensitive');
    if (showSensitive && !ctx.options.boolOf('force')) {
      throw CliUsageException(
        '提供 --show-sensitive 会输出证件、家庭、高考及已核实的敏感补充字段；必须同时提供 --force 明确确认。',
      );
    }

    final account = await ctx.ensureAccount();
    final repo = await ctx.kernel.studentInfoRepository(account: account);

    final refresh = ctx.options.boolOf('refresh') && !ctx.offline;
    StudentInfo? info;
    var source = 'cache';

    if (!refresh) {
      info = repo.getCachedStudentInfo().fold((failure) {
        if (ctx.offline && failure is StudentInfoAccountMismatch) {
          throw _accountMismatch();
        }
        return null;
      }, (i) => i);
    }
    if (info == null) {
      if (ctx.offline) {
        throw CliException(
          CliErrorCode.cacheMiss,
          '本地没有学籍缓存。',
          hint: '去掉 `--cached` 联网取一次。',
        );
      }
      final fetched = await repo.getStudentInfo(forceRefresh: refresh);
      info = fetched.fold((failure) {
        if (failure is StudentInfoAccountMismatch) throw _accountMismatch();
        throw CliException(
          CliErrorCode.network,
          '取学籍失败：${failure.message ?? '未知错误'}',
        );
      }, (i) => i);
      source = 'network';
    }
    if (info == null) {
      throw CliException(CliErrorCode.internal, '学籍数据为空（解析可能失败）。');
    }
    if (showSensitive && info.userId.trim() != account.trim()) {
      throw CliException(
        CliErrorCode.unavailable,
        '无法核实学籍所属账号，未输出敏感字段。',
        hint: '请核对账号，再运行 student --refresh。',
      );
    }

    final profile = withDataCenter ? await _loadProfile(ctx, account, info) : null;
    final profileRows = <DzjFieldMerge>[
      if (profile != null)
        for (final row in profile.fields.values)
          if (row.visible && (_profileFields.contains(row.label) ||
              (showSensitive && _sensitiveProfileFields.contains(row.label))))
            row,
    ];
    final unavailable = <String>[
      if (profile?.basicInfoAvailable == false) 'basicInfo',
      if (profile?.myFieldsAvailable == false) 'myFields',
    ];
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
        // 这些字段在 GUI「我的」页可见，但此前没有 CLI 投影。只扩充已有
        // --full 视图；证件、家庭联系人、贫困/收入、高考与照片等仍排除。
        'additional': {
          'namePinyin': info.namePinyin,
          'formerName': info.formerName,
          'birthPlace': info.birthPlace,
          'educationLevel': info.educationLevel,
          'residenceType': info.residenceType,
          'healthStatus': info.healthStatus,
          'examineeFeature': info.examineeFeature,
          'enrollDate': info.enrollDate,
          'enrollSeason': info.enrollSeason,
          'enrollMethod': info.enrollMethod,
          'previousEducation': info.prevEducation,
          'trainingMode': info.trainMode,
          'admittedMajor': info.admittedMajor,
          'trainTarget': info.trainTarget,
          'disciplineCategory': info.disciplineCategory,
          'originUnit': info.originUnit,
          'postalCode': info.postalCode,
          'foreignLanguage': info.foreignLanguage,
          'computerLevel': info.computerLevel,
          'groupInfo': info.groupInfo,
          'advisor': info.advisor,
        },
      },
      if (showSensitive)
        'sensitive': {
          'ethnicity': info.ethnicity,
          'birthDate': info.birthDate,
          'idCardNo': info.idCardNo,
          'idCardAltCode': info.idCardAltCode,
          'enrollNo': info.enrollNo,
          'registryNo': info.registryNo,
          'partyJoinDate': info.partyJoinDate,
          'contactPerson': info.contactPerson,
          'familyContact': info.familyContact,
          'familyContactPhone': info.familyContactPhone,
          'annualIncome': info.annualIncome,
          'perCapitaIncome': info.perCapitaIncome,
          'isPoor': info.isPoor,
          'povertyType': info.povertyType,
          'gaokaoNo': info.gaokaoNo,
          'gaokaoTicketNo': info.gaokaoTicketNo,
          'gaokaoScore': info.gaokaoScore,
          'cultureScore': info.cultureScore,
          'examineeTalent': info.examineeTalent,
          'examineeType': info.examineeType,
          'originMajor': info.originMajor,
          'admissionType': info.admissionType,
          'originSource': info.originSource,
        },
      if (profile != null)
        'dataCenter': {
          'fields': {
            for (final row in profileRows)
              row.label: {
                'value': row.value,
                'local': row.localValue,
                'remote': row.remoteValue,
                'source': row.source,
                'state': row.state.name,
              },
          },
          'unavailableSources': unavailable,
        },
      'omittedFields': [
        if (full && !showSensitive) ...const [
              'idCardNo / idCardAltCode（证件号码）',
              'enrollNo / registryNo / partyJoinDate（额外学籍编号及入党团时间）',
              'familyContact / familyContactPhone / contactPerson（家庭联系人）',
              'annualIncome / perCapitaIncome / isPoor / povertyType（家庭经济信息）',
              'gaokaoScore / gaokaoNo / gaokaoTicketNo / cultureScore（高考信息）',
              'examineeType / originMajor / admissionType / originSource（生源与招生分类）',
        ],
        if (withDataCenter && !showSensitive)
          '银行账号 / 班主任电话（敏感补充字段）',
        if (full || showSensitive)
          'idPhotoPath / idPhotoFront / photo / graduationPhoto（照片与路径）',
      ],
    };

    return CliCommandResult(
      data,
      meta: {'source': source},
      human: [
        '${info.name}（${data['studentId']}）',
        '${info.college} · ${info.major}${info.majorDirection.isEmpty ? '' : '（${info.majorDirection}）'} · ${info.className}',
        '年级 ${info.enrollYear}｜培养层次 ${info.trainLevel}｜学制 ${info.studyYears} 年',
        '辅导员 ${info.advisor}｜宿舍 ${info.dormName}',
        if (profile != null) ...[
          '── 数据中心补充信息 ──',
          if (unavailable.isNotEmpty)
            '未取得：${unavailable.map((s) => s == 'basicInfo' ? '学工系统' : '个人首页／住宿信息').join('、')}',
          for (final row in profileRows)
            if (row.remoteValue.isNotEmpty)
              '${row.label}：${row.value}${row.isConflict ? '（冲突：${row.source}为 ${row.remoteValue}）' : '（${row.source}）'}',
        ],
      ].join('\n'),
    );
  }
}

CliException _accountMismatch() => CliException(
  CliErrorCode.unavailable,
  StudentInfoAccountMismatch.description,
  hint: '请核对账号，再运行 student --refresh。',
);

Future<StudentProfileFields> _loadProfile(
  CliRunContext ctx,
  String account,
  StudentInfo info,
) async {
  final repository = ctx.kernel.dataCenterRepository(account: account);
  Future<Map<String, String>> read({required bool basic}) async {
    try {
      final repo = await repository;
      return basic
          ? await repo.fetchBasicInfo(account, allowMfa: false)
          : await repo.fetchMyFields(account, allowMfa: false);
    } catch (_) {
      // These are independent optional sources; no upstream error bodies go to stdout.
      return const {};
    }
  }

  final sources = await Future.wait([read(basic: true), read(basic: false)]);
  return mergeStudentProfileFields(
    info: info, account: account, basicInfo: sources[0], myFields: sources[1],
  );
}

// Positive lists: new upstream fields are not exposed by default, even with consent.
const _profileFields = {
  '姓名', '一卡通号', '学号', '性别', '所属校区', '所属单位', '所属专业', '所属班级', '所在年级',
  '培养层次', '学生身份', '学生类型', '是否预科生', '预计毕业日期', '担任职务', '获得奖励', '当前状态',
  '学籍状态', '班主任', '宿舍评分',
};

const _sensitiveProfileFields = {
  '出生日期', '民族', '政治面貌', '籍贯', '家庭住址', '证件类型', '证件号码', '手机号码', '电子邮箱',
  '考生号', '考生类别', '通知书号', '录取批次', '录取时间', '录取成绩', '录取志愿', '录取专业',
  '毕业中学', '宿舍地址', '银行账号', '班主任电话',
};
