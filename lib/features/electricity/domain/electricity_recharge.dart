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
      .replaceFirst(RegExp(r'(\.\d)0$'), r'$1');
}

double? electricityParseAmount(String raw) {
  final error = electricityRechargeAmountError(raw);
  if (error != null) return null;
  return electricityNormalizeAmount(double.parse(raw.trim()));
}
