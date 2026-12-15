/// 「网上选课」检索栏的**客户端过滤**口径 —— 复刻教务 `student/wsxk.zx.html`（S2020202）。
///
/// 原页面的「课程类别」「课程属性」两个下拉**不是服务端参数**：
/// 它们初始 `disabled`（disabled 表单项根本不会提交），每次检索返回后由
/// `showTotalRecord(tableId,total)` 调 `cTypeFilter()` / `cTypeFilter_kcsx()`
/// 从**当前结果表格**去重生成选项，选中后走 `ctyQryData()` / `ctyQryData2()`
/// 只做 `style.display` 显隐（2026-09-15 从页面 JS 实证）：
///
/// * 课程类别：比较键 = `kclb2 + "_" + kclb1`，显示文本 = `lb` 列
///   （`opts[kclb2+"_"+kclb1] = kutil.getValue4TD(_tr,"lb")`）；
///   ⚠ 实测数据里 `lb` 常常是**空串**，此时原页面会渲染一个空文本选项 ——
///   我们退回显示比较键本身，避免出现一个看不见的选项。
/// * 课程属性：比较键与文本都是 `kcsx` 列（如「理论课」）。
///
/// 一处**有意的偏离**：原页面两个过滤函数各写一次 `rows[i].style.display`，
/// 后执行的那个会覆盖前一个（等于「改了类别，属性筛选就失效」）。这里改为
/// 取**交集**（类别 ∧ 属性），语义更符合直觉且不丢条件。
library;

import 'selection_models.dart';

/// 教务没有给出范围时，网上选课默认查询本年级。
const kSelectionDefaultScope = 'zxbnj';

/// 只有「本专业跨学期」范围才查询院系。
const kSelectionScopeCrossTerm = 'zxknj';

/// 原页面在这两个范围内隐藏年级/专业，也不提交该条件。
bool selectionScopeUsesGradeMajor(String scope) =>
    scope != 'zxggrx' && scope != 'tspyggrx';

/// 默认选中教务返回的第一项；调用方先处理无效的显式选择。
String selectionGradeMajorForQuery({
  required String scope,
  required String selected,
  required List<CourseScope> options,
}) {
  if (!selectionScopeUsesGradeMajor(scope)) return '';
  return selected.isNotEmpty ? selected : options.firstOrNull?.code ?? '';
}

bool selectionSearchNeedsGradeMajor(String scope, String gradeMajor) =>
    scope == kSelectionScopeCrossTerm && gradeMajor.isEmpty;

/// 一个客户端过滤项（`key` 用于比较，`label` 用于显示）。
class SelectionFilterOption {
  const SelectionFilterOption({required this.key, required this.label});

  final String key;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is SelectionFilterOption &&
      other.key == key &&
      other.label == label;

  @override
  int get hashCode => Object.hash(key, label);

  @override
  String toString() => 'SelectionFilterOption($key, $label)';
}

/// 课程类别的比较键 = 原页面 `kclb2 + "_" + kclb1`。
String optionalCourseCategoryKey(OptionalCourse course) =>
    '${course.kclb2}_${course.kclb1}';

/// 课程类别选项：按结果顺序去重（原页面用对象键去重，等价）。
List<SelectionFilterOption> optionalCourseCategoryOptions(
  List<OptionalCourse> courses,
) {
  final seen = <String, SelectionFilterOption>{};
  for (final course in courses) {
    final key = optionalCourseCategoryKey(course);
    if (seen.containsKey(key)) continue;
    final label = course.category.isNotEmpty ? course.category : key;
    seen[key] = SelectionFilterOption(key: key, label: label);
  }
  return seen.values.toList(growable: false);
}

/// 课程属性选项：按结果顺序去重、跳过空值。
List<String> optionalCourseAttributeOptions(List<OptionalCourse> courses) {
  final seen = <String>{};
  for (final course in courses) {
    if (course.attribute.isEmpty) continue;
    seen.add(course.attribute);
  }
  return seen.toList(growable: false);
}

