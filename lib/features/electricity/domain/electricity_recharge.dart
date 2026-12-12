/// 支付渠道元数据，由充值方式接口动态下发。
class ElectricityPayType {
  const ElectricityPayType({
    required this.key,
    required this.path,
    required this.name,
  });

  final String key;
  final String path;
  final String name;

  /// Only the known school endpoint can be used for direct campus-card debit.
  bool get isCampusCardDebit => key == 'card' && path == '/pay/cardPay';
}

/// 校方给出的已知渠道，以及当前客户端唯一允许提交的渠道。
class ElectricityRechargeChannels {
  ElectricityRechargeChannels._(this.displayed, this.campusCard);

  factory ElectricityRechargeChannels.fromPayTypes(List<ElectricityPayType> types) {
    final cards = types.where((type) => type.key == 'card').toList();
    final seen = <String>{};
    return ElectricityRechargeChannels._(
      List.unmodifiable([
        for (final type in types)
          if ((type.key == 'card' || type.key == 'weixin') && seen.add(type.key))
            type,
      ]),
      cards.length == 1 && cards.single.isCampusCardDebit ? cards.single : null,
    );
  }

  final List<ElectricityPayType> displayed;
  final ElectricityPayType? campusCard;

  bool isAvailable(ElectricityPayType type) => identical(type, campusCard);
}

/// 小程序 dfcz_new 充值页的金额档。
const List<double> kElectricityRechargeQuickAmounts = <double>[
  10,
  20,
  50,
  100,
  200,
  500,
];

const double kElectricityRechargeMinAmount = 0.01;
const double kElectricityRechargeMaxAmount = 500;

/// Quick amounts that satisfy this room's limits, independently of payment channels.
List<double> electricityValidQuickAmounts(double minAmount) => [
  for (final amount in kElectricityRechargeQuickAmounts)
    if (electricityRechargeAmountError(
          amount.toString(), minAmount: minAmount,
        ) == null)
      amount,
];

/// Prefill the first preset only if valid; otherwise leave the amount empty.
double? electricityDefaultQuickAmount(double minAmount) {
  final amount = kElectricityRechargeQuickAmounts.first;
  return electricityRechargeAmountError(
    amount.toString(), minAmount: minAmount,
  ) == null ? amount : null;
}

/// 规整到分。
double electricityNormalizeAmount(double value) =>
    (value * 100).roundToDouble() / 100;

/// 电费充值面板的提交值；不包含授权凭据。
class ElectricityRechargeRequest {
  const ElectricityRechargeRequest({
    required this.amount,
    required this.payType,
  });

  final double amount;
  final ElectricityPayType payType;
}

/// 确认校园卡直接扣款时，GUI 与 CLI 共用的核对内容。
class ElectricityCampusCardConfirmation {
  ElectricityCampusCardConfirmation({required this.room, required double amount})
    : amountText = electricityAmountText(amount);

  final String room;
  final String amountText;

  String get title => '确认校园卡充值？';
  String get message => '将从校园卡余额扣除 $amountText 元，\n'
      '为 $room 充值电费。提交后由校方直接处理，请确认金额无误。';
  String get confirmLabel => '确认扣款 $amountText 元';
}

/// 金额校验，`null` 表示通过。
String? electricityRechargeAmountError(String raw, {double minAmount = 0.01}) {
  final text = raw.trim();
  if (text.isEmpty) return '请选择或输入充值金额';
  if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) {
    return '金额最多保留两位小数';
  }
  final value = double.tryParse(text);
  if (value == null) return '金额格式不正确';
  if (value < kElectricityRechargeMinAmount) return '充值金额不得低于 0.01 元';
  if (value > kElectricityRechargeMaxAmount) return '充值金额不得高于 500 元';
  if (value < minAmount) {
    return '该房间最低充值金额为 ${electricityAmountText(minAmount)} 元';
  }
  return null;
}

String electricityAmountText(double amount) {
  final fixed = amount.toStringAsFixed(2);
  return fixed
      .replaceFirst(RegExp(r'\.00$'), '')
      .replaceFirstMapped(RegExp(r'(\.\d)0$'), (match) => match[1]!);
}

enum ElectricityRechargeFormStatus {
  noChannels('no_channels', '校方当前未返回电费充值渠道'),
  noCampusCard('no_available_campus_card', '校方当前未提供唯一可用的校园卡充值渠道'),
  amountUnavailable('amount_unavailable', '房间最低金额高于本应用充值上限'),
  amountRequired('amount_required', '请选择或输入充值金额'),
  invalidAmount('invalid_amount', '充值金额不符合要求'),
  ready('ready', '可进入校园卡充值确认');

  const ElectricityRechargeFormStatus(this.code, this.label);
  final String code;
  final String label;
}

ElectricityRechargeFormStatus electricityRechargeFormStatus({
  required ElectricityRechargeChannels channels,
  required double minAmount,
  required String amount,
}) {
  if (channels.displayed.isEmpty) return ElectricityRechargeFormStatus.noChannels;
  if (channels.campusCard == null) return ElectricityRechargeFormStatus.noCampusCard;
  if (minAmount > kElectricityRechargeMaxAmount) {
    return ElectricityRechargeFormStatus.amountUnavailable;
  }
  if (amount.trim().isEmpty) return ElectricityRechargeFormStatus.amountRequired;
  return electricityRechargeAmountError(amount, minAmount: minAmount) == null
      ? ElectricityRechargeFormStatus.ready
      : ElectricityRechargeFormStatus.invalidAmount;
}

double? electricityParseAmount(String raw) {
  final error = electricityRechargeAmountError(raw);
  if (error != null) return null;
  return electricityNormalizeAmount(double.parse(raw.trim()));
}
