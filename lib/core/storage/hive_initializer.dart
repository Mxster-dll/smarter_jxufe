import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'package:smarter_jxufe/core/platform/app_platform.dart';
import 'package:smarter_jxufe/core/storage/data_dir.dart';
import 'package:smarter_jxufe/core/storage/hive_adapters.dart';
/// GUI 侧的 Hive 启动器（**只有它需要 `hive_flutter` 的 `initFlutter`**）。
///
/// 2026-11-04 拆分（CLI 入口 `bin/sjxufe.dart` 要复用同一份口径）：
/// - 数据目录解析 → [resolveDataDir]（`core/storage/data_dir.dart`，纯 Dart）；
/// - 适配器注册 → [registerHiveAdapters]（`core/storage/hive_adapters.dart`，纯 Dart，幂等）；
/// - **本文件只剩「Flutter 侧怎么落地目录」这一件事**：桌面传绝对路径、
///   移动端交给 `initFlutter()` 的默认值。
///
/// 内核（`lib/kernel/app_kernel.dart`）走的是另一条路：`Hive.init(<目录>)`
/// + [registerHiveAdapters]，不经过本文件（否则 `dart run` 会因 `dart:ui` 编译失败）。
class HiveInitializer {
  /// 单次初始化（幂等）。
  ///
  /// ⚠ `Hive.registerAdapter` 对同一个 typeId 重复注册会抛「already registered」，
  /// 因此初始化**只能跑一次**：`main()` 为了在首帧前拿到外观偏好会先调一次，
  /// `SplashScreen._checkAuth()` 随后还会再调一次（历史调用点），两次都必须安全。
  static Future<String>? _init;

  /// 幂等初始化：重复调用复用同一次结果。
  static Future<String> init() => _init ??= _run();

  static Future<String> _run() async {
    // ⚠⚠ **移动端不许传自定义目录**（2026-10-12 修 · 真机黑屏的真因）：
    // [resolveDataDir] 那套是**为桌面写的** —— 它从「当前工作目录」逐级上溯找
    // `pubspec.yaml` 来定位仓库根。PC 上 cwd 是仓库内，对；**Android 上 cwd 是 `/`**，
    // 上溯自然找不到 pubspec，于是回落到 `'${Directory.current.path}/app_data'`
    // ⇒ 路径成了 **`//app_data`**（根目录下），`Hive.initFlutter` 去建那个目录时：
    //
    //     FileSystemException: Creation failed, path = '//app_data'
    //     (OS Error: Read-only file system, errno = 30)
    //     #5 ThemeModeStore._load (features/settings/data/theme_prefs.dart:38)
    //     #6 main (main.dart:235)
    //
    // 它发生在 `runApp` **之前** ⇒ **首帧根本没画出来 = 纯黑屏**（真机实测，
    // 只有状态栏）。桌面完全不受影响（那条路径本来就是给桌面用的）。
    //
    // 正解：移动端**不传参数**，让 `Hive.initFlutter()` 用它自己的默认值
    // （`getApplicationDocumentsDirectory()` = 应用私有目录，Android 上可写）。
    final String directory;
    if (isMobileAppPlatform(Platform.operatingSystem)) {
      directory = (await getApplicationDocumentsDirectory()).path;
      await Hive.initFlutter();
    } else {
      // ⚠ 之所以要传**绝对**路径给 `initFlutter`：它内部是
      // `Hive.init(path.join(文档目录, subDir))`，而 `path.join` 遇到绝对子路径会**整体替换**
      // （实测 `join('C:\\…\\文档', 'D:/…/app_data') == 'D:/…/app_data'`）；传相对子路径会落到
      // 「文档」目录里，不是仓库里这份数据。
      directory = Directory(resolveDataDir()).absolute.path;
      await Hive.initFlutter(directory);
    }
    registerHiveAdapters();
    return directory;
  }
}
