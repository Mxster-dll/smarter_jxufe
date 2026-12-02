/// Shared cache and refresh use case for the GUI dashboard and CLI.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

typedef ElectricityBalanceSnapshot = ({
  String roomNo,
  String balance,
  String unit,
});

typedef ElectricityBalanceReading = ({
  ElectricityBalance balance,
  DateTime savedAt,
  double? balanceChange,
});

ElectricityBalanceSnapshot projectElectricityBalance(ElectricityBalance balance) {
  final value = (
    roomNo: balance.roomNo.trim(),
    balance: balance.balance.trim(),
    unit: balance.unit.trim(),
  );
  if (double.tryParse(value.balance)?.isFinite != true || value.unit.isEmpty) {
    throw const FormatException('电费服务返回了无效余额');
  }
  return value;
}

double? electricityBalanceChange(
  ElectricityBalanceSnapshot? previous,
  ElectricityBalanceSnapshot current,
) {
  if (previous == null || previous.unit != current.unit ||
      previous.roomNo != current.roomNo) {
    return null;
  }
  final before = double.tryParse(previous.balance);
  final after = double.tryParse(current.balance);
  if (before == null || after == null) return null;
  final delta = after - before;
  return delta.isFinite && delta != 0 ? delta : null;
}

String? electricityBalanceChangeText(double? delta, String unit) {
  if (delta == null) return null;
  final amount = delta.abs().toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '较上次${delta > 0 ? '增加' : '减少'} $amount $unit';
}

const String electricityBalanceSnapshotBoxName = 'electricityBalanceCardCache';
const Duration electricityBalanceSnapshotMaxAge = Duration(hours: 24);

String electricityBalanceSnapshotKey(String account, int roomId) => sha256
    .convert(utf8.encode(jsonEncode([account.trim(), roomId])))
    .toString();

class ElectricityBalanceApplicationService {
  const ElectricityBalanceApplicationService();

  static final CardSnapshotStore<ElectricityBalanceSnapshot> _store =
      CardSnapshotStore<ElectricityBalanceSnapshot>(
        boxName: electricityBalanceSnapshotBoxName,
        version: 1,
        maxAge: electricityBalanceSnapshotMaxAge,
        encode: (value) => {
          'roomNo': value.roomNo,
          'balance': value.balance,
          'unit': value.unit,
        },
        decode: (json) {
          final roomNo = json['roomNo'];
          final balance = json['balance'];
          final unit = json['unit'];
          if (roomNo is! String || balance is! String || unit is! String) {
            return null;
          }
          if (double.tryParse(balance)?.isFinite != true || unit.isEmpty) {
            return null;
          }
          return (roomNo: roomNo, balance: balance, unit: unit);
        },
      );

  CardSnapshotStore<ElectricityBalanceSnapshot> get store => _store;

  Future<({ElectricityBalanceSnapshot value, DateTime savedAt})?> read(
    String account,
    int roomId,
  ) {
    if (account.trim().isEmpty || roomId <= 0) {
      return Future.value(null);
    }
    return _store.read(electricityBalanceSnapshotKey(account, roomId));
  }

  Future<ElectricityBalanceReading> refresh({
    required String account,
    required int roomId,
    required ElectricityRemoteDataSource source,
    bool persistSnapshot = true,
    bool comparePrevious = false,
  }) async {
    final previous = comparePrevious ? await read(account, roomId) : null;
    final balance = await source.fetchBalance(username: account, roomId: roomId);
    final value = projectElectricityBalance(balance);
    final savedAt = DateTime.now();
    if (persistSnapshot) {
      await _store.write(
        electricityBalanceSnapshotKey(account, roomId),
        value,
        savedAt,
      );
    }
    return (
      balance: ElectricityBalance(
        roomNo: value.roomNo,
        balance: value.balance,
        unit: value.unit,
      ),
      savedAt: savedAt,
      balanceChange: previous != null && _store.isRecent(previous.savedAt, savedAt)
          ? electricityBalanceChange(previous.value, value)
          : null,
    );
  }
}
