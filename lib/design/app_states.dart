/// 三态组件（加载 / 空 / 错误）的唯一实现。
///
/// 页面壳、筛选与已有内容先显示；[AppLoadingState] 只占待加载区域。
/// 缓存刷新时保留正文，在区域旁显示 [AppRefreshIndicator]。
/// 设计层不依赖 Riverpod，数据归属与首次/刷新状态由调用方判断。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_theme.dart';

/// 首次加载的区域骨架；紧凑档用于卡片与列表中的一个区块。
class AppLoadingState extends StatelessWidget {
  const AppLoadingState({
    super.key,
    this.message,
    this.compact = false,
    this.padding = const EdgeInsets.all(24),
  });

  final String? message;
  final bool compact;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: message ?? '正在加载内容',
      liveRegion: true,
      child: ExcludeSemantics(
        child: Padding(
          padding: padding,
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SizedBox(
                      width: double.infinity,
                      height: compact ? 56 : 168,
                      child: _LoadingVisual(skeleton: true, compact: compact),
                    ),
                  ),
                  if (message != null) ...[
                    SizedBox(height: compact ? 10 : 14),
                    Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textMuted(context),
                        fontSize: compact ? 12.5 : 13.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻量流光，用于已有内容旁或狭小区域，不拦截交互。
class AppLoadingPulse extends StatelessWidget {
  const AppLoadingPulse({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: const _LoadingVisual(skeleton: false),
  );
}

/// 缓存更新提示；应与原内容同时显示，不覆盖也不淡化正文。
class AppRefreshIndicator extends StatelessWidget {
  const AppRefreshIndicator({
    super.key,
    this.message = '正在更新…',
    this.active = true,
  });

  final String message;
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(
    label: message,
    liveRegion: true,
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active)
            const AppLoadingPulse(size: 18)
          else
            Icon(Icons.cloud_off_outlined,
                size: 18, color: AppColors.textMuted(context)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LoadingVisual extends StatefulWidget {
  const _LoadingVisual({required this.skeleton, this.compact = false});

  final bool skeleton;
  final bool compact;

  @override
  State<_LoadingVisual> createState() => _LoadingVisualState();
}

class _LoadingVisualState extends State<_LoadingVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool _animate = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = !MediaQuery.disableAnimationsOf(context) && TickerMode.of(context);
    if (_animate) {
      if (!_motion.isAnimating) _motion.repeat();
    } else {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _LoadingPainter(
          motion: _motion,
          animate: _animate,
          skeleton: widget.skeleton,
          compact: widget.compact,
          base: scheme.surfaceContainerHighest,
          highlight: scheme.surface,
          accent: scheme.primary,
        ),
      ),
    );
  }
}

class _LoadingPainter extends CustomPainter {
  _LoadingPainter({
    required this.motion,
    required this.animate,
    required this.skeleton,
    required this.compact,
    required this.base,
    required this.highlight,
    required this.accent,
  }) : super(repaint: motion);

  final Animation<double> motion;
  final bool animate;
  final bool skeleton;
  final bool compact;
  final Color base;
  final Color highlight;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..color = skeleton ? base : accent.withValues(alpha: .24);
    if (animate) {
      final x = motion.value * 3 - 1.5;
      paint.shader = LinearGradient(
        begin: Alignment(x - 1, 0),
        end: Alignment(x + 1, 0),
        colors: skeleton
            ? [base, highlight, base]
            : [accent.withValues(alpha: .24), accent, accent.withValues(alpha: .24)],
        stops: const [0, .5, 1],
      ).createShader(Offset.zero & size);
    }
    void bar(double x, double y, double width, double height) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, width, height),
          Radius.circular(height / 3),
        ),
        paint,
      );
    }
    if (!skeleton) {
      bar(0, (size.height - 4) / 2, size.width, 4);
      return;
    }
    final rowHeight = compact ? size.height : size.height / 3;
    for (var i = 0; i < (compact ? 1 : 3); i++) {
      final y = rowHeight * i;
      final iconSize = (rowHeight * .64).clamp(0.0, size.width * .25);
      bar(0, y + rowHeight * .1, iconSize, iconSize);
      final textX = (iconSize + 12).clamp(0.0, size.width);
      final available = size.width - textX;
      bar(textX, y + rowHeight * .16,
          available * (i.isEven ? .62 : .48), rowHeight * .18);
      bar(textX, y + rowHeight * .52, available * .9, rowHeight * .125);
    }
  }

  @override
  bool shouldRepaint(_LoadingPainter oldDelegate) =>
      oldDelegate.animate != animate ||
      oldDelegate.skeleton != skeleton ||
      oldDelegate.compact != compact ||
      oldDelegate.base != base ||
      oldDelegate.highlight != highlight ||
      oldDelegate.accent != accent;
}

