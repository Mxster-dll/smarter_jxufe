import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/college/data/college_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'college_repository_provider.g.dart';

@Riverpod(keepAlive: true)
Future<CollegeRepository> collegeRepository(CollegeRepositoryRef ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.collegeRepository(account: account);
}
