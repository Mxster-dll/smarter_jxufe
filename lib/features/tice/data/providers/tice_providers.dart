import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/tice/data/tice_account_reader.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// GUI access to the same account/profile/query contract used by the CLI.
final ticeAccountReaderProvider = Provider<TiceAccountReader>(
  (ref) => AppKernel.instance,
);
