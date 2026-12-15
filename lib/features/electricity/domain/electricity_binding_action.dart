import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

/// The explicit recovery action after a read reports that binding is required.
/// Bind the locally remembered dorm, not a separately resolved recharge room.
class ElectricityBindingAction {
  const ElectricityBindingAction({this.rememberedRoom, this.selectedRoomId});

  final RoomBindingRecord? rememberedRoom;
  final int? selectedRoomId;

  int? get roomId => rememberedRoom?.roomId ?? selectedRoomId;
  String? get displayName => rememberedRoom?.display;
  String get label => rememberedRoom != null ? '绑定该宿舍并查询' : '绑定到当前房间并查询';
}
