/// 应用的移动端行为判定，同时兼容上游 Flutter 与 Flutter OH。
///
/// 使用平台名而非 `TargetPlatform.ohos`，让同一份业务代码仍可在上游 SDK
/// 编译；Flutter OH 的 TargetPlatform.name 与 dart:io 都使用 `ohos`。
/// 这里只决定交互和私有目录策略，不表示插件或系统能力已经可用。
bool isMobileAppPlatform(String platformName) =>
    switch (platformName.toLowerCase()) {
      'android' || 'ios' || 'ohos' => true,
      _ => false,
    };
