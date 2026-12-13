import 'dart:async';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/live_session.dart';

int? liveClassWatchSeconds(CliOptions options) {
  if (!options.has('watch-seconds')) return null;
  final raw = options.opt('watch-seconds') ?? '';
  final seconds = int.tryParse(raw, radix: 10);
  if (seconds == null || seconds < 1 || seconds > 3600) {
    throw CliUsageException('--watch-seconds 需要 1 到 3600 之间的整数。');
  }
  if (seconds >= (options.intOpt('timeout') ?? 90)) {
    throw CliUsageException('请将 --timeout 设为比观察时长更长的秒数，预留课表加载时间。');
  }
  return seconds;
}

/// Only the final snapshot goes to stdout. Each tick uses the same day's
/// projected classes, without another cache read or network request.
Future<({DateTime asOf, String stopReason})> watchLiveClass(
  CliRunContext ctx,
  List<ScheduledSession>? sessions, {
  required int seconds,
  required Stopwatch elapsed,
}) async {
  ctx.ensureActive();
  if (sessions == null) return (asOf: ctx.now, stopReason: 'unknown');
  final stop = Completer<String>();
  void finish(String reason) {
    if (!stop.isCompleted) stop.complete(reason);
  }

  var asOf = ctx.now;
  final start = elapsed.elapsed.inSeconds;
  void tick() {
    if (stop.isCompleted || ctx.timedOut) return;
    final offset = elapsed.elapsed.inSeconds;
    final now = ctx.now.add(Duration(seconds: offset));
    if (now.day != ctx.now.day) {
      finish('day_changed');
      return;
    }
    asOf = now;
    final state = resolveLiveSessionForDay(sessions, now: now);
    final content = liveNotificationContent(state, now);
    if (content == null) {
      finish('idle');
      return;
    }
    final left = (content.countdownTo.difference(now).inMicroseconds / 1000000)
        .ceil();
    String digits(int value) => value.toString().padLeft(2, '0');
    final label = state is LiveInClass ? '距下课' : '距上课';
    ctx.diagnostics.writeln(
      '$label ${digits(left ~/ 3600)}:${digits(left ~/ 60 % 60)}:${digits(left % 60)}',
    );
    if (offset - start >= seconds) finish('duration');
  }

  final interrupt = ctx.watchInterrupt?.call().listen(
    (_) => finish('interrupted'),
  );
  Timer? timer;
  try {
    unawaited(ctx.whenTimedOut.then((_) => finish('timeout')));
    tick();
    if (!stop.isCompleted) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        try {
          tick();
        } catch (error, stack) {
          if (!stop.isCompleted) stop.completeError(error, stack);
        }
      });
    }
    final reason = await stop.future;
    ctx.ensureActive();
    return (asOf: asOf, stopReason: reason);
  } finally {
    timer?.cancel();
    await interrupt?.cancel();
  }
}
