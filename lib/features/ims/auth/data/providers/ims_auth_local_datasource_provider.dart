import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/features/ims/auth/data/datasource/ims_auth_local_datasource.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'ims_auth_local_datasource_provider.g.dart';

@Riverpod(keepAlive: true)
Future<ImsAuthLocalDataSource> imsAuthLocalDataSource(
  ImsAuthLocalDataSourceRef ref,
) => AppKernel.instance.imsSessionStore();
