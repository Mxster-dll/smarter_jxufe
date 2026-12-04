import 'package:dartz/dartz.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/exception/sync_failure.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_auth_repository.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

class StudentInfoAccountMismatch extends Failure {
  static const description = '学籍数据与所选账号不符。';

  const StudentInfoAccountMismatch() : super(description);
}

class StudentInfoRepository {
  final String _account;
  final StudentInfoLocalDataSource _localDataSource;
  final StudentInfoRemoteDataSource _remoteDataSource;
  final StudentInfoXmlParser _xmlParser;
  final ImsAuthRepository _imsAuthRepo;

  StudentInfoRepository({
    required String account,
    required StudentInfoLocalDataSource localDataSource,
    required StudentInfoRemoteDataSource remoteDataSource,
    required StudentInfoXmlParser xmlParser,
    required ImsAuthRepository imsAuthRepo,
  }) : _account = account.trim(),
       _localDataSource = localDataSource,
       _remoteDataSource = remoteDataSource,
       _xmlParser = xmlParser,
       _imsAuthRepo = imsAuthRepo;

  /// 获取缓存的用户信息，无缓存时返回 null。
  Either<Failure, StudentInfo?> getCachedStudentInfo() {
    try {
      final info = _localDataSource.getStudentInfo();
      if (info != null && _belongsToAnotherAccount(info)) {
        return const Left(StudentInfoAccountMismatch());
      }
      return Right(info);
    } catch (e) {
      return Left(CacheFailure('读取学生信息缓存失败: $e'));
    }
  }

  bool _belongsToAnotherAccount(StudentInfo info) {
    final owner = info.userId.trim();
    // Older records can omit the owner; an explicit mismatch is never usable.
    return owner.isNotEmpty && owner != _account;
  }

  /// 从教务系统远程获取学生信息并缓存到本地。
  /// 最多尝试 2 次（首次 + 1 次重试）。
  Future<Either<Failure, StudentInfo>> _fetchAndSaveStudentInfo({
    bool requireVerifiedOwner = false,
    bool Function()? shouldApply,
  }) async {
    const maxAttempts = 2;
    Object? lastError;

    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      if (shouldApply?.call() == false) return const Left(UnknownFailure());
      try {
        final jsessionResult = await _imsAuthRepo.getJsessionId();
        if (jsessionResult.isLeft()) {
          return Left(
            jsessionResult.swap().getOrElse(() => UnknownFailure('??')),
          );
        }
        final jsessionId = jsessionResult.getOrElse(() => '');
        if (jsessionId == null || jsessionId.isEmpty) {
          return Left(UnknownFailure('JSESSIONID 为空'));
        }

        final xml = await _remoteDataSource.fetchStudentInfoXml(
          jsessionId: jsessionId,
        );
        final info = _xmlParser.parse(xml);
        if (_belongsToAnotherAccount(info) ||
            (requireVerifiedOwner && info.userId.trim().isEmpty)) {
          return const Left(StudentInfoAccountMismatch());
        }
        if (shouldApply?.call() == false) return const Left(UnknownFailure());
        await _localDataSource.saveStudentInfo(info);
        return Right(info);
      } catch (e) {
        lastError = e;
        if (attempt < maxAttempts) {
          // 短暂等待后重试
          await Future.delayed(const Duration(milliseconds: 500));
        }
      }
    }

    return Left(SyncFailure('获取学生信息失败: $lastError'));
  }

  /// For account writes, require positive ownership; never cache an unverified response.
  Future<Either<Failure, StudentInfo>> refreshVerifiedStudentInfo({
    bool Function()? shouldApply,
  }) => _fetchAndSaveStudentInfo(
    requireVerifiedOwner: true,
    shouldApply: shouldApply,
  );

  /// 获取学生信息：优先返回缓存，若 [forceRefresh] 为 true 或缓存为空则从远程拉取。
  Future<Either<Failure, StudentInfo>> getStudentInfo({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = getCachedStudentInfo().fold((_) => null, (value) => value);
      if (cached != null) return Right(cached);
    }

    return _fetchAndSaveStudentInfo();
  }

  /// 清除本地缓存。
  Future<Either<Failure, void>> clearCache() async {
    try {
      await _localDataSource.clear();
      return const Right(null);
    } catch (e) {
      return Left(CacheFailure('清除学生信息缓存失败: $e'));
    }
  }
}
