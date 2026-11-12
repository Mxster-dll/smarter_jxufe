import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_screen.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_provider.dart';

/// 启动即挂载主页；恢复状态只占顶部一行，不替换子页面或阻挡导航。
class HomeStartupScope extends ConsumerStatefulWidget {
  const HomeStartupScope({super.key, required this.child});

  final Widget child;

  static bool isActive(BuildContext context) =>
      context.findAncestorWidgetOfExactType<HomeStartupScope>() != null;

  @override
  ConsumerState<HomeStartupScope> createState() => _HomeStartupScopeState();
}

class _HomeStartupScopeState extends ConsumerState<HomeStartupScope> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(homeStartupProvider.notifier).start();
    });
  }

  Future<void> _login() async {
    final loggedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            const LoginScreen(showBackButton: true, returnToCaller: true),
      ),
    );
    if (!mounted || loggedIn != true) return;
    ref.read(homeStartupProvider.notifier).start(retry: true);
  }

  @override
  Widget build(BuildContext context) {
    final startup = ref.watch(homeStartupProvider);
    final account = ref.watch(currentAccountProvider);
    // 手动登录/切号由各自入口负责；旧启动请求不能显示在新账号上。
    final visible =
        startup.phase != HomeStartupPhase.ready && startup.account == account;
    return Column(
      children: [
        if (visible)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: startup.phase == HomeStartupPhase.restoring
                          ? const AppRefreshIndicator(message: '正在恢复账号与登录状态…')
                          : Text(
                              startup.phase == HomeStartupPhase.guest
                                  ? '登录后可查看个人课程、成绩与校园服务'
                                  : '登录状态暂未恢复，可继续浏览主页',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                    ),
                    if (startup.phase == HomeStartupPhase.failed)
                      TextButton(
                        onPressed: () => ref
                            .read(homeStartupProvider.notifier)
                            .start(retry: true),
                        child: const Text('重试'),
                      ),
                    if (startup.phase != HomeStartupPhase.restoring)
                      TextButton(onPressed: _login, child: const Text('登录')),
                  ],
                ),
              ),
            ),
          ),
        // 固定位置与类型，恢复完成时主页实例、搜索和滚动位置保持不变。
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: visible,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}
