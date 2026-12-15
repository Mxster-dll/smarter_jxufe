/// 新生入馆教育(tsgxs.jxufe.cn)领域模型。
library;

const _tsgxsImageHost = 'tsgxs.jxufe.cn';
const _tsgxsImageOrigin = 'http://$_tsgxsImageHost';

final _uploadImagePath = RegExp(
  r'^/upload/image/(?:[a-z0-9_-]+/)*[a-z0-9_.-]+\.[a-z0-9]+$',
  caseSensitive: false,
);

/// Resolve public upload paths, never arbitrary URLs or authenticated routes.
Uri? tsgxsImageUri(String path) {
  final match = _uploadImagePath.matchAsPrefix(path);
  if (match == null || match.end != path.length) return null;
  return Uri.http(_tsgxsImageHost, path);
}

/// Accept only a source emitted by [tsgxsImageUri]. Inspect the raw path so
/// URI normalization cannot hide dot segments or encoded separators.
Uri? tsgxsImageUriFromSource(String source) {
  if (!source.startsWith('$_tsgxsImageOrigin/')) return null;
  return tsgxsImageUri(source.substring(_tsgxsImageOrigin.length));
}

/// 入馆教育皮肤(版本)。登录页提供三种,学习进度为账号级(不分版本)。
class TsgxsTheme {
  final String id;
  final String label;

  const TsgxsTheme(this.id, this.label);
}

/// 三种皮肤(实测 2026-09-10,登录页 radio 值)。
const List<TsgxsTheme> tsgxsThemes = [
  TsgxsTheme('5d037bb3-12c5-4554-a3c2-d128766dd025', '书生版'),
  TsgxsTheme('e3e409c4-7b51-4a75-a58f-92201dd6e660', '战士版'),
  TsgxsTheme('7d11523c-e79c-4b9f-b119-5b40a750b90d', '校园版'),
];

/// 默认皮肤(登录页默认选中书生版)。
const String tsgxsDefaultThemeId = '5d037bb3-12c5-4554-a3c2-d128766dd025';

/// 皮肤 id → 名称(未知返回「其他版本」)。
String tsgxsThemeLabel(String id) {
  for (final t in tsgxsThemes) {
    if (t.id == id) return t.label;
  }
  return '其他版本';
}

/// 章节地图中的一个学习节点(线索)。
class TsgxsNode {
  /// 节点 id(即内容页 `/Web/Chapter/Content/<id>`)。
  final String id;

  /// 节点图标 URL(章节地图上的可点击图标)。
  final String imageUrl;

  /// 节点名称;仅部分章节在 `data-intro` 中提供,否则为 null。
  final String? name;

  const TsgxsNode({required this.id, required this.imageUrl, this.name});

  String displayTitle(int index) => name ?? '线索 ${index + 1}';

  Uri? get imageUri => tsgxsImageUri(imageUrl);
}

/// 章节(含地图节点与考点状态)。
class TsgxsChapter {
  final String id;
  final String title;

  /// 本章所有线索是否已全部学习(服务端下发,决定能否「闯关」)。
  final bool isVisitAll;

  /// 考试状态码(服务端下发):1/4=可闯关,2=链式下一章,0=未知。
  final int examinations;

  final List<TsgxsNode> nodes;

  /// 服务端未解锁:上一章未通过时,本章地图请求会被 302 到 `/html/401.html`
  /// (实测 2026-09-11)。此时只能拿到章节 id,节点/考点状态未知。
  final bool locked;

  const TsgxsChapter({
    required this.id,
    required this.title,
    required this.isVisitAll,
    required this.examinations,
    required this.nodes,
    this.locked = false,
  });

  /// 未解锁占位章(仅有 id)。
  const TsgxsChapter.locked(this.id)
    : title = '',
      isVisitAll = false,
      examinations = 0,
      nodes = const [],
      locked = true;

  /// 展示用标题:未解锁章服务端不下发标题,按序号兜底。
  String displayTitle(int index) =>
      title.isNotEmpty ? title : '第 ${index + 1} 章';

  /// 章节地图是否满足闯关条件；不代表考试已通过。
  bool get canStartExam =>
      !locked && isVisitAll && (examinations == 1 || examinations == 4);

  String get statusLabel {
    if (locked) return '未解锁';
    if (canStartExam) return '可闯关';
    return isVisitAll ? '学习中' : '待学习';
  }
}

enum TsgxsHomeDestination {
  ranking('排行榜', '全校闯关成绩排名'),
  profile('个人资料', '账号 / 姓名 / 学院信息');

  const TsgxsHomeDestination(this.label, this.subtitle);

  final String label;
  final String subtitle;
}

/// Chapter affordance on the home screen, not a guarantee of access later.
class TsgxsChapterHomeEntry {
  const TsgxsChapterHomeEntry(this.chapter, this.index, this.previous);

  final TsgxsChapter chapter;
  final int index;
  final TsgxsChapter? previous;

