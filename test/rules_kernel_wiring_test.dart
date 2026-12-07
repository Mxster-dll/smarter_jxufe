import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/rules/data/rules_library.dart';
import 'package:smarter_jxufe/features/rules/data/rules_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('GUI rules providers use the RulesLibrary assembled by AppKernel', () async {
    final dir = await Directory.systemTemp.createTemp('sjx_rules_kernel_');
    addTearDown(() => dir.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: dir.path);
    addTearDown(kernel.close);

    const catalogJson = '{"groups":["教学培养"],"docs":[{"id":"sample","file":"sample.md","pdf":"sample.pdf","title":"示例规定","group":"教学培养"}]}';
    const markdown = '## 第一章总则\n\n### 第一条\n\n内核共享正文。';
    final requestedAssets = <String>[];
    Future<String> readAsset(String asset) async {
      requestedAssets.add(asset);
      return switch (asset) {
        kRulesMetaAsset => catalogJson,
        'assets/rules/text/sample.md' => markdown,
        _ => throw StateError('Unexpected asset: $asset'),
      };
    }

    final container = ProviderContainer(overrides: [
      rulesAssetReaderProvider.overrideWithValue(readAsset),
    ]);
    addTearDown(container.dispose);

    final guiCatalog = await container.read(rulesCatalogProvider.future);
    final guiArticle = await container.read(
      rulesArticleProvider(guiCatalog.docs.single).future,
    );
    expect(guiCatalog.docs.single.title, '示例规定');
    expect(guiArticle.blocks.map((block) => block.text), contains('内核共享正文。'));
    expect(requestedAssets, [
      kRulesMetaAsset,
      'assets/rules/text/sample.md',
    ]);
  });

  test('a failed article read does not poison other rule providers', () async {
    const catalogJson = '{"groups":["教学培养"],"docs":['
        '{"id":"broken","file":"broken.md","pdf":"broken.pdf","title":"损坏文档","group":"教学培养"},'
        '{"id":"healthy","file":"healthy.md","pdf":"healthy.pdf","title":"正常文档","group":"教学培养"}]}';
    Future<String> readAsset(String asset) async => switch (asset) {
      kRulesMetaAsset => catalogJson,
      'assets/rules/text/broken.md' => throw const FormatException('合成读取错误'),
      'assets/rules/text/healthy.md' => '### 正常条款\n\n可以继续读取。',
      _ => throw StateError('Unexpected asset: $asset'),
    };

    final container = ProviderContainer(overrides: [
      rulesAssetReaderProvider.overrideWithValue(readAsset),
    ]);
    addTearDown(container.dispose);

    final catalog = await container.read(rulesCatalogProvider.future);
    final broken = catalog.docs.firstWhere((doc) => doc.id == 'broken');
    final healthy = catalog.docs.firstWhere((doc) => doc.id == 'healthy');
    await expectLater(
      container.read(rulesArticleProvider(broken).future),
      throwsA(isA<FormatException>()),
    );
    final healthyArticle = await container.read(
      rulesArticleProvider(healthy).future,
    );
    expect(healthyArticle.blocks.map((block) => block.text), contains('可以继续读取。'));
    expect((await container.read(rulesCatalogProvider.future)).docs, hasLength(2));
  });
}
