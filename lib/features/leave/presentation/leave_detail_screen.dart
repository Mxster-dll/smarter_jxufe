import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_process_lineage.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_proof_screen.dart';
import 'package:smarter_jxufe/design/app_theme.dart';

/// 请假单详情（只读）：基本信息 + 审批时间线。
class LeaveDetailScreen extends ConsumerWidget {
  const LeaveDetailScreen({super.key, required this.instanceId, this.title});

  /// 流程实例 id（getApplicationForLeaveInfo 参数）。
  final String instanceId;

  /// 列表页标题（事由），用于 AppBar 副标题。
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final bundleAsync = ref.watch(leaveDetailBundleProvider(instanceId));

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('请假详情', style: TextStyle(fontSize: 17)),
            if (title != null && title!.isNotEmpty)
              Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(leaveDetailBundleProvider(instanceId));
          await ref.read(leaveDetailBundleProvider(instanceId).future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
          children: [
            ...bundleAsync.when(
              loading: () => const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ],
              error: (e, _) => [
                _errorCard(context, scheme, '加载失败：${friendlyErrorText(e)}'),
              ],
              data: (bundle) => [
                _buildInfoCard(context, scheme, bundle.info),
                // 官方只在审批「同意」后出具电子签章证明；未通过时不摆一个必然
                // 取不到的按钮（口径见 LeaveDetailInfo.hasOfficialProof）。
                if (bundle.info.hasOfficialProof) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('leaveProofOpen'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => LeaveProofScreen(info: bundle.info),
                        ),
                      ),
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('查看请假证明'),
                    ),
                  ),
                ],
                if (bundle.info.reason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildReasonCard(context, scheme, bundle.info),
                ],
                const SizedBox(height: 22),
                _sectionTitle(
                  context,
                  bundle.timeline.status == LeaveApprovalStatus.unavailable
                      ? '审批进度'
                      : '审批进度 · ${bundle.timeline.records.length} 条记录',
                ),
                const SizedBox(height: 10),
                LeaveProcessLineage(timeline: bundle.timeline),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 基本信息卡 ----------

  Widget _buildInfoCard(
    BuildContext context,
    ColorScheme scheme,
    LeaveDetailInfo info,
  ) {
    final statusOk = info.isApproved;
    return _whiteCard(
      context,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.tint(context, scheme.primary, 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.event_available_outlined,
                    size: 22,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${info.leaveType} · ${info.leaveDays} 天',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        info.applyDate.isEmpty ? '' : '申请于 ${info.applyDate}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                _statusChip(context, scheme, statusOk, info.statusName),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              children: [
                _kvRow(
                  scheme,
                  Icons.calendar_month_outlined,
                  '请假时间',
                  _dateRange(info),
                ),
                if (info.leaveNanchang.isNotEmpty)
                  _kvRow(
                    scheme,
                    Icons.location_on_outlined,
                    '是否离昌',
                    info.leaveNanchang,
                  ),
                if (info.classHours.isNotEmpty)
                  _kvRow(
                    scheme,
                    Icons.schedule_outlined,
                    '课假节次',
                    '第 ${info.classHours} 节',
                  ),
                _kvRow(
                  scheme,
                  Icons.house_outlined,
                  '宿舍',
                  info.buildingDormitory.isEmpty ? '—' : info.buildingDormitory,
                ),
                _kvRow(
                  scheme,
                  Icons.badge_outlined,
                  '申请人',
                  '${info.appliedByName}（${info.appliedByUsername}）',
                ),
                if (info.className.isNotEmpty)
                  _kvRow(scheme, Icons.school_outlined, '班级', info.className),
                if (info.deptName.isNotEmpty)
                  _kvRow(
                    scheme,
                    Icons.account_balance_outlined,
                    '学院',
                    info.deptName,
                  ),
                if (info.myPhone.isNotEmpty)
                  _kvRow(scheme, Icons.phone_outlined, '本人电话', info.myPhone),
                if (info.parentPhone.isNotEmpty)
                  _kvRow(
                    scheme,
                    Icons.contacts_outlined,
                    '家长电话',
                    info.parentPhone,
                  ),
                if (info.hasMaterial)
                  _kvRow(scheme, Icons.attachment_outlined, '请假材料', '已上传'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReasonCard(
    BuildContext context,
    ColorScheme scheme,
    LeaveDetailInfo info,
  ) {
    return _whiteCard(
      context,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '请假事由',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              info.reason,
              style: const TextStyle(fontSize: 13.5, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kvRow(ColorScheme scheme, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 16,
            child: Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- 通用小块 ----------

  String _dateRange(LeaveDetailInfo info) {
    if (info.leaveStart.isEmpty) return '—';
    if (info.leaveEnd.isEmpty || info.leaveEnd == info.leaveStart) {
      return info.leaveStart;
    }
    return '${info.leaveStart} 至 ${info.leaveEnd}';
  }

  Widget _statusChip(
    BuildContext context,
    ColorScheme scheme,
    bool ok,
    String status,
  ) {
    final fg = ok ? scheme.primary : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.tint(context, fg, 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.isEmpty ? (ok ? '已同意' : '办理中') : status,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) =>
      appSectionTitle(context, text: text);

  Widget _whiteCard(BuildContext context, {required Widget child}) {
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderOnForeground: false,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _errorCard(BuildContext context, ColorScheme scheme, String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.tint(context, scheme.error, 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.tintBorder(context, scheme.error, 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: scheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
