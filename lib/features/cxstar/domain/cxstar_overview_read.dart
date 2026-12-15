import 'cxstar_book_report.dart';
import 'cxstar_models.dart';

/// A snapshot and its lazy report reader. The kernel binds the reader to the
/// same credential that produced the snapshot, without handing it to callers.
class CxstarOverviewRead {
  final CxstarOverview overview;
  final Future<CxstarBookReport?> Function(String bookId) _loadReport;
  late final _recordBookIds = {for (final record in overview.records) record.bookId};

  CxstarOverviewRead(this.overview, this._loadReport);

  bool canReadReport(String bookId) =>
      overview.canReadPersonalReports &&
      isCxstarResourceId(bookId) &&
      _recordBookIds.contains(bookId);

  /// Null means no report or an ineligible ID; a fetch failure still throws.
  Future<CxstarBookReport?> readReport(String bookId) async =>
      canReadReport(bookId) ? await _loadReport(bookId) : null;
}
