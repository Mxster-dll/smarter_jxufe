import 'dart:convert';

enum TiceStandardSection {
  intro('说明', '一、说明'),
  weights('指标与权重', '二、单项指标与权重'),
  scoring('评分表', '三、评分表'),
  appendix('附表', '附表：');

  const TiceStandardSection(this.label, this.heading);

  final String label;
  final String heading;
}

/// Shared original document; asset access is supplied by each frontend.
class TiceStandardDocument {
  TiceStandardDocument._(this.title, this.source, this.sha256, this._blocks);

  static const assetPath = 'assets/tice/standard_original.json';

  final String title;
  final String source;
  final String? sha256;
  final List<Map<String, dynamic>> _blocks;

  static TiceStandardDocument decode(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    return TiceStandardDocument._(
      json['title'] as String,
      json['source'] as String,
      json['sha256'] as String?,
      List.unmodifiable(
        (json['blocks'] as List).map(
          (block) => Map<String, dynamic>.unmodifiable(block as Map),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> blocks([TiceStandardSection? section]) {
    if (section == null) return _blocks;
    final start = _blocks.indexWhere((b) => b['text'] == section.heading);
    if (start < 0) return const [];
    final next = _blocks.indexWhere(
      (b) => TiceStandardSection.values.any((s) => b['text'] == s.heading),
      start + 1,
    );
    return _blocks.sublist(start, next < 0 ? _blocks.length : next);
  }
}
