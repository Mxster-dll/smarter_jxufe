import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_controller.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_avatar_provider.dart';
import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/features/data_center/presentation/dzj_my_field_row.dart';
import 'package:smarter_jxufe/features/ims/data/ims_exception.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_cards.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_profile_fields.dart';
import 'package:smarter_jxufe/features/ims/student_info/presentation/account_screen.dart';
import 'package:smarter_jxufe/shared/widgets/account_avatar.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/student_info_read.dart';

/// 「我的」页面 —— 左右双列纵排，纯色标题背景。
///
/// [showAppBar] 默认 true = 照旧带自己的导航栏；**内嵌在侧栏右栏**时（`PaneScope`
/// 注入，见 `lib/design/pane_chrome.dart` §19）由 [paneAppBar] 自动整条不画 —— 那时
/// 侧栏已高亮「我的」，再画一条只剩重复信息（2026-10-09 五轮，与设置页同一口径）。
class StudentInfoScreen extends ConsumerWidget {
  final bool showAppBar;

  const StudentInfoScreen({super.key, this.showAppBar = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final infoAsync = ref.watch(_studentInfoProvider);

    final body = infoAsync.when(
      loading: () => const AppLoadingState(),
      error: (error, _) => AppErrorState(
        title: '加载失败',
        error: error,
        retryIcon: false,
        onRetry: () => ref.invalidate(_studentInfoProvider),
      ),
      data: (info) => _buildContent(context, ref, info),
    );

    if (showAppBar) {
      // 「我在底栏的『我的』这一格上」（声明口径见 `bottom_nav_claim.dart`）。
      // 内嵌模式（侧栏右栏那一格，`showAppBar == false`）不声明：那时底栏本就不显示。
      return BottomNavClaim(
        id: 'studentInfo',
        child: Scaffold(
          appBar: paneAppBar(
            context,
            title: const Text('我的'),
            centerTitle: true,
          ),
          body: body,
        ),
      );
    }
    return body;
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, StudentInfo i) {
    const pad = 12.0;
    const colGap = 10.0;

    final account = ref.watch(currentAccountProvider);
    // 两份补充数据独立读取，取不到时仍显示教务学籍。
    final profile = mergeStudentProfileFields(
      info: i,
      account: account,
      basicInfo: ref.watch(dzjBasicInfoProvider).maybeWhen(
        data: (m) => m,
        orElse: () => const <String, String>{},
      ),
      myFields: ref.watch(dzjMyFieldsProvider).maybeWhen(
        data: (m) => m,
        orElse: () => const <String, String>{},
      ),
    );
    final cards = studentProfileCards(
      info: i, account: account, fields: profile.fields, showSensitiveLocal: true,
    );
    Widget renderCard(StudentProfileCard card) => _card(context, card.title, [
      for (final row in card.rows)
        DzjMyFieldRow(
          label: row.label,
          value: row.merge.local,
          dzj: row.merge,
          leadingIcon: _iconFor(row.label),
        ),
    ]);

    return ListView(
      padding: const EdgeInsets.all(pad),
      children: [
        _header(context, ref, studentProfileHeader(i)),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < Breakpoints.narrow;
            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: cards.map(renderCard).toList(),
              );
            }
            List<Widget> column(StudentProfileColumn side) => cards
                .where((card) => card.column == side).map(renderCard).toList();
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Column(children: column(StudentProfileColumn.left))),
                const SizedBox(width: colGap),
                Expanded(child: Column(children: column(StudentProfileColumn.right))),
              ],
            );
          },
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  // ── 头部 ──
  Widget _header(BuildContext context, WidgetRef ref, StudentProfileHeader header) => Column(
    children: [
      // 头像：绑定当前账号的本地图片 → 姓名首字 → 通用图标（三级回退）。
      // 点击打开「取图 / 移除」菜单；**不画相机角标**（用户 2026-09-11 裁定）。
      AccountAvatar(
        radius: 40,
        name: header.name,
        tooltip: '更换头像',
        onTap: () => _showAvatarSheet(context, ref),
      ),
      const SizedBox(height: 12),
      // 名字居中，退出图标紧贴右侧
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(width: 34), // 与右侧图标等宽，保证名字绝对居中
          Text(header.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(width: 2),
          IconButton(
            icon: const Icon(Icons.logout, size: 18),
            tooltip: '',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AccountScreen()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      _dotRow(
        context,
        header.college,
        header.className,
        Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 2),
      _dotRow(
        context,
        header.userId,
        header.studentId,
        Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  /// 头像操作面板：取图（相册 / 拍照）/ 移除。
  ///
  /// 图片**只存本机**的共享数据目录，并绑定到当前账号，
  /// 不联网、不随账户同步。「拍照」只在移动端出现 —— 桌面端 image_picker
  /// 没有相机实现（见 `AccountAvatarController.isMobile`）。
  Future<void> _showAvatarSheet(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(accountAvatarProvider);
    final account = controller.cardNumber;
    final hasImage = controller.hasImage;
    final isMobile = controller.isMobile;

    final action = await showModalBottomSheet<_AvatarAction>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(isMobile ? '从相册选择' : '选择图片文件'),
              subtitle: const Text('仅存本机并绑定当前账号'),
              onTap: () => Navigator.pop(sheetContext, _AvatarAction.gallery),
            ),
            if (isMobile)
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('拍照'),
                subtitle: const Text('调用相机拍一张作为头像'),
                onTap: () => Navigator.pop(sheetContext, _AvatarAction.camera),
              ),
            if (hasImage)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('移除头像'),
                subtitle: const Text('回到「姓名首字」默认头像'),
                onTap: () => Navigator.pop(sheetContext, _AvatarAction.remove),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted || controller.cardNumber != account) return;

    final result = switch (action) {
      _AvatarAction.gallery => await controller.pick(),
      _AvatarAction.camera => await controller.pick(
        source: AvatarSource.camera,
      ),
      _AvatarAction.remove => await controller.clear(),
    };
    if (!context.mounted) return;

    String? message;
    if (result == AvatarActionResult.updated) {
      message = action == _AvatarAction.remove ? '头像已移除' : '头像已更新';
    } else if (result == AvatarActionResult.permissionDenied) {
      message = '没有相机权限：请在系统设置里允许本应用使用相机';
    } else if (result == AvatarActionResult.failed) {
      message = '头像操作失败，请重试';
    }
    if (message == null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ── 点居中行 ──
  Widget _dotRow(
    BuildContext context,
    String left,
    String right,
    TextStyle? style,
  ) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Expanded(
          child: Text(
            left,
            textAlign: TextAlign.end,
            style: style?.copyWith(color: color),
          ),
        ),
        Text(' · ', style: style?.copyWith(color: color)),
        Expanded(
          child: Text(
            right,
            textAlign: TextAlign.start,
            style: style?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  // ── 卡片 ──
  Widget _card(BuildContext context, String title, List<Widget> rows) {
    // 卡头条带：浅色逐值不变（原来的粉 `#EFA0A0` + 黑字）；深色改为「主题红 22%
    // 叠在卡片底」+ 正文色文字 —— 用户 2026-09-17：「个人主页卡片的顶部颜色没有
    // 适配」。原来两侧都写死粉底黑字，深色下粉带刺眼、黑字也几乎看不见。
    final dark = AppColors.isDark(context);
    final bandColor = dark
        ? AppColors.statusFill(context, Theme.of(context).colorScheme.primary)
        : StatusPalette.infoBand;
    final bandTextColor = dark
        ? AppColors.textBase(context)
        : StatusPalette.infoBandInk;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        color: AppColors.card(context),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              color: bandColor,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: bandTextColor,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: rows,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 键值行 ──
//
// [dzj] = 这一行在**学校个人数据中心**里的那一份（见 `dzj_my_fields.dart`）。
// 三条规则（用户 2026-09-20 七轮）：本地有值就不覆盖；本地空则用数据中心的值并**换色**；
// 两边都有且不一样 → 值还是本地那一份，尾巴上挂一枚「冲突」胶囊，点开看两份值。
IconData? _iconFor(String label) => switch (label) {
  '姓名' => Icons.person,
  '拼音' => Icons.translate,
  '曾用名' => Icons.badge,
  '性别' => Icons.wc,
  '民族' => Icons.flag,
  '出生日期' => Icons.cake,
  '出生地' => Icons.location_on,
  '入学年级' => Icons.school,
  '学制' => Icons.timeline,
  '报到时间' => Icons.login,
  '招生季节' => Icons.wb_sunny,
  '入学方式' => Icons.how_to_reg,
  '入学前学历' => Icons.school_outlined,
  '培养层次' => Icons.trending_up,
  '培养方式' => Icons.psychology,
  '考生类别' => Icons.group,
  '录取专业' => Icons.assignment,
  '身份证号' => Icons.badge_outlined,
  '身份证别码' => Icons.key,
  '身份证照片' => Icons.photo,
  '身份证正面' => Icons.credit_card,
  '政治面貌' => Icons.account_balance,
  '文化程度' => Icons.menu_book,
  '户口性质' => Icons.home,
  '健康状况' => Icons.favorite,
  '考生特征' => Icons.emoji_events,
  '考生号' => Icons.confirmation_number,
  '准考证号' => Icons.assignment_ind,
  '高考总分' => Icons.scoreboard,
  '文化成绩' => Icons.grade,
  '考生特长' => Icons.star,
  '生源专业' => Icons.workspaces_outline,
  '招生省市类型' => Icons.map,
  '培养对象' => Icons.person_outline,
  '生源来源' => Icons.input,
  '一卡通号' => Icons.credit_card,
  '学号' => Icons.pin,
  '序号' => Icons.format_list_numbered,
  '入学号' => Icons.login,
  '院系' => Icons.account_balance_outlined,
  '专业' => Icons.work,
  '专业方向' => Icons.explore,
  '班级' => Icons.meeting_room,
  '学科门类' => Icons.category,
  '宿舍名称' => Icons.bed,
  '宿舍信息' => Icons.info,
  '电话' => Icons.phone,
  '邮箱' => Icons.email,
  '通讯地址' => Icons.location_city,
  '邮编' => Icons.markunread_mailbox,
  '籍贯' => Icons.holiday_village,
  '生源省份' => Icons.public,
  '生源地' => Icons.place,
  '生源地单位' => Icons.business,
  '联系人' => Icons.contacts,
  '家庭联系人' => Icons.family_restroom,
  '家庭联系人方式' => Icons.phone,
  '宿舍电话' => Icons.phone_in_talk,
  '辅导员' => Icons.supervisor_account,
  '是否贫困' => Icons.volunteer_activism,
  '贫困类型' => Icons.priority_high,
  '入党团时间' => Icons.event,
  '年总收入' => Icons.attach_money,
  '人均收入' => Icons.money,
  '学籍卡编号' => Icons.credit_score,
  '外语语种' => Icons.language,
  '计算机等级' => Icons.computer,
  '所属集团' => Icons.corporate_fare,
  '班主任' => Icons.supervisor_account,
  '班主任电话' => Icons.phone_in_talk,
  '宿舍评分' => Icons.star_half,
  // 用户 2026-09-20 二轮：「这些新添加的项，前面也要有 icon，要与现有项统一」
  // —— 上一轮从数据中心新接进来的行（录取时间/毕业中学/证件类型/学籍状态…）
  // 当时漏了图标，这一批补齐；`test/student_info_icons_test.dart` 会守住
  // 「页面上出现的每一行标签都必须有图标」。
  '录取时间' => Icons.event_available,
  '预计毕业日期' => Icons.event_busy,
  '毕业中学' => Icons.history_edu,
  '录取成绩' => Icons.insights,
  '录取批次' => Icons.layers,
  '录取志愿' => Icons.how_to_vote,
  '通知书号' => Icons.article,
  '证件类型' => Icons.card_membership,
  '学生身份' => Icons.person_pin,
  '学生类型' => Icons.groups,
  '是否预科生' => Icons.rule,
  '当前状态' => Icons.timelapse,
  '学籍状态' => Icons.verified_user,
  '银行账号' => Icons.account_balance_wallet,
  '所属校区' => Icons.apartment,
  '家庭住址' => Icons.house,
  '担任职务' => Icons.manage_accounts,
  '获得奖励' => Icons.workspace_premium,
  _ => null,
};

/// 页面只适配账号与 Riverpod 生命周期；读取、缓存及在线策略统一由 AppKernel 承担。
final _studentInfoProvider = FutureProvider.autoDispose<StudentInfo>((
  ref,
) async {
  final account = ref.watch(currentAccountProvider);
  final result = await AppKernel.instance.readStudentInfo(
    account: account,
    offline: false,
  );
  return switch (result.status) {
    StudentInfoReadStatus.loaded => result.info!,
    StudentInfoReadStatus.accountMismatch => throw ImsApiException(
      '学籍缓存所属账号与当前账号不一致',
    ),
    StudentInfoReadStatus.cacheMiss => throw ImsApiException(
      '获取学生信息失败：未找到学籍缓存',
    ),
    StudentInfoReadStatus.failed => throw ImsApiException(
      result.failureMessage ?? '获取学生信息失败',
    ),
  };
});

/// 头像面板动作。
enum _AvatarAction { gallery, camera, remove }
