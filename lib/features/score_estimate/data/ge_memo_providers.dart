/// 分数估计 · 备忘录图片目录。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import 'ge_memo_store.dart';

/// 备忘录图片根目录（应用私有目录 `ge_memos/`），进程内只解析一次。
///
/// 目录内再按 `<账号>/<课程 id>/` 分档（见 [GeMemoStore]），因此切号不会串图。
final geMemoStoreProvider = FutureProvider<GeMemoStore>(
  (ref) => AppKernel.instance.scoreEstimateMemoImages(),
);
