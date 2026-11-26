/// In-memory Chaoxing credentials exposed to the learning-space WebView only.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_dependencies.dart';

/// Resolves the current account's Chaoxing passport cookies for browser transfer.
///
/// The repository keeps these credentials in memory; this provider does not
/// persist or log their values. It watches the repository so account changes
/// cannot reuse the previous account's session.
final chaoxingBrowserSessionCookiesProvider =
    FutureProvider.autoDispose<List<WebSessionCookie>>((ref) async {
  final repository = await ref.watch(chaoxingRepositoryProvider.future);
  return repository.learningSpaceBrowserCookies();
});
