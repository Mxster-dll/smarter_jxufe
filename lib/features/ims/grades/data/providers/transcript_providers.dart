import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';

/// 可申请的报表类型（有辅修才会多出两项）。
final transcriptReportTypesProvider =
    FutureProvider((ref) => AppKernel.instance.transcriptReportTypes());

/// 以登录学号（不是教务学籍序号）离线预填。未登录时保留空白。
final transcriptDefaultEmailProvider = FutureProvider<String?>((ref) =>
    AppKernel.instance.transcriptDefaultEmail(ref.watch(currentAccountProvider)));

typedef TranscriptSender = Future<String> Function({
  required String email,
  required String courseId,
});

final transcriptSenderProvider = Provider<TranscriptSender>(
  (ref) => AppKernel.instance.sendTranscript,
);
