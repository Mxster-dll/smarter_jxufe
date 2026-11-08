/// 体测接口结果 → 预警领域读数（**两个平台共用这一份转换**）。
///
/// 为什么要单独一个文件：Android 后台那趟与桌面端取数口都要把
/// `TiceResult`（`features/tice/data/models`）翻成 `TiceReading`
/// （`features/alerts/domain/tice_alert.dart`）—— 转换只有一处，
/// 免得两边对「提示文本 / 无记录 / 多学年重叠」的解释漂移。
library;

import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';

/// 把 `queryYears` 的结果拼成一份读数。
///
/// 规则：
/// - **任一年返回提示文本**（非查询时段 / 系统维护）→ 整趟按提示算：
///   服务端的时段限制对所有学年一致，没必要逐学年判断；
/// - 各年返回的 `stuResult` 可能重叠（一次查询常常带回多个学年）→ 按学年去重，
///   后出现的覆盖先出现的；
/// - 一条记录都没有 → `noRecord`（把服务端原文带出来，如「该生成绩尚未上传(含免测)」）。
TiceReading ticeReadingFromResults(Map<int, TiceResult> results) {
  if (results.isEmpty) {
    return const TiceReading(
      kind: TiceReadingKind.noRecord,
      message: '没有可查询的学年',
    );
  }
  for (final result in results.values) {
    if (result.isNotice) {
      return TiceReading(kind: TiceReadingKind.notice, message: result.message.trim());
    }
  }

  final byYear = <int, TiceYearResult>{};
  for (final result in results.values) {
    for (final year in result.years) {
      byYear[year.year] = year;
    }
  }
  if (byYear.isEmpty) {
    var message = '';
    for (final result in results.values) {
      final text = result.message.trim();
      if (text.isNotEmpty) {
        message = text;
        break;
      }
    }
    return TiceReading(kind: TiceReadingKind.noRecord, message: message);
  }

  final years = <TiceYearReading>[
    for (final year in byYear.values)
      TiceYearReading(
        year: year.year,
        totalScore: year.totalScore,
        totalGrade: year.totalGrade,
      ),
  ]..sort((a, b) => a.year.compareTo(b.year));
  return TiceReading(kind: TiceReadingKind.ok, years: years);
}
