import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/tice_overall_application_service.dart';

void main() {
  test('batch results are matched by their exact academic year', () {
    const batch = TiceResult(
      message: 'ok',
      years: [
        TiceYearResult(
          year: 2025,
          totalScore: 82,
          totalGrade: '良好',
          items: [],
        ),
        TiceYearResult(
          year: 2026,
          totalScore: 91,
          totalGrade: '优秀',
          items: [],
        ),
      ],
    );

    expect(ticeYearResultOf({2026: batch}, 2025)?.totalScore, 82);
    expect(ticeYearResultOf({2026: batch}, 2026)?.totalScore, 91);
  });

  test('a single result for another year is never reused', () {
    const result = TiceResult(
      message: 'ok',
      years: [
        TiceYearResult(
          year: 2026,
          totalScore: 91,
          totalGrade: '优秀',
          items: [],
        ),
      ],
    );

    expect(ticeYearResultOf({2025: result}, 2025), isNull);
    expect(ticeYearResultOf({2026: result}, 2025), isNull);
  });
}
