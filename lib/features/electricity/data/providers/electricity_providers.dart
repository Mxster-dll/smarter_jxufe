import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/device_profile_repository_provider.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_dio.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

/// 智慧江财供电服务专用 Dio。
///
/// ⚠ 配置本体在 `electricity_dio.dart`（纯 Dart）：CLI 的内核也要用它，
/// 这里只做「从 provider 取设备画像再建 Dio」这一件事，**别再内联一份配置**。
final electricityDioProvider = Provider<Dio>(
  (ref) => createWxCourseDio(ref.watch(deviceProfileRepositoryProvider)),
);

/// 宿舍电费远程数据源。
final electricityRemoteDataSourceProvider = Provider<ElectricityRemoteDataSource>(
  (ref) => ElectricityRemoteDataSource(ref.watch(electricityDioProvider)),
);

/// 电费「学号 → 已绑定宿舍」本地记忆 box。
///
/// key = 学号，value = [RoomBindingRecord] 的 JSON。
/// 进入页面时凭记忆免选宿舍直接查询；更换宿舍后写回。
final electricityBindingBoxProvider = FutureProvider<Box<String>>(
  (ref) => Hive.openBox<String>('electricityBinding'),
);
