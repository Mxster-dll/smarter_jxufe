import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_session_provider.dart';
import 'package:smarter_jxufe/features/ims/menu/domain/ims_tab.dart';
import 'package:smarter_jxufe/features/ims/menu/presentation/ims_menu_screen.dart';
import 'package:smarter_jxufe/features/ims/menu/presentation/ims_tab_container.dart';

/// IMS 功能入口：页面与导航先显示，会话在后台恢复。
///
/// 本地有会话时 ensureReady 不发请求；真正过期仍由业务请求的认证拦截器
/// 续期重试。准备失败只显示可重试的状态提示，保留本账号的缓存页面。
/// 本页就地渲染目标页，不再 push / pushReplacement，打开只有一次转场。
class ImsSplashScreen extends ConsumerWidget {
  final ImsTab? initialTab;

  const ImsSplashScreen({super.key, this.initialTab});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(imsSessionProvider);
    return BottomNavClaim(
      id: switch (initialTab) {
        ImsTab.grade => 'grades',
        ImsTab.schedule => 'schedule',
        _ => null,
      },
      // 切号重建整个宿主：旧会话的异步结果不能更新新账号的提示或页面状态。
      child: _ImsSessionEntry(
        key: ObjectKey(session),
        session: session,
        initialTab: initialTab,
      ),
    );
  }
}

class _ImsSessionEntry extends StatefulWidget {
  const _ImsSessionEntry({
    super.key,
    required this.session,
    required this.initialTab,
  });

  final ImsSession session;
  final ImsTab? initialTab;

  @override
  State<_ImsSessionEntry> createState() => _ImsSessionEntryState();
}

class _ImsSessionEntryState extends State<_ImsSessionEntry> {
  bool _preparing = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _enter();
  }

  Future<void> _enter() async {
    final session = widget.session;
    // 内存会话可同步复用，不为一个已完成的准备过程闪提示。
    if (session.hasSession) {
      setState(() {
        _preparing = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      // 只在本地没有会话时才会访问 CAS，认证流程与持久化隔离保持不变。
      await session.ensureReady();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _error = e;
      });
      return;
    }
    if (!mounted) return;
    setState(() => _preparing = false);
  }

  Widget _target() {
    final initialTab = widget.initialTab;
    if (initialTab == null) return const ImsMenuScreen();
    return ImsTabContainer(initialTab: initialTab);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _buildSessionStatus(context),
          // 提示变化不替换页面，筛选、滚动位置与导航保持可用。
          Expanded(child: _target()),
        ],
      ),
    );
  }

  Widget _buildSessionStatus(BuildContext context) {
    final error = _error;
    if (!_preparing && error == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: _preparing
              ? const Align(
                  alignment: Alignment.centerLeft,
                  child: AppRefreshIndicator(message: '正在恢复教务会话…'),
                )
              : Row(
                  children: [
                    Icon(
                      Icons.cloud_off_outlined,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: friendlyErrorText(error!),
                        child: Text(
                          '教务会话暂未准备好，仍可查看本账号本地缓存。',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '重试准备教务会话',
                      onPressed: _enter,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: '关闭提示',
                      onPressed: () => setState(() => _error = null),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
