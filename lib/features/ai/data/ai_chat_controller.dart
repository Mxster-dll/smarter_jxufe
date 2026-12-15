/// AI 对话编排层：把「一次提问」变成「用户消息 → 若干轮工具调用 → 最终回答」。
///
/// 这一层**不碰网络细节**（那是 [AiClient]），也**不做界面**。它负责：
/// 1. 维护对话历史（含 assistant 的 tool_calls 与 tool 结果，顺序必须严格配对）；
/// 2. 跑工具循环，并把最多 [AiSettings.maxToolRounds] 轮的上限当闸门
///    （模型偶尔会反复查同一个工具，没有闸门就一直烧 token）；
/// 3. 三条自动降级：端点不认 `stream_options` → 重发；不支持流式 → 转非流式；
///    不支持函数调用 → 转「预取数据塞提示词」（用户拍板的降级口径）；
/// 4. 把工具调用轨迹暴露给界面（用户能看到「它查了什么」）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/data/ai_conversation_runner.dart';
import 'package:smarter_jxufe/features/ai/data/ai_chat_store.dart';
import 'package:smarter_jxufe/features/ai/data/ai_providers.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_store.dart';
import 'package:smarter_jxufe/features/ai/data/ai_snapshot.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/ai/tools/ai_tool.dart';
import 'package:smarter_jxufe/features/ai/tools/tool_registry.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 一次工具调用的轨迹（界面据此显示「正在查询…」与折叠的明细）。
class AiToolTrace {
  final String name;

  /// 给用户看的中文说明（工具自己不知道中文名，这里按名字映射）。
  final String label;
  final Map<String, dynamic> args;
  final bool ok;
  final bool running;
  final String preview;

  /// 工具给界面的结构化数据（如 `{'kind':'navigate','title':'成绩'}`）。
  final Map<String, dynamic>? ui;

  const AiToolTrace({
    required this.name,
    required this.label,
    this.args = const {},
    this.ok = true,
    this.running = false,
    this.preview = '',
    this.ui,
  });

  AiToolTrace copyWith({bool? ok, bool? running, String? preview}) => AiToolTrace(
    name: name,
    label: label,
    args: args,
    ok: ok ?? this.ok,
    running: running ?? this.running,
    preview: preview ?? this.preview,
    ui: ui,
  );

  AiToolTrace withResult(AiToolResult result) => AiToolTrace(
    name: name,
    label: label,
    args: args,
    ok: result.ok,
    running: false,
    preview: _preview(result.content),
    ui: result.ui,
  );
}

/// 对话控制器。
class AiChatController extends ChangeNotifier {
  final Ref _ref;
  final String _account;
  final DateTime Function() clock;
  final AiConversationRunner _runner;

  AiChatController(this._ref, {DateTime Function()? clock})
    : _account = _ref.read(currentAccountProvider),
      clock = clock ?? DateTime.now,
      _runner = AiConversationRunner(
        _ref.read(aiClientProvider),
        clock: clock ?? DateTime.now,
      );

  final List<AiChatMessage> _messages = [];
  final List<AiToolTrace> _traces = [];
  final List<AiConversationDegradation> _degradations = [];

  bool _busy = false;
  bool _clearing = false;
  AiTurnCancellation? _cancellation;
  bool _disposed = false;
  String _streamText = '';
  String _streamReasoning = '';
  String? _error;
  AiUsage _lastUsage = AiUsage.none;

  /// 会话级降级标记（不写回配置 —— 用户下次仍然按自己的设置来）。

  /// 写操作确认回调；界面在 initState 里挂上。没挂 = 一律拒绝（安全默认值）。
  Future<bool> Function(AiWriteRequest request)? onConfirmWrite;

  List<AiChatMessage> get messages => List.unmodifiable(_messages);
  List<AiToolTrace> get traces => List.unmodifiable(_traces);
  List<AiConversationDegradation> get degradations => List.unmodifiable(_degradations);
  bool get busy => _busy || _clearing;
  String get streamText => _streamText;
  String get streamReasoning => _streamReasoning;
  String? get error => _error;
  AiUsage get lastUsage => _lastUsage;
  bool get toolsDisabled => _runner.toolsDisabled;

  /// 是否还没有任何消息（首次进入引导页用）。
  bool get isEmpty => _messages.isEmpty && !_busy;

  bool get _scopeIsActive => !_disposed && _ref.read(currentAccountProvider) == _account;

  /// 载入历史（界面 initState 调用；失败静默）。
  Future<void> restore() async {
    try {
      final saved = await loadAiChat(_account);
      if (saved.isEmpty || !_scopeIsActive) return;
      _messages
        ..clear()
        ..addAll(saved);
      _safeNotify();
    } catch (_) {
      // 历史读不出来不影响使用
    }
  }

  /// 清空对话。
  Future<void> clear() async {
    if (busy || !_scopeIsActive) return;
    _clearing = true;
    _safeNotify();
    try {
      await clearAiChat(_account);
      _messages.clear();
      _traces.clear();
      _degradations.clear();
      _streamText = '';
      _streamReasoning = '';
      _error = null;
      _lastUsage = AiUsage.none;
    } catch (_) {
      _error = '未能清除本机 AI 对话，请稍后重试。';
    } finally {
      _clearing = false;
      _safeNotify();
    }
  }

  /// 停止当前生成。
  void cancel() {
    _cancellation?.cancel();
  }

  /// 关掉错误条。
  void clearError() {
    if (_error == null) return;
    _error = null;
    _safeNotify();
  }

