/// 学习通 · 全部通知（二级页）。
///
/// 点一条通知进**独立详情页**（`openChaoxingNoticeDetail` → `chaoxing_notice_detail_screen.dart`，
/// 2026-10-11 从弹窗改成页面；主页「通知消息」区块与「通知里的作业提醒」卡共用同一个入口）。
/// **不做「标记已读」**：本模块是只读接入，任何写操作都得先在 AGENTS 里立案（见模块 README）。
///
/// 2026-10-11 起整页 Fluent（§13）：`FluentPageBackground` + 行间 `FluentDivider`，
/// 行件本身与主页共用（`ChaoxingNoticeRow`，内部已是 `FluentTappableRow`）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';

/// 全部通知页。
class ChaoxingNoticesScreen extends ConsumerWidget {
  const ChaoxingNoticesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull;
    final now = DateTime.now();
    final notices = snapshot?.notices ?? const [];
    final available = snapshot?.noticesAvailable ?? true;

    return Scaffold(
      appBar: AppBar(title: const Text('通知消息'), centerTitle: true),
      body: FluentPageBackground(
        maxContentWidth: 1000,
        child: notices.isEmpty
            ? Center(
                child: ChaoxingEmptyHint(
                  text: available ? '暂时没有通知' : '通知暂不可用（本次会话没取到收件箱 token）',
                  icon: Icons.notifications_none,
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  FluentSpacing.lg,
                  FluentSpacing.sm,
                  FluentSpacing.lg,
                  32,
                ),
                itemCount: notices.length,
                separatorBuilder: (_, _) => const FluentDivider(
                  indent: FluentSpacing.md,
                  endIndent: FluentSpacing.md,
                ),
                itemBuilder: (context, i) => ChaoxingNoticeRow(
                  notice: notices[i],
                  now: now,
                  snippetLength: 120,
                  onTap: () => openChaoxingNoticeDetail(context, notices[i]),
                ),
              ),
      ),
    );
  }
}
