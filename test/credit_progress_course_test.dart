/// 「已修课程」只许有**一份**定义的守卫 —— 2026-10-11 立（课程族合并那轮）。
///
/// 背景：`TakenCourse`（算法输入）与 `CreditProgressCourse`（进度上屏）
/// **六个字段一模一样**，后者只多 `passed` / `scoreText` 两个 getter ——
/// 那是同一份定义拆成两半，输出侧构造时把输入侧每个字段原样抄一遍。
/// 已合并回 [TakenCourse]（两个 getter 直接搬过来）。
///
/// 本文件守两件事：
/// 1. **重复类不许复活**（源码型判据 —— 半年后没人记得住为什么只有一个类）；
/// 2. 合并后 [TakenCourse] 该有的成员都在（`passed` / `scoreText` / `ref` / `courseCode`）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/domain/entities/course_ref.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';

/// 读源码并**跳掉注释行**（判「有没有某个定义」时必须这样 ——
/// 说明文字里必然会出现那个类名，不跳就会自己误报自己）。
String _codeOf(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.split('//').first)
    .join('\n');

void main() {
  group('★ 已修课程只有一份定义（不许再拆回两个类）', () {
    test('`CreditProgressCourse` 这个类在全仓已不存在（含注释外的任何地方）', () {
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final offenders = <String>[];
      for (final f in files) {
        if (_codeOf(f.path).contains('CreditProgressCourse')) offenders.add(f.path);
      }
      expect(
        offenders,
        isEmpty,
        reason: '它已合并进 TakenCourse；再出现就是「同一份定义拆两半」复发',
      );
    });

    test('`TakenCourse` 定义在 credit_progress.dart，且只定义一次', () {
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final defs = <String>[];
      for (final f in files) {
        if (_codeOf(f.path).contains('class TakenCourse')) defs.add(f.path);
      }
      expect(defs, hasLength(1), reason: '只许一处定义，实际：$defs');
      expect(defs.single.replaceAll(r'\', '/'),
          'lib/features/ims/graduation_requirements/domain/credit_progress.dart');
    });
  });

  group('合并后 TakenCourse 的成员（两个 getter 搬过来了 + 身份也用上了）', () {
    test('passed / failed / scoreText 三个上屏谓词都在', () {
      const passed = TakenCourse(
        code: 'A', name: '甲', credit: 2, earned: 2, score: 88,
      );
      expect(passed.passed, isTrue);
      expect(passed.failed, isFalse);
      expect(passed.scoreText, '88');

      const failed = TakenCourse(
        code: 'B', name: '乙', credit: 2, earned: 0, score: 52,
      );
      expect(failed.passed, isFalse);
      expect(failed.failed, isTrue);
      expect(failed.scoreText, '52');

      // 等级制（优秀/良好）解析不出分值 → 上屏破折号。
      const graded = TakenCourse(
        code: 'C', name: '丙', credit: 1, earned: 1,
      );
      expect(graded.scoreText, '—');
    });

    test('scoreText 的取整口径与 creditTextOf 同源（整数不留小数位）', () {
      const c = TakenCourse(
        code: 'A', name: '甲', credit: 2, earned: 2, score: 58.50,
      );
      expect(c.scoreText, creditTextOf(58.5));
      expect(c.scoreText, '58.5');
    });

    test('★ ref：本类也吃课程身份（课程码 + 课名）', () {
      const c = TakenCourse(
        code: '1003000011', name: '大学生安全教育', credit: 1, earned: 1,
      );
      expect(c.ref, const CourseRef(code: '1003000011', name: '大学生安全教育'));
      expect(c.ref.hasStableId, isTrue);
      expect(c.courseCode, '1003000011', reason: '与 ScheduleEntry / GeCourse 同名转发');
    });

    test('缺码的成绩行：ref 只有名字、没有稳定 id', () {
      const c = TakenCourse(code: '', name: '某门课', credit: 1, earned: 1);
      expect(c.ref.hasStableId, isFalse);
      expect(c.ref.isAnonymous, isTrue);
    });
  });
}
