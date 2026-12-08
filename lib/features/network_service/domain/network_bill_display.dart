import 'network_service_format.dart';
import 'network_service_models.dart';

extension NetworkMonthBillsDisplay on NetworkMonthBills {
  ({
    String baseLabel, String baseValue, String usageLabel, String usageValue,
    String totalLabel, String totalValue, String unit, String usageText,
  })? get display => items.isEmpty ? null : (
    baseLabel: '基本月租',
    baseValue: summary.baseMoney.toStringAsFixed(2),
    usageLabel: '时长/流量计费',
    usageValue: summary.usageMoney.toStringAsFixed(2),
    totalLabel: '$year 年合计',
    totalValue: summary.total.toStringAsFixed(2),
    unit: '元',
    usageText: '用量合计：${networkFormatMinutes(summary.minutes)} · '
        '${networkFormatFlow(summary.flowMb)} · 共 ${items.length} 期',
  );
}

extension NetworkMonthBillDisplay on NetworkMonthBill {
  ({String title, String subtitle, String trailing}) get display => (
    title: '${networkFormatDate(startAt)} ~ ${networkFormatDate(endDay)}',
    subtitle: '$planName'
        '${minutes > 0 || flowMb > 0 ? '\n用量 ${networkFormatMinutes(minutes)} · ${networkFormatFlow(flowMb)}' : ''}'
        '${billedAt != null ? '\n出账 ${networkFormatDate(billedAt)}' : ''}',
    trailing: '${total.toStringAsFixed(2)} 元',
  );
}
