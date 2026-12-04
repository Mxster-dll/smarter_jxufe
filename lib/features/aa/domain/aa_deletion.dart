import 'aa_models.dart';
import 'aa_settlement.dart';

/// Read-only description and exact expense edits for removing a ledger member.
class AaMemberDeletion {
  AaMemberDeletion._({
    required this.member,
    required List<String> payerExpenseIds,
    required List<String> resplitExpenseIds,
    required List<String> unsettledExpenseIds,
    required List<AaExpense> revisedExpenses,
  }) : payerExpenseIds = List.unmodifiable(payerExpenseIds),
       resplitExpenseIds = List.unmodifiable(resplitExpenseIds),
       unsettledExpenseIds = List.unmodifiable(unsettledExpenseIds),
       revisedExpenses = List.unmodifiable(revisedExpenses);

  factory AaMemberDeletion.preview({
    required AaMember member,
    required List<AaMember> members,
    required List<AaExpense> expenses,
  }) {
    final id = member.id;
    final paid = [for (final e in expenses) if (e.payerId == id) e.id];
    final known = {for (final m in members) if (m.id != id) m.id};
    final resplit = <String>[];
    final unsettled = <String>[];
    final revised = <AaExpense>[];
    if (paid.isEmpty) {
      for (final expense in expenses) {
        if (!expense.participantIds.contains(id)) {
          revised.add(expense);
          continue;
        }
        final updated = expense.copyWith(
          participantIds: expense.participantIds.where((p) => p != id).toList(),
        );
        revised.add(updated);
        final counts =
            known.contains(updated.payerId) &&
            aaSplitExpense(updated, known: known).isNotEmpty;
        (counts ? resplit : unsettled).add(updated.id);
      }
    }
    return AaMemberDeletion._(
      member: member,
      payerExpenseIds: paid,
      resplitExpenseIds: resplit,
      unsettledExpenseIds: unsettled,
      revisedExpenses: paid.isEmpty ? revised : expenses,
    );
  }

  final AaMember member;
  final List<String> payerExpenseIds;
  final List<String> resplitExpenseIds;
  final List<String> unsettledExpenseIds;
  final List<AaExpense> revisedExpenses;

  bool get canDelete => payerExpenseIds.isEmpty;

  String get title => canDelete ? '删除「${member.name}」？' : '无法删除';

  String get message {
    if (!canDelete) {
      return '「${member.name}」垫付了 ${payerExpenseIds.length} 笔开销，'
          '删掉这笔钱就没人认账了。请先改掉这些开销的付款人。';
    }
    if (resplitExpenseIds.isEmpty && unsettledExpenseIds.isEmpty) {
      return 'TA 还没有参与任何开销。';
    }
    return [
      if (resplitExpenseIds.isNotEmpty)
        'TA 分摊过的 ${resplitExpenseIds.length} 笔开销会把 TA 移出，'
            '这些钱由其余参与人重新平分。',
      if (unsettledExpenseIds.isNotEmpty)
        '有 ${unsettledExpenseIds.length} 笔开销会把 TA 移出，'
            '记录仍保留，但移除后不再计入结算。',
    ].join();
  }
}

class AaExpenseDeletion {
  const AaExpenseDeletion(this.expense);

  final AaExpense expense;

  String get title => '删除「${expense.title}」？';
  String get message =>
      '这一笔 ${aaMoney(expense.amountCents)} 会从账里去掉，结算随之重算。';
}
