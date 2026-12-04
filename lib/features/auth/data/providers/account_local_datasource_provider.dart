import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/features/auth/data/datasources/account_local_datasource.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'account_local_datasource_provider.g.dart';

@Riverpod(keepAlive: true)
Future<Box<String>> accountBox(AccountBoxRef ref) =>
    AppKernel.instance.openAccountRecordsBox();

@Riverpod(keepAlive: true)
Future<AccountLocalDataSource> accountLocalDataSource(
  AccountLocalDataSourceRef ref,
) => AppKernel.instance.accountLocalDataSource();
