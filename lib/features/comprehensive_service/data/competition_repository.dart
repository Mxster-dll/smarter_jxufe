import 'package:dio/dio.dart';

import 'package:smarter_jxufe/features/comprehensive_service/data/anti_corruption/competition_parser.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/competition_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/competition.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_auth_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';

final _certificatePath = RegExp(
  r'^/upload/base/indexdownload/[a-z0-9_-]+\.(?:jpe?g|png)$',
  caseSensitive: false,
);

/// Only canonical SSP certificate links can be passed to the system browser.
/// Check the raw path before URI normalization can remove traversal segments.
Uri? competitionCertificateUri(String link) {
  final origin = Uri.parse(CompetitionRemoteDataSource.sspOrigin);
  final secureOrigin = origin.replace(scheme: 'https');
  for (final base in [origin, secureOrigin]) {
    final prefix = base.toString();
    if (!link.startsWith('$prefix/')) continue;
    final path = link.substring(prefix.length);
    return _certificatePath.stringMatch(path) == path ? base.resolve(path) : null;
  }
  return _certificatePath.stringMatch(link) == link ? origin.resolve(link) : null;
}

/// 第二课堂「学科竞赛」业务仓库。
///
/// 组合 [SspAuthRepository]（综合管理平台会话）与 [CompetitionRemoteDataSource]：
/// - 首次进入自动换取并持久化 JSESSIONID（与第二课堂学分 / 志愿时长同一套会话）；
/// - 会话过期只重试读取；上传、申报和删除不重发；
/// - 反复过期向上抛出明确错误。
///
/// 每次调用都独立走一遍「取会话 → 请求 → 失败刷新重试」，所以列表翻页 / 搜索之间不会
/// 互相影响（浏览器靠 Cookie 保持筛选条件，客户端靠每次重复带筛选参数，见
/// `competitionPageRequestParams`）。
class CompetitionRepository {
  final SspAuthRepository _sspAuthRepository;
  final CompetitionRemoteDataSource _remote;
  final Future<String?> Function(String account) _readStudentNumber;

  CompetitionRepository({
    required SspAuthRepository sspAuthRepository,
    required CompetitionRemoteDataSource remoteDataSource,
    required Future<String?> Function(String account) readStudentNumber,
  }) : _sspAuthRepository = sspAuthRepository,
       _remote = remoteDataSource,
       _readStudentNumber = readStudentNumber;

  /// 我的申请列表。
  Future<CompetitionPage<CompetitionApply>> fetchApplyList(
    String account, {
    int page = 1,
    String year = '',
    String gameName = '',
  }) => _withSession(
    account,
    (sessionId) => _remote.fetchApplyList(
      sessionId: sessionId,
      page: page,
      year: year,
      gameName: gameName,
    ),
  );

  /// 竞赛公示列表（全校，可按学号 / 姓名 / 班级搜索）。
  Future<CompetitionPage<CompetitionPublicity>> fetchPublicityList(
    String account, {
    int page = 1,
    String studentId = '',
    String name = '',
    String className = '',
  }) => _withSession(
    account,
    (sessionId) => _remote.fetchPublicityList(
      sessionId: sessionId,
      page: page,
      studentId: studentId,
      name: name,
      className: className,
    ),
  );

  /// 比赛目录（选比赛用）。
  Future<CompetitionPage<CompetitionGame>> fetchGames(
    String account, {
    int page = 1,
    String year = '',
    String gameName = '',
  }) => _withSession(
    account,
    (sessionId) => _remote.fetchGames(
      sessionId: sessionId,
      page: page,
      year: year,
      gameName: gameName,
    ),
  );

  /// 学生检索（团队申请加成员）。
  Future<CompetitionPage<CompetitionStudent>> fetchStudents(
    String account, {
    int page = 1,
    String name = '',
    String studentId = '',
  }) => _withSession(
    account,
    (sessionId) => _remote.fetchStudents(
      sessionId: sessionId,
      page: page,
      name: name,
      studentId: studentId,
    ),
  );

