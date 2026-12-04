/// 综测本地存储：材料清单 + 各学年手动输入 + 附件文件管理。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../domain/zc_models.dart';
import '../domain/zc_material_edit.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';

const _kMaterials = 'materials';
const zcBoxName = 'zongce';
const zcFilesDirectoryKey = '__attachmentFilesDir';
String _kManual(int year) => 'manual-$year';
const _uuid = Uuid();

/// 附件拷贝进应用目录失败（如文件不存在）抛出此异常。
class ZcFileException extends AppException {
  const ZcFileException(super.message);
}

class ZcMaterialNotFoundException extends AppException {
  const ZcMaterialNotFoundException() : super('没有找到指定的本地材料记录。');
}

/// Read-only impact of removing a record, based on its stored references.
class ZcMaterialDeletion {
  const ZcMaterialDeletion._(
    this.material,
    this.cleanupCandidateCount,
    this.retainedAttachmentCount,
  );

  final ZcMaterial material;
  final int cleanupCandidateCount;
  final int retainedAttachmentCount;

  int get attachmentCount => material.files.length;
  String get title => '删除材料';

  String get message => [
    '确定删除「${material.displayName}」？',
    if (attachmentCount == 0) '这条材料没有附件。',
    if (cleanupCandidateCount > 0)
      '不再被引用的 $cleanupCandidateCount 个本地附件将尝试一并删除。',
    if (retainedAttachmentCount > 0)
      '仍由其他材料引用的 $retainedAttachmentCount 个附件会保留。',
  ].join();
}

class ZcStore {
  final Box<String> box;

  /// 附件目录；首次导入时按需创建。
  final String _defaultFilesDir;

  ZcStore(this.box, this._defaultFilesDir);

  String get filesDir {
    final saved = box.get(zcFilesDirectoryKey)?.trim();
    return saved == null || saved.isEmpty ? _defaultFilesDir : saved;
  }

  static final _materialWrites = Expando<Future<void>>();

