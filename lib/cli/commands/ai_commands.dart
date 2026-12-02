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
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart';
import 'package:uuid/uuid.dart';

class AiCommand extends CliCommand {
  @override
  String get name => 'ai';

  @override
  String get summary => '管理与 GUI 共用的 AI 配置档，或发起对话';

  @override
  String get usage =>
      'sjxufe ai [status|profiles|use PROFILE_ID|chat [--live] PROMPT...]\n'
      'sjxufe ai create --stdin\n'
      'sjxufe ai edit PROFILE_ID --stdin [--force]\n'
      'sjxufe ai delete PROFILE_ID --force\n'
      'sjxufe ai models [PROFILE_ID] [--cached]\n'
      'sjxufe ai test [PROFILE_ID]\n'
      'sjxufe ai history --account ID [--cached]\n'
      'sjxufe ai clear-history --account ID --force\n'
      'sjxufe ai chat --account ID --continue PROMPT...\n'
      '  --continue 将该账号可见的本机对话文字发给当前模型，并保存完整的新一轮。\n'
      '  --live 将临时正文片段写为 stderr JSON 行；最终结果仍走 stdout。\n'
      '  --stdin 从管道或重定向读取一行 UTF-8 JSON，敏感字段不回显。\n'
      '  字段：name, presetId, baseUrl, model, apiKey, visionModel, temperature,\n'
      '        useTools, stream, includeSnapshot, extraSystemPrompt。\n'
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
    final forceAction = action == 'edit' || action == 'delete' || action == 'clear-history';
    if (ctx.options.flags.keys.any((key) =>
        !allowedFlags.contains(key) &&
        !(key == 'stdin' && inputAction) && !(key == 'force' && forceAction) &&
        !(const {'continue', 'live'}.contains(key) && action == 'chat' &&
            const {'true', 'false'}.contains(ctx.options.flags[key])))) {
      throw CliUsageException(usage);
    }

