/// Official arrangement source policy shown by the GUI and CLI.
const wxCalendarSourceGuide = (
  title: '校历数据源',
  snapshotMonth: '2026-09',
  description: '官方安排 = 小程序「智慧江财-校历」的学期逐日安排'
      '（放假 / 补课 / 运动会 / 期中 / 军训等）。\n'
      '该校历接口需平台用户标识（GUID，仅微信授权可得），'
      '因此未配置时使用内置快照；填入你自己的 GUID 后每次打开'
      '优先尝试实时拉取；缺少构建密钥或请求失败时仍使用内置快照。',
  privacyNotice: '清除标识会回到内置快照。GUID 等同账号标识，请勿泄露。',
);

/// What actually happened for this arrangement read, not a connectivity check.
enum WxArrangementSourceReason {
  live('已取得实时官方安排。'),
  offline('此次只读取内置快照，未尝试实时请求。'),
  guidMissing('未配置平台 GUID，使用内置快照。'),
  buildKeyMissing('当前构建缺少平台密钥，使用内置快照。'),
  liveEmpty('实时接口未返回可用的学期安排，使用内置快照。'),
  liveFailed('实时请求未成功，使用内置快照。');

  const WxArrangementSourceReason(this.message);

  final String message;

  bool get isLive => this == live;
  String get source => isLive ? 'network' : 'snapshot';
  String get label => isLive ? '实时' : '内置';
  String get description => isLive
      ? '实时（智慧江财）'
      : '内置数据（${wxCalendarSourceGuide.snapshotMonth} 快照）';
}
