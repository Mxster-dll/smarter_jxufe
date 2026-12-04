import 'package:smarter_jxufe/features/data_center/domain/dzj_basic_info.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_my_fields.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

/// The profile card number is the selected account, falling back to IMS.
String studentProfileCardNumber({required StudentInfo info, required String account}) {
  final selected = account.trim();
  return selected.isNotEmpty ? selected : info.userId.trim();
}

/// The data-center portion of the student profile, independent of presentation.
StudentProfileFields mergeStudentProfileFields({
  required StudentInfo info,
  required String account,
  required Map<String, String> basicInfo,
  required Map<String, String> myFields,
}) {
  final selected = account.trim();
  final imsAccount = info.userId.trim();
  // Do not combine the current account's data center with a stale IMS profile.
  final sameProfile = selected.isNotEmpty &&
      (imsAccount.isEmpty || imsAccount == selected);
  final formAvailable = sameProfile && basicInfo['一卡通号']?.trim() == selected;
  final homeCard = myFields['一卡通号']?.trim() ?? '';
  final homeIdentityVerified = sameProfile && homeCard == selected;
  final homeAvailable = sameProfile && myFields.isNotEmpty &&
      (homeCard.isEmpty || homeIdentityVerified);

  final local = <String, String>{
    '姓名': info.name,
    '一卡通号': studentProfileCardNumber(info: info, account: account),
    '学号': info.studentId,
    '性别': info.gender,
    '出生日期': info.birthDate,
    '民族': info.ethnicity,
    '政治面貌': info.politicalStatus,
    '籍贯': info.hometown,
    '证件号码': info.idCardNo,
    '所属单位': info.college,
    '所属专业': info.major,
    '所属班级': info.className,
    '所在年级': info.enrollYear,
    '培养层次': info.trainLevel,
    '考生号': info.gaokaoNo,
    '考生类别': info.examineeType,
    '录取专业': info.admittedMajor,
    '手机号码': info.phone,
    '电子邮箱': info.email,
    '宿舍地址': info.dormInfo,
  };

  final home = <String, DzjMyField>{
    for (final field in DzjMyField.values)
      if (field != DzjMyField.college) field.label: field,
  };
  final labels = <String>{
    ...home.keys,
    for (final field in dzjBasicFields)
      if (field.label != '学制') field.label,
  };
  final rows = <String, DzjFieldMerge>{};
  for (final label in labels) {
    final fromForm = formAvailable ? _nonEmpty(basicInfo[label]) : null;
    final homeField = home[label];
    // The public-facing name/score rows can survive a failed identity block,
    // but the teacher's contact number cannot.
    final fromHome = homeAvailable && homeField != null &&
        (homeField != DzjMyField.headTeacherPhone || homeIdentityVerified)
        ? _nonEmpty(myFields[label])
        : null;
    rows[label] = DzjFieldMerge(
      label: label,
      local: local[label] ?? '',
      remote: fromForm ?? fromHome ?? '',
      source: fromForm != null ? dzjBasicInfoSource :
          fromHome != null ? homeField!.source : '',
    );
  }
  return (
    fields: Map.unmodifiable(rows),
    basicInfoAvailable: formAvailable,
    myFieldsAvailable: homeAvailable,
  );
}

typedef StudentProfileFields = ({
  Map<String, DzjFieldMerge> fields,
  bool basicInfoAvailable,
  bool myFieldsAvailable,
});

String? _nonEmpty(String? value) {
  final trimmed = value?.replaceAll('　', ' ').trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
