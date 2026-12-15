/// AI 助手对话页。
///
/// 界面口径（与全应用一致）：
/// - 导航栏走 `paneAppBar`（内嵌到侧栏时不画导航栏），body 走 `PaneBody`；
/// - 卡片用 `appCardShape(context)`；
/// - 工具调用轨迹**对用户可见**（「正在查成绩…」）—— 用户拍板的「AI 融入底层」
///   要让人看得见它到底动了什么数据，而不是一个黑箱。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/web/external_url.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/bottom_nav_bar.dart' show bottomNavReservedInset;
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/ai/data/ai_chat_controller.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_store.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_history_clear_confirmation.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_starter_questions.dart';
import 'package:smarter_jxufe/features/ai/presentation/ai_floating_ball.dart';
import 'package:smarter_jxufe/features/ai/presentation/ai_page_launcher.dart';
import 'package:smarter_jxufe/features/ai/presentation/widgets/ai_markdown_view.dart';
import 'package:smarter_jxufe/features/ai/presentation/widgets/ai_write_confirm.dart';
import 'package:smarter_jxufe/design/settings_entry.dart';
import 'package:smarter_jxufe/design/settings_section.dart';

/// 一条历史消息是否要出现在对话流里。
///
/// ⚠ **这是「空卡片」的守卫**（用户 2026-09-19 报「AI 回复中偶尔会出现空卡片」）。
/// 根因：带工具调用的那一轮，assistant 消息的 `content` 常常是**空串** —— OpenAI
/// 协议要求这条消息（连同 `tool_calls`）原样发回端点，而模型在决定调用工具时往往不附
/// 任何文字。它必须留在历史里（抽掉会让端点直接 400），但**不该画出来**：画出来就是
/// 一张只有内边距的空卡片，每查一次工具多一张。它查了什么由 `_TraceStrip` 表达 ——
/// 那正是「让用户看得见 AI 动了哪些数据」的设计。
///
/// 顺带挡掉 `tool` 与 `system`（前者由轨迹条代表，后者是提示词）。
/// 单独抽成函数是为了能单测：规则藏在 `build` 里就只能靠 widget 测试碰运气。
bool aiShouldRenderMessage(AiChatMessage m) => m.isVisibleInTranscript;

/// 复制一段文本到系统剪贴板 + 轻提示。
///
/// 用户 2026-09-27：「我希望 ai 的回答与我的提问可以一键复制」——
/// 气泡里虽然有 `SelectionArea`（可手动框选），但触摸端框选又慢又容易选歪，
/// 所以每条消息配一颗显式按钮（与代码块那颗「复制代码」同形制）。
Future<void> _copyText(BuildContext context, String text, String done) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(done), duration: const Duration(seconds: 1)),
  );
}

/// 消息下方那颗「复制」小按钮。
class _CopyButton extends StatelessWidget {
  final String text;
  final String tooltip;
  final String done;

  const _CopyButton({
    required this.text,
    required this.tooltip,
    required this.done,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      iconSize: 15,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 26),
      padding: EdgeInsets.zero,
      color: scheme.onSurfaceVariant,
      icon: const Icon(Icons.copy_all_outlined),
      onPressed: () => _copyText(context, text, done),
    );
  }
}

class AiChatScreen extends ConsumerStatefulWidget {
  const AiChatScreen({super.key, this.slot});

  /// 底栏圆钮槽位（`'left'` / `'right'`）—— 由**从底栏圆钮进来的那条路**传
  /// （`main.dart` 的 `registerBottomNavAction(kBottomNavAi, …)`）。
  ///
  /// ⚠ 为什么需要它（2026-10-11 实测 · 用户报「左右圆没有正常变色」）：
  /// 圆钮的高亮靠「打开的那一页**声明槽位**」（`BottomNavClaim(slot: …)`），
  /// 而本页原来**一个声明都没有** → 它的路由上永远是空的 → `activeSlot` 恒为 null →
  /// **左右圆钮永远不变色**（中间三格能变是因为它们各自 `claim(id: …)`）。
  /// 从别处进来的（悬浮球 / 首页宫格 / 设置页入口）不传 `slot` —— 那几条路本来就不经过底栏，
  /// 不该点亮任何一颗圆钮。
  final String? slot;

