import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/home/data/home_grid_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

String _standaloneDart() {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages =
      (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
  final flutterTest = packages.cast<Map>().singleWhere(
    (package) => package['name'] == 'flutter_test',
  );
  final flutterRoot = Directory.fromUri(
    config.uri.resolve(flutterTest['rootUri'] as String),
  ).parent.parent.path;
  return p.join(
    flutterRoot,
    'bin',
    'cache',
    'dart-sdk',
    'bin',
    Platform.isWindows ? 'dart.exe' : 'dart',
  );
}

Future<Map<String, dynamic>> _grid(
  Directory dataDir,
  List<String> args, {
  Object? input,
}) async {
  // Each invocation is a fresh CLI process; never use the GUI runner or an
  // externally configured executable that could be from another revision.
  final process = await Process.start(_standaloneDart(), [
    'bin/sjxufe.dart',
    'settings',
    'home-grid',
    ...args,
    '--data-dir',
    dataDir.path,
    '--json',
  ], workingDirectory: Directory.current.path);
  final stdout = process.stdout.transform(utf8.decoder).join();
  final stderr = process.stderr.transform(utf8.decoder).join();
  if (input != null) process.stdin.writeln(jsonEncode(input));
  await process.stdin.close();
  final exitCode = await process.exitCode;
  final output = await stdout;
  final errors = await stderr;
  expect(exitCode, 0, reason: '$output\n$errors');
  expect(errors, isEmpty);
  final envelope = jsonDecode(output) as Map;
  expect(envelope['ok'], isTrue);
  return envelope['data'] as Map<String, dynamic>;
}

Future<void> _expectGuiLayout(Directory dataDir, Object? expected) async {
  // Open only after the CLI has exited, then close before the next CLI write.
  // This verifies the real GUI store, not concurrent Hive synchronization.
  final kernel = await AppKernel.open(dataDir: dataDir.path);
  final store = HomeGridStore();
  try {
    await store.ensureLoaded();
    expect(store.layout?.toJson(), expected);
    expect(store.hasCustomLayout, expected != null);
  } finally {
    store.dispose();
    await kernel.close();
  }
}

void main() {
  test(
    'independent CLI processes and the GUI store share saved home grid layouts',
    () async {
      // Keep all synthetic data inside this project, never in a live account dir.
      final dataDir = await Directory(
        '.dart_tool',
      ).createTemp('home-grid-process-');
      addTearDown(() => dataDir.delete(recursive: true));
      const layout = {
        'v': 1,
        'cols': 4,
        'tiles': [
          {
            'titles': ['课表', '成绩'],
            'cells': [
              [2, 0],
              [2, 1],
            ],
          },
        ],
      };

      expect(
        (await _grid(dataDir, ['show', '--cached']))['savedLayout'],
        isNull,
      );
      await _expectGuiLayout(dataDir, null);
      final applied = await _grid(dataDir, ['apply', '--stdin'], input: layout);
      expect(applied['savedLayout'], layout);
      final reread = await _grid(dataDir, ['show', '--cached']);
      expect(reread['savedLayout'], layout);
      await _expectGuiLayout(dataDir, layout);

      expect(
        (await _grid(dataDir, ['reset', '--force']))['savedLayout'],
        isNull,
      );
      expect(
        (await _grid(dataDir, ['show', '--cached']))['savedLayout'],
        isNull,
      );
      await _expectGuiLayout(dataDir, null);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
