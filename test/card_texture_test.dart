/// 卡片角标纹理的守卫测试（2026-10-12 立）。
///
/// 判据只有三条，但每条都对应一个真会翻车的地方：
/// 1. **形状能自动带上纹理** —— 走主题的 `Card(`（不写 `shape:`）与显式
///    `appCardShape(context)` 两条路都要画出像素，否则"全局生效"就是空话；
/// 2. **小卡不画** —— 行卡 / 标签卡上不该出现角落花纹；
/// 3. **深色档是白、浅色档是黑** —— 深色下用黑色纹理等于没画（`#1A1A1A` 上再压黑）。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/card_texture.dart';

const Size _box = Size(320, 200);

class _Pixels {
  _Pixels(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  int _lum(int x, int y) {
    final i = (y * width + x) * 4;
    return (bytes[i] * 299 + bytes[i + 1] * 587 + bytes[i + 2] * 114) ~/ 1000;
  }

  /// 一块区域里的（最暗, 最亮）像素亮度。
  (int, int) range(Rect rect) {
    var lo = 255;
    var hi = 0;
    for (var y = rect.top.toInt(); y < rect.bottom.toInt(); y++) {
      for (var x = rect.left.toInt(); x < rect.right.toInt(); x++) {
        final l = _lum(x, y);
        if (l < lo) lo = l;
        if (l > hi) hi = l;
      }
    }
    return (lo, hi);
  }
}

/// 渲染一块 [child]（套 [size] 的盒子），返回 RGBA 原始像素。
Future<_Pixels> _render(
  WidgetTester tester,
  Widget child, {
  Size size = _box,
  ThemeData? theme,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 300));
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? appLightTheme,
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  late _Pixels pixels;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    pixels = _Pixels(data!.buffer.asUint8List(), image.width, image.height);
  });
  return pixels;
}

/// 右上角的纹理区。
///
/// ⚠ 内缩得比较狠：`Card` 自带 `margin: 4`（本仓刻意不改它），卡外是**透明**像素
/// （亮度 0）；右上角 12px 圆角的**抗锯齿弧线**还会在贴边处掉到 251 左右。
/// 两头一夹，取样框必须离边 20px 以上，否则测的是描边 / 卡外，不是纹理。
Rect _corner(Size size) =>
    Rect.fromLTRB(size.width * 0.55, 20, size.width - 24, size.height * 0.55);

/// 左下角（不该有任何东西的地方）。
Rect _emptyCorner(Size size) =>
    Rect.fromLTRB(24, size.height * 0.62, size.width * 0.42, size.height - 24);

