/// 取数阶段（界面据此显示「正在更新 12/34」）。
enum ChaoxingPhase {
  /// 换证建会话。
  session,

  /// 拉课程清单。
  courses,

  /// 逐课扫描作业。
  works,

  /// 逐课扫描签到（与作业同一批课程，每门课多 1 个请求）。
  signs,

  /// 拉通知。
  notices,

  /// 收尾落缓存。
  done,
}

/// 取数进度。
class ChaoxingProgress {
  const ChaoxingProgress({
    required this.phase,
    required this.done,
    required this.total,
  });

  final ChaoxingPhase phase;
  final int done;
  final int total;

  /// 0..1；[total] ≤ 0 时返回 0（不确定进度）。
  double get fraction => total <= 0 ? 0 : (done / total).clamp(0, 1);

  @override
  String toString() => 'ChaoxingProgress(${phase.name} $done/$total)';
}
