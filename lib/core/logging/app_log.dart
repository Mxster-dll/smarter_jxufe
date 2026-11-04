/// 全应用统一的**日志出口**（纯 Dart，不依赖 Flutter —— CLI 与 GUI 共用）。
///
/// 为什么需要它：数据层（`features/*/data`、`core/storage`）里有大量
/// `debugPrint` 诊断输出。`debugPrint` 来自 `package:flutter/foundation.dart`，
/// 一旦被数据层 import，这些文件就只能跑在 Flutter 里 —— CLI 入口（`bin/sjxufe.dart`）
/// 会因为 `dart:ui` 不可用而编译失败。改用本文件之后：
///
/// - **GUI**：`lib/main.dart` 启动时把 [appLogHandler] 接到 `debugPrint`
///   （行为与改造前逐字一致：同样的输出、同样的节流）；
/// - **CLI / 纯 Dart 测试**：没人接这个位，直接写 `stderr`
///   （stdout 留给 JSON，诊断信息不许污染机器可读输出）。
library;

import 'dart:io';

/// 日志转发位。返回给 [appLog] 用；`null` = 走 stderr 兜底。
typedef AppLogHandler = void Function(String message);

/// 由**组装根**（`lib/main.dart`）注入；CLI 不注入。
AppLogHandler? appLogHandler;

/// 打一条诊断日志。**不是**业务错误通道（业务错误走异常 / `Failure`）。
void appLog(String message) {
  final handler = appLogHandler;
  if (handler != null) {
    handler(message);
    return;
  }
  stderr.writeln(message);
}