  @override
  ConsumerState<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends ConsumerState<AiChatScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _showReasoning = false;

  /// 悬浮球计数器。
  ///
  /// ⚠ **必须在 `initState` 里把它取出来存住**：`dispose()` 里再 `ref.read`
  /// 会抛 `Bad state: Cannot use "ref" after the widget was disposed.`
  /// （flutter_riverpod 在 dispose 阶段就废掉 ref 了）。
  StateController<int>? _chatOpen;

  @override
  void initState() {
    super.initState();
    // 对话页开着时隐藏全局悬浮球（避免叠一个重复入口）
    _chatOpen = ref.read(aiChatScreenOpenProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _chatOpen?.state++;
    });
  }

  @override
  void dispose() {
    final open = _chatOpen;
    if (open != null) {
      // ⚠ 这次「减一」**必须推迟到微任务**，不能在 dispose 里直接做 ——
      // 两件事都挡在那里：
      // ① `dispose()` 跑在 `BuildOwner.finalizeTree()`（unmount 阶段），此时
      //    Riverpod 仍处于「widget 树正在构建」状态，`_notifyListeners` 会被它的
      //    调试守卫拦下并抛
      //    `Tried to modify a provider while the widget tree was building.`
      //    （`flutter_riverpod/src/framework.dart` 的 `_debugCanModifyProviders`）
      //    → **值改了，但监听者一个都收不到通知**；
      // ② 即使通知送出去，`SchedulerBinding.schedulerPhase` 那时也是
      //    `persistentCallbacks`，`ensureVisualUpdate()` 在该阶段**不排帧**。
      // 合起来的症状 = 悬浮球隐藏后再也回不来（用户 2026-09-19 报的「电脑端不
      // 显示悬浮球」）。微任务里这两条都已解除（帧的同步阶段已结束）。
      // 对照：`initState` 里那个「加一」放在 `addPostFrameCallback` 里，
      // 跑在 `postFrameCallbacks` 阶段，两条都不犯，所以它一直是好的。
      // 守卫 = `test/ai_floating_ball_test.dart` 的「关掉后回来」。
      scheduleMicrotask(() {
        try {
          if (open.state > 0) open.state--;
          WidgetsBinding.instance.ensureVisualUpdate();
        } catch (_) {
          // provider 已随容器销毁（App 退出 / 测试拆树）→ 没有悬浮球要恢复，
          // 静默收场。`StateController.state` 在容器销毁后会抛
          // `Bad state: Tried to use StateController<int> after 'dispose' was called.`
        }
      });
    }
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;
    _input.clear();
    final controller = ref.read(aiChatControllerProvider);
    // 让输入框先清空、列表先长出用户气泡，再开始跑（体感更快）
    await Future<void>.delayed(Duration.zero);
    await controller.send(text);
    if (mounted) _scrollToEnd();
  }

  Future<void> _clear() async {
    final controller = ref.read(aiChatControllerProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text(AiHistoryClearConfirmation.title),
        content: const Text(AiHistoryClearConfirmation.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AiHistoryClearConfirmation.confirmLabel),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await controller.clear();
    }
  }

  void _openSettings() {
    // 2026-09-20 架构审查 ⑦：走官方入口（`lib/design/settings_entry.dart`），
    // 不再直接 import 设置页 —— 那条边与 settings → ai 的依赖构成双向环。
    openSettings(context, sections: const [SettingsSection.aiAssistant]);
  }

  /// 回答里的 `[文字](链接)` 交给系统浏览器。
  ///
  /// 走全应用统一的外链出口 `externalUrlOpenerProvider`（provider 化的意义就是测试
  /// 能替换掉它，不会真去调起浏览器）；只放行 http/https —— 模型偶尔会编出
  /// `javascript:` / `file:` 之类的 scheme，不能顺手交给系统。
  void _openLink(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return;
    if (uri.scheme != 'http' && uri.scheme != 'https') return;
    unawaited(ref.read(externalUrlOpenerProvider)(uri));
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(aiChatControllerProvider);
    // 切换账号会替换控制器，确认闸门要挂到当前这一个。
    controller.onConfirmWrite = (request) async =>
        mounted && await showAiWriteConfirm(context, request);
    final ready = ref.watch(aiReadyProvider);
    final scheme = Theme.of(context).colorScheme;

    // 从底栏圆钮进来时声明槽位（不传 `slot` 时不声明 —— 那几条路不经过底栏）。
    // ⚠ 用官方入口 `BottomNavClaim`，不要自己往 controller 里塞：声明件的
    // 「延时补报 + dispose 撤回」那套保护是必须的（见 §47.7.2 / §47.9.5）。
    if (widget.slot != null) {
      return BottomNavClaim(
        slot: widget.slot,
        // 已经写死 `slot` 了，就别再吃掉一次性的来源记录
        // （否则真正该认领它的那一页拿不到，见 `consumeOriginSlot` 的注释）。
        consumeOriginSlot: false,
        child: _buildScaffold(context, controller, ready, scheme),
      );
    }
    return _buildScaffold(context, controller, ready, scheme);
  }

  Widget _buildScaffold(
    BuildContext context,
    AiChatController controller,
    bool ready,
    ColorScheme scheme,
  ) {
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('AI助手'),
        actions: [
          if (controller.messages.isNotEmpty)
            IconButton(
              tooltip: '清空对话',
              onPressed: controller.busy ? null : _clear,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: PaneBody(
        child: Column(
          children: [
            Expanded(
              child: !ready && controller.messages.isEmpty
                  ? _NotConfigured(onConfigure: _openSettings)
                  : _buildList(controller, scheme),
            ),
            if (controller.error != null)
              _ErrorBanner(
                message: controller.error!,
                onDismiss: () => ref.read(aiChatControllerProvider).clearError(),
              ),
            _Composer(
              controller: _input,
              focus: _focus,
              busy: controller.busy,
              onSend: _send,
              onStop: () => ref.read(aiChatControllerProvider).cancel(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(AiChatController controller, ColorScheme scheme) {
    final messages = controller.messages;
    final items = <Widget>[];

    if (messages.isEmpty && !controller.busy) {
      items.add(
        _StarterQuestions(
          onPick: (q) {
            _input.text = q;
            _focus.requestFocus();
          },
        ),
      );
    }

    for (final m in messages) {
      if (!aiShouldRenderMessage(m)) continue;
      if (m.role == AiRole.user) {
        items.add(_UserBubble(text: m.content));
      } else {
        items.add(
          _AssistantBubble(
            text: m.content,
            isNotice: m.isError,
            onTapLink: _openLink,
          ),
        );
      }
    }

    if (controller.traces.isNotEmpty) {
      items.add(_TraceStrip(traces: controller.traces));
    }

    for (final degradation in controller.degradations) {
      items.add(_AssistantBubble(
        text: degradation.message,
        isNotice: true,
        onTapLink: _openLink,
      ));
    }

    if (controller.busy) {
      items.add(
        _StreamingBubble(
          text: controller.streamText,
          reasoning: controller.streamReasoning,
          showReasoning: _showReasoning,
          onTapLink: _openLink,
          onToggleReasoning: () =>
              setState(() => _showReasoning = !_showReasoning),
        ),
      );
    }

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: items,
    );
  }
}

// ────────────────────────────── 消息气泡 ──────────────────────────────

class _UserBubble extends StatelessWidget {
  final String text;
  const _UserBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(top: 10, left: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: SelectableText(
              text,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.5,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
        // 复制自己的提问（用户 2026-09-27）。
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 4),
          child: _CopyButton(text: text, tooltip: '复制提问', done: '提问已复制'),
        ),
      ],
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  final String text;
  final bool isNotice;
  final void Function(String url)? onTapLink;

  const _AssistantBubble({
    required this.text,
    this.isNotice = false,
    this.onTapLink,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (isNotice) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, right: 48),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: scheme.onSurfaceVariant,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }
    // 双保险：调用方已经跳过空消息，这里再兜一次 —— 气泡一旦空着就是一张空卡片
    // （只有内边距 + 底 + 描边）。这个守卫让「画出空卡片」在组件层面不可能发生。
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(top: 10, right: 32),
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            decoration: BoxDecoration(
              color: appCardColorOf(scheme),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline(context, 0.6)),
            ),
            // 回答按 markdown 渲染（标题 / 列表 / 表格 / 代码块 / 粗体 / 行内码 / 链接）。
            // 解析与渲染分家：结构在 `domain/ai_markdown.dart`（纯 Dart、可单测）。
            child: AiMarkdownView(
              source: text,
              baseStyle: TextStyle(
                fontSize: 14.5,
                height: 1.6,
                color: scheme.onSurface,
              ),
              onTapLink: onTapLink,
            ),
          ),
        ),
        // 复制这条回答（用户 2026-09-27：「ai 的回答…可以一键复制」）。
        // 复制的是**原文 markdown**，不是渲染后的纯文本 —— 粘到别处还能保留结构。
        Padding(
          padding: const EdgeInsets.only(top: 2, left: 4),
          child: _CopyButton(text: text, tooltip: '复制回答', done: '回答已复制'),
        ),
      ],
    );
  }
}

