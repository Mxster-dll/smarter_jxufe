import 'dart:convert';

import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';

const classroomAliasesBoxName = 'classroomAliases';
const classroomAliasesTableKey = 'table';
const classroomAliasUserSource = '用户登记';

ClassroomAliasTable decodeClassroomAliases(String? raw) {
  if (raw == null) return const ClassroomAliasTable.empty();
  try {
    return ClassroomAliasTable.fromJson(jsonDecode(raw));
  } catch (_) {
    return const ClassroomAliasTable.empty();
  }
}

String encodeClassroomAliases(ClassroomAliasTable table) =>
    jsonEncode(table.toJson());
