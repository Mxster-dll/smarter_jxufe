/// 工具集：学籍信息、App 设置（读 + 写）、页面跳转。
///
/// 这里有一个**写操作**（`update_app_setting`）与一个「给界面递按钮」的工具
/// （`open_page`），是全模块唯一会改动 App 状态的地方：
/// - 写操作走 [AiWriteGate]（用户拍板的「写操作二次确认」）；
/// - `open_page` **不自己跳转** —— 它只把「打开哪个页面」作为结果交给界面，
///   由对话页渲染一个跳转按钮。理由是用户正在读回答，凭空换页会把人踢出对话。
library;

import 'package:smarter_jxufe/features/ai/data/ai_settings_store.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_page_target.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_setting_change.dart';
import 'package:smarter_jxufe/features/ai/tools/ai_tool.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';

import 'package:flutter/material.dart' show ThemeMode;

/// 查我的学籍信息（我是谁 / 哪个学院哪个专业哪个班）。
class GetStudentInfoTool extends AiTool {
  const GetStudentInfoTool();

  @override
  AiToolSpec get spec => AiToolSpec(
    name: 'get_student_info',
    description:
        '查我的学籍信息：姓名、学号、学院、专业、班级、年级、辅导员、宿舍等。'
        '回答「我是哪个专业的」「我辅导员是谁」这类问题时用它。'
        '**不要**回传身份证号、家庭收入、高考分数这类敏感字段。',
    parameters: aiObjectSchema({
      'field': aiStrProp(
        '只取某一项（可选）',
        enums: ['basic', 'contact', 'dorm', 'origin'],
        fallbackHint: 'basic=基本信息（默认），contact=联系方式，dorm=宿舍，origin=生源地',
      ),
    }),
  );

  @override
  Future<AiToolResult> run(AiToolContext ctx, Map<String, dynamic> args) async {
    final a = AiArgs(args);
    final field = (a.optStr('field') ?? 'basic').toLowerCase();
    if (a.hasError) return AiToolResult.fail(a.errorText);

    final StudentInfo? info;
    try {
      final repo = await ctx.ref.read(studentInfoRepositoryProvider.future);
      // `getCachedStudentInfo()` 是同步的 `Either<Failure, StudentInfo?>`
      info = repo.getCachedStudentInfo().fold((_) => null, (v) => v);
    } catch (e) {
      return AiToolResult.fail('学籍信息读取失败：$e');
    }
    if (info == null) {
      return const AiToolResult.ok(
        '本地还没有学籍缓存。可以让用户先打开一次「学籍信息」页面，之后就能离线查询了。',
      );
    }

    final lines = <String>[];
    void add(String label, String value) {
      if (value.trim().isNotEmpty) lines.add('$label：${value.trim()}');
    }

    switch (field) {
      case 'contact':
        add('手机', info.phone);
        add('邮箱', info.email);
        add('通讯地址', info.address);
        add('家庭联系人', info.familyContact);
        add('家庭联系电话', info.familyContactPhone);
      case 'dorm':
        add('宿舍', info.dormName);
        add('宿舍信息', info.dormInfo);
        add('宿舍电话', info.dormPhone);
      case 'origin':
        add('籍贯', info.hometown);
        add('生源省份', info.originProvince);
        add('生源地', info.originPlace);
        add('政治面貌', info.politicalStatus);
      default:
        add('姓名', info.name);
        add('学号', info.studentId.isNotEmpty ? info.studentId : info.serialNo);
        add('性别', info.gender);
        add('学院', info.college);
        add('专业', info.major);
        if (info.majorDirection.trim().isNotEmpty) add('专业方向', info.majorDirection);
        add('班级', info.className);
        add('年级', info.enrollYear);
        add('培养层次', info.trainLevel);
        add('学制', info.studyYears.isEmpty ? '' : '${info.studyYears} 年');
        add('辅导员', info.advisor);
        add('宿舍', info.dormName);
    }

    if (lines.isEmpty) {
      return AiToolResult.ok('学籍缓存里这一类信息是空的（field=$field）。');
    }
    return AiToolResult.ok(
      '${info.name} 的学籍信息（$field）：\n${lines.map((l) => '· $l').join('\n')}',
      ui: {'kind': 'studentInfo', 'field': field},
    );
  }
}

/// 读 App 设置。
class GetAppSettingsTool extends AiTool {
  const GetAppSettingsTool();