class _StreamingBubble extends StatelessWidget {
  final String text;
  final String reasoning;
  final bool showReasoning;
  final VoidCallback onToggleReasoning;
  final void Function(String url)? onTapLink;

  const _StreamingBubble({
    required this.text,
    required this.reasoning,
    required this.showReasoning,
    required this.onToggleReasoning,
    this.onTapLink,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = text.trim().isEmpty;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10, right: 32),
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
        decoration: BoxDecoration(
          color: appCardColorOf(scheme),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.hairline(context, 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (empty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '正在思考…',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            else
              AiMarkdownView(
                source: text,
                baseStyle: TextStyle(
                  fontSize: 14.5,
                  height: 1.6,
                  color: scheme.onSurface,
                ),
                onTapLink: onTapLink,
              ),
            if (reasoning.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: onToggleReasoning,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      showReasoning ? Icons.expand_less : Icons.expand_more,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      showReasoning ? '收起思考过程' : '查看思考过程',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (showReasoning)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  // 思考过程也按 markdown 渲染：模型的推理里常用小标题和分点，
                  // 平铺成一坨会很难读（它是折叠的调试视图，用弱化样式即可）。
                  child: AiMarkdownView(
                    source: reasoning,
                    baseStyle: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ────────────────────────────── 工具轨迹 ──────────────────────────────

class _TraceStrip extends StatelessWidget {
  final List<AiToolTrace> traces;

  const _TraceStrip({required this.traces});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10, right: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in traces)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  if (t.running)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: scheme.primary,
                      ),
                    )
                  else
                    Icon(
                      t.ok ? Icons.check_circle_outline : Icons.error_outline,
                      size: 13,
                      color: t.ok
                          ? scheme.primary.withValues(alpha: 0.8)
                          : scheme.error,
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      t.running ? '${t.label}…' : t.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final t in traces)
            if (t.ui?['kind'] == 'navigate' && t.ui?['title'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 4),
                child: _NavigateChip(title: '${t.ui!['title']}'),
              ),
        ],
      ),
    );
  }
}

