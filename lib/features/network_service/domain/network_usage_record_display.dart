import 'network_service_format.dart';
import 'network_service_models.dart';

const networkHistoryTitle = '近期上网记录';
const networkHistoryEmptyText = '暂无上网记录。';

extension NetworkLoginRecordDisplay on NetworkLoginRecord {
  ({String title, String subtitle, String trailing, String trailingNote})
      display({required bool showAddresses}) => (
    title: online ? '$terminalLabel · 在线中' : networkFormatDateTime(loginAt),
    subtitle: [
      if (showAddresses) '$ip · ${networkFormatMac(mac)}',
      if (!online) '→ ${networkFormatDateTime(logoutAt)}',
    ].join(' '),
    trailing: _flow(flowMb),
    trailingNote: networkFormatMinutes(minutes),
  );
}

extension NetworkUsageTotalsDisplay on NetworkUsageTotals {
  ({
    String countLabel, String countValue, String durationLabel, String durationValue,
    String flowLabel, String flowValue, String costLabel, String costValue,
    String costUnit,
  })? get display => count == 0 ? null : (
    countLabel: '记录数', countValue: '$count',
    durationLabel: '总时长', durationValue: networkFormatMinutes(minutes),
    flowLabel: '总流量', flowValue: _flow(flowMb),
    costLabel: '计费合计', costValue: _cost(costMoney), costUnit: '元',
  );
}

extension NetworkUsageRecordDisplay on NetworkUsageRecord {
  ({String title, String subtitle, String trailing, String trailingNote})
      display({required bool showAddresses}) => (
    title: networkFormatDateTime(loginAt),
    subtitle: [
      '→ ${networkFormatDateTime(logoutAt)}',
      if (showAddresses) '$userIp · ${networkFormatMac(mac)}',
      '国内 ↑${_flow(chinanetUpFlow)} ↓${_flow(chinanetDownFlow)}'
          '${costMoney.isFinite && costMoney > 0 ? ' · 计费 ${_cost(costMoney)} 元' : ''}',
    ].join('\n'),
    trailing: _flow(flowMb),
    trailingNote: networkFormatMinutes(minutes),
  );
}

String _flow(double value) => value.isFinite ? networkFormatFlow(value) : '—';
String _cost(double value) => value.isFinite ? value.toStringAsFixed(2) : '—';
