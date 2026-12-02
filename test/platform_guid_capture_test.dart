import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/platform_guid/data/guid_capture_capability.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/data/system_proxy.dart';
import 'package:smarter_jxufe/features/platform_guid/presentation/guid_guide_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('捕获证书链与私钥都进入 AssetBundle', () async {
    for (final asset in [
      'assets/capture_certs/ca.cer',
      'assets/capture_certs/ca.crt',
      'assets/capture_certs/leaf.crt',
      'assets/capture_certs/leaf.key',
    ]) {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
  });

  test('一键捕获只在 Windows 开放，移动端给替代路径', () {
    expect(supportsOneClickGuidCapture('windows'), isTrue);
    for (final platform in ['android', 'ios', 'ohos', 'macos', 'linux']) {
      expect(supportsOneClickGuidCapture(platform), isFalse, reason: platform);
      expect(
        oneClickGuidCaptureUnavailableText(platform),
        contains('剪贴板'),
        reason: platform,
      );
    }
    expect(
      oneClickGuidCaptureUnavailableText('android'),
      contains('移动端不支持此功能'),
    );
  });

  test('Windows 系统代理快照能读取', () async {
    if (!Platform.isWindows) return;
    final snapshot = await SystemProxy.read();
    expect(snapshot.server, isNot(contains('REG_')));
    expect(snapshot.proxyOverride, isNot(contains('REG_')));
    expect(snapshot.autoConfigUrl, isNot(contains('REG_')));
  });

  test('Windows 系统代理恢复点可持久化并自恢复', () async {
    if (!Platform.isWindows) return;
    final snapshot = await SystemProxy.read();
    addTearDown(SystemProxy.clearSnapshot);
    expect(await SystemProxy.persistSnapshot(snapshot), isTrue);
    expect(await SystemProxy.recoverPreviousCapture(), isTrue);
  });

  test('GUID 识别支持完整 URL 与纯 GUID，拒绝半截值', () {
    const guid = '00000000-0000-4000-8000-000000000000';
    expect(
      guidFromText('https://example.test/path?platformUsername=$guid&x=1'),
      guid,
    );
    expect(guidFromText(guid), guid);
    expect(isValidGuid(guid), isTrue);
    expect(guidFromText('00000000-0000-4000-8000'), isNull);
  });

  Widget host() {
    return ProviderScope(
      overrides: [platformGuidProvider.overrideWith((ref) async => null)],
      child: const MaterialApp(home: GuidGuideScreen()),
    );
  }

  Future<void> pumpGuide(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
  }

  testWidgets('Android 只关闭自动捕获，剪贴板与手动粘贴仍可用', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await pumpGuide(tester);

      expect(find.textContaining('移动端不支持此功能'), findsOneWidget);
      expect(find.text('开始一键捕获'), findsNothing);
      expect(find.text('从剪贴板保存'), findsWidgets);
      expect(find.text('识别并保存'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Windows 保留一键捕获入口', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await pumpGuide(tester);

      expect(find.textContaining('移动端不支持此功能'), findsNothing);
      expect(find.text('开始一键捕获'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('页面关闭后，延迟完成的 GUID 保存不再访问已销毁的 ref', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final box = _RecordingBox();
    final boxCompleter = Completer<Box<String>>();

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            platformGuidBoxProvider.overrideWith((ref) async {
              return boxCompleter.future;
            }),
            platformGuidProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: GuidGuideScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.enterText(
        find.byType(TextField),
        '00000000-0000-4000-8000-000000000000',
      );
      await tester.tap(find.text('识别并保存'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      boxCompleter.complete(box);
      await tester.pump(const Duration(milliseconds: 1));

      expect(box.wrote, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

class _RecordingBox implements Box<String> {
  bool wrote = false;

  @override
  Future<void> put(dynamic key, String value) async {
    wrote = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
