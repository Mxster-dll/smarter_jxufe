import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';

typedef _Snapshot<T> = ({T value, DateTime savedAt});

/// A read-only card backed by an existing remote provider and a local snapshot.
/// [identity] must include the account and every query dimension; null means
/// unresolved. [project] validates the response for that identity and selects
/// only fields safe to persist. Null means a successful response with no data.
/// [canDisplayCached] can impose a domain limit in addition to the store TTL.
class CachedRemoteCard<Query extends Object, Remote, Value extends Object> {
  CachedRemoteCard({
    required ProviderListenable<Query?> identity,
    required String Function(Query) keyOf,
    required FutureProvider<Remote> source,
    required CardSnapshotStore<Value> store,
    required Value? Function(Query, Remote) project,
    bool Function(Value, DateTime now)? canDisplayCached,
  }) : _identity = identity, _source = source {
    final sessions = Provider.autoDispose.family<_Session<Value>, Query>(
      (ref, query) => _Session(store.read(keyOf(query))),
    );
    final disk = FutureProvider.autoDispose.family<_Snapshot<Value>?, Query>(
      (ref, query) => ref.watch(sessions(query)).disk,
    );
    _fresh = FutureProvider.autoDispose
        .family<CachedRemoteCardState<Remote, Value>, Query>((ref, query) async {
      final session = ref.watch(sessions(query));
      final request = ref.watch(source.future);
      var active = true;
      ref.onDispose(() => active = false);

      final result = await request;
      final value = project(query, result);
      if (value == null) return CachedRemoteCardState._(fresh: result);

      final previous = session.latest ?? await session.disk;
      final now = DateTime.now();
      final snapshot = (value: value, savedAt: now);
      if (active && ref.read(identity) == query) {
        session.latest = snapshot;
        unawaited(store.write(keyOf(query), value, now));
      }
      return CachedRemoteCardState._(
        snapshot: snapshot,
        fresh: result,
        previous: previous != null && store.isRecent(previous.savedAt, now)
            ? previous.value
            : null,
      );
    });

    provider = Provider.autoDispose<CachedRemoteCardState<Remote, Value>?>((ref) {
      final query = ref.watch(identity);
      if (query == null) return null;

      final fresh = ref.watch(_fresh(query));
      if (!fresh.isLoading && !fresh.hasError) return fresh.requireValue;

      final previous = ref.watch(sessions(query)).latest ??
          ref.watch(disk(query)).valueOrNull;
      final now = DateTime.now();
      final usable = previous != null && store.isRecent(previous.savedAt, now) &&
          (canDisplayCached?.call(previous.value, now) ?? true);
      return CachedRemoteCardState._(
        snapshot: usable ? previous : null,
        loading: fresh.isLoading,
        error: fresh.hasError && !fresh.isLoading ? fresh.error : null,
      );
    });
  }

  final ProviderListenable<Query?> _identity;
  final FutureProvider<Remote> _source;
  late final AutoDisposeFutureProviderFamily<
    CachedRemoteCardState<Remote, Value>, Query
  > _fresh;
  late final AutoDisposeProvider<CachedRemoteCardState<Remote, Value>?> provider;

  /// Refresh the shared source, or join the request already in progress.
  Future<void> refresh(WidgetRef ref) async {
    // An unresolved query must not start a remote request.
    final query = ref.read(_identity);
    if (query == null) return;
    if (!ref.read(_source).isLoading) invalidateIfLoaded(ref, _source);
    try {
      await ref.read(_fresh(query).future);
    } catch (_) {
      // The card state exposes the failure and any still-valid snapshot.
    }
  }
}

class CachedRemoteCardState<Remote, Value> {
  const CachedRemoteCardState._({
    _Snapshot<Value>? snapshot,
    this.fresh,
    this.previous,
    this.loading = false,
    this.error,
  }) : _snapshot = snapshot;

  final _Snapshot<Value>? _snapshot;

  Value? get value => _snapshot?.value;
  DateTime? get savedAt => _snapshot?.savedAt;

  /// The response and comparison baseline are only present on success.
  final Remote? fresh;
  final Value? previous;
  final bool loading;
  final Object? error;
  bool get failed => error != null;
}

class _Session<Value> {
  _Session(this.disk);

  final Future<_Snapshot<Value>?> disk;
  _Snapshot<Value>? latest;
}
