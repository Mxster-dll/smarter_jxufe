import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/school_calendar/data/school_calendar_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

// 「当下学期」判定已提取为纯域函数（校历区间优先 + 月份兜底），见
// domain/school_term.dart。这里 re-export 以保持既有 import 路径可用。
export 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';

/// 教务系统公开页专用 Dio（免登录，不挂 IMS 认证拦截器）。
final schoolCalendarDioProvider = Provider<Dio>(
  (ref) => AppKernel.instance.schoolCalendarDio,
);

/// 校历仓库。
final schoolCalendarRepositoryProvider = Provider<SchoolCalendarRepository>(
  (ref) => AppKernel.instance.schoolCalendarRepository,
);

/// (学年起始年, 学段) → 该学段校历。失败抛出异常供页面呈现。
final schoolCalendarProvider =
    FutureProvider.family<SchoolCalendar, ({int xn, int xq})>(
  (ref, term) async {
    final repo = ref.watch(schoolCalendarRepositoryProvider);
    return repo.fetchCalendar(xn: term.xn, xq: term.xq);
  },
);
