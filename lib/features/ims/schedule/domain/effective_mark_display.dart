import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule_engine.dart';

/// GUI 课次角标与无界面客户端共用的调停课短文案。
String? effectiveMarkBadgeText(EffectiveMark mark) => switch (mark) {
  EffectiveMark.moved => '调',
  EffectiveMark.movedAway => '调',
  EffectiveMark.cancelled => '停',
  EffectiveMark.extra => '补',
  EffectiveMark.normal => null,
};
