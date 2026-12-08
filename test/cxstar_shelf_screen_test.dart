import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_bookshelf.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/providers/cxstar_shelf_providers.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_shelf.dart';
import 'package:smarter_jxufe/features/cxstar/presentation/cxstar_shelf_screen.dart';

class _ShelfSource extends CxstarRemoteDataSource {
  _ShelfSource() : super(Dio());

  final delayedCategory = Completer<CxstarBookPage>();
  final reads = <(String, String?)>[];

  @override
  Future<CxstarShelfCategories> fetchShelfCategories(
    String token, {required String pinst}
  ) async => const CxstarShelfCategories(groups: [
    CxstarCategoryGroup(key: 'clc', label: '中图法', roots: [
      CxstarCategoryNode(id: 'A', name: '分类甲'),
    ]),
  ]);

  @override
  Future<List<String>> fetchHotSearch({required String pinst}) async => ['测试词'];

  @override
  Future<CxstarBookPage> fetchCategoryBooks(
    String token, {
    required String categoryId,
    required String pinst,
    int page = 1,
    int size = 20,
    String keyword = '',
    String sortField = 'orderno',
  }) async {
    expect(token, 'synthetic-token');
    expect(pinst, 'test-institution');
    reads.add((categoryId, keyword));
    if (categoryId == 'A') return delayedCategory.future;
    expect(categoryId, '0');
    return CxstarBookPage(
      books: const [CxstarBook(id: 'new-book', title: '检索图书')],
      total: 1, page: page, size: size,
    );
  }
}

void main() {
  testWidgets('late category response cannot replace a newer all-shelf search', (
    tester,
  ) async {
    final source = _ShelfSource();

    await tester.pumpWidget(ProviderScope(
      overrides: [
        cxstarBookshelfProvider.overrideWith((ref) => CxstarBookshelf(
          source,
          const CxstarReaderContext(token: 'synthetic-token', pinst: 'test-institution'),
        )),
      ],
      child: const MaterialApp(home: CxstarShelfScreen()),
    ));
    await tester.pump();
    expect(source.reads, contains(('A', '')));

    await tester.tap(find.byTooltip('检索'));
    await tester.pumpAndSettle();
    expect(find.text('测试词'), findsOneWidget);
    await tester.tap(find.text('测试词'));
    await tester.pumpAndSettle();
    expect(source.reads, contains(('0', '测试词')));
    expect(find.text('检索图书'), findsOneWidget);

    source.delayedCategory.complete(const CxstarBookPage(
      books: [CxstarBook(id: 'old-book', title: '分类图书')],
      total: 2, page: 1, size: 20,
    ));
    await tester.pumpAndSettle();
    expect(find.text('分类图书'), findsNothing);
    expect(find.text('检索图书'), findsOneWidget);
    expect(find.text('「测试词」 · 共 1 本'), findsOneWidget);
  });
}
