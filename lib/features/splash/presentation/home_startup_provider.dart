import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_repository_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_for_account_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';

enum HomeStartupPhase { restoring, guest, ready, failed }

class HomeStartupState {
  const HomeStartupState(this.phase, {this.account = '', this.error});

  final HomeStartupPhase phase;
  final String account;
  final Object? error;
}

/// 启动状态独立于主页生命周期；主页无需等待它即可渲染。
final homeStartupProvider =
    NotifierProvider<HomeStartupController, HomeStartupState>(
      HomeStartupController.new,
    );

class HomeStartupController extends Notifier<HomeStartupState> {
  int _request = 0;
  bool _started = false;
  bool _disposed = false;

  @override
  HomeStartupState build() {
    ref.onDispose(() => _disposed = true);
    return const HomeStartupState(HomeStartupPhase.restoring);
  }

  Future<void> start({bool retry = false}) async {
    if (_started && !retry) return;
    _started = true;
    final request = ++_request;
    var owner = ref.read(currentAccountProvider);
    bool current() =>
        !_disposed &&
        request == _request &&
        ref.read(currentAccountProvider) == owner;
    state = HomeStartupState(HomeStartupPhase.restoring, account: owner);
    try {
      final accounts = await ref.read(accountRepositoryProvider.future);
      if (!current()) return;
      final result = accounts.getCurrentAccount();
      final account = result.fold((failure) => throw failure, (value) => value);
      if (account == null) {
        state = const HomeStartupState(HomeStartupPhase.guest);
        return;
      }
      // 手动登录/切号优先，启动恢复不能把新选择覆写为磁盘上的旧账号。
      if (owner.isNotEmpty && owner != account.cardNumber) return;
      final auth = await ref.read(
        authRepositoryForAccountProvider(account.cardNumber).future,
      );
      if (!current()) return;
      auth.cacheCredentials(account.cardNumber, account.password);
      owner = account.cardNumber;
      ref.read(currentAccountProvider.notifier).state = owner;
      state = HomeStartupState(HomeStartupPhase.restoring, account: owner);
      final restored = await auth.restoreSession();
      if (!current()) return;
      restored.fold(
        (failure) => state = HomeStartupState(
          HomeStartupPhase.failed,
          account: owner,
          error: failure,
        ),
        (_) => state = HomeStartupState(HomeStartupPhase.ready, account: owner),
      );
      if (state.phase != HomeStartupPhase.ready) return;
      // 显示名属于非关键数据；刷新失败不改变已恢复会话。
      try {
        final infoRepo = await ref.read(studentInfoRepositoryProvider.future);
        if (!current()) return;
        final info = await infoRepo.getStudentInfo(forceRefresh: true);
        if (!current()) return;
        info.fold((_) {}, (value) {
          accounts.updateDisplayName(owner, value.name);
        });
      } catch (_) {}
    } catch (error) {
      if (!current()) return;
      state = HomeStartupState(
        HomeStartupPhase.failed,
        account: owner,
        error: error,
      );
    }
  }
}
