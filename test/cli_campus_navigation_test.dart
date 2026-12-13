import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/sites_commands.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';
import 'package:smarter_jxufe/features/campus_address/data/providers/campus_map_providers.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/site_nav/domain/campus_site.dart';
import 'package:smarter_jxufe/features/site_nav/domain/site_directory.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sjx_campus_navigation_');
    addTearDown(() => dir.delete(recursive: true));
  });

  Future<Map> cli(List<String> args, {void Function(Uri)? open}) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      [
        ...args,
        '--json',
        '--data-dir',
        dir.path,
        if (args.first == 'campus-map') ...[
          '--assets-dir',
          Directory('assets').absolute.path,
        ],
      ],
      out: out,
      err: err,
      commands: open == null
          ? null
          : [SitesCommand(openExternal: (uri) async => open(uri))],
    );
    expect(code, 0, reason: '$args: $err');
    return jsonDecode(out.toString())['data'] as Map;
  }

  test(
    'every campus pins the matching address, geometry and gallery in a fresh CLI',
    () async {
      final gui = ProviderContainer(
        overrides: [
          campusMapAssetReaderProvider.overrideWithValue(
            (key) => File(key).readAsString(),
          ),
        ],
      );
      addTearDown(gui.dispose);
      for (final campus in MyCampus.values) {
        await cli(['campus', 'set', campus.name]);
        final addresses = await cli(['campus', 'list', '--cached']);
        expect(addresses['campuses'].first['id'], campus.name);
        expect(
          addresses['campuses'].first['copyText'],
          campus.addressInfo!.copyText,
        );
        final menu = await cli(['campus-map', 'list', '--cached']);
        expect(menu['defaultVectorCampus'], campus.name);
        expect(
          (menu['officialMaps'] as List).map((entry) => entry['id']),
          officialMapsForCampus(campus).map((entry) => entry.id),
        );
        final map = await cli(['campus-map', 'vector', '--cached']);
        final geometry = await gui.read(
          myCampusMapGeometryProvider(campus).future,
        );
        final coverage = geometry.coverage;
        expect(map['coverage'], {
          'status': coverage.isSparse ? 'sparse' : 'available',
          'buildingCount': geometry.buildings.length,
          'roadCount': geometry.roads.length,
          'labelCount': geometry.labels.length,
          'summaryText': coverage.summaryText,
          'statusText': coverage.statusText,
          'cardOriginalMapId': officialMapsOfCampus(campus).first.id,
        }, reason: campus.name);
      }
      await cli(['campus', 'clear']);
      final cleared = await cli(['campus-map', 'list', '--cached']);
      expect(cleared['myCampus'], isNull);
      expect(cleared['defaultVectorCampus'], defaultVectorMapCampus(null).name);
      for (final entry in campusMapEntries) {
        final image = await cli([
          'campus-map',
          'official',
          entry.id,
          '--preview',
          '--cached',
        ]);
        expect(image['name'], entry.name);
        expect(image.containsKey('path'), isFalse);
        expect(
          base64Decode(image['base64']),
          await File(entry.asset).readAsBytes(),
        );
      }
    },
  );

  test(
    'all directory URLs round-trip as favorites and dispatch to a fake opener',
    () async {
      final opened = <Uri>[];
      for (final site in campusSites) {
        await cli(['sites', 'favorite', site.url]);
        final result = await cli(['sites', 'open', site.url], open: opened.add);
        expect(result['name'], site.name);
      }
      expect(opened, campusSites.map((site) => Uri.parse(site.url)));
      final favorites = campusSites.map((site) => site.key).toSet();
      for (final category in [null, ...CampusSiteCategory.values]) {
        for (final hot in [false, true]) {
          final list = await cli([
            'sites',
            '--cached',
            '--favorites',
            if (category != null) ...['--category', category.name],
            if (hot) '--hot',
          ]);
          final expected = CampusSiteBrowse(
            all: campusSites,
            favorites: favorites,
            category: category,
            hotOnly: hot,
            favoritesOnly: true,
          );
          expect(list['summary']['favoriteCount'], favorites.length);
          expect(list['summary']['matchCount'], expected.matchCount);
          expect(
            [
              for (final section in list['sections'])
                [for (final site in section['sites']) site['url']],
            ],
            [
              for (final section in expected.sections)
                [for (final site in section.sites) site.url],
            ],
          );
        }
      }
      for (final site in campusSites) {
        await cli(['sites', 'unfavorite', site.url]);
      }
      final empty = await cli(['sites', '--favorites', '--cached']);
      expect(empty['summary']['favoriteCount'], 0);
      expect(empty['emptyReason'], 'no_favorites');
    },
  );
}
