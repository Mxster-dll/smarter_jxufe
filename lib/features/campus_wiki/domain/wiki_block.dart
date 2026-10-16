/// 百科正文的块模型 —— 只有这一套渲染要用，故独立于「规章制度」的
/// [DocBlock]（那边是 pdf2md 版式，含红头/文号/条号那族概念，这里用不上）。
library;

enum WikiBlockKind { heading, para, bullet, table, image }

class WikiTable {
  final List<String> headers;
  final List<List<String>> rows;

  const WikiTable({required this.headers, required this.rows});

  factory WikiTable.fromRows(List<List<String>> rows) {
    var ncol = 0;
    for (final r in rows) {
      if (r.length > ncol) ncol = r.length;
    }
    final norm = [
      for (final r in rows) [...r, ...List<String>.filled(ncol - r.length, '')],
    ];
    return WikiTable(
      headers: norm.isEmpty ? const [] : norm.first,
      rows: norm.length <= 1 ? const [] : norm.sublist(1),
    );
  }

  bool get isEmpty => headers.isEmpty && rows.isEmpty;
}

class WikiBlock {
  final WikiBlockKind kind;

  /// heading 的层级（1..6）；其余为 0。
  final int level;

  /// heading / para / bullet 的文本。
  final String text;

  final WikiTable? table;

  /// image 的资产路径（`assets/campus_wiki/img/xxx.webp`）。
  final String imageAsset;

  /// image 的替代文本。
  final String caption;

  const WikiBlock.heading(this.text, this.level)
    : kind = WikiBlockKind.heading,
      table = null,
      imageAsset = '',
      caption = '';

  const WikiBlock.para(this.text)
    : kind = WikiBlockKind.para,
      level = 0,
      table = null,
      imageAsset = '',
      caption = '';

  const WikiBlock.bullet(this.text)
    : kind = WikiBlockKind.bullet,
      level = 0,
      table = null,
      imageAsset = '',
      caption = '';

  const WikiBlock.tableBlock(this.table)
    : kind = WikiBlockKind.table,
      level = 0,
      text = '',
      imageAsset = '',
      caption = '';

  const WikiBlock.image(this.imageAsset, this.caption)
    : kind = WikiBlockKind.image,
      level = 0,
      text = '',
      table = null;
}
