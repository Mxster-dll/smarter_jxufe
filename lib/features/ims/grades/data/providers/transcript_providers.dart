import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/my_mail/data/providers/my_mail_providers.dart'
    show myMailboxProvider;
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart'
    show myMailStudentAddress;

/// 可申请的报表类型（有辅修才会多出两项）。
final transcriptReportTypesProvider =
    FutureProvider((ref) => AppKernel.instance.transcriptReportTypes());

/// 邮箱默认值 = **学生邮箱**地址。
///
/// ⚠ 不能拿学籍 `serialNo` 拼：本账号实测 `serialNo = 201600000000`（12 位，学籍 `<xh>`），
/// 而学生邮箱是 **10 位学号** `2000000000@stu.jxufe.edu.cn`。故：
/// 1. 首选邮箱接口给的权威地址（`myMailboxProvider` → `GET /api/wx/email/getPwd`）；
/// 2. 取不到（未配置 GUID / 未登录 / 网络失败）→ 用**登录账号**（= 学号）拼同一个域；
/// 3. 账号也没有 → null（不预填，让用户自己填）。
final transcriptDefaultEmailProvider = FutureProvider<String?>((ref) async {
  try {
    final mailbox = await ref.watch(myMailboxProvider.future);
    if (mailbox.email.isNotEmpty) return mailbox.email;
  } catch (_) {
    // 落到账号兜底。
  }
  return myMailStudentAddress(ref.watch(currentAccountProvider));
});
