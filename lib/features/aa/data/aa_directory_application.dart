/// Shared AA member-directory workflows used by both GUI and CLI.
library;

import 'package:smarter_jxufe/features/aa/data/aa_application.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_import.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_peer.dart';

typedef AaPeerLoader = Future<List<DzjPeer>> Function(DzjPeerDimension dimension);
typedef AaSelfInfoLoader = Future<AaSelfInfo> Function();

class AaSelfImportResult {
  const AaSelfImportResult({required this.self, required this.import});

  final AaSelfInfo self;
  final AaImportResult import;

  String get summary => self.name.isEmpty
      ? aaSelfNameMissingHint
      : aaSelfImportMessage(name: self.name, added: import.changed);
}

class AaRoommateDirectoryImport {
  const AaRoommateDirectoryImport({
    required this.hasRoommates,
    required this.result,
  });

  final bool hasRoommates;
  final AaRoommateImport? result;

  String get summary => hasRoommates ? result!.summary : '没有取到舍友名单';
}

/// One deep seam for AA's self-import, roommate-import and metadata-backfill flows.
///
/// It owns the ordering of remote reads, the GUI-shared domain rules and ledger
/// persistence. The caller supplies account-scoped adapters; it never handles
/// provider state or presentation concerns.
class AaDirectoryApplication {
  const AaDirectoryApplication({
    required this.ledger,
    required AaPeerLoader loadPeers,
    required AaSelfInfoLoader loadSelfInfo,
  }) : _loadPeers = loadPeers,
       _loadSelfInfo = loadSelfInfo;

  final AaApplication ledger;
  final AaPeerLoader _loadPeers;
  final AaSelfInfoLoader _loadSelfInfo;

  Future<AaSelfImportResult> addSelf() async {
    final self = await _loadSelfInfo();
    final existing = await ledger.store.loadMembers();
    final imported = aaImportMembers(
      existing: existing,
      people: [
        if (self.name.isNotEmpty)
          AaImportPerson(
            self.name,
            studentNo: self.studentNo,
            className: self.className,
          ),
      ],
    );
    if (imported.changed) await ledger.replaceMembers(imported.members);
    return AaSelfImportResult(self: self, import: imported);
  }

  Future<AaRoommateDirectoryImport> importRoommates() async {
    final roommates = await _loadPeers(aaRoommateDimension);
    final self = await _loadSelfInfo();
    if (roommates.isEmpty) {
      return const AaRoommateDirectoryImport(
        hasRoommates: false,
        result: null,
      );
    }
    final imported = aaImportRoommates(
      existing: await ledger.store.loadMembers(),
      selfName: self.name,
      selfStudentNo: self.studentNo,
      selfClassName: self.className,
      roommates: [for (final peer in roommates) AaImportPerson.fromPeer(peer)],
    );
    if (imported.changed) await ledger.replaceMembers(imported.members);
    return AaRoommateDirectoryImport(hasRoommates: true, result: imported);
  }

  Future<AaBackfillResult> backfill() async {
    final roommates = await _loadPeers(aaRoommateDimension);
    var classmates = const <DzjPeer>[];
    try {
      classmates = await _loadPeers(aaClassDimension);
    } catch (_) {
      // The roommate query supplies student numbers; class lookup is best-effort.
    }
    final self = await _loadSelfInfo();
    final people = <AaImportPerson>[
      for (final peer in roommates) AaImportPerson.fromPeer(peer),
      for (final peer in classmates) AaImportPerson.fromPeer(peer),
      if (self.name.isNotEmpty)
        AaImportPerson(
          self.name,
          studentNo: self.studentNo,
          className: self.className,
        ),
    ];
    final result = aaBackfillMembers(
      existing: await ledger.store.loadMembers(),
      people: people,
    );
    if (result.changed) await ledger.replaceMembers(result.members);
    return result;
  }
}
