/// User-facing empty states of the two competition lists, shared by GUI and CLI.
enum CompetitionListEmptyState {
  applications(
    '还没有申请记录',
    '点右下角「申请竞赛」选择比赛、上传证书图片后提交，'
    '审批进度会显示在这里。',
  ),
  publicity(
    '没有公示记录',
    '默认展示全校已公示的竞赛获奖，可按学号 / 姓名 / 班级搜索。',
  );

  const CompetitionListEmptyState(this.title, this.subtitle);

  final String title;
  final String subtitle;
}
