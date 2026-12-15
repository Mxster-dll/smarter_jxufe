import 'network_service_format.dart';
import 'network_service_models.dart';

enum NetworkServiceLogSection {
  stop('报停记录', networkNoStopLogsText),
  reopen('复通记录', networkNoReopenLogsText),
  package('套餐变更记录', networkNoPackageLogsText);

  const NetworkServiceLogSection(this.title, this.emptyText);

  final String title;
  final String emptyText;
}

typedef NetworkServiceLogDisplay = ({String title, String subtitle});

typedef NetworkPaymentDisplay = ({String title, String subtitle, String trailing});

typedef NetworkPaymentTotalDisplay = ({String label, String value, String unit});

NetworkPaymentTotalDisplay networkPaymentTotalDisplay(double total) => (
  label: '充值合计', value: total.toStringAsFixed(2), unit: '元',
);

NetworkPaymentDisplay networkPaymentDisplay(
  NetworkPayment payment, {
  required bool showDetails,
}) => (
  title: payment.kind.isEmpty ? '校园网充值' : payment.kind,
  subtitle: [
    payment.paidAtText,
    if (showDetails && payment.terminal.isNotEmpty) '受理终端 ${payment.terminal}',
    if (showDetails && payment.memo.isNotEmpty) payment.memo,
  ].join(' · '),
  trailing: '+${payment.amount.toStringAsFixed(2)} 元',
);

NetworkServiceLogDisplay networkOperatorLogDisplay(
  NetworkOperatorLog log, {
  required bool showDetails,
}) => (
  title: log.description.isEmpty ? '业务办理' : log.description,
  subtitle: [
    log.operatedAtText,
    if (showDetails && log.terminal.isNotEmpty) '受理终端 ${log.terminal}',
    if (showDetails && log.memo.isNotEmpty) log.memo,
  ].join(' · '),
);

NetworkServiceLogDisplay networkStopLogDisplay(
  NetworkOperationLog log, {
  required bool showDetails,
}) => (
  title: networkFormatDateTime(log.operatedAt),
  subtitle: showDetails ? log.memo : '',
);

NetworkServiceLogDisplay networkReopenLogDisplay(
  NetworkOperationLog log, {
  required bool showDetails,
}) => (
  title: networkFormatDateTime(log.operatedAt),
  subtitle: showDetails ? log.description : log.reopenReasonLabel ?? '',
);

NetworkServiceLogDisplay networkPackageLogDisplay(
  NetworkPackageLog log, {
  required bool showDetails,
}) => (
  title: '${log.fromPlan} → ${log.toPlan}',
  subtitle: [
    if (log.changedAt != null) '操作 ${networkFormatDateTime(log.changedAt)}',
    if (log.effectiveAt != null) '生效 ${networkFormatDateTime(log.effectiveAt)}',
    if (log.state.isNotEmpty) log.state,
    if (showDetails && log.memo.isNotEmpty) log.memo,
  ].join(' · '),
);