  /// 发一条用户消息并跑到「最终回答」为止。
  Future<void> send(String text) async {
    final input = text.trim();
    if (input.isEmpty || busy || !_scopeIsActive) return;

    final config = _ref.read(aiSettingsStoreProvider).settings.active;
    if (config == null || !config.ready) {
      _error = '还没有配置可用的 AI 接口。请到「设置 → AI 助手」填写供应商、模型与 API Key。';
      _safeNotify();
      return;
    }

    _error = null;
    _traces.clear();
    _degradations.clear();
    final cancellation = _cancellation = AiTurnCancellation();
    _busy = true;
    _messages.add(
      AiChatMessage(
        id: const Uuid().v4(),
        role: AiRole.user,
        content: input,
        createdAt: clock(),
      ),
    );
    _safeNotify();

    try {
      await _runLoop(config, cancellation);
    } catch (e) {
      _error = '对话出错：$e';
    } finally {
      _cancellation = null;
      _busy = false;
      _streamText = '';
      _streamReasoning = '';
      _safeNotify();
      if (_scopeIsActive) unawaited(saveAiChat(_account, _messages));
    }
  }

  /// 工具循环本体。
  Future<void> _runLoop(AiConfig config, AiTurnCancellation cancellation) async {
    final settings = _ref.read(aiSettingsStoreProvider).settings;
    final traceIndexes = <String, int>{};
    final outcome = await _runner.runTurn(
      config: config,
      history: _messages,
      maxToolRounds: settings.maxToolRounds,
      cancellation: cancellation,
      availableTools: () => _scopeIsActive
          ? [for (final tool in availableAiTools(_toolContext())) tool.spec]
          : const [],
      buildDataPack: () async => _scopeIsActive ? buildAiDataPack(_toolContext()) : '',
      buildSystemMessage: ({required toolsEnabled, required dataPack}) async {
        final snapshot = config.includeSnapshot && _scopeIsActive
            ? await AppKernel.instance.offlineAiSnapshot(clock(), studentAccount: _account)
            : '';
        return AiChatMessage(
          id: 'system',
          role: AiRole.system,
          content: aiSystemPrompt(
            snapshot: _scopeIsActive ? snapshot : '',
            dataPack: dataPack,
            toolsEnabled: toolsEnabled,
            extra: config.extraSystemPrompt,
          ),
          createdAt: clock(),
        );
      },
      executeTool: (call) async {
        if (!_scopeIsActive) return AiToolResult.fail('账号已切换。');
        final tool = aiToolByName(call.name);
        if (tool == null) return AiToolResult.fail('工具不存在。');
        return tool.run(_toolContext(), call.args);
      },
      onText: (text) {
        if (text.isEmpty) {
          _streamText = '';
        } else {
          _streamText += text;
        }
        _safeNotify();
      },
      onReasoning: (text) {
        if (text.isEmpty) {
          _streamReasoning = '';
        } else {
          _streamReasoning += text;
        }
        _safeNotify();
      },
      onToolStarted: (call) {
        traceIndexes[call.id] = _traces.length;
        _traces.add(AiToolTrace(
          name: call.name,
          label: aiToolLabel(call.name),
          args: call.args,
          running: true,
        ));
        _safeNotify();
      },
      onToolFinished: (call, result) {
        final index = traceIndexes.remove(call.id);
        if (index == null || index >= _traces.length) return;
        _traces[index] = _traces[index].withResult(result);
        _safeNotify();
      },
      onAssistantMessage: (message) {
        _messages.add(message);
        _safeNotify();
      },
      onToolMessage: (message) {
        _messages.add(message);
        _safeNotify();
      },
      onNotice: _appendNotice,
      newId: () => const Uuid().v4(),
      onDegradation: (degradation) {
        if (!_scopeIsActive) return;
        _degradations.add(degradation);
        _safeNotify();
      },
      onUsage: (usage) => _lastUsage = usage,
    );
    if (outcome.error != null) {
      _error = outcome.error;
      _safeNotify();
    }
  }

  AiToolContext _toolContext() => AiToolContext(
    ref: _ref,
    gate: _GateAdapter((request) async {
      final confirm = onConfirmWrite;
      return _scopeIsActive && confirm != null && await confirm(request) && _scopeIsActive;
    }),
    now: clock(),
  );

  void _appendNotice(String text) {
    _messages.add(
      AiChatMessage(
        id: const Uuid().v4(),
        role: AiRole.assistant,
        content: text,
        createdAt: clock(),
        isError: true, // 本地提示，不发给端点
      ),
    );
    _safeNotify();
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

/// 把可空的确认回调包成 [AiWriteGate]（没挂回调 = 拒绝）。
class _GateAdapter implements AiWriteGate {
  final Future<bool> Function(AiWriteRequest request)? _confirm;

  const _GateAdapter(this._confirm);

  @override
  Future<bool> confirm(AiWriteRequest request) async {
    final fn = _confirm;
    if (fn == null) return false;
    try {
      return await fn(request);
    } catch (_) {
      return false;
    }
  }
}

String _preview(String content) {
  final one = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length <= 120 ? one : '${one.substring(0, 120)}…';
}

/// 对话控制器（**非 autoDispose**：对话页与悬浮球共用同一份历史）。
final aiChatControllerProvider = ChangeNotifierProvider<AiChatController>((ref) {
  // Account changes must discard in-memory messages and stop any pending turn.
  ref.watch(currentAccountProvider);
  final controller = AiChatController(ref);
  unawaited(controller.restore());
  return controller;
});
