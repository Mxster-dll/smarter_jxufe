/// Shared glass settings; independent of how either frontend renders them.
const double kGlassBlurMax = 30;
const double kGlassBlurStep = 1;

/// 无配置时关闭背景模糊，保留未应用过滤器的呈现。
const double kBackgroundBlurDefault = 0;

/// 卡片毛玻璃的默认强度，两个卡片开关默认都关。
const double kCardGlassBlurDefault = 12;

double clampGlassBlur(double value) {
  if (!value.isFinite) return 0;
  return value.clamp(0, kGlassBlurMax);
}

double snapGlassBlur(double value) => clampGlassBlur(value).roundToDouble();

String formatGlassBlur(double value) => clampGlassBlur(value).round().toString();

double? parseGlassBlur(String? raw) {
  final value = double.tryParse(raw?.trim() ?? '');
  return value == null || !value.isFinite ? null : clampGlassBlur(value);
}
