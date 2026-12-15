/// 系统托盘（Windows）的守卫与行为测试 —— 口径见 `docs/agents/57-系统托盘.md`。
///
/// 覆盖三块：
/// 1. **Dart 桥**（`lib/core/desktop/tray_bridge.dart`）：通道名 / 参数形状 /
///    点气泡的回调派发；
/// 2. **设置项**（`closeToTray`）：默认收进托盘、落盘、缺 key 的口径；
/// 3. **源码守卫**：原生 `tray_icon.cpp` 里那几条「不留神就会被删掉」的东西
///    （`WM_CLOSE` 拦截、菜单三项、点气泡、Explorer 重启后重挂图标）。
///
/// ⚠ 设置卡的 **widget 测试单开一个文件**（`desktop_tray_widget_test.dart`，那边不碰
/// Hive）：本文件带 Hive box，而在 `testWidgets` 的假异步区里发起的那次 `box.put`
/// 永远不会完成 → 收尾的 `Hive.close()` 会挂死（2026-11-07 实测）。
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> trayCalls;

  setUp(() {
    trayCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
          trayCalls.add(call);
          if (call.method == 'setCloseToTray') {
            return (call.arguments as Map)['enabled'];
          }
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, null);
  });

  group('桌面托盘桥', () {
    test('通道名与原生逐字一致（改一边不改另一边 = 静默失效）', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      expect(DesktopTrayBridge.channel.name, 'smarter_jxufe/tray');
      expect(cpp.contains('kChannelName[] = "smarter_jxufe/tray"'), isTrue);
      expect(cpp.contains('"setCloseToTray"'), isTrue);
      expect(cpp.contains('"notify"'), isTrue);
      expect(cpp.contains('"balloonClicked"'), isTrue);
    });

    test('✕ 行为：原生返回生效后的 false 也确认了请求', () async {
      expect(await DesktopTrayBridge.setCloseToTray(enabled: false), isTrue);
      expect(trayCalls.single.method, 'setCloseToTray');
      expect(trayCalls.single.arguments, {'enabled': false});
    });

    test('气泡：带路由时把路由一起送过去，空路由不塞多余字段', () async {
      await DesktopTrayBridge.notify(
        title: '标题',
        body: '正文',
        route: 'chaoxing',
      );
      expect(trayCalls.single.method, 'notify');
      expect(trayCalls.single.arguments, {
        'title': '标题',
        'body': '正文',
        'route': 'chaoxing',
      });

      trayCalls.clear();
      await DesktopTrayBridge.notify(title: '只有标题', body: '只有正文');
      expect((trayCalls.single.arguments as Map).containsKey('route'), isFalse);
    });

    test('点气泡 → 回调拿到路由；空路由 / 别的方法名都不回调', () async {
      final routes = <String>[];
      DesktopTrayBridge.installBalloonClickHandler((route) async {
        routes.add(route);
      });
      addTearDown(() => DesktopTrayBridge.channel.setMethodCallHandler(null));

      Future<void> fakeNativeCall(String method, Object? args) async {
        await TestDefaultBinaryMessengerBinding
            .instance.defaultBinaryMessenger
            .handlePlatformMessage(
              DesktopTrayBridge.channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, args),
              ),
              (_) {},
            );
      }

      await fakeNativeCall('balloonClicked', {'route': 'chaoxing'});
      await fakeNativeCall('balloonClicked', <String, Object?>{});
      await fakeNativeCall('clicked', {'route': 'chaoxing'});
      expect(routes, ['chaoxing']);
    });
  });

  group('「关闭窗口时收进托盘」设置项', () {
    late Directory tempDir;

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('desktop_tray');
      Hive.init(tempDir.path);
      await Hive.openBox<String>(windowBarPrefsBoxName);
    });

    tearDownAll(() async {
      await Hive.close();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    setUp(() async {
      await Hive.box<String>(windowBarPrefsBoxName).clear();
    });

    test('默认 = 收进托盘（用户拍板：默认值取 B）', () async {
      final store = WindowBarPrefsStore();
      await store.ensureLoaded();
      expect(store.closeToTray, isTrue);
    });

    test('只有明确写过 false 才算关（缺 key = 老数据 = 默认收托盘）', () async {
      final box = Hive.box<String>(windowBarPrefsBoxName);
      await box.put('closeToTray', 'false');

      final off = WindowBarPrefsStore();
      await off.ensureLoaded();
      expect(off.closeToTray, isFalse);

      await box.delete('closeToTray');
      final missing = WindowBarPrefsStore();
      await missing.ensureLoaded();
      expect(missing.closeToTray, isTrue);
    });

    test('落盘：拨成 false 之后新实例读到的是 false', () async {
      final first = WindowBarPrefsStore();
      await first.ensureLoaded();
      await first.saveCloseToTray(false);

      final second = WindowBarPrefsStore();
      await second.ensureLoaded();
      expect(second.closeToTray, isFalse);
    });
  });

  group('原生实现守卫', () {
    test('托盘图标常显：构造时就 NIM_ADD，不等任何通知开关', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      expect(cpp.contains('Shell_NotifyIconW(NIM_ADD'), isTrue);
      expect(
        cpp.contains('EnsureIcon();\n}') || cpp.contains('  EnsureIcon();'),
        isTrue,
        reason: '构造函数里就要挂上图标（常显），不要等 Dart 喊一声',
      );
      expect(cpp.contains('NIM_DELETE'), isTrue, reason: '析构要摘图标，别留幽灵');
    });

    test('✕ 收托盘：拦 WM_CLOSE，且「退出」先置 quitting_ 再放行', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      expect(cpp.contains('message == WM_CLOSE'), isTrue);
      expect(cpp.contains('close_to_tray_'), isTrue);
      expect(
        cpp.contains('if (close_to_tray_ && !quitting_)'),
        isTrue,
        reason: '少了 quitting_ 这一半，托盘菜单的「退出」就退不掉（点了没反应）',
      );
      expect(cpp, contains('bool TrayIcon::Quit()'));
      expect(cpp, contains('case static_cast<int>(kMenuQuit):\n      Quit();'));
      expect(cpp, contains('call.method_name() == "quit"\n                            ? Quit()'));
      expect(cpp, contains('PostMessage(top_level_, WM_CLOSE, 0, 0)'));
    });

    test('右键菜单 = 显示主窗口 / 隐藏到托盘 / 退出', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      for (final item in ['显示主窗口', '隐藏到托盘', '退出']) {
        expect(cpp.contains(item), isTrue, reason: item);
      }
      expect(cpp.contains('TrackPopupMenu'), isTrue);
      expect(
        cpp.contains('SetForegroundWindow(top_level_);'),
        isTrue,
        reason: '弹菜单前不抢前台，菜单会一闪就自动关掉',
      );
    });

    test('窗口命令读同一份菜单，显示和隐藏走托盘动作', () {
      final tray = _read('windows/runner/tray_icon.cpp');
      final chrome = _read('windows/runner/window_chrome.cpp');
      final runner = _read('windows/runner/flutter_window.cpp');
      expect('TrayMenuItems(top_level_)'.allMatches(tray), hasLength(2));
      expect(chrome, contains('tray_->MenuState()'));
      expect(chrome, contains('tray_->ShowFromTray()'));
      expect(chrome, contains('tray_->HideToTray()'));
      expect(runner, contains('chrome_->AttachTray(tray_.get())'));
    });

    test('点图标只还原窗口；跳页挂点气泡（NIN_BALLOONUSERCLICK）', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      expect(cpp.contains('NIN_BALLOONUSERCLICK'), isTrue);
      expect(cpp.contains('balloonClicked'), isTrue);
      expect(
        cpp.contains('ShowContextMenu'),
        isTrue,
        reason: '右键 = 菜单，不是「把窗口拉到前台」',
      );
    });

    test('Explorer 重启之后会自动把图标挂回来', () {
      final cpp = _read('windows/runner/tray_icon.cpp');
      expect(cpp.contains('RegisterWindowMessageW(L"TaskbarCreated")'), isTrue);
    });

    test('runner 真的把它接上了（构造 + 消息分发 + 析构）', () {
      final window = _read('windows/runner/flutter_window.cpp');
      expect(window.contains('std::make_unique<TrayIcon>'), isTrue);
      expect(window.contains('tray_->HandleMessage'), isTrue);
      expect(window.contains('tray_ = nullptr'), isTrue);
      expect(
        window.contains('tray_'),
        isTrue,
        reason: '别把托盘又搬回子窗口：回调消息只发到顶层窗口',
      );
    });

    test('启动时把设置项推给原生（否则改了设置也得重启才生效）', () {
      final main = _read('lib/main.dart');
      expect(main.contains('DesktopTrayBridge.setCloseToTray'), isTrue);
      expect(main.contains('DesktopTrayBridge.installBalloonClickHandler'), isTrue);
      // 点气泡要真的跳到学习通页：路由表在 HomeWidgetLauncher 里，main 只接通道。
      final launcher = _read(
        'lib/features/home_widget/presentation/home_widget_launcher.dart',
      );
      expect(launcher.contains("'chaoxing'"), isTrue);
    });

    test('两个通知功能都不再自己增删托盘图标（图标常显的唯一 owner 是原生）', () {
      for (final path in <String>[
        'lib/features/chaoxing/data/chaoxing_notice_push_runtime.dart',
        'lib/features/alerts/data/alerts_runtime.dart',
      ]) {
        final source = _read(path);
        expect(
          source.contains('ChaoxingNoticeToastBridge'),
          isFalse,
          reason: '$path 还在用已删除的旧桥',
        );
        expect(source.contains('acquire('), isFalse, reason: path);
        expect(source.contains('configure(enabled'), isFalse, reason: path);
        expect(source.contains('DesktopTrayBridge.notify'), isTrue, reason: path);
      }
    });

    test('设置卡把关闭行为交给启动时装配的偏好 store', () {
      final card = _read(
        'lib/features/settings/presentation/widgets/settings_cards_window.dart',
      );
      expect(card.contains('store.saveCloseToTray(value)'), isTrue);
      expect(
        card.contains('DesktopTrayBridge.setCloseToTray(enabled: value)'),
        isFalse,
      );
    });
  });
}
