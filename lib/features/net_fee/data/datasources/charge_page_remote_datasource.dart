/// 那两页公开静态 HTML 的远程取数口（**一个 GET 就够**）。
///
/// 实测（2026-10-11，只读）：纯静态页、免登录、免会话、免 Referer 校验，
/// `Content-Type: text/html;charset=UTF-8`，两份合计 6 KB。
/// 复用 [`netFeeDioProvider`]（同域、同 Referer / UA 口径）—— **不新建 Dio**。
library;

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';

/// 取数失败（页面取不到时页面层要如实说原因 + 给出处 URL）。
///
/// ⚠ 一律 `extends AppException`（**不能裸 `implements Exception`**）：
/// 站点异常自己实现 Exception 就丢掉了 message / toString 契约，界面层又只能回去
/// `e.toString().contains(...)` 拿文案当类型（§33.5；守卫 `core_conventions_test` 盯着）。
class ChargePageException extends AppException {
  const ChargePageException(super.message);
}

/// 那两页的远程数据源。
class ChargePageRemoteDataSource {
  ChargePageRemoteDataSource(this._dio);

  final Dio _dio;

  /// 路径（base 是 `https://wxcourse.jxufe.cn`）。
  String pathOf(ChargeDocKind kind) =>
      '/course_consumer/imageFile/${kind.key}.html';

  /// 取原始 HTML（空响应体直接判失败 —— 空串会让解析器解出「什么都没有」，
  /// 那种情况下页面应当走「取不到」而不是「这页是空的」）。
  Future<String> fetchHtml(ChargeDocKind kind) async {
    final response = await _dio.get<String>(
      pathOf(kind),
      options: Options(followRedirects: false, responseType: ResponseType.plain),
    );
    if (response.statusCode != 200) {
      throw const ChargePageException('校方充值说明不可用');
    }
    final html = response.data;
    if (html == null || html.trim().isEmpty) {
      throw const ChargePageException('服务端返回了空页面');
    }
    return html;
  }
}
