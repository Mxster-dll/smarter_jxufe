/// Authenticated read access and the system-browser fallback for ehall.
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';

class EhallCommand extends CliCommand {
  EhallCommand({Future<void> Function(Uri)? openExternal})
    : _openExternal = openExternal ?? openExternalUrl;

  final Future<void> Function(Uri) _openExternal;

  @override
  bool get needsLogin => false; // Only request requires a local session.

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'open' ? CliCachedMode.unavailable : cachedMode;

  @override
  String get name => 'ehall';

  @override
  String get summary => '只读请求智慧江财网页，或交给系统浏览器打开';

  @override
  String get usage =>
      'sjxufe ehall request [URL] [--url URL] [--max-body-bytes N] [--cached]\n'
      'sjxufe ehall open\n'
      '  open                 用系统浏览器打开门户，不共享应用登录态，不接受 URL\n'
      '  URL                  仅允许 http(s)://ehall.jxufe.edu.cn 同域地址\n'
      '  --url URL            URL 的命名参数写法，与位置参数互斥\n'
      '  --max-body-bytes N   响应正文最大字节数（默认 262144）\n'
      '  --cached             离线模式；当前没有智慧江财页面缓存\n'
      '仅 GET；不运行 JavaScript、不操作 DOM、不导出或保存 Cookie。响应正文可能含个人信息。';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.firstOrNull == 'open') return _open(ctx);
    if (args.isEmpty || args.first != 'request') {
      throw CliUsageException('需要指定子命令 request 或 open。', hint: usage);
    }
    if (args.length > 2) {
      throw CliUsageException('request 最多接受一个位置 URL。', hint: usage);
    }
    if (ctx.options.has('url') && args.length == 2) {
      throw CliUsageException('位置 URL 与 --url 不能同时使用。', hint: usage);
    }
    if (ctx.options.has('url') && ctx.options.opt('url') == null) {
      throw CliUsageException('--url 后必须提供地址。', hint: usage);
    }
    final kernel = ctx.kernel;
    final url = args.length == 2
        ? args[1]
        : (ctx.options.opt('url') ?? kernel.ehallPortalHomeUrl);
    if (kernel.ehallRequestTarget(url) == null) {
      throw CliUsageException('URL 必须是智慧江财门户的同域 HTTP(S) 业务地址。', hint: usage);
    }

    if (ctx.options.has('max-body-bytes') &&
        ctx.options.opt('max-body-bytes') == null) {
      throw CliUsageException('--max-body-bytes 后必须提供非负整数。');
    }
    final maxBodyBytes = ctx.options.has('max-body-bytes')
        ? int.tryParse(ctx.options.opt('max-body-bytes')!)
        : kernel.ehallDefaultMaxBodyBytes;
    if (maxBodyBytes == null || maxBodyBytes < 0) {
      throw CliUsageException('--max-body-bytes 必须是非负整数。');
    }
    if (ctx.offline) {
      throw CliException(
        CliErrorCode.cacheMiss,
        '本机没有智慧江财页面缓存；此命令不会保存响应。',
        hint: '移除 --cached 后联网请求。',
      );
    }

    final account = await ctx.ensureAccount();
    final response = await kernel.requestEhall(
      account: account,
      url: url,
      maxBodyBytes: maxBodyBytes,
    );
    return CliCommandResult(
      response.toJson(),
      meta: const {'source': 'network', 'readOnly': true},
    );
  }

  Future<CliCommandResult> _open(CliRunContext ctx) async {
    const flags = {'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose'};
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException('open 不接受 URL 或账号参数。', hint: usage);
    }
    final portalUrl = ctx.kernel.ehallPortalHomeUrl;
    await _openExternal(Uri.parse(portalUrl));
    return CliCommandResult(
      {'url': portalUrl, 'launchRequested': true, 'sharesAppSession': false},
      meta: const {'account': null, 'source': 'local'},
      human: '已请求系统浏览器打开智慧江财。应用登录态不会共享到浏览器。',
    );
  }
}
