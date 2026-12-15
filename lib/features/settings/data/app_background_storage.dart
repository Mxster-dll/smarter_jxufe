import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';

const appBackgroundPrefsBoxName = 'appBackgroundPrefs';
const backgroundAppImageKey = 'backgroundAppImage';
const backgroundSplashImageKey = 'backgroundSplashImage';
const backgroundOverlayAlphaKey = 'backgroundOverlayAlpha';
const backgroundBlurKey = 'backgroundBlur';

BackgroundPrefs readBackgroundPrefs(String? Function(String key) get) =>
    BackgroundPrefs(
      appImagePath: parseBackgroundImagePath(get(backgroundAppImageKey)),
      splashImagePath: parseBackgroundImagePath(get(backgroundSplashImageKey)),
      overlayAlpha: parseBackgroundOverlayAlpha(get(backgroundOverlayAlphaKey)),
      blur: parseGlassBlur(get(backgroundBlurKey)) ?? kBackgroundBlurDefault,
    );

enum BackgroundImageStatus {
  notSet('not_set'),
  present('present'),
  unavailable('unavailable');

  const BackgroundImageStatus(this.id);

  final String id;
}

/// 存盘引用与当前文件状态分开：文件被移走时保留原路径，不尝试解码。
class BackgroundImageFile {
  const BackgroundImageFile._(this.path, this.status);

  final String? path;
  final BackgroundImageStatus status;

  String displayText({bool fullPath = false}) {
    final value = path;
    if (value == null) return '当前：未设置';
    final label = fullPath ? value : p.basename(value);
    final warning = status == BackgroundImageStatus.unavailable
        ? '  ⚠ 读不到这个文件'
        : '';
    return '当前：$label$warning';
  }
}

BackgroundImageFile inspectBackgroundImageFile(String? path) {
  final value = parseBackgroundImagePath(path);
  if (value == null) {
    return const BackgroundImageFile._(null, BackgroundImageStatus.notSet);
  }
  return BackgroundImageFile._(
    value,
    File(value).existsSync()
        ? BackgroundImageStatus.present
        : BackgroundImageStatus.unavailable,
  );
}
