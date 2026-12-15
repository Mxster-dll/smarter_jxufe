import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

/// Selectable floors in the dorm room picker, in directory order.
class ElectricityRoomPicker {
  ElectricityRoomPicker(Iterable<FloorGroup> floors)
    : visibleFloors = List.unmodifiable(floors.where((floor) => floor.rooms.isNotEmpty));

  static const title = '选择房间';
  static const subtitle = '房号按楼层聚合';

  final List<FloorGroup> visibleFloors;

  String? get emptyMessage => visibleFloors.isEmpty ? '该楼栋暂无房间数据' : null;
}
