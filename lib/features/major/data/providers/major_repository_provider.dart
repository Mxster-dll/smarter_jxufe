import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/major/data/major_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'major_repository_provider.g.dart';

@Riverpod(keepAlive: true)
Future<MajorRepository> majorRepository(MajorRepositoryRef ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.majorRepository(account: account);
}
