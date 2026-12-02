import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/core/storage/open_hive_box.dart';

void main() {
  test('a failed Hive open has no second unhandled error', () async {
    Hive.init(null);
    await expectLater(
      openHiveBox<String>('not_initialized'),
      throwsA(isA<HiveError>()),
    );
  });

  test('a busy account box returns one sanitized CLI error and exit code 6',
      () async {
    final config = File('.dart_tool/package_config.json').absolute;
    final packages = (jsonDecode(config.readAsStringSync()) as Map)['packages']
        as List;
    final flutterTest = packages.cast<Map>().singleWhere(
      (package) => package['name'] == 'flutter_test',
    );
    final flutterRoot = Directory.fromUri(
      config.uri.resolve(flutterTest['rootUri'] as String),
    ).parent.parent.path;
    final dart = p.join(flutterRoot, 'bin', 'cache', 'dart-sdk', 'bin', 'dart.exe');
    final dir = await Directory.systemTemp.createTemp('sjxufe-process-test-');
    final lockFile = File(p.join(dir.path, 'account.lock'));
    final hiveFile = File(p.join(dir.path, 'account.hive'));
    final lock = await lockFile.open(mode: FileMode.write);
    try {
      await lock.lock();
      final result = await Process.run(dart, [
        'bin/sjxufe.dart', 'status', '--data-dir', dir.path, '--json',
      ], stdoutEncoding: utf8, stderrEncoding: utf8);
      expect(result.exitCode, 6, reason: [result.stdout, result.stderr].join('\n'));
      expect(result.stderr, isEmpty);
      expect(result.stdout, isNot(contains('account.lock')));
      expect(result.stdout, isNot(contains(jsonEncode(dir.path).replaceAll('"', ''))));
      final envelope = jsonDecode(result.stdout as String) as Map;
      expect(envelope['ok'], isFalse);
      expect(envelope['command'], 'status');
      final error = envelope['error'] as Map;
      expect(error['code'], 'unavailable');
      expect(error['hint'], contains('--data-dir'));
      expect(await lockFile.exists(), isTrue);
      expect(await hiveFile.exists(), isFalse);
    } finally {
      await lock.close();
      // Only these two files can be created by the locked status invocation.
      for (final file in [hiveFile, lockFile]) {
        if (await file.exists()) await file.delete();
      }
      await dir.delete();
    }
  }, skip: !Platform.isWindows, timeout: const Timeout(Duration(minutes: 2)));
}
