import 'dart:typed_data';

/// 作业题页里的一个可打开附件链接。
class ChaoxingWorkAttachment {
  const ChaoxingWorkAttachment({required this.name, this.url = ''});

  final String name;
  final String url;

  bool get hasUrl => url.trim().isNotEmpty && url.trim() != '#';
}

/// 从学习通登录态下载得到的临时文件内容；不写入学习通快照。
class ChaoxingAttachmentFile {
  const ChaoxingAttachmentFile({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });

  final String fileName;
  final String mimeType;
  final Uint8List bytes;

  bool get isPdf => mimeType == 'application/pdf' ||
      fileName.toLowerCase().endsWith('.pdf');

  bool get isImage => mimeType.startsWith('image/') ||
      const {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'}.any(
        fileName.toLowerCase().endsWith,
      );

  bool get canPreview => isPdf || isImage;
}
