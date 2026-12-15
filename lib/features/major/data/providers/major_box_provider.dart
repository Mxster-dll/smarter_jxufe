import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'major_box_provider.g.dart';

@Riverpod(keepAlive: true)
Future<Box<Major>> majorBox(MajorBoxRef ref) =>
    AppKernel.instance.typedBox<Major>(majorBoxName);
