import 'dart:async';

/// Serializes snapshot-changing controller operations so a slow full refresh cannot
/// overwrite a newer local notice/sign update (or vice versa).
class ChaoxingOperationQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        result.complete(await operation());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }
}
