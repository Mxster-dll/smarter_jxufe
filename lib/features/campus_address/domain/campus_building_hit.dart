import 'dart:math' as math;

typedef CampusPlanePoint = ({double x, double y});

enum CampusBuildingKind {
  teaching,
  dorm,
  sport,
  service;

  static CampusBuildingKind parse(String? raw) =>
      values.where((kind) => kind.name == raw).firstOrNull ?? service;
}

const campusMetersPerDegreeLat = 110574.0;
double campusMetersPerDegreeLon(double latitude) =>
    111320.0 * math.cos(latitude * math.pi / 180.0);

/// Pick the smallest footprint covering the point. Tie order follows the asset.
/// Coordinates are local metres; a missing area is computed from the closed ring.
T? campusBuildingAt<T>(
  CampusPlanePoint point,
  Iterable<T> buildings, {
  required List<CampusPlanePoint> Function(T) pointsOf,
  required double Function(T) areaOf,
}) {
  T? best;
  var bestArea = double.infinity;
  for (final building in buildings) {
    final ring = pointsOf(building);
    if (!_contains(point, ring)) continue;
    final area = areaOf(building);
    final effectiveArea = area > 0 ? area : _area(ring);
    if (effectiveArea >= bestArea) continue;
    best = building;
    bestArea = effectiveArea;
  }
  return best;
}

double _area(List<CampusPlanePoint> ring) {
  var sum = 0.0;
  final origin = ring.first;
  for (var i = 1; i + 1 < ring.length; i++) {
    final a = ring[i], b = ring[i + 1];
    sum += (a.x - origin.x) * (b.y - origin.y) -
        (b.x - origin.x) * (a.y - origin.y);
  }
  return sum.abs() / 2;
}

bool _contains(CampusPlanePoint point, List<CampusPlanePoint> ring) {
  if (ring.length < 3) return false;
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.y > point.y) != (b.y > point.y) &&
        point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x) {
      inside = !inside;
    }
  }
  return inside;
}
