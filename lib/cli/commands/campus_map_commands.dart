import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_preference.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

class CampusMapCommand extends CliCommand {
  @override
  String get name => 'campus-map';
  @override
  String get summary => '查看校区矢量地图、官网原图和显示风格（完全离线）';
  @override
  String get usage => 'sjxufe campus-map [list] [--assets-dir PATH]\n'
      'sjxufe campus-map style [--system-brightness light|dark]\n'
      'sjxufe campus-map vector [CAMPUS_ID] [--assets-dir PATH]\n'
      'sjxufe campus-map building-at CAMPUS_ID --lon LONGITUDE --lat LATITUDE [--assets-dir PATH]\n'
      'sjxufe campus-map official MAP_ID [--assets-dir PATH] [--preview --json]';
  @override
  bool get needsLogin => false;
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final action = args.isEmpty ? 'list' : args.first;
    final dir = ctx.options.opt('assets-dir');
    const meta = {'source': 'assets'};
    final preview = ctx.options.boolOf('preview');
    if (ctx.options.has('preview') &&
        (action != 'official' || !preview || !ctx.options.boolOf('json') ||
            ctx.options.has('human') || ctx.options.has('output'))) {
      throw CliUsageException('地图原图预览须用 campus-map official MAP_ID --preview --json。');
    }
    if (action == 'style') return _style(ctx);
    if (ctx.options.has('system-brightness')) throw CliUsageException(usage);
    if (action == 'building-at') return _buildingAt(ctx, dir);
    if (action == 'list' && args.length <= 1) {
      final (:campus, source: _) = await ctx.kernel.myCampusPreference();
      return CliCommandResult({
        'myCampus': campus?.name,
        'defaultVectorCampus': defaultVectorMapCampus(campus).name,
        'vectorMaps': [for (final campus in MyCampus.values) _vectorEntry(campus)],
        'officialMaps': [for (final entry in officialMapsForCampus(campus)) {
          'id': entry.id, 'name': entry.name,
          'isMyCampus': campus?.matchesMapEntry(entry.name) ?? false,
        }],
      }, meta: meta);
    }
    if (args.length != 2 && !(action == 'vector' && args.length == 1)) {
      throw CliUsageException(usage);
    }
    final id = args.length == 2
        ? args.last
        : defaultVectorMapCampus((await ctx.kernel.myCampusPreference()).campus).name;
    try {
      if (action == 'vector') {
        for (final campus in MyCampus.values) {
          if (campus.name != id) continue;
          final (:raw, :coverage, :labelCandidates) = await ctx.kernel
              .campusMapRepository(assetsDirOverride: dir)
              .vectorWithCoverage(campus);
          return CliCommandResult({
            ...raw,
            'labelCandidates': [for (final label in labelCandidates) {
              'name': label.name,
              'lon': label.position.lon,
              'lat': label.position.lat,
              'priority': label.priority,
            }],
            'coverage': {
              'status': coverage.isSparse ? 'sparse' : 'available',
              'buildingCount': coverage.buildingCount,
              'roadCount': coverage.roadCount,
              'labelCount': coverage.labelCount,
              'summaryText': coverage.summaryText,
              'statusText': coverage.statusText,
              'cardOriginalMapId': officialMapsOfCampus(campus).first.id,
            },
          }, meta: meta);
        }
      }
      if (action == 'official') {
        for (final entry in campusMapEntries) {
          if (entry.id != id) continue;
          if (preview) {
            final bytes = await ctx.kernel.officialCampusMapPreview(
              entry, assetsDirOverride: dir,
            );
            return CliCommandResult({
              'id': id,
              'name': entry.name,
              'mimeType': 'image/jpeg',
              'base64': base64Encode(bytes),
            }, meta: meta);
          }
          final path = await ctx.kernel.officialCampusMapPath(entry, assetsDirOverride: dir);
          return CliCommandResult({'id': id, 'name': entry.name, 'path': path}, meta: meta);
        }
      }
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '读不到该地图的随包资源。',
        hint: '请带上随包 assets/，必要时用 --assets-dir 指定。');
    }
    throw CliUsageException(usage, hint: '用 campus-map list 查看可用 ID。');
  }

  Future<CliCommandResult> _style(CliRunContext ctx) async {
    final options = ctx.options;
    final brightness = CampusMapStyleKind.fromName(options.opt('system-brightness'));
    if (options.rest.length != 1 ||
        (options.has('system-brightness') && brightness == null)) {
      throw CliUsageException(usage);
    }
    final (:display, :themeMode) = await ctx.kernel.campusMapDisplay(
      systemBrightness: brightness,
    );
    return CliCommandResult({
      'preference': display.preference,
      'followsTheme': display.followsTheme,
      'themeMode': themeMode,
      'effectiveStyle': display.effective?.name,
      'nextStyle': display.next?.name,
      'statusText': display.statusText,
      'toggleHint': display.toggleHint,
    }, meta: const {'source': 'local'}, human: display.toggleHint ??
        '地图风格跟随系统；当前系统亮度未知，可用 --system-brightness 指定。');
  }

  Future<CliCommandResult> _buildingAt(CliRunContext ctx, String? dir) async {
    final options = ctx.options;
    const allowed = {'lon', 'lat', 'assets-dir', 'data-dir', 'timeout', 'json',
      'human', 'verbose', 'cached', 'no-refresh'};
    final args = options.rest;
    final campus = args.length == 2
        ? MyCampus.values.where((c) => c.name == args.last).firstOrNull : null;
    final lon = options.doubleOpt('lon');
    final lat = options.doubleOpt('lat');
    if (campus == null || options.flags.keys.any((flag) => !allowed.contains(flag)) ||
        lon == null || !lon.isFinite || lon.abs() > 180 ||
        lat == null || !lat.isFinite || lat.abs() > 90) {
      throw CliUsageException('请指定有效校区及 WGS84 经纬度。', hint: usage);
    }
    try {
      final result = await ctx.kernel.campusMapRepository(assetsDirOverride: dir)
          .buildingAt(campus, lon: lon, lat: lat);
      final building = result.building;
      final name = building?.name.trim() ?? '';
      return CliCommandResult({
        'campusId': campus.name, 'lon': lon, 'lat': lat,
        'building': building == null ? null : {'name': name, 'kind': building.kind.name},
        'attribution': result.attribution,
      }, meta: const {'source': 'assets'}, human: building == null
          ? '随包地图在该坐标没有匹配的建筑。' : name.isEmpty ? '未命名建筑' : name);
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '读不到该地图的随包资源。');
    }
  }

  Map<String, Object?> _vectorEntry(MyCampus campus) {
    final originals = officialMapsOfCampus(campus);
    return {
      'id': campus.name,
      'name': campus.label,
      'cardOriginalMapId': originals.first.id,
      'officialMapIds': [for (final map in originals) map.id],
    };
  }
}
