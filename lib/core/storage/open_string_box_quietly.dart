import 'dart:async';

import 'package:hive/hive.dart';

/// Opens a nonessential preferences box, or returns null on failure.
///
/// Hive 2 can report the same open failure through both the returned Future
/// and an internal completer with no listener. Catch the former inside the
/// guarded zone and let the zone absorb the latter. Only callers that need a
/// deadline opt in: a timer for an uninitialized Hive can outlive widget tests.
Future<Box<String>?> openStringBoxQuietly(
  String name, {
  Duration? timeout,
  Future<Box<String>> Function()? openBox,
}) => runZonedGuarded<Future<Box<String>?>>(
  () async {
    try {
      if (Hive.isBoxOpen(name)) return Hive.box<String>(name);
      final opening = openBox?.call() ?? Hive.openBox<String>(name);
      return await (timeout == null ? opening : opening.timeout(timeout));
    } catch (_) {
      return null;
    }
  },
  (_, _) {},
)!;
