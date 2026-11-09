import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/platform/app_platform.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_view_mode.dart';

void main() {
  test('Android、iOS、鸿蒙使用移动端交互与私有目录策略', () {
    for (final name in ['android', 'ios', 'ohos', 'OHOS', 'iOS']) {
      expect(isMobileAppPlatform(name), isTrue, reason: name);
    }
    for (final name in ['windows', 'macos', 'linux', 'fuchsia', '', 'unknown']) {
      expect(isMobileAppPlatform(name), isFalse, reason: name);
    }
  });

  test('移动端课表跟随横竖屏，在鸿蒙 SDK 上同时覆盖 ohos 枚举', () {
    for (final platform in TargetPlatform.values) {
      if (!isMobileAppPlatform(platform.name)) continue;
      expect(scheduleAutoViewByOrientation(platform), isTrue);
      expect(
        scheduleViewModeFor(
          platform: platform,
          width: 360,
          height: 800,
          manualHorizontal: true,
        ),
        ScheduleViewMode.grid,
      );
      expect(
        scheduleViewModeFor(
          platform: platform,
          width: 800,
          height: 360,
          manualHorizontal: false,
        ),
        ScheduleViewMode.horizontal,
      );
      expect(scheduleCompactLayout(platform: platform, width: 1400), isTrue);
    }
  });
}
