/// 小程序校历「合并数据源」仓库。
///
/// 优先实时（设置中填了平台 GUID）：POST getSchoolCalendar 拉当前全部学期；
/// 无 GUID 或实时失败时回退到内置离线快照 [wxcalOfflineTerms]。
library;

import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_offline_data.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_source.dart';

/// The resolved dataset and its actual provenance, not live-source eligibility.
class WxArrangementSnapshot {
  const WxArrangementSnapshot(this.terms, this.sourceReason);

  final List<WxSemesterArrangement> terms;
  final WxArrangementSourceReason sourceReason;

  bool get isLive => sourceReason.isLive;
}

/// 把内置离线快照（const 双层模型）转成运行时域模型。
List<WxSemesterArrangement> wxcalOfflineToDomain() => [
      for (final t in wxcalOfflineTerms)
        WxSemesterArrangement(
          id: t.id,
          term: t.term,
          start: DateTime.parse(t.start),
          end: DateTime.parse(t.end),
          style: _styleOf(t.style),
          events: [
            for (final e in t.events)
              WxCalEvent(
                from: DateTime.parse(e.from),
                to: DateTime.parse(e.to ?? e.from),
                text: e.text,
                category: e.category,
              ),
          ],
          notes: t.notes,
        ),
    ];

WxArrangementStyle _styleOf(String s) => switch (s) {
      'lines' => WxArrangementStyle.lines,
      'table' => WxArrangementStyle.table,
      'paragraph' => WxArrangementStyle.paragraph,
      _ => WxArrangementStyle.empty,
    };

/// 校历合并数据源仓库。
class WxcalRepository {
  /// 平台 GUID（用户设置）；为空则仅用离线快照。
  final String? guid;

  /// 平台 appSecret 覆盖值；生产不传时使用构建参数 BN_APP_SECRET。
  ///
  /// 保留该参数只为测试固定向量与协议回放注入合成值。
  final String? secret;

  final WxcalRemoteDataSource live;

  const WxcalRepository({required this.guid, required this.live, this.secret});

  bool get hasGuid => guid != null && guid!.trim().isNotEmpty;

  /// 实时源是否可用：需要用户 GUID 与构建密钥（或显式注入的测试密钥）。
  /// 只表示能尝试请求；实际来源以 [fetchWithSource] 的结果为准。
  bool get hasLive => canUseLiveSource(guid, secret: secret);

  /// 拉取全部学期安排；实时失败自动回退离线（调用方可在 UI 提示源）。
  Future<List<WxSemesterArrangement>> fetchAll() async =>
      (await fetchWithSource()).terms;

  Future<WxArrangementSnapshot> fetchWithSource() async {
    WxArrangementSnapshot fallback(WxArrangementSourceReason reason) =>
        WxArrangementSnapshot(wxcalOfflineToDomain(), reason);

    if (!hasGuid) return fallback(WxArrangementSourceReason.guidMissing);
    if (!hasLive) return fallback(WxArrangementSourceReason.buildKeyMissing);
    try {
      final terms = await live.fetchAll(guid: guid!.trim(), secret: secret);
      return terms.isEmpty
          ? fallback(WxArrangementSourceReason.liveEmpty)
          : WxArrangementSnapshot(terms, WxArrangementSourceReason.live);
    } catch (_) {
      return fallback(WxArrangementSourceReason.liveFailed);
    }
  }

  /// 在结果中找 (xn, xq) 对应的学期（无匹配返回 null，如暑期 xq=2）。
  static WxSemesterArrangement? findByTerm(
    List<WxSemesterArrangement> all, {
    required int xn,
    required int xq,
  }) {
    for (final a in all) {
      if (a.matches(xn: xn, xq: xq)) return a;
    }
    return null;
  }
}
