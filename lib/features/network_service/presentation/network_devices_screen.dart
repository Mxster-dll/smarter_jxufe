import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_device_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_actions.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_common.dart';

/// 我的设备：当前在线会话（可强制下线）+ 已绑定设备列表（可解绑）。
///
/// 两个数据源：在线会话 = `dashboard/getOnlineList`（含 sessionId，能下线）；
/// 已绑定设备 = `service/getMacList`（含绑定关系，能解绑）。二者口径不同，
/// 故分两段展示，各带自己的刷新与写操作。
class NetworkDevicesScreen extends ConsumerWidget {
  const NetworkDevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('我的设备'),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () {
              ref.invalidate(networkOnlineSessionsProvider);
              ref.invalidate(networkDevicesProvider);
            },
            icon: const Icon(Icons.refresh_outlined, size: 20),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(networkOnlineSessionsProvider);
          ref.invalidate(networkDevicesProvider);
          await Future.wait([
            ref.read(networkOnlineSessionsProvider.future),
            ref.read(networkDevicesProvider.future),
          ]);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: const [
            _OnlineSection(),
            SizedBox(height: 22),
            _BoundDevicesSection(),
          ],
        ),
      ),
    );
  }
}

// ---------- 在线会话 ----------

class _OnlineSection extends ConsumerWidget {
  const _OnlineSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(networkOnlineSessionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        networkSectionTitle(context, networkOnlineDevicesTitle),
        const SizedBox(height: 8),
        async.when(
          loading: () => networkLoadingCard(context, text: '正在读取在线设备…'),
          error: (error, _) => networkErrorCard(
            context,
            error,
            onRetry: () => ref.invalidate(networkOnlineSessionsProvider),
          ),
          data: (sessions) {
            if (sessions.isEmpty) {
              return networkEmptyCard(
                context,
                icon: Icons.devices_other_outlined,
                text: networkNoOnlineDevicesText,
              );
            }
            return networkCard(
              context,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < sessions.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 60,
                        color: scheme.outlineVariant,
                      ),
                    _OnlineTile(session: sessions[i]),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _OnlineTile extends ConsumerWidget {
  const _OnlineTile({required this.session});

  final NetworkOnlineSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final row = session.display(showAddresses: true);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.tint(context, networkAccent(context), 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              session.terminalLabel.contains('移动')
                  ? Icons.smartphone_outlined
                  : Icons.computer_outlined,
              size: 17,
              color: networkAccent(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      row.title,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                    const SizedBox(width: 6),
                    networkBadge(context, row.badge, fp(context).networkServiceOk),
                  ],
                ),
                const SizedBox(height: 3),
                for (final line in row.lines)
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                Text(
                  '会话号 ${session.sessionId}',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: Key('netsvc_devices_offline_${session.sessionId}'),
            onPressed: () => confirmNetworkDisconnect(context, ref, session),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: scheme.error,
            ),
            child: const Text('下线', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}

// ---------- 已绑定设备 ----------

class _BoundDevicesSection extends ConsumerWidget {
  const _BoundDevicesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(networkDevicesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        networkSectionTitle(context, networkBoundDevicesTitle),
        const SizedBox(height: 8),
        async.when(
          loading: () => networkLoadingCard(context, text: '正在读取已绑定设备…'),
          error: (error, _) => networkErrorCard(
            context,
            error,
            onRetry: () => ref.invalidate(networkDevicesProvider),
          ),
          data: (devices) {
            if (devices.isEmpty) {
              return networkEmptyCard(
                context,
                icon: Icons.phonelink_lock_outlined,
                text: networkNoBoundDevicesText,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                networkCard(
                  context,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < devices.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 60,
                            color: scheme.outlineVariant,
                          ),
                        _boundTile(context, ref, devices[i]),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '点击设备可解绑（$networkDeviceUnbindEffect）。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _boundTile(BuildContext context, WidgetRef ref, NetworkDevice device) {
    final row = device.display(showAddresses: true);
    return networkRecordTile(
      context,
      icon: device.online ? Icons.wifi_outlined : Icons.wifi_off_outlined,
      title: networkFormatMac(device.mac),
      subtitle: [row.title, ...row.lines.skip(1)].join(' · '),
      trailing: null,
      accent: device.online
          ? fp(context).networkServiceOk
          : Theme.of(context).colorScheme.onSurfaceVariant,
      onTap: () => confirmNetworkUnbind(context, ref, device),
    );
  }
}
