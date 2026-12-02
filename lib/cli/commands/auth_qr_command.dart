import 'dart:async';
import 'dart:io';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/qr_login/domain/entities/qr_code_status.dart';

/// 独立扫码只观察手机状态，不建立或修改账号会话。
class AuthQrCommand extends CliCommand {
  @override
  String get name => 'auth-qr';

  @override
  String get summary => '导出 CAS 或微信二维码，观察扫码状态（不会登录应用）';

  @override
  String get usage =>
      'sjxufe auth-qr <cas|wechat> --qr-out <新文件> [--timeout <秒>]\n'
      '  只返回手机端扫码状态，不建立应用登录态。用完请删除二维码文件。';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    if (rest.length != 1 || (rest.single != 'cas' && rest.single != 'wechat')) {
      throw CliUsageException('请选择 cas 或 wechat；独立企业微信扫码入口未开放。');
    }
    final method = rest.single;
    final path = ctx.options.opt('qr-out');
    if (path == null || path.trim().isEmpty) {
      throw CliUsageException('请用 --qr-out 指定一个新文件。');
    }

    final repository = ctx.kernel.createQrCodeRepository();
    try {
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw CliUsageException('--qr-out 已存在，请指定新文件。');
      }
      ctx.ensureActive();
      final start = method == 'cas'
          ? repository.startScanLogin()
          : repository.startWechatLogin();
      await Future.any<void>([start, ctx.whenTimedOut]);
      ctx.ensureActive();

      final output = await File(path).create(exclusive: true);
      await output.writeAsBytes(repository.qrCodeData!.img, flush: true);
      ctx.ensureActive();
      ctx.diagnostics.writeln('二维码已保存，请用手机扫码；用后请删除文件。');

      final status = await Future.any<QrCodeStatus?>([
        repository.statusStream.distinct().firstWhere((status) {
          if (status == QrCodeStatus.scanned) {
            ctx.diagnostics.writeln('已扫描，等待手机确认。');
          }
          return status.isFinal;
        }),
        ctx.whenTimedOut.then((_) => null),
      ]);
      ctx.ensureActive();

      return CliCommandResult(
        {'method': method, 'scanStatus': status!.name, 'loggedIn': false},
        meta: {'source': 'network'},
        human: '扫码状态：${status.name}（未建立应用登录态）',
      );
    } on FileSystemException {
      throw CliException(
        CliErrorCode.unavailable,
        '无法保存二维码，请指定可写入的新文件。',
      );
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(CliErrorCode.auth, '无法读取扫码状态，请稍后重试。');
    } finally {
      repository.dispose();
    }
  }
}
