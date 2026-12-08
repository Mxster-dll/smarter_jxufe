import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

/// The detail card shows the remembered dorm label even when the reading
/// comes from the separately verified recharge room.
class ElectricityBalanceCard {
  const ElectricityBalanceCard(this.reading, {this.rememberedRoom});

  static const title = '剩余电量';
  static const rechargeLabel = '充值电费';

  final ElectricityBalance reading;
  final RoomBindingRecord? rememberedRoom;

  String get value => reading.balance;
  String get unit => reading.unit;
  String get roomLabel => rememberedRoom?.display ?? reading.roomNo;
}
