import 'dart:io';

import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/core/errors/app_exception.dart';

const _busy = LocalDataBusyException('本地数据正在被另一个进程使用。');
final _opening = <String, Future<void>>{};

/// Shares the preflight as well as the open, so another caller through this
/// seam cannot mistake this process's own pending open for an external lock.
Future<Box<T>> openHiveBox<T>(String name, {String? dataDir}) async {
  final key = name.toLowerCase();
  if (!Hive.isBoxOpen(key)) {
    await _opening.putIfAbsent(key, () => _open<T>(key, dataDir).whenComplete(() {
      _opening.remove(key);
    }));
  }
  return Hive.box<T>(key);
}

Future<void> _open<T>(String name, String? dataDir) async {
  try {
    if (Platform.isWindows && dataDir != null) {
      await _checkExistingWindowsLock(dataDir, name);
    }
    // Hive 2.2.3 sends an open failure both to the initiating caller and to
    // an internal in-flight Future. Join it in the same turn so both errors
    // have a listener. Hive multiplexes both calls into one backend open.
    await Future.wait([
      Hive.openBox<T>(name),
      Hive.openBox<T>(name),
    ]);
  } on FileSystemException catch (error) {
    if (_isLockConflict(error)) throw _busy;
    rethrow;
  }
}

/// Hive's failed-open cleanup can try to delete the lock file. Check the
/// existing file with a read-only handle first, without creating or deleting
/// anything. Hive still takes its own lock; this is not cross-process sync.
Future<void> _checkExistingWindowsLock(String dataDir, String name) async {
  final file = File(p.join(dataDir, '$name.lock'));
  final RandomAccessFile handle;
  try {
    handle = await file.open();
  } on PathNotFoundException {
    return;
  }
  try {
    await handle.lock(FileLock.shared);
  } finally {
    await handle.close();
  }
}

bool _isLockConflict(FileSystemException error) {
  if (error.path?.toLowerCase().endsWith('.lock') != true) return false;
  final code = error.osError?.errorCode;
  if (Platform.isWindows) return code == 32 || code == 33;
  if (error.message != 'lock failed') return false;
  // fcntl reports EACCES or EAGAIN if a conflicting record lock exists.
  if (Platform.isLinux || Platform.isAndroid) return code == 13 || code == 11;
  if (Platform.isMacOS || Platform.isIOS) return code == 13 || code == 35;
  return false;
}
