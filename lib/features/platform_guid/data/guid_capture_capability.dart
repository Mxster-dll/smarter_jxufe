/// 微信一键捕获 GUID 的平台能力判定。
///
/// 当前实现依赖 Windows 的用户证书库（certutil）和 Internet Settings
/// 系统代理。Android / iOS 无法在不 root 的前提下信任本地 CA，不能把
/// 这套能力伪装成“暂时失败”；平台判定收在这里，页面和数据层共用。
bool supportsOneClickGuidCapture(String platformName) =>
    platformName.toLowerCase() == 'windows';

/// 给界面的可执行说明。不要只写“暂不支持”，用户仍需要知道替代路径。
String oneClickGuidCaptureUnavailableText(String platformName) {
  return switch (platformName.toLowerCase()) {
    'android' || 'ios' || 'ohos' =>
      '移动端不支持此功能。请在 Windows 电脑上打开本应用一键获取，'
          '或从电脑取得 GUID 后回到这里从剪贴板 / 手动粘贴保存。',
    _ =>
      '当前系统不支持自动捕获。请在 Windows 电脑上获取 GUID 后，'
          '回到这里从剪贴板 / 手动粘贴保存。',
  };
}
