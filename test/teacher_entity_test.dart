/// 教师实体（`lib/domain/entities/teacher.dart`）与「课表条目合成教师」的守卫测试
/// —— 2026-10-11 立（实体层第二轮 · 四族里的第二族）。
///
/// 这一族最要紧的不是值语义，而是 **`ScheduleEntry.fromJson` 的历史兼容**：
/// 课表缓存是 JSON 串进 Hive，用户手里有 2026-10-11 之前写的旧存档
/// （平铺的 `teacherCode` / `teacherName`）。换键名之后若只认新形状，
/// `str()` 会对缺键回 `''` —— **不报错、不崩，教师静默变空**，没人会发现。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/domain/entities/teacher.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';

/// 一条最小的合法旧存档条目（除教师外字段齐全）。
///
/// [teacherCode] / [teacherName] / [teacher] **只写给了的那些** —— 这样才测得出
/// 「旧形状」「新形状」「两者都在」「两者都没有」四种存档。
/// （用命令式塞键，而不是 map 字面量里的条件元素：`use_null_aware_elements`
///   那条 lint 会把 `if (x != null) 'k': x` 判成应该用 `?`。）
Map<String, dynamic> _legacyEntry({
  String? teacherCode,
  String? teacherName,
  Map<String, dynamic>? teacher,
}) {
  final m = <String, dynamic>{
    'classCode': '001567-056',
    'className': '主干+',
    'courseCode': '1004600282',
    'courseName': '大学英语II',
    'totalHours': 64,
    'credits': 4.0,
    'studyNature': '初修',
    'selectionStatus': '选中',
    'isCrossMajor': false,
    'hasTextbook': true,
    'classTimes': const <Object>[],
  };
  if (teacherCode != null) m['teacherCode'] = teacherCode;
  if (teacherName != null) m['teacherName'] = teacherName;
  if (teacher != null) m['teacher'] = teacher;
  return m;
}

