import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/campus_address/domain/campus_map_preference.dart';
import 'package:smarter_jxufe/features/campus_address/presentation/campus_map_painter.dart';

export 'package:smarter_jxufe/features/campus_address/domain/campus_map_preference.dart'
    show CampusMapDisplayStyle, CampusMapStyleKind;

/// Flutter 渲染层的风格适配器。风格身份及文案由 domain 定义。
extension CampusMapStylePresentation on CampusMapStyleKind {
  IconData get icon => switch (this) {
        CampusMapStyleKind.light => Icons.light_mode_outlined,
        CampusMapStyleKind.dark => Icons.dark_mode_outlined,
      };

  /// 把配色组装成渲染端要的 [CampusMapStyle]。
  ///
  /// 色值全部来自 [CampusMapTone] —— 这里不做任何取色计算，
  /// 只做「浅色取哪一组、深色取哪一组」的搬运，
  /// 保证两套风格各自可被单独调整而不互相牵连。
  CampusMapStyle resolve() => switch (this) {
        CampusMapStyleKind.light => const CampusMapStyle(
            ground: CampusMapTone.lightGround,
            water: CampusMapTone.lightWater,
            waterEdge: CampusMapTone.lightWaterEdge,
            green: CampusMapTone.lightGreen,
            sport: CampusMapTone.lightSport,
            sportEdge: CampusMapTone.lightSportEdge,
            road: CampusMapTone.lightRoad,
            roadCasing: CampusMapTone.lightRoadCasing,
            building: CampusMapTone.lightBuilding,
            buildingEdge: CampusMapTone.lightBuildingEdge,
            buildingNamed: CampusMapTone.lightBuildingNamed,
            label: CampusMapTone.lightLabel,
            labelHalo: CampusMapTone.lightLabelHalo,
            accent: CampusMapTone.accent,
          ),
        CampusMapStyleKind.dark => const CampusMapStyle(
            ground: CampusMapTone.darkGround,
            water: CampusMapTone.darkWater,
            waterEdge: CampusMapTone.darkWaterEdge,
            green: CampusMapTone.darkGreen,
            sport: CampusMapTone.darkSport,
            sportEdge: CampusMapTone.darkSportEdge,
            road: CampusMapTone.darkRoad,
            roadCasing: CampusMapTone.darkRoadCasing,
            building: CampusMapTone.darkBuilding,
            buildingEdge: CampusMapTone.darkBuildingEdge,
            buildingNamed: CampusMapTone.darkBuildingNamed,
            label: CampusMapTone.darkLabel,
            labelHalo: CampusMapTone.darkLabelHalo,
            accent: CampusMapTone.accentSoft,
          ),
      };

}

/// 将 Flutter 已解析的 App 亮度交给共享的风格规则。
CampusMapDisplayStyle campusMapDisplayForTheme({
  required CampusMapStyleKind? manual,
  required Brightness themeBrightness,
}) => CampusMapDisplayStyle(
  manual: manual,
  appTheme: themeBrightness == Brightness.dark
      ? CampusMapStyleKind.dark
      : CampusMapStyleKind.light,
);
