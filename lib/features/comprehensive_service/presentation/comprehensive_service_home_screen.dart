import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/jh_read_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/second_class_credit_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/volunteer_hours_screen.dart';
import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';
import 'package:smarter_jxufe/features/platform/presentation/platform_selection_screen.dart';

class ComprehensiveServiceHomeScreen extends ConsumerWidget {
  const ComprehensiveServiceHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => const PlatformSelectionScreen(),
              ),
            );
          },
        ),
        title: Text(NativePlatform.comprehensive.title),
        centerTitle: true,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.manage_accounts,
                size: 64,
                color: theme.colorScheme.primary.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                NativePlatform.comprehensive.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '选择要使用的功能',
                style: TextStyle(
                  color: AppColors.textMuted(context),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 48),
              for (final entry in ComprehensiveMenuEntry.values) ...[
                if (entry != ComprehensiveMenuEntry.values.first)
                  const SizedBox(height: 16),
                _buildEntry(context, entry),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEntry(BuildContext context, ComprehensiveMenuEntry entry) {
    final (icon, tone, page) = switch (entry) {
      ComprehensiveMenuEntry.volunteer => (
        Icons.volunteer_activism, PlatformEntryTone.volunteer, const VolunteerHoursScreen(),
      ),
      ComprehensiveMenuEntry.secondClass => (
        Icons.school_outlined, PlatformEntryTone.secondClass, const SecondClassCreditScreen(),
      ),
      ComprehensiveMenuEntry.jhRead => (
        Icons.auto_stories_outlined, PlatformEntryTone.jhRead, const JhReadScreen(),
      ),
    };
    return _buildFunctionButton(
      context,
      icon: icon,
      label: entry.title,
      subtitle: entry.subtitle,
      color: AppColors.tone(context, tone),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
    );
  }

  Widget _buildFunctionButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 280,
      height: 90,
      child: AppCard(
        shape: appCardShape(context),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(kAppCardRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.tint(context, color, 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 26, color: color),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: AppColors.tone(context, Colors.grey[400]!),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
