import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/features/home/presentation/home_screen.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_scope.dart';

/// 历史开屏背景的兼容绘制入口。应用启动已不使用此背景或开屏插画。
Widget splashBackgroundArea({
  required BackgroundPrefs prefs,
  required Brightness brightness,
  required Widget child,
}) {
  final plan = splashBackgroundPlan(prefs);
  return AppBackgroundArea(
    imagePath: plan.drawsOwnLayer ? plan.imagePath : null,
    overlayAlpha: prefs.overlayAlphaFor(dark: brightness == Brightness.dark),
    child: child,
  );
}

/// 旧入口的兼容别名：即使被历史调用方使用，也直接显示主页。
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) => const HomeStartupScope(child: HomeScreen());
}
