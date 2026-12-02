import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 宿舍电费远程数据源，由内核统一装配。
final electricityRemoteDataSourceProvider = Provider<ElectricityRemoteDataSource>(
  (ref) => AppKernel.instance.electricityDataSource,
);

/// 电费「学号 → 已绑定宿舍」本地记忆 box。
///
/// key = 学号，value = [RoomBindingRecord] 的 JSON。
/// 进入页面时凭记忆免选宿舍直接查询；更换宿舍后写回。
final electricityBindingBoxProvider = FutureProvider<Box<String>>(
  (ref) => Hive.openBox<String>('electricityBinding'),
);
