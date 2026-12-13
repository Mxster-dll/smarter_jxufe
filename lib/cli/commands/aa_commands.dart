import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/aa/data/aa_application.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_import.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_models.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_settlement.dart';

class AaCommand extends CliCommand {
  @override
  String get name => 'aa';

  @override
  String get summary => '查看和维护 GUI 共用的 AA 账本';

  @override
  String get usage =>
      'sjxufe aa [--account ID] [--cached]\n'
      'sjxufe aa members list|add|edit ID|delete ID|self|import-roommates|backfill [--name NAME] [--student-no NO] [--class CLASS]\n'
      'sjxufe aa expenses list|add|edit ID|delete ID [--title TEXT] [--cents N] '
      '[--payer MEMBER_ID] [--participants ID,ID] [--date YYYY-MM-DD]\n'
      'sjxufe aa members|expenses editor [ID] [--cached]\n'
      'sjxufe aa expenses preview --cents N --payer MEMBER_ID --participants ID,ID [--cached]\n'
      'sjxufe aa members|expenses delete-preview ID [--cached] [--human]\n'
      '  账本与列表的 JSON 含 GUI 同源的 display（成员活动与开销摘要）';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  static const _commonFlags = {
    'account',
    'data-dir',
    'assets-dir',
    'timeout',
    'json',
    'human',
    'verbose',
    'cached',
    'no-refresh',
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final application = await ctx.kernel.aaApplication(account);

    if (args.isNotEmpty) {
      final domain = args.first;
      if (domain == 'members' || domain == 'expenses') {
        if (args.length < 2) throw CliUsageException(usage);
        final action = args[1];
        if (action == 'list' && args.length == 2) {
          return _list(
            await ctx.kernel.aaLedger(account),
            members: domain == 'members',
          );
        }
        try {
          if (action == 'editor') {
            if (args.length > 3 ||
                ctx.options.flags.keys.any(
                  (flag) => !_commonFlags.contains(flag),
                )) {
              throw CliUsageException(usage);
            }
            final id = args.length == 3 ? args[2] : null;
            if (domain == 'members') {
              final draft = await application.memberEditor(memberId: id);
              return CliCommandResult({
                'mode': id == null ? 'create' : 'edit',
                'memberId': id,
                'name': draft.name,
                'studentNo': draft.studentNo,
                'className': draft.className,
                'canSave': draft.canSave,
              }, meta: const {'source': 'local'});
            }
            final draft = await application.expenseEditor(
              expenseId: id,
              now: ctx.now,
            );
            return CliCommandResult(
              draft.toJson(),
              meta: const {'source': 'local'},
            );
          }
          if (domain == 'expenses' && action == 'preview') {
            return await _previewShares(ctx, application);
          }
          if (action == 'delete-preview') {
            if (args.length != 3) throw CliUsageException(usage);
            return await _previewDeletion(
              application,
              args[2],
              members: domain == 'members',
            );
          }
          if (ctx.offline) {
            throw CliUsageException('AA 写操作不能与 --cached 一起使用。');
          }
          if (domain == 'members') {
            if (args.length == 2 && action == 'self') {
              final directory = await ctx.kernel.aaDirectoryApplication(account);
              final result = await directory.addSelf();
              final selfMember = result.self.name.isEmpty
                  ? null
                  : result.import.members
                        .where(
                          (member) =>
                              aaMemberNameKey(member.name) ==
                              aaMemberNameKey(result.self.name),
                        )
                        .firstOrNull;
              return CliCommandResult({
                'action': result.import.changed ? 'added' : 'unchanged',
                'summary': result.summary,
                'self': {
                  'name': result.self.name,
                  'studentNo': result.self.studentNo,
                  'className': result.self.className,
                  'member': selfMember?.toJson(),
                },
                'members': [
                  for (final member in result.import.members) member.toJson(),
                ],
              });
            }
            if (args.length == 2 && action == 'import-roommates') {
              final directory = await ctx.kernel.aaDirectoryApplication(account);
              final result = await directory.importRoommates();
              return CliCommandResult({
                'action': result.result?.changed == true ? 'imported' : 'unchanged',
                'summary': result.summary,
                'hasRoommates': result.hasRoommates,
                'selfAdded': result.result?.selfAdded ?? false,
                'roommateAdded': result.result?.roommateAdded ?? 0,
                'roommateSkipped': result.result?.roommateSkipped ?? 0,
                'members': [
                  for (final member in result.result?.members ?? const <AaMember>[])
                    member.toJson(),
                ],
              }, meta: const {'source': 'data-center'});
            }
            if (args.length == 2 && action == 'backfill') {
              final directory = await ctx.kernel.aaDirectoryApplication(account);
              final result = await directory.backfill();
              return CliCommandResult({
                'action': result.changed ? 'backfilled' : 'unchanged',
                'summary': result.summary,
                'filled': result.filled,
                'members': [for (final member in result.members) member.toJson()],
              }, meta: const {'source': 'data-center'});
            }
            return await _members(ctx, application, args, action);
          }
          return await _expenses(ctx, application, args, action);
        } on AaApplicationException catch (error) {
          switch (error.code) {
            case AaApplicationError.invalid:
            case AaApplicationError.memberIsPayer:
              throw CliUsageException(error.message);
            case AaApplicationError.notFound:
              throw CliException(CliErrorCode.unavailable, error.message);
          }
        }
      }
      throw CliUsageException(usage);
    }
    return _list(await ctx.kernel.aaLedger(account));
  }

