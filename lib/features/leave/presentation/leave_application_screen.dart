import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_material_compressor.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_application_providers.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_date_range_dialog.dart';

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
  bool _draftHandled = false;
  bool _submitted = false;
  bool _submitting = false;
  bool _uploading = false;
  bool _resultUnknown = false;
  bool _leavesNanchang = false;
  bool _promised = false;
  String _sex = '';
  LeaveApplicationType _type = LeaveApplicationType.personal;
  LeaveActor? _actor;
  LeaveMaterial? _material;
  Uint8List? _materialPreviewBytes;
  LeaveApplicationDraftStore? _draftStore;
  String? _draftAccount;
  DateTime _start = _today();
  DateTime _end = _today();

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    if (!_submitted && _initialized) unawaited(_saveDraft());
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
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _offerSavedDraft(value),
    );
  }

  Future<void> _offerSavedDraft(LeaveApplicationContext value) async {
    if (_draftHandled || !mounted) return;
    _draftHandled = true;
    final store = await ref.read(leaveApplicationDraftStoreProvider.future);
    _draftStore = store;
    _draftAccount = value.session.username;
    final saved = store.read(value.session.username);
    if (saved == null || !mounted) return;
    final keep = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('发现上次填写内容'),
        content: const Text('要继续上次未提交的请假申请，还是新开一份？'),
        actions: [
          TextButton(
            key: const Key('leaveDraftNew'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('新开申请'),
          ),
          FilledButton(
            key: const Key('leaveDraftKeep'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('保留上次填写'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (keep == true) {
      setState(() {
        _type = saved.type;
        _leavesNanchang = saved.leavesNanchang;
        _start = saved.start;
        _end = saved.end;
        _reasonController.text = saved.reason;
        _promised = saved.promised;
        _classHoursController.text = saved.classHours;
        _material = saved.material;
        _materialPreviewBytes = null;
      });
    } else {
      await store.clear(value.session.username);
    }
  }

  Future<void> _saveDraft() async {
    final account = _draftAccount;
    final store = _draftStore;
    if (account == null || store == null) return;
    await store.save(
      account,
      LeaveSavedDraft(
        type: _type,
        leavesNanchang: _leavesNanchang,
        start: _start,
        end: _end,
        reason: _reasonController.text,
        promised: _promised,
        classHours: _classHoursController.text,
        material: _material,
      ),
    );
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
                  Row(
                    children: [
                      for (
                        var index = 0;
                        index < LeaveApplicationType.values.length;
                        index++
                      ) ...[
                        if (index > 0) const SizedBox(width: 6),
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: _typeButton(
                              LeaveApplicationType.values[index],
                            ),
                          ),
                        ),
                      ],
                    ],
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

  Widget _typeButton(LeaveApplicationType type) {
    final selected = _type == type;
    final icon = switch (type) {
      LeaveApplicationType.personal => Icons.event_busy_outlined,
      LeaveApplicationType.sick => Icons.medical_information_outlined,
      LeaveApplicationType.classLeave => Icons.school_outlined,
      LeaveApplicationType.epidemicArea => Icons.location_off_outlined,
    };
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 4),
          Text(type.label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
    final style = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 4),
      ),
      visualDensity: VisualDensity.compact,
    );
    if (selected) {
      return FilledButton(
        key: Key('leaveType${type.name}'),
        style: style,
        onPressed: () => setState(() => _type = type),
        child: child,
      );
    }
    return OutlinedButton(
      key: Key('leaveType${type.name}'),
      style: style,
      onPressed: () => setState(() => _type = type),
      child: child,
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
    final picked = await showLeaveDateRangeDialog(
      context: context,
      initialRange: DateTimeRange(start: _start, end: _end),
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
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
    if (_material != null) {
      return ListTile(
        key: const Key('leaveMaterialPreview'),
        contentPadding: EdgeInsets.zero,
        onTap: () => _previewMaterial(session),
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
              : () => setState(() {
                  _material = null;
                  _materialPreviewBytes = null;
                }),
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
          '支持 ${policy.extensions.join('/')} · 最多 ${policy.maxFiles} 张',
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
    var prepared = _PreparedMaterial(fileName: file.name, bytes: bytes);
    if (bytes.length > session.uploadPolicy.maxBytes) {
      final compressed = await _resolveOversizeMaterial(
        fileName: file.name,
        bytes: bytes,
        maxBytes: session.uploadPolicy.maxBytes,
      );
      if (compressed == null || !mounted) return;
      prepared = compressed;
    }
    setState(() => _uploading = true);
    try {
      final gateway = await ref.read(leaveApplicationGatewayProvider.future);
      final material = await gateway.uploadMaterial(
        session: session,
        fileName: prepared.fileName,
        bytes: prepared.bytes,
      );
      if (mounted) {
        setState(() {
          _material = material;
          _materialPreviewBytes = prepared.bytes;
        });
      }
    } catch (error) {
      if (mounted) _showMessage(friendlyErrorText(error));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<_PreparedMaterial?> _resolveOversizeMaterial({
    required String fileName,
    required Uint8List bytes,
    required int maxBytes,
  }) {
    LeaveCompressedMaterial? compressed;
    Object? compressionError;
    var compressing = false;
    return showDialog<_PreparedMaterial>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(compressed == null ? '材料超过上传限制' : '确认压缩后图片'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (compressed == null &&
                    !compressing &&
                    compressionError == null)
                  const Text('可以重新选择图片，或由 App 自动压缩后再确认。'),
                if (compressing) ...[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 14),
                  const Text('正在压缩，请稍候…'),
                ],
                if (compressionError != null)
                  Text(
                    friendlyErrorText(compressionError!),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (compressed != null) ...[
                  Semantics(
                    button: true,
                    label: '点击查看压缩后大图',
                    child: InkWell(
                      key: const Key('leaveCompressedPreview'),
                      onTap: () => _showLargeImagePreview(
                        context,
                        compressed!.bytes,
                        title: '压缩后材料预览',
                      ),
                      borderRadius: BorderRadius.circular(6),
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 360),
                            child: Image.memory(
                              compressed!.bytes,
                              fit: BoxFit.contain,
                            ),
                          ),
                          Container(
                            margin: const EdgeInsets.all(8),
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Icon(Icons.zoom_in, size: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${compressed!.width} × ${compressed!.height} · ${(compressed!.bytes.length / 1024).ceil()} KB',
                  ),
                  const SizedBox(height: 6),
                  const Text('请确认压缩后的图片内容清晰可用。'),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: compressing
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('重新上传'),
            ),
            if (compressed == null)
              FilledButton.icon(
                key: const Key('leaveMaterialCompress'),
                onPressed: compressing
                    ? null
                    : () async {
                        setDialogState(() {
                          compressing = true;
                          compressionError = null;
                        });
                        try {
                          final result = await compressLeaveMaterial(
                            bytes,
                            maxBytes: maxBytes,
                          );
                          setDialogState(() {
                            compressed = result;
                            compressing = false;
                          });
                        } catch (error) {
                          setDialogState(() {
                            compressionError = error;
                            compressing = false;
                          });
                        }
                      },
                icon: const Icon(Icons.compress_outlined),
                label: const Text('自动压缩'),
              )
            else
              FilledButton(
                key: const Key('leaveMaterialUseCompressed'),
                onPressed: () {
                  final result = compressed!;
                  Navigator.of(dialogContext).pop(
                    _PreparedMaterial(
                      fileName: _replaceExtension(fileName, result.extension),
                      bytes: result.bytes,
                    ),
                  );
                },
                child: const Text('使用这张图片'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLargeImagePreview(
    BuildContext dialogContext,
    Uint8List bytes, {
    required String title,
  }) => showDialog<void>(
    context: dialogContext,
    builder: (previewContext) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(title),
              trailing: IconButton(
                tooltip: '关闭预览',
                onPressed: () => Navigator.of(previewContext).pop(),
                icon: const Icon(Icons.close),
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _previewMaterial(LeaveApplicationSession session) async {
    final material = _material;
    if (material == null) return;
    var bytes = _materialPreviewBytes;
    if (bytes == null) {
      try {
        final gateway = await ref.read(leaveApplicationGatewayProvider.future);
        bytes = Uint8List.fromList(
          await gateway.fetchMaterialPreview(
            session: session,
            material: material,
          ),
        );
        _materialPreviewBytes = bytes;
      } catch (error) {
        if (mounted) _showMessage(friendlyErrorText(error));
        return;
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(material.fileName),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 520),
          child: Image.memory(bytes!, fit: BoxFit.contain),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  String _replaceExtension(String name, String extension) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    return '$base.$extension';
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
      _submitted = receipt.message == '操作成功';
      final store = _draftStore;
      final account = _draftAccount;
      if (_submitted && store != null && account != null) {
        await store.clear(account);
      }
      if (!mounted) return;
      Navigator.of(context).pop(_submitted);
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
    borderOnForeground: false,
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

class _PreparedMaterial {
  const _PreparedMaterial({required this.fileName, required this.bytes});

  final String fileName;
  final Uint8List bytes;
}
