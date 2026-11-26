/// **应用内核**：GUI 与 CLI 共用的**唯一装配处**。
///
/// 这个文件要解决的是「同一个应用、两种启动方式」这条架构约束（用户 2026-11-04）：
///
/// - `lib/main.dart`（GUI）与 `bin/sjxufe.dart`（CLI）**都不许自己拼 Dio / Hive box /
///   repository**，一律从这里取；
/// - 因此「CLI 能取到的数据」和「GUI 能取到的数据」是同一套代码路径、同一份
///   `app_data/` 登录态、同一套 GBK 解码与失效重试；
/// - 本文件**必须保持纯 Dart**：`import 'package:flutter/...'` 一个都不许有，
///   否则 `dart run bin/sjxufe.dart` 会因 `dart:ui` 不可用直接编译失败。
///   守卫 = `test/cli_kernel_purity_test.dart`（扫 bin/ 与 lib/kernel/ 的 import 闭包）。
///
/// 与 Riverpod 的关系（**刻意如此**）：
/// provider 图（`lib/features/**/data/providers/*.dart`）仍是 GUI 的装配方式，但它
/// 依赖 `flutter_riverpod`（108 个文件），把整张图拉进 CLI 要改 30+ 处 import 且波及
/// 全部 UI 测试。故内核只复用**数据层**（repository / datasource / domain），
/// 由内核自己完成那几行装配 —— 装配口径逐条抄自对应 provider，改一处时两边一起看。
/// 内核的 repository 取用是**按账号缓存**的，与 provider 的 `keepAlive` 语义一致。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/device_profile_repository.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/network/ims_dio.dart';
import 'package:smarter_jxufe/core/network/schedule_repository.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/core/storage/data_dir.dart';
import 'package:smarter_jxufe/core/storage/hive_adapters.dart';
import 'package:smarter_jxufe/features/auth/data/account_repository.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/account_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/college/data/anti_corruption/college_filter.dart';
import 'package:smarter_jxufe/features/college/data/anti_corruption/college_mapper.dart';
import 'package:smarter_jxufe/features/college/data/college_repository.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_local_datasource.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_remote_datasource.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_dio.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_http_client.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_endpoints.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';
import 'package:smarter_jxufe/features/ims/auth/data/datasource/ims_auth_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_auth_repository.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/curriculum_html_parser.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/anti_corruption/curriculum_mapper.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_terms_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/data/teaching_plan_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/grades_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/weighted_grade_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/weighted_grade_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/grades_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/data/weighted_grade_repository.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/anti_corruption/graduation_requirements_html_parser.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/datasources/graduation_requirements_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_requirements_repository.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/datasources/public_query_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/anti_corruption/period_table_html_parser.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/anti_corruption/schedule_html_parser.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/datasources/period_table_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/datasources/schedule_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/reschedule_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_mapper.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/features/major/data/anti_corruption/major_filter.dart';
import 'package:smarter_jxufe/features/major/data/anti_corruption/major_mapper.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_local_datasource.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_remote_datasource.dart';
import 'package:smarter_jxufe/features/major/data/major_repository.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/school_calendar/data/anti_corruption/school_calendar_html_parser.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/school_calendar_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/school_calendar_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_effect.dart';

/// 内核未打开就取实例时的错误（CLI 会在 `main()` 里先 `open()`，正常不会见到）。
class KernelNotOpenError extends StateError {
  KernelNotOpenError()
    : super('应用内核尚未打开：先 `await AppKernel.open()`（GUI 走 HiveInitializer，CLI 走 bin/sjxufe.dart）');
}

/// 登录态失效（TGC 过期 / 需要重新登录）。
///
/// 单独成类型（不用裸 [StateError]）是为了让 CLI 把它映射成 `auth_failed`
/// 退出码 4 —— 与「网络挂了」区分开，agent 才知道该让人重新登录而不是重试。
///
/// ⚠ `extends AppException`（不是裸 `implements Exception`）：全仓异常体系的
/// 契约见 `lib/core/errors/app_exception.dart`，守卫 `test/core_conventions_test.dart`。
class KernelAuthError extends AppException {
  KernelAuthError(super.message, {this.cause});

  final Object? cause;
}

/// 远端连接失败（CLI 可映射为稳定网络错误，不泄露请求细节）。
class KernelNetworkError extends AppException {
  KernelNetworkError() : super('智慧江财请求未能完成，请检查网络后重试。');
}

