/// 卡片角标纹理的**肉眼预览**（不是守卫测试）。
///
/// 只有在环境变量 `CARD_TEXTURE_PREVIEW=1` 时才会跑 —— 平时进不了常规测试套件，
/// 以免给 CI 添一张"会写文件的用例"。用法：
///
/// ```powershell
/// $env:CARD_TEXTURE_PREVIEW='1'
/// & $dart $snap test test\card_texture_preview_test.dart
/// ```
///
/// 产物：`%TEMP%\card_texture_preview\light.png` / `dark.png`（2× 位图），
/// 用来判断「纹理淡不淡、区域对不对、文字有没有被压」这三件事。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/card_texture.dart';

/// 预览用的中文字体（系统自带的 Noto Sans SC）。
///
/// ⚠ 不写死盘符路径：从 `%WINDIR%` 拼（`§34.5 判据 ③` 禁止公开仓库出现"盘符 + 本机目录"）。
/// 找不到就不加载 —— 文字会退化成方块，但**纹理照样能看**（预览本来就是看花纹的）。
Future<void> _loadFont() async {
  final windir = Platform.environment['WINDIR'];
  if (windir == null) return;
  final file = File(
    '$windir${Platform.pathSeparator}Fonts'
    '${Platform.pathSeparator}NotoSansSC-VF.ttf',
  );
  if (!file.existsSync()) return;
  final bytes = file.readAsBytesSync();
  final loader = FontLoader('PreviewSans')
    ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  await loader.load();
}

Widget _statCard(
  BuildContext context,
  CardTextureKind texture,
  String title,
  String value,
  String caption,
  IconData icon,
  Color accent,
) {
  return SizedBox(
    width: 290,
    height: 160,
    child: AppCard(
      shape: appCardShape(context, texture: texture),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'PreviewSans',
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontFamily: 'PreviewSans',
                fontSize: 34,
                fontWeight: FontWeight.w700,
                color: accent,
                height: 1,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              caption,
              style: TextStyle(
                fontFamily: 'PreviewSans',
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _plainCard(BuildContext context, {int lines = 3, bool wide = true}) {
  return SizedBox(
    width: wide ? 620 : 300,
    child: AppCard(
      shape: appCardShape(context),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '设置 · 常规卡片（文本很多，看纹理会不会压字）',
              style: TextStyle(
                fontFamily: 'PreviewSans',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < lines; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '第 $i 行正文：这是一段用来检查纹理与正文关系的示例文字，'
                  '纹理压在右侧留白处，不该让字发灰。',
                  style: TextStyle(
                    fontFamily: 'PreviewSans',
                    fontSize: 12.5,
                    height: 1.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('previewCanvas')),
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final dir = Directory(
    '${Directory.systemTemp.path}${Platform.pathSeparator}card_texture_preview',
  )..createSync(recursive: true);
  final file = File('${dir.path}${Platform.pathSeparator}$name.png');
  file.writeAsBytesSync(data!.buffer.asUint8List());
  // ignore: avoid_print
  print('preview written: ${file.path}');
}

void main() {
  final enabled = Platform.environment['CARD_TEXTURE_PREVIEW'] == '1';

  setUpAll(() async {
    if (enabled) await _loadFont();
  });

  for (final dark in <bool>[false, true]) {
    testWidgets('card texture preview ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 980));
      final theme = dark ? appDarkTheme : appLightTheme;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: RepaintBoundary(
            key: const Key('previewCanvas'),
            child: Container(
              // 页面底：与真实页面一致（背景图未开时就是 scheme.surface）。
              color: dark ? const Color(0xFF121212) : const Color(0xFFFFFFFF),
              padding: const EdgeInsets.all(28),
              child: Builder(
                builder: (context) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '参考：四张统计卡（四种纹理轮换）',
                      style: TextStyle(
                        fontFamily: 'PreviewSans',
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _statCard(
                          context,
                          cardTextureAt(0),
                          '可用模型',
                          '130',
                          '当前有免费额度',
                          Icons.layers_outlined,
                          const Color(0xFF5B4BF0),
                        ),
                        const SizedBox(width: 18),
                        _statCard(
                          context,
                          cardTextureAt(1),
                          '即将过期的模型',
                          '0',
                          '免费额度将在 7 天内到期',
                          Icons.alarm_outlined,
                          const Color(0xFFF33939),
                        ),
                        const SizedBox(width: 18),
                        _statCard(
                          context,
                          cardTextureAt(2),
                          '余额偏低的模型',
                          '0',
                          '免费额度已消耗 80% 以上',
                          Icons.hourglass_bottom,
                          const Color(0xFFFF7931),
                        ),
                        const SizedBox(width: 18),
                        _statCard(
                          context,
                          cardTextureAt(3),
                          '不可用模型',
                          '0',
                          '免费额度已过期或已用尽',
                          Icons.cancel_outlined,
                          const Color(0xFF9AA0AE),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '设置页那种"一屏多卡"（默认方格）',
                      style: TextStyle(
                        fontFamily: 'PreviewSans',
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _plainCard(context),
                        const SizedBox(width: 18),
                        _plainCard(context, lines: 6, wide: false),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => _capture(tester, dark ? 'dark' : 'light'));
    }, skip: !enabled);
  }
}