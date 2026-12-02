/// AA ledger application operations shared by the GUI and CLI.
library;

import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/aa/data/aa_store.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_models.dart';

enum AaApplicationError { invalid, notFound, memberIsPayer }

class AaApplicationException extends AppException {
  const AaApplicationException(this.code, super.message);

  final AaApplicationError code;
}

/// Validates and persists AA mutations against the account-scoped ledger.
class AaApplication {
  AaApplication(this.store, {String Function()? newId})
    : _newId = newId ?? _uuid;

  final AaStore store;
  final String Function() _newId;

  Future<AaMember> addMember({
    required String name,
    String studentNo = '',
    String className = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) _invalid('成员姓名不能为空。');
    final members = [...await store.loadMembers()];
    final member = AaMember(
      id: _newId(),
      name: cleanName,
      studentNo: studentNo.trim(),
      className: className.trim(),
    );
    await store.saveMembers([...members, member]);
    return member;
  }

  Future<AaMember> updateMember({
    required String id,
    required String name,
    String studentNo = '',
    String className = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) _invalid('成员姓名不能为空。');
    final members = [...await store.loadMembers()];
    final index = members.indexWhere((member) => member.id == id);
    if (index < 0) _notFound('成员不存在：$id');
    final updated = members[index].copyWith(
      name: cleanName,
      studentNo: studentNo.trim(),
      className: className.trim(),
    );
    members[index] = updated;
    await store.saveMembers(members);
    return updated;
  }

  /// Mirrors GUI behavior: a payer cannot be removed; participation is removed
  /// from expenses and the remaining people split those expenses again.
  Future<void> deleteMember(String id) async {
    final members = await store.loadMembers();
    if (!members.any((member) => member.id == id)) {
      _notFound('成员不存在：$id');
    }
    final expenses = [...await store.loadExpenses()];
    if (expenses.any((expense) => expense.payerId == id)) {
      throw const AaApplicationException(
        AaApplicationError.memberIsPayer,
        '该成员垫付了开销，请先修改对应开销的垫付人。',
      );
    }
    await store.saveMembers(members.where((member) => member.id != id).toList());
    await store.saveExpenses([
      for (final expense in expenses)
        if (expense.participantIds.contains(id))
          expense.copyWith(
            participantIds: expense.participantIds
                .where((memberId) => memberId != id)
                .toList(),
          )
        else
          expense,
    ]);
  }

  /// Bulk import/backfill results still pass through the shared persistence seam.
  Future<void> replaceMembers(List<AaMember> members) =>
      store.saveMembers(members);

  Future<AaExpense> saveExpense(AaExpense expense) async {
    final title = expense.title.trim();
    if (title.isEmpty) _invalid('开销名称不能为空。');
    if (!expense.amount.isFinite || expense.amountCents <= 0) {
      _invalid('开销金额必须大于 0。');
    }
    final members = await store.loadMembers();
    final memberIds = {for (final member in members) member.id};
    if (!memberIds.contains(expense.payerId)) {
      _invalid('垫付人必须是账本成员。');
    }
    final participantIds = expense.participantIds.toSet();
    if (participantIds.isEmpty ||
        participantIds.any((id) => !memberIds.contains(id))) {
      _invalid('至少选择一位账本成员参与分摊。');
    }
    if (expense.id.trim().isEmpty) _invalid('开销 ID 不能为空。');
    final expenses = [...await store.loadExpenses()];
    final normalized = expense.copyWith(
      title: title,
      participantIds: [
        for (final member in members)
          if (participantIds.contains(member.id)) member.id,
      ],
    );
    final index = expenses.indexWhere((item) => item.id == expense.id);
    if (index < 0) {
      expenses.add(normalized);
    } else {
      expenses[index] = normalized;
    }
    await store.saveExpenses(expenses);
    return normalized;
  }

  Future<AaExpense> addExpense({
    required String title,
    required int amountCents,
    required String payerId,
    required List<String> participantIds,
    required DateTime date,
    DateTime? createdAt,
  }) => saveExpense(
    AaExpense(
      id: _newId(),
      title: title,
      amount: aaYuanOf(amountCents),
      payerId: payerId,
      participantIds: participantIds,
      date: aaDay(date),
      createdAt: createdAt ?? DateTime.now(),
    ),
  );

  Future<void> deleteExpense(String id) async {
    final expenses = await store.loadExpenses();
    if (!expenses.any((expense) => expense.id == id)) {
      _notFound('开销不存在：$id');
    }
    await store.saveExpenses(expenses.where((expense) => expense.id != id).toList());
  }

  Never _invalid(String message) =>
      throw AaApplicationException(AaApplicationError.invalid, message);

  Never _notFound(String message) =>
      throw AaApplicationException(AaApplicationError.notFound, message);
}

String _uuid() => const Uuid().v4();
