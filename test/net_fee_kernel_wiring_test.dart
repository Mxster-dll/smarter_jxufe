import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('GUI 网费 provider 与内核共用同一个远程数据源', () async {
    final dir = await Directory.systemTemp.createTemp('sjx_net_fee_kernel_');
    addTearDown(() => dir.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: dir.path);
    addTearDown(kernel.close);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);

    final fromGui = gui.read(netFeeRemoteDataSourceProvider);
    expect(fromGui, isA<NetFeeRemoteDataSource>());
    expect(fromGui, same(kernel.netFeeRemoteDataSource));
  });
}
