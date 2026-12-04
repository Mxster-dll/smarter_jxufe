import 'dart:ui' show Offset, Rect;

import 'package:smarter_jxufe/features/campus_address/data/anti_corruption/campus_map_features.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_geometry.dart';

/// 解析 `assets/campus_map/<id>.json`（由 `tool/jxufe_map/build_geometry.py` 生成）。
///
/// 容错口径照本仓约定（§3「模型」）：认不出的要素**跳过**、
/// 认得出的照收，缺字段取默认值 —— 旧 asset 不许把页面打崩。
/// 但「整份文档不可解析」是另一回事，由调用方（repository）处理成错误态。
class CampusMapParser {
  const CampusMapParser();

  /// 解析整份文档。`id` 缺失时用 [fallbackId]。
  CampusMapGeometry parse(Map<String, dynamic> json, {String fallbackId = ''}) {
    final boundsRaw = json['bounds'];
    var west = 0.0, south = 0.0, east = 0.0, north = 0.0;
    var hasBounds = false;
    if (boundsRaw is List && boundsRaw.length >= 4) {
      final w = boundsRaw[0], s = boundsRaw[1], e = boundsRaw[2], n = boundsRaw[3];
      if (w is num && s is num && e is num && n is num) {
        west = w.toDouble();
        south = s.toDouble();
        east = e.toDouble();
        north = n.toDouble();
        hasBounds = true;
      }
    }

    // 投影原点：优先用 asset 的 origin（生成脚本写的校区中心），
    // 缺失时退回 bounds 中心 —— 两者都拿不到才用 (0,0)，此时图会退化但不会崩。
    final origin = CampusMapFeatures.projectionOrigin(json);
    final proj = CampusProjection(originLon: origin.lon, originLat: origin.lat);
    final features = CampusMapFeatures.parse(json);
    Offset project(MapCoordinate point) => proj.project(point.lon, point.lat);
    List<Offset> ring(Object? raw) =>
        CampusMapFeatures.points(raw).map(project).toList();
    final str = CampusMapFeatures.string;

    final buildings = <CampusPolygon>[];
    for (final building in features.buildings) {
      final centroid = building.centroid;
      buildings.add(CampusPolygon(
        points: building.points.map(project).toList(),
        name: building.name,
        kind: CampusBuildingKind.parse(building.kind),
        centroid: centroid == null ? null : project(centroid),
        areaM2: building.areaM2,
      ));
    }

    final roads = <CampusPolyline>[];
    for (final road in features.roads) {
      roads.add(CampusPolyline(
        points: road.points.map(project).toList(),
        name: road.name,
        kind: road.kind,
        width: road.width,
      ));
    }

    final waterAreas = <CampusPolygon>[];
    final waterLines = <CampusPolyline>[];
    for (final raw in CampusMapFeatures.layers(json['water'])) {
      final pts = ring(raw['p']);
      if (pts.length < 2) continue;
      // 生成脚本把闭合水体（natural=water）与河道（waterway）都放进 water 层，
      // 用「是否闭合」区分：闭合成面、不闭合成线。
      if (pts.length >= 4 && (pts.first - pts.last).distance < 0.5) {
        waterAreas.add(CampusPolygon(points: pts, name: str(raw['n'])));
      } else {
        waterLines.add(CampusPolyline(points: pts, name: str(raw['n'])));
      }
    }

    final greens = <CampusPolygon>[];
    for (final raw in CampusMapFeatures.layers(json['green'])) {
      final pts = ring(raw['p']);
      if (pts.length < 3) continue;
      greens.add(CampusPolygon(points: pts, name: str(raw['n'])));
    }

    final sports = <CampusPolygon>[];
    for (final raw in CampusMapFeatures.layers(json['sport'])) {
      final pts = ring(raw['p']);
      if (pts.length < 3) continue;
      sports.add(CampusPolygon(
        points: pts,
        name: str(raw['n']),
        kind: null,
      ));
    }

    final labels = <CampusLabel>[];
    for (final label in features.labels) {
      labels.add(CampusLabel(
        name: label.name,
        position: project(label.position),
        priority: label.priority,
      ));
    }

    return CampusMapGeometry(
      id: str(json['id']).isEmpty ? fallbackId : str(json['id']),
      name: str(json['name']),
      projection: proj,
      bounds: hasBounds
          ? _projectedBounds(proj, west, south, east, north)
          : _boundsOf(buildings, roads, waterAreas, waterLines, greens, sports),
      buildings: buildings,
      roads: roads,
      waterAreas: waterAreas,
      waterLines: waterLines,
      greens: greens,
      sports: sports,
      labels: labels,
      attribution: features.attribution,
      clip: str(json['clip']),
    );
  }

  /// 经纬度包围盒 → 投影平面包围盒。
  static Rect _projectedBounds(
    CampusProjection proj,
    double west,
    double south,
    double east,
    double north,
  ) {
    final a = proj.project(west, south);
    final b = proj.project(east, north);
    return Rect.fromLTRB(
      a.dx < b.dx ? a.dx : b.dx,
      a.dy < b.dy ? a.dy : b.dy,
      a.dx > b.dx ? a.dx : b.dx,
      a.dy > b.dy ? a.dy : b.dy,
    );
  }

  /// asset 没给 bounds 时的兜底：扫全部几何求包围盒。
  static Rect _boundsOf(
    List<CampusPolygon> buildings,
    List<CampusPolyline> roads,
    List<CampusPolygon> waterAreas,
    List<CampusPolyline> waterLines,
    List<CampusPolygon> greens,
    List<CampusPolygon> sports,
  ) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    void eat(Iterable<Offset> pts) {
      for (final p in pts) {
        if (p.dx < minX) minX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy > maxY) maxY = p.dy;
      }
    }

    for (final b in buildings) {
      eat(b.points);
    }
    for (final r in roads) {
      eat(r.points);
    }
    for (final w in waterAreas) {
      eat(w.points);
    }
    for (final w in waterLines) {
      eat(w.points);
    }
    for (final g in greens) {
      eat(g.points);
    }
    for (final s in sports) {
      eat(s.points);
    }
    if (minX > maxX || minY > maxY) return Rect.zero;
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}
