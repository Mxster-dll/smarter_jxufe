/// 教室别名表（`lib/domain/entities/classroom_aliases.dart`）的守卫测试
/// —— 2026-10-11 第二轮立（用户原话「跨系统能力」的落地）。
///
/// 表的口径见该文件头。这里守四类东西：
/// 1. **登记与命中**（含「同时登记实体自己的键与别名」这条关键行为）；
/// 2. **不猜**（精确命中别名，不做互相包含）；
/// 3. **容错**（§3：旧数据 / 坏记录不许让整表报废、不许崩）；
/// 4. **接进 `classroomInfoNamed` 之后的三级顺序**（别名表 > 全等 > 互相包含）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ⚠ 与 `classroom_free_test.dart` 同口径：实体定义在 `lib/domain/entities/`，
// 这里**刻意直接 import 实体层**（而非只吃 `classroom_free.dart` 的转发），
// 让「这份契约属于实体层」在 import 表上就看得见。
// ignore: unnecessary_import
import 'package:smarter_jxufe/domain/entities/classroom.dart';
// ignore: unnecessary_import
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/classroom_free.dart';

/// 一间真实的教室（蛟三教3101，来自教务下拉 `MsSchoolArea_LF_JS`）。
const _j3 = ClassroomInfo(
  code: '1000752',
  name: '蛟三教3101',
  capacity: 40,
  kind: '一般教室',
);

