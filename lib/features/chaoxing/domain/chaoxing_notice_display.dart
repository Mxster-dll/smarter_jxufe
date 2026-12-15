import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

const chaoxingNoticeBodyEmptyMessage = '这条通知没有正文。';
const chaoxingNoticeEmbedMessage = '这条通知里嵌了一个页面（要学习通会话），App 里打不开。';
const chaoxingNoticeReadingNote =
    '在这里阅读不会把这条通知标为已读。作业关联可直接查看；允许下载的文件附件可在此预览或保存。'
    '不支持的类型仍可回学习通打开。';
const chaoxingNoticeRelatedWorksHeading = '这条通知提到的作业';

enum ChaoxingNoticeTag {
  pinned('置顶'), unread('未读');

  const ChaoxingNoticeTag(this.label);
  final String label;
}

const chaoxingCompactNoticeSnippetLength = 80;
const chaoxingFullNoticeSnippetLength = 120;

typedef ChaoxingNoticeRowDisplay = ({
  String title,
  String sender,
  String sentAtText,
  List<ChaoxingNoticeTag> tags,
  String snippet,
});

/// List rows use relative time and a single-line excerpt, unlike the detail page.
ChaoxingNoticeRowDisplay chaoxingNoticeRowDisplay(
  ChaoxingNotice notice, DateTime now, {
  int snippetLength = chaoxingCompactNoticeSnippetLength,
}) => (
  title: _noticeTitle(notice),
  sender: notice.sender.trim().isEmpty ? '学习通' : notice.sender,
  sentAtText: chaoxingTimeText(notice.sentAt, now),
  tags: _noticeTags(notice),
  snippet: chaoxingNoticeSnippet(notice.content, max: snippetLength),
);

String _noticeTitle(ChaoxingNotice notice) =>
    notice.title.isEmpty ? '（无标题）' : notice.title;

List<ChaoxingNoticeTag> _noticeTags(ChaoxingNotice notice) => [
  if (notice.top) ChaoxingNoticeTag.pinned,
  if (!notice.read) ChaoxingNoticeTag.unread,
];

({String title, List<ChaoxingNoticeTag> tags, String sentAtText, String? attachmentHeading})
chaoxingNoticeDisplay(ChaoxingNotice notice) => (
  title: _noticeTitle(notice),
  tags: _noticeTags(notice),
  sentAtText: chaoxingMomentText(notice.sentAt),
  attachmentHeading: notice.attachments.isEmpty
      ? null : '附件与关联（${notice.attachments.length}）',
);

enum ChaoxingNoticeAttachmentAction {
  openWork, previewOrDownload, downloadForbidden, unsupported,
}

typedef ChaoxingNoticeAttachmentDisplay = ({
  String title, String subtitle, ChaoxingNoticeAttachmentAction action,
});

ChaoxingNoticeAttachmentDisplay chaoxingNoticeAttachmentDisplay(
  ChaoxingNoticeAttachment attachment, {
  required bool hasRelatedWork,
}) {
  final action = hasRelatedWork
      ? ChaoxingNoticeAttachmentAction.openWork
      : attachment.cloudDownloadForbidden
          ? ChaoxingNoticeAttachmentAction.downloadForbidden
          : !attachment.isWorkLike && attachment.canDownloadFile
              ? ChaoxingNoticeAttachmentAction.previewOrDownload
              : ChaoxingNoticeAttachmentAction.unsupported;
  final hint = switch (action) {
    ChaoxingNoticeAttachmentAction.openWork when !attachment.cloudDownloadForbidden => '点开看作业详情',
    ChaoxingNoticeAttachmentAction.openWork ||
    ChaoxingNoticeAttachmentAction.downloadForbidden => '发件人禁止下载',
    ChaoxingNoticeAttachmentAction.previewOrDownload => '点开预览或下载',
    ChaoxingNoticeAttachmentAction.unsupported => '当前附件类型暂不支持下载',
  };
  return (
    title: attachment.title.isNotEmpty ? attachment.title
        : attachment.isWorkLike ? '（未命名作业）' : '（未命名附件）',
    subtitle: [
      if (attachment.kind.isNotEmpty) attachment.kind,
      if (attachment.summary.isNotEmpty) attachment.summary,
      hint,
    ].join(' · '),
    action: action,
  );
}
