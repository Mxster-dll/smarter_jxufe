/// 课程**身份**（`lib/domain/entities/course_ref.dart`）的守卫测试
/// —— 2026-10-11 立（实体层第三族 · 课程）。
///
/// 这一族的口径与前两族**不同**（文件头写了：统一身份、不统一形状），所以守卫重点也不同：
/// 1. **归一键必须还是原来那份口径** —— 它是从 `geNormalizeCourseName` 原文搬来的，
///    搬动不许改变行为（`ge_chaoxing_sync_test` 的 7 例仍在守旧名，两边互为交叉验证）；
/// 2. **归一函数只有一份实现**（`geNormalizeCourseName` 必须是转发，不许留第二份）；
/// 3. 值语义三条不变量（恒等自反 / hashCode 一致 / 不做模糊匹配）；
/// 4. [matchCourseName] 三档分明，且 **fuzzy 明说自己是猜**。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/domain/entities/course_ref.dart';

void main() {
  group('归一键（从 geNormalizeCourseName 原文搬来，口径不许变）', () {
    test('小写 + 去全部空白', () {
      expect(normalizeCourseNameOf('  高等数学  '), '高等数学');
      expect(normalizeCourseNameOf('Data  Structure'), 'datastructure');
    });

    test('全角括号 / 方括号 / 冒号 / 连字符 / 间隔号 → 半角', () {
      expect(normalizeCourseNameOf('大学英语（读写）'), '大学英语(读写)');
      expect(normalizeCourseNameOf('专题【一】'), '专题[一]');
      expect(normalizeCourseNameOf('说明：甲'), '说明:甲');
      expect(normalizeCourseNameOf('甲－乙—丙'), '甲-乙-丙');
      expect(normalizeCourseNameOf('甲·乙'), '甲乙');
    });

    test('★ 剥学期前缀：`261学期…` 与裸三位码两种写法都要认', () {
      // 这两种写法在学习通里**都真实存在**（见 ge_chaoxing_works 的原注释）。
      expect(normalizeCourseNameOf('261学期 计算机组成原理'), '计算机组成原理');
      expect(normalizeCourseNameOf('253程序设计实训'), '程序设计实训');
    });

    test('三位码后面紧跟数字时不剥（避免把课程名里的数字吃掉）', () {
      // 判据是 `^\d{3}(?=[^\d]|$)`：`2536程序设计` 的第四位仍是数字 → 不剥。
      expect(normalizeCourseNameOf('2536程序设计'), '2536程序设计');
    });

    test('空串 / 纯空白 → 空串（调用方据此判「认不出」）', () {
      expect(normalizeCourseNameOf(''), '');
      expect(normalizeCourseNameOf('   '), '');
    });
  });

  group('CourseRef 值语义', () {
    test('有教务码就认码（四家共用一套码 → 零误判）', () {
      const a = CourseRef(code: '1003000011', name: '高等数学');
      const b = CourseRef(code: '1003000011', name: '高等数学（上）');
      expect(a, b, reason: '有稳定码时不拿姓名/课名当身份');
      expect(a.hashCode, b.hashCode);
    });

    test('都没码 → 比归一键（全等）', () {
      const a = CourseRef(name: '大学英语（读写）');
      const b = CourseRef(name: '大学英语(读写)');
      expect(a, b, reason: '全角/半角括号在归一键里已抹平');
    });

    test('★ 一边有码一边没码 → 不相等（没码的那边没有身份）', () {
      const withCode = CourseRef(code: '1003000011', name: '高等数学');
      const noCode = CourseRef(name: '高等数学');
      expect(withCode == noCode, isFalse);
      expect(noCode == withCode, isFalse, reason: '对称性');
    });

    test('★ 不变量：任何对象恒等于自身（空码 + 空名也要成立）', () {
      const empty = CourseRef(name: '');
      expect(empty == empty, isTrue);
      for (final c in const [
        CourseRef(name: ''),
        CourseRef(code: 'X', name: ''),
        CourseRef(name: '高等数学'),
        CourseRef(code: 'X', name: '高等数学'),
      ]) {
        expect(c == c, isTrue, reason: c.toString());
        expect({c}, hasLength(1), reason: 'Set 去重不能炸：${c.toString()}');
        expect(c.hashCode, c.hashCode);
      }
    });

    test('便利谓词：匿名 / 有稳定 id / key', () {
      expect(const CourseRef(code: 'X', name: '甲').hasStableId, isTrue);
      expect(const CourseRef(name: '甲').isAnonymous, isTrue);
      expect(const CourseRef(name: '大学英语（读写）').key, '大学英语(读写)');
    });

    test('★ `==` 不做模糊匹配 —— 名字「差不多」归 matchCourseName，不归 ==', () {
      const a = CourseRef(name: '线性代数');
      const b = CourseRef(name: '线性代数(工)');
      expect(a == b, isFalse, reason: '归一键不同就是不同');
      // 但「是不是可能同一门」由 matchCourseName 回答（它明说自己是猜）。
      expect(matchCourseName(a.name, b.name), CourseNameMatch.fuzzy);
    });
  });

  group('matchCourseName：三档分明，且 fuzzy 明说自己是猜', () {
    test('exact：归一后全等', () {
      expect(
        matchCourseName('大学英语（读写）', '大学英语(读写)'),
        CourseNameMatch.exact,
      );
      expect(matchCourseName('261学期 线性代数', '线性代数'), CourseNameMatch.exact);
    });

    test('fuzzy：互相包含（本仓长期口径：线性代数 ↔ 线性代数(工)）', () {
      expect(matchCourseName('线性代数', '线性代数(工)'), CourseNameMatch.fuzzy);
      expect(matchCourseName('线性代数(工)', '线性代数'), CourseNameMatch.fuzzy);
    });

    test('★ none：认不出就是 none —— 调用方必须如实说「认不出」，不许猜', () {
      expect(matchCourseName('高等数学', '大学英语'), CourseNameMatch.none);
      expect(matchCourseName('', '高等数学'), CourseNameMatch.none);
      expect(matchCourseName('高等数学', '   '), CourseNameMatch.none);
    });
  });

  group('源码守卫：归一与匹配各只有一份实现', () {
    test('★ ge_chaoxing_works 里不许再有归一的实现或转发', () {
      final seam = _read(
        'lib/features/score_estimate/data/ge_chaoxing_works.dart',
      );
      // 旧名彻底退休：匹配改用 matchCourseName 之后它已一个调用方都没有。
      expect(
        seam.contains('String geNormalizeCourseName('),
        isFalse,
        reason: '旧名已无调用方，留着就是陈旧件；测试也已改用 normalizeCourseNameOf',
      );
      // 实现体的特征字符不许出现在那个文件里（搬走就该搬干净）。
      for (final needle in [
        "replaceAll('【'",
        "replaceAll('·'",
        r"RegExp(r'^\d{3}学期')",
      ]) {
        expect(
          seam.contains(needle),
          isFalse,
          reason: '归一实现只许在实体层，这里不许留第二份：$needle',
        );
      }
    });

    test('★ 学习通匹配必须走实体层的 matchCourseName，不许内联再写一套', () {
      // ⚠ 必须先**跳掉注释行**再判 —— 否则守卫会匹配到它自己那段说明文字
      //   （本仓踩过同一个坑：`_codeHits` 的存在就是为这个）。
      final seam = _codeOf(
        'lib/features/score_estimate/data/ge_chaoxing_works.dart',
      );
      expect(
        seam.contains('matchCourseName(courseName, c.displayName)'),
        isTrue,
        reason: '教务 ↔ 学习通 的认法只有一个出处',
      );
      expect(
        seam.contains('n == target') || seam.contains('target.contains(n)'),
        isFalse,
        reason: '那两行内联判据正是 matchCourseName 的第二份实现，已收口',
      );
    });

    test('★ 课程归一的实现在实体层，且实体层保持纯净', () {
      final src = _read('lib/domain/entities/course_ref.dart');
      expect(src.contains('String normalizeCourseNameOf('), isTrue);
      expect(src.contains('class CourseRef'), isTrue);
      for (final needle in ['package:flutter', 'dart:io', 'hive']) {
        expect(
          src.contains(needle),
          isFalse,
          reason: '实体层只放纯模型与纯逻辑：$needle',
        );
      }
    });

    test('★ ge_curriculum 也走同一份归一（原来那套「只去空白+小写」已删）', () {
      final src = _read('lib/features/score_estimate/data/ge_curriculum.dart');
      expect(src.contains('normalizeCourseNameOf('), isTrue);
      expect(
        src.contains("replaceAll(RegExp(r'\\s+'), '').toLowerCase()"),
        isFalse,
        reason: '弱归一（只去空白+小写）会静默漏匹配全角括号/学期前缀，已换成课程口径',
      );
    });
  });
}

String _read(String path) => File(path).readAsStringSync();

/// 读源码并**跳掉注释行**（源码守卫判「有没有某段实现」时必须用这个 ——
/// 说明文字里必然会出现那些字面量，不跳就会自己误报自己）。
String _codeOf(String path) => _read(path)
    .split('\n')
    .map((l) => l.split('//').first)
    .join('\n');