void main() {
  group('登记与命中', () {
    test('登记后两个方向都查得到（别名 ↔ 实体自己的名字）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '三教3101',
        source: '用户登记',
      );
      expect(table.resolve('三教3101')?.code, '1000752', reason: '按别名查');
      expect(table.resolve('蛟三教3101')?.code, '1000752', reason: '按实体自己的名字查');
      expect(table.length, 2, reason: '别名 + 实体自己的归一键 = 两个键');
    });

    test('★ 只登记一个键是不够的 —— 两个键都要落', () {
      // 这条守的是 upsert 的核心行为：只写别名的话，「拿教室去查」会查不到，
      // 于是 `classroomInfoNamed` 的第一级在反方向上失效。
      final onlyAlias = ClassroomAliasTable(const [
        ClassroomAlias(aliasKey: '三教3101', room: _j3),
      ]);
      expect(onlyAlias.resolve('三教3101'), isNotNull);
      expect(
        onlyAlias.resolve('蛟三教3101'),
        isNull,
        reason: '这正是「只登记别名」的缺陷形态',
      );

      final both = onlyAlias.upsert(room: _j3, alias: '三教3101');
      expect(both.resolve('蛟三教3101'), isNotNull, reason: 'upsert 会把实体键补上');
    });

    test('登记时别名不必预先归一化（去空白/大小写由表负责）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '  三教 3101  ',
      );
      expect(table.resolve('三教3101'), isNotNull);
      expect(table.resolve('三教3101'), table.resolve(' 三教3101 '));
    });

    test('同键后写覆盖先写', () {
      const other = ClassroomInfo(code: '999', name: '麦一教1101');
      final table = const ClassroomAliasTable.empty()
          .upsert(room: _j3, alias: 'X')
          .upsert(room: other, alias: 'X');
      expect(table.resolve('X')?.code, '999');
      expect(table.length, 3, reason: 'X + 蛟三教3101 + 麦一教1101');
    });

    test('忘掉一个键：同一间教室的别的别名照旧留着', () {
      final table = const ClassroomAliasTable.empty()
          .upsert(room: _j3, alias: '三教3101')
          .upsert(room: _j3, alias: '3101');
      final after = table.remove('3101');
      expect(after.resolve('3101'), isNull);
      expect(after.resolve('三教3101'), isNotNull);
      expect(after.resolve('蛟三教3101'), isNotNull);
    });

    test('忘掉一整间教室：它名下所有别名一起没了', () {
      final table = const ClassroomAliasTable.empty()
          .upsert(room: _j3, alias: '三教3101')
          .upsert(room: _j3, alias: '3101');
      final after = table.removeRoom(_j3);
      expect(after.isEmpty, isTrue);
      expect(after.resolve('三教3101'), isNull);
    });

    test('忘掉不存在的键 = 原表（不新建实例、不报错）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '三教3101',
      );
      expect(identical(table.remove('根本没有这个'), table), isTrue);
      expect(identical(table.remove(''), table), isTrue);
    });
  });

  group('不猜（红线）', () {
    test('★ resolve 只认精确命中别名，不做互相包含', () {
      // 表一旦开始猜，用户登记的对照就形同虚设 —— 模糊那一档归 classroomInfoNamed 的第三级。
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '三教3101',
      );
      expect(table.resolve('三教3101[40][一般教室]'), isNull, reason: '带元信息 ≠ 已登记');
      expect(table.resolve('蛟三教3101'), isNotNull, reason: '实体自己的名字是登记过的');
      expect(table.resolve('教3101'), isNull, reason: '子串不是命中');
    });

    test('★ 空键与纯空白一律拒绝写入（否则会认成全部同一间）', () {
      final table = const ClassroomAliasTable.empty()
          .upsert(room: _j3, alias: '')
          .upsert(room: _j3, alias: '   ')
          .upsert(room: _j3, alias: '[]');
      expect(table.length, 1, reason: '只有实体自己的归一键落了进来');
      expect(table.resolve(''), isNull);
      expect(table.resolve('   '), isNull);
      expect(table.resolve('[]'), isNull);
    });

    test('别名键为空 / 教室名为空的记录构造时就被丢掉', () {
      final table = ClassroomAliasTable(const [
        ClassroomAlias(aliasKey: '', room: _j3),
        ClassroomAlias(aliasKey: 'ok', room: ClassroomInfo(code: '', name: '')),
        ClassroomAlias(aliasKey: 'good', room: _j3),
      ]);
      expect(table.length, 1);
      expect(table.resolve('good'), isNotNull);
    });
  });

  group('JSON 容错（§3：旧数据不许崩）', () {
    test('往返：toJson → jsonEncode → jsonDecode → fromJson 逐值不变', () {
      final table = const ClassroomAliasTable.empty()
          .upsert(room: _j3, alias: '三教3101', source: '用户登记')
          .upsert(room: const ClassroomInfo(code: '', name: 'A999'), alias: 'a999');
      final back = ClassroomAliasTable.fromJson(
        jsonDecode(jsonEncode(table.toJson())),
      );
      expect(back.length, table.length);
      expect(back.resolve('三教3101')?.capacity, 40);
      expect(back.resolve('三教3101')?.kind, '一般教室');
      expect(back.resolve('a999')?.name, 'A999', reason: '无码的教室也要活得下来');
      expect(back.resolve('三教3101')?.code, '1000752');
    });

    test('source 也往返（界面要显示这条是谁给的）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '三教3101',
        source: '用户登记',
      );
      final back = ClassroomAliasTable.fromJson(jsonDecode(jsonEncode(table.toJson())));
      expect(
        back.entries.every((e) => e.source == '用户登记'),
        isTrue,
      );
    });

    test('坏记录逐条跳过，好记录照旧留下（不整表报废）', () {
      final back = ClassroomAliasTable.fromJson([
        null,
        'not-a-map',
        42,
        {'aliasKey': 'no-room'}, // 缺 room
        {'room': {'name': 'x'}}, // 缺 aliasKey
        {'aliasKey': '', 'room': {'name': 'x'}}, // 空键
        {'aliasKey': 'ok', 'room': {'name': ''}}, // 空名
        {'aliasKey': 'good', 'room': {'name': '蛟三教3101'}}, // ✓
      ]);
      expect(back.length, 1);
      expect(back.resolve('good')?.name, '蛟三教3101');
    });

    test('room 缺字段回落默认值，不崩', () {
      final back = ClassroomAliasTable.fromJson([
        {
          'aliasKey': 'k',
          'room': {'name': '蛟三教3101'}, // 没有 code/capacity/kind
        },
      ]);
      final room = back.resolve('k')!;
      expect(room.code, '');
      expect(room.capacity, 0);
      expect(room.kind, '');
    });

    test('capacity 是脏值（字符串 / 小数 / null）也不崩', () {
      final back = ClassroomAliasTable.fromJson([
        {
          'aliasKey': 'k1',
          'room': {'name': 'A', 'capacity': '40'},
        },
        {
          'aliasKey': 'k2',
          'room': {'name': 'B', 'capacity': 40.9},
        },
        {
          'aliasKey': 'k3',
          'room': {'name': 'C', 'capacity': null},
        },
      ]);
      expect(back.resolve('k1')?.capacity, 0, reason: '字符串不是 num → 回落 0');
      expect(back.resolve('k2')?.capacity, 40, reason: '小数取整');
      expect(back.resolve('k3')?.capacity, 0);
    });

    test('非列表 / null / 空列表 → 空表', () {
      expect(ClassroomAliasTable.fromJson(null).isEmpty, isTrue);
      expect(ClassroomAliasTable.fromJson('nope').isEmpty, isTrue);
      expect(ClassroomAliasTable.fromJson(const []).isEmpty, isTrue);
      expect(ClassroomAliasTable.fromJson(const <String, Object>{}).isEmpty, isTrue);
    });
  });

  group('接进命中链路：三级顺序', () {
    const dropdown = <ClassroomInfo>[
      ClassroomInfo(code: '1000752', name: '蛟北区G301', capacity: 69),
      ClassroomInfo(code: '1009999', name: '蛟三教3101', capacity: 40),
    ];

    test('不传别名表 → 行为与加这一级之前逐字一致（既有调用点零改动）', () {
      expect(classroomInfoNamed(dropdown, '蛟三教3101')?.code, '1009999');
      expect(classroomInfoNamed(dropdown, '蛟北区G301')?.code, '1000752');
      expect(classroomInfoNamed(dropdown, '不存在的')?.code, isNull);
      // 第二级：互相包含（'G301' 是 '蛟北区G301' 的子串）
      expect(classroomInfoNamed(dropdown, 'G301')?.code, '1000752');
    });

    test('★ 别名表排第一：用户登记过的对照不许被后面的猜测推翻', () {
      // 「G301」在第二/三级里会命中「蛟北区G301」（互相包含）。
      // 用户偏说它是「蛟三教3101」——那必须听用户的。
      final table = const ClassroomAliasTable.empty().upsert(
        room: const ClassroomInfo(code: '1009999', name: '蛟三教3101', capacity: 40),
        alias: 'G301',
        source: '用户登记',
      );
      // ⚠ 必须先证「不传表时它确实会被猜成另一间」——否则这条测试即使通过，
      //   也证明不了「别名表 > 猜测」这个顺序（可能只是碰巧）。
      expect(
        classroomInfoNamed(dropdown, 'G301')?.code,
        '1000752',
        reason: '前提：不传表时靠互相包含猜到了蛟北区G301',
      );
      expect(
        classroomInfoNamed(dropdown, 'G301', aliases: table)?.code,
        '1009999',
        reason: '别名表 > 全等 > 互相包含',
      );
    });

    test('★ 快照兜底：清单里没有这间时，返回表里的实体（离线也有容量/类型）', () {
      const offline = ClassroomInfo(
        code: '1000752',
        name: '蛟北区G301',
        capacity: 69,
        kind: '公共实验室',
      );
      final table = const ClassroomAliasTable.empty().upsert(
        room: offline,
        alias: '北区G301',
      );
      // 清单是空的（拿不到教室下拉）→ 仍要答得出来
      final hit = classroomInfoNamed(const [], '北区G301', aliases: table);
      expect(hit?.capacity, 69);
      expect(hit?.kind, '公共实验室');
    });

    test('★ 活的清单优先于快照（教务改了容量，不能被旧快照骗）', () {
      const stale = ClassroomInfo(
        code: '1000752',
        name: '蛟北区G301',
        capacity: 69, // 表里记的是旧值
      );
      const live = ClassroomInfo(
        code: '1000752',
        name: '蛟北区G301',
        capacity: 120, // 教务现在改成 120
      );
      final table = const ClassroomAliasTable.empty().upsert(
        room: stale,
        alias: '北区G301',
      );
      final hit = classroomInfoNamed(const [live], '北区G301', aliases: table);
      expect(hit?.capacity, 120, reason: '快照只是兜底');
      expect(identical(hit, live), isTrue);
    });

    test('别名表命中但清单里有「同码不同名」的活对象 → 也还活的', () {
      const stale = ClassroomInfo(
        code: '1000752',
        name: '蛟北区G301',
        capacity: 69,
      );
      // 教务把名字改了（G301 → G301A），码没变
      const renamed = ClassroomInfo(
        code: '1000752',
        name: '蛟北区G301A',
        capacity: 69,
      );
      final table = const ClassroomAliasTable.empty().upsert(
        room: stale,
        alias: '北区G301',
      );
      final hit = classroomInfoNamed(const [renamed], '北区G301', aliases: table);
      expect(identical(hit, renamed), isTrue, reason: '码相同 → 是同一间，以活的为准');
    });

    test('别名表没命中时照旧走原来的两级（不因为传了表就退化）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '完全不相关',
      );
      expect(classroomInfoNamed(dropdown, '蛟北区G301', aliases: table)?.code, '1000752');
      expect(classroomInfoNamed(dropdown, 'G301', aliases: table)?.code, '1000752');
      expect(classroomInfoNamed(dropdown, '没说过的', aliases: table)?.code, isNull);
    });

    test('空名照旧返回 null（不查表、不命中）', () {
      final table = const ClassroomAliasTable.empty().upsert(
        room: _j3,
        alias: '三教3101',
      );
      expect(classroomInfoNamed(dropdown, '', aliases: table), isNull);
      expect(classroomInfoNamed(dropdown, '   ', aliases: table), isNull);
    });
  });

  group('源码守卫', () {
    test('别名表定义在实体层，且 feature 侧只有转发', () {
      final domain = _read('lib/domain/entities/classroom_aliases.dart');
      expect(domain.contains('class ClassroomAliasTable'), isTrue);
      expect(domain.contains('class ClassroomAlias'), isTrue);
      // 实体层不许碰 IO（与 classroom_free_test 的同名守卫互为补充）
      for (final needle in ['package:flutter', 'hive', 'dart:io']) {
        expect(
          domain.contains(needle),
          isFalse,
          reason: '实体层只放纯模型与纯逻辑；落盘在 features/*/data/（$needle）',
        );
      }
      final facade = _read(
        'lib/features/ims/public_query/domain/classroom_free.dart',
      );
      expect(
        facade.contains('export') &&
            facade.contains('domain/entities/classroom_aliases.dart'),
        isTrue,
        reason: '既有 import 路径要靠 export 转发继续可用',
      );
    });

    test('落盘层不同步云（excluded 白名单里写明理由），且不在 synced 白名单里', () {
      final payload = _read('lib/features/library_sync/data/libsp_payload.dart');
      expect(payload.contains("'classroomAliases'"), isTrue);
      // 定位到 excluded 列表那一段里确实有它
      final excludedAt = payload.indexOf('kLibspExcludedBoxes');
      expect(excludedAt, greaterThan(-1));
      final excludedBlock = payload.substring(excludedAt);
      expect(
        excludedBlock.contains("'classroomAliases'"),
        isTrue,
        reason: '要嘛写明同步、要嘛写明不同步 —— 不许两边都没有（那就成了静默决定）',
      );
    });
  });
}

/// 读源码（源码守卫用；与 `classroom_free_test.dart` 同款）。
String _read(String path) => File(path).readAsStringSync();