/// 出错：图标 + 可选标题 + **人话文案** + 可选重试。
///
/// [error] 直接喂异常对象（`error: (e, _) => AppErrorState(error: e, …)`）——
/// 文案一律经 `friendlyErrorText` 出，**调用方不要再自己拼 `'加载失败：$e'`**
/// （那会把 `Exception: ` 前缀印给用户；要加前缀就写进 [title]）。
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.error,
    this.title,
    this.onRetry,
    this.retryLabel = '重试',
    this.retryKey,
    this.icon = Icons.error_outline,
    this.compact = false,
    this.retryIcon = true,
    this.padding = const EdgeInsets.all(24),
  });

  /// 原始异常 / 错误对象。
  final Object error;

  /// 可选标题（如「加载失败」「成绩取不到」）。为空则只画一句文案。
  final String? title;

  /// 重试回调；为空则**不画按钮**（只读页 / 无重试语义的场景）。
  final VoidCallback? onRetry;

  final String retryLabel;

  /// 重试按钮的 key（有些测试按 key 找按钮，如 `Key('dzjSubRetry')`）——
  /// 迁移旧页面时把它带过来，别让守卫测试红掉。
  final Key? retryKey;

  final IconData icon;

  final bool compact;

  /// 重试按钮是否带刷新图标（长页面里带图标更好找，卡片内建议关）。
  final bool retryIcon;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: compact ? 32 : 48,
              color: AppColors.critical(context),
            ),
            SizedBox(height: compact ? 10 : 16),
            if (title != null) ...[
              Text(title!, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
            ],
            Text(
              friendlyErrorText(error),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textMuted(context),
                fontSize: compact ? 12.5 : null,
              ),
            ),
            if (onRetry != null) ...[
              SizedBox(height: compact ? 14 : 24),
              if (retryIcon)
                FilledButton.tonalIcon(
                  key: retryKey,
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(retryLabel),
                )
              else
                FilledButton.tonal(
                  key: retryKey,
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    foregroundColor: scheme.primary,
                  ),
                  child: Text(retryLabel),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 空数据：可选图标 + 一句灰字 + 可选操作按钮。
///
/// ⚠ 文案要**说清是"没有"还是"没取到"** —— 学习通那轮踩过：把「本轮没扫到」
/// 说成「这门课没有作业」，用户会以为是数据错（见 §30）。拿不准就用
/// `snapshot` 里的 pending/failed 判据换个说法，别硬写「暂无数据」。
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.message,
    this.icon,
    this.action,
    this.compact = false,
    this.padding = const EdgeInsets.all(24),
  });

  final String message;

  /// 可选图标（如 `Icons.inbox_outlined`）；为空则只画文案。
  final IconData? icon;

  /// 可选操作（如「添加材料」按钮）。
  final Widget? action;

  final bool compact;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: compact ? 30 : 40,
                color: AppColors.textMuted(context),
              ),
              SizedBox(height: compact ? 8 : 12),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textMuted(context),
                fontSize: compact ? 12.5 : 13.5,
              ),
            ),
            if (action != null) ...[
              SizedBox(height: compact ? 12 : 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
