import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';

int fillFormDefaultYearEnd(DateTime now) => zcDefaultYear(now);

({int startYear, int endYear, int initialYear}) fillFormYearPickerRange(
  DateTime now, {
  int? selectedYearEnd,
}) {
  final latest = fillFormDefaultYearEnd(now);
  return zcYearPickerRange(latestEnd: latest, yearEnd: selectedYearEnd ?? latest);
}
