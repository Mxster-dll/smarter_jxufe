import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_profile_display.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_actions.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_common.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 账号设置：详细资料（联系电话 / 电子邮箱 / 账单地址 / 单位）与修改上网密码。
///
/// ⚠ 身份证号（`userIdNumber`）是只读的系统字段，页面只展示不改；上网密码修改
/// 需要「原密码 + 新密码」（6–16 位，不能含空格），与自助服务系统同校验口径。
class NetworkProfileScreen extends ConsumerStatefulWidget {
  const NetworkProfileScreen({super.key});

  @override
  ConsumerState<NetworkProfileScreen> createState() =>
      _NetworkProfileScreenState();
}

class _NetworkProfileScreenState extends ConsumerState<NetworkProfileScreen> {
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();

  /// 是否已用服务端数据初始化过输入框（只在首次拿到数据时回填，避免覆盖用户输入）。
  bool _filled = false;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _companyCtrl.dispose();
    super.dispose();
  }

  void _fillOnce(NetworkAccount account) {
    if (_filled) return;
    _filled = true;
    _phoneCtrl.text = '';
    _emailCtrl.text = '';
    _addressCtrl.text = '';
    _companyCtrl.text = '';
  }

  @override
  Widget build(BuildContext context) {
    final accountAsync = ref.watch(networkAccountProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text(NetworkProfileDisplay.title),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(networkAccountProvider);
          await ref.read(networkAccountProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            accountAsync.when(
              loading: () => networkLoadingCard(context),
              error: (error, _) => networkErrorCard(
                context,
                error,
                onRetry: () => ref.invalidate(networkAccountProvider),
              ),
              data: (account) {
                _fillOnce(account);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    networkSectionTitle(context, NetworkProfileDisplay.accountTitle),
                    const SizedBox(height: 8),
                    networkCard(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final row in NetworkProfileDisplay.rows(account))
                            networkInfoRow(
                              context,
                              label: row.label,
                              value: row.value,
                            ),
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              NetworkProfileDisplay.idNumberNotice,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 22),
            networkSectionTitle(context, NetworkProfileDisplay.contactTitle),
            const SizedBox(height: 8),
            networkCard(
              context,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    NetworkProfileDisplay.contactNotice,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _field(_phoneCtrl, NetworkContactField.phone.label, Icons.phone_outlined),
                  const SizedBox(height: 10),
                  _field(
                    _emailCtrl,
                    NetworkContactField.email.label,
                    Icons.mail_outline,
                    keyboard: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 10),
                  _field(_addressCtrl, NetworkContactField.address.label, Icons.home_outlined),
                  const SizedBox(height: 10),
                  _field(_companyCtrl, NetworkContactField.company.label, Icons.business_outlined),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const Key('netsvc_profile_save'),
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined, size: 18),
                      label: const Text(NetworkProfileDisplay.contactAction),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            networkSectionTitle(context, NetworkProfileDisplay.passwordTitle),
            const SizedBox(height: 8),
            networkCard(
              context,
              padding: EdgeInsets.zero,
              child: networkRecordTile(
                context,
                icon: Icons.lock_outline,
                title: NetworkProfileDisplay.passwordDescription,
                subtitle: NetworkProfileDisplay.passwordNotice,
                trailing: NetworkProfileDisplay.passwordAction,
                onTap: _changePassword,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    TextInputType? keyboard,
  }) => TextField(
    controller: controller,
    keyboardType: keyboard,
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      prefixIcon: Icon(icon, size: 18),
      border: const OutlineInputBorder(),
    ),
  );

  Future<void> _save() async {
    final account = ref.read(currentAccountProvider);
    final dio = ref.read(wxcourseDioProvider);
    final phone = _phoneCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final address = _addressCtrl.text.trim();
    final company = _companyCtrl.text.trim();

    bool stillCurrent() => mounted && ref.read(currentAccountProvider) == account;
    void requireCurrent() {
      if (!stillCurrent()) {
        throw const NetworkServiceException('账号已切换，未提交办理。');
      }
    }

    await runNetworkAction(
      context,
      ref,
      action: (guid) async {
        requireCurrent();
        return AppKernel.instance.updateNetworkProfile(
          account, guid,
          phone: phone, email: email, address: address, company: company,
          dio: dio, beforeWrite: requireCurrent,
        );
      },
      successFallback: '资料已保存',
      invalidate: () {
        if (stillCurrent()) ref.invalidate(networkAccountProvider);
      },
    );
  }

  Future<void> _changePassword() async {
    final account = ref.read(currentAccountProvider);
    bool stillCurrent() => mounted && ref.read(currentAccountProvider) == account;
    var oldPassword = '';
    var newPassword = '';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.lock_outline),
        title: const Text(NetworkProfileDisplay.passwordDescription),
        content: SizedBox(
          width: 380,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const Key('netsvc_pwd_old'),
                  onChanged: (value) => oldPassword = value,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '原密码',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => validateNetworkOldPassword(v ?? ''),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('netsvc_pwd_new'),
                  onChanged: (value) => newPassword = value,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '新密码（6–16 位）',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => validateNetworkNewPassword(v ?? ''),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('netsvc_pwd_confirm'),
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '确认新密码',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == newPassword ? null : '两次输入的密码不一样',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('确定修改'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || ref.read(currentAccountProvider) != account) return;
    final dio = ref.read(wxcourseDioProvider);
    void requireCurrent() {
      if (!stillCurrent()) {
        throw const NetworkServiceException('账号已切换，未提交办理。');
      }
    }

    void refresh() {
      if (stillCurrent()) ref.invalidate(networkAccountProvider);
    }

    await runNetworkAction(
      context,
      ref,
      action: (guid) async {
        requireCurrent();
        try {
          await AppKernel.instance.changeNetworkPassword(
            account, guid, oldPassword: oldPassword, newPassword: newPassword,
            dio: dio, beforeWrite: requireCurrent,
          );
        } on NetworkPasswordWriteException catch (error) {
          if (error.failure == NetworkPasswordWriteFailure.outcomeUnknown) refresh();
          rethrow;
        }
        return const NetworkActionResult(
          success: true, message: '校园网服务已受理改密，请用新密码重新认证。',
        );
      },
      invalidate: refresh,
    );
  }
}
