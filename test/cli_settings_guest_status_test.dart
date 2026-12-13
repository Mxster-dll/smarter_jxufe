import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final action in ['alerts-status', 'notice-push-status']) {
    for (final enabled in [false, true]) {
      test(
        '$action returns device preferences for a guest (enabled: $enabled)',
        () async {
          final result = await _run(_GuestKernel(enabled), [
            action,
            '--cached',
          ]);
          final data = result.data;
          _expect(result.meta['source'] == 'local-settings', '$action source');
          _expect(data['account'] == null, '$action account');
          _expect(data['enabled'] == enabled, '$action switch');
          final expected = enabled ? 'not_checked' : 'disabled';
          _expect(data['status'] == expected, '$action status');
          _expect(data['lastCheckAt'] == null, '$action check time');
          _expect(data['lastResult'] == null, '$action check result');
          if (action == 'alerts-status') {
            final switches = data['enabledByType'] as Map;
            _expect(switches['electricity'] == enabled, 'electricity switch');
            _expect(
              (data['statuses'] as Map).values.every((v) => v == null),
              'no alert history',
            );
          } else {
            _expect(data['intervalMinutes'] == 60, 'notice interval');
            _expect(data['lastNewCount'] == null, 'no notice count');
            _expect(data['challengeUntil'] == null, 'no challenge cooldown');
            _expect(data['sessionBlockedUntil'] == null, 'no session cooldown');
          }
        },
      );
    }
    test('$action rejects an explicitly selected unknown account', () async {
      await _expectNotLoggedIn([
        action,
        '--cached',
        '--account',
        'synthetic-unknown',
      ]);
    });
  }
  test('alerts-check continues to require a saved account', () async {
    await _expectNotLoggedIn(['alerts-check']);
  });
}

Future<CliCommandResult> _run(AppKernel kernel, List<String> args) =>
    SettingsCommand().run(
      CliRunContext(
        kernel: kernel,
        options: parseCliArgs(['settings', ...args]),
        verbose: false,
        diagnostics: StringBuffer(),
        now: DateTime.utc(2026, 12, 14),
      ),
    );

void _expect(bool condition, String description) {
  expect(condition, isTrue, reason: description);
}

Future<void> _expectNotLoggedIn(List<String> args) async {
  try {
    await _run(_GuestKernel(true), args);
  } on CliException catch (error) {
    _expect(error.code == CliErrorCode.notLoggedIn, '$args error code');
    return;
  }
  throw StateError('$args should require a saved account');
}

class _GuestKernel implements AppKernel {
  _GuestKernel(this.enabled);

  final bool enabled;

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? '';

  @override
  Future<Account?> savedAccount(String account) async => null;

  @override
  Future<AlertPrefs> alertPreferences() async =>
      AlertPrefs(electricityEnabled: enabled);

  @override
  Future<ChaoxingNoticePushConfig> chaoxingNoticePushConfig() async =>
      ChaoxingNoticePushConfig(enabled: enabled, intervalMinutes: 60);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected kernel call: ${invocation.memberName}');
}
