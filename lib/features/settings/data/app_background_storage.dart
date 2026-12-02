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
