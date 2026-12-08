import 'dart:convert';

import 'package:smarter_jxufe/features/campus_address/data/anti_corruption/campus_map_features.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_coverage.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_label_layout.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_building_hit.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

typedef CampusMapVectorData = ({
  Map<String, dynamic> raw,
  CampusMapCoverage coverage,
  List<CampusMapLabel> labelCandidates,
});

/// The bundled official maps, in the order used in the campus gallery.
class CampusMapEntry {
  const CampusMapEntry(this.id, this.name);

  final String id;
  final String name;

  String get asset => 'assets/images/campus_maps/$id.jpg';
}

const campusMapEntries = <CampusMapEntry>[
  CampusMapEntry('nt16_i1', '江西财经大学交通示意图'),
  CampusMapEntry('jqbq', '蛟桥园北区'),
  CampusMapEntry('jqnq', '蛟桥园南区'),
  CampusMapEntry('mlbq', '麦庐园北区'),
  CampusMapEntry('mlnq', '麦庐园南区'),
  CampusMapEntry('fly', '枫林园校区'),
  CampusMapEntry('qsxq', '青山园校区'),
];

/// Both frontends start at the saved campus, or the first campus if unset.
MyCampus defaultVectorMapCampus(MyCampus? mine) => mine ?? MyCampus.values.first;

/// Keep the original order within both the pinned and unpinned groups.
List<CampusMapEntry> officialMapsForCampus(MyCampus? mine) =>
    pinMineFirst(campusMapEntries, (entry) => mine?.matchesMapEntry(entry.name) ?? false);

/// The first matching original is the one shown inside the vector map card.
List<CampusMapEntry> officialMapsOfCampus(MyCampus campus) => [
  for (final entry in campusMapEntries)
    if (campus.matchesMapEntry(entry.name)) entry,
];

/// Shared map data as bundled; projection into pixels/metres is a GUI concern.
class CampusMapAssets {
  const CampusMapAssets(this.readText);

  final Future<String> Function(String key) readText;

  static const vectorDir = 'assets/campus_map';
  static String vectorAsset(String id) => '$vectorDir/$id.json';

  Future<Map<String, dynamic>> vector(String id) async {
    final raw = jsonDecode(await readText(vectorAsset(id)));
    if (raw is! Map<String, dynamic>) {
      throw FormatException('校区地图 asset 格式不对：$id');
    }
    return raw;
  }

  Future<CampusMapVectorData> vectorWithCoverage(MyCampus campus) async {
    final raw = await vector(campus.name);
    final features = CampusMapFeatures.parse(raw);
    return (
      raw: raw,
      coverage: features.coverage,
      labelCandidates: campusMapLabelCandidates(features.labels, (label) => label.priority),
    );
  }

  Future<({String attribution, ({String name, CampusBuildingKind kind})? building})>
      buildingAt(MyCampus campus, {required double lon, required double lat}) async {
    final raw = await vector(campus.name);
    final features = CampusMapFeatures.parse(raw);
    final hit = features.buildingAt((lon: lon, lat: lat), CampusMapFeatures.projectionOrigin(raw));
    return (
      attribution: features.attribution,
      building: hit == null ? null : (name: hit.name, kind: CampusBuildingKind.parse(hit.kind)),
    );
  }
}
