/// 「出成绩了」通知**收口**的守卫（行为修复 · 2026-10-11）。
///
/// 背景（`docs/待办细化-2026-10-11.md` ⑦ 的 7.3 · 详见 §51.4）：
/// `NotificationService.showGradeChanges({addedNames, removedNames})` 从前是
/// **四处定义、全仓零调用**的死代码，而成绩页自己拼了第二份文案
/// （`grades_screen.dart` 的 `_showChangesSnackBar`）—— 违反「同一件事只许一个实现」。
/// 本次把它**接上线并收口**：
/// ① 文案与通知 id 的唯一实现搬到 `lib/shared/domain/grade_change_text.dart`
///    （住在 shared 是为了不造出 feature 双向依赖环）；
/// ② 成绩页改成调 `showGradeChanges` + 同一份文案；
/// ③ 通知 id 按**课程名**算（同一门课原地更新，撤回不刷屏）；
/// ④ Android 侧从前用 `DateTime.now()` 当 id（每次都留一条）也一并修掉。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/shared/domain/grade_change_text.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('★ 唯一文案实现', () {
    test('gradeChangeText 是唯一出处：新增 / 撤回都从它出文案', () {
      final text = gradeChangeText(
        addedNames: const ['高等数学'],
        removedNames: const ['线性代数'],
      );
      expect(text.title, '成绩更新');
      expect(text.summary, '高等数学 出成绩了；线性代数 成绩已撤回');
      expect(text.entries.map((e) => e.courseName), ['高等数学', '线性代数']);
      expect(text.entries.first.removed, isFalse);
      expect(text.entries.last.removed, isTrue);
    });

    test('空白课程名直接丢掉（否则会弹一条「 出成绩了」）', () {
      expect(
        gradeChangeText(addedNames: const [' ', ''], removedNames: const []).isEmpty,
        isTrue,
      );
      expect(
        gradeChangeText(addedNames: const [' 高等数学 '], removedNames: const [])
            .lines,
        ['高等数学 出成绩了'],
        reason: '课程名首尾空白要收拢',
      );
    });
  });

  group('★ 通知 id：按课程名算（同一门课原地更新）', () {
    test('落在登记区间内且稳定（跨进程同一个 id）', () {
      for (final name in ['高等数学', '线性代数', '大学英语（三）']) {
        final id = gradeAlertNotifyId(name);
        expect(id, greaterThanOrEqualTo(gradeAlertNotifyIdBase));
        expect(id, lessThan(gradeAlertNotifyIdBase + gradeAlertNotifyIdSpan));
        expect(id, gradeAlertNotifyId(name));
      }
      expect(
        gradeAlertOverflowNotifyId,
        gradeAlertNotifyIdBase + gradeAlertNotifyIdSpan,
      );
      expect(gradeAlertNotifyIdBase, 972000, reason: '台账改动要同步 §51.8');
    });

    test('★ id 只看课程名：新增与撤回落在同一条通知上（撤回不刷屏）', () {
      final add = gradeChangeText(addedNames: const ['线性代数'], removedNames: const []);
      final remove = gradeChangeText(addedNames: const [], removedNames: const ['线性代数']);
      expect(
        gradeAlertNotifyId(add.entries.single.courseName),
        gradeAlertNotifyId(remove.entries.single.courseName),
        reason: '按整条文案算 id 的话，新增与撤回会变成两条通知',
      );
    });

    test('id 用自己实现的 FNV-1a（不是 String.hashCode：那只保证同一次运行内一致）', () {
      // ⚠ 只看**代码**：注释里为了说明这件事会提到 `String.hashCode`。
      final code = [
        for (final line in _read(
          'lib/shared/domain/grade_change_text.dart',
        ).split('\n'))
          if (!line.trimLeft().startsWith('//')) line,
      ].join('\n');
      expect(code.contains('0x811c9dc5'), isTrue);
      expect(code.contains('.hashCode'), isFalse);
    });
  });

  group('★ 源码守卫：接上线 + 收口第二份实现', () {
    test('showGradeChanges 不再零调用（成绩页必须调它）', () {
      final hits = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.readAsStringSync().contains('showGradeChanges')) {
          hits.add(entity.path.replaceAll(r'\', '/'));
        }
      }
      expect(
        hits,
        contains('lib/features/ims/grades/presentation/grades_screen.dart'),
        reason: '死代码要在这里活过来',
      );
      // 接口 + Noop 在同一文件里；`grade_change_text.dart` 的注释里也提到过这个名字
      // （说明它从前是死代码）→ 一共 5 个文件里出现了这个符号。
      expect(hits, hasLength(5));
      expect(
        hits,
        contains('lib/shared/services/notification_service.dart'),
        reason: '接口与 Noop 实现都还在',
      );
    });

    test('成绩页不再有第二份文案拼装（改成调唯一实现）', () {
      final screen = _read(
        'lib/features/ims/grades/presentation/grades_screen.dart',
      );
      expect(screen.contains('出成绩了'), isFalse);
      expect(screen.contains('成绩已撤回'), isFalse);
      expect(screen.contains('gradeChangeText'), isTrue);
      expect(screen.contains('_showChangesSnackBar'), isFalse);
      expect(
        screen.contains('NotificationService.instance.showGradeChanges'),
        isTrue,
      );
    });

    test('两份系统通知实现也不再各自拼文案（都转调 gradeChangeText）', () {
      for (final path in const [
        'lib/shared/services/android_notification_service.dart',
        'lib/shared/services/windows_notification_service.dart',
      ]) {
        final src = _read(path);
        expect(src.contains('gradeChangeText'), isTrue, reason: path);
        expect(src.contains('出成绩了'), isFalse, reason: '$path 不许再拼一份');
      }
    });

    test('★ Android 侧不再用 now() 当通知 id（每次都留一条会刷屏）', () {
      final android = _read('lib/shared/services/android_notification_service.dart');
      expect(android.contains('gradeAlertNotifyId('), isTrue);
      // ⚠ 只看 `showGradeChanges` 那一段（同一文件里实况窗 / 定时通知用
      // `millisecondsSinceEpoch` 表达**时刻**是正当的）。
      final start = android.indexOf('void showGradeChanges(');
      final body = android.substring(start, android.indexOf('\n  }', start));
      expect(
        body.contains('millisecondsSinceEpoch'),
        isFalse,
        reason: '⑦ 验收 4：同一门课必须原地更新（撤回不刷屏）',
      );
    });
  });
}
