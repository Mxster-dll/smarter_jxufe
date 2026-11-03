/// 材料库的两个「挑一个」页面（2026-09-20 从 `materials_screen.dart` 外提 · 架构审查 ⑥）。
///
/// 原同文件私有件 `_MaterialTypePickerPage`（选材料类型，83 行）/ `_ActivityPickPage` + State
/// （选活动，213 行）+ 两个顶层小函数 `_dimLabel` / `_zcTypeIcon` —— 整体搬到本文件并改为公开名
/// （`_` 是库私有，跨文件即不可见）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/section_title.dart';

import 'package:smarter_jxufe/design/app_card.dart';

import 'package:smarter_jxufe/design/app_theme.dart';

import 'package:smarter_jxufe/features/zongce/domain/zc_activity.dart';

import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';

String materialDimLabel(String dim) => switch (dim) {
  'z' => '智育',
  'd' => '德育',
  't' => '体育',
  'm' => '美育',
  'l' => '劳育',
  _ => '',
};

IconData materialTypeIcon(ZcTypeId id) => switch (id) {
  ZcTypeId.contest => Icons.emoji_events_outlined,
  ZcTypeId.paper => Icons.description_outlined,
  ZcTypeId.foreign => Icons.translate,
  ZcTypeId.startup => Icons.rocket_launch_outlined,
  ZcTypeId.honorP || ZcTypeId.honorG => Icons.workspace_premium_outlined,
  ZcTypeId.deed => Icons.favorite_outline,
  ZcTypeId.eduCon || ZcTypeId.eduPart => Icons.school_outlined,
  ZcTypeId.servicePost => Icons.groups_outlined,
  ZcTypeId.sportComp ||
  ZcTypeId.psych ||
  ZcTypeId.sportTeam => Icons.directions_run,
  ZcTypeId.artsComp || ZcTypeId.artAct => Icons.palette_outlined,
  ZcTypeId.media => Icons.campaign_outlined,
  ZcTypeId.social => Icons.handshake_outlined,
  ZcTypeId.laborAct => Icons.construction_outlined,
  ZcTypeId.dorm => Icons.home_outlined,
};

/// 一级页的返回值：选了具体类型，或要走「上传证书 → AI 识别」。
sealed class MaterialPickResult {
  const MaterialPickResult();
}

/// 选了某一类材料（走原来的两级向导）。
class MaterialTypePicked extends MaterialPickResult {
  const MaterialTypePicked(this.id);

  final ZcTypeId id;
}

/// 「上传证书，AI 识别」：图片与 AI 调用由调用方（材料库根页）负责。
class MaterialScanRequested extends MaterialPickResult {
  const MaterialScanRequested();
}

/// 第一级页：19 类活动（材料类型）按五育分组，点选返回 [MaterialTypePicked]；
/// 顶部另有「上传证书，AI 识别」入口（返回 [MaterialScanRequested]）。
class MaterialTypePickerPage extends StatelessWidget {
  const MaterialTypePickerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('选择活动类型'), centerTitle: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _aiScanCard(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
            child: Text(
              '第一步 · 这份证明材料属于哪一类活动？',
              style: TextStyle(fontSize: 12.5, color: scheme.outline),
            ),
          ),
          for (final dim in _dimOrder) ..._dimSection(context, dim),
        ],
      ),
    );
  }

  /// 「上传证书，AI 识别」入口（用户 2026-11-03）。
  ///
  /// 只负责**发起**：取图 + 调 AI 都在 `materials_screen`（它才拿得到 provider 与 store）。
  Widget _aiScanCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      margin: const EdgeInsets.only(top: 4),
      elevation: 0,
      shape: appCardShape(context),
      child: InkWell(
        borderRadius: BorderRadius.circular(kAppCardRadius),
        onTap: () => Navigator.of(context).pop(const MaterialScanRequested()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.tint(context, scheme.primary, 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.document_scanner_outlined,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '上传证书，AI 识别',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '拍 / 选一张证书照片，自动判断类型并填好名称、级别、日期；'
                      '图片会发送给你在「设置 → AI 助手」配置的服务商。',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: scheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward, size: 18, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _dimSection(BuildContext context, String dim) {
    final scheme = Theme.of(context).colorScheme;
    final specs = [
      for (final s in zcTypeSpecs)
        if (s.dim == dim) s,
    ];
    if (specs.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Row(
          children: [
            appSectionTitle(
              context,
              text: '${materialDimLabel(dim)} · ${specs.length}',
            ),
          ],
        ),
      ),
      for (final s in specs)
        AppCard(
          margin: const EdgeInsets.only(bottom: 8),
          elevation: 0,
          shape: appCardShape(context),
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
            leading: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.tint(context, scheme.primary, 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(materialTypeIcon(s.id), size: 19, color: scheme.primary),
            ),
            title: Text(
              s.label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              s.section,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.outline),
            ),
            trailing: Icon(
              Icons.chevron_right,
              size: 18,
              color: scheme.outlineVariant,
            ),
            onTap: () => Navigator.of(context).pop(MaterialTypePicked(s.id)),
          ),
        ),
    ];
  }
}

/// 第二级页：某类型的具体活动/档位候选；点选返回 [_PickOutcome]。
class ActivityPickPage extends StatefulWidget {
  final ZcTypeSpec spec;

  /// 选中候选（或「直接填写」传 `null`）后的处理，返回是否保存成功。
  /// 由本页调用而不是 `pop` 返回值：本页要**留在路由栈上**以便连续添加。
  final Future<bool> Function(ZcActivityItem? item) onPicked;

  const ActivityPickPage({
      super.key,
      required this.spec, required this.onPicked});

  @override
  State<ActivityPickPage> createState() => ActivityPickPageState();
}

