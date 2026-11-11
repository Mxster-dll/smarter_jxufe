import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

/// 签到「我的状态」标签。
///
/// ⚠ 三档不能混：
/// - `statusLoaded == false` → **灰标签「状态未知」**（旧缓存或统计接口未给出可识别状态，
///   说成「未签」就是骗人 —— 见 `domain/chaoxing_sign.dart`）；
/// - 签上了（已签 / 代签）→ 绿（Fluent `success`）；
/// - 没签上（未签 / 缺勤 / 已过期）→ 红（Fluent `critical`）；
/// - 其余（请假 / 病假 / 事假 / 迟到 / 早退）→ 警示黄（Fluent `cautionDeep`），都是「有情况」。
class ChaoxingSignStatusChip extends StatelessWidget {
  const ChaoxingSignStatusChip({super.key, required this.sign});

  final ChaoxingSign sign;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final Color fg;
    final Color bg;
    if (!sign.statusLoaded || !sign.status.isKnown) {
      fg = p.textTertiary;
      bg = p.neutralBg;
    } else if (sign.status.isSigned) {
      fg = p.success;
      bg = p.successBg;
    } else if (sign.status.isAbsent) {
      fg = p.critical;
      bg = p.criticalBg;
    } else {
      // 请假 / 迟到 / 早退…都是「有情况」→ 警示黄（WinUI caution 的深色档）。
      fg = p.cautionDeep;
      bg = p.cautionBg;
    }
    return FluentTag(text: chaoxingSignStatusText(sign), tone: fg, background: bg);
  }
}

/// 一条签到（主页「签到记录」区块、「全部签到」页、按课分组共用）。
///
/// [onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 签到详情弹窗
/// （`showChaoxingSignDetail`）。[showCourse] 按课分组时关掉，避免每行重复课程名。
class ChaoxingSignRow extends StatelessWidget {
  const ChaoxingSignRow({
    super.key,
    required this.sign,
    required this.now,
    this.showCourse = true,
    this.onTap,
    this.onQuery,
    this.queryBusy = false,
  });

  final ChaoxingSign sign;
  final DateTime now;
  final bool showCourse;
  final VoidCallback? onTap;
  final VoidCallback? onQuery;
  final bool queryBusy;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final open = sign.isOpenAt(now);
    final unknown = !sign.statusLoaded || !sign.status.isKnown;
    final meta = <String>[
      if (showCourse) sign.courseName,
      chaoxingSignTimeText(sign.startAt, sign.endAt),
      if (sign.attendCount > 0) '签到 ${sign.attendCount} 人',
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    return FluentTappableRow(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        sign.typeName.isEmpty ? '签到' : sign.typeName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: FluentType.bodyStrong.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: FluentSpacing.sm),
                    ChaoxingSignStatusChip(sign: sign),
                  ],
                ),
                const SizedBox(height: FluentSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FluentType.caption.copyWith(color: p.textTertiary),
                      ),
                    ),
                    const SizedBox(width: FluentSpacing.sm),
                    if (open)
                      Text(
                        '进行中',
                        style: FluentType.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: p.accent,
                        ),
                      )
                    else if (sign.signedAt != null)
                      Text(
                        chaoxingSignSignedAtText(sign),
                        style: FluentType.caption.copyWith(color: p.textTertiary),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: p.textTertiary,
              ),
            ),
          ],
          ],
        ),
        if (unknown && onQuery != null) Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: ValueKey('chaoxingSignQuery:${sign.key}'),
            onPressed: queryBusy ? null : onQuery,
            icon: queryBusy
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.manage_search_outlined, size: 18),
            label: Text(queryBusy ? '正在查询…' : '查询我的状态'),
          ),
        ),
      ],
      ),
    );
  }
}
