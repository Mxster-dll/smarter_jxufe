import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  const owner = '2202500001';
  const other = '2202500002';
  const removed = '2202500003';
  const unique = 'owner-only.pdf';
  const sharedWithOther = 'shared-with-saved-account.pdf';
  const sharedWithRemoved = 'shared-with-removed-account.pdf';
  const bytes = [1, 2, 3];
  const target = ZcMaterial(
    id: 'target',
    typeId: ZcTypeId.eduPart,
    name: '示例材料',
    files: [sharedWithRemoved, sharedWithOther, unique],
  );

  late AppKernel kernel;
  late ZcStore ownerStore;

  Future<void> reopenOwnerLedger() async {
    final dataDir = kernel.dataDir;
    // Leave the peer boxes closed so cleanup must discover them on disk.
    await kernel.close();
    kernel = await AppKernel.open(dataDir: dataDir);
    ownerStore = await kernel.zcStore(owner);
  }

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('sjx_zc_shared_');
    addTearDown(() => dir.delete(recursive: true));
    kernel = await AppKernel.open(dataDir: dir.path);
    addTearDown(() => kernel.close());
    final accounts = await kernel.accountLocalDataSource();
    for (final account in [owner, other, removed]) {
      await accounts.saveAccount(
        Account(cardNumber: account, password: 'Test123456'),
      );
    }

    final attachments = await Directory(
      p.join(dir.path, 'attachments'),
    ).create();
    final initialOwner = await kernel.zcStore(
      owner,
      filesDir: attachments.path,
    );
    await initialOwner.saveMaterials(const [target]);
    for (final name in target.files) {
      await File(initialOwner.fileAbsPath(name)).writeAsBytes(bytes);
    }
    for (final (account, file) in [
      (other, sharedWithOther),
      (removed, sharedWithRemoved),
    ]) {
      final store = await kernel.zcStore(account, filesDir: attachments.path);
      await store.saveMaterials([
        ZcMaterial(id: 'retained', typeId: ZcTypeId.eduPart, files: [file]),
      ]);
    }
    await accounts.deleteAccount(removed);

    await reopenOwnerLedger();
    final savedAccounts = await kernel.accountLocalDataSource();
    expect(savedAccounts.getAccounts().map((item) => item.cardNumber), [
      owner,
      other,
    ]);
  });

  test(
    'preview and deletion honor references in other account ledgers',
    () async {
      final preview = await kernel.previewZcMaterialDeletion(owner, target.id);
      expect(preview.attachmentCount, 3);
      expect(preview.cleanupCandidateCount, 1);
      expect(preview.retainedAttachmentCount, 2);
      expect((await ownerStore.loadMaterials()).single.files, target.files);
      for (final name in target.files) {
        expect(await File(ownerStore.fileAbsPath(name)).readAsBytes(), bytes);
      }

      await ownerStore.deleteMaterial(target.id);

      expect(await ownerStore.loadMaterials(), isEmpty);
      expect(await File(ownerStore.fileAbsPath(unique)).exists(), isFalse);
      for (final (account, name) in [
        (other, sharedWithOther),
        (removed, sharedWithRemoved),
      ]) {
        final retained = await kernel.zcStore(account);
        expect((await retained.loadMaterials()).single.files, [name]);
        expect(await File(retained.fileAbsPath(name)).readAsBytes(), bytes);
      }
    },
  );

  test(
    'attachment removal preserves the removed account ledger file',
    () async {
      await ownerStore.updateMaterialAttachments(target.id, removeIndex: 0);

      expect((await ownerStore.loadMaterials()).single.files, [
        sharedWithOther,
        unique,
      ]);
      final retained = await kernel.zcStore(removed);
      expect((await retained.loadMaterials()).single.files, [
        sharedWithRemoved,
      ]);
      expect(
        await File(retained.fileAbsPath(sharedWithRemoved)).readAsBytes(),
        bytes,
      );
    },
  );

  test('a corrupt closed peer ledger prevents attachment cleanup', () async {
    await ownerStore.saveMaterials([
      target.copyWith(files: [unique]),
    ]);
    final peer = await kernel.zcStore(removed);
    await peer.box.put('materials', '{malformed JSON');
    await reopenOwnerLedger();

    final preview = await kernel.previewZcMaterialDeletion(owner, target.id);
    expect(preview.cleanupCandidateCount, 0);
    expect(preview.unverifiedAttachmentCount, 1);

    final deleted = await ownerStore.deleteMaterial(target.id);

    expect(deleted.id, target.id);
    expect(await ownerStore.loadMaterials(), isEmpty);
    expect(await File(ownerStore.fileAbsPath(unique)).readAsBytes(), bytes);
  });

  test(
    'the same basename in a different directory does not prevent cleanup',
    () async {
      await ownerStore.saveMaterials([
        target.copyWith(files: [unique]),
      ]);
      final peerDir = await Directory(
        p.join(kernel.dataDir, 'independent-attachments'),
      ).create();
      final peer = await kernel.zcStore(other);
      await peer.box.put(zcFilesDirectoryKey, peerDir.path);
      await peer.saveMaterials([
        target.copyWith(id: 'independent', files: [unique]),
      ]);
      const peerBytes = [4, 5, 6];
      final peerFile = await File(
        peer.fileAbsPath(unique),
      ).writeAsBytes(peerBytes);
      await reopenOwnerLedger();

      final preview = await kernel.previewZcMaterialDeletion(owner, target.id);
      expect(preview.cleanupCandidateCount, 1);
      expect(preview.retainedAttachmentCount, 0);

      await ownerStore.deleteMaterial(target.id);

      expect(await ownerStore.loadMaterials(), isEmpty);
      expect(await File(ownerStore.fileAbsPath(unique)).exists(), isFalse);
      expect(await peerFile.readAsBytes(), peerBytes);
    },
  );

  test('external attachment directory defers unverified cleanup', () async {
    final externalDir = await Directory.systemTemp.createTemp(
      'sjx_zc_external_attachments_',
    );
    addTearDown(() => externalDir.delete(recursive: true));
    const files = [sharedWithOther, unique];
    await ownerStore.box.put(zcFilesDirectoryKey, externalDir.path);
    await ownerStore.saveMaterials([target.copyWith(files: files)]);
    final peer = await kernel.zcStore(other);
    await peer.box.put(zcFilesDirectoryKey, externalDir.path);
    for (final name in files) {
      await File(p.join(externalDir.path, name)).writeAsBytes(bytes);
    }
    await reopenOwnerLedger();

    final preview = await kernel.previewZcMaterialDeletion(owner, target.id);
    expect(preview.attachmentCount, 2);
    expect(preview.cleanupCandidateCount, 0);
    expect(preview.retainedAttachmentCount, 1);
    expect(preview.unverifiedAttachmentCount, 1);

    final deleted = await ownerStore.deleteMaterial(target.id);

    expect(deleted.id, target.id);
    expect(await ownerStore.loadMaterials(), isEmpty);
    for (final name in files) {
      expect(await File(p.join(externalDir.path, name)).readAsBytes(), bytes);
    }
  });
}
