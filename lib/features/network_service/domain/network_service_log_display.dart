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
