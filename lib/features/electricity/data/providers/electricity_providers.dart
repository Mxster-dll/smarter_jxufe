import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 宿舍电费远程数据源，由内核统一装配。
final electricityRemoteDataSourceProvider = Provider<ElectricityRemoteDataSource>(
  (ref) => AppKernel.instance.electricityDataSource,
);
