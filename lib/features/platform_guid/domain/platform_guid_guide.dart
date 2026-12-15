/// Platform identifier guidance shared by the settings wizard and CLI.
const platformGuidGuide = (
  title: '平台标识（GUID）是什么？',
  description: 'GUID 是智慧江财平台在微信授权后下发的「账号级」用户标识。'
      '它随账号而非设备；应用不能代替微信授权或自行申请。',
  privacyNotice: 'GUID 等同账号身份凭证，请勿截图或分享给他人。'
      '更换账号后需重新获取。',
  clearConfirmation: (
    title: '清除平台标识？',
    message: '清除后，依赖平台标识的校园网实时源和请假记录将不可用，'
        '校历回到内置快照。',
    confirmLabel: '清除',
  ),
);

/// Read-only settings card projection; never contains the full identifier.
class PlatformGuidCardDisplay {
  PlatformGuidCardDisplay(String? guid)
    : masked = switch (guid) {
        null || '' => null,
        final value when value.length > 8 => '${value.substring(0, 8)}…',
        _ => '…',
      };

  final String? masked;

  bool get configured => masked != null;
  String get statusLabel => configured ? '已配置' : '未配置';
  String get message => configured
      ? '当前：$masked'
      : '未配置时相关功能自动回退离线 / 门户数据源';
  String get actionLabel => configured ? '查看 / 更新' : '去获取';
}