/// 类别 + 属性过滤（空值 = 不过滤）。
List<OptionalCourse> filterOptionalCourses(
  List<OptionalCourse> courses, {
  String categoryKey = '',
  String attribute = '',
}) {
  if (categoryKey.isEmpty && attribute.isEmpty) return courses;
  return courses
      .where(
        (course) =>
            (categoryKey.isEmpty ||
                optionalCourseCategoryKey(course) == categoryKey) &&
            (attribute.isEmpty || course.attribute == attribute),
      )
      .toList(growable: false);
}

enum OptionalCourseEmptyReason {
  filteredOut('filtered_out', '当前「课程类别 / 课程属性」筛选下没有课程'),
  noMatches('no_matches', '没有检索到记录！'),
  windowClosed('window_closed', '不在选课时间，暂无可选课程');

  const OptionalCourseEmptyReason(this.wire, this.message);
  final String wire;
  final String message;
}

enum OptionalCourseSearchAction {
  clearCategoryAttribute('clear_category_attribute', '清除类别/属性筛选'),
  includeFullCourses('include_full_courses', '已勾选「限未选满的课程」，取消勾选可看到已选满的课程');

  const OptionalCourseSearchAction(this.wire, this.label);
  final String wire;
  final String label;
}

typedef OptionalCourseEmptyState = ({
  OptionalCourseEmptyReason reason,
  OptionalCourseSearchAction? suggestedAction,
});

/// Presentation of the same server response and client-side selection in both
/// frontends. The server total can be larger than the number of returned rows.
({String? title, OptionalCourseEmptyState? empty}) optionalCourseListDisplay({
  required List<OptionalCourse> returned,
  required List<OptionalCourse> filtered,
  required int? total,
  required bool windowOpen,
  required bool onlyWithVacancy,
}) {
  final empty = optionalCourseEmptyState(
    returned: returned, filtered: filtered,
    windowOpen: windowOpen, onlyWithVacancy: onlyWithVacancy,
  );
  if (empty != null) return (title: null, empty: empty);
  final displayedTotal = total ?? returned.length;
  return (
    title: filtered.length == returned.length
        ? '可选课程（$displayedTotal）'
        : '可选课程（${filtered.length}/$displayedTotal）',
    empty: null,
  );
}

/// Distinguish an empty server list from a nonempty list hidden by filters.
/// The vacancy suggestion is an option to try, not proof full courses exist.
OptionalCourseEmptyState? optionalCourseEmptyState({
  required List<OptionalCourse> returned,
  required List<OptionalCourse> filtered,
  required bool windowOpen,
  required bool onlyWithVacancy,
}) {
  if (filtered.isNotEmpty) return null;
  if (returned.isNotEmpty) {
    return (
      reason: OptionalCourseEmptyReason.filteredOut,
      suggestedAction: OptionalCourseSearchAction.clearCategoryAttribute,
    );
  }
  if (!windowOpen) {
    return (reason: OptionalCourseEmptyReason.windowClosed, suggestedAction: null);
  }
  return (
    reason: OptionalCourseEmptyReason.noMatches,
    suggestedAction: onlyWithVacancy
        ? OptionalCourseSearchAction.includeFullCourses
        : null,
  );
}

/// 结果集换了一批之后校正已选过滤项。
///
/// 原页面每次检索都 `$("lbgl").options.length=0` 重建下拉 → **选择被清空**；
/// 这里保留仍然存在的选项，只把失效的清掉（用户不会因为翻页/换范围而莫名丢条件）。
({String categoryKey, String attribute}) reconcileOptionalCourseFilters(
  List<OptionalCourse> courses, {
  required String categoryKey,
  required String attribute,
}) {
  final categoryOk =
      categoryKey.isNotEmpty &&
      optionalCourseCategoryOptions(
        courses,
      ).any((option) => option.key == categoryKey);
  final attributeOk =
      attribute.isNotEmpty &&
      optionalCourseAttributeOptions(courses).contains(attribute);
  return (
    categoryKey: categoryOk ? categoryKey : '',
    attribute: attributeOk ? attribute : '',
  );
}
