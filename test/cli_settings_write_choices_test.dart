import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_storage_keys.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  late AppKernel kernel;

  setUp(() async {
    final data = await Directory.systemTemp.createTemp('sjxufe-write-choices-');
    addTearDown(() => data.delete(recursive: true));
    kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
  });

  test(
    'center writes reject new exclusions and keep saved legacy IDs',
    () async {
      const key = 'bottom_nav_items';
      final box = await kernel.openBottomNavPrefsBox();
      const legacy = BottomNavConfig(items: ['home', 'ai'], left: 'grades');
      final saved = legacy.encode();
      await box.put(bottomNavItemsKey, saved);

      Future<Object?> readLayout() async =>
          (await kernel.appSettingsSnapshot())['bottomNav'];

      expect(await readLayout(), legacy.toJson());
      for (final value in [
        'home,ai,settings',
        'home,ai,ai',
        'home,unknown',
        'home,grades,ehall,schedule,materials,studentInfo,ai',
      ]) {
        expect(
          await kernel.updateAppSetting(key, value),
          isFalse,
          reason: value,
        );
        expect(box.get(bottomNavItemsKey), saved);
      }

      expect(await kernel.updateAppSetting(key, 'ai,schedule,home'), isTrue);
      expect(
        await readLayout(),
        legacy.copyWith(items: ['ai', 'schedule', 'home']).toJson(),
      );
      expect(await kernel.updateAppSetting(key, 'schedule,home'), isTrue);
      expect(await kernel.updateAppSetting(key, 'schedule,ai'), isFalse);
      expect(await kernel.updateAppSetting(key, 'none'), isTrue);
      expect(
        await kernel.updateAppSetting('bottom_nav_left', 'settings'),
        isTrue,
      );
      expect(
        await readLayout(),
        legacy.copyWith(items: [], left: 'settings').toJson(),
      );
    },
  );

  test(
    'net fee writes enforce picker choices and read legacy values',
    () async {
      const key = 'alerts_net_fee_days';
      final box = await kernel.box(alertsPrefsBoxName);
      final saved = jsonEncode({'netFeeDays': 10});
      await box.put(alertsPrefsKey, saved);

      Future<Object?> readDays() async {
        final snapshot = await kernel.appSettingsSnapshot();
        return (snapshot['alerts'] as Map)['netFeeDays'];
      }

      expect(await readDays(), 10);
      for (final value in ['1', '10', '60', '7.5', 'invalid']) {
        expect(
          await kernel.updateAppSetting(key, value),
          isFalse,
          reason: value,
        );
        expect(box.get(alertsPrefsKey), saved);
      }
      expect(
        await kernel.updateAppSetting('alerts_net_fee_enabled', 'true'),
        isTrue,
      );
      expect(await readDays(), 10);
      for (final days in [3, 5, 7, 14, 30]) {
        expect(await kernel.updateAppSetting(key, '$days'), isTrue);
        expect(await readDays(), days);
      }
    },
  );
}
