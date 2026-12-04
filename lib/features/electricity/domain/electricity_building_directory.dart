import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

typedef ElectricityBuildingEntry = ({RoomNode node, String displayName});
typedef ElectricityBuildingGroup = ({
  String label,
  List<ElectricityBuildingEntry> buildings,
});

final _numberedBuilding = RegExp(r'^(.*?)([0-9]+|[A-Za-z])栋$');

/// 系列按校方目录中第一次出现的顺序，系列内先排数字再排字母。
/// 不改变原始目录顺序，也不丢失楼栋的完整名称和 ID。
List<ElectricityBuildingGroup> electricityBuildingGroups(
  Iterable<RoomNode> nodes,
) {
  final groups = <String, List<ElectricityBuildingEntry>>{};
  for (final node in nodes) {
    final match = _numberedBuilding.firstMatch(node.name);
    final prefix = match?.group(1);
    final suffix = match?.group(2);
    final label = prefix == null || prefix.isEmpty ? node.name : prefix;
    (groups[label] ??= []).add((
      node: node,
      displayName: suffix == null ? node.name : '$suffix栋',
    ));
  }
  return [
    for (final group in groups.entries)
      (
        label: group.key,
        buildings: group.value
          ..sort((a, b) => _compareNames(a.node.name, b.node.name)),
      ),
  ];
}

int _compareNames(String a, String b) {
  final at = _numberedBuilding.firstMatch(a)?.group(2);
  final bt = _numberedBuilding.firstMatch(b)?.group(2);
  if (at == null || bt == null) {
    if (at != null) return -1;
    if (bt != null) return 1;
    return a.compareTo(b);
  }
  final an = int.tryParse(at);
  final bn = int.tryParse(bt);
  if (an != null && bn != null) return an.compareTo(bn);
  if (an != null) return -1;
  if (bn != null) return 1;
  return at.compareTo(bt);
}
