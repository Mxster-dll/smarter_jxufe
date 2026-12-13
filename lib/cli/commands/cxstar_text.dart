import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';

/// Render only the already projected fields. In particular, never fetch a
/// report to decorate a plain overview or reopen a book to find its position.
String? cxstarText(String view, Map<String, Object?> data) => switch (view) {
  'overview' => _overview(data),
  'screen' => [
    _panel(data['overview'] as Map, _overview),
    _panel(data['classicCredit'] as Map, _classicCredit),
  ].join('\n\n'),
  'report' || 'overview-report' => _report(data),
  'progress' =>
    data['page'] == null
        ? '书号 ${data['bookId']}：暂无续读位置。'
        : '书号 ${data['bookId']}：续读位置为第 ${data['page']} 页。',
  'categories' => _categories(data),
  'books' || 'search' => _books(data),
  'session' =>
    data['renewed'] == true
        ? '已重新获取个人阅读会话。'
        : '本机手工令牌：${data['manualTokenConfigured'] == true ? '已配置' : '未配置'}（对本安装生效）。',
  'read' => _readerExit(data),
  _ => null,
};

String _panel(Map panel, String Function(Map) render) {
  if (panel['data'] case final Map data) return render(data);
  final error = panel['error'] as Map;
  return '${error['message']}（${error['code']}）';
}

String _overview(Map data) {
  final session = data['sessionPanel'] as Map;
  final summary = data['summary'] as Map;
  final metrics = summary['display'] as Map?;
  final records = data['records'] as List;
  return [
    '畅想之星 · ${session['sourceDescription']}',
    if (session['sharedDataNotice'] case final String notice) notice,
    if (data['fallbackNote'] case final String note) note,
    '阅读本数：${summary['readCount']} 本 · 读完本数：${metrics?['finishCount'] ?? '${summary['finishCount']} 本'}',
    '累计时长：${metrics?['readDuration'] ?? cxstarDurationText(summary['readMinutes'])} · '
        '今日时长：${metrics?['todayReadDuration'] ?? cxstarDurationText(summary['todayReadMinutes'])}',
    '笔记 / 书评：${metrics?['notesAndComments'] ?? '${summary['noteCount']} / ${summary['commentCount']}'}',
    '',
    if (records.isEmpty) '暂无阅读记录。' else '阅读记录',
    for (final record in records.cast<Map>()) ..._record(record),
  ].join('\n');
}

Iterable<String> _record(Map record) sync* {
  final display = record['display'] as Map?;
  final id = record['bookId'] as String;
  final key = record['canOpenReader'] == true ? '书号：$id' : '书号无效，无法打开阅读器';
  final status =
      display?['statusLabel'] ?? (record['finished'] == true ? '已读完' : '阅读中');
  yield '${display?['title'] ?? record['title']} · $status · $key';
  if (display?['subtitle'] case final String subtitle
      when subtitle.isNotEmpty) {
    yield '  $subtitle';
  }
  switch (record['reportStatus']) {
    case 'available':
      yield '  ${record['report']['display']['recordSummary']}';
    case 'no_report':
      yield '  暂无阅读报告。';
    case 'unavailable':
      yield '  阅读报告读取失败。';
  }
  if (record['canRequestReport'] == true) {
    yield '  阅读报告：cxstar overview-report -- $id';
  }
}

String _classicCredit(Map data) {
  final empty = data['emptyState'];
  return [
    '学分平台 · ${data['label']}明细',
    if (empty is Map) ...[
      '${empty['title']}',
      '${empty['message']}',
    ] else ...[
      '共 ${data['summary']['recordCount']} 条记录',
      ...(data['highlights'] as List).cast<String>(),
      for (final field in data['identity'] ?? const [])
        '${field['label']}：${field['value']}',
      for (final record in data['records']) ...[
        '${record['title']}',
        for (final field in record['fields'])
          '  ${field['label']}：${field['value']}',
      ],
    ],
  ].join('\n');
}

String _report(Map data) {
  final report = data['report'] as Map?;
  if (report == null) return '书号 ${data['bookId']}：暂无阅读报告。';
  final display = report['display'] as Map;
  return [
    '阅读报告 · ${report['title'] == '' ? '书号 ${data['bookId']}' : report['title']}',
    '累计阅读：${display['readDuration']}',
    '阅读天数：${display['readDays']}',
    '阅读次数：${display['readCount']}',
    '首次阅读：${display['firstRead']}',
    '最近阅读：${display['lastRead']}',
    '完成时间：${display['completion']}',
    if (display['longestRead'] case final String text) '单次最长：$text',
    if (display['noteCount'] case final String text) '笔记数：$text',
    '${display['durationNote']}',
  ].join('\n');
}

String _categories(Map data) {
  final groups = data['groups'] as List;
  return [
    '${data['venueName'] == '' ? '书架' : data['venueName']} · 共 ${data['total']} 本',
    if (groups.isEmpty) '暂无分类，可用 cxstar books 查看全部图书。',
    for (final group in groups) ...[
      '${group['label']}（--shelf-group ${group['key']}）',
      for (final root in group['roots']) ..._category(root, '  '),
    ],
  ].join('\n');
}

Iterable<String> _category(Map node, String indent) sync* {
  yield '$indent${node['name']} · ${node['total']} 本 · 分类号：${node['id']}';
  for (final child in node['children']) {
    yield* _category(child, '$indent  ');
  }
}

String _books(Map data) {
  final title =
      data['resultTitle'] ?? '分类 ${data['categoryId']} · 共 ${data['total']} 本';
  final books = data['books'] as List;
  return [
    '$title · 第 ${data['page']} 页',
    if (books.isEmpty) data['emptyText'] ?? '本页没有更多图书。',
    for (final book in books) ...[
      '${book['title'] == '' ? '（无书名）' : book['title']} · '
          '${isCxstarResourceId(book['id']) ? '书号：${book['id']}' : '书号无效，无法打开阅读器'}',
      if (book['displaySubtitle'] != '') '  ${book['displaySubtitle']}',
    ],
    if (data['hasMore'] == true) '下一页：--page ${(data['page'] as int) + 1}',
  ].join('\n');
}

String _readerExit(Map data) {
  final status = data['readerStatus'] as Map?;
  final passwords = data['openPasswords'] as Map?;
  return [
    '${data['title']} · 第 ${status?['pageLabel'] ?? data['lastPage']} 页',
    if (data['totalPages'] == null)
      '总页数未知，本次可导航至第 ${data['navigationLastPage']} 页。',
    if (data['todayReadMinutes'] == null)
      '今日已计时长暂未取到。'
    else
      status?['todayLabel'] ?? '今日已计 ${data['todayReadMinutes']} 分',
    if (data['resumeWarning'] case final String warning) warning,
    if (data['failedPage'] case final int page) '第 $page 页未能打开。',
    if (data['progressWarning'] case final String warning)
      warning
    else if (data['progressSaved'] == true)
      '已保存第 ${data['lastPage']} 页的续读位置。'
    else
      '本次未更新续读位置。',
    for (final file in (data['files'] as Map).entries)
      '第 ${file.key} 页：${file.value}${passwords == null ? '' : ' · 口令：${passwords[file.key]}'}',
    '阅读会话已结束，已停止心跳。',
  ].join('\n');
}