  /// 某比赛的奖项（`getCredit.do`）。
  Future<List<CompetitionAward>> fetchAwards(
    String account, {
    required int gameId,
  }) => _withSession(
    account,
    (sessionId) => _remote.fetchAwards(sessionId: sessionId, gameId: gameId),
  );

  /// 申请详情。
  Future<CompetitionDetail> fetchApplyDetail(
    String account, {
    required int id,
    CompetitionType type = CompetitionType.individual,
  }) => _withSession(
    account,
    (sessionId) =>
        _remote.fetchApplyDetail(sessionId: sessionId, id: id, type: type),
  );

  /// 一条记录的加分信息（申报奖项 / 最终奖项 / 个人得分 / 该赛别分值表）。
  Future<CompetitionApplyAward> fetchApplyAward(
    String account, {
    required int id,
    CompetitionType type = CompetitionType.individual,
  }) => _withSession(
    account,
    (sessionId) =>
        _remote.fetchApplyAward(sessionId: sessionId, id: id, type: type),
  );

  /// 公示详情。
  Future<CompetitionDetail> fetchPublicityDetail(
    String account, {
    required int id,
    CompetitionType type = CompetitionType.individual,
  }) => _withSession(
    account,
    (sessionId) =>
        _remote.fetchPublicityDetail(sessionId: sessionId, id: id, type: type),
  );

  /// 公示列表没有等级列；公示卡与 CLI 都按该行详情计算。
  Future<CompetitionAwardLevel> fetchPublicityAward(
    String account, {
    required int id,
    required CompetitionType type,
  }) async => competitionAwardLevelOf(
    await fetchPublicityDetail(account, id: id, type: type),
  );

  /// Resolve the logged-in applicant through the same directory used by both frontends.
  Future<CompetitionStudent> fetchApplicant(String account) async {
    final number = await _readStudentNumber(account);
    if (number == null || number.isEmpty) {
      throw const CompetitionApplyPreflightException('读不到本人学籍学号，请先加载「我的」学籍信息。');
    }
    return _findExactStudent(account, number);
  }

  Future<CompetitionStudent> _findExactStudent(String account, String number) async {
    final page = await fetchStudents(account, studentId: number);
    final matches = page.items.where((row) => row.studentId == number);
    if (page.hasNext || matches.length != 1 || matches.single.rowId <= 0) {
      throw const CompetitionApplyPreflightException('无法在平台成员目录唯一确认所选学号。');
    }
    return matches.single;
  }

  /// Run the same preflight as submission, without sending any business writes.
  Future<CompetitionAward> previewApply(
    String account, {
    required CompetitionGame game,
    required String awardName,
    required CompetitionType type,
    List<String> memberStudentIds = const [],
    required List<CompetitionAttachment> attachments,
  }) async => (await _prepareApply(account, game: game, awardName: awardName,
    type: type, memberStudentIds: memberStudentIds, images: attachments,
  )).award;

