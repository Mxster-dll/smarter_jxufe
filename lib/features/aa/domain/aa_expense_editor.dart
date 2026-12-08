/// Projection of the AA expense editor defaults shared by GUI and CLI.
library;

import 'aa_models.dart';

/// Editor input in cents; a blank, invalid, or nonpositive value cannot be saved.
int aaExpenseEditorCents(String text) {
  final amount = double.tryParse(text.trim().replaceAll(',', ''));
  if (amount == null || !amount.isFinite || amount <= 0) return 0;
  return aaCentsOf(amount);
}

class AaExpenseEditorDraft {
  const AaExpenseEditorDraft._({
    required this.members,
    required this.title,
    required this.amountText,
    required this.amountCents,
    required this.payerId,
    required this.participantIds,
    required this.date,
    required this.expenseId,
  });

  factory AaExpenseEditorDraft.create({
    required List<AaMember> members,
    required DateTime now,
    AaExpense? initial,
  }) {
    final memberIds = {for (final member in members) member.id};
    final payerId = initial != null && memberIds.contains(initial.payerId)
        ? initial.payerId
        : memberIds.firstOrNull;
    final selected = initial?.participantIds.toSet();
    final amountText = initial?.amount.toStringAsFixed(2) ?? '';
    return AaExpenseEditorDraft._(
      members: List.unmodifiable(members),
      title: initial?.title ?? '',
      amountText: amountText,
      amountCents: initial == null ? null : aaExpenseEditorCents(amountText),
      payerId: payerId,
      participantIds: List.unmodifiable([
        for (final id in memberIds)
          if (selected == null || selected.contains(id)) id,
      ]),
      date: initial?.date ?? aaDay(now),
      expenseId: initial?.id,
    );
  }

  final List<AaMember> members;
  final String title;
  final String amountText;

  /// Null means blank; otherwise this matches the GUI's parsed prefill.
  final int? amountCents;
  final String? payerId;
  final List<String> participantIds;
  final DateTime date;
  final String? expenseId;

  Map<String, Object?> toJson() => {
    'mode': expenseId == null ? 'create' : 'edit',
    'expenseId': expenseId,
    'title': title,
    'amountText': amountText,
    'amountCents': amountCents,
    'payerId': payerId,
    'participantIds': participantIds,
    'date': aaDateText(date),
    'members': [for (final member in members) member.toJson()],
  };
}
