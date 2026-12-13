import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/commands/chaoxing_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _course = ChaoxingCourse(
  courseId: 'sample-course', classId: 'sample-class', cpi: '', name: '示例课',
);
const _account = '2202500001';
const _accessNotice = '仅提供站方标记允许下载的文件；资料夹可进入查看。不会移动或删除课程资料。';

void main() {
  test('chaoxing materials shows the title and permission labels in human output', () async {
    const material = ChaoxingCourseMaterial(folderName: '第一章', rows: [
      ChaoxingMaterialRow(name: '课件', type: 'afolder', dataId: 'synthetic-folder'),
      ChaoxingMaterialRow(name: '未取得入口', type: 'afolder'),
      ChaoxingMaterialRow(
        name: '讲义.pdf', dataId: 'synthetic-file', downloadAllowed: true,
        size: '12 KB', creator: '示例作者', time: '示例日期',
      ),
      ChaoxingMaterialRow(name: '参考.pdf', dataId: 'synthetic-locked', size: '-'),
    ]);

    final data = jsonDecode(await _readMaterials(material, '--json'))['data'] as Map;
    expect(data['displayTitle'], '第一章');
    expect(data['accessNotice'], _accessNotice);
    expect(data.containsKey('emptyState'), isFalse);
    final rows = data['rows'] as List;
    expect(rows[0]['openAllowed'], isTrue);
    expect(rows[1]['openAllowed'], isFalse);
    expect(rows[1]['displaySubtitle'], '无法打开资料夹');
    expect(rows[1].containsKey('entryKey'), isFalse);
    expect(rows[2]['downloadAllowed'], isTrue);
    expect(rows[2]['displaySubtitle'], '12 KB · 示例作者 · 示例日期');
    expect(rows[3]['downloadAllowed'], isFalse);
    expect(rows[3]['displaySubtitle'], '不可下载');
    final folderKey = rows[0]['entryKey'];
    final fileKey = rows[2]['entryKey'];
    expect(folderKey, matches(RegExp(r'^cx-material:[a-f0-9]{64}$')));
    expect(fileKey, matches(RegExp(r'^cx-material:[a-f0-9]{64}$')));

    final human = await _readMaterials(material, '--human');
    expect(human.trim().split('\n'), [
      '第一章',
      '课件 · 可打开资料夹 · entryKey $folderKey',
      '未取得入口 · 无法打开资料夹',
      '讲义.pdf · 12 KB · 示例作者 · 示例日期 · 可下载 · entryKey $fileKey',
      '参考.pdf · 不可下载',
      _accessNotice,
    ]);
  });

  test('chaoxing materials shows the default title and empty directory message', () async {
    const empty = ChaoxingCourseMaterial();
    const message = '这个资料夹里没有可解析的条目。';

    final human = await _readMaterials(empty, '--human');
    expect(human.trim().split('\n'), ['课程资料', message, _accessNotice]);

    final data = jsonDecode(await _readMaterials(empty, '--json'))['data'] as Map;
    expect(data['displayTitle'], '课程资料');
    expect(data['rows'], isEmpty);
    expect(data['emptyState'], {'message': message});
  });

  test('chaoxing materials rejects a folder without an entry after reading only the root', () async {
    const folder = ChaoxingMaterialRow(name: '未取得入口', type: 'afolder');
    final repository = _MaterialsRepository(const ChaoxingCourseMaterial(rows: [folder]));

    final output = await _runMaterials(repository, [folder.name, '--json'],
      expectedCode: CliErrorCode.unavailable.exitCode);
    expect(jsonDecode(output)['error']['code'], 'unavailable');
    expect(repository.readFolders, [null]);
  });
}

Future<String> _readMaterials(ChaoxingCourseMaterial material, String format) =>
    _runMaterials(_MaterialsRepository(material), [format]);

Future<String> _runMaterials(
  _MaterialsRepository repository, List<String> args, {int expectedCode = 0,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli([
    'chaoxing', 'detail', _course.key, '--section', 'materials',
    '--live', '--account', _account, ...args,
  ], out: out, err: err, commands: [ChaoxingCommand()],
    openKernel: ({dataDir, account}) async => _MaterialsKernel(repository),
  );
  expect(code, expectedCode, reason: '$out\n$err');
  return out.toString();
}

class _MaterialsKernel implements AppKernel {
  _MaterialsKernel(this.repository);

  final ChaoxingRepository repository;

  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? _account;

  @override
  Future<Account?> savedAccount(String account) async => account == _account
      ? const Account(cardNumber: _account, password: '')
      : null;

  @override
  Future<ChaoxingRepository> chaoxingRepository({required String account}) async => repository;

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MaterialsRepository implements ChaoxingRepository {
  _MaterialsRepository(this.material);

  final ChaoxingCourseMaterial material;
  final readFolders = <ChaoxingMaterialRow?>[];

  @override
  Future<ChaoxingCourse> learningSpaceCourse(String key) async {
    expect(key, _course.key);
    return _course;
  }

  @override
  Future<ChaoxingCourseMaterial> courseMaterial(ChaoxingCourse course, {
    ChaoxingCourseMaterial? current,
    ChaoxingMaterialRow? folder,
  }) async {
    expect(course, same(_course));
    readFolders.add(folder);
    return material;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
