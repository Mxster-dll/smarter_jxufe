enum NetworkStatusTiming { now, scheduled }

/// Describes the requested action, not whether a particular account qualifies.
enum NetworkStatusOptions {
  stop(
    label: '报停',
    effect: '停机后将无法继续使用网络，且系统停止计费。',
    immediateEffect: '提交后马上停机',
    scheduledEffect: '本计费周期结束后自动停机',
  ),
  reopen(
    label: '复通',
    effect: '复通成功后即可继续使用网络并继续计费；余额不足时复通会失败。',
    immediateEffect: '提交后马上恢复',
    scheduledEffect: '选择未来某一天自动复通',
    scheduledRequiresDate: true,
  );

  const NetworkStatusOptions({
    required this.label,
    required this.effect,
    required this.immediateEffect,
    required this.scheduledEffect,
    this.scheduledRequiresDate = false,
  });

  final String label;
  final String effect;
  final String immediateEffect;
  final String scheduledEffect;
  final bool scheduledRequiresDate;

  String get title => '账号$label';

  String labelFor(NetworkStatusTiming timing) => switch (timing) {
    NetworkStatusTiming.now => '立即$label',
    NetworkStatusTiming.scheduled => '预约$label',
  };

  String effectFor(NetworkStatusTiming timing) => switch (timing) {
    NetworkStatusTiming.now => immediateEffect,
    NetworkStatusTiming.scheduled => scheduledEffect,
  };

  bool requiresDate(NetworkStatusTiming timing) =>
      timing == NetworkStatusTiming.scheduled && scheduledRequiresDate;
}
