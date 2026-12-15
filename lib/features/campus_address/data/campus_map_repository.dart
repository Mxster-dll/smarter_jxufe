import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_building_hit.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

/// 校区矢量地图的取数入口。
///
/// 数据是**随包内置的 asset**（`assets/campus_map/<id>.json`，
/// 由 `tool/jxufe_map/build_geometry.py` 生成）：没有网络请求、没有会话依赖，
/// 因此不需要 `PageAutoRefresher`、也不会有「会话失效」这种错误态。
class CampusMapRepository {
  const CampusMapRepository({
    required this.assets,
  });

  final CampusMapAssets assets;

  /// asset 目录前缀。与 `pubspec.yaml` 的 `assets/campus_map/` 声明一一对应。
  static const String assetDir = CampusMapAssets.vectorDir;

  /// `<id>.json` 的完整 asset key。
  static String assetFor(String id) => CampusMapAssets.vectorAsset(id);

  /// 按校区 id 读图。
  ///
  /// asset 缺失 / JSON 损坏时**抛异常**（交给 `AsyncValue.error` 上屏）——
  /// 这里刻意不返回空图：空图会被用户当成「这个校区就是这样」，
  /// 而真实原因是资源没打包进去，必须让人看见（§30 的教训）。
  Future<Map<String, dynamic>> vector(String id) => assets.vector(id);

  /// Shared non-rendering summary used by CLI; preserves the source map data.
  Future<CampusMapVectorData> loadWithCoverage(MyCampus campus) =>
      assets.vectorWithCoverage(campus);

  /// Raw-layer summary for non-rendering clients such as the CLI.
  Future<CampusMapVectorData> vectorWithCoverage(MyCampus campus) =>
      assets.vectorWithCoverage(campus);

  /// Resolve the smallest bundled building footprint containing a coordinate.
  Future<({String attribution, ({String name, CampusBuildingKind kind})? building})>
  buildingAt(MyCampus campus, {required double lon, required double lat}) =>
      assets.buildingAt(campus, lon: lon, lat: lat);

}
