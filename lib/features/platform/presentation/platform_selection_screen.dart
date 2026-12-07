/// 平台选择器：选完**替换当前页**进入对应平台（2026-09-20 架构审查 ⑦：三条落点都走
/// 「跳转缝」，本文件不再 import 三个 feature 的页面 —— 它们反过来 import 本页做入口，
/// 直接 import 会构成 `ims ⇄ platform` / `comprehensive_service ⇄ platform` 双向环）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';

class PlatformSelectionScreen extends ConsumerWidget {
  const PlatformSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final f = fp(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(NativePlatform.pickerTitle),
        centerTitle: true,
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                NativePlatform.pickerPrompt,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 48),
              for (final platform in NativePlatform.values) ...[
                if (platform != NativePlatform.values.first)
                  const SizedBox(height: 24),
                _buildEntry(context, platform, f),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEntry(
    BuildContext context,
    NativePlatform platform,
    FeatureColors f,
  ) {
    final (icon, color, service) = switch (platform) {
      NativePlatform.ims => (Icons.school, f.schedule, kServiceIms),
      NativePlatform.comprehensive =>
        (Icons.manage_accounts, f.grade, kServiceComprehensive),
      NativePlatform.dataCenter =>
        (Icons.insights, f.courseSelection, kServiceDataCenter),
    };
    return _buildPlatformButton(
      context,
      icon: icon,
      label: platform.title,
      subtitle: platform.subtitle,
      color: color,
      onTap: () => replaceServiceScreen(context, service),
    );
  }

  Widget _buildPlatformButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 280,
      height: 100,
      child: AppCard(
        shape: appCardShape(context),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(kAppCardRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.tint(context, color, 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, size: 30, color: color),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: AppColors.textMuted(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