/// 一次「打开」得到的应用内核（进程内单例）。
///
/// 生命周期：
/// - **GUI**：`main()` 里 `HiveInitializer.init()` 之后 `AppKernel.open(initHive: false)`；
///   账号变化时只调 [useAccount]，不必重开；
/// - **CLI**：`main()` 里 `AppKernel.open(dataDir: ...)`，命令执行完 `close()`。
class AppKernel {
  AppKernel._(this.dataDir);

  /// 本地数据目录（`app_data/` 的绝对路径）。CLI 的 `--data-dir` 就改它。
  final String dataDir;

  /// 设备画像（UA / 指纹）—— 与 GUI 完全同一份口径。
  final DeviceProfileRepository deviceProfile = const DeviceProfileRepository();

  static AppKernel? _current;

  /// 当前内核（未打开时为 null）。
  static AppKernel? get current => _current;

  /// 当前内核；未打开时**懒创建一个**（假定调用方已经 `Hive.init` 过）。
  ///
  /// 为什么允许懒创建：GUI 的数据层 provider 也走内核（`lib/main.dart` 启动时
  /// 已经 `AppKernel.open(initHive: false)`）；但 widget 测试里常常不经过 main，
  /// 而是自己 `Hive.init(临时目录)` 再读 provider —— 那时也没有 `open()` 过。
  /// 懒创建让两边都不必关心「谁先初始化」，而 **`Hive.init` 一律不在这里做**
  /// （否则会把测试的临时目录顶掉）。
  static AppKernel get instance =>
      _current ??= AppKernel._(resolveDataDir());

  /// 打开内核（**幂等**：已打开则直接返回，但会按需切换数据目录 / 账号）。
  ///
  /// [dataDir] 为空时用 [resolveDataDir]（`DATA_DIR` define → 仓库根 `app_data/`）。
  /// [initHive] = false 时假定调用方已经 `Hive.init` 过（GUI 的 `HiveInitializer`）。
  static Future<AppKernel> open({
    String? dataDir,
    String? account,
    bool initHive = true,
  }) async {
    final targetDir = (dataDir ?? resolveDataDir()).trim();
    final existing = _current;
    if (existing != null && existing.dataDir == targetDir) {
      if (account != null && account.trim().isNotEmpty) {
        await existing.useAccount(account.trim());
      }
      return existing;
    }
    if (existing != null) {
      // 换目录 = 换一整套 box，旧内核必须显式关掉（否则两套 box 同时开着）。
      await existing.close();
    }
    if (initHive) {
      Directory(targetDir).createSync(recursive: true);
      Hive.init(targetDir);
    }
    registerHiveAdapters();
    final kernel = AppKernel._(targetDir);
    _current = kernel;
    if (account != null && account.trim().isNotEmpty) {
      await kernel.useAccount(account.trim());
    }
    return kernel;
  }

  // ─────────────────────────── 随包资产（校规库） ───────────────────────────

  /// 资产根目录（`assets/` 的绝对路径）。
  ///
  /// 为什么 GUI 不需要它：GUI 走 `rootBundle`（Flutter 把 `assets/` 打进包里）。
  /// **CLI 没有 bundle**：`dart run bin/sjxufe.dart` 时资产就在仓库里、
  /// `dart build cli` 出来的 exe 旁边没有 —— 所以 CLI 按「从 cwd / exe 目录逐级上溯
  /// 找 `assets/rules/meta/rules_catalog.json`」来定位，找不到时给出明确提示。
  /// `--assets-dir` 可显式指定（分发 exe 时把 `assets/` 一起放过去即可）。
  String? _assetsDir;

  set assetsDir(String? value) => _assetsDir = value;

  String get assetsDir => _assetsDir ??= _locateAssetsDir() ?? '';

