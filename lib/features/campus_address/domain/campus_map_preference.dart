/// Shared storage identifiers for the campus-map display preference.
///
/// Kept in a pure Dart module so both the Flutter preference store and the
/// application kernel can read and write the same Hive value.
const campusMapPreferencesBoxName = 'campusMapPrefs';
const campusMapStylePreferenceKey = 'style';

const campusMapFollowThemeId = 'follow-theme';
const campusMapFollowThemeLabel = '跟随系统';

/// 校区地图的两种手动风格；未选择时跟随 App 主题。
enum CampusMapStyleKind {
  light('浅色', '日间'),
  dark('深色', '夜间');

  const CampusMapStyleKind(this.label, this.hint);

  final String label;
  final String hint;

  CampusMapStyleKind get other =>
      this == CampusMapStyleKind.light ? CampusMapStyleKind.dark : light;

  /// 未设置或无法识别的存档值一律回落到跟随主题。
  static CampusMapStyleKind? fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// 地图的显示决定。无系统亮度的前端可以保留未知状态。
class CampusMapDisplayStyle {
  const CampusMapDisplayStyle({required this.manual, required this.appTheme});

  final CampusMapStyleKind? manual;
  final CampusMapStyleKind? appTheme;

  bool get followsTheme => manual == null;
  String get preference => manual?.name ?? campusMapFollowThemeId;
  CampusMapStyleKind? get effective => manual ?? appTheme;
  CampusMapStyleKind? get next => effective?.other;

  String? get statusText {
    final style = effective;
    if (style == null) return null;
    final status = followsTheme ? campusMapFollowThemeLabel : '已手动固定';
    return '风格「${style.label}」$status。';
  }

  String? get toggleHint {
    final style = effective;
    if (style == null) return null;
    return followsTheme
        ? '$campusMapFollowThemeLabel「${style.label}」· 点击固定为「${style.other.label}」'
        : '当前固定「${style.label}」· 点击切到「${style.other.label}」';
  }
}
