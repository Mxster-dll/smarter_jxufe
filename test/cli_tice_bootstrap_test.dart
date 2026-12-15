import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _studentId = '1900123';

void main() {
  for (final (args, expectedYear) in [
    (<String>[], 2023),
    (['--year', '2026'], 2026),
  ]) {
    test('fitness uses test year $expectedYear for args $args', () async {
      final fixture = await _FitnessFixture.open();
      final result = await fixture.run(args, cacheProfile: true);

      expect(result.code, 0, reason: '${result.envelope}');
      expect(result.envelope['data']['requestedYear'], expectedYear);
      expect(fixture.fitnessYears, [expectedYear]);
      expect(fixture.profileRequests, 0);
    });
  }

  for (final (args, expectedYear) in [
    (<String>[], 2023),
    (['overall'], 2023),
  ]) {
    test('fitness bootstraps verified identity for args $args', () async {
      final fixture = await _FitnessFixture.open(profileOwner: _account);
      final result = await fixture.run(args);

      expect(result.code, 0, reason: '${result.envelope}');
      expect(fixture.profileRequests, 1);
      expect(fixture.fitnessYears, [expectedYear]);
      final data = result.envelope['data'];
      if (args.isEmpty) {
        expect(data['requestedYear'], expectedYear);
        expect(data['yearReport']['actualTotal'], 85);
      } else {
        expect((data['years'] as List).map((year) => year['year']), [
          2019,
          2020,
          2021,
          2023,
        ]);
        expect(data['overall'], 85);
      }
    });
  }

  for (final owner in ['', '2202500002']) {
    test(
      'fitness cannot query a profile with unverified owner "$owner"',
      () async {
        final fixture = await _FitnessFixture.open(profileOwner: owner);
        final result = await fixture.run([]);

        expect(result.code, 6, reason: '${result.envelope}');
        expect(result.envelope['error']['code'], 'unavailable');
        expect(fixture.profileRequests, 1);
        expect(fixture.fitnessYears, isEmpty);
      },
    );
  }

  test('fitness skips bootstrap for an unknown explicit account', () async {
    final fixture = await _FitnessFixture.open(profileOwner: _account);
    final result = await fixture.run(['--account', '2202500002']);

    expect(result.code, 3, reason: '${result.envelope}');
    expect(result.envelope['error']['code'], 'not_logged_in');
    expect(fixture.profileRequests, 0);
    expect(fixture.fitnessYears, isEmpty);
  });

  test('cached fitness commands never bootstrap identity', () async {
    final fixture = await _FitnessFixture.open(profileOwner: _account);
    final actual = await fixture.run(['--cached']);
    final estimate = await fixture.run(['estimate', 'list', '--cached']);

    expect(actual.envelope['error']['code'], 'cache_miss');
    expect(estimate.envelope['error']['code'], 'unavailable');
    expect(fixture.profileRequests, 0);
    expect(fixture.fitnessYears, isEmpty);
  });

  test('fitness rejects a malformed explicit year before bootstrap', () async {
    final fixture = await _FitnessFixture.open(profileOwner: _account);
    final result = await fixture.run(['--year', 'invalid']);

    expect(result.envelope['error']['code'], 'usage');
    expect(fixture.profileRequests, 0);
    expect(fixture.fitnessYears, isEmpty);
  });
}

class _FitnessFixture {
  _FitnessFixture(this.directory, this.profileOwner);

  final Directory directory;
  final String? profileOwner;
  var profileRequests = 0;
  final fitnessYears = <int>[];

  static Future<_FitnessFixture> open({String? profileOwner}) async {
    final directory = await Directory.systemTemp.createTemp('sjxufe-fitness-');
    addTearDown(() => directory.delete(recursive: true));
    return _FitnessFixture(directory, profileOwner);
  }

  String _profileXml(String owner) =>
      '<data><yhxh>$owner</yhxh><bz>$_studentId</bz><rxnj>2019</rxnj><xz>5</xz></data>';

  Future<({int code, Map<String, dynamic> envelope})> run(
    List<String> args, {
    bool cacheProfile = false,
  }) async {
    final output = StringBuffer();
    final code = await HttpOverrides.runZoned(
      () => runCli(
        ['tice', ...args, '--json'],
        out: output,
        err: StringBuffer(),
        now: DateTime(2026, 12, 14),
        openKernel: ({dataDir, account}) async {
          final kernel = await AppKernel.open(dataDir: directory.path);
          await (await kernel.accountRepository()).saveAccount(
            const Account(cardNumber: _account, password: '', displayName: ''),
          );
          await kernel.setCurrentAccount(_account);
          final session = await kernel.imsSession(account: _account);
          await session.adopt('synthetic-fitness-session');
          session.dio.httpClientAdapter = _FixtureAdapter(_profileResponse);
          kernel.ticeDio.httpClientAdapter = _FixtureAdapter(_fitnessResponse);
          if (cacheProfile) {
            final box = await kernel.accountBox(
              'studentInfo',
              account: _account,
            );
            final profile = const StudentInfoXmlParser().parse(
              _profileXml(_account),
            );
            await StudentInfoLocalDataSource(box).saveStudentInfo(profile);
          }
          return kernel;
        },
      ),
      createHttpClient: (_) => fail('Unexpected live HTTP client'),
    );
    return (
      code: code,
      envelope: jsonDecode(output.toString()) as Map<String, dynamic>,
    );
  }

  String _profileResponse(RequestOptions request) {
    profileRequests++;
    expect(request.uri.path, '/STU_BaseInfoAction.do');
    return _profileXml(profileOwner ?? fail('Unexpected IMS identity request'));
  }

  String _fitnessResponse(RequestOptions request) {
    expect(request.uri.path, '/src/StuSpace/queryStuResult.php');
    expect(request.data['stuNum'], _studentId);
    final window = request.data['StartTestDate'] as String;
    final requestedYear = int.parse(window.substring(0, 4));
    fitnessYears.add(requestedYear);
    return jsonEncode({
      'result': 1,
      'data': {
        'stuInfo': {'stuNum': _studentId},
        'stuResult': [
          for (final year in {2019, 2020, 2021, 2023, requestedYear})
            {
              'year': year,
              'totalResult': {'totalScore': 85},
            },
        ],
      },
    });
  }
}

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);

  final String Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(respond(options), 200);

  @override
  void close({bool force = false}) {}
}
