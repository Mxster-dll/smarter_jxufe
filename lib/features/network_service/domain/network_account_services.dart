import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_status_options.dart';

extension NetworkAccountServices on NetworkAccount {
  /// The account card uses the dashboard read, not the usage snapshot.
  String? get serviceBillingCycle => startAt == null && expireAt == null
      ? null
      : netFeeCycleText(startAt: startAt, expireAt: expireAt);
}

/// These are entry points, not the selected account's eligibility to submit.
enum NetworkAccountServiceEntry {
  stop('stop', '报停后状态变为「停机」，无法上网且系统停止计费'),
  reopen('reopen', '停机状态下可复通；余额不足会失败'),
  reservePackage('reserve-package', NetworkPackageOptions.effectText),
  bindOperator('bind-operator', '学校未启用运营商对接功能，暂不可用');

  const NetworkAccountServiceEntry(this.id, this.description);

  final String id;
  final String description;
  bool get enabled => this != bindOperator;

  String get title => switch (this) {
    stop => NetworkStatusOptions.stop.title,
    reopen => NetworkStatusOptions.reopen.title,
    reservePackage => '预约套餐',
    bindOperator => '绑定运营商账号',
  };
}
