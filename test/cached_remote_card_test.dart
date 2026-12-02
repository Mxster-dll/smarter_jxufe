import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/cache/cached_remote_card.dart';
import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';

const _boxName = 'syntheticCardSnapshots';

void main() {
  late Directory directory;
  late Box<String> box;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('cached_remote_card');
    Hive.init(directory.path);
    box = await Hive.openBox<String>(_boxName);
  });

  setUp(() async => box.clear());

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('same-query cache stays visible through refresh and failure', () async {
    final f = _Fixture();
    addTearDown(f.container.dispose);
    final savedAt = DateTime.now().subtract(const Duration(minutes: 1));
    await f.store.write('a', 12, savedAt);
    f.listen();

    expect(f.state?.loading, isTrue);
    await f.container.pump();
    expect(f.state?.value, 12);
    expect(f.state?.savedAt, savedAt);
    expect(f.state?.fresh, isNull);

    final error = StateError('offline');
    f.requests.single.completeError(error);
    await f.container.pump();
    expect(f.state?.value, 12);
    expect(f.state?.loading, isFalse);
    expect(f.state?.error, same(error));

    f.container.invalidate(f.source);
    expect(f.state?.value, 12);
    expect(f.state?.loading, isTrue);
    f.requests.last.complete(19);
    await f.container.pump();
    expect(f.state?.fresh, 19);
    expect(f.state?.previous, 12);
    expect(f.state?.error, isNull);
    await box.flush();
    expect((await f.store.read('a'))?.value, 19);
  });

  test('a late result from the previous identity is not shown or saved', () async {
    final f = _Fixture();
    addTearDown(f.container.dispose);
    f.listen();
    final old = f.requests.single;

    f.container.read(f.identity.notifier).state = null;
    expect(f.state, isNull);

    f.container.read(f.identity.notifier).state = 'b';
    expect(f.state?.value, isNull);
    final current = f.requests.last;
    expect(current, isNot(same(old)));
    current.complete(40);
    await f.container.pump();

    old.complete(10);
    await f.container.pump();
    await box.flush();
    expect(f.state?.value, 40);
    expect(f.state?.previous, isNull);
    expect(await f.store.read('a'), isNull);
    expect((await f.store.read('b'))?.value, 40);
  });

  test('expiry and the domain display rule are independent', () async {
    final f = _Fixture(canDisplayCached: (value, _) => value != 10);
    addTearDown(f.container.dispose);
    await f.store.write('a', 10, DateTime.now());
    await f.store.write('b', 20, DateTime.now().subtract(const Duration(days: 2)));
    f.listen();
    await f.container.pump();
    expect(f.state?.value, isNull);
    f.requests.single.complete(11);
    await f.container.pump();
    // A value from a previous billing cycle can still be a diff baseline.
    expect(f.state?.previous, 10);

    f.container.read(f.identity.notifier).state = 'b';
    await f.container.pump();
    expect(f.state?.value, isNull);
    f.requests.last.complete(21);
    await f.container.pump();
    expect(f.state?.previous, isNull);
    await box.flush();
  });

  test('corrupt snapshots and failed writes do not hide remote success', () async {
    await box.put('a', 'not json');
    final f = _Fixture(encode: (_) => throw StateError('cannot persist'));
    addTearDown(f.container.dispose);
    f.listen();
    await f.container.pump();
    expect(f.state?.value, isNull);
    f.requests.single.complete(25);
    await f.container.pump();
    expect(f.state?.value, 25);
    expect(f.state?.previous, isNull);
    expect(f.state?.failed, isFalse);
    expect(box.get('a'), 'not json');

    f.container.invalidate(f.source);
    expect(f.state?.value, 25);
    f.requests.last.complete(26);
    await f.container.pump();
    expect(f.state?.previous, 25);
  });

  testWidgets('refresh callers join the same remote request', (tester) async {
    final f = _Fixture(encode: (_) => throw StateError('memory-only fixture'));
    addTearDown(f.container.dispose);
    late WidgetRef cardRef;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: f.container,
      child: Consumer(builder: (_, ref, _) {
        cardRef = ref;
        ref.watch(f.card.provider);
        return const SizedBox();
      }),
    ));
    f.requests.single.complete(30);
    await tester.pump();
    expect(f.state?.value, 30);

    final first = f.card.refresh(cardRef);
    final second = f.card.refresh(cardRef);
    expect(f.requests, hasLength(2));
    f.requests.last.complete(31);
    await tester.pump();
    await Future.wait([first, second]);
    expect(f.state?.value, 31);
    expect(f.requests, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });
}

class _Fixture {
  _Fixture({
    bool Function(int, DateTime)? canDisplayCached,
    Map<String, dynamic> Function(int)? encode,
  }) {
    source = FutureProvider((ref) {
      ref.watch(identity);
      final request = Completer<int>();
      requests.add(request);
      return request.future;
    });
    store = CardSnapshotStore<int>(
      boxName: _boxName,
      version: 1,
      maxAge: const Duration(days: 1),
      encode: encode ?? (value) => {'count': value},
      decode: (json) => json['count'] as int?,
    );
    card = CachedRemoteCard<String, int, int>(
      identity: identity,
      keyOf: (query) => query,
      source: source,
      store: store,
      project: (_, value) => value,
      canDisplayCached: canDisplayCached,
    );
  }

  final container = ProviderContainer();
  final identity = StateProvider<String?>((ref) => 'a');
  final requests = <Completer<int>>[];
  late final FutureProvider<int> source;
  late final CardSnapshotStore<int> store;
  late final CachedRemoteCard<String, int, int> card;

  void listen() => container.listen(card.provider, (_, _) {});
  CachedRemoteCardState<int, int>? get state => container.read(card.provider);
}
