// Diagnostic: parse every wiki content file and report image blocks produced.
import 'dart:io';

import 'package:smarter_jxufe/features/campus_wiki/data/wiki_md_parser.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_block.dart';

void main() {
  const parser = WikiMdParser();
  final dir = Directory('assets/campus_wiki/content');
  var files = 0;
  var refs = 0;
  var imageBlocks = 0;
  final broken = <String>[];
  final imgLink = RegExp(r'!\[[^\]]*\]\(img/([^)]+)\)');
  for (final f in dir.listSync().whereType<File>()) {
    if (!f.path.endsWith('.md')) continue;
    files++;
    final text = f.readAsStringSync();
    refs += imgLink.allMatches(text).length;
    final blocks = parser.parse(text);
    for (final b in blocks) {
      if (b.kind != WikiBlockKind.image) continue;
      imageBlocks++;
      if (!File(b.imageAsset).existsSync()) {
        broken.add('${f.path} → ${b.imageAsset}');
      }
    }
  }
  stdout.writeln('files=$files refs=$refs imageBlocks=$imageBlocks broken=${broken.length}');
  for (final b in broken.take(12)) {
    stdout.writeln('  $b');
  }
}
