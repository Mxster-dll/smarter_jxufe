/// 学籍命令：`student`。
///
/// ⚠ 默认不输出证件、额外学籍编号、家庭经济及高考等敏感字段。CLI 输出可能被 agent 读入上下文
/// 或写进日志；只有用户同时指定 --show-sensitive --force 才投影这些字段。
/// AI 工具描述不接受这两个选项，因而始终不会返回敏感字段。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_my_fields.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_cards.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_fields.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/kernel/student_info_read.dart';

/// `sjxufe student` —— 学籍信息。
class StudentCommand extends CliCommand {
  static const platformArgv = ['student', '--profile-cards'];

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
      'sjxufe student [--refresh] [--cached] [--full] [--profile-cards] [--with-data-center] [--show-sensitive --force]\n'
      '  标识：cardNumber（一卡通号）、serialNo（教务序号）、registeredStudentId（学号，缺失为 null）\n'
      '  --refresh  联网重取并覆盖本地缓存\n'
      '  --cached   只读本地缓存（等价 --no-refresh）\n'
      '  --full     额外带上联系方式/生源地等非敏感字段\n'
      '  --profile-cards  输出 GUI「我的」的身份头部、头像形态及学籍卡片（可离线）\n'
      '  --with-data-center  联网读取「我的」补充字段与冲突，不覆盖学籍（不能离线）\n'
      '  --show-sensitive --force  核实学籍账号并明确确认后输出敏感字段（证件照片字段也仅在此确认后返回；银行账号、班主任电话另需联网且来源账号匹配）';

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
    final refresh = ctx.options.boolOf('refresh') && !ctx.offline;
    final read = await ctx.kernel.readStudentInfo(
      account: account,
      offline: ctx.offline,
      refresh: refresh,
    );
    if (read.status == StudentInfoReadStatus.accountMismatch) {
      throw _accountMismatch();
    }
    if (read.status == StudentInfoReadStatus.cacheMiss) {
      throw CliException(
        CliErrorCode.cacheMiss,
        '本地没有学籍缓存。',
        hint: '去掉 `--cached` 联网取一次。',
      );
    }
    if (read.status == StudentInfoReadStatus.failed) {
      throw CliException(
        CliErrorCode.network,
        '取学籍失败：${read.failureMessage ?? '未知错误'}',
      );
    }
    final info = read.info;
    final source = read.source ?? 'cache';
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
    bool allowCenterField(String label) => _profileFields.contains(label) ||
        (showSensitive && _sensitiveProfileFields.contains(label));
    final profileRows = <DzjFieldMerge>[
      if (profile != null)
        for (final row in profile.fields.values)
          if (row.visible && allowCenterField(row.label)) row,
    ];
    final withCards = ctx.options.boolOf('profile-cards');
    final cards = withCards ? studentProfileCards(
      info: info,
      account: account,
      fields: profile?.fields ?? const {},
      showSensitiveLocal: showSensitive,
      allowCenterField: allowCenterField,
    ) : null;
    final header = withCards ? studentProfileHeader(info) : null;
    final avatar = header == null ? null : resolveAvatarKind(
      hasFile: await _hasProfileAvatar(ctx, account),
      displayName: header.name,
    );
    final unavailable = <String>[
      if (profile?.basicInfoAvailable == false) 'basicInfo',
      if (profile?.myFieldsAvailable == false) 'myFields',
    ];
    final full = ctx.options.boolOf('full');
    final cardNumber = studentProfileCardNumber(info: info, account: account);
    final registeredStudentId = info.studentId.isEmpty ? null : info.studentId;
    final hasIdPhoto = showSensitive && info.idPhotoPath.trim().isNotEmpty;
    final hasIdPhotoFront = showSensitive && info.idPhotoFront.trim().isNotEmpty;
    final data = <String, Object?>{
      'name': info.name,
      'cardNumber': cardNumber,
      // 保留历史回填；只需要真实学号的调用方应读取 registeredStudentId。
      'studentId': registeredStudentId ?? info.serialNo,
      'registeredStudentId': registeredStudentId,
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
      if (showSensitive)
        'documentPhotoStatus': {
          'hasIdPhoto': hasIdPhoto,
          'hasIdPhotoFront': hasIdPhotoFront,
        },
      if (showSensitive)
        'documentPhotos': {
          'idPhotoPath': info.idPhotoPath,
          'idPhotoFront': info.idPhotoFront,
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
                'valueSource': row.usesCenterValue ? 'dataCenter' : 'local',
              },
          },
          'unavailableSources': unavailable,
        },
      if (header != null && avatar != null)
        'profileHeader': {
          'name': header.name,
          'college': header.college,
          'className': header.className,
          'userId': header.userId,
          'studentId': header.studentId,
          'avatar': {
            'kind': avatar.kind.name,
            'initial': avatar.initial.isEmpty ? null : avatar.initial,
          },
        },
      if (cards != null) 'profileCards': cards.map(_studentCardJson).toList(),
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
        if (full && !showSensitive)
          'idPhotoPath / idPhotoFront / photo / graduationPhoto（照片与路径）',
      ],
    };

    final human = <String>[
      info.name,
      if (info.gender.trim().isNotEmpty) '性别：${info.gender.trim()}',
      if (cardNumber.isNotEmpty) '一卡通号：$cardNumber',
      if (info.serialNo.isNotEmpty) '序号：${info.serialNo}',
      if (registeredStudentId != null) '学号：$registeredStudentId',
      '${info.college} · ${info.major}${info.majorDirection.isEmpty ? '' : '（${info.majorDirection}）'} · ${info.className}',
      '年级 ${info.enrollYear}｜培养层次 ${info.trainLevel}｜学制 ${info.studyYears} 年',
      '辅导员 ${info.advisor}｜宿舍 ${info.dormName}',
      if (!full && info.dormInfo.trim().isNotEmpty) '宿舍信息：${info.dormInfo}',
      if (full) ...[
        ..._studentHumanSection('宿舍信息', data['dorm'], _dormLabels),
        ..._studentHumanSection('联系方式', data['contact'], _contactLabels),
        ..._studentHumanSection('生源信息', data['origin'], _originLabels),
        ..._studentHumanSection('补充学籍', data['additional'], _additionalLabels),
      ],
      if (showSensitive) ...[
        ..._studentHumanSection('敏感学籍', data['sensitive'], _sensitiveLabels),
        '身份证照片：${info.idPhotoPath}',
        '身份证正面：${info.idPhotoFront}',
      ],
    ];
    if (profile != null) {
      final supplement = [
        if (unavailable.isNotEmpty)
          '未取得：${unavailable.map((s) => s == 'basicInfo' ? '学工系统' : '个人首页／住宿信息').join('、')}',
        for (final row in profileRows)
          if (row.remoteValue.isNotEmpty) _studentProfileHumanRow(row),
      ].where((line) => !human.contains(line)).toList();
      if (supplement.isNotEmpty) {
        human.addAll(['── 数据中心补充信息 ──', ...supplement]);
      }
    }
    final cardText = cards == null ? null : [
      if (header != null && avatar != null) ...[
        '── 我的 ──',
        if (header.name.isNotEmpty) '姓名：${header.name}',
        if (header.college.isNotEmpty) '学院：${header.college}',
        if (header.className.isNotEmpty) '班级：${header.className}',
        if (header.userId.isNotEmpty) '一卡通号：${header.userId}',
        if (header.studentId.isNotEmpty) '学号：${header.studentId}',
        '头像：${switch (avatar.kind) {
          AvatarKind.image => '本地图片',
          AvatarKind.initial => '姓名首字（${avatar.initial}）',
          AvatarKind.placeholder => '通用图标',
        }}',
      ],
      if (unavailable.isNotEmpty)
        '未取得：${unavailable.map((s) => s == 'basicInfo' ? '学工系统' : '个人首页／住宿信息').join('、')}',
      for (final card in cards) ...[
        '── ${card.title} ──',
        for (final row in card.rows)
          _studentProfileHumanRow(row.merge, label: row.label, value: row.displayText),
      ],
    ];
    return CliCommandResult(
      data,
      meta: {'source': source},
      human: (cardText ?? human).join('\n'),
    );
  }
}

