/// 宿舍电费（智慧江财供电服务）数据模型。
library;

import 'package:smarter_jxufe/core/errors/app_exception.dart';

const defaultElectricityChargingRecordsPageSize = 20;

/// The two frontends use the same rule for reading a room's recharge history.
enum ElectricityRoomReadPurpose {
  roomQuery,
  acceptedPayment;

  bool get readRecordsOnBalanceFailure => this == acceptedPayment;
}

/// 级联目录节点（校区 / 楼栋 / 楼层 / 房间通用）。
class RoomNode {
  final int id;
  final String name;

  /// 房间内部编码（roomManuCode，如 `12464`），仅房间级存在。
  final String? code;

  const RoomNode({required this.id, required this.name, this.code});

  /// 下拉展示文本：房间带内部编码（如 `05602 (12464)`）。
  String get label => code == null || code!.isEmpty ? name : '$name ($code)';
}

/// 宿舍电量余额。
class ElectricityBalance {
  /// 房间号（服务端返回的内部编码，如 `12464`）。
  final String roomNo;

  /// 剩余电量数值字符串（如 `194.47`）。
  final String balance;

  /// 计量单位（如 `kWh`）。
  final String unit;

  const ElectricityBalance({
    required this.roomNo,
    required this.balance,
    required this.unit,
  });
}

/// 一个楼层的房间集合（用于「取消楼层选择、按楼层聚合平铺」）。
class FloorGroup {
  final int floorId;
  final String floorName;
  final List<RoomNode> rooms;

  const FloorGroup({
    required this.floorId,
    required this.floorName,
    required this.rooms,
  });
}

/// 本地记忆的「学号 → 已绑定宿舍」，用于进入页面免选直接查询。
///
/// 与智慧江财服务端绑定表相互独立：仅作 App 内快捷记忆；
/// 每次查询仍以服务端「该学号是否绑定该房间」校验为准。
class RoomBindingRecord {
  final int campusId;
  final int buildingId;
  final int floorId;
  final int roomId;

  final String campusName;
  final String buildingName;
  final String floorName;
  final String roomName;

  const RoomBindingRecord({
    required this.campusId,
    required this.buildingId,
    required this.floorId,
    required this.roomId,
    required this.campusName,
    required this.buildingName,
    required this.floorName,
    required this.roomName,
  });

  factory RoomBindingRecord.fromNodes({
    required RoomNode campus,
    required RoomNode building,
    required RoomNode floor,
    required RoomNode room,
  }) => RoomBindingRecord(
    campusId: campus.id,
    buildingId: building.id,
    floorId: floor.id,
    roomId: room.id,
    campusName: campus.name,
    buildingName: building.name,
    floorName: floor.name,
    roomName: room.name,
  );

  /// 展示串，如「麦庐校区 · 北区5栋 · 6层 · 05602」。
  String get display => '$campusName · $buildingName · $floorName · $roomName';

  factory RoomBindingRecord.fromJson(Map<String, Object?> json) {
    return RoomBindingRecord(
      campusId: (json['campusId'] as num?)?.toInt() ?? 0,
      buildingId: (json['buildingId'] as num?)?.toInt() ?? 0,
      floorId: (json['floorId'] as num?)?.toInt() ?? 0,
      roomId: (json['roomId'] as num?)?.toInt() ?? 0,
      campusName: json['campusName'] as String? ?? '',
      buildingName: json['buildingName'] as String? ?? '',
      floorName: json['floorName'] as String? ?? '',
      roomName: json['roomName'] as String? ?? '',
    );
  }

  Map<String, Object?> toJson() => {
    'campusId': campusId,
    'buildingId': buildingId,
    'floorId': floorId,
    'roomId': roomId,
    'campusName': campusName,
    'buildingName': buildingName,
    'floorName': floorName,
    'roomName': roomName,
  };
}

/// 业务失败（如「未绑定该房间！」），携带服务端 code 与 message。
class ElectricityApiException extends AppException {
  final int code;