/// 「打开某页面」按钮 —— 工具只给目标名，真正跳转由用户点击触发。
class _NavigateChip extends StatelessWidget {
  final String title;
  const _NavigateChip({required this.title});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: () => openHomeServiceByTitle(context, title),
        icon: const Icon(Icons.arrow_forward, size: 15),
        label: Text('打开「$title」'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(fontSize: 12.5),
        ),
      ),
    );
  }
}

// ────────────────────────────── 空态 / 错误 / 输入 ──────────────────────────────

class _NotConfigured extends StatelessWidget {
  final VoidCallback onConfigure;
  const _NotConfigured({required this.onConfigure});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_outlined, size: 44, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              '还没配置 AI 接口',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '填一个 OpenAI 兼容的接口地址与 API Key 就能用了。'
              '你的 Key 只存在这台设备上，不会随云同步上传。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onConfigure,
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('去配置'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StarterQuestions extends StatelessWidget {
  final void Function(String question) onPick;
  const _StarterQuestions({required this.onPick});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              '可以这样问',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in kAiStarterQuestions)
                ActionChip(
                  label: Text(q),
                  onPressed: () => onPick(q),
                  labelStyle: const TextStyle(fontSize: 12.5),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 26),
          Center(
            child: Text(
              'AI 会去读你的成绩、课表、学籍与校规来回答；\n'
              '要改设置时会先弹确认框，你不同意就不会动。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _ErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 16, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: onDismiss,
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;
  final Future<void> Function([String? preset]) onSend;
  final VoidCallback onStop;

  const _Composer({
    required this.controller,
    required this.focus,
    required this.busy,
    required this.onSend,
    required this.onStop,
  });

  /// 从系统剪贴板粘贴到光标处（替换当前选区）。
  ///
  /// 用户 2026-09-27：「当前 ai 输入框无法删除与粘贴」—— 与 2026-09-19 那次
  /// 「api-key 要允许粘贴」同源：输入框本身支持 Ctrl+V / 长按，但移动端长按
  /// 弹不出工具条、桌面端焦点一丢就不灵，所以给**显式按钮**（读
  /// `Clipboard.kTextPlain`，两头都稳）。
  Future<void> _paste(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text ?? '';
    if (!context.mounted) return;
    if (pasted.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('剪贴板里没有文本'), duration: Duration(seconds: 2)),
      );
      return;
    }
    final base = controller.text;
    final sel = controller.selection;
    final start = sel.isValid ? sel.start.clamp(0, base.length) : base.length;
    final end = sel.isValid ? sel.end.clamp(start, base.length) : base.length;
    controller.value = TextEditingValue(
      text: base.replaceRange(start, end, pasted),
      selection: TextSelection.collapsed(offset: start + pasted.length),
    );
    focus.requestFocus();
  }

  void _clearInput() {
    controller.clear();
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      // `bottomNavReservedInset` = 窄屏那条悬浮底栏遮住的高度（宽屏恒 0）——
      // 不留白的话输入框会被胶囊压在下面（用户 2026-10-11 的底栏是浮在内容上的）。
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        8 + bottomNavReservedInset(context),
      ),
      decoration: BoxDecoration(
        color: appCardColorOf(scheme),
        border: Border(
          top: BorderSide(color: AppColors.hairline(context, 0.5)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              minLines: 1,
              maxLines: 5,
              // 显式打开（默认就是 true，但「设置 → AI 助手」的 API Key 输入框
              // 当初为同一个毛病也写了这一行 —— 见 docs/agents/05 的「API Key 可粘贴」）。
              enableInteractiveSelection: true,
              textInputAction: TextInputAction.send,
              onSubmitted: busy ? null : (_) => onSend(),
              decoration: InputDecoration(
                hintText: busy ? '正在回答…' : '问点什么，比如「今天谁没课」',
                hintStyle: const TextStyle(fontSize: 13.5),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.hairline(context, 0.7)),
                ),
              ),
              style: const TextStyle(fontSize: 14),
            ),
          ),
          const SizedBox(width: 2),
          _ComposerAction(
            key: const Key('aiComposerPaste'),
            tooltip: '粘贴',
            icon: Icons.content_paste_rounded,
            onPressed: () => _paste(context),
          ),
          // 「清空」只在有字时出现（没字时那颗按钮没有意义，还占宽度）。
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : _ComposerAction(
                    key: const Key('aiComposerClear'),
                    tooltip: '清空输入',
                    icon: Icons.backspace_outlined,
                    onPressed: _clearInput,
                  ),
          ),
          const SizedBox(width: 2),
          busy
              ? IconButton.filledTonal(
                  tooltip: '停止',
                  onPressed: onStop,
                  icon: const Icon(Icons.stop_rounded),
                )
              : IconButton.filled(
                  tooltip: '发送',
                  onPressed: () => onSend(),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
        ],
      ),
    );
  }
}

/// 输入框右侧的小圆按钮（粘贴 / 清空输入）。
class _ComposerAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _ComposerAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 18,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      color: scheme.onSurfaceVariant,
      icon: Icon(icon),
    );
  }
}
