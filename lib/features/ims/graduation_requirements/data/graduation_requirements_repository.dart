import 'dart:convert';

import 'package:dartz/dartz.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/exception/sync_failure.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_auth_repository.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/anti_corruption/graduation_requirements_html_parser.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/datasources/graduation_requirements_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/graduation_requirement.dart';

class GraduationRequirementsRepository {
  static const _snapshotKey = 'requirements';
  final GraduationRequirementsRemoteDataSource _remoteDataSource;
  final GraduationRequirementsHtmlParser _htmlParser;
  final ImsAuthRepository _imsAuthRepo;
  final Future<Box<String>> Function() _openCache;

  GraduationRequirementsRepository({
    required GraduationRequirementsRemoteDataSource remoteDataSource,
    required GraduationRequirementsHtmlParser htmlParser,
    required ImsAuthRepository imsAuthRepo,
    required Future<Box<String>> Function() openCache,
  }) : _remoteDataSource = remoteDataSource,
       _htmlParser = htmlParser,
       _imsAuthRepo = imsAuthRepo,
       _openCache = openCache;

  /// 在线取教务要求表并刷新快照；严格离线时只读上次成功快照。
  Future<Either<Failure, List<GraduationRequirement>>>
  getGraduationRequirements({bool cacheOnly = false}) async {
    if (cacheOnly) return Right(await _readSnapshot());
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

      final html = await _remoteDataSource.fetchGraduationRequirementsHtml(
        jsessionId: jsessionId,
      );

      final requirements = _htmlParser.parseHtml(html);
      await _saveSnapshot(requirements);
      return Right(requirements);
    } catch (e) {
      return Left(SyncFailure('获取毕业学分要求失败: $e'));
    }
  }

  Future<List<GraduationRequirement>> _readSnapshot() async {
    try {
      final raw = (await _openCache()).get(_snapshotKey);
      if (raw == null) return const [];
      return (jsonDecode(raw) as List).map(GraduationRequirement.fromJson).toList();
    } catch (_) {
      appLog('[graduation_credits] 本地要求表快照不可读');
      return const [];
    }
  }

  Future<void> _saveSnapshot(List<GraduationRequirement> requirements) async {
    try {
      final rows = [for (final requirement in requirements) requirement.toJson()];
      // 全表有效才替换旧快照，避免部分要求缺失却算出一个总缺口。
      rows.forEach(GraduationRequirement.fromJson);
      await (await _openCache()).put(_snapshotKey, jsonEncode(rows));
    } catch (_) {
      appLog('[graduation_credits] 未能保存要求表快照');
    }
  }
}
