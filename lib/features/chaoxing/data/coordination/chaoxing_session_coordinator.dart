import 'package:dartz/dartz.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart'
    show AuthSessionFailure;
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';

/// Owns the in-memory Chaoxing session and deduplicates concurrent ticket exchanges.
/// Credentials remain in memory and each session-expiry retry is limited to one.
class ChaoxingSessionCoordinator {
  ChaoxingSessionCoordinator({
    required ChaoxingAuthRemoteDataSource auth,
    required Future<Either<Failure, String>> Function(String casUrl) fetchTicket,
    List<String>? trace,
  }) : _auth = auth,
       _fetchTicket = fetchTicket,
       _trace = trace;

  final ChaoxingAuthRemoteDataSource _auth;
  final Future<Either<Failure, String>> Function(String casUrl) _fetchTicket;
  final List<String>? _trace;

  ChaoxingSession? _current;
  Future<ChaoxingSession>? _creating;

  bool get hasSession => _current?.isAlive ?? false;

  void invalidate() {
    _current = null;
    _creating = null;
  }

  Future<ChaoxingSession> getSession({
    bool force = false,
    ChaoxingSession? expired,
  }) async {
    final pending = _creating;
    if (pending != null) return pending;
    final current = _current;
    if (!force && current != null && current.isAlive) return current;
    if (force && expired != null && !identical(current, expired)) {
      return current ?? _createAndShare();
    }
    return _createAndShare();
  }

  Future<ChaoxingSession> _createAndShare() async {
    final future = _createSession();
    _creating = future;
    try {
      final session = await future;
      // A cleared exchange may still finish for its original callers, but
      // must not publish into the new session or be shared by new callers.
      if (identical(_creating, future)) _current = session;
      return session;
    } finally {
      if (identical(_creating, future)) _creating = null;
    }
  }

  Future<T> run<T>(Future<T> Function(ChaoxingSession session) action) async {
    final session = await getSession();
    try {
      return await action(session);
    } on ChaoxingSessionExpiredException {
      final current = await getSession();
      final fresh = identical(current, session)
          ? await getSession(force: true, expired: session)
          : current;
      return action(fresh);
    }
  }

  /// Executes a potentially side-effecting action at most once.
  ///
  /// If the action reports an expired session, discard it only if it is still
  /// current. The caller receives the error and may explicitly retry later.
  Future<T> runOnce<T>(Future<T> Function(ChaoxingSession session) action) async {
    final session = await getSession();
    try {
      return await action(session);
    } on ChaoxingSessionExpiredException {
      if (identical(_current, session)) _current = null;
      rethrow;
    }
  }

  Future<ChaoxingSession> _createSession() async {
    final result = await _fetchTicket(ChaoxingEndpoints.casServiceUrl);
    final ticketUrl = result.fold(
      (failure) {
        if (failure is AuthSessionFailure) {
          throw ChaoxingCasSessionException(failure.problem);
        }
        throw ChaoxingSessionException(
          '统一认证换票失败：${failure.message}（请确认已在 App 里登录过）',
        );
      },
      (url) => url,
    );
    return _auth.establishSession(ticketUrl, trace: _trace);
  }
}
