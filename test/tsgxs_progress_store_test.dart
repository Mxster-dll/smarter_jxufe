import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/library_edu/data/tsgxs_progress_store.dart';

void main() {
  late Directory directory;
  late Box<String> box;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tsgxs-progress-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('tsgxs');
  });

  tearDown(() async {
    await box.close();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('visited nodes are deduplicated and isolated per account', () async {
    final first = TsgxsVisitedStore(box, '2202500001');
    final second = TsgxsVisitedStore(box, '2202500002');

    await first.markVisited('node-a');
    await first.markVisited('node-a');
    await first.markVisited('node-b');

    expect(first.load(), {'node-a', 'node-b'});
    expect(second.load(), isEmpty);
  });
}
