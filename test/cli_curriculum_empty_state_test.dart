import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_browse.dart';

void main() {
  test(
    'curriculum JSON distinguishes empty tables from empty search results',
    () {
      for (final (total, matched, filtered, courseReason, practiceReason) in [
        (0, 0, false, 'no_courses', 'no_stages'),
        (0, 0, true, 'no_courses', 'no_stages'),
        (2, 0, true, 'no_matches', 'no_matches'),
        (2, 1, true, null, null),
      ]) {
        final courses = curriculumBrowseJson(
          CurriculumBrowseResult(
            sections: const [],
            totalCount: total,
            totalCredits: total.toDouble(),
            matchedCount: matched,
            matchedCredits: matched.toDouble(),
            filtered: filtered,
          ),
        );
        final practice = practiceBrowseJson(
          PracticeBrowseResult(
            groups: const [],
            totalCount: total,
            totalCredits: total.toDouble(),
            matchedCount: matched,
            matchedCredits: matched.toDouble(),
            filtered: filtered,
          ),
        );
        for (final (json, reason) in [
          (courses, courseReason),
          (practice, practiceReason),
        ]) {
          expect(json['totalCount'], total);
          expect(json['matchedCount'], matched);
          if (reason == null) {
            expect(json.containsKey('emptyState'), isFalse);
          } else {
            final state = json['emptyState'] as Map<String, String>;
            expect(state['reason'], reason);
            expect(state['message'], isNotEmpty);
          }
        }
      }
    },
  );
}
