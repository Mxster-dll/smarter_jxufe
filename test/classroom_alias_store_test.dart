import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_store.dart';

const _room = ClassroomInfo(
  code: '1000752',
  name: '蛟三教3101',
  capacity: 40,
  kind: '一般教室',
);

ClassroomAliasTable _table(String alias) => const ClassroomAliasTable.empty()
    .upsert(room: _room, alias: alias, source: '测试');

void main() {
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('classroom_alias_store_test');
    Hive.init(dir.path);
    await Hive.openBox<String>(classroomAliasesBoxName);
  });

  tearDown(() async {
    await Hive.close();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // 临时目录清不掉不影响断言。
    }
  });

  test('加载恢复别名表，且只读加载不会写回或迁移', () async {
    final box = Hive.box<String>(classroomAliasesBoxName);
    final saved = _table('三教3101');
    await box.put('table', jsonEncode(saved.toJson()));

    final store = ClassroomAliasStore();
    await store.ensureLoaded();

    expect(store.table.resolve('三教3101')?.code, _room.code);
    expect(box.keys, {'table'});
    expect(box.get('table'), jsonEncode(saved.toJson()));
  });

  test('登记和删除仍通过单 key 落盘', () async {
    final box = Hive.box<String>(classroomAliasesBoxName);
    final store = ClassroomAliasStore();
    await store.ensureLoaded();

    expect(
      await store.remember(room: _room, alias: '三教3101', source: '用户登记'),
      isTrue,
    );
    expect(ClassroomAliasTable.fromJson(jsonDecode(box.get('table')!)).resolve('三教3101')?.code, _room.code);

    expect(await store.forgetRoom(_room), isTrue);
    expect(box.get('table'), isNull);
    expect(store.table.isEmpty, isTrue);
  });

  test('外部写入刷新内存，规范化内容相同不重复通知', () async {
    final box = Hive.box<String>(classroomAliasesBoxName);
    final store = ClassroomAliasStore();
    await store.ensureLoaded();
    var notified = 0;
    store.addListener(() => notified++);

    final saved = _table('三教3101');
    await box.put('table', jsonEncode(saved.toJson()));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(store.table.resolve('三教3101')?.code, _room.code);
    expect(notified, 1);

    await box.put('table', const JsonEncoder.withIndent('  ').convert(saved.toJson()));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(notified, 1);
  });
}