class ActivityPickPageState extends State<ActivityPickPage> {
  late final List<ZcActivityItem> _all;
  final _searchCtrl = TextEditingController();
  String _q = '';

  ZcTypeSpec get _spec => widget.spec;
  bool get _isContest => _spec.id == ZcTypeId.contest;

  /// 荣誉称号（个人 / 集体）：候选 = 学校《荣誉体系》里的荣誉名称
  /// （用户 2026-10-12 要求「可以直接给出若干待选项」）。
  bool get _isHonor =>
      _spec.id == ZcTypeId.honorP || _spec.id == ZcTypeId.honorG;

  /// 候选页是否带搜索框（竞赛目录 / 荣誉名称值得搜；档位只有几条，不必）。
  bool get _searchable => _isContest || _isHonor;

  @override
  void initState() {
    super.initState();
    _all = zcActivityItems(_spec);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 搜索口径 = `zcActivityMatches`（去空白/标点/零宽 + 关键词/别名/复合赛事
  /// 子项，用户 2026-09-18：搜「大数据挑战赛」「华为ICT大赛」都要命中）。
  List<ZcActivityItem> _visible() => [
    for (final it in _all)
      if (zcActivityMatches(it, _q)) it,
  ];

  Future<void> _pick(ZcActivityItem it) async {
    final saved = await widget.onPicked(it);
    if (!mounted || !saved) return;
    // 保存成功 → 清空搜索、留在本页继续挑下一个（用户要求「停留在竞赛选择页」）。
    _searchCtrl.clear();
    setState(() => _q = '');
  }

  Future<void> _direct() => widget.onPicked(null);

  /// 第二步的说明文案（按类型换：竞赛看目录、荣誉看《荣誉体系》、其余看档位）。
  String get _stepHint {
    if (_isContest) {
      return '第二步 · 选择比赛（自动带回名称与类别，共 ${_all.length} 项）';
    }
    if (_isHonor) {
      return '第二步 · 选择荣誉名称（按学校《荣誉体系》收录 ${_all.length} 项，'
          '级别自动预选，可再改）';
    }
    return '第二步 · 选择具体档位/名目（级别自动预选，可再改）';
  }

  /// 搜索框提示语（按类型换措辞）。
  String get _searchHint => _isContest
      ? '搜索比赛名称，如 数学建模 / RoboMaster / CCPC'
      : '搜索荣誉名称，如 三好学生 / 国家奖学金 / 优秀团员';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _visible();
    return Scaffold(
      appBar: AppBar(title: Text(_spec.label), centerTitle: false),
      body: Column(
        children: [
          if (_searchable)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: _searchHint,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(kAppCardRadius),
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                  child: Text(
                    _stepHint,
                    style: TextStyle(fontSize: 12.5, color: scheme.outline),
                  ),
                ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                    child: Text(
                      _isContest
                          ? '未找到匹配「$_q」的比赛，可直接在下方手动填写'
                          : '未找到匹配「$_q」的选项，可直接在下方手动填写',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: scheme.outline),
                    ),
                  )
                else
                  // 有分组（竞赛的 Ⅰ~Ⅳ 类 / 荣誉的国家级·校级…）就按组排版；
                  // 档位类候选的 `group` 为空 → 原样平铺，标题也不会多出来。
                  ..._grouped(context, items),
                const SizedBox(height: 12),
                _directCard(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 候选按 `group` 分组排版：竞赛 = Ⅰ~Ⅳ 类、荣誉称号 = 国家级 / 校级·综合 / 校级·单项；
  /// 档位类候选的 `group` 为空 → 不插小标题、原样平铺（「其他」项同样不分组）。
  List<Widget> _grouped(BuildContext context, List<ZcActivityItem> items) {
    final scheme = Theme.of(context).colorScheme;
    final out = <Widget>[];
    String? cur;
    for (final it in items) {
      if (it.other) {
        out.add(_candidateTile(context, it));
        continue;
      }
      if (it.group != null && it.group != cur) {
        cur = it.group;
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
            child: Text(
              cur!,
              style: TextStyle(
                fontSize: 12,
                color: scheme.outline,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      }
      out.add(_candidateTile(context, it));
    }
    return out;
  }

  Widget _candidateTile(BuildContext context, ZcActivityItem it) {
    final scheme = Theme.of(context).colorScheme;
    final icon = it.other
        ? Icons.edit_outlined
        : _isContest
        ? Icons.emoji_events_outlined
        : _isHonor
        ? Icons.workspace_premium_outlined
        : Icons.tune;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: appCardShape(context),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
        leading: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.tint(context, scheme.primary, 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: scheme.primary),
        ),
        title: Text(
          it.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        subtitle: it.other
            ? Text(
                _isHonor
                    ? '学院 / 部门设立的荣誉，名称自行填写'
                    : '手动填写名称（比赛类将自动识别类别）',
                style: TextStyle(fontSize: 11, color: scheme.outline),
              )
            : null,
        trailing: Icon(
          Icons.chevron_right,
          size: 18,
          color: scheme.outlineVariant,
        ),
        onTap: () => _pick(it),
      ),
    );
  }

  Widget _directCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: appCardShape(context),
      child: InkWell(
        borderRadius: BorderRadius.circular(kAppCardRadius),
        onTap: _direct,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Icon(Icons.create_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '直接填写（不选具体活动）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _isContest
                          ? '手动输入比赛名称，提交时将自动识别类别'
                          : _isHonor
                          ? '荣誉不在名单里（如院级荣誉）时手动填写名称与级别'
                          : '手动填写名称与档位',
                      style: TextStyle(fontSize: 11, color: scheme.outline),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward, size: 18, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}

const _dimOrder = ['z', 'd', 't', 'm', 'l'];
