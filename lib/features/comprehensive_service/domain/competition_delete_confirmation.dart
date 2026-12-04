/// Shared confirmation for deleting a personal competition application.
abstract final class CompetitionDeleteConfirmation {
  static const title = '删除这条申请？';

  static String text(String gameName) => '「$gameName」的申请记录会被删除，删除后需要重新提交。';
}
