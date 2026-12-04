import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/features/auth/data/account_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'account_repository_provider.g.dart';

@Riverpod(keepAlive: true)
Future<AccountRepository> accountRepository(AccountRepositoryRef ref) =>
    AppKernel.instance.accountRepository();
