/// 材料库「上传证书 → AI 识图」的解析守卫（2026-11-03 用户需求）。
///
/// 纯函数：提示词生成 / JSON 解析 / 日期归一 —— 都不联网，所以能钉死
/// 「模型返回各种脏格式时，我们填进表单的值仍然合法」。
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/materials/data/material_scan.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_rules.dart';

void main() {
  group('提示词', () {
    test('19 类材料与档位序号都由 zcTypeSpecs 现生成（不手抄）', () {
      final prompt = materialScanSystemPrompt();
      for (final spec in zcTypeSpecs) {
        expect(prompt, contains(spec.id.name), reason: '缺类型 ${spec.id.name}');
      }
      // 档位带序号：国家级[0] / 校级[3]…
      expect(prompt, contains('国家级[0]'));
      expect(prompt, contains('省级[1]'));
      // 荣誉的档位表是「国家级（10 分）」这种带分值的，序号照样要有。
      expect(prompt, contains('（10 分）[0]'));
      // 只输出 JSON 的硬要求。
      expect(prompt, contains('只输出 JSON'));
      // 日期允许为 null（证书还没下来）。
      expect(prompt, contains('就 null'));
    });

    test('题型清单里每条都带 label（模型据此判断，不给中文会乱选）', () {
      final prompt = materialScanSystemPrompt();
      expect(prompt, contains('学科竞赛获奖'));
      expect(prompt, contains('荣誉称号 · 个人'));
    });
  });

  group('解析', () {
    test('标准 JSON → 结果齐全', () {
      final r = parseMaterialScanResult(
        '{"type":"contest","name":"全国大学生数学建模竞赛","levelIndex":0,'
        '"optionIndex":1,"date":"2025-09-15","org":"中国工业与应用数学学会",'
        '"confidence":"high","reason":"证书抬头与印章"}',
      )!;
      expect(r.typeId, ZcTypeId.contest);
      expect(r.name, '全国大学生数学建模竞赛');
      expect(r.levelIndex, 0);
      expect(r.optionIndex, 1);
      expect(r.dateIso, '2025-09-15');
      expect(r.org, '中国工业与应用数学学会');
      expect(r.lowConfidence, isFalse);
      expect(r.reason, '证书抬头与印章');
    });

    test('```json 围栏 + 前后解释 → 剥掉再解析', () {
      final r = parseMaterialScanResult(
        '好的，识别结果如下：\n```json\n{"type":"honorP","name":"优秀学生","confidence":"low"}\n```\n需要补充请告诉我。',
      )!;
      expect(r.typeId, ZcTypeId.honorP);
      expect(r.name, '优秀学生');
      expect(r.lowConfidence, isTrue);
    });

    test('没有围栏、前后夹解释 → 截第一个 { 到最后一个 }', () {
      final r = parseMaterialScanResult(
        '以下是结果 {"type":"foreign","name":"大学英语四级"} 请核对。',
      )!;
      expect(r.typeId, ZcTypeId.foreign);
      expect(r.name, '大学英语四级');
    });

    test('类型给中文 label 也认', () {
      final r = parseMaterialScanResult('{"type":"荣誉称号 · 集体","name":"先进班集体"}')!;
      expect(r.typeId, ZcTypeId.honorG);
    });

    test('档位给文案也认（「校级」→ 表 6 的校级那一档）', () {
      final r = parseMaterialScanResult(
        '{"type":"honorP","name":"优秀学生","levelIndex":"校级"}',
      )!;
      expect(r.levelIndex, zcHonorPLevels.indexWhere((h) => h.$1 == '校级'));
    });

    test('字段名同义（level / opt / organization）都认', () {
      final r = parseMaterialScanResult(
        '{"type":"contest","name":"蓝桥杯","level":1,"opt":2,"organization":"工信部"}',
      )!;
      expect(r.levelIndex, 1);
      expect(r.optionIndex, 2);
      expect(r.org, '工信部');
    });

    test('序号越界 → null（不越界、交给用户选）', () {
      final r = parseMaterialScanResult(
        '{"type":"contest","name":"x","levelIndex":99,"optionIndex":-1}',
      )!;
      expect(r.levelIndex, isNull);
      expect(r.optionIndex, isNull);
    });

    test('类型不认 / 没名称 / 不是 JSON → null', () {
      expect(parseMaterialScanResult('{"type":"不存在","name":"x"}'), isNull);
      expect(parseMaterialScanResult('{"type":"contest","name":"   "}'), isNull);
      expect(parseMaterialScanResult('not json'), isNull);
      expect(parseMaterialScanResult(''), isNull);
      expect(parseMaterialScanResult('{"name":"缺类型"}'), isNull);
    });

    test('日期多种写法归一；只有年份 / 认不出 → 空串（允许留空保存）', () {
      expect(normalizeMaterialDate('2025-06-01'), '2025-06-01');
      expect(normalizeMaterialDate('2025/6/1'), '2025-06-01');
      expect(normalizeMaterialDate('2025年6月1日'), '2025-06-01');
      expect(normalizeMaterialDate('2025.6.1'), '2025-06-01');
      expect(normalizeMaterialDate('2025年'), '');
      expect(normalizeMaterialDate(''), '');
      expect(normalizeMaterialDate('下个月'), '');
      expect(normalizeMaterialDate('2025-13-01'), '');
      expect(normalizeMaterialDate('1840-01-01'), '');
    });

    test('图片 → data URL（OpenAI 多模态格式）', () {
      final url = materialScanDataUrl(Uint8List.fromList([1, 2, 3]), 'image/png');
      expect(url, 'data:image/png;base64,AQID');
      expect(
        materialScanDataUrl(Uint8List.fromList([1]), ''),
        startsWith('data:image/jpeg;base64,'),
        reason: '空 mime 回落 jpeg',
      );
    });
  });
}
