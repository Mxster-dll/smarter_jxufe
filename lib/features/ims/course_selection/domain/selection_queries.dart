import 'selection_models.dart';

/// 条件值对象：可选课程列表的远端查询字段与 provider family key。
class OptionalCourseQuery {
  const OptionalCourseQuery({
    required this.channel,
    required this.scope,
    this.keyword = '',
    this.njzy = '',
    this.department = '',
    this.onlyWithVacancy = true,
  });

  final SelectionChannel channel;
  final String scope;
  final String keyword;
  final String njzy;
  final String department;
  final bool onlyWithVacancy;

  OptionalCourseQuery copyWith({
    SelectionChannel? channel,
    String? scope,
    String? keyword,
    String? njzy,
    String? department,
    bool? onlyWithVacancy,
  }) => OptionalCourseQuery(
    channel: channel ?? this.channel,
    scope: scope ?? this.scope,
    keyword: keyword ?? this.keyword,
    njzy: njzy ?? this.njzy,
    department: department ?? this.department,
    onlyWithVacancy: onlyWithVacancy ?? this.onlyWithVacancy,
  );

  @override
  bool operator ==(Object other) =>
      other is OptionalCourseQuery &&
      other.channel == channel &&
      other.scope == scope &&
      other.keyword == keyword &&
      other.njzy == njzy &&
      other.department == department &&
      other.onlyWithVacancy == onlyWithVacancy;

  @override
  int get hashCode =>
      Object.hash(channel, scope, keyword, njzy, department, onlyWithVacancy);

  @override
  String toString() =>
      'OptionalCourseQuery(${channel.name}, $scope, "$keyword", njzy="$njzy", yxb="$department", 限未选满=$onlyWithVacancy)';
}

/// 年级/专业级联下拉的查询条件。
class GradeMajorQuery {
  const GradeMajorQuery({
    required this.channel,
    required this.scope,
    this.department = '',
  });

  final SelectionChannel channel;
  final String scope;
  final String department;

  @override
  bool operator ==(Object other) =>
      other is GradeMajorQuery &&
      other.channel == channel &&
      other.scope == scope &&
      other.department == department;

  @override
  int get hashCode => Object.hash(channel, scope, department);

  @override
  String toString() =>
      'GradeMajorQuery(${channel.name}, $scope, yxb="$department")';
}

/// 教学班列表的查询条件。
class CourseSectionQuery {
  const CourseSectionQuery({
    required this.channel,
    required this.internalCode,
    required this.courseName,
    this.scope,
  });

  final SelectionChannel channel;
  final String internalCode;
  final String courseName;
  final String? scope;

  @override
  bool operator ==(Object other) =>
      other is CourseSectionQuery &&
      other.channel == channel &&
      other.internalCode == internalCode &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(channel, internalCode, scope);

  @override
  String toString() => 'CourseSectionQuery($internalCode)';
}
