/// 保留指定小数位上限，并去掉多余尾零（100.0 → 100；0.5 → 0.5）。
String geFmt(num v, {int decimals = 1}) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s;
}