  const ElectricityApiException(this.code, super.message);

  bool get needsRoomBinding => message.contains('未绑定');
}

/// A verified recharge lookup needs binding; keep the local target it used.
class ElectricityScreenBindingException extends ElectricityApiException {
  ElectricityScreenBindingException(this.remembered, ElectricityApiException cause)
    : super(cause.code, cause.message);

  final RoomBindingRecord remembered;
}

class ElectricityDirectoryResponseException extends AppException {
  const ElectricityDirectoryResponseException()
    : super('无法读取完整的宿舍目录，请稍后重试。');
}

/// 查询没成功，不等同于服务端确认这页没有记录。
class ElectricityChargingRecordsException extends AppException {
  const ElectricityChargingRecordsException.unavailable()
    : isUnavailable = true,
      super('校方未返回可用的电费充值记录。');

  const ElectricityChargingRecordsException.connection()
    : isUnavailable = false,
      super('无法连接电费充值记录服务。');

  const ElectricityChargingRecordsException.invalidResponse()
    : isUnavailable = false,
      super('无法解析电费充值记录。');

  final bool isUnavailable;
}

class ElectricityRoomNotFoundException extends AppException {
  const ElectricityRoomNotFoundException(super.message);
}

class ElectricityRechargeOutcomeUnknownException extends ElectricityApiException {
  const ElectricityRechargeOutcomeUnknownException()
    : super(-1, '无法确认校园卡扣款结果。请先核对校园卡流水及电费充值记录，不要直接重试。');
}

class ElectricityBindingUnconfirmedException extends AppException {
  const ElectricityBindingUnconfirmedException()
    : super('未收到明确的绑定结果，请先查询目标房间的电量，核对后再决定是否重试。');
}

/// 电费充值服务端确认的绑定房间。其 id 用于充值接口，不假设等于本地目录节点 id。
class ElectricityBoundRechargeRoom {
  const ElectricityBoundRechargeRoom({
    required this.id,
    required this.displayName,
    required this.minAmount,
  });

  final int id;
  final String displayName;
  final double minAmount;

  /// Directory names are not proof of which room the payment will credit.
  String get paymentTargetLabel =>
      displayName.isEmpty ? '校方绑定房间 #$id' : displayName;
}

/// `checkAppAuth` 返回的电费小程序身份。
///
/// `userId` 与 `openId` 都是敏感短期凭据，只在本次充值内存中使用。
class ElectricityRechargeIdentity {
  const ElectricityRechargeIdentity({
    required this.userId,
    required this.openId,
  });

  final String userId;
  final String openId;
}

/// 一条电费充值记录。
class ChargingRecord {
  static const emptyText = '暂无充值记录';
  static const errorTitle = '未能查询充值记录';
  static const retryLabel = '重试';

  /// 充值金额（元）。
  final double amountYuan;

  /// 支付方式名，如「微信支付」。
  final String payTypeName;

  /// 备注，如「充值电费 100.0 元」。
  final String remark;

  /// 支付时间（本地时区）。
  final DateTime? paidAt;

  const ChargingRecord({
    required this.amountYuan,
    required this.payTypeName,
    required this.remark,
    this.paidAt,
  });

  String get title => remark.isEmpty ? '电费充值' : remark;

  /// GUI 与 CLI 共用的支付方式和分钟级时间文案。
  String get detailText => [
    if (payTypeName.isNotEmpty) payTypeName,
    ?paidAtText,
  ].join(' · ');

  /// GUI 与 CLI 共用的金额文案。
  String get amountText => '+${amountYuan.toStringAsFixed(2)} 元';

  /// 电费记录显示到分钟；缺失时间不补造。
  String? get paidAtText {
    final time = paidAt;
    if (time == null) return null;
    String pad(int part) => part.toString().padLeft(2, '0');
    return '${time.year}-${pad(time.month)}-${pad(time.day)} '
        '${pad(time.hour)}:${pad(time.minute)}';
  }
}
