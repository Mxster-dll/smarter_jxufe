import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';

/// 空态提示（居中一行灰字 + 图标）。
class ChaoxingEmptyHint extends StatelessWidget {
  const ChaoxingEmptyHint({super.key, required this.text, this.icon = Icons.inbox_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return SingleChildScrollView(
      primary: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: FluentSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: p.textTertiary),
            const SizedBox(height: FluentSpacing.sm),
            Text(
              text,
              textAlign: TextAlign.center,
              style: FluentType.caption.copyWith(
                height: 1.4,
                color: p.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
