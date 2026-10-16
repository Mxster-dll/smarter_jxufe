// 守卫：江财校园百科（随包只读版）
//
// 三件事一起钉住：
//   ① 资产自洽 —— 目录树、正文文件、图片文件三者对得上（缺一个就是随包坏页）；
//   ② 检索 —— 标题命中与正文命中两条路都要能查到；
//   ③ 源码守卫 —— 页面走 `paneAppBar` / 三态走 `app_states` / 不出现任何凭据或分享链接。
//
// 本文件**不碰网络**：全部对着仓库里的资产读（`dart:io`），所以不依赖 `rootBundle`。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/campus_wiki/data/campus_wiki_repository.dart';
import 'package:smarter_jxufe/features/campus_wiki/data/wiki_md_parser.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/campus_wiki_page.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_block.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_search.dart';
import 'package:smarter_jxufe/features/campus_wiki/presentation/widgets/wiki_article_view.dart';

CampusWikiCatalog _catalog() => CampusWikiCatalog.fromJson(
  jsonDecode(File(kCampusWikiCatalogAsset).readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  final catalog = _catalog();

  group('资产自洽', () {
    test('目录树：7 大节 + 至少 120 页，且每页标题非空', () {
      expect(catalog.root.children.length, 7, reason: '7 大节（官方QQ / 常用功能 / 新生报到 / 校内 / 校外 / 选课 / 附录）');
      final pages = catalog.allPages;
      expect(pages.length, greaterThanOrEqualTo(120));
      for (final p in pages) {
        expect(p.title.trim(), isNotEmpty, reason: '页面标题不该为空');
        expect(p.id.trim(), isNotEmpty, reason: '页面 id 不该为空');
      }
      // 四大节必须有子页；「选课指南」「附录文件」是纯目录页（无子页、无正文）。
      final byTitle = {for (final p in pages) p.title: p};
      expect(byTitle['校内生活指南']!.children.length, greaterThanOrEqualTo(5));
      expect(byTitle['新生报到篇']!.children.length, greaterThanOrEqualTo(5));
      expect(byTitle['江财校园百科'], isNotNull, reason: '根节点用文档标题');
    });

    test('页 id 唯一（id 是定位与断言的键）', () {
      final ids = catalog.allPages.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('每个 content 路径都存在、非空，且不重复引用', () {
      final used = <String, String>{};
      var count = 0;
      for (final p in catalog.pagesWithContent) {
        final f = File(kCampusWikiAssetRoot + p.contentAsset);
        expect(f.existsSync(), isTrue, reason: '缺正文文件：${p.contentAsset}');
        final text = f.readAsStringSync();
        expect(text.trim().length, greaterThan(0), reason: '正文为空：${p.contentAsset}');
        expect(
          used.containsKey(p.contentAsset),
          isFalse,
          reason: '两份页引用了同一个正文文件：$p.title / ${used[p.contentAsset]}',
        );
        used[p.contentAsset] = p.title;
        count++;
      }
      expect(count, greaterThanOrEqualTo(100), reason: '有正文的页数（实测 110）');
    });

    test('正文里的每张图都在 assets/campus_wiki/img/ 里存在', () {
      final imgLink = RegExp(r'!\[[^\]]*\]\(img/([^)]+)\)');
      var refs = 0;
      final missing = <String>[];
      for (final p in catalog.pagesWithContent) {
        final text = File(kCampusWikiAssetRoot + p.contentAsset).readAsStringSync();
        for (final m in imgLink.allMatches(text)) {
          refs++;
          final name = m.group(1)!;
          if (!File('assets/campus_wiki/img/$name').existsSync()) {
            missing.add('${p.title} → $name');
          }
        }
      }
      expect(refs, greaterThanOrEqualTo(390), reason: '图片引用处数（实测 397）');
      expect(missing, isEmpty, reason: '引用了不存在的图片：$missing');
    });

    test('图片目录里的文件都是图片格式且非空（没有被 0 字节占位）', () {
      final dir = Directory('assets/campus_wiki/img');
      expect(dir.existsSync(), isTrue);
      final files = dir.listSync().whereType<File>().toList();
      expect(files.length, greaterThanOrEqualTo(390));
      for (final f in files) {
        expect(f.lengthSync(), greaterThan(0), reason: '0 字节图片：${f.path}');
        expect(
          f.path.toLowerCase().endsWith('.webp'),
          isTrue,
          reason: '图片统一为 .webp（原图 210MB → 22.9MB）：${f.path}',
        );
      }
    });

    test('出处齐全：标题 / 平台 / 抓取日期 / 说明', () {
      final s = catalog.source;
      expect(s.title, '江财校园百科');
      expect(s.platform, contains('腾讯文档'));
      expect(s.capturedAt, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      expect(s.note, isNotEmpty);
    });
  });

  group('检索', () {
    test('标题命中：搜「江财」能命中含它的页', () {
      final hits = searchTitles(catalog, '江财');
      expect(hits, isNotEmpty);
      expect(hits.every((h) => !h.inBody), isTrue);
      expect(hits.map((h) => h.page.title), contains('吃在江财'));
      expect(hits.map((h) => h.page.title), contains('江财生活'));
    });

    test('标题命中：大小写不敏感、空查询返回空表', () {
      expect(searchTitles(catalog, '   '), isEmpty);
      final upper = searchTitles(catalog, 'QQ');
      final lower = searchTitles(catalog, 'qq');
      expect(upper.length, lower.length);
      expect(upper, isNotEmpty);
    });

    test('正文命中：词典外的词在正文里找得到、标题里找不到', () {
      // 「瓦罐汤」是正文里的菜名，目录里没有任何页叫它。
      expect(searchTitles(catalog, '瓦罐汤'), isEmpty);
      final bodies = <String, String>{
        for (final p in catalog.pagesWithContent)
          p.id: File(kCampusWikiAssetRoot + p.contentAsset).readAsStringSync(),
      };
      final hits = searchBodies(catalog, '瓦罐汤', bodies);
      expect(hits, isNotEmpty, reason: '正文里应能搜到「瓦罐汤」');
      expect(hits.every((h) => h.inBody), isTrue);
      expect(hits.map((h) => h.page.title), contains('吃在江财'));
      // 片段裁切：带上关键词本身
      expect(hitSnippet(hits.first.snippet, '瓦罐汤'), contains('瓦罐汤'));
    });

    test('正文命中：同一页只出一条，且带 limit 上限', () {
      final bodies = <String, String>{
        for (final p in catalog.pagesWithContent)
          p.id: File(kCampusWikiAssetRoot + p.contentAsset).readAsStringSync(),
      };
      final hits = searchBodies(catalog, '的', bodies);
      final ids = hits.map((h) => h.page.id).toList();
      expect(ids.toSet().length, ids.length, reason: '同一页只应出一条命中');
      expect(searchBodies(catalog, '的', bodies, limit: 3).length, lessThanOrEqualTo(3));
    });

    test('祖先链：吃在江财的路径以「江财校园百科 › 校内生活指南」开头', () {
      final page = catalog.allPages.firstWhere((p) => p.title == '吃在江财');
      final path = catalog.pathTo(page.id);
      expect(path.first.title, '江财校园百科');
      expect(path.map((p) => p.title), contains('校内生活指南'));
      expect(path.last.id, page.id);
      expect(catalog.ancestorsOf(page.id).last.title, '校内生活指南');
    });
  });

  group('md 解析', () {
    const parser = WikiMdParser();

    test('标题 / 段落 / 列表 / 表格 / 图片各自成块', () {
      final blocks = parser.parse(
        '#### 蛟桥园校区\n'
        '\n'
        '以下：1-3地址详见江财地图\n'
        '\n'
        '- 鼎食轩\n'
        '- 麦庐园\n'
        '\n'
        '| 校区 | 电话 |\n'
        '| --- | --- |\n'
        '| 蛟桥 | 0791-83816527 |\n'
        '| 麦庐 | 0791-83816936 |\n'
        '\n'
        '![图片](img/abc.webp)\n',
      );
      expect(blocks.map((b) => b.kind).toList(), [
        WikiBlockKind.heading,
        WikiBlockKind.para,
        WikiBlockKind.bullet,
        WikiBlockKind.bullet,
        WikiBlockKind.table,
        WikiBlockKind.image,
      ]);
      expect(blocks.first.text, '蛟桥园校区');
      expect(blocks.first.level, 4);
      final table = blocks[4].table!;
      expect(table.headers, ['校区', '电话']);
      expect(table.rows.length, 2);
      expect(table.rows.first[1], '0791-83816527');
      // 图片路径补全成随包资产路径
      expect(blocks.last.imageAsset, 'assets/campus_wiki/img/abc.webp');
    });

    test('行内 markdown 记号被清掉（链接留文字、强调不留星号）', () {
      final blocks = parser.parse('见 [办事指南](https://xgc.jxufe.edu.cn/a.html) 与 **重点** 说明\n');
      expect(blocks.single.kind, WikiBlockKind.para);
      expect(blocks.single.text, contains('办事指南'));
      expect(blocks.single.text, isNot(contains('https://')));
      expect(blocks.single.text, isNot(contains('*')));
    });

    test('行内出现的图片被抽成独立块，且不影响那句正文', () {
      final blocks = parser.parse('图见 ![校园卡](img/card.webp) 说明文字\n');
      expect(blocks.any((b) => b.kind == WikiBlockKind.image), isTrue);
      expect(
        blocks.where((b) => b.kind == WikiBlockKind.image).single.imageAsset,
        'assets/campus_wiki/img/card.webp',
      );
      expect(
        blocks.where((b) => b.kind == WikiBlockKind.para).single.text,
        contains('说明文字'),
      );
    });

    test('真实资产能整篇解析且不炸（抽「吃在江财」那一页）', () {
      final page = catalog.allPages.firstWhere((p) => p.title == '吃在江财');
      final blocks = parser.parse(
        File(kCampusWikiAssetRoot + page.contentAsset).readAsStringSync(),
      );
      expect(blocks.length, greaterThan(50));
      expect(blocks.where((b) => b.kind == WikiBlockKind.image).length, greaterThan(20));
      expect(
        blocks.where((b) => b.kind == WikiBlockKind.heading).length,
        greaterThan(5),
      );
    });

    test('空正文 → 空块表（纯目录页不报错）', () {
      expect(parser.parse(''), isEmpty);
      expect(parser.parse('\n\n  \n'), isEmpty);
    });
  });

  group('图片解码（2026-10-11 实测踩过「有些页面的图片消失了」）', () {
    test('正文视图钉死解码宽度，并带兜底占位', () {
      final src = File(
        'lib/features/campus_wiki/presentation/widgets/wiki_article_view.dart',
      ).readAsStringSync();
      expect(
        src.contains('cacheWidth: kWikiImageCacheWidth'),
        isTrue,
        reason: '不钉 cacheWidth，长截图会按原始像素解码（全篇 ≈1.1GB RGBA）',
      );
      expect(src.contains('errorBuilder:'), isTrue, reason: '缺图要给可读的兜底，不能白屏');
      expect(kWikiImageCacheWidth, greaterThanOrEqualTo(1200));
      expect(
        kWikiImageCacheWidth,
        lessThanOrEqualTo(2200),
        reason: '解码宽度别超过正文列宽 880 的 2.5 倍（白烧内存）',
      );
    });

    test('正文按**块**成项（ListView 懒构建 → 屏外图片不解码）', () {
      final src = File(
        'lib/features/campus_wiki/presentation/campus_wiki_screen.dart',
      ).readAsStringSync();
      expect(
        src.contains('for (final b in blocks) Center(child: _articleBlock(b))'),
        isTrue,
        reason:
            '整篇塞进一个 Column 时，71 张图会一次性全解码（≈166MB）'
            '→ 超过 imageCache 100MB，图片会被逐出后重解码（表现为时有时无）',
      );
      expect(
        src.contains('WikiArticleView(blocks: [b], fontSize: _font)'),
        isTrue,
      );
    });

    test('资产里的长截图已被压到可控高度（高度上限 1600）', () {
      // 只读 WebP 头（VP8/VP8L/VP8X 三种），量真实像素而不解码整张图。
      final dir = Directory('assets/campus_wiki/img');
      var checked = 0;
      final tooTall = <String>[];
      for (final f in dir.listSync().whereType<File>()) {
        final bytes = f.readAsBytesSync();
        if (bytes.length < 30) continue;
        final tag = String.fromCharCodes(bytes.sublist(12, 16));
        int w = 0;
        int h = 0;
        if (tag == 'VP8X') {
          w = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
          h = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
        } else if (tag == 'VP8 ') {
          w = (bytes[26] | (bytes[27] << 8)) & 0x3fff;
          h = (bytes[28] | (bytes[29] << 8)) & 0x3fff;
        } else if (tag == 'VP8L') {
          final n =
              bytes[21] | (bytes[22] << 8) | (bytes[23] << 16) | (bytes[24] << 24);
          w = (n & 0x3fff) + 1;
          h = ((n >> 14) & 0x3fff) + 1;
        } else {
          continue;
        }
        checked++;
        if (h > 1600 || w > 1200) tooTall.add('${f.path} ${w}x$h');
      }
      expect(checked, greaterThanOrEqualTo(390), reason: '应当量到几乎全部图片');
      expect(tooTall, isEmpty, reason: '超尺寸的图会拖垮 imageCache：$tooTall');
    });
  });

  group('源码守卫', () {
    test('页面用 paneAppBar，三态用 app_states', () {
      final src = File(
        'lib/features/campus_wiki/presentation/campus_wiki_screen.dart',
      ).readAsStringSync();
      expect(src.contains('paneAppBar('), isTrue, reason: '服务页导航栏的唯一入口');
      expect(src.contains('AppLoadingState'), isTrue);
      expect(src.contains('AppErrorState'), isTrue);
      expect(src.contains('AppEmptyState'), isTrue);
      // 不许自己拼错误文案（唯一出口 = friendlyErrorText）
      expect(src.contains("'加载失败"), isFalse);
      // 不许出现裸 AppBar(
      expect(RegExp(r'(?<!pane)\bAppBar\(').hasMatch(src), isFalse);
    });

    test('仓库里不出现分享链接 / 令牌 / 凭据（本任务的外部内容入库闸门）', () {
      final roots = [
        Directory('assets/campus_wiki'),
        Directory('lib/features/campus_wiki'),
      ];
      final bad = <String>[];
      final patterns = <RegExp>[
        RegExp(r'docs\.qq\.com/aio'), // 文档分享地址
        RegExp(r'DUHpVTFZDaGZrTkVt'), // 该文档的 padId
        RegExp(r'\?p=[A-Za-z0-9]{16,}'), // 分享令牌形态
        RegExp(r'sk-[A-Za-z0-9]{16,}'), // 平台令牌
      ];
      for (final root in roots) {
        for (final f in root.listSync(recursive: true).whereType<File>()) {
          if (!f.path.endsWith('.dart') &&
              !f.path.endsWith('.json') &&
              !f.path.endsWith('.md')) {
            continue;
          }
          final text = f.readAsStringSync();
          for (final p in patterns) {
            if (p.hasMatch(text)) bad.add('${f.path} ← ${p.pattern}');
          }
        }
      }
      expect(bad, isEmpty, reason: '外部内容资产里出现了链接 / 凭据痕迹：$bad');
    });

    test('依赖纪律：本模块只用仓内已有的包，没有新增第三方依赖', () {
      final imports = <String>{};
      for (final f in Directory('lib/features/campus_wiki')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        for (final line in f.readAsLinesSync()) {
          final m = RegExp(r"^import 'package:([^/]+)/").firstMatch(line.trim());
          if (m != null) imports.add(m.group(1)!);
        }
      }
      expect(
        imports,
        {'flutter', 'flutter_riverpod', 'smarter_jxufe'},
        reason: '本模块的外部依赖只允许 flutter / flutter_riverpod（其余走仓内绝对导入）',
      );
    });
  });
}