  Future<CliCommandResult> _previewShares(CliRunContext ctx, AaApplication application) async {
    const flags = {..._commonFlags, 'cents', 'payer', 'participants'};
    if (ctx.options.rest.length != 2 || ctx.options.flags.keys.any((flag) => !flags.contains(flag))) {
      throw CliUsageException(usage);
    }
    final cents = _requiredCents(ctx);
    final payer = _required(ctx, 'payer');
    final shares = await application.previewExpenseShares(
      amountCents: cents, payerId: payer, participantIds: _requiredIds(ctx, 'participants'),
    );
    final message = aaExpenseShareText(cents, shares.length);
    return CliCommandResult({
      'previewOnly': true,
      'amountCents': cents,
      'payerId': payer,
      'message': message,
      'shares': [for (final share in shares) {'memberId': share.memberId, 'cents': share.cents}],
    }, meta: const {'source': 'local'}, human: [
      message,
      for (final share in shares) '${share.memberId}  ${aaMoney(share.cents)}',
    ].join('\n'));
  }

  Future<CliCommandResult> _previewDeletion(
    AaApplication application,
    String id, {
    required bool members,
  }) async {
    if (members) {
      final plan = await application.previewMemberDeletion(id);
      final data = {
        'previewOnly': true,
        'memberId': plan.member.id,
        'name': plan.member.name,
        'canDelete': plan.canDelete,
        'payerExpenseIds': plan.payerExpenseIds,
        'resplitExpenseIds': plan.resplitExpenseIds,
        'unsettledExpenseIds': plan.unsettledExpenseIds,
        'title': plan.title,
        'message': plan.message,
      };
      return CliCommandResult(
        data,
        meta: const {'source': 'local'},
        human: [plan.title, plan.message].join('\n'),
      );
    }
    final plan = await application.previewExpenseDeletion(id);
    final data = {
      'previewOnly': true,
      'expenseId': plan.expense.id,
      'expenseTitle': plan.expense.title,
      'amountCents': plan.expense.amountCents,
      'canDelete': true,
      'title': plan.title,
      'message': plan.message,
    };
    return CliCommandResult(
      data,
      meta: const {'source': 'local'},
      human: [plan.title, plan.message].join('\n'),
    );
  }

  Future<CliCommandResult> _list(
    AaData ledger, {
    bool? members,
  }) async {
    if (members == true) {
      return CliCommandResult({
        'members': [
          for (final member in ledger.members) _memberRow(ledger, member),
        ],
      }, meta: const {'source': 'local'});
    }
    if (members == false) {
      return CliCommandResult({
        'expenses': [
          for (final expense in aaSortedExpenses(ledger.expenses))
            _expenseRow(ledger, expense),
        ],
      }, meta: const {'source': 'local'});
    }
    final settlement = ledger.settlement;
    return CliCommandResult({
      'members': [
        for (final member in ledger.members) _memberRow(ledger, member),
      ],
      'expenses': [
        for (final expense in aaSortedExpenses(ledger.expenses))
          _expenseRow(ledger, expense),
      ],
      'settlement': {
        'totalCents': settlement.totalCents,
        'expenseCount': settlement.expenseCount,
        'settled': settlement.settled,
        'balances': [
          for (final balance in settlement.balances)
            {
              'memberId': balance.memberId,
              'paidCents': balance.paidCents,
              'shareCents': balance.shareCents,
              'netCents': balance.netCents,
              'paidCount': balance.paidCount,
              'joinCount': balance.joinCount,
            },
        ],
        'transfers': [
          for (final transfer in settlement.transfers)
            {
              'fromId': transfer.fromId,
              'toId': transfer.toId,
              'cents': transfer.cents,
            },
        ],
      },
    }, meta: const {'source': 'local'});
  }

  Map<String, Object?> _memberRow(AaData ledger, AaMember member) {
    final activity = ledger.memberActivity(member.id);
    return {
      ...member.toJson(),
      'display': {
        'detail': member.detail,
        'paidCount': activity.paidCount,
        'joinCount': activity.joinCount,
        'summary': activity.summary,
      },
    };
  }