  Future<({
    CompetitionAward award,
    CompetitionStudent? applicant,
    List<String> memberIds,
    Map<int, CompetitionApply> before,
  })> _prepareApply(
    String account, {
    required CompetitionGame game,
    required String awardName,
    required CompetitionType type,
    required List<String> memberStudentIds,
    required List<CompetitionAttachment> images,
  }) async {
    if (account.isEmpty || game.id <= 0 || game.year.trim().isEmpty ||
        game.name.trim().isEmpty || awardName.trim().isEmpty) {
      throw const CompetitionApplyInputException('请选择比赛和奖项。');
    }
    if (images.isEmpty || images.length > competitionMaxAttachments || images.any(
      (image) => image.sizeInBytes > competitionMaxAttachmentBytes || image.uploadMimeType == null,
    )) {
      throw const CompetitionApplyInputException('请提供 1–10 张 JPG/JPEG/PNG 证书图片，每张不超过 3 MiB。');
    }
    final numbers = memberStudentIds.map((id) => id.trim()).toList(growable: false);
    if (type == CompetitionType.individual && numbers.isNotEmpty ||
        type == CompetitionType.team && (numbers.length < competitionMinTeamMembers ||
          numbers.any((id) => id.isEmpty) || numbers.toSet().length != numbers.length)) {
      throw const CompetitionApplyInputException('个人申请不能有团队成员；团队申请至少要有两名不同成员。');
    }
    final awards = await fetchAwards(account, gameId: game.id);
    final matches = awards.where((award) => award.gameId == game.id && award.name == awardName);
    if (matches.length != 1) {
      throw const CompetitionApplyPreflightException('该比赛未找到唯一对应的可选奖项，未提交。');
    }
    final memberIds = <String>[];
    CompetitionStudent? applicant;
    if (type == CompetitionType.team) {
      applicant = await fetchApplicant(account);
      if (!numbers.contains(applicant.studentId)) {
        throw const CompetitionApplyInputException('团队成员必须包含申请人本人。');
      }
      for (final number in numbers) {
        final member = number == applicant.studentId ? applicant : await _findExactStudent(account, number);
        if (memberIds.contains(member.teamValue)) {
          throw const CompetitionApplyPreflightException('团队成员的内部 ID 重复，未提交。');
        }
        memberIds.add(member.teamValue);
      }
    }
    final Map<int, CompetitionApply> before;
    try {
      before = await _applySnapshot(account, game.year, game.name);
    } on CompetitionDeleteTargetException {
      throw const CompetitionApplyPreflightException('无法确认当前本人申请列表，未提交。');
    }
    return (award: matches.single, applicant: applicant, memberIds: memberIds, before: before);
  }

  /// Validate before uploading and confirm a new personal application by read-back.
  /// A successful add.do response is not evidence that an application was saved.
  Future<CompetitionApply> submitApplyChecked(
    String account, {
    required CompetitionGame game,
    required String awardName,
    required CompetitionType type,
    List<String> memberStudentIds = const [],
    required List<CompetitionAttachment> attachments,
    void Function()? beforeSend,
  }) async {
    final images = List<CompetitionAttachment>.of(attachments);
    final (:award, :applicant, :memberIds, :before) = await _prepareApply(
      account, game: game, awardName: awardName, type: type,
      memberStudentIds: memberStudentIds, images: images,
    );
    final remark = award.remarkFor(game);
    final sessionId = await _sspAuthRepository.getSessionId(account);
    final attachmentIds = <int>[];
    for (final image in images) {
      beforeSend?.call();
      final attachmentId = await _remote.uploadAttachment(
        sessionId: sessionId,
        attachment: CompetitionAttachment(
          fileName: image.fileName, bytes: image.bytes, mimeType: image.uploadMimeType,
        ),
      );
      if (attachmentId <= 0 || attachmentIds.contains(attachmentId)) {
        throw const SspApiException('证书上传回执无效，未发送申请。');
      }
      attachmentIds.add(attachmentId);
    }
    beforeSend?.call();
    try {
      await _remote.submitApply(sessionId: sessionId, gameId: game.id,
        remark: remark, type: type, memberIds: memberIds, attachmentIds: attachmentIds,
      );
    } on DioException {
      // The remote write may still have committed; verify without replaying it.
    } on SspSessionExpiredException {
      // Only the reads below may refresh and retry.
    } on SspApiException {
      // An unsuccessful or malformed receipt is not proof either way.
    }
    const unknown = CompetitionApplyOutcomeUnknownException();
    try {
      final after = await _applySnapshot(account, game.year, game.name);
      if (after.length != before.length + 1 || before.keys.any((id) => !after.containsKey(id))) {
        throw unknown;
      }
      final added = after.values.singleWhere((row) => !before.containsKey(row.id));
      if (added.gameName != game.name || added.type != type ||
          (applicant != null && added.studentId != applicant.studentId)) {
        throw unknown;
      }
      final award = await fetchApplyAward(account, id: added.id, type: type);
      final expected = CompetitionAwardLevel.parse(remark);
      if (expected.isEmpty || award.submitted != expected) {
        throw unknown;
      }
      return added;
    } on DioException {
      throw unknown;
    } on SspSessionExpiredException {
      throw unknown;
    } on SspApiException {
      throw unknown;
    }
  }

