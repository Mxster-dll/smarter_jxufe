/// 网费那两页公开静态页的**自家 UI**（不内嵌 WebView、不做内置副本）。
///
/// 口径见 `docs/待办细化-2026-10-11.md` ⑦ 的 7.5（用户原话：「答疑直接把内容拿过来用
/// 我们的 ui 渲染，甚至不用内嵌网页，就用网络请求做」）：
/// - 只取语义（问 / 答 / 条 / 电话），**不还原**学校那套宋体 + 蓝色标题；
/// - **必须带缓存 + 「更新于 HH:mm:ss」**；断网回退上次内容；
/// - 取不到且无缓存时**不许空白页** —— 给出来源 URL 让人自己开；
/// - 页脚保留原始 URL（那两页是学校公开规章，报修电话是学校公开电话，原样展示）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/charge_doc_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';

/// 《充值问题答疑》/《网费充值须知》页。
class ChargeDocScreen extends ConsumerStatefulWidget {
  const ChargeDocScreen({super.key, required this.kind});

  final ChargeDocKind kind;

  @override
  ConsumerState<ChargeDocScreen> createState() => _ChargeDocScreenState();
}

class _ChargeDocScreenState extends ConsumerState<ChargeDocScreen> {
  late final PageAutoRefresher _autoRefresh = PageAutoRefresher(
    onRefresh: _refresh,
  );

  @override
  void initState() {
    super.initState();
    _autoRefresh.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _autoRefresh.subscribeRoute(context);
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    invalidateIfLoaded(ref, chargeDocProvider(widget.kind));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final docAsync = ref.watch(chargeDocProvider(widget.kind));

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: Text(widget.kind.title),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            key: const Key('chargeDocRefresh'),
            tooltip: '刷新',
            onPressed: () {
              ref.invalidate(chargeDocProvider(widget.kind));
            },
            icon: const Icon(Icons.refresh_outlined, size: 20),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(chargeDocProvider(widget.kind));
          await ref.read(chargeDocProvider(widget.kind).future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
          children: [
            docAsync.when(
              loading: () => const AppLoadingState(
                message: '正在读取学校公开页…',
                compact: true,
              ),
              // provider 自己已经兜住了取数失败（回退缓存 / 给出来源 URL），
              // 真走到这里就是连缓存都读不出来这种意外。
              error: (error, _) => AppErrorState(
                error: error,
                title: '取不到《${widget.kind.title}》',
                compact: true,
                retryKey: const Key('chargeDocRetry'),
                onRetry: () => ref.invalidate(chargeDocProvider(widget.kind)),
              ),
              data: (doc) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _body(context, scheme, doc),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, ColorScheme scheme, ChargeDoc doc) {
    final children = <Widget>[];

    // 页面自己的 `<h1>`（须知页有「江西财经大学网费充值须知」）—— 标题栏用的是
    // 短名，正式标题属于**内容**，照原样放在正文最上面。
    if (doc.title.isNotEmpty && doc.title != widget.kind.title) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            doc.title,
            key: const Key('chargeDocTitle'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.5,
              color: scheme.onSurface,
            ),
          ),
        ),
      );
    }

    // 取不到且没有缓存 → 给出来源 URL（**不许空白页**）。
    if (!doc.hasContent) {
      children.add(
        AppErrorState(
          key: const Key('chargeDocUnavailable'),
          error: doc.error ?? '这次没取到内容',
          title: '取不到《${doc.title}》',
          compact: true,
          retryKey: const Key('chargeDocRetry'),
          onRetry: () => ref.invalidate(chargeDocProvider(widget.kind)),
        ),
      );
      children.add(const SizedBox(height: 8));
      children.add(_sourceCard(context, scheme, doc, onlyUrl: true));
      return children;
    }

    // 有缓存但这次没取到 → 说清「下面是上次的内容」（不许假装是最新的）。
    if (doc.error != null || doc.fromCache) {
      children.add(
        Container(
          key: const Key('chargeDocStale'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.tint(context, scheme.primary, 0.05),
            borderRadius: BorderRadius.circular(kAppCardRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '这次没取到（${doc.error ?? '未知原因'}），下面是上次读到的内容。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      children.add(const SizedBox(height: 18));
    }

    if (doc.items.isNotEmpty) {
      children.add(appSectionTitle(context, text: '常见问题'));
      children.add(const SizedBox(height: 10));
      children.add(
        AppCard(
          key: const Key('chargeDocFaq'),
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: appCardShape(context),
          child: Column(
            children: [
              for (var i = 0; i < doc.items.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, color: scheme.outlineVariant),
                _qaRow(context, scheme, doc.items[i]),
              ],
            ],
          ),
        ),
      );
      children.add(const SizedBox(height: 22));
    }

    if (doc.lines.isNotEmpty) {
      children.add(appSectionTitle(context, text: '须知'));
      children.add(const SizedBox(height: 10));
      children.add(
        AppCard(
          key: const Key('chargeDocLines'),
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: appCardShape(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in doc.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.6,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      children.add(const SizedBox(height: 22));
    }

    if (doc.phones.isNotEmpty) {
      children.add(appSectionTitle(context, text: kChargePhoneLabel));
      children.add(const SizedBox(height: 10));
      children.add(
        AppCard(
          key: const Key('chargeDocPhones'),
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: appCardShape(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.call_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: SelectableText(
                    doc.phones,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      children.add(const SizedBox(height: 22));
    }

    children.add(_sourceCard(context, scheme, doc));
    return children;
  }

  /// 一问一答：问题用我们自己的样式（**不还原**学校的蓝色宋体标题）。
  Widget _qaRow(BuildContext context, ColorScheme scheme, ChargeFaqItem item) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 1),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.tint(context, scheme.primary, 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.index.isEmpty ? '问' : '问题${item.index}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.question,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              item.answer.isEmpty ? '（这一问原页没有答复）' : item.answer,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: item.answer.isEmpty
                    ? scheme.onSurfaceVariant
                    : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 页脚：**出处 URL 与抓取时刻**（⑦ 验收 4）。
  Widget _sourceCard(
    BuildContext context,
    ColorScheme scheme,
    ChargeDoc doc, {
    bool onlyUrl = false,
  }) {
    return Container(
      key: const Key('chargeDocFooter'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.tint(context, scheme.onSurface, 0.03),
        borderRadius: BorderRadius.circular(kAppCardRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            onlyUrl
                ? '内容来自学校公开页，可以自己打开看：'
                : '出处（学校公开页，内容原样取自这里）：',
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            doc.sourceUrl,
            key: const Key('chargeDocSource'),
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: scheme.primary,
            ),
          ),
          if (!onlyUrl) ...[
            const SizedBox(height: 6),
            Text(
              '更新于 ${_clock(doc.fetchedAt)}'
              '${doc.fromCache ? '（缓存内容）' : ''}',
              key: const Key('chargeDocUpdatedAt'),
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '本页只取了文字（问 / 答 / 条 / 电话），排版是本应用自己的样式。',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 抓取时刻 `HH:mm:ss`（⑦ 要求页脚标「更新于」到这个精度）。
String _clock(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
}
