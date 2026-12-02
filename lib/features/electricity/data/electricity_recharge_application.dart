import '../domain/electricity_recharge.dart';
import 'datasources/electricity_remote_datasource.dart';
import 'models/electricity_models.dart';

/// Resolves the payment account using the same platform identity on both frontends.
class ElectricityRechargeApplication {
  const ElectricityRechargeApplication(this._source);

  final ElectricityRemoteDataSource _source;

  Future<ElectricityRechargeAccount> openAccount(
    String guid, {
    String? expectedAccount,
  }) async {
    final identity = await _source.fetchRechargeIdentity(guid);
    final account = await _source.fetchRechargeAccount(identity);
    if (expectedAccount != null && account != expectedAccount) {
      throw const ElectricityRechargeAccountMismatchException();
    }
    return ElectricityRechargeAccount._(account, identity, _source);
  }

  Future<List<ElectricityPayType>> availablePayTypes() async => [
    for (final type in await _source.fetchRechargeTypes())
      if (type.key == 'card') type,
  ];
}

class ElectricityRechargeAccount {
  const ElectricityRechargeAccount._(this.account, this._identity, this._source);

  final String account;
  final ElectricityRechargeIdentity _identity;
  final ElectricityRemoteDataSource _source;

  Future<ElectricityBoundRechargeRoom> boundRoom() =>
      _source.fetchBoundRechargeRoom(username: account, identity: _identity);

  Future<String?> payByCampusCard(
    ElectricityBoundRechargeRoom room,
    ElectricityRechargeRequest request, {
    void Function()? beforeSubmit,
  }) async {
    final amountError = electricityRechargeAmountError(
      request.amount.toString(), minAmount: room.minAmount,
    );
    if (amountError != null) throw ElectricityApiException(-1, amountError);
    return _source.payByCampusCard(
      identity: _identity,
      roomId: room.id,
      amount: request.amount,
      payType: request.payType,
      beforeSubmit: beforeSubmit,
    );
  }
}

class ElectricityRechargeAccountMismatchException extends ElectricityApiException {
  const ElectricityRechargeAccountMismatchException()
    : super(-1, '当前微信平台标识与所选账号不一致。');
}
