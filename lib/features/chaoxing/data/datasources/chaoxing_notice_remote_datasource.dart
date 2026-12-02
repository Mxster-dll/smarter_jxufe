/// 学习通 · 通知（收件箱）数据源 —— **JSON，最省的一条**。
///
/// 一次取数只要 2 个请求（token 在场时只要 1 个：token 是登录链最后一跳顺手抠的）。
library;

import 'dart:convert';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_attachment_downloader.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/network/trace_text.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_notice_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';

/// 通知远端数据源。
class ChaoxingNoticeRemoteDataSource {
  ChaoxingNoticeRemoteDataSource(this._http);

  final ChaoxingHttpClient _http;

  static final _noticePage = Uri.https(ChaoxingEndpoints.noticeHost, ChaoxingEndpoints.noticeDetailPath);

  static Uri? noticeImageUri(String source) {
    final parsed = Uri.tryParse(source);
    if (parsed == null || (!parsed.hasScheme && !source.startsWith('/'))) return null;
    final resolved = _noticePage.resolveUri(parsed).removeFragment();
    return ChaoxingAttachmentDownloader.isTrustedImageUri(resolved) ? resolved : null;
  }

  /// 只读取通知正文已显示的位图，不打开正文中的页面或云盘包装页。
  Future<ChaoxingAttachmentFile> downloadImage(ChaoxingSession session, Uri uri) =>
      ChaoxingAttachmentDownloader(_http).download(
        session: session,
        url: uri.toString(),
        fileName: '学习通通知图片',
        referer: _noticePage.toString(),
        rasterImageOnly: true,
      );

  /// 收件箱更新提示（`msg` 为布尔 = 有没有新通知）。
  ///
  /// ⚠ 它不是「未读条数」：实测本账号有 20 条通知时也是 `false`。
  /// 拿不到就返回 false（宁少报不多报）。
  Future<bool> hasNew(ChaoxingSession session) async {
    final response = await _http.get(
      'https://${ChaoxingEndpoints.spaceHost}${ChaoxingEndpoints.noticeCountPath}',
      jar: session.jar,
      referer: ChaoxingEndpoints.spaceBase,
      headers: const {'X-Requested-With': 'XMLHttpRequest'},
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    try {
      return chaoxingNoticeHasNew(jsonDecode(body));
    } catch (_) {
      return false;
    }
  }

  /// 通知列表（实测一次给最近 20 条，最新在前）。
  ///
  /// ⚠ **翻页未破解**：加 `lastGetId` / `lastPage` / `page` / `pageNum` 都返回同一页
  /// （见 `reverse_engineering/学习通接口.md` §2.2），所以这里只取第一页。
  Future<List<ChaoxingNotice>> list(ChaoxingSession session) async {
    final token = (session.noticeToken ?? '').trim();
    if (token.isEmpty) {
      throw ChaoxingSessionException('学习通通知暂不可用：本次会话没取到收件箱 token');
    }
    final inbox =
        'https://${ChaoxingEndpoints.noticeHost}${ChaoxingEndpoints.noticeInboxPath}?s=$token';
    final response = await _http.get(
      'https://${ChaoxingEndpoints.noticeHost}${ChaoxingEndpoints.noticeListPath}',
      jar: session.jar,
      query: {'s': token},
      referer: inbox,
      headers: const {'X-Requested-With': 'XMLHttpRequest'},
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw ChaoxingSessionException(
        '学习通通知解析失败：服务端返回的不是 JSON（${clipForTrace(body, 120)}）',
      );
    }
    return parseChaoxingNotices(decoded);
  }

  /// 用户主动下载通知里的云盘附件：先取下载地址，再按可信CDN逐跳取字节。
  /// 仅发送读取型GET；尊重 `forbidDownload`，不标已读、不调用页面写接口。
  Future<ChaoxingAttachmentFile> downloadAttachment(
    ChaoxingSession session, {
    required ChaoxingNotice notice,
    required ChaoxingNoticeAttachment attachment,
  }) async {
    if (attachment.cloudDownloadForbidden) {
      throw ChaoxingPageException('发件人禁止下载这个附件');
    }

    var downloadUrl = attachment.url.trim();
    if (attachment.isCloudFile) {
      final objectId = attachment.cloudObjectId;
      final resid = attachment.cloudResid;
      if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(objectId) ||
          !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(resid)) {
        throw ChaoxingPageException('附件定位信息不完整');
      }
      final puid = ChaoxingSignRemoteDataSource.uidOf(session);
      if (puid.isEmpty) throw ChaoxingSessionException('当前会话没有学习通用户标识，附件暂不可下载');
      final referer = notice.id.isEmpty
          ? 'https://${ChaoxingEndpoints.noticeHost}${ChaoxingEndpoints.noticeInboxPath}'
          : 'https://${ChaoxingEndpoints.noticeHost}'
              '${ChaoxingEndpoints.noticeDetailPath}?id=${Uri.encodeQueryComponent(notice.id)}';
      final response = await _http.get(
        'https://${ChaoxingEndpoints.noticeAttachmentHost}'
        '${ChaoxingEndpoints.noticeAttachmentStatusPath}/${Uri.encodeComponent(objectId)}',
        jar: session.jar,
        query: {'resid': resid, 'puid': puid},
        referer: referer,
        throttle: true,
      );
      final body = _body(response);
      ChaoxingHttpClient.ensureUsable(response, body);
      if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300) {
        throw ChaoxingPageException('学习通没有返回附件下载地址（HTTP ${response.statusCode ?? 0}）');
      }
      final decoded = _tryJson(body);
      if (decoded is! Map || !_truthy(decoded['status'])) {
        throw ChaoxingPageException('学习通暂不允许下载这个附件');
      }
      final data = decoded['data'];
      final link = data is Map ? data['download'] : decoded['download'];
      downloadUrl = link?.toString().trim() ?? '';
      if (downloadUrl.isEmpty) throw ChaoxingPageException('学习通没有提供附件下载地址');
    }

    if (downloadUrl.isEmpty || attachment.isWorkLike) {
      throw ChaoxingPageException('这项通知关联不是可下载文件');
    }
    var fileName = attachment.title.isEmpty ? '学习通通知附件' : attachment.title;
    final suffix = attachment.cloudSuffix.trim().replaceFirst(RegExp(r'^\\.'), '');
    if (suffix.isNotEmpty && !fileName.toLowerCase().endsWith('.${suffix.toLowerCase()}')) {
      fileName = '$fileName.$suffix';
    }
    return ChaoxingAttachmentDownloader(_http).download(
      session: session,
      url: downloadUrl,
      fileName: fileName,
      referer: 'https://${ChaoxingEndpoints.noticeHost}/pc/notice/',
    );
  }

  static Object? _tryJson(String body) {
    try { return jsonDecode(body); } catch (_) { return null; }
  }

  static bool _truthy(Object? value) =>
      value == true || value == 1 || value == '1' || value == 'true';

  static String _body(Response<dynamic> response) =>
      response.data?.toString() ?? '';

}
