import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_file_input.dart';

void main() {
  late Directory directory;
  late String filePath;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cdp_file_input_');
    filePath = '${directory.path}${Platform.pathSeparator}fixture.txt';
    await File(filePath).writeAsString('synthetic fixture');
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('uploads only one enabled native file input and never returns paths', () async {
    final calls = <({String method, Map<String, Object?> params})>[];
    final result = await setCdpPageFileInputFiles(
      currentDocument: () async => _document,
      selector: 'input.attach',
      files: [filePath],
      send: (method, params) async {
        calls.add((method: method, params: params));
        return switch (method) {
          'DOM.getDocument' => {'root': {'nodeId': 1}},
          'DOM.querySelectorAll' => {'nodeIds': [2]},
          'DOM.describeNode' => {
            'node': {
              'nodeName': 'INPUT',
              'nodeType': 1,
              'attributes': ['type', 'file', 'multiple', ''],
            },
          },
          _ => <String, Object?>{},
        };
      },
    );

    expect(result, {'ok': true, 'fileCount': 1});
    expect(jsonEncode(result), isNot(contains(filePath)));
    final upload = calls.singleWhere((call) => call.method == 'Page.setFileInputFiles');
    expect(upload.params['nodeId'], 2);
    expect(upload.params['files'], [File(filePath).absolute.path]);
  });

  test('rejects invalid selectors, missing files and non-file inputs before upload', () async {
    var uploadCalls = 0;
    Future<Map<String, Object?>> run({required String selector, required List<String> files}) =>
        setCdpPageFileInputFiles(
          currentDocument: () async => _document,
          selector: selector,
          files: files,
          send: (method, params) async {
            if (method == 'Page.setFileInputFiles') uploadCalls++;
            return switch (method) {
              'DOM.getDocument' => {'root': {'nodeId': 1}},
              'DOM.querySelectorAll' => {'nodeIds': [2]},
              'DOM.describeNode' => {
                'node': {
                  'nodeName': 'INPUT',
                  'nodeType': 1,
                  'attributes': ['type', 'text'],
                },
              },
              _ => <String, Object?>{},
            };
          },
        );

    await expectLater(run(selector: ' ', files: [filePath]), throwsFormatException);
    await expectLater(run(selector: 'input.file', files: ['$filePath.missing']), throwsFormatException);
    await expectLater(run(selector: 'input.file', files: [filePath]), throwsFormatException);
    expect(uploadCalls, 0);
  });

  test('requires a unique enabled input and multiple attribute for multiple files', () async {
    Future<void> verify({required List<int> nodeIds, required List<String> attributes}) async {
      await expectLater(
        setCdpPageFileInputFiles(
          currentDocument: () async => _document,
          selector: 'input.file',
          files: [filePath, filePath],
          send: (method, params) async => switch (method) {
            'DOM.getDocument' => {'root': {'nodeId': 1}},
            'DOM.querySelectorAll' => {'nodeIds': nodeIds},
            'DOM.describeNode' => {
              'node': {'nodeName': 'INPUT', 'nodeType': 1, 'attributes': attributes},
            },
            _ => <String, Object?>{},
          },
        ),
        throwsFormatException,
      );
    }

    await verify(nodeIds: [2, 3], attributes: ['type', 'file', 'multiple', '']);
    await verify(nodeIds: [2], attributes: ['type', 'file']);
    await verify(nodeIds: [2], attributes: ['type', 'file', 'disabled', '']);
  });

  test('aborts when the main document changes before setting files', () async {
    var documentReads = 0;
    var uploadCalls = 0;
    await expectLater(
      setCdpPageFileInputFiles(
        currentDocument: () async => ++documentReads < 2
            ? _document
            : (frameId: 'main', loaderId: 'loader-2', url: 'https://example.test/new'),
        selector: 'input.file',
        files: [filePath],
        send: (method, params) async {
          if (method == 'Page.setFileInputFiles') uploadCalls++;
          return switch (method) {
            'DOM.getDocument' => {'root': {'nodeId': 1}},
            'DOM.querySelectorAll' => {'nodeIds': [2]},
            'DOM.describeNode' => {
              'node': {'nodeName': 'INPUT', 'nodeType': 1, 'attributes': ['type', 'file']},
            },
            _ => <String, Object?>{},
          };
        },
      ),
      throwsStateError,
    );
    expect(uploadCalls, 0);
  });
}

const CdpPageDocument _document = (
  frameId: 'main',
  loaderId: 'loader-1',
  url: 'https://example.test/page',
);