Future<bool> _hasProfileAvatar(CliRunContext ctx, String account) async {
  try {
    return await ctx.kernel.hasAccountAvatarFile(account);
  } catch (_) {
    // Avatar storage is optional; an unsaved account or a failed local read
    // falls back to the school name without hiding the profile itself.
    ctx.log('无法读取本机头像，按学籍姓名回退。');
    return false;
  }
}

Map<String, Object?> _studentCardJson(StudentProfileCard card) => {
  'title': card.title,
  'column': card.column.name,
  'rows': [
    for (final row in card.rows) {
      'label': row.label,
      'value': row.value,
      'displayText': row.displayText,
      'local': row.merge.local,
      'remote': row.merge.remote,
      'source': row.merge.source,
      'state': row.merge.state.name,
      'valueSource': row.value.isEmpty ? null :
          row.merge.usesCenterValue ? 'dataCenter' : 'local',
    },
  ],
};

String _studentProfileHumanRow(DzjFieldMerge row, {String? label, String? value}) {
  final shown = '${label ?? row.label}：${value ?? row.value}';
  return switch (row.state) {
    DzjFieldState.conflict =>
      '$shown（冲突：${row.source}为 ${row.remoteValue}）',
    DzjFieldState.fromCenter => '$shown（${row.source}）',
    _ => shown,
  };
}

