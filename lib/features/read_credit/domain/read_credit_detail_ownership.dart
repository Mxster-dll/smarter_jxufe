import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';

class ReadCreditIdentityMismatchException extends AppException {
  const ReadCreditIdentityMismatchException()
      : super('无法核实阅读学分明细属于当前账号，未提供明细。');
}

enum ReadCreditDetailOwnership { unknown, matches, mismatch }

ReadCreditDetailOwnership readCreditDetailOwnership(
  ReadCreditDetail detail,
  String account,
) {
  final expected = account.trim();
  if (expected.isEmpty || detail.rows.isEmpty) {
    return ReadCreditDetailOwnership.unknown;
  }
  // The card number identifies the login account. An academic student
  // number may legitimately differ when a more specific column is present.
  for (final label in const ['一卡通号', '读者学号', '学号']) {
    final columns = [
      for (var i = 0; i < detail.headers.length; i++)
        if (detail.headers[i].trim() == label) i,
    ];
    if (columns.isEmpty) continue;

    var missing = false;
    for (final row in detail.rows) {
      for (final i in columns) {
        final value = i < row.length ? row[i].trim() : '';
        if (value.isEmpty) {
          missing = true;
        } else if (value != expected) {
          return ReadCreditDetailOwnership.mismatch;
        }
      }
    }
    return missing
        ? ReadCreditDetailOwnership.unknown
        : ReadCreditDetailOwnership.matches;
  }
  return ReadCreditDetailOwnership.unknown;
}

bool readCreditIdentityMatches(ReadCreditDetail detail, String account) =>
    readCreditDetailOwnership(detail, account) ==
    ReadCreditDetailOwnership.matches;
