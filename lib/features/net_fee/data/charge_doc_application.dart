import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/charge_page_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';

/// Keep the existing GUI cache schema so both entry points see the same pages.
const String chargeDocsBoxName = 'chargeDocs';
const String chargeDocsKey = 'docs';

class ChargeDocCache {
  const ChargeDocCache();

  Future<ChargeDoc?> read(ChargeDocKind kind) async {
    try {
      final box = await Hive.openBox<String>(chargeDocsBoxName);
      final table = _decodeTable(box.get(chargeDocsKey));
      return ChargeDoc.fromJson(table[kind.key], kind);
    } catch (_) {
      appLog('[charge_doc] 缓存读取失败');
      return null;
    }
  }

  Future<void> write(ChargeDoc doc) async {
    try {
      final box = await Hive.openBox<String>(chargeDocsBoxName);
      final table = _decodeTable(box.get(chargeDocsKey));
      table[doc.kind.key] = doc.toJson();
      await box.put(chargeDocsKey, jsonEncode(table));
    } catch (_) {
      appLog('[charge_doc] 缓存写入失败');
    }
  }

  Map<String, Object?> _decodeTable(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : {};
    } on FormatException {
      return {};
    }
  }
}

class ChargeDocApplication {
  const ChargeDocApplication({required this.cache, required this.remote});

  final ChargeDocCache cache;
  final ChargePageRemoteDataSource Function() remote;

  Future<ChargeDoc> read(ChargeDocKind kind, {bool cachedOnly = false}) async {
    final cached = await cache.read(kind);
    if (cachedOnly) {
      return cached?.copyWith(fromCache: true) ?? ChargeDoc.unavailable(
        kind: kind,
        error: '本机没有这份充值说明的缓存。',
      );
    }
    try {
      final html = await remote().fetchHtml(kind);
      final doc = parseChargeDoc(html, kind: kind, fetchedAt: DateTime.now());
      if (!doc.hasContent) {
        throw const ChargePageException('校方页面没有可读内容');
      }
      await cache.write(doc);
      return doc;
    } catch (error) {
      final reason = error is ChargePageException
          ? error.message
          : '未能获取校方充值说明。';
      return cached?.copyWith(fromCache: true, error: reason) ??
          ChargeDoc.unavailable(kind: kind, error: reason);
    }
  }
}