  static String? _locateAssetsDir() {
    for (final start in [
      Directory.current.path,
      File(Platform.resolvedExecutable).parent.path,
    ]) {
      var dir = Directory(start);
      for (var i = 0; i < 6; i++) {
        final probe = File(
          '${dir.path}${Platform.pathSeparator}assets${Platform.pathSeparator}'
          'rules${Platform.pathSeparator}meta${Platform.pathSeparator}'
          'rules_catalog.json',
        );
        if (probe.existsSync()) {
          return '${dir.path}${Platform.pathSeparator}assets';
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return null;
  }

  /// 规章制度目录（**离线**，直接读随包 JSON；解析器与 GUI 同一份）。
  Future<RulesCatalog> rulesCatalog() async {
    final dir = assetsDir;
    if (dir.isEmpty) {
      throw StateError('找不到 assets/ 目录（校规库随包资产）。用 `--assets-dir` 指定。');
    }
    final file = File(
      '$dir${Platform.pathSeparator}rules${Platform.pathSeparator}meta'
      '${Platform.pathSeparator}rules_catalog.json',
    );
    return _repo('rulesCatalog', () async {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw StateError('校规目录格式不对（顶层不是对象）：${file.path}');
      }
      return RulesCatalog.fromJson(decoded.cast<String, dynamic>());
    });
  }

  /// 某篇校规的 Markdown 原文（离线；`mdAsset` 形如 `assets/rules/text/r01.md`）。
  Future<String> ruleMarkdown(RuleDoc doc) async {
    final dir = assetsDir;
    if (dir.isEmpty) {
      throw StateError('找不到 assets/ 目录（校规库随包资产）。用 `--assets-dir` 指定。');
    }
    // mdAsset 是「以 assets/ 开头」的包内路径 → 去掉前缀，接在 assetsDir 上。
    final rel = doc.mdAsset.startsWith('assets/')
        ? doc.mdAsset.substring('assets/'.length)
        : doc.mdAsset;
    final path = '$dir${Platform.pathSeparator}'
        '${rel.replaceAll('/', Platform.pathSeparator)}';
    return File(path).readAsString();
  }

  Future<void> close() async {
    for (final session in _sessions.values) {
      session.release();
    }
    _sessions.clear();
    _sessionFutures.clear();
    _authFutures.clear();
    _repos.clear();
    _boxes.clear();
    _accountRepository = null;
    if (identical(_current, this)) _current = null;
    await Hive.close();
  }

  // ─────────────────────────── Hive box ───────────────────────────

  final Map<String, Future<Box<String>>> _boxes = {};

  /// 打开一个 `Box<String>`（同名复用）。
  Future<Box<String>> box(String name) =>
      _boxes.putIfAbsent(name, () => Hive.openBox<String>(name));

  /// 打开**账号级** box（`<base>_<账号>`，含历史无账号 key 的惰性认领）。
  ///
  /// 与 GUI 的 `openAccountScopedBox` 是**同一个实现**（`core/storage/account_scoped_box.dart`），
  /// 只是这里按 box 名缓存，避免每条命令都重走一遍迁移检查。
  Future<Box<String>> accountBox(String base, {String? account}) async {
    final acct = account ?? await resolveAccount();
    final name = accountScopedBoxName(base, acct.isEmpty ? null : acct);
    return _boxes.putIfAbsent(
      name,
      () => openAccountScopedBox(base, acct.isEmpty ? null : acct),
    );
  }

  // ─────────────────────────── 账号 ───────────────────────────

  AccountRepository? _accountRepository;

  /// 多账号仓库（本地 `account` box）。
  Future<AccountRepository> accountRepository() async => _accountRepository ??=
      AccountRepository(AccountLocalDataSource(await box(accountBoxName)));

  /// 本地已保存的账号列表（离线可读）。
  Future<List<Account>> accounts() async {
    final repo = await accountRepository();
    return repo.getAccounts().fold((_) => const <Account>[], (list) => list);
  }

  /// 本地记录的「当前账号」（可能为 null：从未登录）。
  Future<Account?> currentAccountRecord() async {
    final repo = await accountRepository();
    return repo.getCurrentAccount().fold((_) => null, (a) => a);
  }

  String? _accountOverride;

  /// 解析「本次运行用哪个账号」：显式指定 > 本地当前账号 > 空串。
  ///
  /// 空串 = 未登录。**不做任何网络请求**（CLI 的 `status` / `--cached` 要能离线跑）。
  Future<String> resolveAccount({String? explicit}) async {
    final given = (explicit ?? '').trim();
    if (given.isNotEmpty) return given;
    final overridden = _accountOverride;
    if (overridden != null && overridden.isNotEmpty) return overridden;
    final record = await currentAccountRecord();
    return (record?.cardNumber ?? '').trim();
  }

  /// 本次运行改用 [account]（CLI 的 `--account`）。
  ///
  /// **只改内存里的选择，不动磁盘上的「当前账号」** —— 免得一次 CLI 查询把 GUI
  /// 的当前账号换掉。要真的切换账号请走 `sjxufe accounts use <学号>`。
  Future<void> useAccount(String account) async {
    _accountOverride = account.trim();
  }

  /// 把磁盘上的「当前账号」切成 [account]（GUI 的切号写的是同一处）。
  Future<void> setCurrentAccount(String account) async {
    final repo = await accountRepository();
    final list = await accounts();
    final idx = list.indexWhere((a) => a.cardNumber == account);
    if (idx < 0) {
      throw StateError('本地没有这个账号：$account（先 `sjxufe login`）');
    }
    final result = await repo.setCurrentAccount(idx);
    result.fold((f) => throw StateError('切换账号失败：${f.message}'), (_) {});
    _accountOverride = account;
  }

  // ─────────────────────────── 认证（CAS / TGC） ───────────────────────────

  late final Dio _loginDio = createAppDio(
    baseUrl: 'https://ssl.jxufe.edu.cn',
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    // CAS 换证链要逐跳看 `Set-Cookie`。
    followRedirects: false,
    userAgent: deviceProfile.userAgent,
  );

  /// CAS 登录用的 Dio（与 GUI 的 `loginDioProvider` 同口径）。
  Dio get loginDio => _loginDio;

  /// HTTP session for authenticated read-only ehall requests exposed by the CLI.
  late final EhallHttpClient ehallHttpClient = EhallHttpClient(
    createAppDio(
      userAgent: deviceProfile.userAgent,
      responseType: ResponseType.bytes,
    ),
  );

  final Map<String, Future<AuthRepository>> _authFutures = {};

  /// 取某个账号的 CAS 仓库（按账号缓存）。
  ///
  /// 装配口径 = `features/auth/data/providers/auth_repository_for_account_provider.dart`：
  /// 先 `claimLegacyCredentials`（把历史单键凭据认领给本账号），再构造。
  Future<AuthRepository> authRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _authFutures.putIfAbsent(acct, () async {
      final local = AuthLocalDataSource(await box(authBoxName));
      await local.claimLegacyCredentials(acct);
      return AuthRepository(
        localDataSource: local,
        remoteDataSource: AuthRemoteDataSource(_loginDio),
        deviceProfileRepo: deviceProfile,
        account: acct,
      );
    });
  }

  /// 使用 GUI 共用的 CAS 登录态请求智慧江财只读页面。
  ///
  /// TGC 只在内核方法栈和请求级 Cookie jar 中流转，不交给 CLI 或持久化。
  Future<EhallHttpResponse> requestEhall({
    required String account,
    required String url,
    required int maxBodyBytes,
  }) async {
    final auth = await authRepository(account: account);
    final tgcResult = await auth.ensureTgcFor(
      ehallCasLoginUrl,
      allowMfa: false,
    );
    final tgc = tgcResult.fold<String?>(
      (failure) {
        final message = failure.message ?? '';
        if (message.contains('DioException') ||
            message.contains('SocketException') ||
            message.contains('HandshakeException') ||
            message.contains('超时')) {
          throw KernelNetworkError();
        }
        throw KernelAuthError('智慧江财认证未成功，请先在 App 或 CLI 完成登录。');
      },
      (value) => value,
    );
    if (tgc == null || tgc.isEmpty) {
      throw KernelAuthError('智慧江财认证状态不可用，请重新登录。');
    }
    try {
      return await ehallHttpClient.request(
        url,
        tgc: tgc,
        maxBodyBytes: maxBodyBytes,
      );
    } on EhallAuthException {
      throw KernelAuthError('智慧江财门户会话已失效，请重新登录。');
    } on DioException {
      throw KernelNetworkError();
    } on EhallRedirectException {
      throw KernelNetworkError();
    }
  }

  /// Starts a separate headless browser using the same CAS account session.
  /// The TGC stays inside the kernel/session bootstrap and is never serialized.
  Future<EhallBrowserSession> openEhallBrowserSession({
    String? account,
    bool allowActions = false,
  }) async {
    final auth = await authRepository(account: account);
    final result = await auth.ensureTgcFor(ehallCasLoginUrl, allowMfa: false);
    final tgc = result.fold<String?>(
      (failure) {
        final message = failure.message ?? '';
        if (message.contains('DioException') ||
            message.contains('SocketException') ||
            message.contains('HandshakeException') ||
            message.contains('超时')) {
          throw KernelNetworkError();
        }
        throw KernelAuthError('智慧江财认证未成功，请先在 App 或 CLI 完成登录。');
      },
      (value) => value,
    );
    if (tgc == null || tgc.isEmpty) {
      throw KernelAuthError('智慧江财认证状态不可用，请重新登录。');
    }
    return EhallBrowserSession.launch(tgc: tgc, allowActions: allowActions);
  }

  // ─────────────────────────── IMS 会话 ───────────────────────────

  final Map<String, ImsSession> _sessions = {};
  final Map<String, Future<ImsSession>> _sessionFutures = {};

  /// 取某个账号的 **IMS 会话**（全内核唯一一份 / 账号）。
  ///
  /// 装配口径 = `features/ims/auth/data/providers/ims_session_provider.dart`：
  /// 专用 Dio + 失效重试拦截器 + 按账号落盘的 JSESSIONID + 用 CAS 仓库换票。
  Future<ImsSession> imsSession({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    if (acct.isEmpty) {
      throw StateError('还没有选中账号：先 `sjxufe login`，或本地已有登录态时用 `--account <学号>`');
    }
    final session = _sessions[acct];
    if (session != null) return session;
    return _sessionFutures.putIfAbsent(acct, () async {
      final built = createImsDio(deviceProfile);
      final store = ImsAuthLocalDataSource(await box(imsAuthBoxName));
      final created = ImsSession(
        account: acct,
        dio: built.dio,
        store: store,
        resolveRedirect: () => _resolveImsRedirect(acct),
      );
      built.interceptor.setRefreshCallback(created.renew);
      _sessions[acct] = created;
      return created;
    });
  }

  Future<({String url, String? gid})> _resolveImsRedirect(String account) async {
    final cas = await authRepository(account: account);
    final result = await cas.getImsRedirectInfo();
    return result.fold(
      (failure) => throw KernelAuthError(
        '取教务回跳地址失败：${failure.message}',
        cause: failure,
      ),
      (info) => (url: info.$1, gid: info.$2),
    );
  }

  /// IMS 门面（成绩 / 课表 / 学籍等仓库要的那一个）。
  Future<ImsAuthRepository> imsAuth({String? account}) async =>
      ImsAuthRepository(await imsSession(account: account));

  /// 当前会话持有的 IMS Dio（教务系数据源都用它）。
  Future<Dio> imsDio({String? account}) async =>
      (await imsSession(account: account)).dio;

  // ─────────────────────────── 仓库（按账号缓存） ───────────────────────────

  final Map<String, Future<Object>> _repos = {};

  Future<T> _repo<T extends Object>(
    String key,
    Future<T> Function() build,
  ) {
    final existing = _repos[key];
    if (existing != null) return existing.then((v) => v as T);
    final future = build();
    _repos[key] = future;
    return future;
  }

  /// 打开一个**类型化** box（培养方案用的是 `Box<Curriculum>`，适配器见
  /// `core/storage/hive_adapters.dart`）。
  Future<Box<T>> typedBox<T>(String name) async => Hive.openBox<T>(name);

  /// 成绩仓库。装配口径 = `grades_repository_provider.dart`。
  Future<GradesRepository> gradesRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('grades@$acct', () async {
      return GradesRepository(
        remoteDataSource: GradesRemoteDataSource(await imsDio(account: acct)),
        htmlParser: GradesHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
        localDataSource: GradesLocalDataSource(
          await accountBox('gradesCache', account: acct),
        ),
      );
    });
  }

  /// 加权成绩 / 排名仓库。装配口径 = `weighted_grade_repository_provider.dart`。
  Future<WeightedGradeRepository> weightedGradeRepository({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('weighted@$acct', () async {
      return WeightedGradeRepository(
        remoteDataSource: WeightedGradeRemoteDataSource(
          await imsDio(account: acct),
        ),
        htmlParser: WeightedGradeHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// 学籍仓库。装配口径 = `student_info_repository_provider.dart`。
  Future<StudentInfoRepository> studentInfoRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('studentInfo@$acct', () async {
      return StudentInfoRepository(
        localDataSource: StudentInfoLocalDataSource(
          await accountBox('studentInfo', account: acct),
        ),
        remoteDataSource: StudentInfoRemoteDataSource(
          await imsDio(account: acct),
        ),
        xmlParser: StudentInfoXmlParser(),
        mapper: StudentInfoMapper(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// 课表（**cache-first**）仓库。装配口径 = `schedule_repository_provider.dart`
  /// + `schedule_cache_repository.dart`。
  Future<ScheduleCacheRepository> scheduleRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('schedule@$acct', () async {
      return ScheduleCacheRepository(
        ScheduleRepositoryImpl(
          imsAuthRepo: await imsAuth(account: acct),
          remoteDataSource: ScheduleRemoteDataSource(
            await imsDio(account: acct),
          ),
          htmlParser: ScheduleHtmlParser(),
        ),
      );
    });
  }

  /// 节次时间表（作息时间）。
  ///
  /// 装配口径 = `period_table_repository.dart` 的调用方：**免登录**接口，
  /// 但仍走 IMS 那一个 Dio（同一个 host / 同一套 GBK 解码）。
  Future<PeriodTableRepository> periodTableRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('periodTable@$acct', () async {
      return PeriodTableRepository(
        remote: PeriodTableRemoteDataSource(await imsDio(account: acct)),
        parser: PeriodTableHtmlParser(),
      );
    });
  }

  /// 调课记录（课程改期）仓库 —— 纯本地，按账号隔离。
  Future<RescheduleRepository> rescheduleRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo(
      'reschedule@$acct',
      () async => RescheduleRepository(account: acct),
    );
  }

  /// 某学期的调课记录（纯本地；没有记录时返回空列表）。
  ///
  /// 装配口径 = `dashboard_providers.dart` 的「先 ensureLoaded 再 recordsOf」，
  /// 只是这里直接读仓库、不再经过 `RescheduleStore`（那个 store 是 ChangeNotifier，
  /// 属 Flutter 侧）。
  Future<List<Reschedule>> reschedulesFor({
    String? account,
    required String year,
    required String semester,
  }) async {
    final repo = await rescheduleRepository(account: account);
    return repo.load(year: year, semester: semester);
  }

  /// 校历效应索引（假期 / 补课 / 调课）—— **离线可得**，用内置学期快照构建。
  ///
  /// 口径 = `calendar_effect_providers.dart`：有实时小程序校历就用实时，否则用
  /// 内置快照（覆盖 2017 秋 ~ 2026 秋）。CLI 默认走离线快照（一个请求都不发），
  /// 与「当下学期 / 教学周」用的是同一份数据，因此三者永远自洽。
  CalendarDayEffectIndex calendarEffects() =>
      CalendarDayEffectIndex.build(terms: wxcalOfflineToDomain());

  /// 电费数据源（宿舍电量）。装配口径 = `electricity_providers.dart`
  /// （Dio 走共享工厂 `createWxCourseDio`，provider 用的也是它）。
  Future<ElectricityRemoteDataSource> electricityDataSource() async => _repo(
    'electricity',
    () async => ElectricityRemoteDataSource(createWxCourseDio(deviceProfile)),
  );

  /// 「我绑定的是哪间宿舍」——电费页记在 `electricityBinding` box（key = 学号）。
  ///
  /// 这个绑定是 **App 内快捷记忆**，服务端仍会校验「该学号是否绑过该房间」；
  /// 没绑过时电费接口会回 `code -1`（CLI 侧翻译成一句可操作的提示）。
  Future<RoomBindingRecord?> electricityBinding(String account) async {
    if (account.isEmpty) return null;
    final bindingBox = await box('electricityBinding');
    final raw = bindingBox.get(account);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return RoomBindingRecord.fromJson(decoded.cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  /// 学院列表仓库（培养方案要按学院名定位）。
  Future<CollegeRepository> collegeRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('college@$acct', () async {
      return CollegeRepository(
        localDataSource: CollegeLocalDataSource(
          await typedBox<College>(collegeBoxName),
        ),
        remoteDataSource: CollegeRemoteDataSource(await imsDio(account: acct)),
        collegeFilter: CollegeFilter(),
        collegeMapper: CollegeMapper(),
      );
    });
  }

  /// 专业列表仓库（按学院 + 入学年取）。
  Future<MajorRepository> majorRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('major@$acct', () async {
      return MajorRepository(
        localDataSource: MajorLocalDataSource(
          await typedBox<Major>(majorBoxName),
        ),
        remoteDataSource: MajorRemoteDataSource(await imsDio(account: acct)),
        majorFilter: MajorFilter(),
        majorMapper: MajorMapper(),
      );
    });
  }

  /// 「本专业」的定位三元组：入学年 + 学院 + 专业（都按**名字**在教务列表里对上号）。
  ///
  /// 口径 = `my_curriculum_provider.dart` 的 `myPlanKeyProvider`（学籍 → 学院按名匹配
  /// → 专业按名匹配）。任一步拿不到就返回 null —— 不编。
  Future<({int year, College college, Major major})?> myPlanKey({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    final info = (await studentInfoRepository(account: acct))
        .getCachedStudentInfo()
        .fold((_) => null, (i) => i);
    if (info == null) return null;
    final year = int.tryParse(info.enrollYear.trim());
    if (year == null) return null;

    final colleges = (await collegeRepository(
      account: acct,
    ).then((r) => r.getAllCollege())).fold((_) => const <College>[], (l) => l);
    College? college;
    for (final c in colleges) {
      if (c.name == info.college) {
        college = c;
        break;
      }
    }
    if (college == null) return null;

    final majors = (await majorRepository(account: acct)
            .then((r) => r.getAllMajorIn(college!, year: year)))
        .fold((_) => const <Major>[], (l) => l);
    Major? major;
    for (final m in majors) {
      if (m.name == info.major) {
        major = m;
        break;
      }
    }
    if (major == null) return null;

    return (year: year, college: college, major: major);
  }

  /// 培养方案仓库。装配口径 = `curriculum_repository_provider.dart`。
  Future<CurriculumRepository> curriculumRepository({String? account}) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('curriculum@$acct', () async {
      return CurriculumRepository(
        localDataSource: CurriculumLocalDataSource(
          await typedBox<Curriculum>(curriculumBoxName),
        ),
        remoteDataSource: CurriculumRemoteDataSource(
          await imsDio(account: acct),
        ),
        termsLocalDataSource: CurriculumTermsLocalDataSource(
          await box(curriculumTermsBoxName),
        ),
        htmlParser: CurriculumHtmlParser(),
        curriculumMapper: CurriculumMapper(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// 教学计划报表复用当前账号的教务会话，与培养方案课程清单独立。
  Future<TeachingPlanRepository> teachingPlanRepository({String? account}) async =>
      TeachingPlanRepository(await imsSession(account: account));

  /// 毕业学分仓库。装配口径 = `graduation_requirements_repository_provider.dart`。
  Future<GraduationRequirementsRepository> graduationRepository({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('graduation@$acct', () async {
      return GraduationRequirementsRepository(
        remoteDataSource: GraduationRequirementsRemoteDataSource(
          await imsDio(account: acct),
        ),
        htmlParser: GraduationRequirementsHtmlParser(),
        imsAuthRepo: await imsAuth(account: acct),
      );
    });
  }

  /// 公共查询数据源（空教室 / 教师课表 / 班级课表）。
  /// 装配口径 = `public_query_providers.dart`（Dio 用 IMS 那一个 + 单独取 JSESSIONID）。
  Future<PublicQueryRemoteDataSource> publicQueryDataSource({
    String? account,
  }) async {
    final acct = (account ?? await resolveAccount()).trim();
    return _repo('publicQuery@$acct', () async {
      return PublicQueryRemoteDataSource(await imsDio(account: acct));
    });
  }

  /// 校历仓库。装配口径 = `school_calendar_providers.dart`（**独立 Dio**：
  /// `jwxt` + GBK 解码，不带 IMS 会话拦截器）。
  Future<SchoolCalendarRepository> schoolCalendarRepository() async => _repo(
    'schoolCalendar',
    () async {
      final dio = createAppDio(
        baseUrl: 'https://jwxt.jxufe.edu.cn',
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        userAgent: deviceProfile.userAgent,
        headers: {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9',
        },
        responseDecoder: gbkAwareResponseDecoder(),
      );
      return SchoolCalendarRepository(
        SchoolCalendarRemoteDataSource(dio),
        SchoolCalendarHtmlParser(),
      );
    },
  );
}

/// `ScheduleRepository` 的真名（它住在 `core/network/schedule_repository.dart`，
/// 与 `ScheduleCacheRepository` 只差一个词，故这里用别名避免读代码时看混）。
typedef ScheduleRepositoryImpl = ScheduleRepository;
