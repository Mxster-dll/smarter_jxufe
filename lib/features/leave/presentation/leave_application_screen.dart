import 'package:file_picker/file_picker.dart';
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
  bool _uploading = false;
  bool _resultUnknown = false;
  bool _leavesNanchang = false;
  bool _promised = false;
  String _sex = '';
  LeaveApplicationType _type = LeaveApplicationType.personal;
  LeaveActor? _actor;
  LeaveMaterial? _material;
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
                  Text('申请人信息', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 10),
                  _infoRow('姓名', session.name),
                  _infoRow('学号', session.username),
                  _infoRow('性别', value.prefill.sex),
                  _infoRow('学院', session.departmentName),
                  _infoRow('班级', value.prefill.className),
                  _infoRow('宿舍', value.prefill.dormitory),
                  _infoRow('本人电话', value.prefill.phone),
                  _infoRow('家长电话', value.prefill.parentPhone),
                  const SizedBox(height: 6),
                  Text(
                    '以上信息由智慧江财官方表单自动填入。',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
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
                  Text('请假信息', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<LeaveApplicationType>(
                    initialValue: _type,
                    decoration: const InputDecoration(
                      labelText: '请假类型',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final type in LeaveApplicationType.values)
                        DropdownMenuItem(value: type, child: Text(type.label)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _type = value);
                    },
                  ),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 12),
                  _materialField(session),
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
            onPressed: _submitting || _uploading || _resultUnknown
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
    final days = _end.difference(_start).inDays + 1;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const Key('leaveDateRange'),
        onPressed: _pickDateRange,
        icon: const Icon(Icons.date_range_outlined, size: 18),
        label: Text('${_formatDate(_start)} 至 ${_formatDate(_end)} · $days 天'),
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _start, end: _end),
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: '选择请假起止日期',
      saveText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = DateTime(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      );
      _end = DateTime(picked.end.year, picked.end.month, picked.end.day);
    });
  }

  Widget _materialField(LeaveApplicationSession session) {
    final policy = session.uploadPolicy;
    final maxMb = policy.maxBytes ~/ (1024 * 1024);
    if (_material != null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.image_outlined),
        title: Text(
          _material!.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text('${(_material!.sizeBytes / 1024).ceil()} KB · 已上传'),
        trailing: IconButton(
          tooltip: '移除材料',
          onPressed: _submitting
              ? null
              : () => setState(() => _material = null),
          icon: const Icon(Icons.close),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          key: const Key('leaveMaterialUpload'),
          onPressed: _uploading || _submitting
              ? null
              : () => _pickAndUploadMaterial(session),
          icon: _uploading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.upload_file_outlined),
          label: Text(
            _uploading
                ? '正在上传'
                : _type == LeaveApplicationType.sick
                ? '上传请假材料（病假必填）'
                : '上传请假材料（可选）',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '支持 ${policy.extensions.join('/')} · 最多 ${policy.maxFiles} 张 · 单张不超过 $maxMb MB',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Future<void> _pickAndUploadMaterial(LeaveApplicationSession session) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: session.uploadPolicy.extensions,
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      _showMessage('无法读取所选材料，请重新选择');
      return;
    }
    setState(() => _uploading = true);
    try {
      final gateway = await ref.read(leaveApplicationGatewayProvider.future);
      final material = await gateway.uploadMaterial(
        session: session,
        fileName: file.name,
        bytes: bytes,
      );
      if (mounted) setState(() => _material = material);
    } catch (error) {
      if (mounted) _showMessage(friendlyErrorText(error));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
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
    material: _material,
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
            _confirmRow('请假材料', draft.material?.fileName ?? '未上传'),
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
