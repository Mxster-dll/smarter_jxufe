/// Manage the same AI profiles as the GUI without printing private fields.
library;

import 'dart:async';
import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_cli_tools.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/data/ai_conversation_runner.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_storage.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_history_clear_confirmation.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_starter_questions.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:uuid/uuid.dart';

class AiCommand extends CliCommand {
  @override
  String get name => 'ai';

  @override
  String get summary => '管理与 GUI 共用的 AI 配置档，或发起对话';

  @override
  String get usage =>
      'sjxufe ai [status|profiles|presets|starters|use PROFILE_ID|chat [--live|--live-tools] [--live-reasoning] PROMPT...]\n'
      'sjxufe ai create --stdin\n'
      'sjxufe ai profile PROFILE_ID --show-sensitive [--cached] [--human]\n'
      '  JSON 显示单个本机配置档的端点与附加系统提示词；--human 仅输出摘要。\n'
      'sjxufe ai edit PROFILE_ID --stdin [--force]\n'
      'sjxufe ai delete-preview PROFILE_ID [--cached]\n'
      'sjxufe ai delete PROFILE_ID --force\n'
      'sjxufe ai models [PROFILE_ID|--stdin] [--cached]\n'
      'sjxufe ai test [PROFILE_ID|--stdin]\n'
      'sjxufe ai history [MESSAGE_NUMBER] (--account ID | --guest) [--cached] [--human]\n'
      '  MESSAGE_NUMBER 从 1 起，按可见历史顺序取一条；--human 输出该条原文。\n'
      'sjxufe ai clear-history-preview (--account ID | --guest) [--cached]\n'
      'sjxufe ai clear-history (--account ID | --guest) --force\n'
      'sjxufe ai chat (--account ID | --guest) --continue PROMPT...\n'
      '  --guest 选择游客，不使用已保存账号或个人工具；不加 --continue 时不读写历史。\n'
      '  --continue 将所选范围可见的本机对话文字发给当前模型，并保存完整的新一轮。\n'
      '  --with-fallback-context 须显式指定 --account；仅在工具不可用时，把本机本周课表、近期截止事项和综测摘要也发给当前模型。\n'
      '  --live 将临时正文片段写为 stderr JSON 行；最终结果仍走 stdout。\n'
      '  --live-tools 同时输出已开放工具的开始、结束与成功状态，不输出工具参数或结果。\n'
      '  最终 JSON 的 toolTraces 包含本轮已开放工具的名称、动作说明和成败。\n'
      '  请求失败或 Ctrl+C 停止时，JSON 的 error.details.toolTraces（若有）以相同格式列出已完成的工具调用。\n'
      '  --live-reasoning 仅在 stderr 输出供应商返回的临时推理片段，默认关闭；不保存。\n'
      '  生成中按 Ctrl+C 停止；退出码 130，不写入未完成的续聊。\n'
      '  --stdin 从管道或重定向读取一行 UTF-8 JSON，敏感字段不回显。\n'
      '  models/test --stdin 探测未保存的配置，不读取已保存的密钥。\n'
      '  字段：name, presetId, baseUrl, model, apiKey, visionModel, temperature,\n'
      '        useTools, stream, includeSnapshot, extraSystemPrompt。\n'
      '  includeSnapshot 启用时，CLI 对话附带离线时间和校历上下文，不附带本机学籍身份。\n'
      '  edit 未传的字段保持不变；清除已保存的 API Key 需 --force。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      switch (options.rest.firstOrNull) {
        'create' || 'edit' || 'delete' || 'use' || 'clear-history' => CliCachedMode.writes,
        'chat' || 'test' => CliCachedMode.unavailable,
        _ => CliCachedMode.readOnly,
      };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final action = rest.isEmpty ? 'status' : rest.first;
    const allowedFlags = {
      'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose',
      'timeout', 'cached', 'no-refresh',
    };
    final inputAction = action == 'create' || action == 'edit';
    final probeAction = action == 'models' || action == 'test';
    final draft = probeAction && ctx.options.has('stdin');
    final forceAction = action == 'edit' || action == 'delete' || action == 'clear-history';
    final historyAction = const {
      'chat', 'history', 'clear-history', 'clear-history-preview',
    }.contains(action);
    if (ctx.options.flags.keys.any((key) =>
        !allowedFlags.contains(key) &&
        !(key == 'stdin' && (inputAction || probeAction)) &&
        !(key == 'show-sensitive' && action == 'profile' && ctx.options.boolOf(key)) &&
        !(key == 'force' && forceAction) &&
        !(key == 'guest' && historyAction && ctx.options.boolOf('guest')) &&
        !(const {'continue', 'live', 'live-tools', 'live-reasoning', 'with-fallback-context'}.contains(key) && action == 'chat' &&
            const {'true', 'false'}.contains(ctx.options.flags[key])))) {
      throw CliUsageException(usage);
    }

    final valid = switch (action) {
      'profile' => rest.length == 2 && rest[1].trim().isNotEmpty &&
          ctx.options.boolOf('show-sensitive'),
      'use' || 'edit' || 'delete' || 'delete-preview' =>
          rest.length == 2 && rest[1].trim().isNotEmpty,
      'models' || 'test' => rest.length == 1 ||
          (!draft && rest.length == 2 && rest[1].trim().isNotEmpty),
      'chat' => rest.length >= 2 && rest.length <= 64 &&
          rest.skip(1).join(' ').trim().isNotEmpty,
      'history' => rest.length <= 2,
      'status' || 'profiles' || 'presets' || 'starters' || 'create' ||
      'clear-history' || 'clear-history-preview' => rest.length <= 1,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    if (ctx.options.has('account') && !historyAction) {
      throw CliUsageException('--account 仅可用于 AI 对话、历史及清除相关命令；AI 配置档不分账号。\n$usage');
    }
    if (ctx.options.boolOf('guest') && ctx.options.has('account')) {
      throw CliUsageException('--guest 与 --account 不能同时使用。\n$usage');
    }
    if (ctx.options.boolOf('with-fallback-context') &&
        ctx.options.opt('account')?.trim().isNotEmpty != true) {
      throw CliUsageException('--with-fallback-context 必须显式指定 --account ID。');
    }
    if (action == 'history') {
      final number = rest.length == 2 ? int.tryParse(rest[1], radix: 10) : null;
      if (rest.length == 2 && (number == null || number < 1)) {
        throw CliUsageException('消息序号必须是从 1 开始的整数。');
      }
      return _history(ctx, number);
    }
    if (action == 'clear-history-preview') return _previewClearHistory(ctx);
    if (action == 'clear-history') return _clearHistory(ctx);
    if (action == 'presets') return _presets();
    if (action == 'profile') return _readProfile(ctx, rest[1]);
    if (action == 'starters') {
      return CliCommandResult(
        const {'questions': kAiStarterQuestions},
        meta: const {'source': 'preset'},
        human: kAiStarterQuestions.join('\n'),
      );
    }

    if (action == 'use') {
      final changed = await ctx.kernel.activateAiProfile(rest[1]);
      if (!changed) {
        final settings = await ctx.kernel.aiSettings();
        if (!settings.profiles.any((profile) => profile.id == rest[1])) {
          throw CliException(CliErrorCode.unavailable, '没有这个 AI 配置档。');
        }
      }
    }

    if (action == 'chat') {
      return _chat(ctx, rest.skip(1).join(' ').trim());
    }
    if (probeAction) {
      return _probeModels(ctx, rest.length == 2 ? rest[1] : null,
          testOnly: action == 'test', draft: draft);
    }
    if (action == 'delete-preview') {
      final settings = await ctx.kernel.aiSettings();
      final preview = settings.previewProfileDeletion(rest[1]);
      if (preview == null) {
        throw CliException(CliErrorCode.unavailable, '没有这个 AI 配置档。');
      }
      return CliCommandResult({
        'profileId': preview.profileId,
        'profileName': preview.profileName,
        'isActive': preview.isActive,
        'nextActiveProfileId': preview.nextActiveProfileId,
        'confirmation': preview.confirmation,
      }, meta: const {'source': 'local-settings'}, human: preview.confirmation);
    }

    final settings = inputAction || action == 'delete'
        ? await _changeProfile(ctx, action, rest.length == 2 ? rest[1] : null)
        : await ctx.kernel.aiSettings();
    final profiles = [
      for (final profile in settings.profiles) _profileJson(profile, settings),
    ];
    return CliCommandResult(
      {
        if (action == 'delete') 'deletedProfileId': rest[1],
        'ready': settings.ready,
        'activeProfileId': settings.active?.id,
        'floatingBall': settings.floatingBall,
        'maxToolRounds': settings.maxToolRounds,
        'profiles': profiles,
      },
      meta: const {'source': 'local-settings'},
      human: settings.active == null
          ? '尚未配置 AI 助手。'
          : '当前 AI：${settings.active!.name}（${settings.active!.model}）',
    );
  }

  CliCommandResult _presets() => CliCommandResult({
    'defaultPresetId': aiPresets.first.id,
    'presets': [
      for (final preset in aiPresets) {
        'id': preset.id,
        'name': preset.name,
        'baseUrl': preset.baseUrl,
        'defaultModel': preset.defaultModel,
        'models': preset.models,
        'supportsTools': preset.supportsTools,
        'note': preset.note,
      },
    ],
  }, meta: const {'source': 'preset'}, human: [
    for (final preset in aiPresets) ...[
      '${preset.id}  ${preset.name}',
      if (preset.baseUrl.isNotEmpty) '  接口地址：${preset.baseUrl}',
      if (preset.defaultModel.isNotEmpty) '  默认模型：${preset.defaultModel}',
      if (preset.note.isNotEmpty) '  ${preset.note}',
    ],
  ].join('\n'));

  Future<String> _historyAccount(CliRunContext ctx) async {
    // The shared GUI store uses an empty account for the guest transcript.
    if (ctx.options.boolOf('guest')) return '';
    if (ctx.options.opt('account')?.trim().isNotEmpty != true) {
      throw CliUsageException('请用 --account ID 或 --guest 显式选择本机对话记录。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  Future<CliCommandResult> _clearHistory(CliRunContext ctx) async {
    if (ctx.offline || !ctx.options.boolOf('force')) {
      throw CliUsageException('清除对话会删除本机记录；请用 --account ID 或 --guest 选择范围并加 --force 确认，不接受 --cached。');
    }
    final account = await _historyAccount(ctx);
    ctx.ensureActive();
    try {
      await ctx.kernel.clearAiChatHistory(account);
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '未能清除所选范围的本机 AI 对话。');
    }
    final label = account.isEmpty ? '游客' : ' $account ';
    return CliCommandResult({..._historyScope(account), 'cleared': true},
      meta: const {'source': 'local'}, human: '已清除${label}的本机 AI 对话。');
  }

  Future<CliCommandResult> _previewClearHistory(CliRunContext ctx) async {
    final account = await _historyAccount(ctx);
    final label = account.isEmpty ? '游客' : account;
    return CliCommandResult({
      ..._historyScope(account),
      'cleared': false,
      'confirmation': const {
        'title': AiHistoryClearConfirmation.title,
        'text': AiHistoryClearConfirmation.text,
        'confirmLabel': AiHistoryClearConfirmation.confirmLabel,
      },
    }, meta: const {'source': 'local'}, human: [
      AiHistoryClearConfirmation.title,
      '范围：$label',
      AiHistoryClearConfirmation.text,
    ].join('\n'));
  }

  Map<String, String> _historyScope(String account) =>
      account.isEmpty ? const {'scope': 'guest'} : {'account': account};

  Future<CliCommandResult> _history(CliRunContext ctx, int? number) async {
    final account = await _historyAccount(ctx);
    final history = await ctx.kernel.aiChatHistory(account);
    final visible = history.where((message) => message.isVisibleInTranscript).toList();
    if (number != null && number > visible.length) {
      throw CliException(CliErrorCode.unavailable, '所选历史中没有第 $number 条消息。');
    }
    final messages = number == null ? visible : [visible[number - 1]];
    return CliCommandResult({
      ..._historyScope(account),
      'messages': [for (final message in messages) {
        'role': message.role.wire,
        'content': message.content,
        'createdAt': message.createdAt.toIso8601String(),
        'isError': message.isError,
      }],
    }, meta: const {'source': 'local'}, human: number != null ? messages.single.content : [
      '本机 AI 对话 · ${account.isEmpty ? '游客' : account}',
      if (messages.isEmpty) '暂无对话记录。',
      for (final message in messages) ...[
        '',
        message.isError ? '提示' : (message.role == AiRole.user ? '你' : '助手'),
        message.content,
      ],
    ].join('\n'));
  }

  Future<CliCommandResult> _probeModels(
    CliRunContext ctx,
    String? id, {
    required bool testOnly,
    required bool draft,
  }) async {
    final AiConfig? profile;
    if (draft) {
      profile = _profileFromPatch(await _readProfilePatch(ctx), newId: '');
    } else {
      final settings = await ctx.kernel.aiSettings();
      profile = id == null ? settings.active : settings.profiles
          .where((profile) => profile.id == id).firstOrNull;
    }
    if (profile == null) {
      throw CliException(CliErrorCode.unavailable, '没有可用的 AI 配置档。');
    }
    final identity = draft ? {'draft': true} : {'profileId': profile.id};
    final configured = profile.modelsUrl.isNotEmpty && profile.apiKey.trim().isNotEmpty;
    if (testOnly && !configured) {
      throw CliException(CliErrorCode.unavailable, '连接测试需要接口地址与 API Key。');
    }
    ctx.ensureActive();
    final check = ctx.offline || !configured
        ? null : await ctx.kernel.aiClient.testConnection(profile);
    final live = _safeLiveModelIds(profile, check);
    if (testOnly) {
      if (check?.ok != true) {
        throw CliException(
          CliErrorCode.network,
          'AI 连接测试失败。',
          hint: '检查接口地址、API Key，以及供应商是否提供模型列表接口。',
        );
      }
      return CliCommandResult(
        {...identity, 'connected': true, 'models': live},
        meta: const {'source': 'ai-network'},
        human: 'AI 连接成功。',
      );
    }
    final preset = aiPresetOf(profile.presetId);
    final models = aiModelOptions(live: live, suggested: preset.models);
    return CliCommandResult(
      {...identity, 'presetId': preset.id,
        'connected': check?.ok, 'models': models},
      meta: {'source': check?.ok == true ? 'ai-network' : 'preset'},
      human: models.isEmpty ? '没有可用的模型候选。' : models.join('\n'),
    );
  }

  List<String> _safeLiveModelIds(AiConfig profile, AiConnectionTest? check) {
    // A provider can put arbitrary text into an id. Do not reflect private
    // values if a response happens to echo them in that field.
    final privateValues = [profile.apiKey.trim(), profile.baseUrl.trim(),
      profile.extraSystemPrompt.trim()].where((value) => value.isNotEmpty);
    final filtered = (check?.models ?? const <String>[]).where((id) =>
        !privateValues.any(id.contains)).toList();
    return aiModelOptions(live: filtered, suggested: const []);
  }

  Future<AiSettings> _changeProfile(
    CliRunContext ctx, String action, String? id,
  ) async {
    final force = ctx.options.boolOf('force');
    if (action == 'delete' && !force) {
      throw CliUsageException('删除 AI 配置档需要 --force。');
    }
    final patch = action == 'delete' ? null : await _readProfilePatch(ctx);
    try {
      return await ctx.kernel.updateAiSettings((settings) {
        ctx.ensureActive();
        final current = settings.profiles
            .where((profile) => profile.id == id).firstOrNull;
        if (id != null && current == null) {
          throw CliException(CliErrorCode.unavailable, '没有这个 AI 配置档。');
        }
        if (action == 'delete') return settings.removeProfile(id!);

        final next = _profileFromPatch(patch!, current: current,
          newId: current?.id ?? newAiConfigId());
        if (next.baseUrl.isEmpty) throw CliUsageException('请填接口地址（baseUrl）。');
        if (next.apiKey.isEmpty && current?.apiKey.isNotEmpty == true && !force) {
          throw CliUsageException('清除已保存的 API Key 需要 --force。');
        }
        return settings.upsertProfile(next);
      });
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(CliErrorCode.internal, '无法保存本地 AI 配置档。');
    }
  }

  AiConfig _profileFromPatch(Map<String, Object?> input, {
    AiConfig? current,
    required String newId,
  }) {
    final presetId = input['presetId'] as String?;
    final preset = aiPresetOf(presetId ?? aiPresets.first.id);
    final source = current ?? AiConfig.fromPreset(preset, id: newId);
    final name = (input['name'] as String?)?.trim();
    return source.copyWith(
      name: name == '' ? '未命名' : name,
      presetId: presetId,
      baseUrl: aiNormalizeBaseUrl(input['baseUrl'] as String? ?? source.baseUrl),
      model: (input['model'] as String?)?.trim(),
      apiKey: (input['apiKey'] as String?)?.trim(),
      visionModel: (input['visionModel'] as String?)?.trim(),
      temperature: (input['temperature'] as num?)?.toDouble(),
      useTools: input['useTools'] as bool?,
      stream: input['stream'] as bool?,
      includeSnapshot: input['includeSnapshot'] as bool?,
      extraSystemPrompt: input['extraSystemPrompt'] as String?,
    );
  }

  Future<Map<String, Object?>> _readProfilePatch(CliRunContext ctx) async {
    final readLine = ctx.readInputLine;
    if (!ctx.options.boolOf('stdin') || readLine == null) {
      throw CliUsageException('请用 --stdin 从管道或重定向提供一行 UTF-8 JSON。');
    }
    Object? value;
    try {
      final line = await readLine();
      if (line != null) value = jsonDecode(line);
    } catch (_) {
      // Parsing/decoding errors may embed the line, including the API Key.
      throw CliUsageException('无法读取 AI 配置：标准输入必须是一行 UTF-8 JSON。');
    }
    if (value is! Map<String, Object?> || value.isEmpty) {
      throw CliUsageException('AI 配置必须是非空 JSON 对象。');
    }
    for (final MapEntry(:key, :value) in value.entries) {
      final valid = switch (key) {
        'name' || 'baseUrl' || 'model' || 'apiKey' || 'visionModel' ||
        'extraSystemPrompt' => value is String,
        'presetId' => value is String && aiPresets.any((preset) => preset.id == value),
        'temperature' => value is num && value.isFinite &&
            value >= kAiMinTemperature && value <= kAiMaxTemperature,
        'useTools' || 'stream' || 'includeSnapshot' => value is bool,
        _ => false,
      };
      if (!valid) throw CliUsageException('AI 配置含有未知字段或无效值。\n$usage');
    }
    return value;
  }

  Future<CliCommandResult> _chat(CliRunContext ctx, String prompt) async {
    final historyAccount = ctx.options.boolOf('continue') ? await _historyAccount(ctx) : null;
    final settings = await ctx.kernel.aiSettings();
    final config = settings.active;
    if (config == null || !config.ready) {
      throw CliException(
        CliErrorCode.unavailable,
        '尚未配置可用的 AI 助手。',
        hint: '用 ai create --stdin，或在 GUI「设置 → AI 助手」配置供应商、模型和 API Key。',
      );
    }

    final now = ctx.now;
    final guest = ctx.options.boolOf('guest');
    String? selectedAccount = guest ? null : historyAccount;
    if (!guest && selectedAccount == null) {
      try {
        final explicit = ctx.options.opt('account');
        final candidate = await ctx.kernel.resolveAccount(explicit: explicit);
        if (explicit != null && await ctx.kernel.savedAccount(candidate) == null) {
          throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
        }
        if (candidate.isNotEmpty && await ctx.kernel.savedAccount(candidate) != null) {
          selectedAccount = candidate;
        }
      } catch (_) {
        if (ctx.options.has('account')) rethrow;
        // General conversation and public rule lookup remain available without login.
      }
    }
    final toolSet = AiCliToolSet(parent: ctx, account: selectedAccount);
    final withFallbackContext = ctx.options.boolOf('with-fallback-context');
    final transcript = historyAccount == null
        ? const <AiChatMessage>[]
        : await ctx.kernel.aiChatHistory(historyAccount);
    final userMessage = AiChatMessage(
      id: const Uuid().v4(), role: AiRole.user, content: prompt, createdAt: now,
    );
    final messages = [
      for (final message in transcript)
        if (message.isVisibleInTranscript && !message.isError)
          AiChatMessage(id: message.id, role: message.role,
            content: message.content, createdAt: message.createdAt),
      userMessage,
    ];

    final initialLength = messages.length;
    final conversation = AiConversationRunner(ctx.kernel.aiClient);
    final snapshot = config.includeSnapshot
        ? AppKernel.offlineAiCalendarSnapshot(now)
        : '';
    final liveTools = ctx.options.boolOf('live-tools');
    final liveText = ctx.options.boolOf('live') || liveTools;
    final liveReasoning = ctx.options.boolOf('live-reasoning');
    final publicToolNames = {for (final spec in toolSet.specs) spec.name};
    final toolTraces = <Map<String, Object?>>[];
    var hasTextPreview = false;
    var hasReasoningPreview = false;
    void emitLive(Map<String, Object?> payload) {
      if (ctx.timedOut) return;
      final event = jsonEncode(payload);
      // JSON escapes C0; also escape DEL/C1 before writing to a terminal.
      ctx.diagnostics.writeln(event.replaceAllMapped(
        RegExp(r'[\x7f-\x9f]'),
        (match) => '\\u' + match[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0'),
      ));
    }

    void updateReasoningPreview(String delta) {
      if (!liveReasoning || (delta.isEmpty && !hasReasoningPreview)) return;
      hasReasoningPreview = delta.isNotEmpty;
      emitLive({
        'event': hasReasoningPreview ? 'ai.reasoning' : 'ai.reasoning.reset',
        if (hasReasoningPreview) 'delta': delta,
      });
    }

    void updateTextPreview(String delta) {
      if (!liveText || (delta.isEmpty && !hasTextPreview)) return;
      hasTextPreview = delta.isNotEmpty;
      emitLive({
        'event': hasTextPreview ? 'ai.text' : 'ai.reset',
        if (hasTextPreview) 'delta': delta,
      });
    }

    ctx.ensureActive();
    final cancellation = AiTurnCancellation();
    final interrupt = ctx.watchInterrupt?.call().listen((_) => cancellation.cancel());
    unawaited(ctx.whenTimedOut.then((_) => cancellation.cancel()));
    var completedWithReply = false;
    final outcome = await conversation.runTurn(
      config: config,
      history: messages,
      maxToolRounds: settings.maxToolRounds,
      cancellation: cancellation,
      availableTools: () => toolSet.specs,
      buildDataPack: () => toolSet.buildDataPack(
        expanded: withFallbackContext,
        isCancelled: () => cancellation.isCancelled,
      ),
      rebuildSystemOnToolRejection: withFallbackContext,
      buildSystemMessage: ({required toolsEnabled, required dataPack}) async {
        final toolList = toolSet.specs;
        return AiChatMessage(
            id: 'cli-system',
            role: AiRole.system,
            createdAt: now,
            content: aiSystemPrompt(
              cliMode: true,
              snapshot: snapshot,
              toolsEnabled: toolsEnabled,
              availableTools: [for (final tool in toolList) tool.name],
              dataPack: dataPack,
              extra: config.extraSystemPrompt,
            ),
          );
      },
      executeTool: toolSet.execute,
      onText: updateTextPreview,
      onReasoning: updateReasoningPreview,
      onToolStarted: (call) {
        if (liveTools && publicToolNames.contains(call.name)) {
          emitLive({'event': 'ai.tool.started', 'tool': call.name});
        }
      },
      onToolFinished: (call, result) {
        if (!publicToolNames.contains(call.name)) return;
        toolTraces.add({
          'tool': call.name,
          'label': aiToolLabel(call.name),
          'ok': result.ok,
        });
        if (liveTools) {
          emitLive({'event': 'ai.tool.finished', 'tool': call.name, 'ok': result.ok});
        }
      },
      onAssistantMessage: messages.add,
      onToolMessage: messages.add,
      onNotice: (_) {},
      newId: () => const Uuid().v4(),
    ).then((outcome) {
      completedWithReply = !outcome.cancelled && outcome.error == null &&
          !outcome.toolRoundLimitReached;
      return outcome;
    }).whenComplete(() async {
      updateReasoningPreview('');
      await interrupt?.cancel();
      if (!completedWithReply || cancellation.isCancelled) updateTextPreview('');
    });
    ctx.ensureActive();

    final traceDetails = toolTraces.isEmpty ? null : {'toolTraces': toolTraces};
    if (outcome.cancelled || cancellation.isCancelled) {
      throw CliException(
        CliErrorCode.cancelled,
        '已停止生成；本轮未写入本机对话记录。',
        details: traceDetails,
      );
    }
    if (outcome.error != null) {
      ctx.log('AI 请求失败；端点与认证错误细节已隐藏。');
      throw CliException(
        CliErrorCode.network,
        'AI 请求失败；为保护本地配置，CLI 未回显端点或认证错误细节。',
        hint: '检查 GUI「设置 → AI 助手」中的端点和 API Key；需要排查时可用 --verbose 查看本机诊断。',
        details: traceDetails,
      );
    }
    final newMessages = messages.skip(initialLength);
    final assistant = newMessages
        .where((message) =>
            message.role == AiRole.assistant && message.toolCalls.isEmpty)
        .lastOrNull;
    final toolResults = newMessages
        .where((message) => message.role == AiRole.tool)
        .map((message) => message.content.trim())
        .where((content) => content.isNotEmpty)
        .toList();
    final text = assistant?.content.trim() ??
        (outcome.toolRoundLimitReached && toolResults.isNotEmpty
            ? '工具调用轮次已达上限；已查到的内容如下：\n${toolResults.join('\n\n')}'
            : '');
    if (text.isEmpty) {
      throw CliException(
        CliErrorCode.network,
        'AI 请求未返回文本结果。',
        details: traceDetails,
      );
    }
    var historySaved = false;
    if (historyAccount != null && assistant != null && !outcome.toolRoundLimitReached) {
      ctx.ensureActive();
      try {
        await ctx.kernel.appendAiChatHistory(historyAccount, [userMessage, assistant]);
        historySaved = true;
      } catch (_) {
        ctx.log('未能保存本次 AI 对话；仍返回模型回复。');
      }
    }
    final human = StringBuffer(text);
    if (toolTraces.isNotEmpty) {
      human.writeln('\n');
      human.write(toolTraces.map((trace) {
        final status = trace['ok'] == true ? '成功' : '失败';
        return '工具执行$status：${trace['label']}';
      }).join('\n'));
    }
    if (historyAccount != null && !historySaved) {
      human.write('\n\n（本轮未写入本机对话记录。）');
    }
    return CliCommandResult(
      {
        'reply': text,
        if (historyAccount != null) 'historySaved': historySaved,
        if (assistant == null && outcome.toolRoundLimitReached)
          'partialReason': 'tool_round_limit',
        'model': config.model,
        'usage': {
          'promptTokens': outcome.usage.promptTokens,
          'completionTokens': outcome.usage.completionTokens,
          'totalTokens': outcome.usage.totalTokens,
        },
        'context': selectedAccount == null ? 'public-tools-only' : 'account-tools-enabled',
        'toolsUsed': [
          for (final message in newMessages)
            if (message.role == AiRole.tool && message.toolName != null)
              message.toolName,
        ],
        'toolTraces': toolTraces,
        'partial': outcome.toolRoundLimitReached,
      },
      meta: const {'source': 'ai-network'},
      human: human.toString(),
    );
  }

  Future<CliCommandResult> _readProfile(CliRunContext ctx, String id) async {
    final settings = await ctx.kernel.aiSettings();
    final profile = settings.profiles.where((profile) => profile.id == id).firstOrNull;
    if (profile == null) {
      throw CliException(CliErrorCode.unavailable, '没有这个 AI 配置档。');
    }

    final keys = settings.profiles.map((item) => item.apiKey.trim())
        .where((key) => key.isNotEmpty).toSet();
    String? redactKeys(String value) => keys.any(value.contains) ? null : value;

    final data = _profileJson(profile, settings);
    data.updateAll((_, value) => value is String ? redactKeys(value) : value);
    final endpoint = _disclosedEndpoint(profile.baseUrl, keys);
    data['endpoint'] = endpoint;
    data['extraSystemPrompt'] = redactKeys(profile.extraSystemPrompt);
    return CliCommandResult(
      data,
      meta: const {'source': 'local-settings'},
      human: redactKeys('AI 配置档：${profile.name}') ??
          '已读取 AI 配置档。',
    );
  }

  String? _disclosedEndpoint(String baseUrl, Set<String> keys) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null || uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final endpoint = '${uri.origin}${uri.path}';
    if (keys.isEmpty) return endpoint;
    // Inspect the decoded path too so percent encoding cannot hide the key.
    try {
      final decoded = Uri.decodeComponent(endpoint);
      if (keys.any((key) => endpoint.contains(key) || decoded.contains(key))) {
        return null;
      }
    } on FormatException {
      return null;
    }
    return endpoint;
  }

  Map<String, Object?> _profileJson(AiConfig profile, AiSettings settings) {
    final uri = Uri.tryParse(profile.baseUrl.trim());
    final origin = uri == null || uri.host.isEmpty
        ? null
        : '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    return {
      'id': profile.id,
      'name': profile.name,
      'preset': profile.presetId,
      'endpointOrigin': origin,
      'model': profile.model,
      'visionModel': profile.visionModel,
      'apiKeyConfigured': profile.apiKey.trim().isNotEmpty,
      'ready': profile.ready,
      'active': settings.active?.id == profile.id,
      'useTools': profile.useTools,
      'stream': profile.stream,
      'includeSnapshot': profile.includeSnapshot,
      'temperature': profile.temperature,
      'extraSystemPromptConfigured': profile.extraSystemPrompt.trim().isNotEmpty,
    };
  }
}