    final valid = switch (action) {
      'use' || 'edit' || 'delete' => rest.length == 2 && rest[1].trim().isNotEmpty,
      'models' || 'test' => rest.length == 1 ||
          (rest.length == 2 && rest[1].trim().isNotEmpty),
      'chat' => rest.length >= 2 && rest.length <= 64 &&
          rest.skip(1).join(' ').trim().isNotEmpty,
      'status' || 'profiles' || 'create' || 'history' || 'clear-history' => rest.length <= 1,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    if (ctx.options.has('account') && !const {'chat', 'history', 'clear-history'}.contains(action)) {
      throw CliUsageException('--account 仅可用于 ai chat、ai history 和 ai clear-history；AI 配置档不分账号。\n$usage');
    }
    if (action == 'history') return _history(ctx);
    if (action == 'clear-history') return _clearHistory(ctx);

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
    if (action == 'models' || action == 'test') {
      return _probeModels(ctx, rest.length == 2 ? rest[1] : null,
          testOnly: action == 'test');
    }

    final settings = inputAction || action == 'delete'
        ? await _changeProfile(ctx, action, rest.length == 2 ? rest[1] : null)
        : await ctx.kernel.aiSettings();
    final profiles = [
      for (final profile in settings.profiles) _profileJson(profile, settings),
    ];
    return CliCommandResult(
      {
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

  Future<String> _historyAccount(CliRunContext ctx) async {
    if (ctx.options.opt('account')?.trim().isNotEmpty != true) {
      throw CliUsageException('请用 --account ID 显式指定对话记录所属的账号。');
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  Future<CliCommandResult> _clearHistory(CliRunContext ctx) async {
    if (ctx.offline || !ctx.options.boolOf('force')) {
      throw CliUsageException('清除对话会删除本机记录；请用 --account ID --force 确认，不接受 --cached。');
    }
    final account = await _historyAccount(ctx);
    ctx.ensureActive();
    try {
      await ctx.kernel.clearAiChatHistory(account);
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '未能清除指定账号的本机 AI 对话。');
    }
    return CliCommandResult({'account': account, 'cleared': true},
      meta: const {'source': 'local'}, human: '已清除 $account 的本机 AI 对话。');
  }

  Future<CliCommandResult> _history(CliRunContext ctx) async {
    final account = await _historyAccount(ctx);
    final history = await ctx.kernel.aiChatHistory(account);
    final messages = history.where((message) => message.isVisibleInTranscript).toList();
    return CliCommandResult({
      'account': account,
      'messages': [for (final message in messages) {
        'role': message.role.wire,
        'content': message.content,
        'createdAt': message.createdAt.toIso8601String(),
        'isError': message.isError,
      }],
    }, meta: const {'source': 'local'});
  }

  Future<CliCommandResult> _probeModels(
    CliRunContext ctx,
    String? id, {
    required bool testOnly,
  }) async {
    final settings = await ctx.kernel.aiSettings();
    final profile = id == null ? settings.active : settings.profiles
        .where((profile) => profile.id == id).firstOrNull;
    if (profile == null) {
      throw CliException(CliErrorCode.unavailable, '没有可用的 AI 配置档。');
    }
    final configured = profile.modelsUrl.isNotEmpty && profile.apiKey.trim().isNotEmpty;
    if (testOnly && !configured) {
      throw CliException(CliErrorCode.unavailable, '连接测试需要接口地址与 API Key。');
    }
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
        {'profileId': profile.id, 'connected': true, 'models': live},
        meta: const {'source': 'ai-network'},
        human: 'AI 连接成功。',
      );
    }
    final preset = aiPresetOf(profile.presetId);
    final models = aiModelOptions(live: live, suggested: preset.models);
    return CliCommandResult(
      {'profileId': profile.id, 'presetId': preset.id,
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

        final input = patch!;
        final presetId = input['presetId'] as String?;
        final preset = aiPresetOf(presetId ?? aiPresets.first.id);
        final source = current ?? AiConfig.fromPreset(preset, id: newAiConfigId());
        final name = (input['name'] as String?)?.trim();
        final base = aiNormalizeBaseUrl(input['baseUrl'] as String? ?? source.baseUrl);
        final key = (input['apiKey'] as String?)?.trim();
        if (base.isEmpty) throw CliUsageException('请填接口地址（baseUrl）。');
        if (key == '' && source.apiKey.isNotEmpty && !force) {
          throw CliUsageException('清除已保存的 API Key 需要 --force。');
        }
        return settings.upsertProfile(source.copyWith(
          name: name == '' ? '未命名' : name,
          presetId: presetId,
          baseUrl: base,
          model: (input['model'] as String?)?.trim(),
          apiKey: key,
          visionModel: (input['visionModel'] as String?)?.trim(),
          temperature: (input['temperature'] as num?)?.toDouble(),
          useTools: input['useTools'] as bool?,
          stream: input['stream'] as bool?,
          includeSnapshot: input['includeSnapshot'] as bool?,
          extraSystemPrompt: input['extraSystemPrompt'] as String?,
        ));
      });
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(CliErrorCode.internal, '无法保存本地 AI 配置档。');
    }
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
    var selectedAccount = historyAccount;
    if (selectedAccount == null) {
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
    final live = ctx.options.boolOf('live');
    var hasPreview = false;
    ctx.ensureActive();
    final outcome = await conversation.runTurn(
      config: config,
      history: messages,
      maxToolRounds: settings.maxToolRounds,
      isCancelled: () => ctx.timedOut,
      availableTools: () => toolSet.specs,
      buildDataPack: () async => (await toolSet.buildDataPack()).content,
      buildSystemMessage: ({required toolsEnabled, required dataPack}) async {
        final toolList = toolSet.specs;
        return AiChatMessage(
            id: 'cli-system',
            role: AiRole.system,
            createdAt: now,
            content: aiSystemPrompt(
              cliMode: true,
              toolsEnabled: toolsEnabled,
              availableTools: [for (final tool in toolList) tool.name],
              dataPack: dataPack,
              extra: config.extraSystemPrompt,
            ),
          );
      },
      executeTool: toolSet.execute,
      onText: (delta) {
        if (!live || ctx.timedOut) return;
        if (delta.isEmpty && !hasPreview) return;
        hasPreview = delta.isNotEmpty;
        final event = jsonEncode({
          'event': hasPreview ? 'ai.text' : 'ai.reset',
          if (hasPreview) 'delta': delta,
        });
        // JSON escapes C0; also escape DEL/C1 before writing to a terminal.
        ctx.diagnostics.writeln(event.replaceAllMapped(
          RegExp(r'[\x7f-\x9f]'),
          (match) => '\\u' + match[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0'),
        ));
      },
      onReasoning: (_) {},
      onToolStarted: (_) {},
      onToolFinished: (_, _) {},
      onAssistantMessage: messages.add,
      onToolMessage: messages.add,
      onNotice: (_) {},
      newId: () => const Uuid().v4(),
    );
    ctx.ensureActive();

    if (outcome.error != null) {
      ctx.log('AI 请求失败；端点与认证错误细节已隐藏。');
      throw CliException(
        CliErrorCode.network,
        'AI 请求失败；为保护本地配置，CLI 未回显端点或认证错误细节。',
        hint: '检查 GUI「设置 → AI 助手」中的端点和 API Key；需要排查时可用 --verbose 查看本机诊断。',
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
      throw CliException(CliErrorCode.network, 'AI 请求未返回文本结果。');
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
        'partial': outcome.toolRoundLimitReached,
      },
      meta: const {'source': 'ai-network'},
      human: historyAccount != null && !historySaved ? '$text\n\n（本轮未写入本机对话记录。）' : text,
    );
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
