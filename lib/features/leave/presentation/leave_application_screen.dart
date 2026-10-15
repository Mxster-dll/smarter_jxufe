import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_application_providers.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';

class LeaveApplicationScreen extends ConsumerStatefulWidget {
  const LeaveApplicationScreen({super.key});

  @override
  ConsumerState<LeaveApplicationScreen> createState() =>
      _LeaveApplicationScreenState();
}

class _LeaveApplicationScreenState
    extends ConsumerState<LeaveApplicationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _classController = TextEditingController();
  final _dormController = TextEditingController();
  final _phoneController = TextEditingController();
  final _parentPhoneController = TextEditingController();
  final _classHoursController = TextEditingController();
  final _reasonController = TextEditingController();

  bool _initialized = false;
  bool _submitting = false;
  bool _resultUnknown = false;
  bool _leavesNanchang = false;
  bool _promised = false;
  String _sex = '';
  LeaveApplicationType _type = LeaveApplicationType.personal;
  LeaveActor? _actor;
  DateTime _start = _today();
  DateTime _end = _today();

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _classController.dispose();
    _dormController.dispose();
    _phoneController.dispose();
    _parentPhoneController.dispose();
    _classHoursController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _initialize(LeaveApplicationContext value) {
    if (_initialized) return;
    _initialized = true;
    _sex = value.prefill.sex;
    _classController.text = value.prefill.className;
    _dormController.text = value.prefill.dormitory;
    _phoneController.text = value.prefill.phone;
    _parentPhoneController.text = value.prefill.parentPhone;
    if (value.session.actors.length == 1) _actor = value.session.actors.single;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(leaveApplicationContextProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('发起请假'),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: async.when(
        loading: () => const AppLoadingState(message: '正在校验发起权限和班主任信息'),
        error: (error, _) => AppErrorState(
          error: error,
          title: '暂时无法发起请假',
          onRetry: () => ref.invalidate(leaveApplicationContextProvider),
        ),
        data: (value) {
          _initialize(value);
          return _buildForm(context, value);
        },
      ),
    );
  }

  Widget _buildForm(BuildContext context, LeaveApplicationContext value) {
    final scheme = Theme.of(context).colorScheme;
    final session = value.session;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 64),
        children: [
          _card(
            context,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('申请人', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 10),
                  _infoRow('姓名', session.name),
                  _infoRow('学号', session.username),
                  _infoRow('学院', session.departmentName),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _card(
            context,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('请假信息', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 14),
                  SegmentedButton<LeaveApplicationType>(
                    segments: const [
                      ButtonSegment(
                        value: LeaveApplicationType.personal,
                        label: Text('事假'),
                        icon: Icon(Icons.event_busy_outlined),
                      ),
                      ButtonSegment(
                        value: LeaveApplicationType.classLeave,
                        label: Text('课假'),
                        icon: Icon(Icons.school_outlined),
                      ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (values) {
                      setState(() => _type = values.single);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '病假需要上传附件，当前原生页尚未接入校方附件协议。',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _sex.isEmpty ? null : _sex,
                    decoration: const InputDecoration(
                      labelText: '性别',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: '男', child: Text('男')),
                      DropdownMenuItem(value: '女', child: Text('女')),
                    ],
                    onChanged: (value) => _sex = value ?? '',
                    validator: (value) => value == null ? '请选择性别' : null,
                  ),
                  const SizedBox(height: 12),
                  _textField(_classController, label: '班级'),
                  const SizedBox(height: 12),
                  _textField(_dormController, label: '宿舍'),
                  const SizedBox(height: 12),
                  _textField(
                    _phoneController,
                    label: '本人手机号',
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 12),
                  _textField(
                    _parentPhoneController,
                    label: '家长手机号',
                    keyboardType: TextInputType.phone,
                  ),
                  if (_type == LeaveApplicationType.classLeave) ...[
                    const SizedBox(height: 12),
                    _textField(
                      _classHoursController,
                      label: '请假节次',
                      hint: '例如：1,2,3',
                    ),
                  ],
                  const SizedBox(height: 16),
                  _dateRow(context),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('请假期间离开南昌'),
                    value: _leavesNanchang,
                    onChanged: (value) =>
                        setState(() => _leavesNanchang = value),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _reasonController,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: '请假事由',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? '请填写请假事由'
                        : null,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _card(
            context,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('审批信息', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<LeaveActor>(
                    initialValue: _actor,
                    decoration: const InputDecoration(
                      labelText: '下一处理人（班主任）',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final actor in session.actors)
                        DropdownMenuItem(value: actor, child: Text(actor.name)),
                    ],
                    onChanged: (value) => _actor = value,
                    validator: (value) => value == null ? '请选择班主任' : null,
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _promised,
                    onChanged: (value) =>
                        setState(() => _promised = value ?? false),
                    title: const Text('我确认信息真实，并遵守学校请假管理规定'),
                  ),
                ],
              ),
            ),
          ),
          if (_resultUnknown) ...[
            const SizedBox(height: 12),
            Text(
              '上次提交结果未知，已锁定再次提交。请返回请假列表刷新核对。',
              style: TextStyle(
                color: scheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('leaveApplicationSubmit'),
            onPressed: _submitting || _resultUnknown
                ? null
                : () => _confirmAndSubmit(value),
            icon: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_outlined),
            label: Text(_submitting ? '正在提交' : '核对并提交'),
          ),
        ],
      ),
    );
  }

  Widget _textField(
    TextEditingController controller, {
    required String label,
    String? hint,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
      validator: (value) =>
          value == null || value.trim().isEmpty ? '请填写$label' : null,
    );
  }

  Widget _dateRow(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pickDate(start: true),
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text('开始 ${_formatDate(_start)}'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pickDate(start: false),
            icon: const Icon(Icons.event_available_outlined, size: 18),
            label: Text('结束 ${_formatDate(_end)}'),
          ),
        ),
      ],
    );
  }

  Future<void> _pickDate({required bool start}) async {
    final initial = start ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = picked;
        if (_end.isBefore(_start)) _end = _start;
      } else {
        _end = picked;
      }
    });
  }

  LeaveDraft _draft() => LeaveDraft(
    type: _type,
    sex: _sex,
    className: _classController.text,
    dormitory: _dormController.text,
    phone: _phoneController.text,
    parentPhone: _parentPhoneController.text,
    leavesNanchang: _leavesNanchang,
    start: _start,
    end: _end,
    reason: _reasonController.text,
    promised: _promised,
    classHours: _classHoursController.text,
  );

  Future<void> _confirmAndSubmit(LeaveApplicationContext value) async {
    if (!_formKey.currentState!.validate()) return;
    final draft = _draft();
    final errors = draft.validate();
    if (errors.isNotEmpty) {
      _showMessage(errors.first);
      return;
    }
    final actor = _actor;
    if (actor == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('确认提交请假申请'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _confirmRow(
              '申请人',
              '${value.session.name}（${value.session.username}）',
            ),
            _confirmRow('类型', draft.type.label),
            _confirmRow(
              '时间',
              '${_formatDate(draft.start)} 至 ${_formatDate(draft.end)}',
            ),
            _confirmRow('天数', '${draft.days} 天'),
            _confirmRow('是否离昌', draft.leavesNanchang ? '是' : '否'),
            if (draft.type == LeaveApplicationType.classLeave)
              _confirmRow('课假节次', draft.classHours),
            _confirmRow('班主任', actor.name),
            _confirmRow('事由', draft.reason),
            const SizedBox(height: 10),
            Text(
              '提交后无法在本功能中撤回，请确认全部信息无误。',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('返回修改'),
          ),
          FilledButton(
            key: const Key('leaveApplicationConfirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认提交'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _submitting) return;

    setState(() => _submitting = true);
    try {
      final gateway = await ref.read(leaveApplicationGatewayProvider.future);
      final receipt = await gateway.submit(
        session: value.session,
        draft: draft,
        actor: actor,
      );
      ref.invalidate(leaveListProvider);
      if (!mounted) return;
      Navigator.of(context).pop(receipt.message == '操作成功');
    } on LeaveSubmissionUnknownException catch (error) {
      if (!mounted) return;
      setState(() => _resultUnknown = true);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('提交结果未知'),
          content: Text(error.message),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('我知道了'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(friendlyErrorText(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _card(BuildContext context, {required Widget child}) => Material(
    color: Theme.of(context).cardTheme.color,
    shape: appCardShape(context),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 64, child: Text(label)),
        Expanded(child: Text(value.isEmpty ? '—' : value)),
      ],
    ),
  );

  Widget _confirmRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text('$label：$value'),
  );

  String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }
}