Iterable<String> _studentHumanSection(
  String title,
  Object? fields,
  Map<String, String> labels,
) sync* {
  if (fields is! Map<String, String>) return;
  var hasHeading = false;
  for (final entry in labels.entries) {
    final value = fields[entry.key];
    if (value == null || value.trim().isEmpty) continue;
    if (!hasHeading) {
      yield '── $title ──';
      hasHeading = true;
    }
    yield '${entry.value}：$value';
  }
}

const _dormLabels = {'info': '宿舍信息', 'phone': '宿舍电话'};

const _contactLabels = {'phone': '电话', 'email': '邮箱', 'address': '通讯地址'};

const _originLabels = {
  'hometown': '籍贯',
  'province': '生源省份',
  'place': '生源地',
  'politicalStatus': '政治面貌',
};

const _additionalLabels = {
  'namePinyin': '拼音',
  'formerName': '曾用名',
  'birthPlace': '出生地',
  'educationLevel': '文化程度',
  'residenceType': '户口性质',
  'healthStatus': '健康状况',
  'examineeFeature': '考生特征',
  'enrollDate': '报到时间',
  'enrollSeason': '招生季节',
  'enrollMethod': '入学方式',
  'previousEducation': '入学前学历',
  'trainingMode': '培养方式',
  'admittedMajor': '录取专业',
  'trainTarget': '培养对象',
  'disciplineCategory': '学科门类',
  'originUnit': '生源地单位',
  'postalCode': '邮编',
  'foreignLanguage': '外语语种',
  'computerLevel': '计算机等级',
  'groupInfo': '所属集团',
};

const _sensitiveLabels = {
  'ethnicity': '民族',
  'birthDate': '出生日期',
  'idCardNo': '身份证号',
  'idCardAltCode': '身份证别码',
  'enrollNo': '入学号',
  'registryNo': '学籍卡编号',
  'partyJoinDate': '入党团时间',
  'contactPerson': '联系人',
  'familyContact': '家庭联系人',
  'familyContactPhone': '家庭联系人方式',
  'annualIncome': '年总收入',
  'perCapitaIncome': '人均收入',
  'isPoor': '是否贫困',
  'povertyType': '贫困类型',
  'gaokaoNo': '考生号',
  'gaokaoTicketNo': '准考证号',
  'gaokaoScore': '高考总分',
  'cultureScore': '文化成绩',
  'examineeTalent': '考生特长',
  'examineeType': '考生类别',
  'originMajor': '生源专业',
  'admissionType': '招生省市类型',
  'originSource': '生源来源',
};

CliException _accountMismatch() => CliException(
  CliErrorCode.unavailable,
  '学籍数据与所选账号不符。',
  hint: '请核对账号，再运行 student --refresh。',
);

Future<StudentProfileFields> _loadProfile(
  CliRunContext ctx,
  String account,
  StudentInfo info,
) async {
  final sources = await ctx.kernel.studentProfileSources(account);
  return mergeStudentProfileFields(
    info: info,
    account: account,
    basicInfo: sources.basicInfo,
    myFields: sources.myFields,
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
