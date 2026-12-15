/// CLI adapter for the shared net-fee application use cases.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_exception.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_failures.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

class NetFeeCommand extends CliCommand {
  NetFeeCommand({
    this.balanceCardOnly = false,
    Future<void> Function(Uri)? openExternal,
  }) : _openExternal = openExternal ?? openExternalUrl;

  final Future<void> Function(Uri) _openExternal;

  static const _recipientOptions = [
    'own-network-account', 'use-cached-network-account', 'verify-network-account',
  ];
  static const _recipientUsage = '[--own-network-account OWN_USER | '
      '--use-cached-network-account | --verify-network-account]';

  // The dashboard already reads its separate electricity card. The public
  // net-fee command keeps the combined result used by existing consumers.
  final bool balanceCardOnly;

  @override
  CliAiToolDescriptor? get aiToolDescriptor => const CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_energy',
      description: '读取宿舍电费与校园网费余额；个人余额查询沿用各 CLI 命令的本人绑定和本地快照语义。',
    ),
    invocation: emptyCliAiToolInvocation,
  );

  @override
  String get name => 'net-fee';

  @override
  String get summary => '校园网网费、充值说明、金额预览、校方网页、微信扫码与校园卡充值';

  @override
  String get usage => 'sjxufe net-fee [--cached]\n'
      'sjxufe net-fee docs [faq|notice] [--cached]\n'
      'sjxufe net-fee recharge-options [--cached]\n'
      'sjxufe net-fee recharge-preview USER (--amount YUAN [--balance YUAN] | --target YUAN --balance YUAN) [--payment-method card|weixin] $_recipientUsage [--cached]\n'
      '  --payment-method card: 返回校园卡扣款确认说明；可加 --use-cached-network-account 拦截非本人账号，未实时核验。\n'
      'sjxufe net-fee web-pay USER --amount YUAN [--open] [--cached]\n'
      '  web-pay 返回预填账号和金额的校方网页地址；--open 交给系统浏览器打开，不创建订单。\n'
      'sjxufe net-fee checkout USER --amount YUAN --qr-out PATH --force $_recipientUsage [--confirm-other-recipient] [--wait-seconds 1..600 | --interactive]\n'
      '  --interactive: 从标准输入读取 check / qr [PATH] / quit，操作同一订单。\n'
      'sjxufe net-fee checkout USER --amount YUAN --qr-inline --json --force $_recipientUsage [--confirm-other-recipient] [--with-wechat-link]\n'
      '  --own-network-account 使用调用者所填账号；--use-cached-network-account 只读当前账号与 GUID 的网费快照。\n'
      '  --verify-network-account 实时查询 GUI 同源账号卡，与 --cached/--no-refresh 互斥。\n'
      '  三种依据互斥，均省略时不判定本人。比对发现代充时须另加 --confirm-other-recipient。\n'
      '  --qr-inline: 在 JSON 中返回付款码 JPEG，不写文件、不查单。\n'
      '  --with-wechat-link: 同时返回该付款码的微信支付链接，无法解码时为 null。\n'
      'sjxufe net-fee campus-card USER --amount YUAN --force [--with-reading]\n'
      '  --with-reading 在确认扣款后读取同一计费账号的余额和充值记录。';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) {
    if (options.rest.firstOrNull == 'checkout' ||
        options.rest.firstOrNull == 'campus-card') {
      return CliCachedMode.writes;
    }
    if (options.rest.firstOrNull == 'web-pay' && options.has('open')) {
      return CliCachedMode.unavailable;
    }
    return cachedMode;
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final withReading = ctx.options.flags['with-reading'];
    if (withReading != null &&
        (rest.firstOrNull != 'campus-card' ||
         !const {'true', 'false'}.contains(withReading))) {
      throw CliUsageException('--with-reading 仅用于 campus-card，布尔值须为 true 或 false。');
    }
    if (rest.firstOrNull != 'checkout' &&
        ['interactive', 'qr-inline', 'with-wechat-link'].any(ctx.options.has)) {
      throw CliUsageException(usage);
    }
    if (rest.firstOrNull != 'web-pay' && ctx.options.has('open')) {
      throw CliUsageException('--open 仅用于 net-fee web-pay。');
    }
    if (rest.firstOrNull != 'recharge-preview' && ctx.options.has('payment-method')) {
      throw CliUsageException('--payment-method 仅用于 recharge-preview。');
    }
    if (rest.firstOrNull != 'checkout' && ctx.options.has('confirm-other-recipient')) {
      throw CliUsageException('--confirm-other-recipient 仅用于微信 checkout。');
    }
    if (rest.firstOrNull != 'checkout' && rest.firstOrNull != 'recharge-preview' &&
        _recipientOptions.any(ctx.options.has)) {
      throw CliUsageException('账号比对参数仅用于微信 checkout 或充值预览。');
    }
    if (rest.isNotEmpty) {
      return switch (rest.first) {
        'docs' => _docs(ctx),
        'recharge-options' => _rechargeOptions(ctx),
        'recharge-preview' => _preview(ctx),
        'web-pay' => _webPay(ctx),
        'checkout' => _checkout(ctx),
        'campus-card' => _campusCard(ctx),
        _ => throw CliUsageException(usage),
      };
    }
    return _summary(ctx);
  }

  Future<CliCommandResult> _webPay(CliRunContext ctx) async {
    final opts = ctx.options;
    final amount = opts.opt('amount');
    if (opts.rest.length != 2 || amount == null ||
        ['target', 'balance', 'qr-out', 'wait-seconds'].any(opts.has)) {
      throw CliUsageException(usage);
    }
    final NetFeeRechargeRequest request;
    try {
      request = ctx.kernel.prepareNetFeeRecharge(
        account: opts.rest[1], amountInput: amount,
      );
    } on NetFeeRechargeInputException catch (error) {
      throw CliUsageException(error.message);
    }
    if (opts.boolOf('open')) {
      ctx.ensureActive();
      await _openExternal(Uri.parse(request.url));
    }
    return CliCommandResult({
      'paymentPageUrl': request.url,
      'amountYuan': request.amount,
      'orderCreated': false,
      if (opts.boolOf('open')) 'browserLaunchRequested': true,
    }, meta: {'source': 'local-calculation'}, human:
      '校方充值网页（未创建订单）：${request.url}\n'
      '如果上一笔下单结果不明，请先核对充值记录，不要重复下单。');
  }

  Future<CliCommandResult> _campusCard(CliRunContext ctx) async {
    final opts = ctx.options;
    final amount = opts.opt('amount');
    if (opts.rest.length != 2 || amount == null ||
        ['target', 'balance', 'qr-out', 'wait-seconds'].any(opts.has)) {
      throw CliUsageException(usage);
    }
    if (!opts.boolOf('force')) {
      throw CliUsageException('校园卡支付会直接扣款，须显式指定 --force。');
    }
    final NetFeeRechargeRequest request;
    try {
      request = ctx.kernel.prepareNetFeeRecharge(
        account: opts.rest[1], amountInput: amount, kind: NetFeeChargeKind.campusCard,
      );
    } on NetFeeRechargeInputException catch (error) {
      throw CliUsageException(error.message);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '校园卡支付须使用本机已保存的账号。');
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      const NetFeeCampusCardOutcomeUnknownException().message,
    );
    final ({String? rejection, Future<NetFeeSummary?> Function()? read}) payment;
    try {
      payment = await ctx.kernel.payNetFeeByCampusCardWithReading(
        request: request, selectedAccount: account,
        withReading: opts.boolOf('with-reading'),
        ensureReadingActive: ctx.ensureActive,
        beforeSubmit: () => ctx.beginRemoteWrite(uncertain),
      );
    } on NetFeeCampusCardAccountException catch (error) {
      throw CliException(CliErrorCode.auth, error.message);
    } on NetFeeCampusCardUnavailableException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on NetFeeCampusCardOutcomeUnknownException {
      throw uncertain;
    } catch (error) {
      if (error is! NetFeeApiException && error is! DioException && error is! FormatException) {
        rethrow;
      }
      throw CliException(CliErrorCode.network, '无法核验校方计费账号或校园卡渠道，未提交扣款。');
    }
    if (payment.rejection != null) {
      ctx.endRemoteWrite();
      throw CliException(CliErrorCode.network, '校方未接受校园卡扣款，请检查一卡通余额。');
    }
    CliCommandResult paid({Map<String, Object?>? reading, String? detail}) =>
        CliCommandResult({
      'paymentStatus': 'paid',
      'amountYuan': request.amount,
      if (reading != null) 'reading': reading,
    }, meta: {'source': 'school'}, human:
      '校方已确认校园卡扣款：${fmtYuan(request.amount)} 元。'
      '${detail == null ? '' : '\n$detail'}');
    final read = payment.read;
    if (read == null) {
      ctx.endRemoteWrite();
      return paid();
    }
    ctx.endRemoteWrite(timeoutResult: paid(
      reading: {'status': 'timed_out', 'recordsStatus': 'unconfirmed'},
      detail: '网费余额和充值记录读取超时。',
    ));
    try {
      final summary = await read();
      if (summary != null) {
        final empty = summary.records.isEmpty;
        return paid(reading: {
          'status': 'ok',
          'source': summary.isCached ? 'cache' : 'network',
          'balance': summary.balance,
          'unit': '元',
          'recordsStatus': empty ? 'empty' : 'ok',
          'records': summary.records.map(_recordJson).toList(),
          'fetchedAt': summary.fetchedAt?.toIso8601String(),
          if (summary.refreshError != null) 'refreshError': summary.refreshError,
        }, detail: '网费余额：${fmtYuan(summary.balance!)} 元'
            '${summary.isCached ? '（刷新失败，显示缓存）' : ''}。'
            '${empty ? '无充值记录。' : '充值记录 ${summary.records.length} 条。'}');
      }
    } catch (_) {
      // The receipt is already confirmed. Follow-up errors only affect reading.
    }
    return paid(reading: {
      'status': 'error',
      'recordsStatus': 'unconfirmed',
      'refreshError': '未能读取已扣款账号的网费余额和充值记录。',
    }, detail: '未能读取已扣款账号的网费余额和充值记录。');
  }

  Future<CliCommandResult> _checkout(CliRunContext ctx) async {
    final opts = ctx.options;
    final path = opts.opt('qr-out');
    final inline = opts.boolOf('qr-inline');
    final withWeChatLink = opts.boolOf('with-wechat-link');
    final amount = opts.opt('amount');
    final wait = opts.has('wait-seconds') ? opts.intOpt('wait-seconds') : 0;
    final interactive = opts.boolOf('interactive');
    if (opts.has('with-wechat-link') && (!withWeChatLink || !inline ||
        !opts.boolOf('json') || !opts.boolOf('force'))) {
      throw CliUsageException('微信付款链接须用 --with-wechat-link --qr-inline --json --force。');
    }
    if (opts.has('qr-inline') && (!inline || !opts.boolOf('json') ||
        ['qr-out', 'output', 'human', 'interactive', 'wait-seconds'].any(opts.has))) {
      throw CliUsageException('内联付款码须用 --qr-inline --json，不接受文件输出、人工输出或同次查单。');
    }
    if (opts.rest.length != 2 || (!inline && (path == null || path.trim().isEmpty)) ||
        amount == null || opts.has('target') || opts.has('balance') ||
        wait == null || wait < (opts.has('wait-seconds') ? 1 : 0) || wait > 600 ||
        (interactive && (opts.has('wait-seconds') || ctx.inputLines == null))) {
      throw CliUsageException(usage);
    }
    if (!opts.boolOf('force')) {
      throw CliUsageException('创建充值订单须显式指定 --force。');
    }
    final NetFeeRechargeRequest request;
    try {
      request = ctx.kernel.prepareNetFeeRecharge(
        account: opts.rest[1], amountInput: amount,
      );
    } on NetFeeRechargeInputException catch (error) {
      throw CliUsageException(error.message);
    }

    final reference = await _ownNetworkAccount(ctx);
    final confirmation = netFeeWeChatRecipientConfirmation(request, ownAccount: reference?.account);
    final confirmOther = opts.boolOf('confirm-other-recipient');
    if (opts.has('confirm-other-recipient') && (!confirmOther || confirmation == null)) {
      throw CliUsageException('--confirm-other-recipient 仅用于按选定依据判为代充的微信充值。');
    }
    if (confirmation != null && !confirmOther) {
      throw CliException(
        CliErrorCode.usage, '${confirmation.title}\n${confirmation.message}',
        hint: '核对收款账号后，如需继续，请另加 --confirm-other-recipient。',
        details: {
          'recipient': _recipientJson(request, reference!),
          'confirmation': _confirmationJson(confirmation),
        },
      );
    }

    ctx.ensureActive();
    final output = path == null ? null : File(path).absolute;
    // Check the output location before submitting an order.
    if (output != null && !await _reserveQrOutput(output)) {
      throw CliUsageException('无法创建二维码输出文件；请指定一个未被占用的路径。');
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      const NetFeeRechargeOutcomeUnknownException().message,
      hint: '核对学校收银台或充值记录；不要直接重复下单。',
    );
    final checkout = ctx.kernel.netFeeCheckout(
      beforeSubmit: () => ctx.beginRemoteWrite(uncertain),
    );
    var ownsReservedFile = output != null;
    try {
      ctx.ensureActive();
      final NetFeeOrder order;
      try {
        order = await checkout.createOrder(account: request.account, amount: request.amount);
      } on NetFeeRechargeOutcomeUnknownException {
        throw uncertain;
      } on NetFeeRechargeException catch (error) {
        ctx.endRemoteWrite();
        throw CliException(CliErrorCode.network, error.message,
          hint: '当前未创建订单，可用 net-fee web-pay 获取校方充值网页地址。');
      }
      final data = <String, Object?>{
        'orderCreated': true,
        'orderNo': order.orderNo,
        'amountYuan': order.amount,
        if (reference != null && opts.boolOf('verify-network-account'))
          'recipient': _recipientJson(request, reference),
      };
      final exportFailure = CliException(
        CliErrorCode.network, '订单已创建，但未能导出付款码；不要直接重复下单。',
        details: data,
      );
      ctx.beginRemoteWrite(exportFailure);
      if (output == null) {
        final Uint8List qr;
        try {
          qr = await _fetchQr(ctx, checkout, order);
        } on NetFeeRechargeException {
          throw exportFailure;
        }
        ctx.endRemoteWrite();
        return CliCommandResult({
          ...data,
          'qr': {
            'mimeType': 'image/jpeg', 'base64': base64Encode(qr),
            if (withWeChatLink) 'wechatLink': ctx.kernel.netFeeWeChatPayUrl(qr),
          },
          'paymentStatus': 'not_checked',
        }, meta: {'source': 'school-cashier'});
      }
      try {
        await _writeReservedQr(ctx, checkout, order, output);
        ownsReservedFile = false;
        data['qrPath'] = output.path;
      } on NetFeeRechargeException {
        if (!interactive) throw exportFailure;
      } on FileSystemException {
        if (!interactive) throw exportFailure;
      }
      if (interactive) {
        if (ownsReservedFile) {
          await _removeReservedQrOutput(output);
          ownsReservedFile = false;
          ctx.diagnostics.writeln(exportFailure.message);
        }
        return await _checkoutSession(ctx, checkout, order, output, data);
      }
      if (wait > 0) {
        ctx.beginRemoteWrite(CliException(
          CliErrorCode.network, '订单已创建且二维码已导出，查单未完成；不要直接重复下单。',
          details: data,
        ));
      }
      String? payState;
      final elapsed = Stopwatch()..start();
      final limit = Duration(seconds: wait);
      while (elapsed.elapsed < limit) {
        ctx.ensureActive();
        try {
          final state = await checkout.fetchPayState(order.orderNo)
              .timeout(limit - elapsed.elapsed);
          if (state.isNotEmpty) payState = state;
          if (payState == kNetFeePayStatePaid) break;
        } on TimeoutException {
          break;
        } on NetFeeRechargeException {
          // A read failure does not mean order failure. Never submit again.
        }
        final remaining = limit - elapsed.elapsed;
        if (remaining <= Duration.zero) break;
        const interval = Duration(seconds: 3);
        await Future<void>.delayed(remaining < interval ? remaining : interval);
      }
      ctx.endRemoteWrite();
      return CliCommandResult({
        ...data,
        'paymentStatus': switch (payState) {
          kNetFeePayStatePaid => 'paid',
          null => wait > 0 ? 'unknown' : 'not_checked',
          _ => 'not_confirmed',
        },
      }, meta: {'source': 'school-cashier'}, human: payState == kNetFeePayStatePaid
          ? '校方已确认付款：${order.orderNo}'
          : '订单已创建：${order.orderNo}。请用微信扫描 ${output.path} 确认付款。');
    } finally {
      if (ownsReservedFile && output != null) await _removeReservedQrOutput(output);
    }
  }

  Future<CliCommandResult> _checkoutSession(
    CliRunContext ctx, NetFeeCheckout checkout, NetFeeOrder order,
    File initialOutput, Map<String, Object?> data,
  ) async {
    data['paymentStatus'] = 'not_checked';
    ctx.beginRemoteWrite(CliException(
      CliErrorCode.network, '订单已创建，查单会话已超时；不要直接重复下单。',
      details: data,
    ));
    final input = StreamIterator<String>(ctx.inputLines!);
    final timedOut = ctx.whenTimedOut.then((_) => false);
    final existingQr = data['qrPath'];
    ctx.diagnostics.writeln('订单已创建：${order.orderNo}。输入 check / qr [PATH] / quit。');
    if (existingQr != null) ctx.diagnostics.writeln('二维码已导出：$existingQr');
    final inputFailure = CliException(
      CliErrorCode.network, '订单已创建，但无法继续读取收银台指令；不要直接重复下单。',
      details: data,
    );
    Future<bool> nextInput() async {
      try {
        return await Future.any([input.moveNext(), timedOut]);
      } catch (_) {
        // Do not expose raw input errors or lose the known order receipt.
        throw inputFailure;
      }
    }
    try {
      while (await nextInput()) {
        ctx.ensureActive();
        final line = input.current.trim();
        if (line == 'quit') break;
        if (line == 'check') {
          var state = '';
          try {
            state = await checkout.fetchPayState(order.orderNo);
          } on NetFeeRechargeException {
            // Failed reads don't cancel the order and don't imply nonpayment.
          }
          ctx.ensureActive();
          final status = switch (state) {
            kNetFeePayStatePaid => 'paid',
            '' => 'unknown',
            _ => 'not_confirmed',
          };
          data['paymentStatus'] = status;
          ctx.diagnostics.writeln('paymentStatus: $status');
          if (status == 'paid') break;
        } else if (line == 'qr' || line.startsWith('qr ')) {
          final output = line == 'qr'
              ? initialOutput : File(line.substring(3).trim()).absolute;
          if (!await _reserveQrOutput(output)) {
            ctx.diagnostics.writeln('无法创建二维码输出文件；请指定一个未被占用的路径。');
            continue;
          }
          var exported = false;
          try {
            await _writeReservedQr(ctx, checkout, order, output);
            exported = true;
            data['qrPath'] = output.path;
            ctx.diagnostics.writeln('二维码已导出：${output.path}');
          } on NetFeeRechargeException {
            ctx.diagnostics.writeln('未能导出这笔订单的付款码，可输入 qr [PATH] 再试。');
          } on FileSystemException {
            ctx.diagnostics.writeln('无法写入二维码文件，可输入 qr PATH 换一个输出位置。');
          } finally {
            if (!exported) await _removeReservedQrOutput(output);
          }
        } else if (line.isNotEmpty) {
          ctx.diagnostics.writeln('不认识的收银台命令；请输入 check / qr [PATH] / quit。');
        }
      }
      ctx.ensureActive();
    } finally {
      try {
        await input.cancel();
      } catch (_) {
        throw inputFailure;
      }
    }
    ctx.endRemoteWrite();
    if (data['qrPath'] == null && data['paymentStatus'] != 'paid') {
      throw CliException(
        CliErrorCode.network, '订单已创建，但未能导出付款码；不要直接重复下单。',
        details: data,
      );
    }
    return CliCommandResult(data, meta: {'source': 'school-cashier'});
  }

  Future<void> _writeReservedQr(
    CliRunContext ctx, NetFeeCheckout checkout, NetFeeOrder order, File output,
  ) async {
    final qr = await _fetchQr(ctx, checkout, order);
    await output.writeAsBytes(qr, flush: true);
  }

  Future<Uint8List> _fetchQr(
    CliRunContext ctx, NetFeeCheckout checkout, NetFeeOrder order,
  ) async {
    ctx.ensureActive();
    final qr = await checkout.fetchQrImage(order.orderNo);
    ctx.ensureActive();
    return qr;
  }

  Future<bool> _reserveQrOutput(File output) async {
    try {
      await output.create(exclusive: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _removeReservedQrOutput(File output) async {
    try {
      await output.delete();
    } on FileSystemException {
      // Best-effort cleanup of the file reserved by this invocation.
    }
  }

  Future<CliCommandResult> _docs(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    if (rest.length == 1) return _chargeHelp();
    if (rest.length != 2) throw CliUsageException(usage);
    final kind = ChargeDocKind.values.where((kind) => kind.name == rest[1]).firstOrNull;
    if (kind == null) throw CliUsageException(usage);
    final doc = await ctx.kernel.netFeeChargeDocument(kind, cachedOnly: ctx.offline);
    if (!doc.hasContent) {
      throw CliException(
        ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.network,
        doc.error ?? '没有可读的充值说明。',
        hint: '${doc.sourceLabel}${doc.sourceUrl}',
        details: {'sourceUrl': doc.sourceUrl},
      );
    }
    final heading = doc.heading;
    final cacheNotice = doc.cacheNotice;
    final updatedAtLabel = doc.updatedAtLabel;
    return CliCommandResult({
      ...doc.toJson(),
      'sourceUrl': doc.sourceUrl,
      'cached': doc.fromCache,
      if (doc.error != null) 'refreshError': doc.error,
      'reading': {
        'pageTitle': doc.pageTitle,
        'heading': heading,
        'cacheNotice': cacheNotice,
        'sourceLabel': doc.sourceLabel,
        'updatedAtLabel': updatedAtLabel,
        'faq': [
          for (final item in doc.items)
            {
              'questionLabel': item.questionLabel,
              'question': item.question,
              'answerText': item.answerText,
            },
        ],
      },
    }, meta: {'source': doc.fromCache ? 'cache' : 'school'}, human: [
      doc.pageTitle,
      ?heading,
      ?cacheNotice,
      if (doc.items.isNotEmpty) ...[
        '',
        kChargeFaqLabel,
        for (final item in doc.items) ...[
          '${item.questionLabel}：${item.question}',
          item.answerText,
        ],
      ],
      if (doc.lines.isNotEmpty) ...['', kChargeNoticeLabel, ...doc.lines],
      if (doc.phones.isNotEmpty) ...['', kChargePhoneLabel, doc.phones],
      '',
      doc.sourceLabel,
      doc.sourceUrl,
      ?updatedAtLabel,
    ].join('\n'));
  }

  CliCommandResult _chargeHelp() {
    return CliCommandResult({
      'title': chargeHelpTitle,
      'entries': [for (final kind in ChargeDocKind.values) {
        'kind': kind.name,
        'title': kind.title,
        'subtitle': kind.helpSubtitle,
        'argv': ['net-fee', 'docs', kind.name],
      }],
    }, meta: const {'source': 'local'}, human: [
      chargeHelpTitle,
      for (final kind in ChargeDocKind.values) ...[
        '${kind.title}：${kind.helpSubtitle}',
        '  sjxufe net-fee docs ${kind.name}',
      ],
    ].join('\n'));
  }

  CliCommandResult _rechargeOptions(CliRunContext ctx) {
    if (ctx.options.rest.length != 1) throw CliUsageException(usage);
    final kinds = NetFeeChargeKind.values;
    final defaultAmount = kNetFeeRechargeQuickAmounts.first;
    const defaultKind = NetFeeChargeKind.defaultKind;
    return CliCommandResult({
      'quickAmountsYuan': kNetFeeRechargeQuickAmounts,
      'targetBalancesYuan': kNetFeeRechargeTargetAmounts,
      'defaultAmountYuan': defaultAmount,
      'defaultPaymentMethod': defaultKind.key,
      'paymentMethods': [
        for (final kind in kinds) {'key': kind.key, 'label': kind.label},
      ],
    }, meta: {'source': 'bundled'}, human:
      '常用充值金额：${kNetFeeRechargeQuickAmounts.map(fmtYuan).join('、')} 元\n'
      '目标余额档位：${kNetFeeRechargeTargetAmounts.map(fmtYuan).join('、')} 元\n'
      '支付方式：${kinds.map((kind) => kind.label).join('、')}\n'
      '默认：${fmtYuan(defaultAmount)} 元，${defaultKind.label}\n'
      '充值说明：sjxufe net-fee docs notice');
  }

  Future<CliCommandResult> _preview(CliRunContext ctx) async {
    final opts = ctx.options;
    final byTarget = opts.has('target');
    if (opts.rest.length != 2 || opts.has('amount') == byTarget ||
        (byTarget && !opts.has('balance'))) {
      throw CliUsageException(usage);
    }
    final balance = opts.doubleOpt('balance');
    if (opts.has('balance') && (balance == null || !(balance * 100).isFinite)) {
      throw CliUsageException('--balance 必须是有效的余额（元）。');
    }
    final hasPaymentMethod = opts.has('payment-method');
    final kind = hasPaymentMethod
        ? NetFeeChargeKind.fromKey(opts.opt('payment-method') ?? '')
        : NetFeeChargeKind.defaultKind;
    if (kind == null) {
      throw CliUsageException('--payment-method 必须是 card 或 weixin。');
    }
    if (kind == NetFeeChargeKind.campusCard &&
        (opts.has('own-network-account') || opts.has('verify-network-account'))) {
      throw CliUsageException('校园卡预览仅支持用 --use-cached-network-account 比对账号。');
    }
    try {
      final request = ctx.kernel.prepareNetFeeRecharge(
        account: opts.rest[1],
        amountInput: opts.opt(byTarget ? 'target' : 'amount') ?? '',
        byTarget: byTarget,
        balance: balance,
        kind: kind,
      );
      final reference = await _ownNetworkAccount(ctx);
      if (kind == NetFeeChargeKind.campusCard && reference != null &&
          request.isToOwnAccount(reference.account) == false) {
        throw CliException(
          CliErrorCode.usage,
          '校园卡只能给自己充值（校方限制），请把账号改回自己的。',
          details: {'recipient': _recipientJson(request, reference)},
        );
      }
      final estimate = balance == null
          ? null : netFeeEstimatedBalance(balance, request.amount);
      if (balance != null && estimate == null) {
        throw CliUsageException('充值后预计余额超出可计算范围。');
      }
      final human = StringBuffer('预计充值 ${fmtYuan(request.amount)} 元；');
      if (balance != null && estimate != null) {
        human.write('当前余额 ${fmtYuan(balance)} 元，充值后预计 ${fmtYuan(estimate)} 元；');
      }
      human.write('未创建订单、未扣款。');
      final confirmation = request.kind == NetFeeChargeKind.campusCard
          ? netFeeCampusCardConfirmation(request)
          : netFeeWeChatRecipientConfirmation(request, ownAccount: reference?.account);
      if (hasPaymentMethod) human.write('\n支付方式：${request.kind.label}');
      if (reference != null) {
        final match = request.isToOwnAccount(reference.account) == true ? '一致' : '不同';
        human.write(switch (reference.basis) {
          'network_service' => '\n收款账号与实时查到的本人上网账号$match。',
          'billing_cache' => '\n收款账号与缓存计费账号$match（未实时向校方核验）。',
          _ => '\n收款账号与所填本人账号$match（未向校方核验）。',
        });
      }
      if (confirmation != null) {
        human.write('\n${confirmation.title}\n${confirmation.message}\n'
            '确认按钮：${confirmation.confirmLabel}');
        if (request.kind == NetFeeChargeKind.campusCard) human.write('（预览未实时核验本人身份）');
      }
      return CliCommandResult({
        'mode': byTarget ? 'target' : 'amount',
        'amountYuan': request.amount,
        'orderCreated': false,
        'balanceBeforeYuan': ?balance,
        'estimatedBalanceAfterYuan': ?estimate,
        if (hasPaymentMethod)
          'paymentMethod': {'key': request.kind.key, 'label': request.kind.label},
        if (reference != null) 'recipient': _recipientJson(request, reference),
        if (confirmation != null) 'confirmation': _confirmationJson(confirmation),
        if (request.kind == NetFeeChargeKind.campusCard) 'charged': false,
      }, meta: {'source': 'local-calculation'}, human: human.toString());
    } on NetFeeRechargeInputException catch (error) {
      throw CliUsageException(error.message);
    }
  }

  Future<({String account, String basis})?> _ownNetworkAccount(CliRunContext ctx) async {
    final opts = ctx.options;
    if (_recipientOptions.where(opts.has).length > 1) {
      throw CliUsageException('只能选择一种收款账号比对依据：$_recipientUsage。');
    }
    if (opts.has('verify-network-account')) {
      if (!opts.boolOf('verify-network-account') || ctx.offline) {
        throw CliUsageException('--verify-network-account 须开启使用，且不能与 --cached 或 --no-refresh 同用。');
      }
      return (account: await _verifiedNetworkAccount(ctx), basis: 'network_service');
    }
    final own = opts.flags['own-network-account'];
    if (opts.has('use-cached-network-account')) {
      if (!opts.boolOf('use-cached-network-account')) {
        throw CliUsageException('--use-cached-network-account 须开启使用。');
      }
      final account = await ctx.ensureAccount();
      final guid = await ctx.kernel.platformGuid();
      final summary = await ctx.kernel.cachedNetFeeSummary(account, guid);
      final hint = opts.opt('payment-method') == NetFeeChargeKind.campusCard.key
          ? '用 net-fee 联网更新计费快照。'
          : '用 net-fee 联网更新计费快照，或核对后用 --own-network-account 显式提供比对账号。';
      if (summary == null) {
        throw CliException(CliErrorCode.cacheMiss,
          '本地没有该账号与平台标识对应的有效网费快照。', hint: hint);
      }
      final username = ctx.kernel.netFeeBillingAccountFromSnapshot(summary);
      if (username == null) {
        throw CliException(CliErrorCode.unavailable,
          '网费快照没有计费源明确返回的有效上网账号。', hint: hint);
      }
      return (account: username, basis: 'billing_cache');
    }
    if (own == null) return null;
    final error = netFeeRechargeAccountError(own);
    if (error != null) throw CliUsageException('--own-network-account：$error');
    return (account: own.trim(), basis: 'provided');
  }

  Future<String> _verifiedNetworkAccount(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final guid = await ctx.kernel.platformGuid();
    if (guid == null) {
      throw CliException(CliErrorCode.unavailable, '未配置微信平台标识，无法实时核对上网账号。',
        details: const {'reason': 'missing_guid'});
    }
    const readFailed = '读取校方上网账号失败，未完成比对。';
    try {
      final result = await ctx.kernel.networkAccount(account, guid);
      return result.userName.trim();
    } on NetworkServiceException catch (error) {
      if (error.accountMismatch) {
        throw CliException(CliErrorCode.unavailable, '校园网账号与当前登录账号不一致。',
          hint: '检查设置里的平台标识是否属于当前账号。',
          details: const {'reason': 'account_mismatch'});
      }
      throw CliException(CliErrorCode.network, readFailed);
    } on DioException {
      throw CliException(CliErrorCode.network, readFailed);
    } on FormatException {
      throw CliException(CliErrorCode.network, readFailed);
    } on UnsupportedError {
      throw CliException(CliErrorCode.network, readFailed);
    }
  }

  Map<String, Object?> _recipientJson(
    NetFeeRechargeRequest request, ({String account, String basis}) reference,
  ) => {
    'account': request.account,
    'ownAccount': reference.account,
    'isOwn': request.isToOwnAccount(reference.account),
    'basis': reference.basis,
  };

  Map<String, String> _confirmationJson(NetFeeRechargeConfirmation confirmation) => {
    'title': confirmation.title,
    'message': confirmation.message,
    'confirmLabel': confirmation.confirmLabel,
  };

  Future<Map<String, Object?>> _electricitySummary(
    CliRunContext ctx,
    String account,
  ) async {
    final electricityBinding = await ctx.kernel.electricityBinding(account);
    if (electricityBinding == null) {
      return {'status': 'unavailable', 'message': '本机没有本人宿舍绑定'};
    }
    final snapshot = await ctx.kernel.cachedElectricityBalance(
      account, electricityBinding.roomId,
    );
    if (snapshot == null && ctx.offline) {
      return {'status': 'unavailable', 'message': '本机没有电量快照'};
    }
    final String balance;
    final String unit;
    if (snapshot != null) {
      balance = snapshot.value.balance;
      unit = snapshot.value.unit;
    } else {
      final fresh = await ctx.kernel.refreshElectricityBalance(account, electricityBinding);
      balance = fresh.balance;
      unit = fresh.unit;
    }
    return {
      'status': 'ok',
      'balance': balance,
      'unit': unit,
      'room': electricityBinding.display,
      'cached': snapshot != null || ctx.offline,
    };
  }

  Future<CliCommandResult> _summary(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final guid = await ctx.kernel.platformGuid();
    final electricity = balanceCardOnly ? null : await _electricitySummary(ctx, account);
    final summary = ctx.offline
        ? await ctx.kernel.cachedNetFeeSummary(account, guid)
        : await ctx.kernel.refreshNetFeeSummary(account, guid);
    if (summary == null) {
      throw CliException(
        CliErrorCode.cacheMiss,
        '本地没有该账号与平台标识对应的网费快照。',
        hint: '去掉 --cached 联网查询一次；若 GUID 已更换，请先在 App 中更新平台标识。',
      );
    }
    if (balanceCardOnly &&
        (summary.source == NetFeeSource.none || summary.balance?.isFinite != true)) {
      throw CliException(CliErrorCode.unavailable, '暂无可用网费余额。');
    }
    final recordsSection = balanceCardOnly ? null : summary.recordsSection();
    final liveSourceSetup = balanceCardOnly ? null : summary.liveSourceSetupText;
    const guidStatusArgv = ['settings', 'guid', 'status', '--cached'];
    const guidGuideArgv = ['settings', 'guid', 'guide', '--cached'];
    const rechargeOptionsArgv = ['net-fee', 'recharge-options', '--cached'];
    final humanBalance = summary.balance == null
        ? '暂无可用网费余额'
        : '网费余额：${fmtYuan(summary.balance!)} 元（${summary.source.label}）';
    final data = <String, Object?>{
      'balance': summary.balance,
      'balanceChange': summary.balanceChange,
      'unit': '元',
      'source': summary.source.name,
      'hasGuid': summary.hasGuid,
      'username': summary.username,
      'balanceCard': {
        'sourceText': summary.sourceText,
        'balanceSourceText': summary.balanceSourceText,
        'balanceChangeText': summary.balanceChangeText,
        'updatedAtText': summary.updatedAtText,
        'refreshFailureText': summary.refreshFailureText,
        'liveSourceWarningText': summary.liveSourceWarningText,
      },
      if (!balanceCardOnly) 'liveSourceSetup': {
        'actionLabel': summary.liveSourceActionLabel,
        'message': liveSourceSetup,
        'statusArgv': guidStatusArgv,
        'guideArgv': guidGuideArgv,
      },
      if (!balanceCardOnly) 'rechargeAction': {
        'label': NetFeeSummary.rechargeLabel,
        'enabled': summary.canOpenRecharge,
        'optionsArgv': summary.canOpenRecharge ? rechargeOptionsArgv : null,
      },
      if (!balanceCardOnly) 'recordsChanged': recordsSection?.updateText != null,
      'records': [
        for (final record in summary.records)
          _recordJson(record),
      ],
      if (!balanceCardOnly)
        'recordsSection': recordsSection == null ? null : {
          'title': recordsSection.title,
          'updateText': recordsSection.updateText,
          'emptyText': recordsSection.emptyText,
        },
      if (summary.liveError != null) 'liveSourceError': summary.liveError,
      if (summary.refreshError != null) 'refreshError': summary.refreshError,
      'cached': summary.isCached || ctx.offline,
      'fetchedAt': summary.fetchedAt?.toIso8601String(),
      'electricity': ?electricity,
    };
    return CliCommandResult(
      data,
      meta: {
        'source': ctx.offline || (balanceCardOnly && summary.isCached)
            ? 'cache'
            : summary.source.name,
      },
      human: [
        humanBalance,
        if (!balanceCardOnly)
          summary.canOpenRecharge
              ? '${NetFeeSummary.rechargeLabel}：sjxufe ${rechargeOptionsArgv.join(' ')}'
              : '${NetFeeSummary.rechargeLabel}：暂无可用网费账号',
        if (liveSourceSetup != null) ...[
          liveSourceSetup,
          '${summary.liveSourceActionLabel}：sjxufe ${guidGuideArgv.join(' ')}',
        ],
        if (recordsSection != null) ...[
          recordsSection.title,
          ?recordsSection.updateText,
          ?recordsSection.emptyText,
          for (final record in summary.records)
            _recordLine(record.display),
        ],
      ].join('\n'),
    );
  }

  String _recordLine(({String title, String paidAtText, String amountText}) display) =>
      '${display.title} · ${display.paidAtText} · ${display.amountText}';

  Map<String, Object?> _recordJson(NetFeeRecord record) {
    final display = record.display;
    return {
      'payId': record.payId,
      'businessType': record.businessType,
      'feeType': record.feeType,
      'amountYuan': record.payMoney,
      'paidAt': record.paidAt.toIso8601String(),
      'remark': record.remark,
      'display': {
        'title': display.title,
        'paidAtText': display.paidAtText,
        'amountText': display.amountText,
      },
    };
  }
}
