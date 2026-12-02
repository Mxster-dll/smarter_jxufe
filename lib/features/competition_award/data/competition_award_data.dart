import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';
import 'package:smarter_jxufe/features/materials/data/manual_award_ledger.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';

import '../domain/award_coefficient.dart';
import '../domain/award_record.dart';

const competitionAwardBoxBase = 'competitionAwardData';
const competitionAwardRecordsKey = 'records';
const competitionAwardExcludedKey = 'excludedMaterials';
const competitionAwardCoefficientsKey = 'coefficients';

class AwardCoefficientInputException extends AppException {
  const AwardCoefficientInputException(super.message);
}

/// Shared account-scoped persistence used by the GUI and CLI.
class CompetitionAwardData {
  const CompetitionAwardData(this.account);

  final String account;

  static final _records = AccountScopedJsonList<CompetitionAwardRecord>(
    competitionAwardBoxBase, competitionAwardRecordsKey,
    decode: CompetitionAwardRecord.fromJson,
    encode: (record) => record.toJson(),
  );
  static final _coefficients = AccountScopedJsonList<AwardCoefficient>(
    competitionAwardBoxBase, competitionAwardCoefficientsKey,
    decode: AwardCoefficient.fromJson,
    encode: (coefficient) => coefficient.toJson(),
  );
  static final _ignored = AccountScopedJsonList.strings(
    competitionAwardBoxBase, competitionAwardExcludedKey,
  );

  Future<List<CompetitionAwardRecord>> loadRecords() => _records.read(account);

  ManualAwardLedger<CompetitionAwardRecord> get manualRecords =>
      ManualAwardLedger(_records, account, (record) => record.id, (record) {
        if (record.competitionName.trim().isEmpty) return '赛事名称不能为空。';
        if (record.teamSize < kMinTeamSize || record.teamSize > kMaxTeamSize) {
          return '团队人数必须在 $kMinTeamSize 到 $kMaxTeamSize 之间。';
        }
        return null;
      });
  Future<void> saveRecords(List<CompetitionAwardRecord> records) => _records.write(account, records);
  Future<List<AwardCoefficient>> loadCoefficients() => _coefficients.read(account);
  Future<void> saveCoefficients(List<AwardCoefficient> coefficients) => _coefficients.write(account, coefficients);
  Future<Set<String>> loadExcluded() async => (await _ignored.read(account)).toSet();
  Future<void> saveExcluded(Set<String> materialIds) => _ignored.write(account, materialIds);

  Future<({List<AwardCoefficient> values, bool changed})> setCoefficient(
    String competitionName,
    double factor,
  ) {
    final name = _coefficientName(competitionName);
    if (!factor.isFinite ||
        factor < kAwardCoefficientMin || factor > kAwardCoefficientMax) {
      throw const AwardCoefficientInputException('赛事系数必须在 0 到 1 之间。');
    }
    final next = AwardCoefficient(competitionName: name, factor: factor);
    return _coefficients.update(account, (values) {
      final table = AwardCoefficientTable(values);
      final current = table.entryFor(name);
      if (current?.competitionName == name && current?.factor == factor) {
        return null;
      }
      return table.upsert(next).entries;
    });
  }

  Future<({List<AwardCoefficient> values, bool changed})> removeCoefficient(
    String competitionName,
  ) {
    final name = _coefficientName(competitionName);
    return _coefficients.update(account, (values) {
      final table = AwardCoefficientTable(values);
      if (table.entryFor(name) == null) return null;
      return table.remove(name).entries;
    });
  }

  String _coefficientName(String raw) {
    final name = raw.trim();
    if (awardCoefficientKey(name).isEmpty) {
      throw const AwardCoefficientInputException('赛事名称不能为空。');
    }
    return name;
  }

  Future<({Set<String> ids, bool changed})> setMaterialExcluded(
    String materialId, {required bool excluded}
  ) => _ignored.setMembership(account, materialId, present: excluded);
}
