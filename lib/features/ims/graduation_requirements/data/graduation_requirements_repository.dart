import 'dart:convert';

import 'package:hive/hive.dart';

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
  Future<List<GraduationRequirement>> getGraduationRequirements({
    bool cacheOnly = false,
  }) async {
    if (cacheOnly) return _readSnapshot();
    try {
      final jsessionResult = await _imsAuthRepo.getJsessionId();
      final jsessionId = jsessionResult.getOrElse(() => '');
      if (jsessionId == null || jsessionId.isEmpty) {
        throw const GraduationRequirementsReadException.fetchFailed();
      }

      final html = await _remoteDataSource.fetchGraduationRequirementsHtml(
        jsessionId: jsessionId,
      );

      final requirements = _htmlParser.parseHtml(html);
      await _saveSnapshot(requirements);
      return requirements;
    } catch (_) {
      throw const GraduationRequirementsReadException.fetchFailed();
    }
  }

  Future<List<GraduationRequirement>> _readSnapshot() async {
    final String? raw;
    try {
      raw = (await _openCache()).get(_snapshotKey);
    } catch (_) {
      throw const GraduationRequirementsReadException.cacheUnreadable();
    }
    if (raw == null) throw const GraduationRequirementsReadException.cacheMiss();
    try {
      return (jsonDecode(raw) as List).map(GraduationRequirement.fromJson).toList();
    } catch (_) {
      throw const GraduationRequirementsReadException.cacheUnreadable();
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
