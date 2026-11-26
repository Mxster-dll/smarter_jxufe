/// 网费「充值问题答疑 / 网费充值须知」的守卫（⑦ 的 7.5）。
///
/// 用户 2026-10-11 拍板：「答疑直接把内容拿过来用我们的 ui 渲染，甚至不用内嵌网页，
/// 就用网络请求做」。所以这里守三件事：
/// ① **解析**：那两页是纯静态 HTML（只有 `<p>` / `<h1>` / `<span>` / `<strong>` / `<br>`），
///    按块切 + 剥标签就能拿到 4 问 4 答 / 6 条须知，**不许引 HTML 解析库**；
/// ② **缓存回退**：断网时显示上次内容并标「更新于」，无缓存时给出来源 URL（不许空白）；
/// ③ **自家 UI**：只取语义，不还原学校那套宋体 + 蓝色标题。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/net_fee/data/datasources/charge_page_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/charge_doc_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/charge_doc_screen.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_recharge_sheet.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// 《充值问题答疑》的真实页面结构（2026-10-11 只读抓取：4155 B，
/// 10 种标签、41 处内联 `style`、**0 个** `<style>` / `<script>` / `<img>`）。
///
/// ⚠ 这里逐字保留了那两页的**结构**（`<p>` + `<span>` + `<strong>` + `<br>` +
/// 一个问题块里被拆成三段 span），文字取自学校公开规章；**报修电话换成了示例号码**
/// （本仓隐私闸门 §34 的口径：仓库里不留真值）。
const String _charge02 = r'''<!DOCTYPE html>
<html>
	<head>
		<meta charset="utf-8">
		<title></title>
	</head>
	<body style="padding:10px;">
    <p style="line-height:150%">
        <span style="color: rgb(0, 176, 240);"><strong><span style="font-family: 宋体;">问题1：为什么充值时提示网费充值成</span></strong></span><span style="color: rgb(29, 27, 16);"><strong><span style="color: rgb(29, 27, 16); font-family: 宋体; line-height: 150%; font-size: 16px;"></span></strong></span><span style="color: rgb(0, 176, 240);"><strong><span style="font-family: 宋体;">功，但账户余额仍为0元？</span></strong></span><br/>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(29, 27, 16);"><strong><span style="font-family: 宋体; line-height: 150%; font-size: 16px;">答复：</span></strong></span><span style=";font-family:宋体;line-height:150%;font-size:16px"><span style="font-family:宋体">上网账户欠费停机时，充值网费成功后系统自动扣除当月网费并复通网络。通过微信小程序</span>“智慧江财”-“网络自助”可查看充值记录和历史账单。</span>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(0, 176, 240);"><strong><span style="color: rgb(0, 176, 240); font-family: 宋体;">问题2：我是使用50元/月套餐的学生，充网费时充给了本人账号，没有充进寝室上网账号怎么办？</span></strong></span>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(29, 27, 16);"><strong><span style="color: rgb(29, 27, 16); font-family: 宋体; line-height: 150%; font-size: 16px;">答复：</span></strong></span><span style=";font-family:宋体;line-height:150%;font-size:16px"><span style="font-family:宋体">网费一旦充值成功，无法退回。可重新设置寝室无线路由器上网账号，使用被充值账号上网。</span></span>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(0, 176, 240);"><strong><span style="color: rgb(0, 176, 240); font-family: 宋体;">问题3：我是麦庐园静庐A栋学生，在登录认证计费平台时报错。</span></strong></span>
    </p>
    <p style="line-height:150%">
        <span style="line-height: 150%; font-size: 16px; font-family: 宋体;">答复：</span><span style=";font-family:宋体;line-height:150%;font-size:16px"><span style="font-family:宋体">经过网络改造后，蛟桥园北区学生宿舍</span> 7栋、9栋、10栋，麦庐园静庐A
栋、和庐A栋、祥庐A栋、祥庐B栋均采用“GPON学生12.5元”套餐上网。请
上述楼栋用户通过微信小程序“智慧江财”-“网络自助”核实套餐是否正确。</span>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(0, 176, 240);"><strong><span style="color: rgb(0, 176, 240); font-family: 宋体;">问题4：我的上网账户套餐、密码、上网周期都正确，IPV4地址和DNS服务器地
址都为自动获取，为什么连上寝室无线路由器WIFI信号后还是不能上网？</span></strong></span>
    </p>
    <p style="line-height:150%">
        <span style="color: rgb(29, 27, 16);"><strong><span style="color: rgb(29, 27, 16); font-family: 宋体; line-height: 150%; font-size: 16px;">答复：</span></strong></span><span style=";font-family:宋体;line-height:150%;font-size:16px"><span style="font-family:宋体">建议将寝室无线路由器恢复出厂设置后，重新设置路由器（宽带拨号上网
方式）。</span></span>
    </p>
    <p style="line-height:150%">
        <span style=";font-family:宋体;font-size:18px">
            <span style="font-family:宋体;display: flex;">
                <span>联系电话：</span>
                <div style="display: flex;flex-direction: column;">
                    <span style="font-weight: 400">0791-12345678（蛟桥园）</span>
                    <span>0791-87654321（麦庐园）</span>
                </div>
            </span>
        </span>
    </p>
    <p>
        <br/>
    </p>
	</body>
</html>''';

