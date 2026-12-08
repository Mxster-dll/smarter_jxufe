/// AA ledger application operations shared by the GUI and CLI.
library;

import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/aa/data/aa_store.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_deletion.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_expense_editor.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_member_editor.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_models.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_settlement.dart';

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

  /// Read the account ledger with its settlement, without exposing storage.
  Future<AaData> readLedger() => store.loadLedger();

  /// Read member form defaults without creating or changing a member.
  Future<AaMemberDraft> memberEditor({String? memberId}) async =>
      memberId == null
          ? const AaMemberDraft()
          : AaMemberDraft.of(_memberById(memberId, await store.loadMembers()));

  Future<AaMember> addMember({
    required String name,
    String studentNo = '',
    String className = '',
  }) async {
    final cleanName = name.trim();
    if (!AaMemberDraft.canSaveName(cleanName)) _invalid('成员姓名不能为空。');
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
    if (!AaMemberDraft.canSaveName(cleanName)) _invalid('成员姓名不能为空。');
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

  Future<AaMemberDeletion> previewMemberDeletion(String id) async {
    final members = await store.loadMembers();
    return _planMemberDeletion(id, members);
  }

  AaMember _memberById(String id, List<AaMember> members) =>
      members.where((member) => member.id == id).firstOrNull ??
      _notFound('成员不存在：$id');

  Future<AaMemberDeletion> _planMemberDeletion(
    String id,
    List<AaMember> members,
  ) async {
    return AaMemberDeletion.preview(
      member: _memberById(id, members),
      members: members,
      expenses: await store.loadExpenses(),
    );
  }

  /// Rechecks the current ledger even after a frontend displayed a preview.
  Future<void> deleteMember(String id) async {
    final members = await store.loadMembers();
    final plan = await _planMemberDeletion(id, members);
    if (!plan.canDelete) {
      throw const AaApplicationException(
        AaApplicationError.memberIsPayer,
        '该成员垫付了开销，请先修改对应开销的垫付人。',
      );
    }
    await store.saveMembers(members.where((member) => member.id != id).toList());
    await store.saveExpenses(plan.revisedExpenses);
  }

  /// Bulk import/backfill results still pass through the shared persistence seam.
  Future<void> replaceMembers(List<AaMember> members) =>
      store.saveMembers(members);

  /// Read the same prefill used by the expense sheet, without saving a draft.
  Future<AaExpenseEditorDraft> expenseEditor({
    String? expenseId,
    required DateTime now,
  }) async => AaExpenseEditorDraft.create(
    members: await store.loadMembers(),
    initial: expenseId == null
        ? null
        : _expenseById(expenseId, await store.loadExpenses()),
    now: now,
  );

  Future<AaExpense> saveExpense(AaExpense expense) async {
    final title = expense.title.trim();
    if (title.isEmpty) _invalid('开销名称不能为空。');
    if (!expense.amount.isFinite || expense.amountCents <= 0) {
      _invalid('开销金额必须大于 0。');
    }
    final participantIds = await _expenseParticipants(expense.payerId, expense.participantIds);
    if (expense.id.trim().isEmpty) _invalid('开销 ID 不能为空。');
    final expenses = [...await store.loadExpenses()];
    final normalized = expense.copyWith(
      title: title,
      participantIds: participantIds,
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

  /// Preview the split without reading or replacing saved expenses.
  Future<List<AaShare>> previewExpenseShares({
    required int amountCents,
    required String payerId,
    required List<String> participantIds,
  }) async {
    if (amountCents <= 0 || aaCentsOf(aaYuanOf(amountCents)) != amountCents) {
      _invalid('开销金额必须大于 0，且能够按分准确保存。');
    }
    final orderedIds = await _expenseParticipants(payerId, participantIds);
    return aaSplitCents(amountCents, orderedIds);
  }

  Future<List<String>> _expenseParticipants(String payerId, List<String> participants) async {
    final members = await store.loadMembers();
    final memberIds = {for (final member in members) member.id};
    if (!memberIds.contains(payerId)) {
      _invalid('垫付人必须是账本成员。');
    }
    final participantIds = participants.toSet();
    if (participantIds.isEmpty || !memberIds.containsAll(participantIds)) {
      _invalid('至少选择一位账本成员参与分摊。');
    }
    return [for (final id in memberIds) if (participantIds.contains(id)) id];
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

  Future<AaExpenseDeletion> previewExpenseDeletion(String id) async =>
      AaExpenseDeletion(_expenseById(id, await store.loadExpenses()));

  AaExpense _expenseById(String id, List<AaExpense> expenses) =>
      expenses.where((expense) => expense.id == id).firstOrNull ??
      _notFound('开销不存在：$id');

  Future<void> deleteExpense(String id) async {
    final expenses = await store.loadExpenses();
    _expenseById(id, expenses);
    await store.saveExpenses(expenses.where((expense) => expense.id != id).toList());
  }

  Never _invalid(String message) =>
      throw AaApplicationException(AaApplicationError.invalid, message);

  Never _notFound(String message) =>
      throw AaApplicationException(AaApplicationError.notFound, message);
}

String _uuid() => const Uuid().v4();
