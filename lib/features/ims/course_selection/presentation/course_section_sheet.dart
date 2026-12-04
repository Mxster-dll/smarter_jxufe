/// 选课确认面板 —— 选教学班 + 是否买教材 + 提交（教务原生的「选课-课程名」弹窗）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_repository.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_session_provider.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_confirmation.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';

Future<void> showCourseSectionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required OptionalCourseQuery query,
  required OptionalCourse course,
  required SelectionSession session,
}) {
  final account = ref.read(imsSessionProvider).account;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CourseSectionSheet(
      query: query, course: course, session: session, account: account,
    ),
  );
}

class _CourseSectionSheet extends ConsumerStatefulWidget {
  const _CourseSectionSheet({
    required this.query,
    required this.course,
    required this.session,
    required this.account,
  });

  final OptionalCourseQuery query;
  final OptionalCourse course;
  final SelectionSession session;
  final String account;

  @override
  ConsumerState<_CourseSectionSheet> createState() =>
      _CourseSectionSheetState();
}

class _CourseSectionSheetState extends ConsumerState<_CourseSectionSheet> {
  CourseSection? _section;
  bool? _buyBook = selectionFormDefaults.buyBook;
  bool _isCx = selectionFormDefaults.retake;
  bool _isYxtj = selectionFormDefaults.recommendSelection;
  bool _allowTimeConflict = selectionFormDefaults.allowTimeConflict;
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = CourseSectionQuery(
      channel: widget.query.channel,
      internalCode: widget.course.internalCode,
      courseName: widget.course.name,
      scope: widget.query.scope,
    );
    final sectionsAsync = ref.watch(courseSectionsProvider(query));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              geCardTitle(
                context,
                text: '选课 · ${widget.course.name}',
                accent: fp(context).cardAccent,
                trailing: Text(
                  [
                    if (widget.course.credits != null)
                      '${geFmt(widget.course.credits!)} 学分',
                    if (widget.course.totalHours != null)
                      '${widget.course.totalHours} 学时',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
              ),
              if (widget.session.lcmc.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${widget.session.xnxqDesc} · ${widget.session.lcmc}',
                    style: TextStyle(fontSize: 12, color: scheme.outline),
                  ),
                ),
              const SizedBox(height: 10),
              Flexible(
                child: sectionsAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      '教学班加载失败：$error',
                      style: TextStyle(fontSize: 12.5, color: scheme.error),
                    ),
                  ),
                  data: (sections) => sections.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            '该课程暂无可选教学班',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.outline,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          child: AppSegmentedControl<String>(
                            axis: Axis.vertical,
                            segments: [
                              for (final section in sections)
                                ButtonSegment(
                                  value: section.classCode,
                                  label: _sectionOption(context, section),
                                  tooltip: _sectionDetails(section),
                                ),
                            ],
                            selected: {
                              if (_section != null) _section!.classCode,
                            },
                            onSelectionChanged: (selection) => setState(() {
                              _section = sections.firstWhere(
                                (e) => e.classCode == selection.single,
                                orElse: () => sections.first,
                              );
                            }),
                          ),
                        ),
                ),
              ),
              const Divider(height: 20),
              _buyBookRow(context),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _isCx,
                title: const Text('重修', style: TextStyle(fontSize: 13.5)),
                onChanged: (value) => setState(() => _isCx = value),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _isYxtj,
                title: const Text('允许调剂', style: TextStyle(fontSize: 13.5)),
                onChanged: (value) => setState(() => _isYxtj = value),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _allowTimeConflict,
                title: const Text('允许时间冲突', style: TextStyle(fontSize: 13.5)),
                onChanged: (value) =>
                    setState(() => _allowTimeConflict = value),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(
                    _submitting
                        ? '提交中…'
                        : widget.session.open
                        ? '提交选课'
                        : '不在选课时间',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _sectionDetails(CourseSection section) {
    final details = <String>[
      if (section.teacher.isNotEmpty) section.teacher,
      if (section.timePlace.isNotEmpty) section.timePlace,
      if (section.campus.isNotEmpty) section.campus,
      if (section.enrolled.isNotEmpty) '已选 ${section.enrolled}',
      if (section.limit.isNotEmpty) '限选 ${section.limit}',
    ];
    return details.join(' · ');
  }

  Widget _sectionOption(BuildContext context, CourseSection section) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            section.classCode.isEmpty ? '教学班' : section.classCode,
            if (section.className.isNotEmpty) section.className,
          ].join(' · '),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        if (_sectionDetails(section).isNotEmpty)
          Text(
            _sectionDetails(section),
            style: TextStyle(fontSize: 12, color: scheme.outline),
          ),
      ],
    );
  }

  Widget _buyBookRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        const Text('购买教材', style: TextStyle(fontSize: 13.5)),
        const SizedBox(width: 12),
        Expanded(
          child: AppSegmentedControl<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('是')),
              ButtonSegment(value: false, label: Text('否')),
            ],
            selected: _buyBook == null ? const <bool>{} : {_buyBook!},
            onSelectionChanged: (selection) =>
                setState(() => _buyBook = selection.first),
          ),
        ),
        if (_buyBook == null)
          Text('教务必填', style: TextStyle(fontSize: 11.5, color: scheme.outline)),
      ],
    );
  }

  Future<void> _submit() async {
    final section = _section;
    final buyBook = _buyBook;
    final isCx = _isCx;
    final isYxtj = _isYxtj;
    final allowTimeConflict = _allowTimeConflict;
    if (section == null) {
      _toast('请先选定上课班号');
      return;
    }
    if (buyBook == null) {
      _toast('需选定是否购买教材');
      return;
    }
    if (!widget.session.open) {
      _toast('当前不在选课时间区段');
      return;
    }
    final confirmation = SelectionConfirmation.submit(
      course: widget.course, section: section, buyBook: buyBook,
    );
    var acknowledged = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          icon: const Icon(Icons.school_outlined),
          title: Text(confirmation.title),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(confirmation.courseLabel),
              const SizedBox(height: 6),
              for (final line in confirmation.details) Text(line),
              const Divider(height: 20),
              // ⚠ 强制核对（2026-09-15 退选事故后统一口径）：破坏/写入类操作必须让用户
              // **看着课程名与教学班号**确认一次，不能顺手点确认。
              InkWell(
                onTap: () => setDialogState(() => acknowledged = !acknowledged),
                child: Row(
                  children: [
                    Checkbox(
                      value: acknowledged,
                      onChanged: (value) =>
                          setDialogState(() => acknowledged = value ?? false),
                    ),
                    Expanded(
                      child: Text(
                        confirmation.acknowledgement,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: acknowledged
                  ? () => Navigator.of(dialogContext).pop(true)
                  : null,
              child: const Text('确认选课'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final actions = ref.read(courseSelectionActionsProvider);
      final outcome = await actions.submitAndVerify(
        query: widget.query,
        confirmedSession: widget.session,
        expectedAccount: widget.account,
        course: widget.course,
        section: section,
        buyBook: buyBook,
        isCx: isCx,
        isYxtj: isYxtj,
        allowTimeConflict: allowTimeConflict,
      );
      if (!mounted) return;
      _toast(outcome.message);
      if (outcome.check?.ok == true || outcome.writeAttempted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      _toast(friendlyErrorText(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
