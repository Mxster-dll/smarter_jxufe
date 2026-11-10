import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';

/// 题干与答案放在同一张卡；控制器由作业编辑会话持有。
class ChaoxingWorkQuestionCard extends StatelessWidget {
  const ChaoxingWorkQuestionCard({super.key, required this.question,
    required this.controller, required this.onChanged, this.enabled = true});

  final ChaoxingWorkQuestion question;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final kind = question.typeName.isNotEmpty ? question.typeName : question.label;
    return FluentCard(padding: const EdgeInsets.all(FluentSpacing.lg), child:
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center, children: [
          FluentTag(text: '第 ${question.index} 题', tone: p.accent,
            background: p.accentSubtle),
          if (kind.isNotEmpty) Text(kind,
            style: FluentType.caption.copyWith(color: p.textTertiary)),
        ]),
        const SizedBox(height: FluentSpacing.md),
        SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final stem in question.stems)
              Padding(padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
                child: Text(stem, style: FluentType.body.copyWith(
                  height: 1.6, color: p.textPrimary))),
            for (final option in question.options)
              Padding(padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
                child: Text('· $option', style: FluentType.body.copyWith(
                  height: 1.6, color: p.textSecondary))),
          ])),
        const SizedBox(height: FluentSpacing.md),
        Text(question.answered ? '我的作答（学习通上已存的）' : '我的作答',
          style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
        const SizedBox(height: FluentSpacing.sm),
        TextField(
          key: Key('chaoxingAnswerField_${question.id}'),
          controller: controller,
          enabled: enabled,
          minLines: 3, maxLines: 10,
          style: FluentType.body.copyWith(height: 1.5, color: p.textPrimary),
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: question.answered ? '可修改后重新提交' : '在这里作答',
            filled: true, fillColor: p.controlDefault,
            contentPadding: const EdgeInsets.all(FluentSpacing.md),
            border: OutlineInputBorder(borderRadius: FluentRadius.controlAll,
              borderSide: BorderSide(color: p.strokeControlDefault)),
            enabledBorder: OutlineInputBorder(borderRadius: FluentRadius.controlAll,
              borderSide: BorderSide(color: p.strokeControlDefault)),
            focusedBorder: OutlineInputBorder(borderRadius: FluentRadius.controlAll,
              borderSide: BorderSide(color: p.accent)),
          ),
        ),
      ]));
  }
}
