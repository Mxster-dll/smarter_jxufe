import 'network_service_format.dart';
import 'network_service_models.dart';

const networkOnlineDevicesTitle = '当前在线';
const networkBoundDevicesTitle = '已绑定设备';
const networkDeviceUnbindEffect = '解绑后该设备需要重新认证';

typedef NetworkDeviceRow = ({String title, String badge, List<String> lines});

extension NetworkOnlineSessionDisplay on NetworkOnlineSession {
  NetworkDeviceRow display({required bool showAddresses}) => (
    title: _terminalTitle(terminalLabel),
    badge: '在线',
    lines: [
      if (showAddresses) 'IP $ip',
      if (showAddresses) 'MAC ${networkFormatMac(mac)}',
      '上线 $loginAtText',
      '已用 ${networkFormatSeconds(useSeconds)} · '
          '上行 ${networkFormatBytes(upFlow)} · '
          '下行 ${networkFormatBytes(downFlow)}',
    ],
  );
}

extension NetworkBoundDeviceDisplay on NetworkDevice {
  NetworkDeviceRow display({required bool showAddresses}) => (
    title: _terminalTitle(terminalLabel),
    badge: online ? '在线' : '离线',
    lines: [
      if (showAddresses) 'MAC ${networkFormatMac(mac)}',
      if (lastLoginText.isNotEmpty) '最近登录 $lastLoginText',
      if (showAddresses && lastLoginIp.isNotEmpty) lastLoginIp,
    ],
  );
}

String _terminalTitle(String label) => label.isEmpty ? '未知终端' : label;
