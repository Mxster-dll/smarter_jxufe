import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_auth_repository.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_terms_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/practice_curriculum_html_parser.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/practice_curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_terms.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

class _NoNetworkAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    throw StateError('cache-only lookup attempted HTTP');
  }

  @override
  void close({bool force = false}) {}
}

class _EmptyImsSessionStore implements ImsSessionStore {
  @override
  Future<String?> read(String account) async => null;

  @override
  Future<void> write(String account, String jsessionId) async {}

  @override
  Future<String?> migrateLegacy(String account) async => null;

  @override
  Future<void> forget(String account) async {}
}

void main() {
  late Directory dir;
  late Box<String> termsBox;
  late Box<String> practiceBox;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('curriculum_json_cache_');
    Hive.init(dir.path);
    termsBox = await Hive.openBox<String>('terms');
    practiceBox = await Hive.openBox<String>('practice');
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('侧表维持各自的前缀、JSON 格式与 Box 隔离', () async {
    final terms = CurriculumTerms(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      entries: const [CurriculumTermEntry(code: 'C1', name: '课程甲', semester: '第一学期')],
    );
    final practice = PracticeCurriculum(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      stages: const [PracticeStage(index: 1, code: 'P1', name: '实践甲', credit: 2)],
    );
    final termsLocal = CurriculumTermsLocalDataSource(termsBox);
    final practiceLocal = PracticeCurriculumLocalDataSource(practiceBox);

    await termsLocal.save(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      terms: terms,
    );
    await practiceLocal.save(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      curriculum: practice,
    );

    const base = '2025_示例学院_示例专业';
    expect(termsLocal.keyString(2025, '示例学院', '示例专业'), 'terms_$base');
    expect(practiceLocal.keyString(2025, '示例学院', '示例专业'), 'practice_$base');
    expect(jsonDecode(termsBox.get('terms_$base')!)['entries'], hasLength(1));
    expect(jsonDecode(practiceBox.get('practice_$base')!)['stages'], hasLength(1));
    expect(termsLocal.get(2025, '示例学院', '示例专业')?.entries.single.name, '课程甲');
    expect(practiceLocal.get(2025, '示例学院', '示例专业')?.stages.single.name, '实践甲');
    expect(termsBox.containsKey('practice_$base'), isFalse);
    expect(practiceBox.containsKey('terms_$base'), isFalse);
  });

  test('缺失或损坏缓存返回 null，clearAll 仍只清理当前 Box', () async {
    final termsLocal = CurriculumTermsLocalDataSource(termsBox);
    final practiceLocal = PracticeCurriculumLocalDataSource(practiceBox);
    expect(termsLocal.get(2025, '示例学院', '示例专业'), isNull);
    expect(practiceLocal.get(2025, '示例学院', '示例专业'), isNull);

    await termsBox.put('terms_2025_示例学院_示例专业', '{broken');
    await practiceBox.put('practice_2025_示例学院_示例专业', '[]');
    expect(termsLocal.get(2025, '示例学院', '示例专业'), isNull);
    expect(practiceLocal.get(2025, '示例学院', '示例专业'), isNull);

    await termsLocal.clearAll();
    expect(termsBox.isEmpty, isTrue);
    expect(practiceBox.isEmpty, isFalse);
  });

  test('GUI practice box cache is returned in cached mode without HTTP', () async {
    final local = PracticeCurriculumLocalDataSource(practiceBox);
    const cached = PracticeCurriculum(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      stages: [PracticeStage(index: 1, code: 'P1', name: '实践甲', credit: 2)],
    );
    await local.save(
      year: 2025,
      collegeName: '示例学院',
      majorName: '示例专业',
      curriculum: cached,
    );
    final adapter = _NoNetworkAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final session = ImsSession(
      account: '2202500001',
      dio: dio,
      store: _EmptyImsSessionStore(),
      resolveRedirect: () async => throw StateError('unexpected auth request'),
    );
    final repository = PracticeCurriculumRepository(
      localDataSource: local,
      remoteDataSource: PracticeCurriculumRemoteDataSource(dio),
      htmlParser: const PracticeCurriculumHtmlParser(),
      imsAuthRepo: ImsAuthRepository(session),
    );

    final result = await repository.getPracticeCurriculumIn(
      2025,
      College('college-id', '示例学院', 'C01'),
      Major(
        id: 'major-id',
        name: '示例专业',
        code: 'M01',
        year: 2025,
        collegeName: '示例学院',
      ),
      cacheOnly: true,
    );

    final loaded = result.fold(
      (_) => throw StateError('cache miss'),
      (value) => value,
    );
    expect(loaded.stages.single.name, '实践甲');
    expect(loaded.totalCredits, 2);
    expect(adapter.requests, 0);
    dio.close();
  });
}
