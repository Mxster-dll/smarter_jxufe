/// Flutter 展示层对数据中心补充模块模型的 facade。
library;

export 'dzj_extra_models.dart';

import 'package:flutter/material.dart';

import 'dzj_extra_models.dart';

extension DzjExtraModuleVisuals on DzjExtraModule {
  IconData get icon => switch (this) {
    DzjExtraModule.courses => Icons.menu_book_outlined,
    DzjExtraModule.seat => Icons.event_seat_outlined,
    DzjExtraModule.aid => Icons.volunteer_activism_outlined,
  };

  MaterialColor get accent => switch (this) {
    DzjExtraModule.courses => Colors.teal,
    DzjExtraModule.seat => Colors.indigo,
    DzjExtraModule.aid => Colors.orange,
  };
}
