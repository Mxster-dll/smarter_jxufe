import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_progress_parser.dart';

void main() {
  test('章节任务点解析保留官方123456和课程enc', () {
    final data = parseChaoxingCourseProgress('''
      <input id="enc" value="synthetic-enc">
      <div class="fanyaChapterWhite">
        <div class="chapter_head"><h2 class="xs_head_name">已完成任务点: 0/1</h2></div>
        <div class="chapter_unit"><div class="chapter_item">
          <div class="catalog_num"><em>1</em></div>
          <div class="catalog_name"><a>第一章</a></div>
        </div><div class="catalog_level"><ul><li>
          <div class="chapter_item" onclick="toOld('course-1', '123456', 'class-1',0)">
            <div class="catalog_name"><a><span class="catalog_sbar">1.1</span>任务点甲</a></div>
            <div class="catalog_task"><span class="bntHoverTips">1个待完成任务点</span></div>
          </div>
        </li></ul></div></div>
      </div>
    ''');
    expect(data.enc, 'synthetic-enc');
    expect(data.chapters.single.sections.single.knowledgeId, '123456');
    expect(data.chapters.single.sections.single.canOpen, isTrue);
  });
}