  // ---- 材料 ----
  Future<List<ZcMaterial>> loadMaterials() async {
    final raw = box.get(_kMaterials);
    if (raw == null || raw.isEmpty) return [];
    try {
      return zcMaterialsFromJson(raw);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveMaterials(List<ZcMaterial> list) =>
      box.put(_kMaterials, zcMaterialsJson(list));

  /// Save against the latest account ledger. The callback edits metadata only;
  /// existing attachments are preserved unless explicitly removed.
  Future<ZcMaterial> saveMaterial({
    String? id,
    required ZcMaterial Function(ZcMaterial? before) edit,
    List<String> importPaths = const [],
    List<String> removeFiles = const [],
  }) => _writeMaterial(() async {
    final all = await loadMaterials();
    final before = id == null ? null : _findMaterial(all, id);
    final candidate = edit(before);
    final issue = zcMaterialEditIssue(candidate);
    if (issue != null) throw FormatException(issue);
    final files = before?.files ?? const <String>[];
    final removed = removeFiles.where(files.contains).toSet();
    return _saveMaterialFiles(
      all, before, candidate, importPaths,
      files.where((file) => !removed.contains(file)).toList(), removed,
    );
  });

  /// Attachment-only edits do not revalidate legacy metadata.
  Future<ZcMaterial> updateMaterialAttachments(
    String id, {
    List<String> importPaths = const [],
    int? removeIndex,
  }) => _writeMaterial(() async {
    final all = await loadMaterials();
    final before = _findMaterial(all, id);
    if (removeIndex != null &&
        (removeIndex < 0 || removeIndex >= before.files.length)) {
      throw const FormatException('附件索引超出范围。');
    }
    final kept = before.files.toList();
    final removed = {if (removeIndex != null) kept.removeAt(removeIndex)};
    return _saveMaterialFiles(all, before, before, importPaths, kept, removed);
  });

  Future<ZcMaterial> _saveMaterialFiles(
    List<ZcMaterial> all,
    ZcMaterial? before,
    ZcMaterial candidate,
    List<String> importPaths,
    List<String> retained,
    Set<String> removed,
  ) async {
    final added = <String>[];
    late final ZcMaterial saved;
    late final List<ZcMaterial> next;
    try {
      for (final path in importPaths) {
        added.add(await importFile(path));
      }
      saved = candidate.copyWith(
        id: before?.id ?? _uuid.v4(),
        files: [...retained, ...added],
      );
      next = [
        for (final item in all) item.id == before?.id ? saved : item,
        if (before == null) saved,
      ];
      if (added.isNotEmpty && (box.get(zcFilesDirectoryKey)?.trim().isEmpty ?? true)) {
        await box.put(zcFilesDirectoryKey, p.absolute(filesDir));
      }
      await saveMaterials(next);
    } catch (_) {
      await _cleanAttachments(added, const []);
      rethrow;
    }
    await _cleanAttachments(removed, next);
    return saved;
  }

  Future<T> _writeMaterial<T>(Future<T> Function() action) async {
    final previous = _materialWrites[box];
    final done = Completer<void>();
    _materialWrites[box] = done.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      if (identical(_materialWrites[box], done.future)) _materialWrites[box] = null;
      done.complete();
    }
  }

  ZcMaterial _findMaterial(List<ZcMaterial> all, String id) {
    final matches = all.where((item) => item.id == id);
    if (matches.length != 1) throw const ZcMaterialNotFoundException();
    return matches.single;
  }

  // ---- 手动输入 ----
  Future<ZcManual> loadManual(int year) async => _readManual(year);

  ZcManual _readManual(int year) {
    final raw = box.get(_kManual(year));
    if (raw == null || raw.isEmpty) return const ZcManual();
    try {
      final decoded = jsonDecode(raw);
      return ZcManual.fromJson(
        decoded is Map<String, dynamic> ? decoded : null,
      );
    } catch (_) {
      return const ZcManual();
    }
  }

  Future<void> saveManual(int year, ZcManual manual) =>
      box.put(_kManual(year), jsonEncode(manual.toJson()));

  Future<ZcManual> patchManual(int year, Map<String, Object?> updates) async {
    final updated = _readManual(year).applyPatch(updates);
    await saveManual(year, updated);
    return updated;
  }

  /// Patch just the measured score against the latest ledger after the lookup.
  /// Null means the current ledger is exempt; no write is started in that case.
  Future<void>? fillMeasuredTice(int year, double score) {
    final latest = _readManual(year);
    if (latest.tMian) return null;
    return saveManual(year, latest.applyPatch({'tScore': score}));
  }

  // ---- 附件 ----
  /// 把外部文件拷入附件目录，返回相对文件名（含原扩展名）。
  Future<String> importFile(String srcPath) async {
    final src = File(srcPath);
    if (!await src.exists()) throw const ZcFileException('附件文件不存在。');
    await Directory(filesDir).create(recursive: true);
    final rel = '${_uuid.v4()}${p.extension(srcPath)}';
    final dest = File(fileAbsPath(rel));
    await dest.create(exclusive: true);
    try {
      await src.copy(dest.path);
      return rel;
    } catch (_) {
      await _cleanAttachments([rel], const []);
      rethrow;
    }
  }

  /// Resolve a stored attachment name, rejecting absolute paths and traversal.
  String fileAbsPath(String rel) {
    final root = p.normalize(p.absolute(filesDir));
    final path = p.normalize(p.absolute(p.join(root, rel)));
    if (path == root || !p.isWithin(root, path)) {
      throw const ZcFileException('附件路径无效。');
    }
    return path;
  }

  Future<void> deleteFile(String rel) async {
    final f = File(fileAbsPath(rel));
    if (await f.exists()) await f.delete();
  }

  Set<String> _unreferencedAttachments(
    Iterable<String> names,
    List<ZcMaterial> kept,
  ) {
    final retained = {for (final item in kept) ...item.files};
    return names.toSet().difference(retained);
  }

  Future<void> _cleanAttachments(Iterable<String> names, List<ZcMaterial> kept) async {
    for (final rel in _unreferencedAttachments(names, kept)) {
      try {
        await deleteFile(rel);
      } on Object {
        appLog('材料附件清理失败。');
      }
    }
  }

  /// Does not touch the attachment directory or save the ledger.
  Future<ZcMaterialDeletion> previewMaterialDeletion(String id) async {
    final all = await loadMaterials();
    final material = _findMaterial(all, id);
    final kept = all.where((item) => item.id != id).toList();
    final files = material.files.toSet();
    final cleanupCount = _unreferencedAttachments(files, kept).length;
    return ZcMaterialDeletion._(
      material,
      cleanupCount,
      files.length - cleanupCount,
    );
  }

  /// 删除材料，账本保存成功后再清理它不再使用的附件。
  Future<ZcMaterial> deleteMaterial(String id) => _writeMaterial(() async {
    final all = await loadMaterials();
    final removed = _findMaterial(all, id);
    final kept = all.where((item) => item.id != id).toList();
    await saveMaterials(kept);
    await _cleanAttachments(removed.files, kept);
    return removed;
  });
}
