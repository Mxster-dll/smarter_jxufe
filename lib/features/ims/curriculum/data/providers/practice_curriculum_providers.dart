import 'package:riverpod/riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/practice_curriculum_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final practiceCurriculumRepositoryProvider =
    FutureProvider<PracticeCurriculumRepository>((ref) {
      final account = ref.watch(currentAccountProvider);
      return AppKernel.instance.practiceCurriculumRepository(account: account);
    });
