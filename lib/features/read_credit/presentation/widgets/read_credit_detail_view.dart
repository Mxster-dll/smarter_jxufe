/// 阅读学分明细的通用渲染件（学分平台侧的个人明细表）。
///
/// 平台列名由服务端决定，各 kind 不同（阅读类=书名/完成时间/总阅读时长(秒)/
/// 所属厂商；入馆教育=闯关结束时间/是否通过；信息素养=视频数量/时长(秒)/
/// 完成时间），故按「列名 → 值」通用渲染，并跳过逐行重复的本人身份列。
///
/// 两处共用（用户 2026-09-15 裁定：「取消畅想之星的独立入口…原页面所对应的
/// 数据源不删除，而是把信息归并到畅想之星功能内」）：
/// - `ReadCreditDetailScreen`（普通阅读 / 入馆教育 / 信息素养）；
/// - `CxstarScreen` 的「学分平台 · 经典阅读明细」节（经典阅读不再从蛟湖阅读
///   进入原明细页，数据改为在畅想之星页内展示）。
///
/// ⚠ 输出的是 **Column（自身不滚动）**，调用方负责放进自己的滚动容器
/// （`ListView` / `SingleChildScrollView`）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';

class ReadCreditDetailView extends StatelessWidget {
  const ReadCreditDetailView({super.key, required this.detail, this.onRefresh});

  final ReadCreditDetail detail;

  /// 刷新回调；为 null 时不显示刷新按钮。
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highlights = detail.summary.highlights;
    final identity = detail.identity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                detail.recordCountText,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onRefresh != null)
              IconButton(
                tooltip: '刷新',
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh, size: 18),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (highlights.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final text in highlights)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.tint(
                      context,
                      fp(context).cardAccent,
                      0.10,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: fp(context).cardAccent,
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (identity.isNotEmpty) ...[
          const SizedBox(height: 12),
          _card(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final entry in identity)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 58,
                          child: Text(
                            entry.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            entry.value,
                            style: const TextStyle(fontSize: 12, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final record in detail.records) ...[
          _rowCard(context, record),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _rowCard(
    BuildContext context,
    ReadCreditDetailRecord record,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.bookmark_outline,
                size: 16,
                color: fp(context).cardAccent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  record.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
          if (record.fields.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final entry in record.fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        entry.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        entry.value,
                        style: const TextStyle(fontSize: 12, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

Widget _card(BuildContext context, {required Widget child}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    decoration: BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.hairline(context, 0.6)),
    ),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: child,
  );
}