  /// 只读核对删除目标，不发送删除请求。
  Future<CompetitionApply> previewDeleteApply(
    String account, {
    required int id,
    required String year,
    required String gameName,
  }) async {
    final snapshot = await _checkedDeleteSnapshot(account, id, year.trim(), gameName.trim());
    return snapshot[id]!;
  }

  /// 删除本人申请。仅当完整的前后列表恰好相差目标记录时才确认成功。
  Future<void> deleteApplyChecked(
    String account, {
    required int id,
    required String year,
    required String gameName,
    void Function()? beforeSend,
  }) async {
    final expectedYear = year.trim();
    final expectedName = gameName.trim();
    final before = await _checkedDeleteSnapshot(account, id, expectedYear, expectedName);

    final sessionId = await _sspAuthRepository.getSessionId(account);
    beforeSend?.call();
    try {
      await _remote.deleteApplies(sessionId: sessionId, ids: [id]);
    } on DioException {
      // The request may have been applied even if the response was lost.
    } on SspSessionExpiredException {
      // Only the read below may refresh and retry, not the mutation.
    } on SspApiException {
      // A missing or unsuccessful receipt is not proof of server state.
    }

    Map<int, CompetitionApply> after;
    try {
      after = await _applySnapshot(account, expectedYear, expectedName);
    } on DioException {
      throw const CompetitionDeleteOutcomeUnknownException();
    } on SspApiException {
      throw const CompetitionDeleteOutcomeUnknownException();
    } on SspSessionExpiredException {
      throw const CompetitionDeleteOutcomeUnknownException();
    }
    if (after.containsKey(id) ||
        after.length != before.length - 1 ||
        after.keys.any((key) => !before.containsKey(key))) {
      throw const CompetitionDeleteOutcomeUnknownException();
    }
  }

  Future<Map<int, CompetitionApply>> _checkedDeleteSnapshot(
    String account, int id, String year, String gameName,
  ) async {
    if (account.isEmpty || id <= 0 || year.isEmpty || gameName.isEmpty) {
      throw const CompetitionDeleteTargetException();
    }
    final snapshot = await _applySnapshot(account, year, gameName);
    if (snapshot[id]?.gameName != gameName) {
      throw const CompetitionDeleteTargetException();
    }
    return snapshot;
  }

  Future<Map<int, CompetitionApply>> _applySnapshot(
    String account, String year, String gameName,
  ) => _withSession(account, (sessionId) async {
    final items = <int, CompetitionApply>{};
    int? total;
    int? pageSize;
    var pages = 1;
    for (var page = 1; page <= pages; page++) {
      final batch = await _remote.fetchApplyPageForWrite(
        sessionId: sessionId, page: page, year: year, gameName: gameName,
      );
      total ??= batch.total;
      pageSize ??= batch.pageSize;
      pages = batch.total == 0 ? 1 : (batch.total - 1) ~/ batch.pageSize + 1;
      if (batch.total != total || batch.pageSize != pageSize || pages > 20) {
        throw const CompetitionDeleteTargetException();
      }
      for (final row in batch.items) {
        if (row.id <= 0 || row.year != year ||
            !row.gameName.contains(gameName) || items.containsKey(row.id)) {
          throw const CompetitionDeleteTargetException();
        }
        items[row.id] = row;
      }
    }
    if (items.length != total) throw const CompetitionDeleteTargetException();
    return items;
  });

  /// 取会话 → 执行 → 会话过期则刷新后重试一次。
  Future<T> _withSession<T>(
    String account,
    Future<T> Function(String sessionId) run,
  ) async {
    final sessionId = await _sspAuthRepository.getSessionId(account);
    try {
      return await run(sessionId);
    } on SspSessionExpiredException {
      final fresh = await _sspAuthRepository.refreshSessionId(account);
      try {
        return await run(fresh);
      } on SspSessionExpiredException {
        throw SspApiException('综合管理平台会话刷新失败，请稍后重试');
      }
    }
  }
}
