import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 当前账户的蛟湖阅读考核记录。
///
/// 首次进入会自动换取综合管理平台会话；会话过期时自动刷新并重试一次。
final jhReadRecordsProvider = FutureProvider<List<JhReadRecord>>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.jhReadRecords(account: account);
});
