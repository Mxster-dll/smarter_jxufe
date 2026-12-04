/// What the map card can report about the parsed data, independent of rendering.
class CampusMapCoverage {
  const CampusMapCoverage({
    required this.buildingCount,
    required this.roadCount,
    required this.labelCount,
    required this.attribution,
  });

  final int buildingCount;
  final int roadCount;
  final int labelCount;
  final String attribution;

  bool get isSparse => buildingCount < 8;

  String? get statusText => isSparse
      ? 'OSM（开放街图）在这个校区只测了很少的楼，所以矢量图比较空 —— '
          '不是加载失败。可切换到官网原图查看完整布局。'
      : null;

  String get summaryText => '$buildingCount 栋建筑 · $roadCount 条路'
      '${labelCount == 0 ? '' : ' · $labelCount 个标注'}'
      '${attribution.isEmpty ? '' : ' · $attribution'}';
}
