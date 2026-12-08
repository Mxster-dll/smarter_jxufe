import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/doc_blocks.dart';
import '../domain/rule_doc.dart';
import 'rules_library.dart';
import '../../../kernel/app_kernel.dart';

final rulesAssetReaderProvider = Provider<Future<String> Function(String)>(
  (ref) => rootBundle.loadString,
);

final rulesLibraryProvider = Provider<RulesLibrary>((ref) =>
    AppKernel.instance.rulesLibrary(
      assetReader: ref.watch(rulesAssetReaderProvider),
    ));

final rulesCatalogProvider = FutureProvider<RulesCatalog>(
  (ref) => ref.watch(rulesLibraryProvider).catalog(),
);

/// 按文档懒加载 md 文本并解析（带缓存）。
final rulesArticleProvider =
    FutureProvider.family<DocArticle, RuleDoc>((ref, doc) async {
  return (await ref.watch(rulesLibraryProvider).article(doc)).article;
});

/// 打开原件 PDF：复制到临时目录后交给系统默认程序。
/// Windows 用 explorer.exe（ShellExecute），其余平台尝试 url_launcher file://。
Future<void> openOriginalPdf(RuleDoc doc) async {
  final bytes = await AppKernel.instance.ruleOriginalBytes(doc, assetReader: (asset) async {
    final data = await rootBundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  });
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}${Platform.pathSeparator}jxufe_rules_${doc.id}.pdf');
  await file.writeAsBytes(bytes, flush: true);
  if (Platform.isWindows) {
    await Process.start('explorer.exe', [file.path]);
    return;
  }
  final ok = await launchUrl(Uri.file(file.path));
  if (!ok) {
    throw StateError('当前设备无法打开 PDF：${file.path}');
  }
}
