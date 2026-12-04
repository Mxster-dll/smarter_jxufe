import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/campus_address/data/providers/campus_map_providers.dart';

void main() {
  test('GUI campus map provider loads assets through the AppKernel adapter', () async {
    final requestedAssets = <String>[];
    const rawMap = '''
      {
        "id": "jiaoqiao",
        "name": "蛟桥园",
        "bounds": [115.8, 28.7, 115.9, 28.8],
        "origin": [115.85, 28.75],
        "building": [],
        "road": [],
        "water": [],
        "green": [],
        "sport": [],
        "labels": []
      }
    ''';
    Future<String> readAsset(String asset) async {
      requestedAssets.add(asset);
      if (asset != 'assets/campus_map/jiaoqiao.json') {
        throw StateError('Unexpected asset: $asset');
      }
      return rawMap;
    }

    final container = ProviderContainer(overrides: [
      campusMapAssetReaderProvider.overrideWithValue(readAsset),
    ]);
    addTearDown(container.dispose);

    final geometry = await container.read(
      campusMapGeometryProvider('jiaoqiao').future,
    );

    expect(geometry.id, 'jiaoqiao');
    expect(geometry.name, '蛟桥园');
    expect(requestedAssets, ['assets/campus_map/jiaoqiao.json']);
  });
}
