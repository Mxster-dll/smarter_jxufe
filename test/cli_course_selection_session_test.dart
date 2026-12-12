import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';

void main() {
  test('session text matches the status card order and labels', () {
    const session = SelectionSession(
      xktype: 2,
      xn: '2026',
      xqM: '1',
      xqName: '第一学期',
      xnxqDesc: '2026-2027学年第一学期',
      status: '200',
      message: '',
      lcmc: '示例轮次',
      qssj: '2026-09-01 09:00',
      jssj: '2026-09-03 17:00',
      rxksjqs: '09:00',
      rxksjjs: '17:00',
      isValidTimerange: true,
      kcfwmc: '本年级,公共任选',
    );

    expect(session.statusCardLines.join('\n'), [
      '选课状态：选课开放中',
      '2026-2027学年第一学期',
      '示例轮次',
      '2026-09-01 09:00 → 2026-09-03 17:00',
      '每日 09:00 → 17:00',
      '可选范围：本年级,公共任选',
    ].join('\n'));
  });

  test('closed sessions omit incomplete time ranges and show the notice', () {
    final session = SelectionSession.fromEnvelope({
      'status': '400',
      'message': '不在选课时间内',
      'result': {'qssj': '2026-09-01 09:00', 'rxksjqs': '09:00'},
    }, xktype: 2);

    expect(session.statusCardLines, [
      '选课状态：不在选课时间',
      SelectionAvailabilityNotice.outsideSelectionTime.message,
    ]);
  });

  test('unavailable sessions only show the sanitized notice', () {
    final session = SelectionSession.fromEnvelope({
      'status': '400',
      'message': '不在选课时间内：示例诊断',
    }, xktype: 88);

    expect(session.statusCardLines, [
      '选课状态：不在选课时间',
      SelectionAvailabilityNotice.unavailable.message,
    ]);
  });
}