/// 《网费充值须知》的真实页面结构（1991 B：6 个 `<p>` + 一个 `<h1>`）。
const String _charge01 = r'''<!DOCTYPE html>
<html>
	<head><meta charset="utf-8"><title></title></head>
	<body style="padding:10px;">
    <h1 style="text-indent: 28px; text-align: left;">
        <span style=";font-family:宋体;font-size:21px"><span style="font-family:宋体"><strong>江西财经大学网费充值须知</strong></span></span>
    </h1>
    <p style="text-indent:28px;line-height:150%">
        <span style=";font-family:宋体;line-height:150%;font-size:16px;background:rgb(255,255,255)">1、校园网用户在充值网费时务必确认充值的账号和金额，网费一经充值无法退回；</span>
    </p>
    <p style="text-indent:28px;line-height:150%">
        <span>2、网费账户余额不支持账户间转账，请用户认真计划网费充值；</span>
    </p>
    <p style="text-indent:28px;line-height:150%">
        <span style=";font-family:宋体;font-size:16px;background:rgb(255,255,255)">
        3、蛟桥园学生公寓7栋、9栋、10栋、20栋和研究生ABC栋为12.5元套餐；</span>
    </p>
    <p style="text-indent:28px;line-height:150%">
        <span>4、麦庐园学生公寓和庐A栋、静庐A栋和祥庐AB栋为12.5元套餐；</span>
    </p>
    <p style="text-indent:28px;line-height:150%">
        <span style=";font-family:宋体;font-size:16px;background:rgb(255,255,255)">
        5、所有的套餐计费周期都为30个日历日；</span>
    </p>
    <p style="text-indent:28px;line-height:150%">
        <span>6、若因充值系统自身原因造成用户充值失实并经查证属实的，网管中心将根据实际情况进行处理。</span>
    </p>
    <p>
        <br/>
    </p>
	</body>
</html>''';

/// 假取数口（不联网）。
class _FakeSource extends ChargePageRemoteDataSource {
  _FakeSource({this.html, this.error}) : super(Dio());

  final String? html;
  final Object? error;

  @override
  Future<String> fetchHtml(ChargeDocKind kind) async {
    final failure = error;
    if (failure != null) throw failure;
    return html!;
  }
}

/// 内存缓存（widget 测试不碰 Hive）。
class _MemoryCache extends ChargeDocCache {
  _MemoryCache();

  final Map<String, ChargeDoc> store = <String, ChargeDoc>{};
  int reads = 0;
  int writes = 0;

  @override
  Future<ChargeDoc?> read(ChargeDocKind kind) async {
    reads++;
    return store[kind.key];
  }

  @override
  Future<void> write(ChargeDoc doc) async {
    writes++;
    store[doc.kind.key] = doc;
  }
}

