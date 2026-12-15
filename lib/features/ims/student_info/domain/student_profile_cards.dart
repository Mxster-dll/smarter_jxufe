import 'package:smarter_jxufe/features/data_center/domain/dzj_my_fields.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_fields.dart';

typedef StudentProfileHeader = ({
  String name,
  String college,
  String className,
  String userId,
  String studentId,
});

/// Raw school values shown in the GUI profile header.
StudentProfileHeader studentProfileHeader(StudentInfo info) => (
  name: info.name,
  college: info.college,
  className: info.className,
  userId: info.userId,
  studentId: info.studentId,
);

enum StudentProfileColumn { left, right }

typedef StudentProfileCard = ({
  String title,
  StudentProfileColumn column,
  List<StudentProfileRow> rows,
});

class StudentProfileRow {
  const StudentProfileRow(this.label, this.merge);

  final String label;
  final DzjFieldMerge merge;

  String get value => dzjFieldDisplayValue(merge.local, merge);
  String get displayText => value.isEmpty ? dzjEmptyFieldText : value;
}

/// Cards in narrow-screen order; each column keeps its own relative order.
/// The caller chooses what it may disclose. Filter before exposing row state,
/// conflict details or source metadata. The incoming merges already verify identity.
List<StudentProfileCard> studentProfileCards({
  required StudentInfo info,
  required String account,
  required Map<String, DzjFieldMerge> fields,
  required bool showSensitiveLocal,
  bool Function(String)? allowCenterField,
}) {
  final i = info;
  StudentProfileRow? row(
    String label, {
    String? publicLocal,
    String? sensitiveLocal,
    String? center,
    bool onlyWhenPresent = false,
  }) {
    if (sensitiveLocal != null && !showSensitiveLocal) return null;
    final local = sensitiveLocal ?? publicLocal;
    final allowCenter = center != null && (allowCenterField?.call(center) ?? true);
    if (local == null && !allowCenter) return null;
    final approved = allowCenter ? fields[center] : null;
    final merge = DzjFieldMerge(
      label: center ?? label,
      local: local ?? '',
      remote: approved?.remote ?? '',
      source: approved?.source ?? '',
    );
    if (onlyWhenPresent && !merge.visible) return null;
    return StudentProfileRow(label, merge);
  }

  StudentProfileCard card(
    String title,
    StudentProfileColumn column,
    List<StudentProfileRow?> rows,
  ) => (title: title, column: column, rows: List.unmodifiable(rows.whereType<StudentProfileRow>()));

  const left = StudentProfileColumn.left;
  const right = StudentProfileColumn.right;
  return List.unmodifiable([
    card('身份信息', left, [
      row('姓名', publicLocal: i.name, center: '姓名'),
      row('拼音', publicLocal: i.namePinyin),
      row('曾用名', publicLocal: i.formerName),
      row('性别', publicLocal: i.gender, center: '性别'),
      row('民族', sensitiveLocal: i.ethnicity, center: '民族'),
      row('出生日期', sensitiveLocal: i.birthDate, center: '出生日期'),
      row('出生地', publicLocal: i.birthPlace),
    ]),
    card('学籍标识', right, [
      row('一卡通号', publicLocal: studentProfileCardNumber(info: i, account: account), center: '一卡通号'),
      row('序号', publicLocal: i.serialNo),
      row('学号', publicLocal: i.studentId, center: '学号'),
      row('入学号', sensitiveLocal: i.enrollNo),
      row('银行账号', center: '银行账号'),
    ]),
    card('入学培养', left, [
      row('入学年级', publicLocal: i.enrollYear, center: '所在年级'),
      // 教务「4」和数据中心「4年制」只是写法不同，不接成冲突。
      row('学制', publicLocal: i.studyYears.isNotEmpty ? '${i.studyYears}年' : ''),
      row('报到时间', publicLocal: i.enrollDate),
      row('招生季节', publicLocal: i.enrollSeason),
      row('入学方式', publicLocal: i.enrollMethod),
      row('入学前学历', publicLocal: i.prevEducation),
      row('培养层次', publicLocal: i.trainLevel, center: '培养层次'),
      row('培养方式', publicLocal: i.trainMode),
      row('考生类别', sensitiveLocal: i.examineeType, center: '考生类别'),
      row('录取专业', publicLocal: i.admittedMajor, center: '录取专业'),
      row('录取时间', center: '录取时间'),
      row('预计毕业日期', center: '预计毕业日期'),
      row('毕业中学', center: '毕业中学'),
    ]),
    card('学院专业', right, [
      row('院系', publicLocal: i.college, center: '所属单位'),
      row('专业', publicLocal: i.major, center: '所属专业'),
      row('专业方向', publicLocal: i.majorDirection),
      row('班级', publicLocal: i.className, center: '所属班级'),
      row('学科门类', publicLocal: i.disciplineCategory),
      row('所属校区', center: '所属校区'),
      row('宿舍名称', publicLocal: i.dormName),
      row('宿舍信息', publicLocal: i.dormInfo, center: '宿舍地址'),
      row('宿舍评分', center: '宿舍评分', onlyWhenPresent: true),
    ]),
    card('证件信息', left, [
      row('身份证号', sensitiveLocal: i.idCardNo, center: '证件号码'),
      row('证件类型', center: '证件类型'),
      row('身份证别码', sensitiveLocal: i.idCardAltCode),
      row('身份证照片', sensitiveLocal: i.idPhotoPath),
      row('身份证正面', sensitiveLocal: i.idPhotoFront),
    ]),
    card('联系方式', right, [
      row('电话', publicLocal: i.phone, center: '手机号码'),
      row('邮箱', publicLocal: i.email, center: '电子邮箱'),
      row('通讯地址', publicLocal: i.address),
      row('家庭住址', center: '家庭住址'),
      row('邮编', publicLocal: i.postalCode),
      row('籍贯', publicLocal: i.hometown, center: '籍贯'),
      row('生源省份', publicLocal: i.originProvince),
      row('生源地', publicLocal: i.originPlace),
      row('生源地单位', publicLocal: i.originUnit),
      row('班主任', center: '班主任', onlyWhenPresent: true),
      row('班主任电话', center: '班主任电话', onlyWhenPresent: true),
    ]),
    card('学籍状态', left, [
      row('政治面貌', publicLocal: i.politicalStatus, center: '政治面貌'),
      row('文化程度', publicLocal: i.educationLevel),
      row('户口性质', publicLocal: i.residenceType),
      row('健康状况', publicLocal: i.healthStatus),
      row('考生特征', publicLocal: i.examineeFeature),
      row('学生身份', center: '学生身份'),
      row('学生类型', center: '学生类型'),
      row('是否预科生', center: '是否预科生'),
      row('当前状态', center: '当前状态'),
      row('学籍状态', center: '学籍状态'),
    ]),
    card('家庭联系', right, [
      row('联系人', sensitiveLocal: i.contactPerson),
      row('家庭联系人', sensitiveLocal: i.familyContact),
      row('家庭联系人方式', sensitiveLocal: i.familyContactPhone),
      row('宿舍电话', publicLocal: i.dormPhone),
    ]),
    card('高考信息', left, [
      row('考生号', sensitiveLocal: i.gaokaoNo, center: '考生号'),
      row('准考证号', sensitiveLocal: i.gaokaoTicketNo),
      row('高考总分', sensitiveLocal: i.gaokaoScore),
      // 数据中心「录取成绩」不是教务「高考总分」。
      row('录取成绩', center: '录取成绩'),
      row('录取批次', center: '录取批次'),
      row('录取志愿', center: '录取志愿'),
      row('通知书号', center: '通知书号'),
      row('文化成绩', sensitiveLocal: i.cultureScore),
      row('考生特长', sensitiveLocal: i.examineeTalent),
      row('生源专业', sensitiveLocal: i.originMajor),
      row('招生省市类型', sensitiveLocal: i.admissionType),
      row('培养对象', publicLocal: i.trainTarget),
      row('生源来源', sensitiveLocal: i.originSource),
    ]),
    card('其他信息', right, [
      row('辅导员', publicLocal: i.advisor),
      row('担任职务', center: '担任职务'),
      row('获得奖励', center: '获得奖励'),
      row('是否贫困', sensitiveLocal: i.isPoor),
      row('贫困类型', sensitiveLocal: i.povertyType),
      row('入党团时间', sensitiveLocal: i.partyJoinDate),
      row('年总收入', sensitiveLocal: i.annualIncome),
      row('人均收入', sensitiveLocal: i.perCapitaIncome),
      row('学籍卡编号', sensitiveLocal: i.registryNo),
      row('外语语种', publicLocal: i.foreignLanguage),
      row('计算机等级', publicLocal: i.computerLevel),
      row('所属集团', publicLocal: i.groupInfo),
    ]),
  ]);
}
