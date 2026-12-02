/// 主页布局偏好的持久化（Hive 主页偏好 box）。
///
/// 与 `my_campus_prefs.dart` / `calendar_prefs.dart` 同款：`ChangeNotifier`
/// 而非 `AsyncNotifier` —— 设置页改完要**立刻**反映到主页（切换布局不该等
/// 一次异步读盘，否则会先闪一帧旧布局）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_shadow.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/home/data/home_layout_storage.dart'
    show homeCardStyleKey,
        homeCardGapKey,
        homeCardRadiusKey,
        homeAutoCollapseSidebarKey,
        homeSidebarCardShadowKey,
        homeContentCardShadowKey,
        homeSidebarSideKey,
        homeSidebarCardGlassKey,
        homeContentCardGlassKey,
        homeCardGlassBlurKey,
        homeLayoutPrefsKey,
        homePrefsBoxName;

/// 主页布局偏好存储（内存缓存 + Hive 落盘）。
///
/// 落盘「尽力而为」：Hive 打开失败时仅本次会话生效，不抛异常、不影响界面。
/// 混入 [HivePrefsStore]：**外部写入**（云同步「从云端恢复」）也要反映到界面。
class HomeLayoutStore extends HivePrefsStore {
  HomeLayoutStore() : super(homePrefsBoxName, openBox: _openPrefsBox);

  static Future<Box<String>> _openPrefsBox() =>
      AppKernel.current?.openHomePrefsBox() ??
      Hive.openBox<String>(homePrefsBoxName);

  HomeLayout _layout = defaultHomeLayoutPrefs.layout;
  HomeSidebarSide _sidebarSide = defaultHomeLayoutPrefs.sidebarSide;
  HomeCardStyle _cardStyle = defaultHomeLayoutPrefs.cardStyle;
  double _cardGap = defaultHomeLayoutPrefs.cardGap;
  double _cardRadius = defaultHomeLayoutPrefs.cardRadius;
  bool _autoCollapseSidebar = defaultHomeLayoutPrefs.autoCollapseSidebar;
  bool _sidebarCardShadow = defaultHomeLayoutPrefs.sidebarCardShadow;
  bool _contentCardShadow = defaultHomeLayoutPrefs.contentCardShadow;
  bool _sidebarCardGlass = defaultHomeLayoutPrefs.sidebarCardGlass;
  bool _contentCardGlass = defaultHomeLayoutPrefs.contentCardGlass;
  double _cardGlassBlur = defaultHomeLayoutPrefs.cardGlassBlur;

  /// 当前布局（默认宫格）。
  HomeLayout get layout => _layout;

  /// 侧栏贴在**哪一边**（默认 [HomeSidebarSide.left] = 改造前的形态）。
  HomeSidebarSide get sidebarSide => _sidebarSide;

  /// 当前卡片形态（默认 `HomeCardStyle.none` = 两块都通栏平铺）。
  HomeCardStyle get cardStyle => _cardStyle;

  /// 卡片间距系数 `a`（逻辑像素，默认 [kCardGapDefault]，夹在 [kCardGapMin] ~ [kCardGapMax]）。
  double get cardGap => _cardGap;

  /// 区域卡片的圆角（逻辑像素，默认 [kCardRadiusDefault]，夹在
  /// [kCardRadiusMin] ~ [kCardRadiusMax]）。
  double get cardRadius => _cardRadius;

  /// 窄窗口是否**自动收起**侧栏（默认 true）。
  bool get autoCollapseSidebar => _autoCollapseSidebar;

  /// 侧栏那张卡要不要阴影（默认 [kCardShadowDefault] = false）。
  bool get sidebarCardShadow => _sidebarCardShadow;

  /// 内容区那张卡要不要阴影（默认 [kCardShadowDefault] = false，与侧栏各自独立）。
  bool get contentCardShadow => _contentCardShadow;

  /// 侧栏那张卡要不要**毛玻璃**（默认 [kCardGlassDefault] = false）。
  bool get sidebarCardGlass => _sidebarCardGlass;

  /// 内容区那张卡要不要**毛玻璃**（默认 false，与侧栏各自独立）。
  bool get contentCardGlass => _contentCardGlass;

  /// 卡片毛玻璃的强度 σ（默认 [kCardGlassBlurDefault]；两块共用）。
  double get cardGlassBlur => _cardGlassBlur;

  /// 侧栏那张卡**当前该用的模糊强度**（开关关着 → 0 = 不糊）。
  double get effectiveSidebarGlassBlur =>
      _sidebarCardGlass ? _cardGlassBlur : 0;

  /// 内容区那张卡**当前该用的模糊强度**（开关关着 → 0 = 不糊）。
  double get effectiveContentGlassBlur =>
      _contentCardGlass ? _cardGlassBlur : 0;

