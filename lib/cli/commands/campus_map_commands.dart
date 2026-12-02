import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

class CampusMapCommand extends CliCommand {
  @override
  String get name => 'campus-map';
  @override
  String get summary => '查看校区矢量地图数据和官网原图（完全离线）';
  @override
  String get usage => 'sjxufe campus-map [list] [--assets-dir PATH]\n'
      'sjxufe campus-map vector [CAMPUS_ID] [--assets-dir PATH]\n'
      'sjxufe campus-map official MAP_ID [--assets-dir PATH]';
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
    if (action == 'list' && args.length <= 1) {
      final (:campus, source: _) = await ctx.kernel.myCampusPreference();
      return CliCommandResult({
        'myCampus': campus?.name,
        'defaultVectorCampus': defaultVectorMapCampus(campus).name,
        'vectorMaps': [for (final campus in MyCampus.values) {
          'id': campus.name, 'name': campus.label,
        }],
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
      if (action == 'vector' && MyCampus.values.any((campus) => campus.name == id)) {
        final maps = ctx.kernel.campusMapAssets(assetsDirOverride: dir);
        return CliCommandResult(await maps.vector(id), meta: meta);
      }
      if (action == 'official') {
        for (final entry in campusMapEntries) {
          if (entry.id != id) continue;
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
}
