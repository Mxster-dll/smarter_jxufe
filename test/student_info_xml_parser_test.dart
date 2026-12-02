import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

void main() {
  const parser = StudentInfoXmlParser();

  test('学籍三类标识各取自己的标签，学院与专业保留原文', () {
    final StudentInfo info = parser.parse('''
<info>
  <yhxh>统一认证号</yhxh><bz>体测学号</bz><xh>教务序号</xh>
  <xm>同学甲</xm><rxnj>2025</rxnj><yxb>示例学院</yxb><zymc>示例专业</zymc>
  <jtlxr>同学乙</jtlxr><xzbyzpsc>1</xzbyzpsc>
</info>
''');

    expect(info.userId, '统一认证号');
    expect(info.studentId, '体测学号');
    expect(info.serialNo, '教务序号');
    expect(info.name, '同学甲');
    expect(info.enrollYear, '2025');
    expect(info.college, '示例学院');
    expect(info.major, '示例专业');
    expect(info.familyContact, '同学乙');
    expect(info.graduationPhotoScanned, '1');
  });

  test('空标签和缺失标签返回空字符串，重复标签只读首项', () {
    final info = parser.parse(
      '<info><xm>同学甲</xm><xm>同学乙</xm><zymc></zymc></info>',
    );

    expect(info.name, '同学甲');
    expect(info.major, isEmpty);
    expect(info.college, isEmpty);
    expect(info.serialNo, isEmpty);
  });
}
