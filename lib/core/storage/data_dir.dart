/// 本地数据目录（`app_data/`）的解析 —— **纯 Dart**，GUI 与 CLI 共用。
///
/// 原先这段写在 `core/storage/hive_initializer.dart` 里，而那个文件 import 了
/// `hive_flutter`（要 `Hive.initFlutter`），CLI 入口（`bin/sjxufe.dart`）连编译
/// 都过不了。路径解析本身只用 `dart:io`，所以搬到这里，两个入口各自调用。
///
/// 解析顺序 —— **刻意不写死本机绝对路径**（公开仓库不写本机路径，守卫 §34.5 判据③
/// 盯着；要固定到别处用 ① 覆盖）：
///   ① 构建参数 `DATA_DIR`：`--dart-define=DATA_DIR=<绝对路径>`
///      或 `--dart-define-from-file=config.local.json`（该文件已 gitignore）；
///   ② 从**当前工作目录**逐级上溯找带 `pubspec.yaml` 的仓库根 → `<仓库根>/app_data`；
///   ③ 从**可执行文件所在目录**同样上溯（双击 exe 时 cwd 是 exe 目录，靠这条兜住）；
///   ④ 都没有 → 当前工作目录下的 `app_data/`。
///
/// ⚠ 移动端**不要用这个目录**：Android / iOS 的 cwd 是 `/`，上溯找不到 pubspec 就会
/// 落到 `//app_data`（根目录、只读）→ `Hive.initFlutter` 建目录失败。移动端一律
/// 用 `Hive.initFlutter()` 的默认值（见 `hive_initializer.dart`）。
library;

import 'dart:io';

/// 解析本地数据目录（绝对路径）。
String resolveDataDir({List<String?>? startDirs}) {
  const override = String.fromEnvironment('DATA_DIR');
  if (override.trim().isNotEmpty) return override.trim();
  final starts =
      startDirs ??
      <String?>[
        Directory.current.path,
        File(Platform.resolvedExecutable).parent.path,
      ];
  for (final start in starts) {
    final root = _findRepoRoot(start);
    if (root != null) return '$root${Platform.pathSeparator}app_data';
  }
  return '${Directory.current.path}${Platform.pathSeparator}app_data';
}

/// 从 [start] 逐级上溯（最多 6 层）找带 `pubspec.yaml` 的仓库根。
String? _findRepoRoot(String? start) {
  if (start == null || start.isEmpty) return null;
  var dir = Directory(start);
  for (var i = 0; i < 6; i++) {
    if (File('${dir.path}${Platform.pathSeparator}pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}