void main() {
  test('默认形状带方格纹理，且随亮度取值', () {
    final light = appCardShapeOf(appLightScheme);
    expect(light, isA<AppCardShape>());
    expect((light as AppCardShape).texture, kCardTextureDefaultKind);
    expect(light.brightness, Brightness.light);

    final dark = appCardShapeOf(appDarkScheme);
    expect((dark as AppCardShape).brightness, Brightness.dark);
  });

  test('全局 cardTheme 也带着纹理（不写 shape 的 Card 才吃得到）', () {
    expect(appLightTheme.cardTheme.shape, isA<AppCardShape>());
    expect(appDarkTheme.cardTheme.shape, isA<AppCardShape>());
  });

  test('两种纹理之间插值后仍是 AppCardShape（主题色切换不会掉纹理）', () {
    final a = appCardShapeOf(appLightScheme, texture: CardTextureKind.grid);
    final b = appCardShapeOf(appLightScheme, texture: CardTextureKind.dots);
    expect(ShapeBorder.lerp(a, b, 0.5), isA<AppCardShape>());
  });

  test('cardTextureAt 一轮四种、不含 none', () {
    final kinds = <CardTextureKind>{for (var i = 0; i < 4; i++) cardTextureAt(i)};
    expect(kinds.length, 4);
    expect(kinds, isNot(contains(CardTextureKind.none)));
    expect(cardTextureAt(4), cardTextureAt(0));
  });

  testWidgets('AppCard 右上角有纹理、左下角干净', (tester) async {
    final px = await _render(tester, AppCard(child: SizedBox.expand()));
    final corner = px.range(_corner(_box));
    final empty = px.range(_emptyCorner(_box));
    expect(corner.$1, lessThan(253), reason: '右上角应当画出纹理（非纯白）');
    expect(empty.$1, greaterThan(252), reason: '左下角不该有纹理');
  });

  testWidgets('texture: none 时一个像素都不画', (tester) async {
    final px = await _render(
      tester,
      Builder(
        builder: (context) => AppCard(
          shape: appCardShape(context, texture: CardTextureKind.none),
          child: const SizedBox.expand(),
        ),
      ),
    );
    expect(px.range(_corner(_box)).$1, greaterThan(252));
  });

  testWidgets('小卡（高 60）不画纹理', (tester) async {
    const small = Size(320, 60);
    final px = await _render(
      tester,
      Builder(
        builder: (context) => AppCard(
          shape: appCardShape(context, texture: CardTextureKind.grid),
          child: const SizedBox.expand(),
        ),
      ),
      size: small,
    );
    expect(px.range(_corner(small)).$1, greaterThan(252));
  });

  testWidgets('深色档：纹理是亮的（白 5.5%），不是黑的', (tester) async {
    final px = await _render(
      tester,
      AppCard(child: SizedBox.expand()),
      theme: appDarkTheme,
    );
    // 深色卡片底 ≈ #1A1A1A（亮度 26）；纹理要抬到 30 以上才看得见。
    expect(px.range(_corner(_box)).$2, greaterThan(30));
  });

  testWidgets('四种纹理都能画出来（没有一条分支是空转）', (tester) async {
    for (final kind in <CardTextureKind>[
      CardTextureKind.grid,
      CardTextureKind.arcs,
      CardTextureKind.lattice,
      CardTextureKind.dots,
    ]) {
      final px = await _render(
        tester,
        Builder(
          builder: (context) => AppCard(
            shape: appCardShape(context, texture: kind),
            child: const SizedBox.expand(),
          ),
        ),
      );
      expect(
        px.range(_corner(_box)).$1,
        lessThan(253),
        reason: '${cardTextureLabel(kind)} 应当画出像素',
      );
    }
  });

  testWidgets('★ 纹理在内容之下：压在纹理区上的内容一个像素都不许变', (tester) async {
    // 一块中灰（#808080）方块正压在右上角纹理区里。
    // 纹理画在内容之上时，它会被 4.2% 的黑压暗（128 → 约 123）；
    // 纹理在最底层时，这 40×40 必须**逐像素仍是 128**。
    const grey = Color(0xFF808080);
    final px = await _render(
      tester,
      AppCard(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Container(width: 60, height: 60, color: grey),
          ),
        ),
      ),
    );
    // Card 自带 margin 4，所以内容框从 4 开始；60×60 的灰块贴在右上角（再内缩 16）。
    const double m = 4, pad = 16, side = 60;
    final block = Rect.fromLTRB(
      _box.width - m - pad - side,
      m + pad,
      _box.width - m - pad,
      m + pad + side,
    );
    final (lo, hi) = px.range(block);
    expect(lo, 128, reason: '中灰块被压暗了 = 纹理画在内容之上');
    expect(hi, 128, reason: '中灰块被压暗了 = 纹理画在内容之上');
    // 同时确认同一张卡的空白处确实有纹理（否则"没盖住"可能只是"没画"）。
    expect(px.range(_corner(_box)).$1, lessThan(253));
  });

  test('lib 里不许再直接写 `Card(`（纹理要落在最底层，只能走 AppCard）', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.endsWith('lib/design/app_card.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (final line in lines) {
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) continue;
        if (RegExp(r'(?<![\w.])Card\(').hasMatch(line)) {
          offenders.add(path);
          break;
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: '卡片请写 AppCard(...)：裸 Card 的纹理会被画到内容之上（§54）',
    );
  });
}