void main() {
  /// 固定的抓取时刻（页脚「更新于 HH:mm:ss」按它断言）。
  final t0 = DateTime(2026, 10, 11, 9, 8, 7);

  group('★ 解析：只靠 <p> / <br>，不引 HTML 解析库', () {
    test('答疑页 → 4 问 4 答 + 两个报修电话', () {
      final doc = parseChargeDoc(
        _charge02,
        kind: ChargeDocKind.faq,
        fetchedAt: t0,
      );
      expect(doc.items, hasLength(4));
      expect(doc.items.map((i) => i.index), ['1', '2', '3', '4']);
      expect(doc.items.first.question, contains('为什么充值时提示网费充值成功'));
      expect(doc.items.first.question, endsWith('但账户余额仍为0元？'));
      expect(doc.items.first.answer, contains('上网账户欠费停机时'));
      expect(
        doc.items[0].answer.startsWith('答复'),
        isFalse,
        reason: '「答复：」这个小标题由我们自己的 UI 表达，不进正文',
      );
      // 第三问的答复在原文里被硬折行拆开 → 要压成一个空格接回来
      expect(doc.items[2].answer, contains('蛟桥园北区学生宿舍 7栋、9栋、10栋'));
      expect(doc.items[2].answer, contains('麦庐园静庐A栋、和庐A栋'));
      expect(doc.items[3].answer, contains('宽带拨号上网方式'));
      expect(doc.title, ChargeDocKind.faq.title, reason: '这页没有 <h1>，用枚举里的标题兜底');
      expect(doc.phones, contains('0791-12345678'));
      expect(doc.phones, contains('0791-87654321'));
      expect(doc.lines, isEmpty, reason: '答疑页没有「条目」这一类');
    });

    test('须知页 → <h1> 当标题 + 6 条里的每一条各自成行', () {
      final doc = parseChargeDoc(
        _charge01,
        kind: ChargeDocKind.notice,
        fetchedAt: t0,
      );
      expect(doc.title, '江西财经大学网费充值须知');
      expect(doc.lines, hasLength(6));
      expect(
        doc.lines.map((line) => line.substring(0, 2)),
        ['1、', '2、', '3、', '4、', '5、', '6、'],
      );
      expect(doc.lines.first, startsWith('1、'));
      expect(
        doc.lines.join(),
        contains('所有的套餐计费周期都为30个日历日'),
        reason: '与 7.2 同源的「30 个日历日」口径就在这一条里',
      );
      expect(doc.items, isEmpty);
      expect(doc.phones, isEmpty);
    });

    test('实体 / `<br>` / 连续空白都压干净，且不留裸标签', () {
      final doc = parseChargeDoc(
        '<body><p>1、A&amp;B<br/>C&nbsp;&nbsp;D &#65; &#x42;</p></body>',
        kind: ChargeDocKind.notice,
        fetchedAt: t0,
      );
      expect(doc.lines.single, '1、A&B C D A B');
      expect(doc.lines.single.contains('<'), isFalse);
    });

    test('空 body / 空串不抛（交给页面走「取不到」那套文案）', () {
      final empty = parseChargeDoc(
        '<html><body></body></html>',
        kind: ChargeDocKind.faq,
        fetchedAt: t0,
      );
      expect(empty.hasContent, isFalse);
      expect(empty.title, ChargeDocKind.faq.title);
      final garbage = parseChargeDoc('', kind: ChargeDocKind.faq, fetchedAt: t0);
      expect(garbage.hasContent, isFalse);
    });

    test('★ 解析器只依赖 <p> / <h1> / <br>：不许 import HTML 解析库', () {
      final source = _read('lib/features/net_fee/domain/charge_document.dart');
      expect(source.contains("package:html"), isFalse);
      expect(source.contains('html_parser'), isFalse);
      expect(source.contains('querySelector'), isFalse);
      // pubspec 也不许为这件事加依赖（⑦ 验收 5）
      final pubspec = _read('pubspec.yaml');
      expect(pubspec.contains('html_parser'), isFalse);
      expect(pubspec.contains('beautifulsoup'), isFalse);
    });

    test('ChargeDoc JSON 往返（缓存落 Hive 用的就是它）', () {
      final doc = parseChargeDoc(
        _charge02,
        kind: ChargeDocKind.faq,
        fetchedAt: t0,
      );
      final back = ChargeDoc.fromJson(
        jsonDecode(jsonEncode(doc.toJson())),
        ChargeDocKind.faq,
      );
      expect(back!.items, hasLength(4));
      expect(back.phones, doc.phones);
      expect(back.fetchedAt, t0);
      expect(back.hasContent, isTrue);
    });
  });

  group('★ 页面：自家 UI + 缓存回退 + 出处', () {
    testWidgets('问 / 答 / 报修电话 / 页脚出处与「更新于」都画得出来', (tester) async {
      final cache = _MemoryCache();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chargePageDataSourceProvider.overrideWithValue(
              _FakeSource(html: _charge02),
            ),
            chargeDocCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: ChargeDocScreen(kind: ChargeDocKind.faq),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chargeDocFaq')), findsOneWidget);
      expect(find.textContaining('为什么充值时提示网费充值成功'), findsOneWidget);
      expect(find.byKey(const Key('chargeDocPhones')), findsOneWidget);
      expect(find.textContaining('0791-12345678'), findsOneWidget);
      // 页脚：出处 URL + 抓取时刻（⑦ 验收 4）
      expect(find.byKey(const Key('chargeDocFooter')), findsOneWidget);
      expect(
        find.text(ChargeDocKind.faq.url),
        findsOneWidget,
        reason: '出处不许藏起来',
      );
      expect(
        find.byKey(const Key('chargeDocUpdatedAt')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('chargeDocUpdatedAt'))).data,
        matches(RegExp(r'更新于 \d{2}:\d{2}:\d{2}')),
      );
      expect(cache.writes, greaterThan(0), reason: '抓到就写缓存');
    });

    testWidgets('★ 断网：回退上次缓存 + 明说「这次没取到」+ 仍标「更新于」', (tester) async {
      final cache = _MemoryCache();
      cache.store[ChargeDocKind.faq.key] = parseChargeDoc(
        _charge02,
        kind: ChargeDocKind.faq,
        fetchedAt: DateTime(2026, 10, 10, 8, 1, 2),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chargePageDataSourceProvider.overrideWithValue(
              _FakeSource(error: const ChargePageException('网络不通')),
            ),
            chargeDocCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: ChargeDocScreen(kind: ChargeDocKind.faq),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chargeDocStale')), findsOneWidget);
      expect(find.textContaining('这次没取到'), findsOneWidget);
      expect(find.byKey(const Key('chargeDocFaq')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('chargeDocUpdatedAt'))).data,
        contains('08:01:02'),
        reason: '回退的是上次那份，时刻要说清是上次抓的',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('chargeDocUpdatedAt'))).data,
        contains('缓存内容'),
      );
    });

    testWidgets('★ 无缓存 + 取不到：不许空白页 —— 给出来源 URL', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chargePageDataSourceProvider.overrideWithValue(
              _FakeSource(error: const ChargePageException('网络不通')),
            ),
            chargeDocCacheProvider.overrideWithValue(_MemoryCache()),
          ],
          child: const MaterialApp(
            home: ChargeDocScreen(kind: ChargeDocKind.notice),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chargeDocUnavailable')), findsOneWidget);
      expect(
        find.text(ChargeDocKind.notice.url),
        findsOneWidget,
        reason: '取不到就让人自己开那个地址，不是留白',
      );
      expect(find.textContaining('网络不通'), findsOneWidget);
    });

    testWidgets('须知页也能渲染（充值流程里那个勾选框要看的真内容）', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chargePageDataSourceProvider.overrideWithValue(
              _FakeSource(html: _charge01),
            ),
            chargeDocCacheProvider.overrideWithValue(_MemoryCache()),
          ],
          child: const MaterialApp(
            home: ChargeDocScreen(kind: ChargeDocKind.notice),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chargeDocLines')), findsOneWidget);
      expect(find.text('江西财经大学网费充值须知'), findsWidgets);
      expect(find.textContaining('30个日历日'), findsOneWidget);
    });
  });

  group('充值面板阅读确认', () {
    testWidgets('默认未勾选，微信与校园卡支付都需确认，取消勾选后重新拦截', (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: NetFeeRechargeSheet(account: '2202500001')),
        ),
      );
      final accepted = find.byKey(const Key('netfeeChargeNoticeAccepted'));
      expect(tester.widget<Checkbox>(accepted).value, isFalse);
      for (final kind in ['weixin', 'card']) {
        await tester.tap(find.byKey(Key('netfeeChargeKind$kind')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('netfeeRechargeGo')));
        await tester.pumpAndSettle();
        expect(find.text('请先阅读并勾选《网费充值须知》'), findsOneWidget);
        expect(find.byType(NetFeeRechargeSheet), findsOneWidget);
      }
      await tester.tap(accepted);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(accepted).value, isTrue);
      expect(find.byKey(const Key('netfeeRechargeError')), findsNothing);
      await tester.tap(find.text('已阅读'));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(accepted).value, isFalse);
      await tester.tap(find.byKey(const Key('netfeeRechargeGo')));
      await tester.pumpAndSettle();
      expect(find.text('请先阅读并勾选《网费充值须知》'), findsOneWidget);
    });

    testWidgets('链接打开六条校方须知，返回保留金额且不自动勾选', (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chargePageDataSourceProvider.overrideWithValue(
              _FakeSource(html: _charge01),
            ),
            chargeDocCacheProvider.overrideWithValue(_MemoryCache()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showNetFeeRechargeSheet(
                    context,
                    account: '2202500001',
                  ),
                  child: const Text('充值'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('充值'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('netfeeRechargeCustom')), '37.5');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('netfeeChargeNoticeLink')));
      await tester.pumpAndSettle();
      expect(find.byType(ChargeDocScreen), findsOneWidget);
      final doc = parseChargeDoc(_charge01, kind: ChargeDocKind.notice, fetchedAt: t0);
      for (final line in doc.lines) {
        expect(find.text(line), findsOneWidget);
      }
      expect(find.text(ChargeDocKind.notice.url), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('扫码支付 ¥37.5'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('netfeeRechargeAccount')))
          .controller!.text, '2202500001');
      expect(tester.widget<Checkbox>(find.byKey(const Key('netfeeChargeNoticeAccepted')))
          .value, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('★ 入口：网费页与充值面板都挂上了（源码守卫）', () {
    test('网费页有「充值问题答疑」入口；充值面板有《网费充值须知》链接', () {
      final screen = _read('lib/features/net_fee/presentation/net_fee_screen.dart');
      expect(screen.contains('ChargeDocKind.faq'), isTrue);
      expect(screen.contains('ChargeDocKind.notice'), isTrue);
      expect(screen.contains('ChargeDocScreen('), isTrue);
      final sheet = _read(
        'lib/features/net_fee/presentation/net_fee_recharge_sheet.dart',
      );
      expect(sheet.contains('已阅读《网费充值须知》'), isTrue);
      expect(sheet.contains('ChargeDocKind.notice'), isTrue);
    });

    test('页面里没有内嵌 WebView（用户拍板：网络请求 + 自家 UI）', () {
      for (final path in const [
        'lib/features/net_fee/presentation/charge_doc_screen.dart',
        'lib/features/net_fee/data/datasources/charge_page_remote_datasource.dart',
        'lib/features/net_fee/data/providers/charge_doc_providers.dart',
      ]) {
        // ⚠ 只认**代码**：注释里为了说明「不内嵌 WebView」会提到它。
        for (final line in _read(path).split('\n')) {
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//')) continue;
          for (final forbidden in const [
            'WebView(',
            'InAppWebView',
            'webview_flutter',
            'flutter_inappwebview',
          ]) {
            expect(
              line.contains(forbidden),
              isFalse,
              reason: '$path 不许内嵌网页：$line',
            );
          }
        }
      }
    });

    test('缓存落在 Hive 单 key（照 §3 的偏好范式，不用 FutureProvider 存偏好）', () {
      final providers = _read(
        'lib/features/net_fee/data/providers/charge_doc_providers.dart',
      );
      expect(providers.contains("Hive.openBox<String>(chargeDocsBoxName)"), isTrue);
      expect(providers.contains('ChargeDoc.unavailable'), isTrue);
      expect(providers.contains('friendlyErrorText'), isTrue);
    });
  });
}