  /// 从 box 重读（首载与外部写入共用）；值都没变就不通知。
  ///
  /// ⚠ **这里不许写盘**（只读）：它同时是 box 监听器的回调，写盘会再把监听器叫起来。
  ///
  /// ⚠ **也别在 `_load` 里加"改默认值"的一次性迁移写盘**（2026-10-09 十六轮试过并撤回）：
  /// 只要 `_load()` 里出现一次 `box.put`/`box.delete`，本仓的 Hive + 假异步测试环境就会
  /// **把每个建 store 的用例挂到超时**（实测整份 `test/home_card_style_test.dart` 从 1 秒
  /// 变成逐例 12~30 秒超时；换成不 await 的 `box.put` 也一样）。
  /// 结论：**改默认值就只改常量，别迁移**；用户要新默认按一下「恢复默认」。
  @override
  void readPrefs(String? Function(String key) get) {
    final next = readHomeLayoutPrefs(get);
    if (next.layout == _layout &&
        next.sidebarSide == _sidebarSide &&
        next.cardStyle == _cardStyle &&
        next.cardGap == _cardGap &&
        next.cardRadius == _cardRadius &&
        next.autoCollapseSidebar == _autoCollapseSidebar &&
        next.sidebarCardShadow == _sidebarCardShadow &&
        next.contentCardShadow == _contentCardShadow &&
        next.sidebarCardGlass == _sidebarCardGlass &&
        next.contentCardGlass == _contentCardGlass &&
        next.cardGlassBlur == _cardGlassBlur) {
      return;
    }
    _layout = next.layout;
    _sidebarSide = next.sidebarSide;
    _cardStyle = next.cardStyle;
    _cardGap = next.cardGap;
    _cardRadius = next.cardRadius;
    _autoCollapseSidebar = next.autoCollapseSidebar;
    _sidebarCardShadow = next.sidebarCardShadow;
    _contentCardShadow = next.contentCardShadow;
    _sidebarCardGlass = next.sidebarCardGlass;
    _contentCardGlass = next.contentCardGlass;
    _cardGlassBlur = next.cardGlassBlur;
    notifyListeners();
  }

  /// 写入新布局。绝不抛异常。
  Future<void> save(HomeLayout next) async {
    await ensureLoaded();
    if (next == _layout) return;
    _layout = next;
    notifyListeners();
    await writePref(homeLayoutPrefsKey, next.name);
  }

  /// 写入侧栏贴哪一边。绝不抛异常。
  Future<void> saveSidebarSide(HomeSidebarSide next) async {
    await ensureLoaded();
    if (next == _sidebarSide) return;
    _sidebarSide = next;
    notifyListeners();
    await writePref(homeSidebarSideKey, next.name);
  }

  /// 写入新的卡片形态。绝不抛异常。
  Future<void> saveCardStyle(HomeCardStyle next) async {
    await ensureLoaded();
    if (next == _cardStyle) return;
    _cardStyle = next;
    notifyListeners();
    await writePref(homeCardStyleKey, next.name);
  }

  /// 写入新的卡片间距系数 `a`（超范围一律夹回，绝不抛异常）。
  Future<void> saveCardGap(double next) async {
    await ensureLoaded();
    final clamped = clampCardGap(next);
    if (clamped == _cardGap) return;
    _cardGap = clamped;
    notifyListeners();
    await writePref(homeCardGapKey, formatCardGap(clamped));
  }

  /// 写入「窄窗口自动收起侧栏」。绝不抛异常。
  Future<void> saveAutoCollapseSidebar(bool next) async {
    await ensureLoaded();
    if (next == _autoCollapseSidebar) return;
    _autoCollapseSidebar = next;
    notifyListeners();
    await writePref(homeAutoCollapseSidebarKey, next ? 'true' : 'false');
  }

  /// 写入新的卡片圆角（超范围一律夹回，绝不抛异常）。
  Future<void> saveCardRadius(double next) async {
    await ensureLoaded();
    final clamped = clampCardRadius(next);
    if (clamped == _cardRadius) return;
    _cardRadius = clamped;
    notifyListeners();
    await writePref(homeCardRadiusKey, formatCardRadius(clamped));
  }

  /// 写入「侧栏卡片阴影」。绝不抛异常。
  Future<void> saveSidebarCardShadow(bool next) async {
    await ensureLoaded();
    if (next == _sidebarCardShadow) return;
    _sidebarCardShadow = next;
    notifyListeners();
    await writePref(homeSidebarCardShadowKey, next ? 'true' : 'false');
  }

  /// 写入「内容卡片阴影」。绝不抛异常。
  Future<void> saveContentCardShadow(bool next) async {
    await ensureLoaded();
    if (next == _contentCardShadow) return;
    _contentCardShadow = next;
    notifyListeners();
    await writePref(homeContentCardShadowKey, next ? 'true' : 'false');
  }

  /// 写入「侧栏卡片毛玻璃」。绝不抛异常。
  Future<void> saveSidebarCardGlass(bool next) async {
    await ensureLoaded();
    if (next == _sidebarCardGlass) return;
    _sidebarCardGlass = next;
    notifyListeners();
    await writePref(homeSidebarCardGlassKey, next ? 'true' : 'false');
  }

  /// 写入「内容卡片毛玻璃」。绝不抛异常。
  Future<void> saveContentCardGlass(bool next) async {
    await ensureLoaded();
    if (next == _contentCardGlass) return;
    _contentCardGlass = next;
    notifyListeners();
    await writePref(homeContentCardGlassKey, next ? 'true' : 'false');
  }

  /// 写入毛玻璃强度（越界一律夹回、吸整数档）。绝不抛异常。
  Future<void> saveCardGlassBlur(double next) async {
    await ensureLoaded();
    final clamped = snapGlassBlur(next);
    if (clamped == _cardGlassBlur) return;
    _cardGlassBlur = clamped;
    notifyListeners();
    await writePref(homeCardGlassBlurKey, formatGlassBlur(clamped));
  }

}

/// 主页布局偏好（改动即时通知）。
///
/// 实例由本 provider 持有/释放（`ChangeNotifierProvider` 会 dispose 它，
/// 故 [HomeLayoutStore] 不做全局单例）。
final homeLayoutStoreProvider = ChangeNotifierProvider<HomeLayoutStore>((ref) {
  final store = HomeLayoutStore();
  unawaited(store.ensureLoaded());
  return store;
});
