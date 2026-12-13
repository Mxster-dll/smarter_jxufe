import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/data_center_commands.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_page_body.dart';

void main() {
  const block = DzjBlock(id: 'example', title: '示例卡片', kind: DzjBlockKind.list);

  DzjSubPageData page(List<DzjBlockData> blocks, {int truncated = 0}) =>
      DzjSubPageData(
        pageKey: 'example-page',
        title: '示例子页',
        blocks: blocks,
        skipped: 0,
        truncated: truncated,
      );

  test('子页文字保留重复标签、过滤敏感值并限制可读明细条数', () {
    final view = DataCenterCommand.subPageHuman(
      page([
        DzjBlockData(
          block: block,
          fields: const [
            MapEntry('累计', '2'),
            MapEntry('银行账号', 'synthetic-bank'),
          ],
          rows: List.generate(
            51,
            (i) => [
              MapEntry('项目', '记录 ${i + 1}'),
              const MapEntry('项目', '重复标签'),
              const MapEntry('身份证号', 'synthetic-document'),
            ],
          ),
        ),
      ], truncated: 2),
    );

    expect(view, contains('累计：2'));
    expect(view, contains('项目：记录 50｜项目：重复标签'));
    expect(view, contains('另有 1 条明细未展开'));
    expect(view, contains('另有 2 个模块未展开'));
    expect(view, isNot(contains('记录 51')));
    expect(view, isNot(contains('synthetic-')));
  });

  test('区分未识别模块、校方无数据、读取失败及过滤后的空态', () {
    expect(DataCenterCommand.subPageHuman(page([])), contains('这一页暂时没有可展示的数据'));
    expect(
      DataCenterCommand.subPageHuman(page([const DzjBlockData(block: block)])),
      contains('这一页的模块学校侧暂无数据'),
    );
    final failed = DataCenterCommand.subPageHuman(
      page([const DzjBlockData(block: block, failed: true)]),
    );
    expect(failed, contains('模块数据未取到'));
    expect(failed, isNot(contains('学校侧暂无数据')));

    final filtered = DataCenterCommand.subPageHuman(
      page([
        const DzjBlockData(
          block: block,
          rows: [
            [MapEntry('班主任电话', 'synthetic-phone')],
          ],
        ),
      ]),
    );
    expect(filtered, contains('本模块没有可输出的字段'));
    expect(filtered, isNot(contains('synthetic-phone')));
  });
}