  Map<String, Object?> _expenseRow(AaData ledger, AaExpense expense) {
    final row = ledger.expenseRow(expense);
    return {
      ...expense.toJson(),
      'amountCents': expense.amountCents,
      'display': {
        'payerName': row.payerName,
        'participantCount': row.participantCount,
        'summary': row.summary,
        'amountText': row.amountText,
      },
    };
  }

  Future<CliCommandResult> _members(
    CliRunContext ctx,
    AaApplication application,
    List<String> args,
    String action,
  ) async {
    if (action == 'add' && args.length == 2) {
      final member = await application.addMember(
        name: _required(ctx, 'name'),
        studentNo: ctx.options.optOr('student-no', ''),
        className: ctx.options.optOr('class', ''),
      );
      return CliCommandResult({'action': 'added', 'member': member.toJson()});
    }
    if (action == 'edit' && args.length == 3) {
      final id = args[2];
      final old = await application.memberEditor(memberId: id);
      final member = await application.updateMember(
        id: id,
        name: ctx.options.optOr('name', old.name),
        studentNo: ctx.options.optOr('student-no', old.studentNo),
        className: ctx.options.optOr('class', old.className),
      );
      return CliCommandResult({'action': 'updated', 'member': member.toJson()});
    }
    if (action == 'delete' && args.length == 3) {
      await application.deleteMember(args[2]);
      return CliCommandResult({'action': 'deleted', 'memberId': args[2]});
    }
    throw CliUsageException(usage);
  }

  Future<CliCommandResult> _expenses(
    CliRunContext ctx,
    AaApplication application,
    List<String> args,
    String action,
  ) async {
    if (action == 'add' && args.length == 2) {
      final expense = await application.addExpense(
        title: _required(ctx, 'title'),
        amountCents: _requiredCents(ctx),
        payerId: _required(ctx, 'payer'),
        participantIds: _requiredIds(ctx, 'participants'),
        date: _date(ctx, ctx.now),
        createdAt: ctx.now,
      );
      return CliCommandResult({
        'action': 'added',
        'expense': {...expense.toJson(), 'amountCents': expense.amountCents},
      });
    }
    if (action == 'edit' && args.length == 3) {
      final id = args[2];
      final old = (await application.store.loadExpenses())
          .where((expense) => expense.id == id)
          .firstOrNull;
      if (old == null) {
        throw CliException(CliErrorCode.unavailable, '开销不存在：$id');
      }
      final cents = ctx.options.has('cents')
          ? _requiredCents(ctx)
          : old.amountCents;
      final expense = await application.saveExpense(
        old.copyWith(
          title: ctx.options.optOr('title', old.title),
          amount: aaYuanOf(cents),
          payerId: ctx.options.optOr('payer', old.payerId),
          participantIds: ctx.options.has('participants')
              ? _requiredIds(ctx, 'participants')
              : old.participantIds,
          date: ctx.options.has('date') ? _date(ctx, old.date) : old.date,
        ),
      );
      return CliCommandResult({
        'action': 'updated',
        'expense': {...expense.toJson(), 'amountCents': expense.amountCents},
      });
    }
    if (action == 'delete' && args.length == 3) {
      await application.deleteExpense(args[2]);
      return CliCommandResult({'action': 'deleted', 'expenseId': args[2]});
    }
    throw CliUsageException(usage);
  }

  String _required(CliRunContext ctx, String flag) {
    final value = ctx.options.opt(flag)?.trim();
    if (value == null || value.isEmpty) {
      throw CliUsageException('--$flag 必须提供非空值。');
    }
    return value;
  }

  int _requiredCents(CliRunContext ctx) {
    final value = ctx.options.intOpt('cents');
    if (value == null || value <= 0) {
      throw CliUsageException('--cents 必须是大于 0 的整数（单位：分）。');
    }
    if (aaCentsOf(aaYuanOf(value)) != value) {
      throw CliUsageException('--cents 必须能够按分准确保存。');
    }
    return value;
  }

  List<String> _requiredIds(CliRunContext ctx, String flag) {
    final value = _required(ctx, flag);
    final ids = value.split(',').map((id) => id.trim()).toSet().toList();
    if (ids.any((id) => id.isEmpty)) {
      throw CliUsageException('--$flag 必须是逗号分隔的成员 ID。');
    }
    return ids;
  }

  DateTime _date(CliRunContext ctx, DateTime fallback) {
    final raw = ctx.options.opt('date');
    if (raw == null) return aaDay(fallback);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null || aaDateText(parsed) != raw) {
      throw CliUsageException('--date 必须使用 YYYY-MM-DD 格式。');
    }
    return aaDay(parsed);
  }
}

