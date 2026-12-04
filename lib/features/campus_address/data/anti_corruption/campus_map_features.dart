import 'package:smarter_jxufe/features/campus_address/domain/campus_map_coverage.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_building_hit.dart';

typedef MapCoordinate = ({double lon, double lat});
typedef CampusMapBuilding = ({List<MapCoordinate> points, String name,
    String kind, MapCoordinate? centroid, double areaM2});

/// The layers counted in the map card, decoded before screen projection.
class CampusMapFeatures {
  CampusMapFeatures.parse(Map<String, dynamic> raw)
      : buildings = List.unmodifiable(_buildings(raw['building'])),
        roads = List.unmodifiable(_roads(raw['road'])),
        labels = List.unmodifiable(_labels(raw['label'])),
        attribution = string(raw['attribution']);

  final List<CampusMapBuilding> buildings;
  final List<({List<MapCoordinate> points, String name, String kind, int width})> roads;
  final List<({MapCoordinate position, String name, int priority})> labels;
  final String attribution;

  static MapCoordinate projectionOrigin(Map<String, dynamic> raw) {
    final origin = point(raw['origin']);
    if (origin != null) return origin;
    final bounds = raw['bounds'];
    if (bounds is List && bounds.length >= 4) {
      final lower = _coordinate(bounds[0], bounds[1]);
      final upper = _coordinate(bounds[2], bounds[3]);
      if (lower != null && upper != null) {
        return (lon: (lower.lon + upper.lon) / 2, lat: (lower.lat + upper.lat) / 2);
      }
    }
    return (lon: 0, lat: 0);
  }

  CampusMapBuilding? buildingAt(MapCoordinate location, MapCoordinate origin) {
    final scaleX = campusMetersPerDegreeLon(origin.lat);
    CampusPlanePoint project(MapCoordinate p) => (
      x: (p.lon - origin.lon) * scaleX,
      y: (p.lat - origin.lat) * campusMetersPerDegreeLat,
    );
    return campusBuildingAt(project(location), buildings,
      pointsOf: (b) => b.points.map(project).toList(), areaOf: (b) => b.areaM2);
  }

  CampusMapCoverage get coverage => CampusMapCoverage(
    buildingCount: buildings.length,
    roadCount: roads.length,
    labelCount: labels.length,
    attribution: attribution,
  );

  static String string(Object? value) => value is String ? value : '';

  static double _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : 0.0;

  static MapCoordinate? _coordinate(Object? lon, Object? lat) =>
      lon is num && lat is num && lon.isFinite && lat.isFinite
          ? (lon: lon.toDouble(), lat: lat.toDouble())
          : null;

  static MapCoordinate? point(Object? raw) => raw is List && raw.length >= 2
      ? _coordinate(raw[0], raw[1])
      : null;

  static Iterable<Map<String, dynamic>> layers(Object? raw) sync* {
    if (raw is! List) return;
    for (final row in raw) {
      if (row is Map<String, dynamic>) yield row;
    }
  }

  static List<MapCoordinate> points(Object? raw) => raw is! List ? const [] : [
    for (final entry in raw) ?point(entry),
  ];

  static Iterable<CampusMapBuilding> _buildings(Object? raw) sync* {
    for (final row in layers(raw)) {
      final ring = points(row['p']);
      if (ring.length < 3) continue;
      yield (
        points: List.unmodifiable(ring), name: string(row['n']),
        kind: string(row['k']), centroid: point(row['c']), areaM2: _number(row['a']),
      );
    }
  }

  static Iterable<({List<MapCoordinate> points, String name, String kind, int width})>
      _roads(Object? raw) sync* {
    for (final row in layers(raw)) {
      final line = points(row['p']);
      if (line.length < 2) continue;
      yield (points: List.unmodifiable(line), name: string(row['n']),
          kind: string(row['k']), width: _number(row['w']).round().clamp(1, 5));
    }
  }

  static Iterable<({MapCoordinate position, String name, int priority})>
      _labels(Object? raw) sync* {
    for (final row in layers(raw)) {
      final name = string(row['n']).trim();
      final position = _coordinate(row['x'], row['y']);
      if (name.isEmpty || position == null) continue;
      yield (name: name, position: position,
          priority: _number(row['pri']).round().clamp(1, 3));
    }
  }
}
