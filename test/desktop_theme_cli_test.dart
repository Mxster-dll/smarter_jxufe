import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/core/navigation/route_history.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/navigation/window_navigation.dart';
import 'package:smarter_jxufe/core/web/browser_nav.dart';
import 'package:smarter_jxufe/design/theme_accent.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/alerts/domain/desktop_alert_check_receipt.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/desktop_chaoxing_check_receipt.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_prefs.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs.dart';
import 'package:smarter_jxufe/features/school_calendar/data/calendar_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'CLI settings update the running GUI and require native tray confirmation',
    () async {
      final config = File('.dart_tool/package_config.json').absolute;
      final packages =
          (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
      final flutterTest = packages.cast<Map>().singleWhere(
        (package) => package['name'] == 'flutter_test',
      );
      final flutter = Directory.fromUri(
        config.uri.resolve(flutterTest['rootUri'] as String),
      ).parent.parent.path;
      final dart = p.join(
        flutter,
        'bin',
        'cache',
        'dart-sdk',
        'bin',
        'dart.exe',
      );

      final sandbox = await Directory.systemTemp.createTemp(
        'sjxufe-theme-test-',
      );
      addTearDown(() => sandbox.delete(recursive: true));
      // Use a realistic redirected LocalAppData path that makes the mailbox
      // request and response paths exceed the legacy Windows path limit.
      final localAppData = p.join(
        sandbox.path,
        'redirected-profile'.padRight(
          (130 - sandbox.path.length).clamp(18, 130),
          'x',
        ),
      );
      final cliSnapshot = p.join(sandbox.path, 'sjxufe.dill');
      final build = await Process.run(dart, [
        'compile', 'kernel', '-o', cliSnapshot, 'bin/sjxufe.dart',
      ], stdoutEncoding: utf8, stderrEncoding: utf8);
      expect(build.exitCode, 0, reason: '${build.stdout}\n${build.stderr}');
      final kernel = await AppKernel.open(
        dataDir: p.join(sandbox.path, 'data'),
      );
      addTearDown(kernel.close);
      await kernel.updateAppSetting('theme_mode', 'light');
      final store = ThemeModeStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.mode, ThemeMode.light);
      final bottomNav = BottomNavPrefsStore();
      addTearDown(bottomNav.dispose);
      await bottomNav.ensureLoaded();
      expect(bottomNav.config, BottomNavConfig.defaults);
      final home = HomeLayoutStore();
      addTearDown(home.dispose);
      await home.ensureLoaded();
      final background = AppBackgroundStore();
      addTearDown(background.dispose);
      await background.ensureLoaded();
      final schedule = ScheduleDisplayPrefsStore();
      addTearDown(schedule.dispose);
      await schedule.ensureLoaded();
      final classReminder = ClassReminderPrefsStore(
        openBox: kernel.openSchedulePrefsBox,
      );
      addTearDown(classReminder.dispose);
      await classReminder.ensureLoaded();
      final calendar = CalendarPrefsStore(openBox: kernel.openCalendarPrefsBox);
      addTearDown(calendar.dispose);
      await calendar.ensureLoaded();
      final deadline = HomeworkDeadlinePrefsStore();
      addTearDown(deadline.dispose);
      await deadline.ensureLoaded();
      final campusMap = CampusMapStore();
      addTearDown(campusMap.dispose);
      await campusMap.ensureLoaded();
      expect(campusMap.followsTheme, isTrue);
      final myCampus = MyCampusStore();
      addTearDown(myCampus.dispose);
      await myCampus.ensureLoaded();

      bool? nativeCloseToTray;
      var acknowledgeTray = true;
      var acceptNotification = true;
      Completer<void>? pendingNotificationStarted;
      Completer<bool>? pendingNotificationReceipt;
      final notifications = <Map>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        DesktopTrayBridge.channel,
        (call) async {
          if (call.method == 'notify') {
            notifications.add(call.arguments as Map);
            final pending = pendingNotificationReceipt;
            if (pending != null) {
              pendingNotificationStarted!.complete();
              return pending.future;
            }
            return acceptNotification;
          }
          expect(call.method, 'setCloseToTray');
          if (!acknowledgeTray) return null;
          return nativeCloseToTray = (call.arguments as Map)['enabled'] as bool;
        },
      );
      addTearDown(() =>
          messenger.setMockMethodCallHandler(DesktopTrayBridge.channel, null));
      final window = WindowBarPrefsStore(
        applyCloseToTray: (enabled) =>
            DesktopTrayBridge.setCloseToTray(enabled: enabled),
      );
      addTearDown(window.dispose);
      await window.ensureLoaded();
      expect(await window.syncCloseToTray(window.closeToTray), isTrue);
      expect(nativeCloseToTray, isTrue);

      var checkCalls = 0;
      final checkStarted = Completer<void>();
      final finishCheck = Completer<DesktopAlertCheckReceipt>();
      final finishLateCheck = Completer<DesktopAlertCheckReceipt>();
      var noticeChecks = 0;
      var windowState = <String, Object?>{
        'maximized': false,
        'minimized': false,
        'active': true,
        'visible': true,
      };
      List<Map<String, Object>> trayMenu({required bool visible}) => [
        {'id': 'show', 'label': '显示主窗口', 'enabled': !visible, 'default': true},
        {'id': 'hide', 'label': '隐藏到托盘', 'enabled': visible, 'default': false},
        {'id': 'quit', 'label': '退出', 'enabled': true, 'default': false},
      ];
      final windowActions = <String?>[];
      var deferShow = false;
      final windowCloseActions = <DesktopWindowCloseAction>[];
      bool? nativeCloseQueued = true;
      final routeHistory = RouteHistory();
      addTearDown(routeHistory.dispose);
      addTearDown(clearServiceScreens);
      registerServiceScreen(kServiceMaterials, () => const SizedBox.shrink(),
          label: '材料库', allowDesktopOpen: true);
      registerServiceScreen(kServiceOverview, () => const SizedBox.shrink(),
          label: '数据一览');
      final windowNavigation = WindowNavigation(routeHistory);
      final openRequests = <String?>[];
      final finishNoticeCheck = Completer<DesktopChaoxingCheckReceipt>();
      final host = await DesktopThemeHost.start(
        kernel,
        localAppData: localAppData,
        applyCloseToTray: window.syncCloseToTray,
        requestWindowClose: (action, response) async {
          final staged = File('$response.tmp');
          expect(await File(response).exists(), isFalse);
          expect(jsonDecode(await staged.readAsString()), {'accepted': true});
          windowCloseActions.add(action);
          if (nativeCloseQueued == true && action == DesktopWindowCloseAction.quit) {
            // Simulate a native publish followed by loss of the Dart reply.
            await staged.rename(response);
            return null;
          }
          return nativeCloseQueued;
        },
        windowHistory: (action, id) {
          if (action?.name == 'open') {
            openRequests.add(id);
            if (id == kServiceGrades) return {'source': 'app'};
          }
          return windowNavigation.dispatch(action, id);
        },
        controlWindow: (action) async {
          windowActions.add(action);
          if (action == 'minimize') {
            windowState = {...windowState, 'minimized': true, 'active': false};
          } else if (action == 'maximize') {
            windowState = {...windowState, 'maximized': true, 'minimized': false};
          } else if (action == 'restore') {
            windowState = {...windowState, 'maximized': false, 'minimized': false};
          } else if (action == 'show' && !deferShow) {
            windowState = {...windowState, 'visible': true, 'minimized': false};
          } else if (action == 'hide') {
            windowState = {...windowState, 'visible': false, 'active': false};
          }
          return {
            ...windowState,
            'trayMenu': trayMenu(visible: windowState['visible'] == true),
          };
        },
        checkNoticePush: () async {
          switch (++noticeChecks) {
            case 1:
              return const DesktopChaoxingCheckReceipt(
                status: DesktopChaoxingCheckStatus.seeded,
                ledgerRecorded: true,
              );
            case 2:
              return finishNoticeCheck.future;
            default:
              return const DesktopChaoxingCheckReceipt(
                status: DesktopChaoxingCheckStatus.disabled,
              );
          }
        },
        checkAlerts: () async {
          checkCalls++;
          if (checkCalls == 1) {
            checkStarted.complete();
            return finishCheck.future;
          }
          if (checkCalls == 3) return null; // No GUI provider scope yet.
          if (checkCalls == 4) return finishLateCheck.future;
          return DesktopAlertCheckReceipt(status: switch (checkCalls) {
            2 => DesktopAlertCheckStatus.busy,
            5 => DesktopAlertCheckStatus.noAccount,
            _ => DesktopAlertCheckStatus.disabled,
          });
        },
        testPresenters: {
          DesktopTestNotification.alerts: AlertsDesktopRuntime.presentTestOnWindows,
          DesktopTestNotification.noticePush:
              ChaoxingNoticePushDesktopRuntime.presentTestOnWindows,
        },
      );
      expect(host, isNotNull);
      addTearDown(host!.close);

      final sawDark = Completer<void>();
      store.addListener(() {
        if (store.mode == ThemeMode.dark && !sawDark.isCompleted) {
          sawDark.complete();
        }
      });
      Future<Map> cli(
        List<String> args, {
        int code = 0,
        String? dataDir,
      }) async {
        final result = await Process.run(
          dart,
          [
            cliSnapshot,
            'settings',
            ...args,
            '--data-dir',
            dataDir ?? kernel.dataDir,
            '--json',
          ],
          environment: {'LOCALAPPDATA': localAppData},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(
          result.exitCode,
          code,
          reason: [args.join(' '), result.stdout, result.stderr].join('\n'),
        );
        expect(result.stderr, isEmpty);
        return jsonDecode(result.stdout as String) as Map;
      }

      final windowStatus = await cli(['window', 'status']);
      expect((windowStatus['data'] as Map)['active'], isTrue);
      expect(windowStatus['data'], containsPair('trayMenu', trayMenu(visible: true)));
      expect(windowActions, [null]);
      final windowHistory = await cli(['window', 'history']);
      expect(windowHistory['data'], containsPair('currentId', isNull));
      expect(windowHistory['data'], containsPair('entries', isEmpty));
      expect(windowHistory['data'], containsPair('backTarget', isNull));
      expect(windowHistory['data'], containsPair('forwardTarget', isNull));
      expect(windowHistory['data'], containsPair('pages', [
        {'id': kServiceMaterials, 'label': '材料库'},
      ]));
      expect(windowHistory['data']['navigationArgv'], [
        ['settings', 'window', 'history', 'open', kServiceMaterials],
      ]);
      final unavailablePage = await cli(
        ['window', 'history', 'open', kServiceOverview], code: 6,
      );
      expect((unavailablePage['error'] as Map)['details'],
          {'reason': 'navigation_unavailable'});
      await cli(['window', 'history', 'open', 'https://example.test'], code: 2);
      final opened = await cli(['window', 'history', 'open-service', 'grade']);
      expect(opened['data'], {
        'action': 'open', 'source': 'app', 'pageId': kServiceGrades,
        'serviceId': 'grade', 'accepted': true, 'executionConfirmed': false,
      });
      await cli(['window', 'history', 'open-service', 'ehall'], code: 6);
      for (final invalid in ['grades', '成绩', 'https://example.test']) {
        await cli(['window', 'history', 'open-service', invalid], code: 2);
      }
      final rejectedService = await cli(
        ['window', 'history', 'open-service', 'schedule'], code: 6,
      );
      expect(rejectedService['error']['details'], {'reason': 'navigation_unavailable'});
      expect(openRequests, [kServiceOverview, kServiceGrades, 'schedule']);
      final visits = <String>[];
      routeHistory.record(const RouteHistoryEntry(label: '临时页面'));
      for (final label in ['概览', '课表']) {
        routeHistory.record(RouteHistoryEntry(
          label: label,
          restore: () => visits.add(label),
        ));
      }
      addTearDown(browserNavService.detach);
      browserNavService.attach(
        onBack: () => visits.add('webview'),
        state: const BrowserNavState(canGoBack: true, canGoForward: false),
      );
      final pageHistory = (await cli(['window', 'history']))['data'] as Map;
      final entries = (pageHistory['entries'] as List).cast<Map>();
      expect(pageHistory['backTarget'], 'webview');
      expect(pageHistory['currentId'], entries.last['id']);
      expect(entries.last['parentId'], entries[1]['id']);
      Future<String> readHistoryText() async {
        final result = await Process.run(dart, [
          cliSnapshot, 'settings', 'window', 'history',
          '--data-dir', kernel.dataDir, '--human',
        ], environment: {'LOCALAPPDATA': localAppData},
          stdoutEncoding: utf8, stderrEncoding: utf8,
        );
        expect(result.exitCode, 0, reason: result.stderr as String);
        return result.stdout as String;
      }
      final humanHistory = await readHistoryText();
      expect(humanHistory, contains('后退：内嵌网页'));
      expect(humanHistory, contains('前进：不可用'));
      expect(humanHistory, contains('* 课表 [${entries.last['id']}] ← #2'));
      expect(humanHistory, contains('临时页面 [${entries.first['id']}]（不可恢复）'));
      expect(humanHistory, contains('概览 [${entries[1]['id']}]（当前路径） ← #1'));
      final webBack = (await cli(['window', 'history', 'back']))['data'];
      expect(webBack, containsPair('source', 'webview'));
      expect(webBack, containsPair('executionConfirmed', false));
      expect(visits, ['webview']);
      expect(routeHistory.current?.label, '课表');
      browserNavService.detach();
      final appBack = (await cli(['window', 'history', 'back']))['data'];
      expect(appBack, containsPair('source', 'app'));
      expect(visits, ['webview', '概览']);
      routeHistory.record(RouteHistoryEntry(
        label: '设置', restore: () => visits.add('设置'),
      ));
      await cli(['window', 'history', 'back']);
      final fork = (await cli(['window', 'history']))['data'] as Map;
      final branches = (fork['entries'] as List).cast<Map>();
      expect(branches.map((entry) => entry['label']), ['临时页面', '概览', '课表', '设置']);
      expect(branches.last['parentId'], entries[1]['id']);
      expect(fork['appForwardId'], branches.last['id']);
      expect(fork['forwardTarget'], 'app');
      final navigation = (fork['navigationArgv'] as List).cast<List>();
      expect(navigation, [
        ['settings', 'window', 'history', 'forward'],
        ['settings', 'window', 'history', 'go', branches[2]['id']],
        ['settings', 'window', 'history', 'go', branches[3]['id']],
        ['settings', 'window', 'history', 'open', kServiceMaterials],
      ]);
      expect(branches.map((entry) => entry['activePath']), [true, true, false, false]);
      final forkText = await readHistoryText();
      expect(forkText, contains('课表 [${entries.last['id']}] ← #2'));
      expect(forkText, contains('设置 [${branches.last['id']}]（前进目标） ← #2'));
      browserNavService.attach(
        onForward: () => visits.add('webview'),
        state: const BrowserNavState(canGoBack: false, canGoForward: true),
      );
      final webText = await readHistoryText();
      expect(webText, contains('前进：内嵌网页'));
      expect(webText, isNot(contains('（前进目标）')));
      browserNavService.detach();
      final appForward = (await cli(['window', 'history', 'forward']))['data'];
      expect(appForward, containsPair('source', 'app'));
      expect(routeHistory.current?.label, '设置');
      final previousBranch = entries.last['id'] as String;
      final jumped = (await cli(navigation[1].skip(1).cast<String>().toList()))['data'];
      expect(jumped, containsPair('source', 'app'));
      expect(visits, ['webview', '概览', '概览', '设置', '课表']);
      routeHistory.clear();
      final stale = await cli(['window', 'history', 'go', previousBranch], code: 6);
      expect((stale['error'] as Map)['details'], {'reason': 'navigation_unavailable'});
      await cli(['window', 'history', 'go', 'unknown'], code: 2);
      final minimized = await cli(['window', 'minimize']);
      expect((minimized['data'] as Map)['minimized'], isTrue);
      expect((minimized['data'] as Map)['executionConfirmed'], isTrue);
      expect(minimized['data'], containsPair('trayMenu', trayMenu(visible: true)));
      expect(windowActions.last, 'minimize');
      final maximized = await cli(['window', 'maximize']);
      expect((maximized['data'] as Map)['maximized'], isTrue);
      expect((maximized['data'] as Map)['executionConfirmed'], isTrue);
      expect(windowActions.last, 'maximize');
      final restored = await cli(['window', 'restore']);
      expect((restored['data'] as Map)['maximized'], isFalse);
      expect((restored['data'] as Map)['minimized'], isFalse);
      expect((restored['data'] as Map)['executionConfirmed'], isTrue);
      expect(windowActions.last, 'restore');
      await cli(['window', 'maximize']);
      final hidden = await cli(['window', 'hide']);
      expect(hidden['data'], containsPair('action', 'hide'));
      expect(hidden['data'], containsPair('accepted', true));
      expect(hidden['data'], containsPair('executionConfirmed', true));
      expect(hidden['data'], containsPair('visible', false));
      expect(hidden['data'], containsPair('maximized', true));
      final hiddenStatus = await cli(['window', 'status']);
      expect(hiddenStatus['data'], containsPair('visible', false));
      expect(hiddenStatus['data'], containsPair('trayMenu', trayMenu(visible: false)));
      final shown = await cli(['window', 'show']);
      expect(shown['data'], containsPair('action', 'show'));
      expect(shown['data'], containsPair('accepted', true));
      expect(shown['data'], containsPair('executionConfirmed', true));
      expect(shown['data'], containsPair('visible', true));
      expect(shown['data'], containsPair('maximized', true));
      expect(shown['data'], containsPair('active', false));
      expect(shown['data'], containsPair('trayMenu', trayMenu(visible: true)));
      for (final args in [
        ['window', 'quit'],
        ['window', 'quit', '--force=false'],
        ['window', 'close', '--force'],
      ]) {
        final invalid = await cli(args, code: 2);
        expect((invalid['error'] as Map)['code'], 'usage');
      }
      expect(windowCloseActions, isEmpty);
      for (final args in [['close'], ['quit', '--force']]) {
        final receipt = await cli(['window', ...args]);
        expect(receipt['data'], {
          'action': args.first,
          'accepted': true,
          'executionConfirmed': false,
        });
      }
      expect(windowCloseActions, [
        DesktopWindowCloseAction.close,
        DesktopWindowCloseAction.quit,
      ]);
      nativeCloseQueued = false;
      final rejectedClose = await cli(['window', 'close'], code: 6);
      expect(rejectedClose['error'], containsPair('code', 'unavailable'));
      expect(rejectedClose['error']['details'], {'reason': 'host_rejected'});
      nativeCloseQueued = null;
      final unknownQuit = await cli(['window', 'quit', '--force'], code: 7);
      expect(unknownQuit['error'], containsPair('code', 'outcome_unknown'));
      expect(windowCloseActions, [
        DesktopWindowCloseAction.close,
        DesktopWindowCloseAction.quit,
        DesktopWindowCloseAction.close,
        DesktopWindowCloseAction.quit,
      ]);
      expect(windowActions, [
        null, 'minimize', 'maximize', 'restore', 'maximize', 'hide', null, 'show',
      ]);
      await cli(['window', 'minimize']);
      deferShow = true;
      final deferred = await cli(['window', 'show']);
      expect(deferred['data'], containsPair('accepted', true));
      expect(deferred['data'], containsPair('visible', true));
      expect(deferred['data'], containsPair('minimized', true));
      expect(deferred['data'], containsPair('executionConfirmed', false));
      final readOnly = await cli(['window', 'status']);
      expect((readOnly['data'] as Map).containsKey('executionConfirmed'), isFalse);

      final envelope = await cli(['set', 'theme_mode', 'dark']);
      expect(envelope['ok'], isTrue);
      expect((envelope['data'] as Map)['themeMode'], 'dark');
      expect((envelope['meta'] as Map)['desktopHost'], isTrue);
      await sawDark.future.timeout(const Duration(seconds: 2));

      final accent = await cli(['set', 'theme_accent', 'purple']);
      expect((accent['data'] as Map)['themeAccent'], 'purple');
      expect(store.accent, ThemeAccent.purple);

      final style = await cli(['set', 'window_buttons_style', 'mac']);
      expect((style['meta'] as Map)['desktopHost'], isTrue);
      expect(window.style, WindowButtonsStyle.mac);
      expect(window.buttonsOnLeft, isTrue);
      await cli(['set', 'window_swap_sides', 'true']);
      expect(window.buttonsOnLeft, isFalse);

      final tray = await cli(['set', 'window_close_to_tray', 'false']);
      expect((tray['meta'] as Map)['desktopHost'], isTrue);
      expect(((tray['data'] as Map)['windowBar'] as Map)['closeToTray'], isFalse);
      expect(window.closeToTray, isFalse);
      expect(nativeCloseToTray, isFalse);

      acknowledgeTray = false;
      final failedTray = await cli(
        ['set', 'window_close_to_tray', 'true'], code: 6,
      );
      expect((failedTray['error'] as Map)['code'], 'unavailable');
      expect(nativeCloseToTray, isFalse);
      acknowledgeTray = true;
      await cli(['set', 'window_close_to_tray', 'true']);
      expect(nativeCloseToTray, isTrue);

      // The switch in the GUI uses the same live native synchronization.
      await window.saveCloseToTray(false);
      expect(nativeCloseToTray, isFalse);

      const navItems = ['studentInfo', 'materials', 'schedule', 'ehall', 'grades'];
      expect(navItems.join(',').length, greaterThan(32));
      final nav = await cli(['set', 'bottom_nav_items', navItems.join(',')]);
      expect((nav['meta'] as Map)['desktopHost'], isTrue);
      expect(bottomNav.config.items, navItems);
      await cli(['set', 'bottom_nav_left', 'none']);
      await cli(['set', 'bottom_nav_right', 'grades']);
      expect(bottomNav.config.left, isNull);
      expect(bottomNav.config.right, 'grades');
      final invalidNav = await cli(
        ['set', 'bottom_nav_items', 'schedule,schedule'], code: 2,
      );
      expect((invalidNav['error'] as Map)['code'], 'usage');
      expect(bottomNav.config.items, navItems);

      const homeSettings = {
        'home_layout': 'sidebar',
        'home_sidebar_side': 'right',
        'home_auto_collapse_sidebar': 'false',
        'home_card_style': 'both',
        'home_card_gap': '12',
        'home_card_radius': '10',
        'home_sidebar_card_shadow': 'true',
        'home_content_card_shadow': 'true',
        'home_sidebar_card_glass': 'true',
        'home_content_card_glass': 'true',
        'home_card_glass_blur': '20',
      };
      for (final entry in homeSettings.entries) {
        final reply = await cli(['set', entry.key, entry.value]);
        expect((reply['meta'] as Map)['desktopHost'], isTrue, reason: entry.key);
      }
      final invalidHome = await cli(['set', 'home_card_gap', 'NaN'], code: 2);
      expect((invalidHome['error'] as Map)['code'], 'usage');
      expect(home.layout.name, 'sidebar');
      expect(home.sidebarSide.name, 'right');
      expect(home.autoCollapseSidebar, isFalse);
      expect(home.cardStyle.name, 'both');
      expect(home.cardGap, 12);
      expect(home.cardRadius, 10);
      expect(home.sidebarCardShadow, isTrue);
      expect(home.contentCardShadow, isTrue);
      expect(home.sidebarCardGlass, isTrue);
      expect(home.contentCardGlass, isTrue);
      expect(home.cardGlassBlur, 20);

      final overlay = await cli(['set', 'background_overlay_alpha', '0.7']);
      expect((overlay['meta'] as Map)['desktopHost'], isTrue);
      expect(background.overlayAlpha, 0.7);
      final badOverlay = await cli(
        ['set', 'background_overlay_alpha', 'Infinity'], code: 2,
      );
      expect((badOverlay['error'] as Map)['code'], 'usage');
      expect(background.overlayAlpha, 0.7);
      await cli(['set', 'background_overlay_alpha', 'default']);
      expect(background.overlayAlpha, isNull);
      final blur = await cli(['set', 'background_blur', '15']);
      expect((blur['meta'] as Map)['desktopHost'], isTrue);
      expect(background.blur, 15);
      expect(background.hasAnyImage, isFalse);

      final backgroundImage = File(p.join(sandbox.path, 'cli-background.png'));
      await backgroundImage.writeAsBytes([0x89, 0x50, 0x4e, 0x47]);
      final setBackground = await cli([
        'set', 'background_app_image', backgroundImage.path,
      ]);
      expect((setBackground['meta'] as Map)['desktopHost'], isTrue);
      expect(background.appImagePath, backgroundImage.path);
      expect(background.hasAnyImage, isTrue);
      final clearBackground = await cli([
        'set', 'background_app_image', 'none',
      ]);
      expect((clearBackground['meta'] as Map)['desktopHost'], isTrue);
      expect(background.appImagePath, isNull);
      expect(background.hasAnyImage, isFalse);

      await cli(['set', 'background_overlay_alpha', '0.7']);
      final unsupportedReset = await cli(['reset', 'theme_mode'], code: 2);
      expect((unsupportedReset['error'] as Map)['code'], 'usage');
      final cachedReset = await cli(['reset', 'background_blur', '--cached'], code: 2);
      expect((cachedReset['error'] as Map)['code'], 'usage');
      expect(background.blur, 15);
      for (final key in [
        'background_overlay_alpha', 'background_blur', 'home_card_gap',
        'home_card_radius', 'home_card_glass_blur',
      ]) {
        final reply = await cli(['reset', key]);
        expect((reply['meta'] as Map)['desktopHost'], isTrue, reason: key);
        expect(reply['data'], await kernel.appSettingsSnapshot(), reason: key);
      }
      expect(background.overlayAlpha, isNull);
      expect(background.blur, 0);
      expect(home.cardGap, 8);
      expect(home.cardRadius, 8);
      expect(home.cardGlassBlur, 12);
      expect(home.sidebarCardGlass, isTrue);
      expect(store.mode, ThemeMode.dark);

      const displaySettings = {
        'schedule_show_saturday': 'false',
        'schedule_show_sunday': 'false',
        'schedule_show_grid_lines': 'false',
        'calendar_badge_style': 'cornerTag',
        'calendar_always_show_military': 'true',
        'calendar_filter_by_category': 'false',
      };
      for (final entry in displaySettings.entries) {
        final reply = await cli(['set', entry.key, entry.value]);
        expect((reply['meta'] as Map)['desktopHost'], isTrue, reason: entry.key);
      }
      final invalidBadge = await cli(['set', 'calendar_badge_style', 'unknown'], code: 2);
      expect((invalidBadge['error'] as Map)['code'], 'usage');
      expect(schedule.prefs.toJson(), {
        'showSaturday': false, 'showSunday': false, 'showGridLines': false,
      });
      expect(calendar.prefs.toJson(), {
        'badgeStyle': 'cornerTag', 'alwaysShowMilitary': true, 'filterByCategory': false,
      });

      const deadlineSettings = {
        'homework_deadline_threshold_days': '7',
        'homework_deadline_before_threshold': 'hours',
        'homework_deadline_after_threshold': 'daysAndHours',
      };
      for (final entry in deadlineSettings.entries) {
        final reply = await cli(['set', entry.key, entry.value]);
        expect((reply['meta'] as Map)['desktopHost'], isTrue, reason: entry.key);
      }
      final invalidDays = await cli(
        ['set', 'homework_deadline_threshold_days', '31'], code: 2,
      );
      expect((invalidDays['error'] as Map)['code'], 'usage');
      expect(deadline.value.toJson(), {
        'thresholdDays': 7,
        'beforeThreshold': 'hours',
        'afterThreshold': 'daysAndHours',
      });

      for (final style in ['dark', 'light']) {
        final reply = await cli(['set', 'campus_map_style', style]);
        expect((reply['meta'] as Map)['desktopHost'], isTrue);
        expect((reply['data'] as Map)['campusMapStyle'], style);
        expect(campusMap.style?.name, style);
      }
      final invalidMapStyle = await cli(
        ['set', 'campus_map_style', 'unknown'], code: 2,
      );
      expect((invalidMapStyle['error'] as Map)['code'], 'usage');
      expect(campusMap.style?.name, 'light');
      final followTheme = await cli(['set', 'campus_map_style', 'follow-theme']);
      expect((followTheme['meta'] as Map)['desktopHost'], isTrue);
      expect((followTheme['data'] as Map)['campusMapStyle'], isNull);
      expect(campusMap.followsTheme, isTrue);

      final setCampus = await cli(['set', 'my_campus', 'mailu']);
      expect((setCampus['meta'] as Map)['desktopHost'], isTrue);
      expect((setCampus['data'] as Map)['myCampus'], 'mailu');
      expect((setCampus['data'] as Map)['myCampusSource'], 'manual');
      expect(myCampus.campus?.name, 'mailu');
      expect(myCampus.source?.name, 'manual');
      final clearCampus = await cli(['set', 'my_campus', 'none']);
      expect((clearCampus['meta'] as Map)['desktopHost'], isTrue);
      expect((clearCampus['data'] as Map)['myCampus'], isNull);
      expect((clearCampus['data'] as Map)['myCampusSource'], isNull);
      expect(myCampus.campus, isNull);
      expect(myCampus.source, isNull);

      final reminderEnabled = await cli([
        'set', 'class_reminder_enabled', 'false',
      ]);
      expect((reminderEnabled['meta'] as Map)['desktopHost'], isTrue);
      expect(classReminder.prefs.enabled, isFalse);
      final reminderLead = await cli([
        'set', 'class_reminder_lead_minutes', '45',
      ]);
      expect((reminderLead['meta'] as Map)['desktopHost'], isTrue);
      expect(classReminder.prefs.leadMinutes, 45);

      final live = await cli(['show', '--cached']);
      expect((live['meta'] as Map)['desktopHost'], isTrue);
      expect(live['data'], await kernel.appSettingsSnapshot());
      expect((live['data'] as Map)['bottomNav'], bottomNav.config.toJson());
      expect((live['data'] as Map)['scheduleDisplay'], schedule.prefs.toJson());
      expect((live['data'] as Map)['calendarDisplay'], calendar.prefs.toJson());
      expect((live['data'] as Map)['homeworkDeadline'], deadline.value.toJson());

      final preview = await cli(['alerts-test-preview']);
      expect(notifications, isEmpty);
      final cachedSend = await cli(['alerts-test-send', '--cached'], code: 2);
      expect((cachedSend['error'] as Map)['code'], 'usage');
      expect(notifications, isEmpty);
      final sent = await cli(['alerts-test-send']);
      expect(sent['data'], {'accepted': true, 'deliveryConfirmed': false});
      expect(notifications.single, {
        'title': (preview['data'] as Map)['title'],
        'body': (preview['data'] as Map)['body'],
      });
      acceptNotification = false;
      final rejected = await cli(['alerts-test-send'], code: 6);
      expect((rejected['error'] as Map)['code'], 'unavailable');
      expect((rejected['error'] as Map)['details'], {'reason': 'host_rejected'});
      expect(notifications, hasLength(2));
      expect(await kernel.appSettingsSnapshot(), live['data']);

      Future<void> verifyMissingTestReceipt(String command) async {
        final started = Completer<void>();
        final receipt = Completer<bool>();
        pendingNotificationStarted = started;
        pendingNotificationReceipt = receipt;
        final result = cli([command, '--timeout', '2'], code: 7);
        try {
          await Future.wait<void>([
            started.future.timeout(const Duration(seconds: 5)),
            result.then((reply) {
              expect(reply['error'], containsPair('code', 'outcome_unknown'));
              expect((reply['error'] as Map)['details'],
                  {'reason': 'receipt_unconfirmed'});
            }),
          ]);
        } finally {
          pendingNotificationStarted = null;
          pendingNotificationReceipt = null;
          receipt.complete(true);
        }
      }

      await verifyMissingTestReceipt('alerts-test-send');
      expect(notifications, hasLength(3));

      final noticePreview = await cli(['notice-push-test-preview', '--cached']);
      final cachedNotice = await cli(
        ['notice-push-test-send', '--cached'], code: 2,
      );
      expect((cachedNotice['error'] as Map)['code'], 'usage');
      expect(notifications, hasLength(3));
      acceptNotification = true;
      final notice = await cli(['notice-push-test-send']);
      expect(notice['data'], {'accepted': true, 'deliveryConfirmed': false});
      expect(notifications, hasLength(4));
      final previews = (noticePreview['data'] as Map)['notifications'] as Map;
      expect(notifications.last, previews['windows']);
      expect(await kernel.appSettingsSnapshot(), live['data']);
      await verifyMissingTestReceipt('notice-push-test-send');
      expect(notifications, hasLength(5));

      for (final flag in ['--cached', '--record', '--no-refresh', '--force']) {
        final invalidCheck = await cli(['alerts-check-send', flag], code: 2);
        expect((invalidCheck['error'] as Map)['code'], 'usage');
      }
      final wrongAccount = await cli(
        ['alerts-check-send', '--account', '2202500001'], code: 2,
      );
      expect((wrongAccount['error'] as Map)['code'], 'usage');
      expect(checkCalls, 0);

      final checking = cli(['alerts-check-send']);
      await checkStarted.future.timeout(const Duration(seconds: 20));
      final busy = await cli(['alerts-check-send']);
      expect((busy['data'] as Map)['checkStatus'], 'busy');
      final duringCheck = await cli(['show', '--cached']);
      expect(duringCheck['data'], live['data']);
      finishCheck.complete(const DesktopAlertCheckReceipt(
        status: DesktopAlertCheckStatus.checked,
        candidateCount: 2,
        attemptedCount: 2,
        acceptedCount: 1,
        ledgerRecorded: true,
      ));
      expect((await checking)['data'], {
        'checkStatus': 'checked',
        'candidateCount': 2,
        'attemptedCount': 2,
        'acceptedCount': 1,
        'ledgerRecorded': true,
        'deliveryConfirmed': false,
      });
      expect(checkCalls, 2);

      final rejectedCheck = await cli(['alerts-check-send'], code: 6);
      expect((rejectedCheck['error'] as Map)['code'], 'unavailable');
      final noReceipt = await cli(['alerts-check-send', '--timeout', '2'], code: 7);
      expect((noReceipt['error'] as Map)['code'], 'outcome_unknown');
      expect(checkCalls, 4);
      finishLateCheck.complete(const DesktopAlertCheckReceipt(
        status: DesktopAlertCheckStatus.accountChanged,
      ));
      expect(((await cli(['alerts-check-send']))['data'] as Map)['checkStatus'],
          'noAccount');
      expect(((await cli(['alerts-check-send']))['data'] as Map)['checkStatus'],
          'disabled');
      expect(checkCalls, 6); // The expired client never replayed its action.

      const checkNotice = 'notice-push-check-send';
      for (final flag in ['--cached', '--record', '--no-refresh', '--force']) {
        final invalid = await cli([checkNotice, flag], code: 2);
        expect((invalid['error'] as Map)['code'], 'usage');
      }
      final invalidNotice = await cli([checkNotice, '--account', '2202500001'], code: 2);
      expect((invalidNotice['error'] as Map)['code'], 'usage');
      expect(noticeChecks, 0);
      expect((await cli([checkNotice]))['data'], {
        'checkStatus': 'seeded', 'candidateCount': 0, 'attemptedCount': 0,
        'acceptedCount': 0, 'ledgerRecorded': true, 'deliveryConfirmed': false,
      });
      final unknown = await cli([checkNotice, '--timeout', '2'], code: 7);
      expect((unknown['error'] as Map)['code'], 'outcome_unknown');
      expect(noticeChecks, 2);
      finishNoticeCheck.complete(const DesktopChaoxingCheckReceipt(
        status: DesktopChaoxingCheckStatus.accountChanged,
      ));
      expect(((await cli([checkNotice]))['data'] as Map)['checkStatus'], 'disabled');
      expect(noticeChecks, 3);

      final invalid = await cli(['set', 'theme_mode', 'unknown'], code: 2);
      expect((invalid['error'] as Map)['code'], 'usage');
      expect(store.mode, ThemeMode.dark);

      final isolated = await cli([
        'set',
        'theme_mode',
        'light',
      ], dataDir: p.join(sandbox.path, 'isolated'));
      expect((isolated['data'] as Map)['themeMode'], 'light');
      expect((isolated['meta'] as Map)['desktopHost'], isNull);
      expect(store.mode, ThemeMode.dark);

      await host.close();
      final hostWithoutWindow = await DesktopThemeHost.start(
        kernel,
        localAppData: localAppData,
      );
      expect(hostWithoutWindow, isNotNull);
      try {
        for (final action in ['status', 'minimize']) {
          final unavailable = await cli(['window', action], code: 6);
          expect((unavailable['error'] as Map)['code'], 'unavailable');
        }
        final rejected = await cli(['window', 'close'], code: 6);
        expect(rejected['error'], containsPair('code', 'unavailable'));
        expect((rejected['error'] as Map)['details'],
            containsPair('reason', 'host_rejected'));
      } finally {
        await hostWithoutWindow?.close();
      }
      await kernel.close();
      final noWindowHost = await cli(['window', 'status'], code: 6);
      expect((noWindowHost['error'] as Map)['code'], 'unavailable');
      final noHistoryHost = await cli(['window', 'history'], code: 6);
      expect((noHistoryHost['error'] as Map)['details'], {'reason': 'no_desktop_host'});
      final noCloseHost = await cli(['window', 'quit', '--force'], code: 6);
      expect((noCloseHost['error'] as Map)['details'],
          containsPair('reason', 'no_desktop_host'));
      final persisted = await cli(['show', '--cached']);
      expect((persisted['meta'] as Map)['desktopHost'], isNull);
      expect((persisted['data'] as Map)['themeMode'], 'dark');
      expect((persisted['data'] as Map)['themeAccent'], 'purple');
      expect(((persisted['data'] as Map)['windowBar'] as Map)['closeToTray'], isFalse);
      expect((persisted['data'] as Map)['bottomNav'], bottomNav.config.toJson());
      expect((persisted['data'] as Map)['homeLayout'], home.layout.name);
      expect((persisted['data'] as Map)['homeAppearance'],
          (live['data'] as Map)['homeAppearance']);
      expect((persisted['data'] as Map)['background'],
          (live['data'] as Map)['background']);
      expect((persisted['data'] as Map)['scheduleDisplay'], schedule.prefs.toJson());
      expect((persisted['data'] as Map)['calendarDisplay'], calendar.prefs.toJson());
      expect((persisted['data'] as Map)['homeworkDeadline'], deadline.value.toJson());
      expect((persisted['data'] as Map)['campusMapStyle'], isNull);
      expect((persisted['data'] as Map)['myCampus'], isNull);
      expect((persisted['data'] as Map)['myCampusSource'], isNull);
      expect((persisted['data'] as Map)['classReminder'], {
        'enabled': false,
        'leadMinutes': 45,
      });

      await cli(['set', 'background_blur', '15']);
      final directReset = await cli(['reset', 'background_blur']);
      expect((directReset['meta'] as Map)['desktopHost'], isNull);
      expect((directReset['data'] as Map)['background'],
          (persisted['data'] as Map)['background']);

      final noHost = await cli(['alerts-test-send'], code: 6);
      expect((noHost['error'] as Map)['code'], 'unavailable');
      expect((noHost['error'] as Map)['details'], {'reason': 'no_desktop_host'});
      final noCheckHost = await cli(['alerts-check-send'], code: 6);
      expect((noCheckHost['error'] as Map)['code'], 'unavailable');
      final noNoticeHost = await cli([checkNotice], code: 6);
      expect((noNoticeHost['error'] as Map)['code'], 'unavailable');
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
