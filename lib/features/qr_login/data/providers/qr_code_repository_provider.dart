import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/network/debug_proxy.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/qr_login/data/repositories/qr_code_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'qr_code_repository_provider.g.dart';

@Riverpod(keepAlive: true)
QrCodeRepository qrCodeRepository(QrCodeRepositoryRef ref) {
  final repository = AppKernel.instance.createQrCodeRepository(
    debugLoginDio: kFiddlerProxyEnabled ? ref.watch(currentLoginDioProvider) : null,
  );
  ref.onDispose(repository.dispose);
  return repository;
}
