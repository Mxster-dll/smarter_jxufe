import 'package:smarter_jxufe/features/aa/domain/aa_models.dart';

/// Initial or edited values for the member form in either frontend.
class AaMemberDraft {
  const AaMemberDraft({
    this.name = '',
    this.studentNo = '',
    this.className = '',
  });

  factory AaMemberDraft.of(AaMember member) => AaMemberDraft(
    name: member.name,
    studentNo: member.studentNo,
    className: member.className,
  );

  final String name;
  final String studentNo;
  final String className;

  bool get canSave => canSaveName(name);

  static bool canSaveName(String name) => name.trim().isNotEmpty;
}