  @override
  AiToolSpec get spec => AiToolSpec(
    name: 'get_app_settings',
    description:
        '读取这个 App 当前的设置项：外观模式（深色/浅色）、主页布局（宫格/侧栏）、'
        '我的校区、AI 助手（悬浮球开关、工具轮次上限、当前模型）。'
        '用户问「现在是什么设置」「我的校区设的是哪个」时用它。',
    parameters: aiObjectSchema({}),
  );

  @override
  Future<AiToolResult> run(AiToolContext ctx, Map<String, dynamic> args) async {
    final rows = <String>[];

    final theme = ctx.ref.read(themeModeStoreProvider).mode;
    rows.add('· 外观模式：${aiThemeModeNameLabel(theme.name)}');

    final layout = ctx.ref.read(homeLayoutStoreProvider).layout;
    rows.add('· 主页布局：${layout.label}（${layout.description}）');

    final campus = ctx.ref.read(myCampusStoreProvider).campus;
    rows.add('· 我的校区：${campus?.label ?? '未设置'}');

    final ai = ctx.ref.read(aiSettingsStoreProvider).settings;
    rows
      ..add('· AI 悬浮球：${ai.floatingBall ? '开启' : '关闭'}')
      ..add('· AI 工具调用轮次上限：${ai.maxToolRounds}')
      ..add(
        '· AI 当前配置：${ai.active == null ? '未配置' : '${ai.active!.name}（${ai.active!.model}）'}',
      );

    return AiToolResult.ok(
      '当前设置：\n${rows.join('\n')}',
      ui: const {'kind': 'settings'},
    );
  }
}

/// 改 App 设置（**写操作，需用户二次确认**）。
class UpdateAppSettingTool extends AiTool {
  const UpdateAppSettingTool();

  @override
  bool get mutating => true;

  @override
  AiToolSpec get spec => aiSettingChangeSpec(proposalOnly: false);

  @override
  Future<AiToolResult> run(AiToolContext ctx, Map<String, dynamic> args) async {
    final a = AiArgs(args);
    final key = a.str('key');
    final value = a.str('value');
    if (a.hasError) return AiToolResult.fail(a.errorText);

    final AiSettingChange plan;
    try {
      plan = AiSettingChange.parse(key, value);
    } on FormatException catch (error) {
      return AiToolResult.fail(error.message);
    }

    final approved = await ctx.gate.confirm(
      AiWriteRequest(
        toolName: spec.name,
        title: plan.title,
        detail: plan.detail,
        args: {'key': plan.key.wireName, 'value': plan.value},
      ),
    );
    if (!approved) {
      return const AiToolResult.fail('用户拒绝了这次修改，设置保持不变。不要重试，如实告知用户即可。');
    }

    try {
      await switch (plan.key) {
        AiSettingKey.themeMode => ctx.ref.read(themeModeStoreProvider)
            .save(ThemeMode.values.byName(plan.value)),
        AiSettingKey.homeLayout => ctx.ref.read(homeLayoutStoreProvider)
            .save(HomeLayout.values.byName(plan.value)),
        AiSettingKey.myCampus => ctx.ref.read(myCampusStoreProvider)
            .save(MyCampus.fromName(plan.value)),
        AiSettingKey.floatingBall => ctx.ref.read(aiSettingsStoreProvider)
            .setFloatingBall(plan.value == 'true'),
        AiSettingKey.maxToolRounds => ctx.ref.read(aiSettingsStoreProvider)
            .setMaxToolRounds(int.parse(plan.value)),
      };
    } catch (e) {
      return AiToolResult.fail('修改失败：$e');
    }
    return AiToolResult.ok(
      '${plan.title} —— 已完成。${plan.after}',
      ui: {'kind': 'settingChanged', 'key': plan.key.wireName, 'value': plan.value},
    );
  }
}

/// 给用户一个「打开某个页面」的按钮（**不自己跳转**）。
class OpenPageTool extends AiTool {
  const OpenPageTool();

  @override
  AiToolSpec get spec => aiOpenPageSpec;

  @override
  Future<AiToolResult> run(AiToolContext ctx, Map<String, dynamic> args) async {
    final a = AiArgs(args);
    final page = a.str('page');
    if (a.hasError) return AiToolResult.fail(a.errorText);

    final matches = aiPageMatches(page);
    if (matches.length != 1) {
      return AiToolResult.fail(aiPageNoTargetMessage(matches));
    }
    final entry = matches.single;
    return AiToolResult.ok(
      '已为用户准备好「${entry.title}」页面的跳转按钮（用户点击后才会打开）。',
      ui: {'kind': 'navigate', 'title': entry.title},
    );
  }
}