void main() {
  group('Teacher 值语义', () {
    test('有工号就认工号（同一个人在这张课表里恒同码）', () {
      const a = Teacher(code: '1200600448', name: '教师辰');
      const b = Teacher(code: '1200600448', name: '教师辰');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('★ 工号相同、姓名不同 → 仍视为同一人（姓名可能改过 / 来源写法不同）', () {
      const a = Teacher(code: 'T1', name: '张三');
      const b = Teacher(code: 'T1', name: '张三老师');
      expect(a, b, reason: '有稳定工号时不拿姓名当身份');
    });

    test('★ 都没工号时退到去空白的字面相等（不模糊认人）', () {
      const a = Teacher(code: '', name: '张三');
      const b = Teacher(code: '', name: ' 张三 ');
      const c = Teacher(code: '', name: '张三丰');
      expect(a, b);
      expect(a == c, isFalse, reason: '中文重名是常态，同名 ≠ 同人');
    });

    test('★ 一边有码一边没码 → 不相等（没码的那边没有身份，不能替它认领）', () {
      const withCode = Teacher(code: 'T1', name: '张三');
      const noCode = Teacher(code: '', name: '张三');
      expect(withCode == noCode, isFalse);
      expect(noCode == withCode, isFalse, reason: '对称性');
    });

    test('★ 不变量：任何对象恒等于自身（空码 + 空名也要成立）', () {
      const empty = Teacher(code: '', name: '');
      expect(empty == empty, isTrue);
      expect(empty.hashCode, empty.hashCode);
      for (final t in const [
        Teacher(code: '', name: ''),
        Teacher(code: 'T1', name: ''),
        Teacher(code: '', name: '张三'),
        Teacher(code: 'T1', name: '张三'),
      ]) {
        expect(t == t, isTrue, reason: t.toString());
        expect({t}, hasLength(1), reason: 'Set 去重不能炸：${t.toString()}');
      }
    });

    test('便利谓词：匿名 / 有稳定 id', () {
      expect(const Teacher(code: 'T1', name: '张三').hasStableId, isTrue);
      expect(const Teacher(code: 'T1', name: '张三').isAnonymous, isFalse);
      expect(const Teacher(code: '', name: '张三').hasStableId, isFalse);
      expect(const Teacher(code: '', name: '张三').isAnonymous, isTrue);
    });
  });

  group('★ ScheduleEntry.fromJson：教师的历史兼容（本轮最主要的风险）', () {
    test('新形状：teacher 嵌套对象', () {
      final e = ScheduleEntry.fromJson(
        _legacyEntry(teacher: {'code': '1200600448', 'name': '教师辰'}),
      )!;
      expect(e.teacher.code, '1200600448');
      expect(e.teacher.name, '教师辰');
    });

    test('★ 旧形状：平铺的 teacherCode / teacherName 必须照样认出来', () {
      // 这条就是「用户已缓存的课表不会掉教师」的守卫。
      final e = ScheduleEntry.fromJson(
        _legacyEntry(teacherCode: '1200000001', teacherName: '教师辰'),
      )!;
      expect(e.teacherCode, '1200000001', reason: '旧存档的工号不能丢');
      expect(e.teacherName, '教师辰', reason: '旧存档的姓名不能丢');
    });

    test('混杂：只有 teacherCode（旧写入被打断）→ 姓名空、工号仍在', () {
      final e = ScheduleEntry.fromJson(_legacyEntry(teacherCode: 'T1'))!;
      expect(e.teacherCode, 'T1');
      expect(e.teacherName, '');
    });

    test('混杂：只有 teacherName（手工补课那类）→ 工号空、姓名仍在', () {
      final e = ScheduleEntry.fromJson(_legacyEntry(teacherName: '张三'))!;
      expect(e.teacherCode, '');
      expect(e.teacherName, '张三');
      expect(e.teacher.isAnonymous, isTrue);
    });

    test('两个形状都没有 → 空教师（不崩、不回 null）', () {
      final e = ScheduleEntry.fromJson(_legacyEntry())!;
      expect(e.teacherCode, '');
      expect(e.teacherName, '');
    });

    test('嵌套 teacher 里字段类型脏 → 回落空串，不崩', () {
      final e = ScheduleEntry.fromJson(
        _legacyEntry(teacher: {'code': 42, 'name': null}),
      )!;
      expect(e.teacherCode, '');
      expect(e.teacherName, '');
    });

    test('★ 新形状优先于旧形状（同一条目里两者都在时）', () {
      final e = ScheduleEntry.fromJson(
        _legacyEntry(
          teacher: {'code': 'NEW', 'name': '新'},
          teacherCode: 'OLD',
          teacherName: '旧',
        ),
      )!;
      expect(e.teacherCode, 'NEW');
      expect(e.teacherName, '新');
    });

    test('★ 往返：toJson → jsonEncode → jsonDecode → fromJson 教师逐值不变', () {
      const src = Teacher(code: '1200600448', name: '教师辰');
      final e = ScheduleEntry.fromJson(jsonDecode(jsonEncode(
        _legacyEntry(teacher: {'code': src.code, 'name': src.name}),
      )))!;
      expect(e.teacher, src);
      // 且写出去的是**新形状**（不再写平铺键）
      final out = e.toJson();
      expect(out['teacher'], {'code': '1200600448', 'name': '教师辰'});
      expect(out.containsKey('teacherCode'), isFalse, reason: '旧键不再写');
      expect(out.containsKey('teacherName'), isFalse, reason: '旧键不再写');
    });

    test('课程名缺失仍然回 null（既有口径不变）', () {
      final raw = _legacyEntry(teacherName: '张三')..remove('courseName');
      expect(ScheduleEntry.fromJson(raw), isNull);
    });
  });

  group('源码守卫', () {
    test('教师实体在 lib/domain，且 feature 侧不再自己造一件', () {
      // 判据按**定义行**，不是子串（转发说明里必然出现这些名字）。
      final src = _read('lib/domain/entities/teacher.dart');
      expect(src.contains('class Teacher'), isTrue);
      expect(
        src.contains('package:flutter') || src.contains('dart:io'),
        isFalse,
        reason: '实体层只放纯模型与纯逻辑',
      );
      // ScheduleEntry 上不该再有平铺的 final 字段（只剩 getter 转发）
      final entry = _read('lib/features/ims/schedule/domain/schedule_entry.dart');
      expect(
        entry.contains('final String teacherCode;'),
        isFalse,
        reason: 'teacherCode 已合成进 Teacher，只该留 getter',
      );
      expect(
        entry.contains('final String teacherName;'),
        isFalse,
        reason: 'teacherName 已合成进 Teacher，只该留 getter',
      );
      expect(entry.contains('final Teacher teacher;'), isTrue);
    });
  });
}

String _read(String path) => File(path).readAsStringSync();
