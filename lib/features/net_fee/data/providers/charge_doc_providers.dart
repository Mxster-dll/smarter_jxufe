import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/features/net_fee/data/charge_doc_application.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/charge_page_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/net_fee/data/charge_doc_application.dart'
    show ChargeDocCache;

final chargePageDataSourceProvider = Provider<ChargePageRemoteDataSource>(
  (ref) => AppKernel.instance.chargePageDataSource(dio: ref.watch(netFeeDioProvider)),
);

final chargeDocCacheProvider = Provider<ChargeDocCache>(
  (ref) => const ChargeDocCache(),
);

final chargeDocProvider = FutureProvider.family<ChargeDoc, ChargeDocKind>((
  ref,
  kind,
) => AppKernel.instance.netFeeChargeDocument(
  kind,
  remote: ref.watch(chargePageDataSourceProvider),
  cache: ref.watch(chargeDocCacheProvider),
));
