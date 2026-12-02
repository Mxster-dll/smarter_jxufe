/// 数据中心补充模块的纯 Dart 领域模型。
///
/// 这里刻意不携带图标、MaterialColor 等 Flutter 展示信息，使数据中心
/// repository、AppKernel 和 CLI 可以在没有 Flutter runtime 的情况下复用同一套模型。
library;

/// 补充模块（决定卡片标题与空态文案；视觉属性由 Flutter facade 提供）。
enum DzjExtraModule {
  courses('courses', '本学期课程', '本学期没有读到选课记录。'),
  seat('seat', '图书馆座位预约', '本年没有座位预约记录。'),
  aid('aid', '助学金与勤工助学', '没有助学金 / 勤工助学记录。');

  const DzjExtraModule(this.key, this.title, this.emptyText);

  final String key;
  final String title;
  final String emptyText;

  static DzjExtraModule? fromKey(String key) {
    for (final module in values) {
      if (module.key == key) return module;
    }
    return null;
  }
}

/// 一条信息：左边一句说明、右边一个值、可选一行小字。
class DzjInfoItem {
  final String label;
  final String value;
  final String detail;

  const DzjInfoItem({required this.label, this.value = '', this.detail = ''});

  bool get isEmpty => label.isEmpty && value.isEmpty && detail.isEmpty;
}

/// 一个模块的结果：条目 + 服务端总数。
class DzjExtraBlock {
  final DzjExtraModule module;
  final List<DzjInfoItem> items;
  final int total;

  const DzjExtraBlock({
    required this.module,
    required this.items,
    this.total = 0,
  });

  bool get isEmpty => items.isEmpty;
}

/// 整份补充信息：模块 key → 结果块（只含成功的模块）。
class DzjExtraInfo {
  final Map<String, DzjExtraBlock> blocks;

  const DzjExtraInfo({this.blocks = const {}});

  static const DzjExtraInfo empty = DzjExtraInfo();

  DzjExtraBlock? block(DzjExtraModule module) => blocks[module.key];

  bool get isEmpty => blocks.isEmpty;
}

/// 取字符串（容错：任意值 → 字符串，空值 → 空串）。
String dzjText(Object? value) {
  if (value == null) return '';
  final text = value.toString().trim();
  return text == 'null' ? '' : text;
}

/// 数字（容错）：数字 / 数字字符串 → 去掉多余的小数零；其余原样。
String dzjNumText(Object? value) {
  final text = dzjText(value);
  final number = double.tryParse(text);
  if (number == null) return text;
  return number == number.roundToDouble()
      ? number.toInt().toString()
      : number.toString();
}

/// 本学期选修课程行 → 条目。
DzjInfoItem? dzjCourseItem(Map<String, dynamic> row) {
  final name = dzjText(row['kcmc']);
  if (name.isEmpty) return null;
  final credit = dzjNumText(row['kcxf']);
  final kind = dzjText(row['kclb']);
  final exam = dzjText(row['khfs']);
  return DzjInfoItem(
    label: name,
    value: credit.isEmpty ? '' : '$credit 学分',
    detail: [kind, exam].where((value) => value.isNotEmpty).join(' · '),
  );
}

/// 座位预约行 → 条目。
DzjInfoItem? dzjSeatItem(Map<String, dynamic> row) {
  final place = dzjText(row['ndkh']);
  final status = dzjText(row['mc']);
  final span = dzjText(row['khnd']);
  if (place.isEmpty && status.isEmpty && span.isEmpty) return null;
  return DzjInfoItem(
    label: place.isEmpty ? '图书馆座位' : place,
    value: status,
    detail: span,
  );
}

/// 助学金行 → 条目。
DzjInfoItem? dzjGrantItem(Map<String, dynamic> row) {
  final kind = dzjText(row['zxjlb']);
  if (kind.isEmpty) return null;
  return DzjInfoItem(
    label: kind,
    value: dzjText(row['shzt']),
    detail: dzjText(row['hdnf']),
  );
}

/// 勤工助学行 → 条目。
DzjInfoItem? dzjWorkStudyItem(Map<String, dynamic> row) {
  final post = dzjText(row['gwmc']);
  if (post.isEmpty) return null;
  return DzjInfoItem(
    label: post,
    value: dzjText(row['gwssdw']),
    detail: dzjText(row['sgnf']),
  );
}

/// 行集 → 条目集（丢掉解析不出来的行，保持服务端顺序）。
List<DzjInfoItem> dzjItemsOf(
  Iterable<Map<String, dynamic>> rows,
  DzjInfoItem? Function(Map<String, dynamic>) parse,
) {
  final items = <DzjInfoItem>[];
  for (final row in rows) {
    final item = parse(row);
    if (item != null && !item.isEmpty) items.add(item);
  }
  return items;
}
