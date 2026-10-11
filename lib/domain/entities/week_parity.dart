/// 周次奇偶性 —— 课表与占用槽共用（2026-10-11 从
/// `lib/features/ims/schedule/domain/class_time.dart` 上提到实体层）。
///
/// 上提理由：占用槽（`lib/domain/entities/schedule_slot.dart`）要用它做单双周判定，
/// 而实体层不许 import `features/`。它是一个**纯枚举**，不依赖任何东西。
///
/// ⚠ `class_time.dart` 仍 `export` 本文件 → 既有 `import '.../class_time.dart';`
/// 拿到 `WeekParity` 的代码一处都不用改。
library;

/// 周次奇偶性
enum WeekParity {
  /// 每周
  every,

  /// 单周
  odd,

  /// 双周
  even;

  /// 从中文括号内文字解析："单"→odd、"双"→even、null→every
  static WeekParity fromChinese(String? text) {
    if (text == '单') return WeekParity.odd;
    if (text == '双') return WeekParity.even;
    return WeekParity.every;
  }

  String get displayName {
    switch (this) {
      case WeekParity.odd:
        return '单周';
      case WeekParity.even:
        return '双周';
      case WeekParity.every:
        return '';
    }
  }
}
