import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';

/// 打开电费充值面板。面板只收集金额与渠道，不提交任何支付请求。
Future<ElectricityRechargeRequest?> showElectricityRechargeSheet(
  BuildContext context, {
  required String account,
  required String room,
  required double minAmount,
  required ElectricityRechargeChannels channels,
}) {
  return showModalBottomSheet<ElectricityRechargeRequest>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ElectricityRechargeSheet(
      account: account,
      room: room,
      minAmount: minAmount,
      channels: channels,
    ),
  );
}

class ElectricityRechargeSheet extends StatefulWidget {
  const ElectricityRechargeSheet({
    super.key,
    required this.account,
    required this.room,
    required this.minAmount,
    required this.channels,
  });

  final String account;
  final String room;
  final double minAmount;
  final ElectricityRechargeChannels channels;

  @override
  State<ElectricityRechargeSheet> createState() =>
      _ElectricityRechargeSheetState();
}

class _ElectricityRechargeSheetState extends State<ElectricityRechargeSheet> {
  final TextEditingController _customController = TextEditingController();
  double? _quickAmount;
  String? _error;

  @override
  void initState() {
    super.initState();
    _quickAmount = electricityDefaultQuickAmount(widget.minAmount);
  }

  ElectricityPayType? get _selectedType => widget.channels.campusCard;

  String get _rawAmount => _quickAmount?.toString() ?? _customController.text;

  double? get _amount {
    final quick = _quickAmount;
    if (quick != null) return quick;
    return double.tryParse(_customController.text.trim());
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _pickAmount(double value) {
    setState(() {
      _quickAmount = value;
      _customController.clear();
      _error = null;
    });
  }

  void _onCustomChanged(String value) {
    setState(() {
      if (value.trim().isNotEmpty) _quickAmount = null;
      _error = null;
    });
  }

  void _submit() {
    final rawAmount = _rawAmount;
    final error = electricityRechargeAmountError(
      rawAmount,
      minAmount: widget.minAmount,
    );
    final type = _selectedType;
    if (error != null || type == null) {
      setState(() => _error = error ?? '校方当前未开放可用的 App 充值方式');
      return;
    }
    Navigator.of(context).pop(
      ElectricityRechargeRequest(
        amount: electricityNormalizeAmount(double.parse(rawAmount.trim())),
        payType: type,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final validQuickAmounts = electricityValidQuickAmounts(widget.minAmount);
    final amount = _amount;
    final canSubmit = electricityRechargeFormStatus(
      channels: widget.channels,
      minAmount: widget.minAmount,
      amount: _rawAmount,
    ) == ElectricityRechargeFormStatus.ready;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.tint(context, scheme.primary, 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.electric_bolt_outlined,
                    size: 21,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '电费充值',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${widget.room} · 账号 ${widget.account}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _label(context, '充值金额'),
            const SizedBox(height: 8),
            AppSegmentedControl<double>(
              segments: [
                for (final value in kElectricityRechargeQuickAmounts)
                  ButtonSegment(
                    value: value,
                    enabled: validQuickAmounts.contains(value),
                    label: Text(
                      '${electricityAmountText(value)} 元',
                      key: Key(
                        'electricityRechargeAmount${electricityAmountText(value)}',
                      ),
                    ),
                  ),
              ],
              selected: {if (_quickAmount != null) _quickAmount!},
              onSelectionChanged: (selection) => _pickAmount(selection.single),
              axis: kElectricityRechargeQuickAmounts.length > 6
                  ? Axis.vertical
                  : Axis.horizontal,
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('electricityRechargeCustom'),
              controller: _customController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: _onCustomChanged,
              decoration: const InputDecoration(
                labelText: '其他金额',
                hintText: '0.01–500 元，最多两位小数',
                prefixText: '¥ ',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            _label(context, '充值方式'),
            const SizedBox(height: 6),
            AppSegmentedControl<String>(
              segments: [
                for (final type in widget.channels.displayed)
                  ButtonSegment(
                    value: type.key,
                    icon: Icon(
                      type.key == 'weixin'
                          ? Icons.wechat_outlined
                          : Icons.credit_card_outlined,
                    ),
                    label: Text(
                      widget.channels.isAvailable(type)
                          ? type.name
                          : '${type.name}（暂不可用）',
                      key: Key('electricityPayType-${type.key}'),
                    ),
                    enabled: widget.channels.isAvailable(type),
                  ),
              ],
              selected: {if (_selectedType != null) _selectedType!.key},
              onSelectionChanged: (_) {}, // 只有校园卡可能可用，已默认选中。
            ),
            const SizedBox(height: 8),
            Text(
              _selectedType != null
                  ? '校园卡支付会直接提交扣款；下一步将再次确认，确认后才会发起请求。'
                  : '校方当前未提供唯一可用的校园卡充值渠道。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (widget.minAmount > kElectricityRechargeMinAmount) ...[
              const SizedBox(height: 8),
              Text(
                '该房间最低充值 ${electricityAmountText(widget.minAmount)} 元',
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const Key('electricityRechargeError'),
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('electricityRechargeContinue'),
                onPressed: canSubmit ? _submit : null,
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: Text(
                  amount == null
                      ? '确认充值'
                      : '继续 · ${electricityAmountText(amount)} 元',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
  );
}
