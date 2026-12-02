import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/college/data/college_repository.dart';
import 'package:smarter_jxufe/features/college/data/providers/college_repository_provider.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/my_plan_lookup.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/curriculum_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/my_curriculum_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/major/data/major_repository.dart';
import 'package:smarter_jxufe/features/major/data/providers/major_repository_provider.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

final _college = College('c1', '示例学院', 'c1');
final _major = _makeMajor('m1', '示例专业');

Major _makeMajor(String id, String name) => Major(
  id: id,
  name: name,
  code: id,
  year: 2023,
  collegeName: _college.name,
);

StudentInfo _student(String year) => const StudentInfoXmlParser().parse(
  '<data><rxnj>$year</rxnj><yxb>${_college.name}</yxb>'
  '<zymc>${_major.name}</zymc></data>',
);

class _StudentRepo extends Fake implements StudentInfoRepository {
  StudentInfo? cached;

  @override
  Either<Failure, StudentInfo?> getCachedStudentInfo() => Right(cached);
}

class _CollegeRepo extends Fake implements CollegeRepository {
  @override
  Future<Either<Failure, List<College>>> getAllCollege({
    bool forceRefresh = false,
    bool cacheOnly = false,
  }) async => Right([_college]);
}

class _MajorRepo extends Fake implements MajorRepository {
  @override
  Future<Either<Failure, List<Major>>> getAllMajorIn(
    College college, {
    required int year, bool forceRefresh = false, bool cacheOnly = false,
  }
  ) async => Right([_major]);
}

class _CurriculumRepo extends Fake implements CurriculumRepository {
  int reads = 0;

  @override
  Future<Either<Failure, Curriculum>> getCurriculumIn(
    int year, College college, Major major, {
    bool forceRefresh = false, bool cacheOnly = false,
  }
  ) async {
    reads++;
    expect(year, 2023);
    expect(college, same(_college));
    expect(major, same(_major));
    expect(forceRefresh, isFalse);
    return const Left(NetworkFailure());
  }
}

void main() {
  test('exact names, first matching college and major, normalized cohort', () async {
    final key = await resolveMyPlanKey(
      _student(' 2023 '),
      loadColleges: () async => Right([
        College('near', '示例学院分院', 'near'),
        _college,
        College('later', _college.name, 'later'),
      ]),
      loadMajors: (college, year) async {
        expect(college, same(_college));
        expect(year, 2023);
        return Right([
          _makeMajor('near', '示例专业方向'),
          _major,
          _makeMajor('later', _major.name),
        ]);
      },
    );
    expect(key?.year, 2023);
    expect(key?.college, same(_college));
    expect(key?.major, same(_major));
  });

  test('missing student or cohort does not load either directory', () async {
    for (final student in [null, _student('未知')]) {
      expect(await resolveMyPlanKey(
        student,
        loadColleges: () async => fail('should not load colleges'),
        loadMajors: (_, _) async => fail('should not load majors'),
      ), isNull);
    }
  });

  test('missing or failed college directory does not load majors', () async {
    for (final result in <Either<Failure, List<College>>>[
      Right([College('near', '示例学院分院', 'near')]),
      const Left(NetworkFailure()),
    ]) {
      expect(await resolveMyPlanKey(
        _student('2023'),
        loadColleges: () async => result,
        loadMajors: (_, _) async => fail('should not load majors'),
      ), isNull);
    }
  });

  test('refresh rereads student cache and distinguishes lookup from fetch failure', () async {
    final students = _StudentRepo();
    final curricula = _CurriculumRepo();
    final query = FutureProvider(loadMyCurriculum);
    final container = ProviderContainer(overrides: [
      studentInfoRepositoryProvider.overrideWith((ref) async => students),
      collegeRepositoryProvider.overrideWith((ref) async => _CollegeRepo()),
      majorRepositoryProvider.overrideWith((ref) async => _MajorRepo()),
      curriculumRepositoryProvider.overrideWith((ref) async => curricula),
    ]);
    addTearDown(container.dispose);

    expect(await container.read(myStudentInfoProvider.future), isNull);
    expect(await container.read(query.future), isNull);
    expect(curricula.reads, 0);

    students.cached = _student('2023');
    container.invalidate(query);
    final result = await container.read(query.future);
    expect(result, const Left<Failure, Curriculum>(NetworkFailure()));
    expect(curricula.reads, 1);
  });
}
