/// Shared storage contract for the GUI and CLI home appearance preferences.
library;

import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_shadow.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';

const String homePrefsBoxName = 'homePrefs';
const String homeLayoutPrefsKey = 'homeLayout';
const String homeSidebarSideKey = 'homeSidebarSide';
const String homeAutoCollapseSidebarKey = 'homeAutoCollapseSidebar';
const String homeCardStyleKey = 'homeCardStyle';
const String homeCardGapKey = 'homeCardGap';
const String homeCardRadiusKey = 'homeCardRadius';
const String homeSidebarCardShadowKey = 'homeSidebarCardShadow';
const String homeContentCardShadowKey = 'homeContentCardShadow';
const String homeSidebarCardGlassKey = 'homeSidebarCardGlass';
const String homeContentCardGlassKey = 'homeContentCardGlass';
const String homeCardGlassBlurKey = 'homeCardGlassBlur';

typedef HomeLayoutPrefs = ({
  HomeLayout layout,
  HomeSidebarSide sidebarSide,
  bool autoCollapseSidebar,
  HomeCardStyle cardStyle,
  double cardGap,
  double cardRadius,
  bool sidebarCardShadow,
  bool contentCardShadow,
  bool sidebarCardGlass,
  bool contentCardGlass,
  double cardGlassBlur,
});

const defaultHomeLayoutPrefs = (
  layout: HomeLayout.grid,
  sidebarSide: HomeSidebarSide.left,
  autoCollapseSidebar: true,
  cardStyle: HomeCardStyle.none,
  cardGap: kCardGapDefault,
  cardRadius: kCardRadiusDefault,
  sidebarCardShadow: kCardShadowDefault,
  contentCardShadow: kCardShadowDefault,
  sidebarCardGlass: kCardGlassDefault,
  contentCardGlass: kCardGlassDefault,
  cardGlassBlur: kCardGlassBlurDefault,
);

/// 只读：缺省或脏值按既有 GUI 口径回退，不触发写入或迁移。
HomeLayoutPrefs readHomeLayoutPrefs(String? Function(String) get) => (
  layout: HomeLayout.fromName(get(homeLayoutPrefsKey)),
  sidebarSide: HomeSidebarSide.fromName(get(homeSidebarSideKey)),
  autoCollapseSidebar: get(homeAutoCollapseSidebarKey) != 'false',
  cardStyle: HomeCardStyle.fromName(get(homeCardStyleKey)),
  cardGap: parseCardGap(get(homeCardGapKey)),
  cardRadius: parseCardRadius(get(homeCardRadiusKey)),
  sidebarCardShadow: get(homeSidebarCardShadowKey) == 'true',
  contentCardShadow: get(homeContentCardShadowKey) == 'true',
  sidebarCardGlass: get(homeSidebarCardGlassKey) == 'true',
  contentCardGlass: get(homeContentCardGlassKey) == 'true',
  cardGlassBlur: parseGlassBlur(get(homeCardGlassBlurKey)) ?? kCardGlassBlurDefault,
);
