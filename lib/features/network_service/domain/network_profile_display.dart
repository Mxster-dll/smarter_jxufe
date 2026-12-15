import 'package:smarter_jxufe/features/network_service/domain/network_account_services.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';

typedef NetworkProfileRow = ({String id, String label, String value});

enum NetworkContactField {
  phone('联系电话'),
  email('电子邮箱'),
  address('账单地址'),
  company('单位 / 院系');

  const NetworkContactField(this.label);
  final String label;
}

/// The account-settings view never includes contact values or credentials.
abstract final class NetworkProfileDisplay {
  static const title = '账号设置';
  static const accountTitle = '账号信息';
  static const idNumberNotice = '证件号码由学校统一维护，App 内不可修改。';
  static const contactTitle = '联系方式';
  static const contactNotice = '用于自助服务系统的资料与通知；留空表示不修改该项。';
  static const contactAction = '保存资料';
  static const passwordTitle = '上网密码';
  static const passwordDescription = '修改上网密码';
  static const passwordNotice = '6–16 位数字或英文，不能包含空格；修改后需重新认证';
  static const passwordAction = '修改';

  static List<NetworkProfileRow> rows(NetworkAccount account) => [
    _row('userName', '上网账号', account.userName),
    _row('realName', '姓名', account.realName),
    _row('idNumber', '证件号码', networkMaskIdNumber(account.idNumber)),
    _row('planName', '当前套餐', account.planName),
    if (account.serviceBillingCycle case final String cycle)
      _row('billingCycle', kNetFeeCycleLabel, cycle),
    _row('onlineDevices', '在线设备', '${account.ipCount} / ${account.ipMaxCount} 台'
      '${account.multiLogin ? '（允许多终端）' : '（单终端）'}'),
  ];

  static NetworkProfileRow _row(String id, String label, String value) =>
      (id: id, label: label, value: value.isEmpty ? '—' : value);
}
