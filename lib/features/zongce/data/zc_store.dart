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
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/core/storage/open_string_box_quietly.dart';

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
    this.unverifiedAttachmentCount,
  );

  final ZcMaterial material;
  final int cleanupCandidateCount;
  final int retainedAttachmentCount;
  final int unverifiedAttachmentCount;

  int get attachmentCount => material.files.length;
  String get title => '删除材料';

  String get message => [
    '确定删除「${material.displayName}」？',
    if (attachmentCount == 0) '这条材料没有附件。',
    if (cleanupCandidateCount > 0)
      '不再被引用的 $cleanupCandidateCount 个本地附件将尝试一并删除。',
    if (retainedAttachmentCount > 0)
      '仍由其他材料引用的 $retainedAttachmentCount 个附件会保留。',
    if (unverifiedAttachmentCount > 0)
      '无法核实是否仍被引用的 $unverifiedAttachmentCount 个附件会保留。',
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

  /// Mutation paths must observe the full ledger or leave it untouched.
  Future<List<ZcMaterial>> loadMaterialsForEdit() async {
    try {
      return _materialRows(box).map(ZcMaterial.fromJson).toList();
    } on Object {
      throw const ZcFileException('无法读取材料账本，未修改材料或附件。');
    }
  }

  static List<Map<String, dynamic>> _materialRows(Box<String> source) {
    final raw = source.get(_kMaterials);
    if (raw == null || raw.isEmpty) return const [];
    final entries = jsonDecode(raw);
    if (entries is! List) throw const FormatException('Invalid material ledger');
    return [for (final entry in entries) _materialRow(entry)];
  }

  static Map<String, dynamic> _materialRow(Object? entry) {
    if (entry is! Map<String, dynamic>) throw const FormatException('Invalid material record');
    final files = entry['files'];
    if (files != null && (files is! List || files.any((file) => file is! String))) {
      throw const FormatException('Invalid attachment references');
    }
    return entry;
  }

  /// Save against the latest account ledger. The callback edits metadata only;
  /// existing attachments are preserved unless explicitly removed.
  Future<ZcMaterial> saveMaterial({
    String? id,
    required ZcMaterial Function(ZcMaterial? before) edit,
    List<String> importPaths = const [],
    List<String> removeFiles = const [],
  }) => _writeMaterial(() async {
    final all = await loadMaterialsForEdit();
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
    final all = await loadMaterialsForEdit();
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
      await _deleteAttachments(added);
      rethrow;
    }
    await _cleanRemovedAttachments(removed, next);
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
      await _deleteAttachments([rel]);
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

  /// Read an attachment through the same validated path used by GUI previews.
  Future<List<int>> readAttachmentBytes(String rel) async {
    final file = File(fileAbsPath(rel));
    try {
      return await file.readAsBytes();
    } on FileSystemException {
      throw const ZcFileException('材料附件不存在或无法读取。');
    }
  }

  Future<void> deleteFile(String rel) async {
    final f = File(fileAbsPath(rel));
    if (await f.exists()) await f.delete();
  }

  Future<({Set<String> candidates, int retained, int unverified})> _planAttachmentCleanup(
    Iterable<String> names,
    List<ZcMaterial> kept,
  ) async {
    final candidates = names.toSet();
    final originalCount = candidates.length;
    if (candidates.isEmpty) return (candidates: candidates, retained: 0, unverified: 0);
    final ledgerPath = box.path;
    if (ledgerPath == null) {
      candidates.removeAll(kept.expand((item) => item.files));
      return (candidates: candidates, retained: originalCount - candidates.length, unverified: 0);
    }
    try {
      final paths = <String, String>{};
      final attachmentRoot = await _attachmentIdentity(filesDir);
      for (final name in candidates) {
        final path = await _attachmentIdentity(fileAbsPath(name));
        if (!p.isWithin(attachmentRoot, path)) {
          throw const ZcFileException('附件路径无效。');
        }
        paths[name] = path;
      }
      Future<void> retainReferences(ZcStore store, Iterable<String> references) async {
        for (final reference in references.toSet()) {
          final path = await _attachmentIdentity(store.fileAbsPath(reference));
          candidates.removeWhere((name) => p.equals(paths[name]!, path));
        }
      }

      await retainReferences(this, kept.expand((item) => item.files));
      if (candidates.isNotEmpty) {
        // Include every ledger in this Hive directory, even after its account
        // has been removed. Take the legacy snapshot before scoped ledgers so
        // that an import in progress cannot hide its earlier references.
        final directory = Directory(p.dirname(ledgerPath));
        final ledgers = <String, List<FileSystemEntity>>{};
        await for (final file in directory.list(followLinks: false)) {
          final extension = p.extension(file.path).toLowerCase();
          if (extension != '.hive' && extension != '.hivec') continue;
          final name = p.basenameWithoutExtension(file.path).toLowerCase();
          if (name == box.name || (name != zcBoxName && !name.startsWith('${zcBoxName}_'))) continue;
          ledgers.putIfAbsent(name, () => []).add(file);
        }
        final legacy = ledgers.remove(zcBoxName);
        if (legacy != null) {
          await _readAttachmentLedger(zcBoxName, legacy, retainReferences,
            claimedAccounts: {box.name, ...ledgers.keys});
        }
        for (final entry in ledgers.entries) {
          if (candidates.isEmpty) break;
          await _readAttachmentLedger(entry.key, entry.value, retainReferences);
        }
        // Another data directory can point to the same external root. There
        // is no complete ledger inventory outside this application's Hive root.
        final dataRoot = await directory.resolveSymbolicLinks();
        if (candidates.isNotEmpty && !p.equals(dataRoot, attachmentRoot) &&
            !p.isWithin(dataRoot, attachmentRoot)) {
          throw const ZcFileException('材料附件目录不在当前账本的数据目录内。');
        }
      }
      return (candidates: candidates, retained: originalCount - candidates.length, unverified: 0);
    } on Object {
      appLog('无法核实材料附件引用，保留待清理附件。');
      return (candidates: <String>{}, retained: originalCount - candidates.length,
        unverified: candidates.length);
    }
  }

  Future<void> _readAttachmentLedger(
    String name,
    List<FileSystemEntity> files,
    Future<void> Function(ZcStore store, Iterable<String> references) retainReferences, {
    Set<String> claimedAccounts = const {},
  }) async {
    Future<void> read(Box<String> source) async {
      final claimed = name == zcBoxName ? source.get(claimedKey) : null;
      if (claimed != null && claimedAccounts.contains(accountScopedBoxName(zcBoxName, claimed).toLowerCase())) {
        return;
      }
      final references = <String>[];
      for (final entry in _materialRows(source)) {
        if (entry['files'] case final List<dynamic> stored) {
          references.addAll(stored.cast<String>());
        }
      }
      // Some legacy ledgers lack a saved directory. Check both the normal
      // fallback and the active directory those attachments could share.
      await retainReferences(ZcStore(source, _defaultFilesDir), references);
      if ((source.get(zcFilesDirectoryKey)?.trim().isEmpty ?? true) &&
          !p.equals(_defaultFilesDir, filesDir)) {
        await retainReferences(ZcStore(source, filesDir), references);
      }
    }

    if (Hive.isBoxOpen(name)) {
      await read(Hive.box<String>(name));
      return;
    }
    if (files.length != 1 || files.single is! File) {
      throw const FormatException('Material ledger is unavailable');
    }
    final file = files.single as File;
    final lockPath = p.setExtension(file.path, '.lock');
    Future<void> ensureClosed() async {
      if (await FileSystemEntity.type(lockPath, followLinks: false) != FileSystemEntityType.notFound) {
        throw const FormatException('Material ledger is in use');
      }
    }

    await ensureClosed();
    final bytes = await file.readAsBytes();
    await ensureClosed();
    // Decode without creating, repairing, or taking ownership of a peer box.
    final snapshotName = 'zc-attachment-scan-${_uuid.v4()}';
    final snapshot = await openStringBoxQuietly(snapshotName,
      openBox: () => Hive.openBox<String>(snapshotName, bytes: bytes));
    if (snapshot == null) throw const FormatException('Material ledger is unreadable');
    try {
      await read(snapshot);
    } finally {
      await snapshot.close();
    }
  }

  Future<String> _attachmentIdentity(String path) async {
    try {
      return await File(path).resolveSymbolicLinks();
    } on PathNotFoundException {
      final parent = p.dirname(path);
      if (parent == path) return p.canonicalize(path);
      return p.join(await _attachmentIdentity(parent), p.basename(path));
    }
  }

  Future<void> _cleanRemovedAttachments(Iterable<String> names, List<ZcMaterial> kept) async {
    final cleanup = await _planAttachmentCleanup(names, kept);
    await _deleteAttachments(cleanup.candidates);
  }

  Future<void> _deleteAttachments(Iterable<String> names) async {
    for (final rel in names) {
      try {
        await deleteFile(rel);
      } on Object {
        appLog('材料附件清理失败。');
      }
    }
  }

  /// Read-only, including when checking references in other ledgers.
  Future<ZcMaterialDeletion> previewMaterialDeletion(String id) async {
    final all = await loadMaterialsForEdit();
    final material = _findMaterial(all, id);
    final kept = all.where((item) => item.id != id).toList();
    final cleanup = await _planAttachmentCleanup(material.files, kept);
    return ZcMaterialDeletion._(
      material,
      cleanup.candidates.length,
      cleanup.retained,
      cleanup.unverified,
    );
  }

  /// 删除材料，账本保存成功后再清理它不再使用的附件。
  Future<ZcMaterial> deleteMaterial(String id) => _writeMaterial(() async {
    final all = await loadMaterialsForEdit();
    final removed = _findMaterial(all, id);
    final kept = all.where((item) => item.id != id).toList();
    await saveMaterials(kept);
    await _cleanRemovedAttachments(removed.files, kept);
    return removed;
  });
}
