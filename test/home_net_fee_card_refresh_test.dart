import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_dependencies.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/home/presentation/dashboard_metrics.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_usage_card_provider.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

const _account = '2202500001';
const _guid = 'synthetic-home-guid';

void main() {
  testWidgets('首页校园网卡先显示缓存，更新中保留余额，成功后显示差额', (tester) async {
    final remote = _ControlledNetFeeSource();
    final cache = _MemoryNetFeeCache();
    final container = ProviderContainer(
      overrides: [
        currentAccountProvider.overrideWith((ref) => _account),
        platformGuidProvider.overrideWith((ref) async => _guid),
        netFeeRemoteDataSourceProvider.overrideWithValue(remote),
        netFeeSummaryCacheProvider.overrideWithValue(cache),
        dashboardElectricityProvider.overrideWith((ref) async => null),
        dashboardElectricityBindingProvider.overrideWith(
          (ref, account) async => null,
        ),
        dashboardVolunteerHoursProvider.overrideWith(
          (ref) async => volunteerHoursStats(const [], xn: 2026),
        ),
        weightedGradeRankingProvider(1).overrideWith((ref) async => null),
        networkAccountProvider.overrideWith(
          (ref) async => _syntheticNetworkAccount,
        ),
        networkUsageCardStateProvider.overrideWith(
          (ref) => const NetworkUsageCardState.fixture(useFlow: 3072),
        ),
        homeworkDeadlinePrefsProvider.overrideWith(
          (ref) => HomeworkDeadlinePrefsStore(skipPersistence: true),
        ),
        chaoxingRepositoryProvider.overrideWith(
          (ref) async => _EmptyHomeworkRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(platformGuidProvider.future);
    final snapshotKey = container.read(netFeeSnapshotKeyProvider)!;
    await cache.write(
      _account,
      _guid,
      NetFeeSummary(
        source: NetFeeSource.wxLive,
        hasGuid: true,
        balance: 31,
        username: _account,
        fetchedAt: DateTime.now().subtract(const Duration(minutes: 1)),
        snapshotKey: snapshotKey,
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: appLightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Consumer(
                builder: (context, ref, _) => dashboardMetrics(context, ref),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(remote.requests, hasLength(1));
    expect(_balance('31'), findsOneWidget);
    expect(_updating, findsWidgets);
    expect(_balanceChange('较上次增加 3 元'), findsNothing);

    remote.requests.single.succeed(34);
    await tester.pumpAndSettle();

    expect(_balance('34'), findsOneWidget);
    expect(_balance('31'), findsNothing);
    expect(_balanceChange('较上次增加 3 元'), findsOneWidget);
    expect(_updating, findsNothing);
  });
}

Finder get _netFeeCard => find.byKey(const Key('dashNetFeeCard'));

Finder _balance(String amount) =>
    find.descendant(of: _netFeeCard, matching: find.text(amount));

Finder _balanceChange(String text) =>
    find.descendant(of: _netFeeCard, matching: find.text(text));

/// The indicator may be exposed as visible copy or as a tooltip, but it must
/// remain a user-facing state inside the home card.
Finder get _updating => find.descendant(
  of: _netFeeCard,
  matching: find.byWidgetPredicate(
    (widget) =>
        (widget is Text && widget.data == '正在更新…') ||
        (widget is Tooltip && widget.message == '正在更新…'),
  ),
);

final _syntheticNetworkAccount = NetworkAccount.fromUserJson({
  'userName': _account,
  'useFlow': 3072,
  'useTime': 125,
  'userGroup': {'payStyle': 3, 'userGroupName': '包月'},
  'serviceDefault': {'defaultName': '合成校园网套餐'},
});

class _MemoryNetFeeCache implements NetFeeSummaryCache {
  final _snapshots = <(String, String?), NetFeeSummary>{};

  @override
  Future<NetFeeSummary?> read(String account, String? guid) async =>
      _snapshots[(account, guid)];

  @override
  Future<void> write(String account, String? guid, NetFeeSummary summary) async {
    // Match the real cache's model round trip while retaining snapshot metadata.
    _snapshots[(account, guid)] = NetFeeSummary.fromJson(summary.toJson())
        .copyWith(
          fetchedAt: summary.fetchedAt,
          snapshotKey: summary.snapshotKey,
        );
  }
}

class _ControlledNetFeeSource extends Fake implements NetFeeRemoteDataSource {
  final requests = <_PendingBalance>[];

  @override
  Future<String> fetchEncUserId(String guid) async => _account;

  @override
  Future<NetFeeAccount> fetchBalance(String enc) {
    final pending = _PendingBalance(enc);
    requests.add(pending);
    return pending.result.future;
  }

  @override
  Future<List<NetFeeRecord>> fetchRecords(
    String enc, {
    DateTime? from,
    DateTime? to,
  }) async => const [];
}

class _PendingBalance {
  _PendingBalance(this.account);

  final String account;
  final result = Completer<NetFeeAccount>();

  void succeed(double balance) =>
      result.complete(NetFeeAccount(balance: balance, username: account));
}

class _EmptyHomeworkRepository extends Fake implements ChaoxingRepository {
  @override
  Future<ChaoxingSnapshot?> cached() async => ChaoxingSnapshot.empty;
}
