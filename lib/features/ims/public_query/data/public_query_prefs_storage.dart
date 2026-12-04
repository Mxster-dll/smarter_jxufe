/// Shared storage format for public-query preferences.
library;

import 'dart:convert';

import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';

/// 存储 box 名（与 `myCampusPrefs`、`tsgxsPrefs` 等分开）。
const publicQueryPrefsBoxName = 'publicQueryPrefs';

/// 单 key（值是整份偏好的 JSON；「未设置」= 该 key 不存在）。
const publicQueryPrefsKey = 'defaults';

/// 默认教学楼：**必须连它的校区一起记**（楼房码只在所属校区内有意义，实测
/// `MsSchoolArea_LF` 的 `lf_m` 是按校区过滤的）。
class PublicQueryBuilding {
  /// 校区码（`MsSchoolArea` 的 code，如 `3`）。
  final String campusCode;

  /// 校区显示名（如 `麦庐园校区`）——只为在设置页里显示得完整。
  final String campusName;

  /// 楼房码（`MsSchoolArea_LF` 的 code，如 `35`）。
  final String buildingCode;

  /// 楼房显示名（如 `白云楼`）。
  final String buildingName;

  const PublicQueryBuilding({
    required this.campusCode,
    required this.campusName,
    required this.buildingCode,
    required this.buildingName,
  });

  /// 名称可省略，展示时仍能识别所选校区及楼房。
  String get label {
    final campus = campusName.isEmpty ? campusCode : campusName;
    final building = buildingName.isEmpty ? buildingCode : buildingName;
    if (campus.isEmpty) return building;
    if (building.isEmpty) return campus;
    return '$campus · $building';
  }

  /// 三项足以定位一栋楼（校区/楼房码 + 名字）；名字缺失时仍可用（只是显示得朴素）。
  bool get isUsable => buildingCode.trim().isNotEmpty;

  /// Only preselect a building still listed for the selected campus.
  String? codeInCampus(String campus, Iterable<String> availableCodes) =>
      campus == campusCode && availableCodes.contains(buildingCode)
      ? buildingCode
      : null;

  Map<String, Object?> toJson() => {
    'campusCode': campusCode,
    'campusName': campusName,
    'buildingCode': buildingCode,
    'buildingName': buildingName,
  };

  /// 容错解析：非 Map / 楼房码缺失 → null（**不猜**，宁可当没设过）。
  static PublicQueryBuilding? fromJson(Object? value) {
    if (value is! Map) return null;
    final campusCode = '${value['campusCode'] ?? ''}'.trim();
    final campusName = '${value['campusName'] ?? ''}'.trim();
    final buildingCode = '${value['buildingCode'] ?? ''}'.trim();
    final buildingName = '${value['buildingName'] ?? ''}'.trim();
    if (buildingCode.isEmpty) return null;
    return PublicQueryBuilding(
      campusCode: campusCode,
      campusName: campusName,
      buildingCode: buildingCode,
      buildingName: buildingName,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PublicQueryBuilding &&
      other.campusCode == campusCode &&
      other.campusName == campusName &&
      other.buildingCode == buildingCode &&
      other.buildingName == buildingName;

  @override
  int get hashCode =>
      Object.hash(campusCode, campusName, buildingCode, buildingName);

  @override
  String toString() => 'PublicQueryBuilding($label)';
}

/// 公共查询的全部偏好（现在只有一项，后续新增字段往这里加即可，别另开 key）。
class PublicQueryPrefs {
  /// 默认教学楼；`null` = 不预选（用户没设过，或已清除）。
  final PublicQueryBuilding? building;

  const PublicQueryPrefs({this.building});

  static const empty = PublicQueryPrefs();

  PublicQueryPrefs copyWith({PublicQueryBuilding? building, bool clearBuilding = false}) =>
      PublicQueryPrefs(building: clearBuilding ? null : (building ?? this.building));

  Map<String, Object?> toJson() => {'building': building?.toJson()};

  /// 容错解析：非 Map / 字段坏 → 回落 [empty]（旧存档、脏数据都不许崩）。
  static PublicQueryPrefs fromJson(Object? value) {
    if (value is! Map) return empty;
    return PublicQueryPrefs(building: PublicQueryBuilding.fromJson(value['building']));
  }

  @override
  bool operator ==(Object other) =>
      other is PublicQueryPrefs && other.building == building;

  @override
  int get hashCode => building.hashCode;

  @override
  String toString() => 'PublicQueryPrefs(building=${building?.label})';
}

PublicQueryPrefs decodePublicQueryPrefs(String? raw) {
  if (raw == null) return PublicQueryPrefs.empty;
  try {
    return PublicQueryPrefs.fromJson(jsonDecode(raw));
  } on FormatException {
    return PublicQueryPrefs.empty;
  }
}

String? encodePublicQueryPrefs(PublicQueryPrefs prefs) =>
    prefs.building == null ? null : jsonEncode(prefs.toJson());

List<PublicQueryOption> defaultBuildingPickerOptions(
  List<PublicQueryOption> options,
) {
  final counts = <String, int>{};
  for (final option in options) {
    counts.update(option.code, (count) => count + 1, ifAbsent: () => 1);
  }
  return options.where((o) => o.code.isNotEmpty && counts[o.code] == 1).toList();
}

/// Match a selectable code without guessing when the directory is ambiguous.
PublicQueryOption? publicQueryBuildingPickerOption(
  Iterable<PublicQueryOption> options,
  String? code,
) {
  if (code == null || code.isEmpty) return null;
  PublicQueryOption? match;
  for (final option in options) {
    if (option.code != code) continue;
    if (match != null) return null;
    match = option;
  }
  return match;
}

/// A saved campus still in the directory takes priority over 「我的校区」.
PublicQueryOption? defaultBuildingPickerCampus({
  required List<PublicQueryOption> campuses,
  required PublicQueryBuilding? saved,
  required String myCampusLabel,
}) {
  final savedCampus = publicQueryBuildingPickerOption(campuses, saved?.campusCode);
  if (savedCampus != null) return savedCampus;
  final fallback = matchPublicQueryOption(campuses, myCampusLabel);
  return publicQueryBuildingPickerOption(campuses, fallback?.code);
}

/// Resolve the same names the picker displays; [buildings] belongs to [campus].
PublicQueryBuilding? defaultBuildingPickerSelection({
  required PublicQueryOption? campus,
  required List<PublicQueryOption> buildings,
  required String? buildingCode,
}) {
  final building = publicQueryBuildingPickerOption(buildings, buildingCode);
  if (campus == null || building == null) return null;
  return PublicQueryBuilding(
    campusCode: campus.code,
    campusName: campus.displayName,
    buildingCode: building.code,
    buildingName: building.displayName,
  );
}

/// New settings require explicit, nonempty codes. Legacy reads stay tolerant.
PublicQueryBuilding? parsePublicQueryBuildingInput(String raw) {
  final Object? value;
  try {
    value = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (value is! Map<String, dynamic>) return null;
  const fields = {'campusCode', 'buildingCode', 'campusName', 'buildingName'};
  if (value.entries.any((e) => !fields.contains(e.key) || e.value is! String)) {
    return null;
  }
  final building = PublicQueryBuilding.fromJson(value);
  return building == null || building.campusCode.isEmpty ? null : building;
}
