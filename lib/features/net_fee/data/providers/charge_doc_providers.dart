/// 「充值问题答疑 / 网费充值须知」的缓存与 providers。
///
/// ⑦ 的硬要求（7.5 边界与坑）：**必须带缓存 + 标明「更新于」**；
/// 网络失败时**回退上一次内容**；取不到且无缓存时**不许空白页**（给出来源 URL）。
///
/// 缓存落 Hive `chargeDocs` box 的单 key（`json` 里按 [ChargeDocKind.key] 分格），
/// 与其它偏好的写法一致（`Box<String>` 单 key JSON 整表读写，损坏一律容错）。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/charge_page_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';

/// 缓存 box 名（箱单 key）。
const String chargeDocsBoxName = 'chargeDocs';

/// 缓存 key。
const String chargeDocsKey = 'docs';

/// 远程取数口（复用网费那份 Dio）。
final chargePageDataSourceProvider = Provider<ChargePageRemoteDataSource>(
  (ref) => ChargePageRemoteDataSource(ref.watch(netFeeDioProvider)),
);

/// 那两页的缓存（读 / 写都容错：缓存坏了只影响「断网回退」，不该让页面崩）。
class ChargeDocCache {
  const ChargeDocCache();

  Future<ChargeDoc?> read(ChargeDocKind kind) async {
    try {
      final box = await Hive.openBox<String>(chargeDocsBoxName);
      final raw = box.get(chargeDocsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ChargeDoc.fromJson(decoded[kind.key], kind);
      }
    } catch (e) {
      debugPrint('[charge_doc] 缓存读取失败: $e');
    }
    return null;
  }

  Future<void> write(ChargeDoc doc) async {
    try {
      final box = await Hive.openBox<String>(chargeDocsBoxName);
      final raw = box.get(chargeDocsKey);
      final table = <String, dynamic>{};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          table.addAll(decoded.map((k, v) => MapEntry('$k', v)));
        }
      }
      table[doc.kind.key] = doc.toJson();
      await box.put(chargeDocsKey, jsonEncode(table));
    } catch (e) {
      debugPrint('[charge_doc] 缓存写入失败: $e');
    }
  }
}

/// 缓存口（测试可换成内存实现）。
final chargeDocCacheProvider = Provider<ChargeDocCache>(
  (ref) => const ChargeDocCache(),
);

/// 取一页（含缓存与回退）。
///
/// 返回值一定是**可用的一页**：要么是刚抓到的，要么是上次缓存（`fromCache`），
/// 要么是 [ChargeDoc.unavailable]（带出处 URL，页面据此给出来源地址）。
final chargeDocProvider = FutureProvider.family<ChargeDoc, ChargeDocKind>((
  ref,
  kind,
) async {
  final cache = ref.watch(chargeDocCacheProvider);
  final cached = await cache.read(kind);
  try {
    final html = await ref.watch(chargePageDataSourceProvider).fetchHtml(kind);
    final doc = parseChargeDoc(html, kind: kind, fetchedAt: DateTime.now());
    await cache.write(doc);
    return doc;
  } catch (e) {
    final reason = friendlyErrorText(e);
    debugPrint('[charge_doc] ${kind.key} 取数失败，回退缓存: $reason');
    if (cached != null) {
      return cached.copyWith(fromCache: true, error: reason);
    }
    return ChargeDoc.unavailable(kind: kind, error: reason);
  }
});