  String get subtitle => chapter.locked
      ? '未解锁 · 需先通过上一章的闯关考试'
      : '线索 ${chapter.nodes.length} 个';

  String? get openChapterId => chapter.locked ? null : chapter.id;

  String? get lockedMessage {
    if (!chapter.locked) return null;
    final before = previous;
    if (before == null) return '本章未解锁:请先完成前一章的线索学习与闯关';
    return '本章未解锁:需先通过「${before.displayTitle(index - 1)}」的闯关考试';
  }

  String? get previousActionLabel =>
      chapter.locked && previous != null ? '去上一章' : null;

  String? get previousActionChapterId => chapter.locked ? previous?.id : null;
}

typedef TsgxsContentDestination = ({String label, String? id});

/// 学习内容页(正文以图片形式下发)。
class TsgxsContent {
  static const emptyMessage = '本节点暂无图文内容';

  final String nodeId;
  final String title;
  final List<String> imageUrls;
  final String? prevNodeId;
  final String? nextNodeId;

  /// 返回地图的目标章节 id。
  final String? chapterId;

  const TsgxsContent({
    required this.nodeId,
    required this.title,
    required this.imageUrls,
    this.prevNodeId,
    this.nextNodeId,
    this.chapterId,
  });

  List<Uri> get imageUris => imageUrls.map(tsgxsImageUri).nonNulls.toList();

  TsgxsContentDestination get previous => (label: '上一节', id: prevNodeId);
  TsgxsContentDestination get map => (label: '返回地图', id: chapterId);
  TsgxsContentDestination get next => (label: '下一节', id: nextNodeId);
}

/// 单次考试成绩。
class TsgxsGrade {
  final String examTime;
  final String elapsed;
  final String score;

  const TsgxsGrade({
    required this.examTime,
    required this.elapsed,
    required this.score,
  });

  @override
  bool operator ==(Object other) =>
      other is TsgxsGrade &&
      other.examTime == examTime &&
      other.elapsed == elapsed &&
      other.score == score;

  @override
  int get hashCode => Object.hash(examTime, elapsed, score);
}

enum TsgxsGradeCardState {
  current,
  historyOnly,
  empty;

  bool get canOpenDetails => this != empty;

  String? get message => this == current
      ? null
      : '暂无本次成绩 · 完成五章闯关后自动生成';
}

/// 校方的「本次成绩」和「考试记录」是独立分区，历史不能代替本次。
class TsgxsGradeReport {
  TsgxsGradeReport({required this.current, required Iterable<TsgxsGrade> history})
    : history = List.unmodifiable(history);

  final TsgxsGrade? current;
  final List<TsgxsGrade> history;

  TsgxsGradeCardState get cardState => current != null
      ? TsgxsGradeCardState.current
      : history.isNotEmpty
      ? TsgxsGradeCardState.historyOnly
      : TsgxsGradeCardState.empty;

  /// 兼容原有去重的合并视图，保留本次成绩优先的顺序。
  List<TsgxsGrade> get grades => [
    ?current,
    for (final grade in history)
      if (grade != current) grade,
  ];
}

/// 排行榜行。
class TsgxsRankRow {
  final int rank;
  final String name;
  final String score;
  final String elapsed;

  const TsgxsRankRow({
    required this.rank,
    required this.name,
    required this.score,
    required this.elapsed,
  });
}

/// 排行榜(我的名次 + 全校榜单)。
class TsgxsRanking {
  final List<TsgxsRankRow> rows;
  final String note;

  const TsgxsRanking({required this.rows, this.note = ''});

  /// 榜单首行名次，不是当前账号的个人名次。
  int? get topRank => rows.isEmpty ? null : rows.first.rank;

  static const _displayLimit = 60;

  Iterable<TsgxsRankRow> get displayRows => rows.take(_displayLimit);

  int get hiddenRowCount => rows.length > _displayLimit
      ? rows.length - _displayLimit
      : 0;

  String get displaySummary => switch (topRank) {
    null => '暂无排行数据',
    final top => '共 ${rows.length} 条上榜记录 · 榜首名次 $top',
  };
}

/// 个人资料。
class TsgxsProfile {
  static const phoneBindingNotice =
      '手机号绑定需在平台个人中心完成短信验证，App 内暂未接入。';

  final String account;
  final String name;
  final String college;

  const TsgxsProfile({
    required this.account,
    required this.name,
    required this.college,
  });

  String get displayName => name.isEmpty ? '未获取姓名' : name;
  String get displayCollege => college.isEmpty ? '—' : college;

  // 调用方先决定账号是否脱敏，展示层不自行取原值。
  String displayAccount(String visibleAccount) =>
      account.isEmpty ? '账号未获取' : '账号 $visibleAccount';

  List<String> get missingFields => [
    if (account.isEmpty) 'account',
    if (name.isEmpty) 'name',
    if (college.isEmpty) 'college',
  ];
}
