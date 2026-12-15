/// Manage the same AI profiles as the GUI with explicit profile disclosure.
library;

import 'dart:async';
import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_capabilities.dart';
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
import 'package:smarter_jxufe/features/ai/domain/ai_page_target.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_setting_change.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_starter_questions.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:uuid/uuid.dart';

class AiCommand extends CliCommand {
  @override
  String get name => 'ai';

  @override
  String get summary => '管理与 GUI 共用的 AI 配置档，或发起对话';

  @override
  String get usage =>
      'sjxufe ai [status|profiles|presets|starters|use PROFILE_ID|chat [--live|--live-tools] [--live-reasoning] [--live-degradations] PROMPT...]\n'
      'sjxufe ai create --stdin\n'
      'sjxufe ai profile PROFILE_ID --show-sensitive [--cached] [--human]\n'
      '  JSON 显示单个本机配置档的端点与附加系统提示词；--human 仅输出摘要。\n'
      'sjxufe ai page PAGE_NAME [--cached]\n'
      'sjxufe ai setting-preview KEY VALUE [--cached]\n'
      'sjxufe ai apply-setting KEY VALUE --force\n'
      'sjxufe ai edit PROFILE_ID --stdin [--apply-preset] [--force]\n'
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
      '  --with-student-context 须显式指定 --account 且配置档开启 includeSnapshot；本次将本机核验的姓名、学院、专业、入学年级、班级附给当前模型。\n'
      '  --with-fallback-context 须显式指定 --account；仅在工具不可用时，把本机本周课表、近期截止事项和综测摘要也发给当前模型。\n'
      '  --live 将临时正文片段写为 stderr JSON 行；最终结果仍走 stdout。\n'
      '  --live-tools 同时输出已开放工具的开始、结束与成功状态，不输出工具参数或结果。\n'
      '  最终 JSON 的 toolTraces 包含本轮已开放工具的名称、动作说明和成败。\n'
      '  请求失败或 Ctrl+C 停止时，JSON 的 error.details.toolTraces（若有）以相同格式列出已完成的工具调用。\n'
      '  pageHints 列出本轮建议的服务 ID 和 CLI 命令组，供另行打开页面或查询用法。\n'
      '  settingProposals 列出尚未执行的设置提案；须另起 apply-setting 命令确认。\n'
      '  --live-reasoning 仅在 stderr 输出供应商返回的临时推理片段，默认关闭；不保存。\n'
      '  --live-degradations 在重试前将能力降级的原因码和提示写为 stderr JSON 行，默认关闭。\n'
      '  生成中按 Ctrl+C 停止；退出码 130，不写入未完成的续聊。\n'
      '  --stdin 从管道或重定向读取一行 UTF-8 JSON，敏感字段不回显。\n'
      '  models/test --stdin 探测未保存的配置，不读取已保存的密钥。\n'
      '  字段：name, presetId, baseUrl, model, apiKey, visionModel, temperature,\n'
      '        useTools, stream, includeSnapshot, extraSystemPrompt。\n'
      '  includeSnapshot 启用时，CLI 对话默认只附带离线时间和校历上下文。\n'
      '  edit 未传的字段保持不变；--apply-preset 按输入的 presetId 应用供应商默认值。\n'
      '  应用预设时，旧 API Key 不随供应商或端点迁移；清除已保存的 Key 需 --force。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  List<CliAiToolDescriptor> get aiToolDescriptors => [
    CliAiToolDescriptor(
      spec: aiOpenPageSpec,
      requiresAccount: false,
      cachedByDefault: true,
      invocation: (args) => (
        positionals: ['page', args['page'] is String ? args['page'] as String : ''],
        flags: const {},
      ),
      projectResult: (result, _, _) => result.data['state'] == 'matched'
          ? AiToolResult.ok(result.human!, ui: result.data)
          : AiToolResult.fail(result.human!),
    ),
    CliAiToolDescriptor(
      spec: aiSettingChangeSpec(proposalOnly: true),
      requiresAccount: false,
      cachedByDefault: true,
      invocation: (args) => (
        // Never forward model-supplied flags or an action name.
        positionals: ['setting-preview',
          args['key'] is String ? args['key'] as String : '',
          args['value'] is String ? args['value'] as String : '',
        ],
        flags: const {},
      ),
      projectResult: (result, _, _) => AiToolResult.ok(result.human!, ui: result.data),
    ),
  ];

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      switch (options.rest.firstOrNull) {
        'create' || 'edit' || 'delete' || 'use' || 'clear-history' ||
        'apply-setting' => CliCachedMode.writes,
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
    final forceAction = action == 'edit' || action == 'delete' ||
        action == 'clear-history' || action == 'apply-setting';
    final historyAction = const {
      'chat', 'history', 'clear-history', 'clear-history-preview',
    }.contains(action);
    if (ctx.options.flags.keys.any((key) =>
        !allowedFlags.contains(key) &&
        !(key == 'stdin' && (inputAction || probeAction)) &&
        !(key == 'show-sensitive' && action == 'profile' && ctx.options.boolOf(key)) &&
        !(key == 'apply-preset' && action == 'edit' && ctx.options.boolOf(key)) &&
        !(key == 'force' && forceAction) &&
        !(key == 'guest' && historyAction && ctx.options.boolOf('guest')) &&
        !(const {'continue', 'live', 'live-tools', 'live-reasoning', 'live-degradations', 'with-fallback-context', 'with-student-context'}.contains(key) && action == 'chat' &&
            const {'true', 'false'}.contains(ctx.options.flags[key])))) {
      throw CliUsageException(usage);
    }

    final valid = switch (action) {
      'profile' => rest.length == 2 && rest[1].trim().isNotEmpty &&
          ctx.options.boolOf('show-sensitive'),
      'use' || 'edit' || 'delete' || 'delete-preview' || 'page' =>
          rest.length == 2 && rest[1].trim().isNotEmpty,
      'setting-preview' || 'apply-setting' => rest.length == 3 &&
          rest[1].trim().isNotEmpty && rest[2].trim().isNotEmpty,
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
    // The tool dispatcher also forwards a selected account to public tools;
    // this lookup deliberately ignores it and uses only the static catalog.
    if (ctx.options.has('account') && !historyAction && action != 'page' &&
        action != 'setting-preview') {
      throw CliUsageException('--account 仅可用于 AI 对话、历史及清除相关命令；AI 配置档不分账号。\n$usage');
    }
    if (ctx.options.boolOf('guest') && ctx.options.has('account')) {
      throw CliUsageException('--guest 与 --account 不能同时使用。\n$usage');
    }
    for (final flag in const ['with-fallback-context', 'with-student-context']) {
      if (ctx.options.boolOf(flag) &&
          ctx.options.opt('account')?.trim().isNotEmpty != true) {
        throw CliUsageException('--$flag 必须显式指定 --account ID。');
      }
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
    if (action == 'page') return _page(ctx, rest[1]);
    if (action == 'profile') return _readProfile(ctx, rest[1]);
    if (action == 'setting-preview' || action == 'apply-setting') {
      return _settingChange(ctx, rest[1], rest[2], apply: action == 'apply-setting');
    }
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
    final active = settings.active;
    final profiles = [
      for (final profile in settings.profiles) _profileJson(profile, activeId: active?.id),
    ];
    final String human;
    if (active == null) {
      human = '尚未配置 AI 助手。';
    } else if (action == 'profiles') {
      human = [
        for (final profile in settings.profiles)
          '${profile.id == active.id ? '*' : '-'} ${profile.name} [${profile.id}]：${profile.profileSubtitle}',
      ].join('\n');
    } else {
      human = '当前 AI：${active.name}（${active.profileSubtitle}）';
    }
    return CliCommandResult(
      {
        if (action == 'delete') 'deletedProfileId': rest[1],
        'ready': active?.ready ?? false,
        'activeProfileId': active?.id,
        'floatingBall': settings.floatingBall,
        'maxToolRounds': settings.maxToolRounds,
        'profiles': profiles,
      },
      meta: const {'source': 'local-settings'},
      human: human,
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

  CliCommandResult _page(CliRunContext ctx, String query) {
    final matches = aiPageMatches(query);
    const meta = {'source': 'service-catalog'};
    if (matches.length != 1) {
      return CliCommandResult({
        'state': matches.isEmpty ? 'not_found' : 'ambiguous',
        'candidates': [for (final match in matches) match.title],
      }, meta: meta, human: aiPageNoTargetMessage(matches));
    }
    final service = matches.single;
    final registered = {for (final command in ctx.commandRegistry) command.name};
    final commands = [
      for (final feature in cliFeatureCoverage)
        if (feature.surface == 'home-catalog' && feature.title == service.title)
          ...feature.commands.where(registered.contains),
    ];
    if (commands.isEmpty) {
      return CliCommandResult({
        'state': 'unavailable', 'serviceId': service.name, 'title': service.title,
      }, meta: meta, human: '「${service.title}」没有已注册的 CLI 命令组。');
    }
    return CliCommandResult({
      'state': 'matched', 'serviceId': service.name, 'title': service.title,
      'commands': commands,
    }, meta: meta, human: _pageHelp(service.title, commands));
  }

  String _pageHelp(String title, List<String> commands) {
    final helps = commands.map((name) => 'sjxufe $name --help').join('、');
    return '「$title」的命令用法：$helps（未执行）。';
  }

  Future<CliCommandResult> _settingChange(
    CliRunContext ctx, String key, String value, {required bool apply,
  }) async {
    final AiSettingChange plan;
    try {
      plan = AiSettingChange.parse(key, value);
    } on FormatException catch (error) {
      throw CliUsageException(error.message);
    }
    final name = plan.key.wireName;
    if (!apply) {
      return CliCommandResult({
        'key': name, 'value': plan.value, 'title': plan.title,
        'detail': plan.detail, 'requiresConfirmation': true,
      }, meta: const {'source': 'setting-rules'},
        human: '${plan.detail}（提案，未修改设置）。');
    }
    if (ctx.offline || ctx.options.flags['force'] != 'true') {
      throw CliUsageException('${plan.detail}。确认后请单独运行 '
          'sjxufe ai apply-setting $name ${plan.value} --force，不接受 --cached。');
    }
    ctx.ensureActive();
    if (!await ctx.kernel.updateAppSetting(name, plan.value)) {
      throw CliUsageException('该设置或目标值不受支持，未修改设置。');
    }
    return CliCommandResult({'key': name, 'value': plan.value, 'applied': true},
        meta: const {'source': 'local-settings'}, human: plan.after);
  }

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
        final reason = _probeFailureReason(check?.message);
        throw CliException(
          CliErrorCode.network,
          'AI 连接测试失败。',
          hint: _probeFailureHint(reason),
          details: {'probeFailure': reason},
        );
      }
      return CliCommandResult(
        {...identity, 'connected': true, 'models': aiModelOptions(live: live, suggested: const [])},
        meta: const {'source': 'ai-network'},
        human: 'AI 连接成功。',
      );
    }
    final preset = aiPresetOf(profile.presetId);
    final catalog = AiModelCatalog(live: live, suggested: preset.models);
    final failure = check == null || check.ok
        ? null
        : _probeFailureReason(check.message);
    final hint = failure == null ? null : _probeFailureHint(failure);
    return CliCommandResult(
      {...identity, 'presetId': preset.id,
        'connected': check?.ok, 'models': catalog.sources.keys.toList(),
        if (failure != null) 'probeFailure': failure,
        if (hint != null) 'probeHint': hint,
        'modelOptions': {
          'liveCount': catalog.liveCount,
          'sourceByModel': catalog.sources.map((name, source) => MapEntry(name, source.name)),
          'message': catalog.message,
        }},
      meta: {'source': check?.ok == true ? 'ai-network' : 'preset'},
      human: [
        catalog.message,
        if (hint != null) hint,
        ...catalog.sources.keys,
      ].join('\n'),
    );
  }

  String _probeFailureHint(String reason) => switch (reason) {
    'offline' => '连接测试需要联网。',
    'credentials' => '检查 API Key 是否正确、有效并且有权访问模型列表。',
    'endpoint' => '检查接口地址以及供应商是否提供模型列表接口。',
    'quota' => '检查账户余额、额度或限流状态。',
    'timeout' || 'unreachable' => '检查网络与接口地址是否可达。',
    'certificate' => '检查接口的 TLS 证书及本机信任配置。',
    'provider' => '模型供应商暂时无法响应，请稍后再试。',
    _ => '检查接口地址、API Key，以及供应商是否提供模型列表接口。',
  };

  // Classify only the locally generated prefix. The rest may contain
  // credentials, the private endpoint, or arbitrary provider text.
  String _probeFailureReason(String? message) {
    if (message == null) return 'offline';
    final prefix = message.split('：').first;
    return switch (prefix) {
      'API Key 无效或已过期' ||
      '无权访问该模型（检查 Key 的权限或模型名）' => 'credentials',
      '接口地址不对（多数端点需要带 /v1，或模型名不存在）' => 'endpoint',
      '账户余额不足' || '触发限流或额度用尽，稍后再试' => 'quota',
      '连接超时' || '发送超时' || '等待响应超时' || '请求超时' => 'timeout',
      '连不上服务器' || '网络不可达' => 'unreachable',
      '证书校验失败。' => 'certificate',
      final value when RegExp(r'^服务端错误（5\d\d），稍后再试$').hasMatch(value) =>
        'provider',
      _ => 'unknown',
    };
  }

  AiToolResult _reconcileFilteredGrades(AiToolResult result) {
    final Object? decoded;
    try {
      decoded = jsonDecode(result.content);
    } on FormatException {
      // A truncated projection does not contain all the rows needed to
      // recompute the average.
      return const AiToolResult.fail('筛选后的成绩结果过长，请缩小课程或学期范围。');
    }
    if (decoded case {'courses': final List<dynamic> courses}) {
      var weighted = 0.0;
      var credits = 0.0;
      for (final row in courses.whereType<Map>()) {
        final score = double.tryParse('${row['score'] ?? ''}');
        final credit = double.tryParse('${row['credit'] ?? ''}');
        if (score == null || !score.isFinite ||
            credit == null || !credit.isFinite || credit <= 0) {
          continue;
        }
        weighted += score * credit;
        credits += credit;
      }
      return AiToolResult.ok(const JsonEncoder.withIndent('  ').convert({
        'count': courses.length,
        'summary': {
          'courses': courses.length,
          'weightedAverage': credits == 0 ? null : weighted / credits,
        },
        'courses': courses,
      }));
    }
    return const AiToolResult.fail('无法读取筛选后的成绩记录。');
  }

  List<String> _safeLiveModelIds(AiConfig profile, AiConnectionTest? check) {
    // A provider can put arbitrary text into an id. Do not reflect private
    // values if a response happens to echo them in that field.
    final privateValues = [profile.apiKey.trim(), profile.baseUrl.trim(),
      profile.extraSystemPrompt.trim()].where((value) => value.isNotEmpty);
    final filtered = (check?.models ?? const <String>[]).where((id) =>
        !privateValues.any(id.contains)).toList();
    return filtered;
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
        var source = current;
        if (ctx.options.boolOf('apply-preset')) {
          final presetId = input['presetId'] as String?;
          if (presetId == null) {
            throw CliUsageException('--apply-preset 需要在标准输入中指定 presetId。');
          }
          source = current!.applyPreset(aiPresetOf(presetId),
            baseUrl: input['baseUrl'] as String?);
        }
        final next = _profileFromPatch(input, current: source,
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

    final withStudentContext = ctx.options.boolOf('with-student-context');
    if (withStudentContext && !config.includeSnapshot) {
      throw CliUsageException('--with-student-context 要求当前配置档开启 includeSnapshot。');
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
        ? await ctx.kernel.offlineAiSnapshot(
            now, studentAccount: withStudentContext ? selectedAccount : null,
          )
        : '';
    final liveTools = ctx.options.boolOf('live-tools');
    final liveText = ctx.options.boolOf('live') || liveTools;
    final liveReasoning = ctx.options.boolOf('live-reasoning');
    final liveDegradations = ctx.options.boolOf('live-degradations');
    final publicToolNames = {for (final spec in toolSet.specs) spec.name};
    final toolTraces = <Map<String, Object?>>[];
    final degradations = <AiConversationDegradation>[];
    final pageHints = <String, ({String title, List<String> commands})>{};
    final settingProposals = <(String, String), Map<String, dynamic>>{};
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
      executeTool: (call) async {
        final result = await toolSet.execute(call);
        if (!result.ok || call.name != 'get_grades' ||
            !(call.args['course'] is String || call.args['semester'] is String)) {
          return result;
        }
        return _reconcileFilteredGrades(result);
      },
      onText: updateTextPreview,
      onReasoning: updateReasoningPreview,
      onToolStarted: (call) {
        if (liveTools && publicToolNames.contains(call.name)) {
          emitLive({'event': 'ai.tool.started', 'tool': call.name});
        }
      },
      onToolFinished: (call, result) {
        if (!publicToolNames.contains(call.name)) return;
        if (call.name == aiOpenPageSpec.name && result.ok) {
          if (result.ui case {
            'serviceId': final String id,
            'title': final String title,
            'commands': final List<String> commands,
          }) {
            pageHints[id] = (title: title, commands: commands);
          }
        }
        if (call.name == aiSettingChangeToolName && result.ok) {
          final proposal = result.ui;
          if (proposal case {'key': final String key, 'value': final String value}) {
            settingProposals[(key, value)] = proposal;
          }
        }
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
      onDegradation: (degradation) {
        degradations.add(degradation);
        if (liveDegradations) {
          emitLive({
            'event': 'ai.degradation',
            'code': degradation.code,
            'message': degradation.message,
          });
        }
      },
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
        hint: [
          for (final degradation in degradations) degradation.message,
          '检查 GUI「设置 → AI 助手」中的端点和 API Key；需要排查时可用 --verbose 查看本机诊断。',
        ].join(' '),
        details: degradations.isEmpty ? traceDetails : {
          ...?traceDetails,
          'degradations': [for (final degradation in degradations) degradation.code],
        },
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
    for (final degradation in degradations) {
      human.write('\n\n${degradation.message}');
    }
    for (final MapEntry(key: id, value: hint) in pageHints.entries) {
      human.write('\n\n${_pageHelp(hint.title, hint.commands)}');
      if (HomeServiceId.values.any((service) =>
          service.name == id && service.desktopPageId != null)) {
        human.write('\n桌面直达：sjxufe settings window history open-service $id');
      }
    }
    for (final proposal in settingProposals.values) {
      human.write('\n\n${proposal['detail']}（未修改设置）。确认后可单独运行：'
          'sjxufe ai apply-setting ${proposal['key']} ${proposal['value']} --force');
    }
    if (historyAccount != null && !historySaved) {
      human.write('\n\n（本轮未写入本机对话记录。）');
    }
    return CliCommandResult(
      {
        'reply': text,
        'degradations': [for (final degradation in degradations) degradation.code],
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
        'pageHints': [
          for (final entry in pageHints.entries)
            {'serviceId': entry.key, 'title': entry.value.title, 'commands': entry.value.commands},
        ],
        'settingProposals': settingProposals.values.toList(),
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

    final data = _profileJson(profile, activeId: settings.active?.id);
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

  Map<String, Object?> _profileJson(AiConfig profile, {required String? activeId}) {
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
      'missingField': profile.missingField,
      'active': activeId == profile.id,
      'useTools': profile.useTools,
      'stream': profile.stream,
      'includeSnapshot': profile.includeSnapshot,
      'temperature': profile.temperature,
      'extraSystemPromptConfigured': profile.extraSystemPrompt.trim().isNotEmpty,
    };
  }
}
